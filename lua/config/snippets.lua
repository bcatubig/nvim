local M = {}
local api = vim.api
local snippets = require('mini.snippets')
local ns = api.nvim_create_namespace('config.snippets')

local function language(context)
  -- Neovim reports an empty .tf file as TinyFugue until it has content.
  if context.lang == 'tf' and api.nvim_buf_get_name(context.buf_id):match('%.tf$') then
    return 'terraform'
  end
  return context.lang
end

-- The collection uses ${myVariable} as editable example text. MiniSnippets
-- would read it from the environment or drop it. Number these fields, link
-- repeated names, and leave HCL references and function calls for Terraform.
local function terraform_body(text)
  local ids, next_id = {}, 0
  for id in text:gmatch('%${(%d+)') do
    next_id = math.max(next_id, tonumber(id))
  end
  return (
    text:gsub('(\\?)%${([%a_][%w_%-]*)([.}(])', function(escape, name, delim)
      if escape ~= '' then
        return nil
      end
      if delim ~= '}' then
        return '\\${' .. name .. delim
      end
      if not ids[name] then
        next_id = next_id + 1
        ids[name] = next_id
      end
      return ('${%d:%s}'):format(ids[name], name)
    end)
  )
end

-- Some files serve several languages, and a filename can name a framework
-- (e.g. kubernetes.json) instead of the language it belongs to (yaml).
local function collection(path)
  local manifest = vim.json.decode(table.concat(vim.fn.readfile(path .. '/package.json'), '\n'))
  local languages = {}
  for _, entry in ipairs(manifest.contributes.snippets) do
    local load = snippets.gen_loader.from_file(vim.fs.joinpath(path, entry.path))
    local langs = type(entry.language) == 'table' and entry.language or { entry.language }
    for _, lang in ipairs(langs) do
      languages[lang] = languages[lang] or {}
      table.insert(languages[lang], load)
    end
  end

  -- Adapt the collection once, on first use. Never rewrite local snippets.
  local terraform = languages.terraform
  languages.terraform = function()
    local items = snippets.default_prepare(terraform)
    for _, item in ipairs(items) do
      item.body = terraform_body(item.body)
    end
    languages.terraform = items
    return items
  end

  local aliases = {
    bash = 'sh',
    latex = 'tex',
    markdown_inline = 'markdown',
    ['terraform-vars'] = 'terraform',
    text = 'plaintext',
    tsx = 'typescriptreact',
  }
  local docs = {
    cs = 'csharpdoc',
    javascript = 'jsdoc',
    kotlin = 'kdoc',
    python = 'pydoc',
    ruby = 'rdoc',
    sh = 'shelldoc',
    typescript = 'tsdoc',
    zsh = 'shelldoc',
  }
  return function(context)
    local ft, lang = vim.bo[context.buf_id].filetype, language(context)
    if ft == 'yaml.ansible' then
      return {}
    end
    -- Prefer the filetype for a shared parser, but follow an injected
    -- language (for example, a shell block in Markdown) at the cursor.
    if vim.treesitter.language.get_lang(ft) == lang and (languages[ft] or aliases[ft]) then
      lang = ft
    end
    lang = aliases[lang] or lang
    return { languages.global, languages[lang] or {}, languages[docs[lang] or lang .. 'doc'] or {} }
  end
end

function M.setup(plugin)
  snippets.setup({
    snippets = {
      collection(plugin.path),
      -- Local definitions win on a shared prefix, including "date".
      snippets.gen_loader.from_file(vim.fn.stdpath('config') .. '/snippets/global.json'),
      snippets.gen_loader.from_lang(),
    },
  })
  snippets.start_lsp_server({
    before_attach = function(buf)
      return api.nvim_buf_is_loaded(buf)
        and vim.bo[buf].buftype == ''
        and not vim.b[buf].terraform_private
    end,
  })
end

-- Walk normalized placeholders recursively. Keep byte positions as we go so
-- the marks still line up after multibyte text and multiline defaults.
local function render(buf, nodes)
  local lines, stops = { '' }, {}
  local first = math.huge
  local function append(parts)
    for _, node in ipairs(parts) do
      local row, col = #lines - 1, #lines[#lines]
      if node.placeholder then
        append(node.placeholder)
      else
        for i, line in ipairs(vim.split(node.text, '\n', { plain = true })) do
          if i == 1 then
            lines[#lines] = lines[#lines] .. line
          else
            lines[#lines + 1] = line
          end
        end
      end
      if node.tabstop then
        local id = tonumber(node.tabstop)
        if id > 0 then
          first = math.min(first, id)
        end
        table.insert(
          stops,
          { id = id, row = row, col = col, end_row = #lines - 1, end_col = #lines[#lines] }
        )
      end
    end
  end
  append(nodes)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for _, stop in ipairs(stops) do
    local active, final = stop.id == first, stop.id == 0
    local group = final and 'MiniSnippetsFinal'
      or active and 'MiniSnippetsCurrentReplace'
      or 'MiniSnippetsUnvisited'
    local opts = {
      end_row = stop.end_row,
      end_col = stop.end_col,
      hl_group = group,
      priority = active and 202 or 201,
    }
    -- Virtual text leaves the preview valid input for the syntax highlighter.
    if final or (stop.row == stop.end_row and stop.col == stop.end_col) then
      opts.virt_text = { { final and '▏' or '•', group } }
      opts.virt_text_pos = 'inline'
    end
    api.nvim_buf_set_extmark(buf, ns, stop.row, stop.col, opts)
  end
end

local function previewer(win, lang)
  return require('telescope.previewers').new_buffer_previewer({
    title = 'Snippet preview',
    define_preview = function(self, entry)
      local buf = self.state.bufnr
      -- Resolve filename, line and other variables in the editing window.
      local ok, nodes = pcall(api.nvim_win_call, win, function()
        return snippets.parse(entry.value.body, { normalize = true })
      end)
      if not ok then
        api.nvim_buf_set_lines(buf, 0, -1, false, { 'Unable to preview this snippet.' })
        return
      end
      render(buf, nodes)
      vim.bo[buf].tabstop = vim.bo[api.nvim_win_get_buf(win)].tabstop
      require('telescope.previewers.utils').highlighter(buf, lang)
    end,
  })
end

local function select_snippet(items, insert)
  local actions = require('telescope.actions')
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local pos, was_insert = api.nvim_win_get_cursor(win), vim.fn.mode() == 'i'
  local _, context = snippets.default_prepare({})
  local selected

  -- Wait until the prompt has closed. A normal-mode cursor cannot sit one
  -- byte past the last character, so resume with :startinsert! there.
  local function restore()
    if api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf then
      return
    end
    api.nvim_win_set_cursor(win, pos)
    if was_insert or selected then
      if selected then
        api.nvim_create_autocmd('ModeChanged', {
          pattern = '*:i',
          once = true,
          callback = function()
            if api.nvim_get_current_buf() == buf then
              insert(selected)
            end
          end,
        })
      end
      vim.cmd.startinsert({ bang = pos[2] == #api.nvim_get_current_line() })
    end
  end

  require('telescope.pickers')
    .new({}, {
      prompt_title = 'Search snippets',
      cache_picker = false,
      layout_config = { horizontal = { preview_cutoff = 0 } },
      finder = require('telescope.finders').new_table({
        results = items,
        entry_maker = function(item)
          local label = item.prefix .. '  ' .. item.desc:gsub('%s+', ' ')
          return { value = item, display = label, ordinal = label }
        end,
      }),
      sorter = require('telescope.config').values.generic_sorter({}),
      previewer = previewer(win, language(context)),
      attach_mappings = function(prompt)
        require('telescope.actions.set').select:replace(function()
          local entry = require('telescope.actions.state').get_selected_entry()
          selected = entry and entry.value
          actions.close(prompt)
        end)
        actions.close:enhance({ post = vim.schedule_wrap(restore) })
        return true
      end,
    })
    :find()
end

function M.pick()
  snippets.expand({ match = false, select = select_snippet })
end

return M

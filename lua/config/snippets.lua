local M = {}
local api = vim.api
local snippets = require('mini.snippets')
local actions = require('config.github_actions')

-- Whether the cursor is in a script of a workflow or an action, which is
-- asked of the shell's parser. Neovim cannot be asked for the language of the
-- place: a script with an expression in it is read by a second parser too,
-- and which of the two it names changes from one session to the next.
local function in_script(buf)
  local parser = vim.treesitter.get_parser(buf, nil, { error = false })
  local bash = parser and parser:children().bash
  local row, col = unpack(api.nvim_win_get_cursor(0))
  return bash ~= nil and bash:contains({ row - 1, col, row - 1, col })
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

  -- Leave Terraform to terraform-ls, which completes from the provider schema.
  languages.terraform = nil

  local aliases = {
    bash = 'sh',
    latex = 'tex',
    markdown_inline = 'markdown',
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
    local ft, lang = vim.bo[context.buf_id].filetype, context.lang
    if ft == 'yaml.ansible' then
      return {}
    end
    -- The YAML of the collection is for Kubernetes and Compose, which a
    -- workflow or an action has no use for. A script inside one has the
    -- snippets of the shell, with an expression in it or without.
    if vim.list_contains(actions.filetypes, ft) then
      if not in_script(context.buf_id) then
        return { languages.global }
      end
      lang = 'bash'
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

-- The snippets of workflows and of actions, in snippets/github/. Both are
-- YAML to the parser, so the filetype says which of them a buffer gets, and
-- it gets them wherever the cursor is: in a key, a script or an expression.
local function github_actions(dir)
  local function from(name)
    return snippets.gen_loader.from_file(vim.fs.joinpath(dir, name .. '.json'))
  end
  local shared = from('shared')
  local workflow, action = unpack(actions.filetypes)
  local by_filetype = {
    [workflow] = { shared, from('workflow') },
    [action] = { shared, from('action') },
  }
  return function(context)
    return by_filetype[vim.bo[context.buf_id].filetype] or {}
  end
end

function M.setup(plugin)
  local config = vim.fn.stdpath('config')
  snippets.setup({
    snippets = {
      collection(plugin.path),
      -- Local definitions win on a shared prefix, including "date".
      snippets.gen_loader.from_file(config .. '/snippets/global.json'),
      snippets.gen_loader.from_lang(),
      github_actions(config .. '/snippets/github'),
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

-- The stock list is a Telescope list here. Closing it ends Insert mode and
-- moves the cursor, so put both back before the snippet goes in, and after a
-- cancel that began in Insert mode.
local function select(items, insert)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local pos, was_insert = api.nvim_win_get_cursor(win), vim.fn.mode() == 'i'
  -- The list can close with another window or buffer in front. The cursor
  -- position belongs to the one it was opened from, and so does the snippet.
  local function returned()
    return api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf
  end
  snippets.default_select(items, function(item)
    -- A sole snippet is chosen without a list, so Insert mode may still be
    -- on. Nothing is then to be put back, and the autocmd below would wait
    -- for the next time Insert mode starts.
    if vim.fn.mode() == 'i' then
      return insert(item)
    end
    if not (item or was_insert) or not returned() then
      return
    end
    api.nvim_create_autocmd('ModeChanged', {
      pattern = '*:i',
      once = true,
      callback = function()
        if returned() then
          api.nvim_win_set_cursor(win, pos)
          insert(item)
        end
      end,
    })
    vim.cmd.startinsert()
  end)
end

function M.pick()
  snippets.expand({ match = false, select = select })
end

return M

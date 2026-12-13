local M = {}
local project = require('config.terraform.project')
local syntax = require('config.terraform.syntax')
local categories = {
  resource = 'Resources',
  data = 'Resources',
  variable = 'Variables',
  output = 'Outputs',
  module = 'Modules',
  locals = 'Declarations',
}

local function picker(which, entries)
  if #entries == 0 then
    return vim.notify('No Terraform ' .. which:lower() .. ' found')
  end
  local conf = require('telescope.config').values
  require('telescope.pickers')
    .new({}, {
      prompt_title = 'Terraform ' .. which,
      finder = require('telescope.finders').new_table({
        results = entries,
        entry_maker = function(item)
          local label = item.name .. '    ' .. item.location
          return {
            value = item,
            display = label,
            ordinal = label,
            filename = item.path,
            lnum = item.line,
            col = item.col,
          }
        end,
      }),
      sorter = conf.generic_sorter({}),
      previewer = require('telescope.previewers').new_buffer_previewer({
        define_preview = function(self, entry)
          local value = project.read(entry.filename)
          if not value then
            return
          end
          local buf = self.state.bufnr
          vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(value, '\n', { plain = true }))
          pcall(vim.treesitter.start, buf, entry.filename:match('%.json$') and 'json' or 'hcl')
          vim.api.nvim_win_set_cursor(self.state.winid, { entry.lnum, 0 })
          vim.wo[self.state.winid].cursorline = true
        end,
      }),
    })
    :find()
end

local function display(root, which, files)
  local entries, roots = {}, {}
  for _, path in ipairs(files) do
    local function add(name, range)
      local line = range and range[1] + 1 or 1
      table.insert(entries, {
        path = path,
        name = name,
        location = vim.fs.relpath(root, path) .. ':' .. line,
        line = line,
        col = range and range[2] + 1 or 1,
      })
    end
    if which == 'Roots' then
      local dir = project.root(path)
      if not roots[dir] then
        roots[dir] = true
        add(vim.fs.relpath(root, dir))
      end
    else
      if which == 'Tests' then
        add(vim.fs.basename(path))
      end
      for _, block in ipairs(syntax.parse(path)) do
        local tag = block.kind
        if which == 'Tests' and tag == 'run' then
          add('run ' .. table.concat(block.labels, '.'), block.range)
        elseif tag == 'locals' and which == 'Declarations' then
          for name, attr in pairs(block.attrs) do
            add('local.' .. name, attr.range)
          end
        elseif categories[tag] and (which == categories[tag] or which == 'Declarations') then
          add(tag .. ' ' .. table.concat(block.labels, '.'), block.range)
        end
      end
    end
  end
  picker(which, entries)
end

function M.open(root, which)
  local repo = project.repo(root)
  local kind = which == 'Tests' and 'test' or 'module'
  local files = {}
  if which == 'Roots' then
    root = repo
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local path = vim.api.nvim_buf_get_name(buf)
      if
        vim.api.nvim_buf_is_loaded(buf)
        and project.kind(path) == 'module'
        and vim.fs.relpath(root, path)
        and not project.cache(path)
      then
        table.insert(files, path)
      end
    end
  else
    files = project.files(root, kind)
  end
  if vim.fn.executable('git') == 0 or not vim.uv.fs_stat(repo .. '/.git') then
    if which == 'Roots' then
      for name, kind in
        vim.fs.dir(root, {
          depth = math.huge,
          skip = function(dir)
            return vim.fs.basename(dir) ~= '.terraform' and vim.fs.basename(dir) ~= '.git'
          end,
        })
      do
        if kind == 'file' and project.kind(root .. '/' .. name) == 'module' then
          table.insert(files, root .. '/' .. name)
        end
      end
    end
    return display(root, which, files)
  end
  -- git applies the checkout's ignore rules, including to new, unsaved paths.
  local function ignored()
    vim.system(
      { 'git', 'check-ignore', '--stdin', '-z' },
      { cwd = repo, stdin = table.concat(files, '\0') .. '\0' },
      vim.schedule_wrap(function(out)
        if out.code > 1 then
          return vim.notify('Could not read Git ignore rules', vim.log.levels.WARN)
        end
        local skip = {}
        for path in out.stdout:gmatch('[^%z]+') do
          skip[path] = true
        end
        display(
          root,
          which,
          vim.tbl_filter(function(file)
            return not skip[file]
          end, files)
        )
      end)
    )
  end
  if which ~= 'Roots' then
    if #files == 0 then
      return display(root, which, files)
    end
    return ignored()
  end
  vim.system(
    {
      'git',
      'ls-files',
      '-coz',
      '--exclude-standard',
      '--',
      '*.tf',
      '*.tf.json',
      ':(exclude)**/.terraform/**',
    },
    { cwd = repo },
    vim.schedule_wrap(function(out)
      for path in out.stdout:gmatch('[^%z]+') do
        if not project.cache('/' .. path) then
          table.insert(files, root .. '/' .. path)
        end
      end
      if #files == 0 then
        return display(root, which, files)
      end
      ignored()
    end)
  )
end
return M

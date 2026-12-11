-- Ansible
local M = {}

-- Third-party code inside a project: installed collections, Ansible's cache,
-- and the virtual environment, where pip installs collections of its own.
-- Nothing below these folders is the project's own.
local third_party = { '/collections/ansible_collections/', '/%.ansible/', '/%.venv/' }

-- Folders that hold Ansible YAML wherever they are. In a role only these
-- five do: `files` and `templates` hold what the role copies to its hosts.
local conventional = {
  '/playbooks/',
  '/group_vars/',
  '/host_vars/',
  '/roles/[^/]+/tasks/',
  '/roles/[^/]+/handlers/',
  '/roles/[^/]+/defaults/',
  '/roles/[^/]+/vars/',
  '/roles/[^/]+/meta/',
}

-- Whether a path contains one of these folders, given as Lua patterns.
local function within(path, folders)
  for _, folder in ipairs(folders) do
    if path:find(folder) then
      return true
    end
  end
  return false
end

-- Whether a YAML file is Ansible: a playbook, a role file, an inventory, vars.
-- It is when a directory above it holds ansible.cfg, or when it is in one of
-- the conventional folders. Third-party code is never Ansible, so that the
-- project's lint rules are not applied to it.
---@param path string an absolute path; the file need not exist
---@return boolean
function M.is_ansible_file(path)
  if within(path, third_party) then
    return false
  end
  return vim.fs.root(path, 'ansible.cfg') ~= nil or within(path, conventional)
end

-- The root of the project an Ansible file belongs to: the nearest directory
-- above it that holds ansible.cfg; without one, the nearest that holds the
-- lint configuration; without that, the git repository. Programs that work
-- on the file are run there, where Ansible finds ansible.cfg by itself.
---@param file integer|string a buffer or a path
---@return string? root nil when the file is in no project
function M.root(file)
  return vim.fs.root(file, { 'ansible.cfg', '.ansible-lint', '.git' })
end

-- Whether a program of a virtual environment can be started. Its first line
-- names the environment's Python by the path the environment was made at, so
-- in a project that was moved or renamed since, that Python is not there.
---@param program string an absolute path
---@return boolean
local function starts(program)
  if vim.fn.executable(program) == 0 then
    return false
  end
  local file = io.open(program)
  local first = file and file:read('l') or ''
  if file then
    file:close()
  end
  local python = first:match('^#!%s*(%S+)')
  return python == nil or vim.fn.executable(python) == 1
end

-- The `bin` folder of a project's virtual environment: of the first `.venv`
-- that holds an Ansible that can be started, in the project's root or in a
-- directory above it. `.venv` is the name `uv` gives the environment it makes.
---@param root? string
---@return string?
local function venv_bin(root)
  local dir = root
  while dir do
    local bin = vim.fs.joinpath(dir, '.venv', 'bin')
    if starts(vim.fs.joinpath(bin, 'ansible')) then
      return bin
    end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end
end

-- The environment for a program that works on a project: the language
-- server, the linter. The project's virtual environment comes first on PATH,
-- so that `ansible`, `ansible-lint` and `python3` are the project's own
-- however Neovim was started. A project without one gets Neovim's PATH.
---@param root? string the project's root
---@return table<string, string>? env what to change in Neovim's environment
function M.env(root)
  local bin = venv_bin(root)
  return bin and { PATH = bin .. ':' .. vim.env.PATH } or nil
end

-- The path of a program in that environment: the project's own where its
-- virtual environment has one, otherwise the one on Neovim's PATH.
---@param program string
---@param root? string the project's root
---@return string?
local function find(program, root)
  local bin = venv_bin(root)
  local own = bin and vim.fs.joinpath(bin, program)
  if own and vim.fn.executable(own) == 1 then
    return own
  end
  local found = vim.fn.exepath(program)
  return found ~= '' and found or nil
end

-- Whether a program is found in that environment.
---@param program string
---@param root? string the project's root
---@return boolean
function M.has(program, root)
  return find(program, root) ~= nil
end

-- The buffers whose file the linter is fixing at the moment.
local fixing = {} ---@type table<integer, true>

-- Has ansible-lint fix the file of the buffer that is shown.
function M.fix()
  local buf = vim.api.nvim_get_current_buf()
  -- One run at a time. A second one would write the file again after the
  -- buffer shows what the first one did, and it would then take two undos
  -- to get back the text from before.
  if fixing[buf] then
    return vim.notify('ansible-lint is still fixing this file')
  end
  -- Given no file, the linter takes the whole project for what to fix.
  local file = vim.api.nvim_buf_get_name(buf)
  if file == '' or vim.bo[buf].buftype ~= '' then
    return vim.notify('This buffer has no file for ansible-lint to fix', vim.log.levels.WARN)
  end
  local root = M.root(buf)
  local linter = find('ansible-lint', root)
  if not linter then
    local message = "ansible-lint is not installed: not in the project's .venv and not on PATH"
    return vim.notify(message, vim.log.levels.WARN)
  end
  -- The linter fixes the file, so the file has to hold what the buffer shows.
  vim.cmd('silent update')
  fixing[buf] = true
  -- The linter is run by its path. Run by its name, one that cannot be
  -- started is passed over for the next one on PATH, which is not the
  -- project's and would fix the file by other rules.
  local command = { linter, '--fix', '--offline', file }
  -- A file in no project is fixed in its own folder, which is where the
  -- language server has it linted.
  local started, why_not = pcall(
    vim.system,
    command,
    { cwd = root or vim.fs.dirname(file), env = M.env(root), text = true },
    vim.schedule_wrap(function(result)
      fixing[buf] = nil
      -- With `--fix` the linter ends with 8 when it fixed the file and has
      -- nothing left to say, and with 2 when it leaves findings, which it
      -- then lists. It also ends with 2 when it is given an option it does
      -- not know, as an old one is with `--fix`, and then lists nothing.
      local findings = result.code == 2 and vim.trim(result.stdout) ~= ''
      if not (result.code == 0 or result.code == 8 or findings) then
        -- The linter's last word on what went wrong, without the colours it
        -- writes some of its errors in.
        local why = vim.trim(result.stderr):match('[^\n]*$'):gsub('\27%[[%d;]*m', '')
        local message = 'ansible-lint failed with exit status %d: %s'
        vim.notify(message:format(result.code, why), vim.log.levels.ERROR)
      end
      -- A buffer that was closed while the linter ran has nothing to show.
      if not vim.api.nvim_buf_is_loaded(buf) then
        return
      end
      -- What was typed while the linter ran is not in the file it fixed, and
      -- is not thrown away to show that file.
      if vim.bo[buf].modified then
        local message = 'ansible-lint has fixed the file, but the buffer was changed meanwhile and '
          .. 'still shows its own text. :edit! shows the fixed file, :write! keeps the buffer.'
        return vim.notify(message, vim.log.levels.WARN)
      end
      -- The buffer shows the file as the linter left it. Neovim reads a file
      -- again by itself only with 'autoread', and asks otherwise: here the
      -- answer is known. It keeps the text the buffer had for undo only up
      -- to the number of lines 'undoreload' says, and this reload is one to
      -- be undone whatever the file's size.
      local answer = vim.api.nvim_create_autocmd('FileChangedShell', {
        buffer = buf,
        callback = function()
          vim.v.fcs_choice = 'reload'
        end,
      })
      local kept = vim.o.undoreload
      vim.o.undoreload = -1
      local ok, err = pcall(vim.cmd.checktime, buf)
      vim.o.undoreload = kept
      vim.api.nvim_del_autocmd(answer)
      if not ok then
        error(err, 0)
      end
    end)
  )
  if not started then
    fixing[buf] = nil
    local message = 'ansible-lint could not be started (%s): %s'
    vim.notify(message:format(linter, why_not), vim.log.levels.ERROR)
  end
end

-- An Ansible file gets the filetype `yaml.ansible`. Neovim treats that as
-- YAML (parser, indentation, comments, folds), and Ansible tooling attaches
-- to it without attaching to other YAML. A file that is not Ansible is left
-- to Neovim's own rules.
vim.filetype.add({
  pattern = {
    ['.*%.ya?ml'] = function(path)
      return M.is_ansible_file(path) and 'yaml.ansible' or nil
    end,
  },
  -- ansible-lint's configuration is YAML, with no extension to say so.
  filename = { ['.ansible-lint'] = 'yaml' },
})

-- Lets a treesitter query ask whether it is looking at an Ansible buffer,
-- with `(#ansible-buffer?)`. queries/yaml/injections.scm uses it to highlight
-- the Jinja in strings, which other YAML does not have.
vim.treesitter.query.add_predicate('ansible-buffer?', function(_, _, source)
  return type(source) == 'number' and vim.bo[source].filetype == 'yaml.ansible'
end, { force = true })

-- A buffer's parser asks that question when it reads the text, and not again
-- until the text changes. So a filetype that is set later, for example with
-- `:set filetype=yaml.ansible` in a playbook that was not recognised, has the
-- parser read the buffer afresh.
vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('config.ansible.jinja', { clear = true }),
  pattern = 'yaml*',
  desc = 'Look for Jinja again when a YAML buffer changes its filetype',
  callback = function(ev)
    local parser = vim.treesitter.get_parser(ev.buf, nil, { error = false })
    if parser then
      parser:invalidate(true)
    end
  end,
})

return M

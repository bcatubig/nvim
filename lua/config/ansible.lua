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

-- Whether a program is found in that environment.
---@param program string
---@param root? string the project's root
---@return boolean
function M.has(program, root)
  local bin = venv_bin(root)
  local in_venv = bin and vim.fn.executable(vim.fs.joinpath(bin, program)) == 1
  return in_venv or vim.fn.executable(program) == 1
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

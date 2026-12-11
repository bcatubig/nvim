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

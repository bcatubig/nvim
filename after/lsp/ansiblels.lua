-- Ansible language server: https://github.com/ansible/vscode-ansible
-- Mason installs it where `npm` is available: see the install list in
-- lua/config/plugins.lua.
-- nvim-lspconfig ships a config for this server, and this file changes
-- something that it sets: the command the server is started with. A file in
-- lsp/ could not, which is why this one is in after/lsp/: see init.lua.

local ansible = require('config.ansible')

local program = 'ansible-language-server'

---@type vim.lsp.Config
return {
  -- The project's root: see `root_markers` in lua/config/ansible.lua.
  root_markers = ansible.root_markers,
  -- The server runs `ansible`, `ansible-lint` and `python3` by name, so it is
  -- started with the project's virtual environment first on PATH, and they
  -- are the project's own however Neovim was started. A project without one
  -- gets Neovim's PATH. The server itself is the one on Neovim's PATH,
  -- whatever the project holds.
  cmd = function(dispatchers, config)
    local bin = ansible.venv_bin(config.root_dir)
    local found = vim.fn.exepath(program)
    -- Where it is not installed, Neovim says that it could not start it,
    -- and the name is there for it to say which.
    local server = found ~= '' and found or program
    local rpc = vim.lsp.rpc.start({ server, '--stdio' }, dispatchers, {
      cwd = config.root_dir,
      env = bin and { PATH = bin .. ':' .. vim.env.PATH } or nil,
    })
    -- The server writes its documentation in a Markdown that Neovim shows
    -- with the markup in it, so it is rewritten on the way in.
    return ansible.convert_documentation(rpc)
  end,
  -- Without ansible-lint the server says so each time a file is opened or
  -- saved. So a project without the linter has the linter turned off, and
  -- the server then has Ansible check each playbook for errors instead. That
  -- puts "command not found" into every playbook where Ansible is missing
  -- too, so there all the server's checks are off, and the project gets
  -- completion and documentation only.
  before_init = function(_, config)
    local bin = ansible.venv_bin(config.root_dir)
    local validation = config.settings.ansible.validation
    if ansible.program_path(bin, 'ansible-lint') then
      return
    elseif ansible.program_path(bin, 'ansible-playbook') then
      validation.lint.enabled = false
    else
      validation.enabled = false
    end
  end,
}

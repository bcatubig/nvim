-- Ansible language server: https://github.com/ansible/vscode-ansible
-- Mason installs it where `npm` is available: see the install list in
-- lua/config/plugins.lua.
-- These settings are merged over the defaults that nvim-lspconfig ships. The
-- file is in after/ because this config's own lsp/ folder is read before
-- nvim-lspconfig's, which would then win wherever both set the same thing.

local ansible = require('config.ansible')

local program = 'ansible-language-server'

---@type vim.lsp.Config
return {
  root_dir = function(buf, on_dir)
    -- Neovim leaves a server alone when its program is missing, but only when
    -- `cmd` is a list. Here it is a function, so the same is done by hand:
    -- without `on_dir` the server is not started, and nothing is said.
    if vim.fn.executable(program) == 1 then
      on_dir(ansible.root(buf))
    end
  end,
  -- The server runs `ansible`, `ansible-lint` and `python3` by name, so it is
  -- started with the environment of the project it is started for. The
  -- server itself is the one on Neovim's PATH, whatever the project holds.
  cmd = function(dispatchers, config)
    return vim.lsp.rpc.start({ vim.fn.exepath(program), '--stdio' }, dispatchers, {
      cwd = config.root_dir,
      env = ansible.env(config.root_dir),
    })
  end,
  -- The linter never fetches collections or schemas from the network. The
  -- server passes the same flag by itself today; this does not rely on it.
  settings = { ansible = { validation = { lint = { arguments = '--offline' } } } },
  -- Without ansible-lint the server says so each time a file is opened or
  -- saved. Its other check, a syntax check of playbooks, puts "command not
  -- found" into every playbook where Ansible is missing too. So a project
  -- without the linter gets completion and documentation, and no checks.
  before_init = function(_, config)
    if not ansible.has('ansible-lint', config.root_dir) then
      config.settings.ansible.validation.enabled = false
    end
  end,
}

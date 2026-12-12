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
    return ansible.start(ansible.project(config.root_dir), function(env)
      local rpc = vim.lsp.rpc.start({ vim.fn.exepath(program), '--stdio' }, dispatchers, {
        cwd = config.root_dir,
        env = env,
      })
      -- The server writes its documentation in a Markdown that Neovim shows
      -- with the markup in it, so it is rewritten on the way in.
      return ansible.convert_documentation(rpc)
    end)
  end,
  -- The linter never fetches collections or schemas from the network. The
  -- server passes the same flag by itself today; this does not rely on it.
  settings = { ansible = { validation = { lint = { arguments = '--offline' } } } },
  -- Without ansible-lint the server says so each time a file is opened or
  -- saved. So a project without the linter has the linter turned off, and
  -- the server then has Ansible check each playbook for errors instead. That
  -- puts "command not found" into every playbook where Ansible is missing
  -- too, so there all the server's checks are off, and the project gets
  -- completion and documentation only.
  before_init = function(_, config)
    local project = ansible.project(config.root_dir)
    local validation = config.settings.ansible.validation
    if ansible.program_path(project, 'ansible-lint') then
      return
    elseif ansible.program_path(project, 'ansible-playbook') then
      validation.lint.enabled = false
    else
      validation.enabled = false
    end
  end,
}

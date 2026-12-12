-- ruff's language server, for lint diagnostics and formatting in Python:
-- https://docs.astral.sh/ruff/editors/
-- Mason installs it: see the install list in lua/config/plugins.lua.
-- nvim-lspconfig ships a config for this server, and this file changes
-- something that it sets: the command the server is started with. A file in
-- lsp/ could not, which is why this one is in after/lsp/: see init.lua.

---@type vim.lsp.Config
return {
  -- Neovim leaves a server alone when its program is missing, but only when
  -- `cmd` is a list. Here it is a function, and ruff stays turned on when
  -- Mason's copy is removed while Neovim runs, so the same is done by hand:
  -- without `on_dir` the server is not started, and nothing is said. `on_dir`
  -- is given no root, which leaves the root to nvim-lspconfig's markers.
  root_dir = function(_, on_dir)
    if vim.fn.executable('ruff') == 1 then
      on_dir()
    end
  end,
  -- A project that has a ruff of its own in its virtual environment gets that
  -- one, so that a file is formatted and linted here as the project's own
  -- tooling does it. `.venv` is looked for in the root the server is started
  -- for and nowhere else. Every other project gets the ruff on Neovim's PATH,
  -- which is Mason's.
  cmd = function(dispatchers, config)
    local own = config.root_dir and vim.fs.joinpath(config.root_dir, '.venv', 'bin', 'ruff')
    local ruff = own and vim.fn.executable(own) == 1 and own or 'ruff'
    return vim.lsp.rpc.start({ ruff, 'server' }, dispatchers, { cwd = config.root_dir })
  end,
}

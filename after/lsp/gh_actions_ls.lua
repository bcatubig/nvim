-- GitHub's language server for workflows and for the metadata of actions:
-- https://github.com/actions/languageservices
-- Mason installs it where `npm` is available: see the install list in
-- lua/config/plugins.lua.
-- In after/lsp/ because it changes the `filetypes` and the `root_dir` that
-- nvim-lspconfig sets: see init.lua. Everything else is nvim-lspconfig's.

---@type vim.lsp.Config
return {
  -- nvim-lspconfig has the server on every YAML file in a workflows folder.
  -- Here the filetype says what a file is, so the metadata of an action has
  -- the server too, and other YAML does not: lua/config/github_actions.lua.
  filetypes = require('config.github_actions').filetypes,
  -- One server for a repository, for its workflows and its actions alike,
  -- and one for the files that are in none. nvim-lspconfig starts one for
  -- each workflows folder.
  root_dir = function(buf, on_dir)
    on_dir(require('config.github_actions').root(buf))
  end,
}

-- Go language server: https://go.dev/gopls/
-- Mason installs it: see the install list in lua/config/plugins.lua.
-- nvim-lspconfig ships a config for this server, and this file adds to it:
-- nvim-lspconfig sets none of the settings that are set here. A file in lsp/
-- could not change what it does set, which takes one in after/lsp/: see
-- init.lua.

---@type vim.lsp.Config
return {
  settings = {
    gopls = {
      -- Every check of staticcheck (https://staticcheck.dev/docs/checks).
      -- Left alone, gopls runs about half of them.
      staticcheck = true,
      -- Except the seven that staticcheck itself leaves off unless it is asked
      -- for them, so that a file gets here what `staticcheck` reports on it
      -- in a terminal. They are about the comment of a package, how things
      -- are named, how the comment of an exported thing starts, and a type
      -- that need not be written.
      analyses = {
        ST1000 = false,
        ST1003 = false,
        ST1016 = false,
        ST1020 = false,
        ST1021 = false,
        ST1022 = false,
        ST1023 = false,
      },
      -- Every kind of inlay hint that gopls has. Left alone it sends none,
      -- and `\t`, which shows and hides the hints, would show nothing in Go.
      hints = {
        assignVariableTypes = true,
        compositeLiteralFields = true,
        compositeLiteralTypes = true,
        constantValues = true,
        functionTypeParameters = true,
        ignoredError = true,
        parameterNames = true,
        rangeVariableTypes = true,
      },
      -- The endings of the files that are Go templates, which gopls leaves
      -- alone until it is told of them. The same endings make a file a Go
      -- template for Neovim: see "Filetypes" in lua/config/options.lua.
      templateExtensions = { 'tmpl', 'gotmpl', 'gohtml' },
    },
  },
}

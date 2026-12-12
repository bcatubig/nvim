-- Lua language server: https://github.com/LuaLS/lua-language-server
-- Mason installs it: see the install list in lua/config/plugins.lua.

---@type vim.lsp.Config
return {
  cmd = { 'lua-language-server' },
  filetypes = { 'lua' },
  root_markers = { '.luarc.json', '.luarc.jsonc', 'stylua.toml', '.stylua.toml', '.git' },
  settings = {
    Lua = {
      -- Neovim runs LuaJIT, and its runtime provides the types for `vim.*`.
      runtime = { version = 'LuaJIT' },
      workspace = {
        library = { vim.env.VIMRUNTIME },
        checkThirdParty = false,
      },
      format = { enable = false },
    },
  },
}

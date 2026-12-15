-- Entry point. Everything else lives in lua/config/ and is loaded in this order.

-- The leader key has to be set before any mapping that uses <leader> is created.
vim.g.mapleader = ' '

require('config.options')
require('config.keymaps')
require('config.autocmds')
require('config.plugins')
require('config.git')

-- Language servers are installed and turned on by Mason, from the install list
-- under "Tools" in lua/config/plugins.lua. To add one, add its name to that
-- list. Each runs on the config nvim-lspconfig ships for it. lsp/lua_ls.lua
-- adds settings to the Lua server's.

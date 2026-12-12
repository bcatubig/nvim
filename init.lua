-- Entry point. Everything else lives in lua/config/ and is loaded in this order.

-- Leader keys have to be set before any mapping that uses <leader> is created.
vim.g.mapleader = ' '
vim.g.maplocalleader = '\\'

require('config.options')
require('config.keymaps')
require('config.autocmds')
require('config.plugins')
require('config.git')
require('config.quiz')

-- Language servers. Each name matches a file in lsp/ that returns its config.
-- To add one: create lsp/<name>.lua, then list <name> here.
vim.lsp.enable({
  'lua_ls',
  'stylua',
  'terraformls',
  'gopls',
})
vim.lsp.codelens.enable()

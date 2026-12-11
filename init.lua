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
require('config.ansible')

-- Language servers are installed and turned on by Mason, from the install list
-- under "Tools" in lua/config/plugins.lua. To add one, add its name to that
-- list, and create lsp/<name>.lua if it needs settings.
vim.lsp.codelens.enable()

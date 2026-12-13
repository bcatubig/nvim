-- Entry point. Everything else lives in lua/config/ and is loaded in this order.

-- Leader keys have to be set before any mapping that uses <leader> is created.
vim.g.mapleader = ' '
vim.g.maplocalleader = '\\'

require('config.options')
require('config.keymaps')
require('config.autocmds')
-- Check for a pending Ansible fix before the format-on-save hook runs.
require('config.ansible')
require('config.plugins')
require('config.web').setup()
require('config.terraform').setup()
require('config.messages')
require('config.git')
require('config.quiz')
require('config.debug')
require('config.test')

-- Language servers are installed and turned on by Mason, from the install list
-- under "Tools" in lua/config/plugins.lua. To add one, add its name to that
-- list.
--
-- nvim-lspconfig ships a config for each server. A file here adds settings to
-- it, as lsp/<name>.lua, or changes what it sets, as after/lsp/<name>.lua.
-- For one server Neovim reads this config's lsp/ first, nvim-lspconfig's file
-- next and after/lsp/ last, and a later file wins wherever two set the same
-- thing. So a file in lsp/ cannot change what nvim-lspconfig sets.
vim.lsp.codelens.enable()

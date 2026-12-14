-- Entry point. Everything else lives in lua/config/ and is loaded in this order.

-- The leader key has to be set before any mapping that uses <leader> is created.
vim.g.mapleader = ' '

require('config.options')
require('config.keymaps')
-- Before the autocmds: saving a file first decides what it is, and what is
-- done with a saved file comes after that.
require('config.github_actions')
require('config.autocmds')
require('config.ansible')
require('config.template_host')
require('config.plugins')
require('config.web').setup()
require('config.terraform').setup()
require('config.messages')
require('config.git')

-- Language servers are installed and turned on by Mason, from the install list
-- under "Tools" in lua/config/plugins.lua. To add one, add its name to that
-- list.
--
-- nvim-lspconfig ships a config for each server. A file here adds settings to
-- it, as lsp/<name>.lua, or changes what it sets, as after/lsp/<name>.lua.
-- For one server Neovim reads this config's lsp/ first, nvim-lspconfig's file
-- next and after/lsp/ last, and a later file wins wherever two set the same
-- thing. So a file in lsp/ cannot change what nvim-lspconfig sets.

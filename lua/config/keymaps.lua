-- Keymaps
local map = vim.keymap.set

map('n', '<C-d>', '<C-d>zz', { desc = 'Scroll down half a page and center' })
map('n', '<C-u>', '<C-u>zz', { desc = 'Scroll up half a page and center' })

-- Language server actions are on Neovim's own keys (gra, grn, grr, gri, grt,
-- grx, gO: see `:help lsp-defaults`). The keys here are for the actions that
-- have none. The workspace symbol list, gW, is mapped in autocmds.lua, for a
-- buffer that has a language server.
--
-- With a language server, gd asks it for the definition, through Telescope,
-- which jumps to a single answer and lists several. Without one it stays
-- Vim's own gd, which looks for a local declaration.
map('n', 'gd', function()
  local servers = vim.lsp.get_clients({ bufnr = 0, method = 'textDocument/definition' })
  return #servers > 0 and '<Cmd>Telescope lsp_definitions<CR>' or 'gd'
end, { expr = true, desc = 'Go to definition' })
-- Formats as saving does: see "Formatting" in plugins.lua.
map('n', '<leader>cf', function()
  if not require('config.terraform.project').downloaded(0) then
    require('conform').format()
  end
end, { desc = 'Format buffer' })

-- Inlay hints (inferred types, argument names) are off until this key turns
-- them on, in every buffer. It sits with the option toggles of mini.basics
-- and says what it did the way they do.
map('n', '\\t', function()
  local on = not vim.lsp.inlay_hint.is_enabled()
  vim.lsp.inlay_hint.enable(on)
  print(on and '  inlayhint' or 'noinlayhint')
end, { desc = 'Toggle inlay hints' })
-- Saving a file formats it, and sorts the imports of a Go or Python file,
-- until this key turns that off: in every buffer, and until Neovim is closed.
-- <leader>cf still formats. The statusline shows `noautoformat` meanwhile.
map('n', '\\f', function()
  vim.g.disable_autoformat = not vim.g.disable_autoformat
  print(vim.g.disable_autoformat and 'noautoformat' or '  autoformat')
  vim.cmd.redrawstatus({ bang = true })
end, { desc = 'Toggle format on save' })

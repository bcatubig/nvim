-- Keymaps
local map = vim.keymap.set

map('n', '<C-d>', '<C-d>zz', { desc = 'Scroll down half a page and center' })
map('n', '<C-u>', '<C-u>zz', { desc = 'Scroll up half a page and center' })

-- Language server actions. Neovim's own keys for these (gra, grn, grr...) are
-- removed by mini.operators, which uses `gr` for its replace operator, so
-- they are under <leader>c. Where the server may have several answers, the
-- key goes through Telescope, which jumps to a single answer and lists
-- several. The two symbol lists, gO and gW, are mapped in autocmds.lua, for
-- a buffer that has a language server.
map({ 'n', 'x' }, '<leader>ca', vim.lsp.buf.code_action, { desc = 'Code action' })
map('n', '<leader>cr', vim.lsp.buf.rename, { desc = 'Rename symbol' })
map('n', '<leader>cl', vim.lsp.codelens.run, { desc = 'Run code lens' })
map('n', '<leader>ci', '<Cmd>Telescope lsp_implementations<CR>', { desc = 'Go to implementation' })
map(
  'n',
  '<leader>ct',
  '<Cmd>Telescope lsp_type_definitions<CR>',
  { desc = 'Go to type definition' }
)
map('n', '<leader>cR', '<Cmd>Telescope lsp_references<CR>', { desc = 'List references' })
-- With a language server, gd asks it for the definition, through Telescope
-- like the keys above. Without one it stays Vim's own gd, which looks for a
-- local declaration.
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

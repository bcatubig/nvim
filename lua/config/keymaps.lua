-- Keymaps
local map = vim.keymap.set

map('n', '<C-d>', '<C-d>zz', { desc = 'Scroll down half a page and center' })
map('n', '<C-u>', '<C-u>zz', { desc = 'Scroll up half a page and center' })

-- Language server actions. Neovim's own keys for these (gra, grn, grx) are
-- removed by mini.operators, which uses `gr` for its replace operator.
map({ 'n', 'x' }, '<leader>ca', vim.lsp.buf.code_action, { desc = 'Code action' })
map('n', '<leader>cr', vim.lsp.buf.rename, { desc = 'Rename symbol' })
map('n', '<leader>cl', vim.lsp.codelens.run, { desc = 'Run code lens' })
map('n', '<leader>ci', vim.lsp.buf.implementation, { desc = 'Go to implementation' })
map('n', '<leader>ct', vim.lsp.buf.type_definition, { desc = 'Go to type definition' })
-- With a language server, gd asks it for the definition. Without one it stays
-- Vim's own gd, which looks for a local declaration.
map('n', 'gd', function()
  local servers = vim.lsp.get_clients({ bufnr = 0, method = 'textDocument/definition' })
  return #servers > 0 and '<Cmd>lua vim.lsp.buf.definition()<CR>' or 'gd'
end, { expr = true, desc = 'Go to definition' })
map('n', '<leader>cf', function()
  vim.lsp.buf.format({ timeout_ms = 2000 })
end, { desc = 'Format buffer with LSP' })

-- Inlay hints (inferred types, argument names) are off until this key turns
-- them on, in every buffer. It sits with the option toggles of mini.basics
-- and says what it did the way they do.
map('n', '\\t', function()
  local on = not vim.lsp.inlay_hint.is_enabled()
  vim.lsp.inlay_hint.enable(on)
  print(on and '  inlayhint' or 'noinlayhint')
end, { desc = 'Toggle inlay hints' })

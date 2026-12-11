-- Keymaps
local map = vim.keymap.set

map('n', '<C-d>', '<C-d>zz', { desc = 'Scroll down half a page and center' })
map('n', '<C-u>', '<C-u>zz', { desc = 'Scroll up half a page and center' })

-- Language server actions. Neovim's own keys for these (gra, grn, grx) are
-- removed by mini.operators, which uses `gr` for its replace operator.
map({ 'n', 'x' }, '<leader>ca', vim.lsp.buf.code_action, { desc = 'Code action' })
map('n', '<leader>cr', vim.lsp.buf.rename, { desc = 'Rename symbol' })
map('n', '<leader>cl', vim.lsp.codelens.run, { desc = 'Run code lens' })
map('n', '<leader>cf', function()
  vim.lsp.buf.format({ timeout_ms = 2000 })
end, { desc = 'Format buffer with LSP' })

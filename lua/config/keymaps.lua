-- Keymaps
local map = vim.keymap.set

map('n', '<C-d>', '<C-d>zz', { desc = 'Scroll down half a page and center' })
map('n', '<C-u>', '<C-u>zz', { desc = 'Scroll up half a page and center' })

map('n', '<leader>cf', function()
  vim.lsp.buf.format({ timeout_ms = 2000 })
end, { desc = 'Format buffer with LSP' })

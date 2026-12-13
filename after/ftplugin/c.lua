-- Neovim's C++ ftplugin also sources this file.
if vim.bo.filetype ~= 'c' then
  return
end

local o = vim.opt_local
o.expandtab = true
o.shiftwidth = 4
o.softtabstop = 4
o.tabstop = 4
o.indentexpr = ''
o.cindent = true
o.cinoptions = ':0' -- Align case labels with the switch.

vim.b.undo_ftplugin = vim.b.undo_ftplugin .. ' | setlocal et< sw< sts< ts< inde< cin< cino<'

vim.api.nvim_buf_create_user_command(0, 'CAnalyze', function()
  require('config.c.analysis').run()
end, { desc = 'Analyze the saved C source with Clang' })
vim.b.undo_ftplugin = vim.b.undo_ftplugin .. ' | silent! delcommand -buffer CAnalyze'

vim.api.nvim_buf_create_user_command(0, 'CAnalyzeProject', function()
  require('config.c.analysis').run_project()
end, { desc = 'Analyze C sources in the selected compilation database' })
vim.b.undo_ftplugin = vim.b.undo_ftplugin .. ' | silent! delcommand -buffer CAnalyzeProject'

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

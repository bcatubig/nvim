-- Runs for every Markdown buffer, after the built-in ftplugin.
-- Use `vim.opt_local` and buffer-local keymaps here so nothing leaks into
-- other filetypes. Add <filetype>.lua alongside this for other languages.
vim.opt_local.linebreak = true -- wrap at word boundaries, not mid-word
vim.opt_local.spell = true

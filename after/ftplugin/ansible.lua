-- Runs for every Ansible buffer (yaml.ansible), after the YAML ftplugins.

-- Saving formats an Ansible file with Prettier, as it does other YAML. The
-- format key does more here: it has ansible-lint fix the buffer, through the
-- formatter that is set up under "Formatting" in lua/config/plugins.lua. The
-- fix is an edit like any other, and the file has it once it is saved.
vim.keymap.set('n', '<leader>cf', function()
  require('conform').format({ formatters = { 'ansible-lint' }, async = true })
end, { buffer = true, desc = 'Fix with ansible-lint' })

-- A buffer that stops being Ansible gets the format key of every other
-- buffer back.
vim.b.undo_ftplugin = (vim.b.undo_ftplugin or '') .. '\n silent! nunmap <buffer> <leader>cf'

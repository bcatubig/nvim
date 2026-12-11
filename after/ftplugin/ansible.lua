-- Runs for every Ansible buffer (yaml.ansible), after the YAML ftplugins.

-- No language server formats Ansible, so the format key does the nearest
-- thing here: it has ansible-lint fix the file.
vim.keymap.set('n', '<leader>cf', function()
  require('config.ansible').fix()
end, { buffer = true, desc = 'Fix with ansible-lint' })

-- A buffer that stops being Ansible gets the format key of every other
-- buffer back.
vim.b.undo_ftplugin = (vim.b.undo_ftplugin or '') .. '\n silent! nunmap <buffer> <leader>cf'

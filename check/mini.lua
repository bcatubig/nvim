local t = ...

t.files({
  ['mini/assignments.txt'] = 'a=1\nlonger=2\n',
  ['mini/zoom.txt'] = 'A buffer to zoom.\n',
})

t.check('Both alignment keys line up assignments and leave ga alone', function()
  local buf = t.open('mini/assignments.txt')
  t.cleanup(function()
    vim.cmd('edit!')
  end)
  t.eq('the mapping for ga', '', vim.fn.maparg('ga', 'n'))
  for _, keys in ipairs({ '<leader>a=', '<leader>A=<CR>' }) do
    t.keys('ggVj' .. keys)
    t.eq('the lines after ' .. keys, { 'a      = 1', 'longer = 2' }, t.lines(buf))
    vim.cmd('edit!')
  end
end)

t.check('Zooming a buffer twice returns to the original window', function()
  local buf = t.open('mini/zoom.txt')
  local win = vim.api.nvim_get_current_win()
  t.keys('<leader>bz')
  t.eq('the zoomed buffer', buf, vim.api.nvim_get_current_buf())
  t.eq('the zoom window', 'editor', vim.api.nvim_win_get_config(0).relative)
  t.keys('<leader>bz')
  t.eq('the restored window', win, vim.api.nvim_get_current_win())
end)

t.check('The option keys of mini.basics switch their options and say so', function()
  t.open('mini/zoom.txt')
  for key, option in pairs({
    c = 'cursorline',
    i = 'ignorecase',
    l = 'list',
    r = 'relativenumber',
    s = 'spell',
  }) do
    local before = vim.o[option]
    for _, on in ipairs({ not before, before }) do
      t.eq('what \\' .. key .. ' says', (on and '  ' or 'no') .. option, t.answer('\\' .. key))
      t.eq(option, on, vim.o[option])
    end
  end
end)

local t = ...

t.files({
  ['lua/stylua.toml'] = 'indent_type = "Spaces"\nindent_width = 2\n',
  ['lua/untidy.lua'] = 'local   answer={1,2}\nreturn   answer\n',
})

t.check('Saving an unformatted Lua file formats it', function()
  t.need('stylua')
  local buf = t.open('lua/untidy.lua')
  t.attached(buf, 'stylua')
  vim.cmd('silent write')

  local formatted = { 'local answer = { 1, 2 }', 'return answer' }
  t.eq('the text of the buffer', formatted, function()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end)
  t.eq('the text of the file', formatted, vim.fn.readfile(t.path('lua/untidy.lua')))
end)

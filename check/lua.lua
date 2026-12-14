local t = ...

t.files({
  ['lua/stylua.toml'] = 'indent_type = "Spaces"\nindent_width = 2\n',
  ['lua/untidy.lua'] = 'local   answer={1,2}\nreturn   answer\n',
})

t.needs('stylua')
t.check('Saving an unformatted Lua file formats it', function()
  t.attached(t.open('lua/untidy.lua'), 'stylua')
  t.save_gives({ 'local answer = { 1, 2 }', 'return answer' })
end)

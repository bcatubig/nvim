local t = ...

-- The lines that mark the levels of indent.

t.files({
  ['indent/nest.lua'] = 'local function f()\n  if true then\n    return 1\n  end\nend\n\nreturn f\n',
})

-- Whether a line down a level of indent is laid over the start of a line.
local function marked(buf, lnum)
  local row = lnum - 1
  local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { row, 0 }, { row, 0 }, { details = true })
  for _, mark in ipairs(marks) do
    -- A line is drawn as text over the spaces of the indent.
    if mark[4].virt_text_pos == 'overlay' and (mark[4].virt_text or {})[1] then
      return true
    end
  end
  return false
end

t.check('An indented line has its levels of indent marked, and no other line', function()
  local buf = t.open('indent/nest.lua')
  t.eq('whether the line in the function is marked', true, function()
    return marked(buf, 3)
  end)
  t.eq('whether the first line is marked', false, marked(buf, 1))
  t.eq('whether the last line is marked', false, marked(buf, 7))
end)

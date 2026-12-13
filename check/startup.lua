local t = ...

t.check('The editor starts without the optional quiz', function()
  t.eq('whether there is a :Quiz command', 0, vim.fn.exists(':Quiz'))
end)

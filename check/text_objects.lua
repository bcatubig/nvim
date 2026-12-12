local t = ...

t.files({
  ['text_objects/shelf.txt'] = 'shelf:\n  cost 42 each\n  made of oak\nend\n',
})

-- Types keys as a person would, mappings included.
local function type_keys(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- These are made by mini.extra, the companion of the picker that Telescope
-- took the place of. They stayed when the picker went.
t.check('After a or i, B, D, I, L and N are text objects', function()
  local buf = t.open('text_objects/shelf.txt')
  local namespace = vim.api.nvim_create_namespace('check-text-objects')
  local diagnostic = { lnum = 1, col = 2, end_lnum = 1, end_col = 9, message = 'Too dear' }
  vim.diagnostic.set(namespace, buf, { diagnostic })
  t.cleanup(function()
    vim.diagnostic.reset(namespace, buf)
  end)
  -- Ends a selection that a failure left on.
  t.cleanup(function()
    type_keys('<Esc>')
  end)
  -- What is selected with the cursor on the 42: the number, the line
  -- without and with its indent, the lines that are indented alike without
  -- and with the lines around them, the diagnostic, the buffer.
  local objects = {
    iN = { '42' },
    iL = { 'cost 42 each' },
    aL = { '  cost 42 each' },
    iI = { 'cost 42 each', '  made of oak' },
    aI = { 'shelf:', '  cost 42 each', '  made of oak', 'end' },
    iD = { 'cost 42' },
    iB = { 'shelf:', '  cost 42 each', '  made of oak', 'end' },
  }
  for object, text in pairs(objects) do
    vim.api.nvim_win_set_cursor(0, { 2, 7 })
    type_keys('v' .. object)
    local from, to = vim.fn.getpos('v'), vim.fn.getpos('.')
    t.eq(
      'what v' .. object .. ' selects',
      text,
      vim.fn.getregion(from, to, { type = vim.fn.mode() })
    )
    type_keys('<Esc>')
  end
end)

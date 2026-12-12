local t = ...

t.files({
  ['find/xyzzy.txt'] = 'A file for the file list to find.\n',
})

-- The rows of the Telescope list that is open, as they are shown: a mark on
-- the selected row, then for a file its icon and its path. Nil when no list
-- is open.
local function rows()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'TelescopeResults' then
      -- The list is padded with empty lines above its rows.
      return vim.tbl_filter(function(line)
        return line ~= ''
      end, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end
  end
end

-- Types keys as a person would, mappings included. A key that opens a list
-- can be followed by what to type into it.
local function type_keys(keys)
  -- Closes a list that the keys left open.
  t.cleanup(function()
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'mx', false)
  end)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- Raises a select menu of two fruits with a key, the way the code-action key
-- raises one of code actions. Returns a table that gets what the menu passes
-- back: `item` is what was chosen, and `closed` is true once the menu has
-- gone.
local function select_fruit()
  local answer = {}
  vim.keymap.set('n', '<Plug>(select-fruit)', function()
    vim.ui.select({ 'apple', 'banana' }, { prompt = 'Fruit' }, function(item)
      answer.item = item
      answer.closed = true
    end)
  end)
  t.cleanup(function()
    vim.keymap.del('n', '<Plug>(select-fruit)')
  end)
  -- In a Telescope list the <Esc> leaves insert mode and the menu stays open.
  -- A menu of another kind waits for a key before anything else can happen,
  -- and no check could go on: the <Esc> closes it.
  type_keys('<Plug>(select-fruit)<Esc>')
  return answer
end

t.check('The keys that open a list are mapped', function()
  for _, key in ipairs({ '<leader>sf', '<leader>sg' }) do
    t.eq('whether ' .. key .. ' is mapped', false, vim.fn.maparg(key, 'n') == '')
  end
end)

t.check('The file list finds a file by part of its name', function()
  type_keys('<leader>sfxyzzy')
  t.eq('the files that are left', { 'find/xyzzy.txt' }, function()
    return vim.tbl_map(function(row)
      return row:match('%S+$')
    end, rows() or {})
  end)
end)

t.check('A select menu opens as a Telescope list', function()
  select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, rows)
  t.eq('where typing goes', 'TelescopePrompt', vim.bo.filetype)
end)

t.check('Choosing from a select menu passes the choice back', function()
  local answer = select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, rows)
  type_keys('j<CR>')
  t.eq('what the menu passed back', { item = 'banana', closed = true }, function()
    return answer
  end)
end)

t.check('Closing a select menu passes nothing back', function()
  local answer = select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, rows)
  type_keys('<Esc>')
  t.eq('what the menu passed back', { closed = true }, function()
    return answer
  end)
end)

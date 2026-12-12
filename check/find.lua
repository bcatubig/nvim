local t = ...

t.files({
  ['find/xyzzy.txt'] = 'A file for the file list to find.\n',
  -- A note in a comment, and the same word where it is not a note.
  ['find/notes.lua'] = "-- TODO: feed the plugh\nlocal label = 'TODO: not a note'\n\nreturn label\n",
  ['find/color.txt'] = 'The color #ff0000 is red.\n',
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

-- What is laid over the first `text` on a line by something other than the
-- language's own highlighting: the colors and styles, as the highlight groups
-- there give them. Empty when the text is shown as the language has it.
local function overlay(buf, lnum, text)
  local col = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1]:find(text, 1, true)
  local look = {}
  for _, mark in ipairs(vim.inspect_pos(buf, lnum - 1, col - 1).extmarks) do
    if mark.opts.hl_group then
      look = vim.tbl_extend(
        'force',
        look,
        vim.api.nvim_get_hl(0, { name = mark.opts.hl_group, link = false })
      )
    end
  end
  return look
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

t.check('The note list has the key <leader>st and has lost <leader>ft', function()
  t.eq('whether <leader>st is mapped', false, vim.fn.maparg('<leader>st', 'n') == '')
  t.eq('whether <leader>ft is mapped', false, vim.fn.maparg('<leader>ft', 'n') ~= '')
end)

t.check('A note is highlighted in a comment and nowhere else', function()
  t.parsers('lua')
  local buf = t.open('find/notes.lua')
  t.eq('whether TODO: in a comment is picked out', true, function()
    return next(overlay(buf, 1, 'TODO')) ~= nil
  end)
  t.eq('what is laid over the same word in a string', {}, overlay(buf, 2, 'TODO'))
  -- The gutter is for diagnostics and git changes.
  local signs = vim.api.nvim_buf_get_extmarks(buf, -1, { 0, 0 }, { 0, -1 }, { type = 'sign' })
  t.eq('the number of signs beside the note', 0, #signs)
end)

t.check('A hex color is still shown in its color', function()
  local buf = t.open('find/color.txt')
  t.eq('the color behind #ff0000', 0xff0000, function()
    return overlay(buf, 1, '#ff0000').bg
  end)
end)

t.check('The note list has the note of a file', function()
  t.need('rg')
  type_keys('<leader>stplugh')
  t.eq('the notes that are left', { 'find/notes.lua:1:4  TODO: feed the plugh' }, function()
    return vim.tbl_map(function(row)
      return row:match('%S+:%d+:%d+.*')
    end, rows() or {})
  end)
end)

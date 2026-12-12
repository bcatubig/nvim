local t = ...

t.files({
  ['find/xyzzy.txt'] = 'A file for the file list to find.\n',
  -- Two files with the same rare letters in their names and the same rare
  -- word in their text. The checks open the first and never the second.
  ['find/open_qwxz.txt'] = 'One line.\nA line with frobozz in it.\n',
  ['find/shut_qwxz.txt'] = 'A line with frobozz in it, in a file that is not open.\n',
  -- A file of another project.
  ['../elsewhere/away_jqvk.txt'] = 'A file outside the project.\n',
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

-- The titles on the borders of the open list, as they are shown.
local function titles()
  local found = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    -- A border is a window of its own, with the title in its first line.
    local top = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, 1, false)[1]
    found[#found + 1] = top:match('^╭[^ ]* (.+) [^ ]*╮$')
  end
  return found
end

-- The window of the open list that holds its prompt (`TelescopePrompt`) or
-- its rows (`TelescopeResults`).
local function window(filetype)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == filetype then
      return win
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

t.check('The keys that the picker before Telescope had are gone', function()
  for _, key in ipairs({ 'ff', 'fg', 'fb', 'fh', 'f.', 'fr', 'fw', 'fk', 'fd' }) do
    t.eq('what <leader>' .. key .. ' is mapped to', '', vim.fn.maparg('<leader>' .. key, 'n'))
  end
end)

t.check('The other keys that open a list are mapped', function()
  local keys = {
    '<leader><leader>',
    '<leader>/',
    '<leader>sw',
    '<leader>sh',
    '<leader>sk',
    '<leader>sc',
    '<leader>sd',
    '<leader>sr',
    '<leader>s.',
    '<leader>ss',
    '<leader>s/',
    '<leader>sn',
  }
  for _, key in ipairs(keys) do
    t.eq('whether ' .. key .. ' is mapped', false, vim.fn.maparg(key, 'n') == '')
  end
  t.eq('whether <leader>sw is mapped in visual mode', false, vim.fn.maparg('<leader>sw', 'x') == '')
end)

-- The rows of the open list once it has stopped filling, and nil until then.
-- While a list is filling, the count at the right of its prompt has a star
-- in front. A check that says what a list must not have in it has to wait
-- for this: the rows come one at a time.
local function settled()
  local prompt = window('TelescopePrompt')
  if not prompt then
    return nil
  end
  local buf = vim.api.nvim_win_get_buf(prompt)
  local count
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    local text = mark[4].virt_text
    count = text and text[1][1] or count
  end
  if count and not count:find('*', 1, true) then
    return rows()
  end
end

-- The last word of each row of the open list. For a file that is its path.
local function ends()
  return vim.tbl_map(function(row)
    return row:match('%S+$')
  end, settled() or {})
end

-- The selected row of the open list, without its mark. It is the best match
-- for what was typed.
local function selected()
  for _, row in ipairs(settled() or {}) do
    local text = row:match('^> (.*)$')
    if text then
      return text
    end
  end
end

-- The files of the matches in the open list, in the order of their names. A
-- row is a file's path, the line and column of a match, and the line.
local function matched()
  local paths = vim.tbl_map(function(row)
    return row:match('(%S+):%d+:%d+:')
  end, settled() or {})
  table.sort(paths)
  return paths
end

t.check('<leader><leader> lists the open buffers, the current one included', function()
  t.open('find/open_qwxz.txt')
  type_keys('<leader><leader>qwxz')
  t.eq('the buffers that are left', { 'find/open_qwxz.txt' }, function()
    return vim.tbl_map(function(row)
      -- A row is the buffer's number, its path and the line the cursor is on.
      return row:match('(%S+):%d+$')
    end, settled() or {})
  end)
end)

t.check('<leader>s. lists the files that were open before, of any project', function()
  t.open('../elsewhere/away_jqvk.txt')
  t.open('find/xyzzy.txt')
  type_keys('<leader>s.jqvk')
  -- The best match and not the only one: recent files are matched on their
  -- whole path, and the project is in a directory with random letters in its
  -- name.
  t.eq('the best match', t.path('../elsewhere/away_jqvk.txt'), function()
    return (selected() or ''):match('%S+$')
  end)
end)

t.check('<leader>/ searches the lines of the buffer in a see-through dropdown', function()
  t.open('find/open_qwxz.txt')
  type_keys('<leader>/frobozz')
  t.eq('the lines that are left', { 'A line with frobozz in it.' }, function()
    return vim.tbl_map(function(row)
      -- A row is the line's number, a bar and the line.
      return row:match('│ (.*)$')
    end, settled() or {})
  end)
  -- A dropdown has its prompt on top, and this one has no preview.
  local prompt, results = window('TelescopePrompt'), window('TelescopeResults')
  local above = vim.api.nvim_win_get_position(prompt)[1] < vim.api.nvim_win_get_position(results)[1]
  t.eq('whether the prompt is above the rows', true, above)
  t.eq('the titles on screen', { 'Current Buffer Fuzzy' }, titles())
  t.eq('whether the rows are see-through', true, vim.wo[results].winblend > 0)
end)

t.check('<leader>sw searches the project for the word under the cursor', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  -- To the fourth word of the second line.
  type_keys('ggj3w<leader>sw')
  t.eq('the files with "frobozz"', { 'find/open_qwxz.txt', 'find/shut_qwxz.txt' }, matched)
end)

t.check('<leader>sw in visual mode searches the project for the selection', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  -- The last two words of the second line and its full stop. The other file
  -- has the two words, with a comma after them.
  type_keys('ggj$vbb<leader>sw')
  t.eq('the files with "in it."', { 'find/open_qwxz.txt' }, matched)
end)

t.check('<leader>sh finds a help topic by its name', function()
  type_keys('<leader>shnvim_buf_get_lines')
  t.eq('the best match', 'nvim_buf_get_lines()', selected)
end)

t.check('<leader>sk finds a key by what it is', function()
  -- Typed as it is shown: the leader key is a space.
  type_keys('<leader>sk<lt>Space>sk')
  t.eq('the key of the best match', '<Space>sk', function()
    return (selected() or ''):match('<Space>sk')
  end)
end)

t.check('<leader>sc finds a command by its name', function()
  type_keys('<leader>scTelescope')
  t.eq('the command of the best match', 'Telescope', function()
    return (selected() or ''):match('^%S+')
  end)
end)

t.check('<leader>ss finds a Telescope list by its name', function()
  type_keys('<leader>sslive_grep')
  t.eq('the best match', 'live_grep', selected)
end)

t.check('<leader>sd finds a diagnostic by its message', function()
  local buf = t.open('find/open_qwxz.txt')
  local namespace = vim.api.nvim_create_namespace('check-find')
  vim.diagnostic.set(namespace, buf, { { lnum = 1, col = 12, message = 'No frobozz here' } })
  t.cleanup(function()
    vim.diagnostic.reset(namespace, buf)
  end)
  type_keys('<leader>sdfrobozz')
  t.eq('the message of the best match', 'No frobozz here', function()
    return (selected() or ''):match('No frobozz here')
  end)
end)

t.check('<leader>sr opens the last list again as it was left', function()
  type_keys('<leader>sfxyzzy')
  t.eq('the files that are left', { 'find/xyzzy.txt' }, ends)
  type_keys('<Esc>')
  t.eq('the rows of a list that is closed', nil, rows())

  type_keys('<leader>sr')
  -- A list that comes back is not filled again, so its count is not shown.
  t.eq('the files of the list that came back', { 'find/xyzzy.txt' }, function()
    return vim.tbl_map(function(row)
      return row:match('%S+$')
    end, rows() or {})
  end)
  local prompt = vim.api.nvim_win_get_buf(window('TelescopePrompt'))
  t.eq('what the prompt says', '> xyzzy', vim.api.nvim_buf_get_lines(prompt, 0, 1, false)[1])
end)

t.check('<leader>s/ greps the open files only, and its title says so', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  type_keys('<leader>s/frobozz')
  t.eq('the open files with "frobozz"', { 'find/open_qwxz.txt' }, matched)
  local shown = titles()
  table.sort(shown)
  t.eq('the titles on screen', { 'Live Grep in Open Files', 'Results' }, shown)
end)

t.check('<leader>sn lists the files of this config from another directory', function()
  -- The working directory is the project. The file is one that the config
  -- has and the project does not.
  type_keys('<leader>snnvim-pack-lock.json')
  t.eq('the files that are left', { 'nvim-pack-lock.json' }, ends)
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

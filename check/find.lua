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

-- Reading the Telescope list that is open
--
-- The rows of a list come one at a time. A helper named `shown_...` reads
-- what is there at that moment, which may be a part of the list. A helper
-- named `settled_...` reads nothing until the list has stopped filling. A
-- check that says what a list must not have in it needs a settled one.

-- The window of the open list that holds its prompt (`TelescopePrompt`) or
-- its rows (`TelescopeResults`). Nil when no list is open.
local function window(filetype)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == filetype then
      return win
    end
  end
end

-- The rows of the open list as they are shown at that moment: a mark on the
-- selected row, then for a file its icon and its path. Nil when no list is
-- open.
local function shown_rows()
  local results = window('TelescopeResults')
  if not results then
    return nil
  end
  -- The list is padded with empty lines above its rows.
  return vim.tbl_filter(function(line)
    return line ~= ''
  end, vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(results), 0, -1, false))
end

-- The rows that are shown at that moment in the order of their text, without
-- the mark on the selected row. Nil when no list is open.
local function shown_rows_sorted()
  local shown = shown_rows()
  if not shown then
    return nil
  end
  local sorted = vim.tbl_map(function(row)
    return row:sub(3)
  end, shown)
  table.sort(sorted)
  return sorted
end

-- The rows of the open list once it has stopped filling, and nil until then.
-- While a list is filling, the count at the right of its prompt has a star
-- in front.
local function settled_rows()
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
    return shown_rows()
  end
end

-- The path at the end of each of these rows. A row of a file list is an icon
-- and a path.
local function paths_of(rows)
  return vim.tbl_map(function(row)
    return row:match('%S+$')
  end, rows or {})
end

-- The paths of a file list once it has stopped filling. Empty until then.
local function settled_paths()
  return paths_of(settled_rows())
end

-- The selected row of a list once it has stopped filling, without its mark.
-- It is the best match for what was typed. Nil until then.
local function settled_selection()
  for _, row in ipairs(settled_rows() or {}) do
    local text = row:match('^> (.*)$')
    if text then
      return text
    end
  end
end

-- The files of the matches of a grep list once it has stopped filling, in
-- the order of their names. Empty until then. A row is a file's path, the
-- line and column of a match, and the line.
local function settled_grep_files()
  local paths = vim.tbl_map(function(row)
    return row:match('(%S+):%d+:%d+:')
  end, settled_rows() or {})
  table.sort(paths)
  return paths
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

-- Typing

-- Presses <Esc> when the check ends.
local function escape_at_end()
  t.cleanup(function()
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'mx', false)
  end)
end

-- Types keys as a person would, mappings included. A key that opens a list
-- can be followed by what to type into it. The <Esc> at the end closes a
-- list that the keys left open.
local function type_keys(keys)
  escape_at_end()
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- Types keys that ask the language server for what to list. Such a list opens
-- once the server has answered, which is after the keys were run, and the
-- insert mode that Telescope asks for is then still to come. So it takes two
-- <Esc> to close the list: one that ends insert mode, and the one that
-- `type_keys` sends.
local function ask_server(keys)
  type_keys(keys)
  escape_at_end()
end

-- Keys

-- Fails unless each of these keys is mapped in the mode.
local function must_be_mapped(mode, keys)
  for _, key in ipairs(keys) do
    local what = ('whether %s is mapped in mode %s'):format(key, mode)
    t.eq(what, true, vim.fn.maparg(key, mode) ~= '')
  end
end

t.check('Every key that opens a list is mapped', function()
  must_be_mapped('n', {
    '<leader><leader>',
    '<leader>/',
    '<leader>sf',
    '<leader>sg',
    '<leader>sw',
    '<leader>sh',
    '<leader>sk',
    '<leader>sc',
    '<leader>sd',
    '<leader>sr',
    '<leader>s.',
    '<leader>sv',
    '<leader>Ss',
    '<leader>ss',
    '<leader>s/',
    '<leader>sn',
    '<leader>st',
    -- These ask the language server. The two symbol lists, gO and gW, have
    -- their keys only in a buffer with a language server: a check below.
    'gd',
    '<leader>ci',
    '<leader>ct',
    '<leader>cR',
  })
  must_be_mapped('x', { '<leader>sw' })
end)

t.check('The keys beside them that open no list are mapped', function()
  -- These go to the language server. The git keys that open no list are in
  -- check/git.lua.
  must_be_mapped('n', { '<leader>ca', '<leader>cr', '<leader>cl', '<leader>cf' })
  must_be_mapped('x', { '<leader>ca' })
end)

t.check('The keys of the lists before Telescope are gone', function()
  -- Thirteen keys to find things, and three for lists of git.
  local keys = { 'ff', 'fg', 'fb', 'fh', 'f.', 'fr', 'fw', 'fk', 'fd', 'fs', 'fS', 'fR', 'ft' }
  vim.list_extend(keys, { 'gh', 'gf', 'gx' })
  for _, key in ipairs(keys) do
    for _, mode in ipairs({ 'n', 'x' }) do
      local what = ('what <leader>%s is mapped to in mode %s'):format(key, mode)
      t.eq(what, '', vim.fn.maparg('<leader>' .. key, mode))
    end
  end
  -- Nor is any other key that begins with <leader>f mapped.
  local under_f = {}
  for _, mode in ipairs({ 'n', 'x', 'o' }) do
    for _, map in ipairs(vim.api.nvim_get_keymap(mode)) do
      if vim.startswith(map.lhs, vim.keycode('<leader>f')) then
        under_f[#under_f + 1] = map.lhs
      end
    end
  end
  t.eq('the keys that begin with <leader>f', {}, under_f)
end)

t.check('The command of the lists before Telescope is gone', function()
  t.eq('whether there is a :Pick command', 0, vim.fn.exists(':Pick'))
end)

-- Lists

t.check('The file list finds a file by part of its name', function()
  type_keys('<leader>sfxyzzy')
  t.eq('the files that are left', { 'find/xyzzy.txt' }, settled_paths)
end)

t.check('<leader><leader> lists the open buffers, the current one included', function()
  t.open('find/open_qwxz.txt')
  type_keys('<leader><leader>qwxz')
  t.eq('the buffers that are left', { 'find/open_qwxz.txt' }, function()
    return vim.tbl_map(function(row)
      -- A row is the buffer's number, its path and the line the cursor is on.
      return row:match('(%S+):%d+$')
    end, settled_rows() or {})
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
    return (settled_selection() or ''):match('%S+$')
  end)
end)

t.check('<leader>sv opens a visited file through Telescope', function()
  local path = t.path('find/xyzzy.txt')
  t.open('find/open_qwxz.txt')
  MiniVisits.register_visit(path)
  -- Accepting a search normally appends it to the user's Telescope history.
  t.set(require('telescope.actions.state').get_current_history(), 'enabled', false)
  type_keys('<leader>svxyzzy')
  t.eq('the visited file', { 'find/xyzzy.txt' }, settled_paths)
  type_keys('<CR>')
  t.eq('the opened file', path, function()
    return vim.api.nvim_buf_get_name(0)
  end)
end)

t.check('<leader>/ searches the lines of the buffer in a see-through dropdown', function()
  t.open('find/open_qwxz.txt')
  type_keys('<leader>/frobozz')
  t.eq('the lines that are left', { 'A line with frobozz in it.' }, function()
    return vim.tbl_map(function(row)
      -- A row is the line's number, a bar and the line.
      return row:match('│ (.*)$')
    end, settled_rows() or {})
  end)
  -- A dropdown has its prompt on top, and this one has no preview.
  local prompt, results = window('TelescopePrompt'), window('TelescopeResults')
  local above = vim.api.nvim_win_get_position(prompt)[1] < vim.api.nvim_win_get_position(results)[1]
  t.eq('whether the prompt is above the rows', true, above)
  t.eq('the titles on screen', { 'Current Buffer Fuzzy' }, titles())
  -- The one window option that these checks read: without a screen, nothing
  -- else shows that the file can be seen through the rows.
  t.eq('whether the rows are see-through', true, vim.wo[results].winblend > 0)
end)

t.check('<leader>sw searches the project for the word under the cursor', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  -- To the fourth word of the second line.
  type_keys('ggj3w<leader>sw')
  t.eq(
    'the files with "frobozz"',
    { 'find/open_qwxz.txt', 'find/shut_qwxz.txt' },
    settled_grep_files
  )
end)

t.check('<leader>sw in visual mode searches the project for the selection', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  -- The last two words of the second line and its full stop. The other file
  -- has the two words, with a comma after them.
  type_keys('ggj$vbb<leader>sw')
  t.eq('the files with "in it."', { 'find/open_qwxz.txt' }, settled_grep_files)
end)

t.check('<leader>sh finds a help topic by its name', function()
  type_keys('<leader>shnvim_buf_get_lines')
  t.eq('the best match', 'nvim_buf_get_lines()', settled_selection)
end)

t.check('<leader>sk finds a key by what it is', function()
  -- Typed as it is shown: the leader key is a space.
  type_keys('<leader>sk<lt>Space>sk')
  t.eq('the key of the best match', '<Space>sk', function()
    return (settled_selection() or ''):match('<Space>sk')
  end)
end)

t.check('<leader>sc finds a command by its name', function()
  type_keys('<leader>scTelescope')
  t.eq('the command of the best match', 'Telescope', function()
    return (settled_selection() or ''):match('^%S+')
  end)
end)

t.check('<leader>ss finds a Telescope list by its name', function()
  type_keys('<leader>sslive_grep')
  t.eq('the best match', 'live_grep', settled_selection)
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
    return (settled_selection() or ''):match('No frobozz here')
  end)
end)

t.check('<leader>sr opens the last list again as it was left', function()
  type_keys('<leader>sfxyzzy')
  t.eq('the files that are left', { 'find/xyzzy.txt' }, settled_paths)
  type_keys('<Esc>')
  t.eq('the rows of a list that is closed', nil, shown_rows())

  type_keys('<leader>sr')
  -- A list that comes back is not filled again and shows no count, so it
  -- never reads as settled.
  t.eq('the files of the list that came back', { 'find/xyzzy.txt' }, function()
    return paths_of(shown_rows())
  end)
  local prompt = vim.api.nvim_win_get_buf(window('TelescopePrompt'))
  t.eq('what the prompt says', '> xyzzy', vim.api.nvim_buf_get_lines(prompt, 0, 1, false)[1])
end)

t.check('<leader>s/ greps the open files only, and its title says so', function()
  t.need('rg')
  t.open('find/open_qwxz.txt')
  type_keys('<leader>s/frobozz')
  t.eq('the open files with "frobozz"', { 'find/open_qwxz.txt' }, settled_grep_files)
  local shown = titles()
  table.sort(shown)
  t.eq('the titles on screen', { 'Live Grep in Open Files', 'Results' }, shown)
end)

t.check('<leader>sn lists the files of this config from another directory', function()
  -- The working directory is the project. The file is one that the config
  -- has and the project does not.
  type_keys('<leader>snnvim-pack-lock.json')
  t.eq('the files that are left', { 'nvim-pack-lock.json' }, settled_paths)
end)

-- Select menus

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

t.check('A select menu opens as a Telescope list', function()
  select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, shown_rows)
  t.eq('where typing goes', 'TelescopePrompt', vim.bo.filetype)
end)

t.check('Choosing from a select menu passes the choice back', function()
  local answer = select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, shown_rows)
  type_keys('j<CR>')
  t.eq('what the menu passed back', { item = 'banana', closed = true }, function()
    return answer
  end)
end)

t.check('Closing a select menu passes nothing back', function()
  local answer = select_fruit()
  t.eq('what the menu lists', { '> apple', '  banana' }, shown_rows)
  type_keys('<Esc>')
  t.eq('what the menu passed back', { closed = true }, function()
    return answer
  end)
end)

-- Notes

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
    end, settled_rows() or {})
  end)
end)

-- Language server lists

-- A Lua file for the lists. `plugh` is defined once and used twice.
-- `shelf.frotz` is given a value in two places, and the Lua language server
-- counts each as a definition and as an implementation. `fred` is of two
-- types.
t.files({
  ['find/plugh.lua'] = table.concat({
    'local function plugh()',
    '  return 42',
    'end',
    '',
    'local shelf = {}',
    'shelf.frotz = plugh()',
    'shelf.frotz = plugh()',
    '',
    '---@class Waldo',
    '---@class Garply',
    '',
    '---@type Waldo|Garply',
    'local fred',
    '',
    'return shelf.frotz, fred',
    '',
  }, '\n'),
  -- A file that has no language server.
  ['find/thud.txt'] = 'thud one\n\nthud two\n',
  -- A Lua file for the check that changes it.
  ['find/quux.lua'] = 'local one = "blue"\nlocal two = "red"\nlocal three = "green"\n',
})

-- Opens a Lua file and waits for its language server. Skips the check where
-- Mason has not installed the server.
local function open_lua(path)
  t.need('lua-language-server')
  local buf = t.open(path)
  t.attached(buf, 'lua_ls')
  return buf
end

-- Opens the Lua file of the lists and puts the cursor on the first place
-- where `text` is, on the given line.
local function open_lua_at(line, text)
  local buf = open_lua('find/plugh.lua')
  local col = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1]:find(text, 1, true)
  vim.api.nvim_win_set_cursor(0, { line, col - 1 })
  return buf
end

t.check('<leader>cR lists the references to the name under the cursor', function()
  open_lua_at(1, 'plugh')
  ask_server('<leader>cR')
  t.eq('the references that are listed', {
    'find/plugh.lua:6:15:shelf.frotz = plugh()',
    'find/plugh.lua:7:15:shelf.frotz = plugh()',
  }, shown_rows_sorted)
end)

t.check('gd lists the definitions when there are several', function()
  open_lua_at(15, 'frotz')
  ask_server('gd')
  t.eq('the definitions that are listed', {
    'find/plugh.lua:6:7:shelf.frotz = plugh()',
    'find/plugh.lua:7:7:shelf.frotz = plugh()',
  }, shown_rows_sorted)
end)

t.check('gd jumps to the definition when there is one', function()
  open_lua_at(6, 'plugh')
  ask_server('gd')
  t.eq('where the cursor is', { 1, 15 }, function()
    return vim.api.nvim_win_get_cursor(0)
  end)
  t.eq('the list that is open', nil, shown_rows())
end)

t.check('Without a language server, gd goes to the first use of the word', function()
  t.open('find/thud.txt')
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  type_keys('gd')
  t.eq('where the cursor is', { 1, 0 }, vim.api.nvim_win_get_cursor(0))
end)

t.check('<leader>ci lists the implementations when there are several', function()
  open_lua_at(15, 'frotz')
  ask_server('<leader>ci')
  t.eq('the implementations that are listed', {
    'find/plugh.lua:6:7:shelf.frotz = plugh()',
    'find/plugh.lua:7:7:shelf.frotz = plugh()',
  }, shown_rows_sorted)
end)

t.check('<leader>ct lists the type definitions when there are several', function()
  open_lua_at(15, 'fred')
  ask_server('<leader>ct')
  t.eq('the type definitions that are listed', {
    'find/plugh.lua:10:11:---@class Garply',
    'find/plugh.lua:9:11:---@class Waldo',
  }, shown_rows_sorted)
end)

t.check('gO lists the symbols of the buffer', function()
  open_lua_at(1, 'plugh')
  ask_server('gO')
  -- The server lists `shelf.frotz` once for each line that sets it.
  t.eq('the symbols that are listed', { 'fred', 'plugh', 'shelf', 'shelf.frotz' }, function()
    return vim.fn.uniq(vim.tbl_map(function(row)
      return row:match('^%S+')
    end, shown_rows_sorted() or {}))
  end)
end)

t.check('gW searches the symbols of the workspace for what is typed', function()
  open_lua_at(1, 'plugh')
  type_keys('gWplugh')
  -- The server also finds names like it in Neovim's own Lua files.
  t.wait('plugh of find/plugh.lua to be listed', function()
    return vim.iter(shown_rows() or {}):any(function(row)
      return row:match('find/plugh%.lua%s+plugh%s') ~= nil
    end)
  end)
end)

-- Which of gO and gW are mapped for this buffer alone.
local function symbol_keys(buf)
  local keys = {}
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
    if map.lhs == 'gO' or map.lhs == 'gW' then
      keys[#keys + 1] = map.lhs
    end
  end
  table.sort(keys)
  return keys
end

t.check('Only a buffer with a language server has the keys for the symbol lists', function()
  -- The snippets have a server of their own, which attaches to every buffer
  -- once Neovim is idle. It is not a language server.
  local text = t.open('find/thud.txt')
  t.idle()
  local servers = vim.tbl_map(function(server)
    return server.name
  end, vim.lsp.get_clients({ bufnr = text }))
  t.eq('the servers of a text file', { 'mini.snippets' }, servers)
  t.eq('the keys of a text file', {}, symbol_keys(text))
  t.eq('the keys of a Lua file', { 'gO', 'gW' }, symbol_keys(open_lua('find/plugh.lua')))
end)

-- `gr` is the replace operator of mini.operators. Neovim and kickstart.nvim
-- put language server actions on keys that begin with it, and such a key
-- would be run in place of the operator.

t.check('In a buffer with a language server, gr replaces with the register', function()
  local buf = open_lua('find/quux.lua')
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  -- Replace inside the second pair of quotes and repeat on the third line.
  type_keys('yi"jgri"j.')
  t.eq(
    'the text after replacing inside two pairs of quotes',
    { 'local one = "blue"', 'local two = "blue"', 'local three = "blue"' },
    vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  )
  type_keys('ggyyGgrr')
  t.eq(
    'the text after replacing the last line',
    { 'local one = "blue"', 'local two = "blue"', 'local one = "blue"' },
    vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  )
end)

t.check('No key that begins with gr goes to the language server', function()
  open_lua('find/plugh.lua')
  for _, key in ipairs({ 'gra', 'grd', 'gri', 'grn', 'grt', 'grx' }) do
    t.eq('what ' .. key .. ' is mapped to', '', vim.fn.maparg(key, 'n'))
  end
end)

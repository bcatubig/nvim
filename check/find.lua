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

-- The window of the open list that holds its prompt (`TelescopePrompt`) or
-- its rows (`TelescopeResults`).
local function window(filetype)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == filetype then
      return win
    end
  end
end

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

-- Keys

t.check('Every key that opens a list is mapped', function()
  local keys = {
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
  }
  for _, key in ipairs(keys) do
    t.eq('whether ' .. key .. ' is mapped', false, vim.fn.maparg(key, 'n') == '')
  end
  t.eq('whether <leader>sw is mapped in visual mode', false, vim.fn.maparg('<leader>sw', 'x') == '')
end)

t.check('The keys beside them that open no list are mapped', function()
  -- These go to the language server, then to git.
  local keys = { '<leader>ca', '<leader>cr', '<leader>cl', '<leader>cf' }
  vim.list_extend(keys, { '<leader>go', '<leader>gs', '<leader>gg', '<leader>gb', '<leader>gB' })
  for _, key in ipairs(keys) do
    t.eq('whether ' .. key .. ' is mapped', false, vim.fn.maparg(key, 'n') == '')
  end
  for _, key in ipairs({ '<leader>ca', '<leader>gs' }) do
    t.eq('whether ' .. key .. ' is mapped for a selection', false, vim.fn.maparg(key, 'x') == '')
  end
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
  t.eq('the files that are left', { 'find/xyzzy.txt' }, ends)
end)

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

-- Select menus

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

-- Notes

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
    end, settled() or {})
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

-- Types keys that ask the language server for what to list. Such a list opens
-- once the server has answered, which is after the keys were run, and the
-- insert mode that Telescope asks for is then still to come. So it takes two
-- <Esc> to close the list: one that ends insert mode, and the one that
-- `type_keys` sends.
local function ask_server(keys)
  type_keys(keys)
  t.cleanup(function()
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'mx', false)
  end)
end

-- The rows of the open list in the order of their text, without the mark on
-- the selected row. Nil when no list is open.
local function listed()
  local shown = rows()
  if not shown then
    return nil
  end
  local found = vim.tbl_map(function(row)
    return row:sub(3)
  end, shown)
  table.sort(found)
  return found
end

t.check('<leader>cR lists the references to the name under the cursor', function()
  open_lua_at(1, 'plugh')
  ask_server('<leader>cR')
  t.eq('the references that are listed', {
    'find/plugh.lua:6:15:shelf.frotz = plugh()',
    'find/plugh.lua:7:15:shelf.frotz = plugh()',
  }, listed)
end)

t.check('gd lists the definitions when there are several', function()
  open_lua_at(15, 'frotz')
  ask_server('gd')
  t.eq('the definitions that are listed', {
    'find/plugh.lua:6:7:shelf.frotz = plugh()',
    'find/plugh.lua:7:7:shelf.frotz = plugh()',
  }, listed)
end)

t.check('gd jumps to the definition when there is one', function()
  open_lua_at(6, 'plugh')
  ask_server('gd')
  t.eq('where the cursor is', { 1, 15 }, function()
    return vim.api.nvim_win_get_cursor(0)
  end)
  t.eq('the list that is open', nil, rows())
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
  }, listed)
end)

t.check('<leader>ct lists the type definitions when there are several', function()
  open_lua_at(15, 'fred')
  ask_server('<leader>ct')
  t.eq('the type definitions that are listed', {
    'find/plugh.lua:10:11:---@class Garply',
    'find/plugh.lua:9:11:---@class Waldo',
  }, listed)
end)

t.check('gO lists the symbols of the buffer', function()
  open_lua_at(1, 'plugh')
  ask_server('gO')
  -- The server lists `shelf.frotz` once for each line that sets it.
  t.eq('the symbols that are listed', { 'fred', 'plugh', 'shelf', 'shelf.frotz' }, function()
    return vim.fn.uniq(vim.tbl_map(function(row)
      return row:match('^%S+')
    end, listed() or {}))
  end)
end)

t.check('gW searches the symbols of the workspace for what is typed', function()
  open_lua_at(1, 'plugh')
  type_keys('gWplugh')
  -- The server also finds names like it in Neovim's own Lua files.
  t.wait('plugh of find/plugh.lua to be listed', function()
    return vim.iter(rows() or {}):any(function(row)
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
  -- The solution of a challenge of the editing quiz.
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

-- What stays
--
-- Telescope took the place of a picker from mini.nvim, and three git lists
-- went with that picker. What stood beside them is as it was: the text
-- objects that the picker's companion module makes, and the git keys that
-- open no list.

t.files({
  ['find/zork.txt'] = 'shelf:\n  cost 42 each\n  made of oak\nend\n',
  -- A merge conflict, as git writes one with the diff3 conflict style.
  ['find/clash.txt'] = table.concat({
    'before',
    '<<<<<<< HEAD',
    'mine',
    '||||||| base',
    'old',
    '=======',
    'theirs',
    '>>>>>>> branch',
    'after',
    '',
  }, '\n'),
  -- A file of a git repository beside the project. The checks make the
  -- repository, with one commit by Zork that adds the file.
  ['../grue/poem.txt'] = 'one\ntwo\nthree\n',
  -- A stand-in for lazygit. It says in which directory it was started and
  -- with which config file, and then runs until its terminal is closed. It
  -- has no config of its own.
  ['../grue-tools/lazygit'] = table.concat({
    '#!/bin/sh',
    'if [ "$1" = --print-config-dir ]; then',
    '  echo /nowhere',
    '  exit',
    'fi',
    'printf "in %s\\n" "$(basename "$(pwd -P)")"',
    'printf "%s %s\\n" "$1" "${2##*/}"',
    'read -r line',
    '',
  }, '\n'),
})

t.check('After a or i, B, D, I, L and N are text objects', function()
  local buf = t.open('find/zork.txt')
  local namespace = vim.api.nvim_create_namespace('check-find')
  local diagnostic = { lnum = 1, col = 2, end_lnum = 1, end_col = 9, message = 'Too dear' }
  vim.diagnostic.set(namespace, buf, { diagnostic })
  t.cleanup(function()
    vim.diagnostic.reset(namespace, buf)
  end)
  -- What is selected with the cursor on the 42: the number, the line
  -- without and with its indent, the lines that are indented alike without
  -- and with the lines around them, the diagnostic, the buffer.
  local selected = {
    iN = { '42' },
    iL = { 'cost 42 each' },
    aL = { '  cost 42 each' },
    iI = { 'cost 42 each', '  made of oak' },
    aI = { 'shelf:', '  cost 42 each', '  made of oak', 'end' },
    iD = { 'cost 42' },
    iB = { 'shelf:', '  cost 42 each', '  made of oak', 'end' },
  }
  for object, text in pairs(selected) do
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

t.check('A conflict is labelled, and the <leader>gc keys keep a part of it', function()
  local buf = t.open('find/clash.txt')
  -- The text at the end of a line that is not text of the file.
  local labels = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    if mark[4].virt_text_pos == 'eol' then
      labels[mark[2] + 1] = mark[4].virt_text[1][1]
    end
  end
  t.eq('the labels', { [2] = ' (Current)', [4] = ' (Ancestor)', [8] = ' (Incoming)' }, labels)

  local kept = {
    ['<leader>gcc'] = { 'before', 'mine', 'after' },
    ['<leader>gci'] = { 'before', 'theirs', 'after' },
    ['<leader>gcb'] = { 'before', 'mine', 'theirs', 'after' },
    ['<leader>gca'] = { 'before', 'old', 'after' },
  }
  for key, text in pairs(kept) do
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    type_keys(key)
    t.eq('the text after ' .. key, text, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    -- The file as it is on disk again.
    vim.cmd('silent edit!')
  end
end)

-- The conflict keys that are mapped for this buffer alone.
local function conflict_keys(buf)
  local keys = {}
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
    keys[#keys + 1] = map.lhs:match('^ (gc%a)$')
  end
  table.sort(keys)
  return keys
end

t.check('Only a buffer with a conflict has the <leader>gc keys', function()
  t.eq('the keys of a file without one', {}, conflict_keys(t.open('find/thud.txt')))
  local keys = conflict_keys(t.open('find/clash.txt'))
  t.eq('the keys of a file with one', { 'gca', 'gcb', 'gcc', 'gci' }, keys)
end)

-- Opens the file of the git repository, which the first call makes. Skips
-- the check where there is no git.
local function open_poem()
  t.need('git')
  local repo = t.path('../grue')
  if not vim.uv.fs_stat(vim.fs.joinpath(repo, '.git')) then
    for _, command in ipairs({
      { 'init', '--quiet' },
      { 'add', 'poem.txt' },
      { 'commit', '--quiet', '--message', 'Add a poem' },
    }) do
      -- Plain git, whatever it is set up to do on this machine.
      local plain = { 'git', '-c', 'user.name=Zork', '-c', 'user.email=zork@example.com' }
      vim.list_extend(plain, { '-c', 'commit.gpgsign=false' })
      local done = vim
        .system(vim.list_extend(plain, command), {
          cwd = repo,
          text = true,
          env = { GIT_CONFIG_GLOBAL = '/dev/null', GIT_CONFIG_SYSTEM = '/dev/null' },
        })
        :wait()
      if done.code ~= 0 then
        error(('git %s failed: %s'):format(command[1], done.stderr), 0)
      end
    end
  end
  -- The working directory follows the repository of the file. The checks
  -- that come after need it to be the project again.
  local project = vim.fn.getcwd()
  t.cleanup(function()
    vim.fn.chdir(project)
  end)
  local buf = t.open('../grue/poem.txt')
  t.eq('the working directory', repo, vim.fn.getcwd)
  return buf
end

-- The windows that are side by side, which leaves out the floats.
local function splits()
  return vim.tbl_filter(function(win)
    return vim.api.nvim_win_get_config(win).relative == ''
  end, vim.api.nvim_list_wins())
end

t.check('<leader>gb shows at the end of a line who changed it last', function()
  local buf = open_poem()
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  type_keys('<leader>gb')
  -- Between the two is how long ago it was.
  t.eq('who changed the second line, and with which commit', { 'Zork', 'Add a poem' }, function()
    local found = {}
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { 1, 0 }, { 1, -1 }, { details = true })
    for _, mark in ipairs(marks) do
      if mark[4].virt_text_pos == 'eol' then
        found = { mark[4].virt_text[1][1]:match('^  (.-), .- · (.*)$') }
      end
    end
    return found
  end)
end)

t.check('<leader>gB shows beside the file who changed each line last', function()
  open_poem()
  local file = vim.api.nvim_get_current_win()
  type_keys('<leader>gB')
  t.cleanup(function()
    vim.cmd('silent! only')
  end)
  -- A row is the commit's hash, its author and its date.
  t.eq('who changed the three lines', { 'Zork', 'Zork', 'Zork' }, function()
    local beside = vim.tbl_filter(function(win)
      return win ~= file
    end, splits())[1]
    local rows = beside
      and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(beside), 0, -1, false)
    return vim.tbl_map(function(row)
      return row:match('^%x%x%x%x%x%x%x%x (.*) %d%d%d%d%-%d%d%-%d%d$')
    end, rows or {})
  end)
  -- The key that shows it hides it.
  type_keys('<leader>gB')
  t.eq('the windows that are left', { file }, splits())
end)

t.check('<leader>go shows the line that git has above a changed line', function()
  local buf = open_poem()
  t.cleanup(function()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd('silent edit!')
    end)
  end)
  type_keys('ggcwuno<Esc>')
  -- The lines that are drawn above the first line and are not text of the
  -- file. They are drawn when the screen is, and here there is no screen.
  local function above()
    vim.cmd.redraw()
    local lines = {}
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { 0, 0 }, { 0, -1 }, { details = true })
    for _, mark in ipairs(marks) do
      for _, line in ipairs(mark[4].virt_lines or {}) do
        local text = vim.tbl_map(function(chunk)
          return chunk[1]
        end, line)
        lines[#lines + 1] = vim.trim(table.concat(text))
      end
    end
    return lines
  end
  type_keys('<leader>go')
  t.eq('the lines above the changed line', { 'one' }, above)
  type_keys('<leader>go')
  t.eq('the lines above it once the overlay is off', {}, above)
end)

t.check('<leader>gs shows the history of the line under the cursor', function()
  open_poem()
  local file = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  type_keys('<leader>gs')
  t.cleanup(function()
    vim.api.nvim_set_current_win(file)
    vim.cmd('silent! only')
  end)
  t.wait('a second window', function()
    return #splits() == 2
  end)
  t.eq('the filetype of what it shows', 'git', vim.bo.filetype)
  local shown = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  t.eq('whether the commit is shown', true, vim.list_contains(shown, '    Add a poem'))
  t.eq('whether the line it added is shown', true, vim.list_contains(shown, '+two'))
end)

t.check('<leader>gg opens lazygit in a float, in the repository of the file', function()
  open_poem()
  local file = vim.api.nvim_get_current_win()
  t.set(vim.env, 'PATH', t.path('../grue-tools') .. ':' .. vim.env.PATH)
  type_keys('<leader>gg')
  local float, terminal = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  t.cleanup(function()
    if float ~= file and vim.api.nvim_win_is_valid(float) then
      vim.api.nvim_win_close(float, true)
    end
  end)
  t.eq('whether lazygit is in a float', true, vim.api.nvim_win_get_config(float).relative ~= '')
  t.eq('what lazygit says', { 'in grue', '--use-config-file lazygit.yml' }, function()
    return vim.tbl_filter(function(line)
      return line ~= ''
    end, vim.api.nvim_buf_get_lines(terminal, 0, -1, false))
  end)
  -- Closing the float by hand ends lazygit.
  type_keys('<Cmd>close<CR>')
  t.eq('the window that typing goes to', file, vim.api.nvim_get_current_win)
  t.eq('whether lazygit is still running', false, function()
    return vim.api.nvim_buf_is_valid(terminal)
  end)
end)

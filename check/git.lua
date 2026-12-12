local t = ...

-- What Neovim does for git inside a buffer. Lists of git are left to lazygit:
-- check/find.lua has the three keys that went with them.

t.files({
  -- A merge conflict, as git writes one with the diff3 conflict style.
  ['git/clash.txt'] = table.concat({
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
  ['git/calm.txt'] = 'A file without a conflict.\n',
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

-- Types keys as a person would, mappings included.
local function type_keys(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- Conflicts

t.check('A conflict is labelled, and the <leader>gc keys keep a part of it', function()
  local buf = t.open('git/clash.txt')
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
  t.eq('the keys of a file without one', {}, conflict_keys(t.open('git/calm.txt')))
  -- The other git keys are there in every buffer.
  for _, key in ipairs({ '<leader>go', '<leader>gs', '<leader>gg', '<leader>gb', '<leader>gB' }) do
    t.eq('whether ' .. key .. ' is mapped', true, vim.fn.maparg(key, 'n') ~= '')
  end
  t.eq('whether <leader>gs is mapped for a selection', true, vim.fn.maparg('<leader>gs', 'x') ~= '')
  local keys = conflict_keys(t.open('git/clash.txt'))
  t.eq('the keys of a file with one', { 'gca', 'gcb', 'gcc', 'gci' }, keys)
end)

t.check('Pasting a conflict adds its keys and resolving it removes them', function()
  local buf = t.open('git/calm.txt')
  t.cleanup(function()
    vim.cmd('silent edit!')
  end)
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, vim.fn.readfile(t.path('git/clash.txt')))
  vim.api.nvim_exec_autocmds('InsertLeave', { buffer = buf })
  t.eq('the keys after pasting', { 'gca', 'gcb', 'gcc', 'gci' }, function()
    return conflict_keys(buf)
  end)
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  type_keys('<leader>gcc')
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = buf })
  t.eq('the keys after resolving', {}, function()
    return conflict_keys(buf)
  end)
end)

-- A file of a repository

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
  -- A line is the commit's hash, its author and its date.
  t.eq('who changed the three lines', { 'Zork', 'Zork', 'Zork' }, function()
    local beside = vim.tbl_filter(function(win)
      return win ~= file
    end, splits())[1]
    local lines = beside
      and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(beside), 0, -1, false)
    return vim.tbl_map(function(line)
      return line:match('^%x%x%x%x%x%x%x%x (.*) %d%d%d%d%-%d%d%-%d%d$')
    end, lines or {})
  end)
  -- The key that shows it hides it.
  type_keys('<leader>gB')
  t.eq('the windows that are left', { file }, splits())
end)

t.check('Editing closes stale blame and restores the window bindings', function()
  local buf = open_poem()
  local file = vim.api.nvim_get_current_win()
  t.set(vim.wo[file][0], 'scrollbind', true)
  t.set(vim.wo[file][0], 'cursorbind', false)
  t.cleanup(function()
    vim.cmd('silent! only')
    vim.cmd('silent edit!')
  end)
  type_keys('<leader>gB')
  t.wait('the blame split', function()
    return #splits() == 2
  end)
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, { 'new line' })
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = buf })
  t.eq('the windows after an edit', { file }, splits())
  t.eq('the original scroll binding', true, vim.wo[file][0].scrollbind)
  t.eq('the original cursor binding', false, vim.wo[file][0].cursorbind)
end)

t.check('Switching buffers leaves no blame bindings behind', function()
  local buf = open_poem()
  local file = vim.api.nvim_get_current_win()
  t.set(vim.wo[file][0], 'scrollbind', false)
  t.set(vim.wo[file][0], 'cursorbind', true)
  type_keys('<leader>gB')
  t.wait('the blame split', function()
    return #splits() == 2
  end)
  vim.cmd.enew()
  t.eq('the windows after switching buffers', { file }, splits)
  vim.api.nvim_set_current_buf(buf)
  t.eq('the scroll binding on return', false, vim.wo[file][0].scrollbind)
  t.eq('the cursor binding on return', true, vim.wo[file][0].cursorbind)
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

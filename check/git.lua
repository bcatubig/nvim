local t = ...

-- What Neovim does for git inside a buffer, and what it starts lazygit with
-- for the rest. Lists of git are left to lazygit: check/find.lua has the
-- three keys that went with them.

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
  -- A stand-in for lazygit. It says in which directory it was started, with
  -- which config file and with what after that, and then runs until its
  -- terminal is closed.
  ['../grue-tools/lazygit'] = table.concat({
    '#!/bin/sh',
    'printf "in %s\\n" "$(basename "$(pwd -P)")"',
    'printf "%s %s\\n" "$1" "${2##*/}"',
    'shift 2',
    'if [ $# -gt 0 ]; then',
    '  printf "%s\\n" "$*"',
    'fi',
    'read -r line',
    '',
  }, '\n'),
})

-- Types keys as a person would, mappings included.
local function type_keys(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- The text at the end of lines that is not text of the file, by line number.
local function after_lines(buf)
  local texts = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    if mark[4].virt_text_pos == 'eol' then
      texts[mark[2] + 1] = mark[4].virt_text[1][1]
    end
  end
  return texts
end

-- Conflicts

local labels = { [2] = ' (Current)', [4] = ' (Ancestor)', [8] = ' (Incoming)' }

t.check('A conflict is labelled, and the <leader>gc keys keep a part of it', function()
  local buf = t.open('git/clash.txt')
  t.eq('the labels', labels, after_lines(buf))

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

t.check('The <leader>gc keys of a file without a conflict say that there is none', function()
  local buf = t.open('git/calm.txt')
  t.cleanup(function()
    vim.cmd('silent edit!')
  end)
  local said = t.notified()
  for _, key in ipairs({ '<leader>gcc', '<leader>gci', '<leader>gcb', '<leader>gca' }) do
    type_keys(key)
  end
  local none = 'No conflict under the cursor'
  t.eq('what the four keys say', { none, none, none, none }, said)
  t.eq('the text', { 'A file without a conflict.' }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  -- The other git keys are there in every buffer too.
  for _, key in ipairs({ '<leader>go', '<leader>gs', '<leader>gg', '<leader>gb' }) do
    t.eq('whether ' .. key .. ' is mapped', true, vim.fn.maparg(key, 'n') ~= '')
  end
  t.eq('whether <leader>gs is mapped for a selection', true, vim.fn.maparg('<leader>gs', 'x') ~= '')
end)

t.check('A pasted conflict is labelled, and no longer once it is resolved', function()
  local buf = t.open('git/calm.txt')
  t.cleanup(function()
    vim.cmd('silent edit!')
  end)
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, vim.fn.readfile(t.path('git/clash.txt')))
  vim.api.nvim_exec_autocmds('InsertLeave', { buffer = buf })
  t.eq('the labels after pasting', labels, function()
    return after_lines(buf)
  end)
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  type_keys('<leader>gcc')
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = buf })
  t.eq('the labels after resolving', {}, function()
    return after_lines(buf)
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

t.check('<leader>gb shows at the end of a line who changed it last', function()
  local buf = open_poem()
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  type_keys('<leader>gb')
  -- Between the two is how long ago it was.
  t.eq('who changed the second line, and with which commit', { 'Zork', 'Add a poem' }, function()
    return { (after_lines(buf)[2] or ''):match('^  (.-), .- · (.*)$') }
  end)
end)

t.check('<leader>gb says of a new file in a new folder that it is not committed yet', function()
  open_poem()
  local buf = t.open('../grue/drafts/draft.txt')
  type_keys('<leader>gb')
  t.eq('what is after the line', '  Not committed yet', function()
    return after_lines(buf)[1]
  end)
end)

t.check('<leader>gb says of a file outside a repository that it is in none', function()
  t.need('git')
  t.open('git/calm.txt')
  local said = t.notified()
  type_keys('<leader>gb')
  t.eq('what it says', { 'Not in a git repository' }, said)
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

-- Lazygit
--
-- The checks use a stand-in that is first on PATH. The real one must be
-- 0.68.0 or newer for the options it is given.

-- Types the keys that open lazygit, with the stand-in in its place, and
-- checks what the stand-in says after the directory it was started in and
-- the config file it was given. Returns the float's window and its terminal.
local function open_lazygit(keys, said)
  local file = vim.api.nvim_get_current_win()
  t.set(vim.env, 'PATH', t.path('../grue-tools') .. ':' .. vim.env.PATH)
  type_keys(keys)
  local float, terminal = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  t.cleanup(function()
    if float ~= file and vim.api.nvim_win_is_valid(float) then
      vim.api.nvim_win_close(float, true)
    end
  end)
  t.eq('whether lazygit is in a float', true, vim.api.nvim_win_get_config(float).relative ~= '')
  local expected = { 'in grue', '--override-config-file lazygit.yml' }
  t.eq('what lazygit says', vim.list_extend(expected, said), function()
    return vim.tbl_filter(function(line)
      return line ~= ''
    end, vim.api.nvim_buf_get_lines(terminal, 0, -1, false))
  end)
  return float, terminal
end

t.check('<leader>gg opens lazygit in a float, in the repository of the file', function()
  open_poem()
  local file = vim.api.nvim_get_current_win()
  local _, terminal = open_lazygit('<leader>gg', {})
  -- Closing the float by hand ends lazygit.
  type_keys('<Cmd>close<CR>')
  t.eq('the window that typing goes to', file, vim.api.nvim_get_current_win)
  t.eq('whether lazygit is still running', false, function()
    return vim.api.nvim_buf_is_valid(terminal)
  end)
end)

t.check('<leader>gs opens lazygit on the history of the line under the cursor', function()
  open_poem()
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  open_lazygit('<leader>gs', { '--filter poem.txt --line-range 2,2' })
end)

t.check('<leader>gb on a line that shows its blame opens lazygit on that commit', function()
  local buf = open_poem()
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  type_keys('<leader>gb')
  t.wait('the blame of the second line', function()
    return after_lines(buf)[2]
  end)
  open_lazygit('<leader>gb', { '--blame poem.txt:2' })
  t.eq('the blame of the second line once lazygit is open', nil, after_lines(buf)[2])
end)

t.check('<leader>gs opens lazygit on the history of the selected lines', function()
  open_poem()
  -- Selected from the last line up.
  local float = open_lazygit('GVk<leader>gs', { '--filter poem.txt --line-range 2,3' })
  vim.api.nvim_win_close(float, true)
  t.eq('the mode once lazygit is closed', 'n', function()
    return vim.fn.mode()
  end)
end)

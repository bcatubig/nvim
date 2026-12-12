local t = ...

t.files({
  ['../debug/answer.py'] = table.concat({
    'def double(n):',
    '    return n * 2',
    '',
    '',
    'answer = double(21)',
    'print("the answer is", answer)',
    'print("its half is", answer // 2)',
    '',
  }, '\n'),
  ['../debug/.venv/bin/python'] = '#!/bin/sh\nexec python3 "$@"\n',
})

-- Every check here needs `python3`, which runs the program, and debugpy,
-- which Mason installs only where `python3` is.
local function need_debugger()
  t.need('python3')
  t.need('debugpy-adapter')
end

-- Types keys in the window that is shown.
local function press(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- Types keys one at a time, as a person does. Only keys that arrive like
-- this pass through the key hints. Keys that arrive together, as those of
-- `press` do, go straight to what they are mapped to.
--
-- A `<leader>` at the start brings the key hints up, and they are given the
-- keys after it as they ask for the next key. Keys without one are for key
-- hints that are up already: after a step key they go on waiting for a debug
-- key.
local function type_keys(keys)
  local leader, others = keys:match('^(<leader>)(.+)$')
  -- The key hints start to wait a moment after the step key was handled.
  t.idle()
  -- A key that the hints do not take is typed in the editor, where `o` leaves
  -- Neovim waiting for text. An `<Esc>` then ends the wait, so that the check
  -- fails and does not go on for ever.
  local typing = true
  vim.defer_fn(function()
    if typing then
      vim.api.nvim_input('<Esc>')
    end
  end, 5000)
  -- The keys for the hints are left where the hints look for the next key.
  -- Then the leader is typed, or nothing: either way the hints are run, and
  -- that returns once they have had all their keys.
  vim.api.nvim_input(others or keys)
  vim.api.nvim_feedkeys(vim.keycode(leader or ''), 'mx!', false)
  typing = false
end

-- The signs the debugger has placed in a buffer, as the lines each sign is
-- on: `DapBreakpoint` for a breakpoint, `DapStopped` for the line the program
-- is stopped at.
local function signs(buf)
  local lines = {}
  for _, sign in ipairs(vim.fn.sign_getplaced(buf, { group = '*' })[1].signs) do
    lines[sign.name] = lines[sign.name] or {}
    table.insert(lines[sign.name], sign.lnum)
  end
  return lines
end

-- The panels, by the filetype of what each one shows.
local panels = {
  'dap-repl',
  'dapui_breakpoints',
  'dapui_console',
  'dapui_scopes',
  'dapui_stacks',
  'dapui_watches',
}

-- The panels that are shown.
local function shown_panels()
  local shown = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local filetype = vim.bo[vim.api.nvim_win_get_buf(win)].filetype
    if vim.list_contains(panels, filetype) then
      shown[#shown + 1] = filetype
    end
  end
  table.sort(shown)
  return shown
end

-- The buffer of the panel that shows this filetype, if that panel is shown.
local function panel(filetype)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == filetype then
      return buf
    end
  end
end

-- The text of the panel that shows this filetype.
local function panel_lines(filetype)
  local buf = panel(filetype)
  return buf and vim.api.nvim_buf_get_lines(buf, 0, -1, false) or {}
end

-- What the output panel says of how the program ended: Neovim puts
-- `[Process exited 0]` below the output of a program that is over, with the
-- status the program ended with. The text is drawn in the panel and is not
-- one of its lines. Nil while the program runs.
local function exit_message()
  local buf = panel('dapui_console')
  local marks = buf and vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true }) or {}
  for _, mark in ipairs(marks) do
    local text = mark[4].virt_text and mark[4].virt_text[1][1]
    if text and vim.startswith(text, '[Process exited ') then
      return text
    end
  end
end

-- The floating window that shows this filetype, if one is open.
local function float(filetype)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local floats = vim.api.nvim_win_get_config(win).relative ~= ''
    if floats and vim.bo[vim.api.nvim_win_get_buf(win)].filetype == filetype then
      return win
    end
  end
end

-- Types `b` in the middle of the first name in the program, and fails unless
-- that moves the cursor to the start of the name and does nothing else. Key
-- hints that wait for a debug key take it for the breakpoint key, and the
-- line gets a breakpoint.
local function b_must_only_move(buf)
  vim.api.nvim_win_set_cursor(0, { 1, 6 })
  local before = signs(buf)
  press('b')
  t.eq('the signs of the debugger after `b`', before, signs(buf))
  t.eq('the column the cursor is in after `b`', 4, vim.api.nvim_win_get_cursor(0)[2])
end

-- Whether the program that was started has ended, by what shows it: no line
-- is marked as the one it is stopped at, and the output panel says that it
-- is over. The debug session ends a moment before the panel says so. Where
-- there is no output panel, no program was started.
local function ended()
  local stopped = vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
    return signs(buf).DapStopped ~= nil
  end)
  return not stopped and (exit_message() ~= nil or not panel('dapui_console'))
end

-- Takes Neovim to the project of the program and the tests, where it stays
-- until the check ends. The debugger takes the interpreter from a `.venv` in
-- the working directory and, failing that, from a `.venv` in the root of any
-- language server that is running. The project of the other checks has a
-- `.venv` without an interpreter in it.
--
-- The checks that follow run in the same Neovim, so when the check ends the
-- program is stopped, and the breakpoints and the panels are taken away.
local function enter_debug_project()
  local cwd = vim.fn.getcwd()
  vim.cmd.cd(t.path('../debug'))
  t.cleanup(function()
    vim.cmd.cd(cwd)
  end)
  t.cleanup(function()
    require('dap').terminate()
    t.wait('the program to end', ended)
    require('dap').clear_breakpoints()
    require('dapui').close()
  end)
end

-- Presses the start key in a program that is stopped, which continues it,
-- and leaves the key hints: they stay on the debug keys after it.
local function continue()
  press('<leader>dc')
  type_keys('<Esc>')
end

-- Opens the program with a breakpoint on a line, presses the start key and
-- picks the target that runs the current file. Fails unless the program then
-- stops on that line. Returns the program's buffer.
local function start(line)
  enter_debug_project()
  local buf = t.open('../debug/answer.py')

  vim.api.nvim_win_set_cursor(0, { line, 0 })
  press('<leader>db')
  -- The start key offers its targets in a menu.
  local offered = {}
  t.set(vim.ui, 'select', function(targets, opts, on_choice)
    offered = vim.tbl_map(opts.format_item, targets)
    on_choice(targets[vim.fn.index(offered, 'file') + 1])
  end)
  press('<leader>dc')
  if not vim.list_contains(offered, 'file') then
    error('the start key did not offer the target `file`, but ' .. vim.inspect(offered), 0)
  end
  t.eq('the line the program is stopped at', { line }, function()
    return signs(buf).DapStopped
  end)
  return buf
end

t.check('The debug adapter is the copy that Mason installed', function()
  need_debugger()
  -- Mason links the programs it has installed here, and Neovim looks here
  -- first.
  local mason_bin = vim.fs.normalize(vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin'))
  local found = vim.fs.normalize(vim.fn.exepath('debugpy-adapter'))
  t.eq('the debugpy-adapter that Neovim runs', vim.fs.joinpath(mason_bin, 'debugpy-adapter'), found)
end)

t.check('The breakpoint key places a breakpoint sign, and takes it away again', function()
  need_debugger()
  local buf = t.open('../debug/answer.py')
  vim.api.nvim_win_set_cursor(0, { 5, 0 })

  press('<leader>db')
  t.eq('the signs of the debugger', { DapBreakpoint = { 5 } }, signs(buf))
  press('<leader>db')
  t.eq('the signs of the debugger after the key is pressed again', {}, signs(buf))
end)

t.check('Starting the current file stops at a breakpoint, with the panels open', function()
  need_debugger()
  local buf = start(5)

  t.eq('the signs of the debugger', { DapBreakpoint = { 5 }, DapStopped = { 5 } }, signs(buf))
  t.eq('the panels that are open', panels, shown_panels)
end)

t.check('After the program has run to its end, the panels are still open', function()
  need_debugger()
  start(5)

  continue()
  t.wait('the program to end', ended)
  t.eq('the panels that are open', panels, shown_panels())
  local printed = vim.list_contains(panel_lines('dapui_console'), 'the answer is 42')
  t.eq('whether the output panel shows what the program printed', true, printed)
  t.eq('what the output panel says of how the program ended', '[Process exited 0]', exit_message())
end)

t.check('The stop key ends the session before the program has run to its end', function()
  need_debugger()
  local buf = start(5)

  press('<leader>dq')
  t.eq('the line the program is stopped at after the key', nil, function()
    return signs(buf).DapStopped
  end)
  t.wait('the output panel to say that the program has ended', exit_message)
  local printed = vim.list_contains(panel_lines('dapui_console'), 'the answer is 42')
  t.eq(
    'whether the output panel shows what the program prints after the breakpoint',
    false,
    printed
  )
end)

t.check('The step over key moves the stopped line to the next line', function()
  need_debugger()
  local buf = start(5)

  press('<leader>dn')
  t.eq('the line the program is stopped at after the step', { 6 }, function()
    return signs(buf).DapStopped
  end)
end)

t.check('The step into key enters the function a line calls, the step out key leaves it', function()
  need_debugger()
  local buf = start(5)

  press('<leader>di')
  t.eq('the line the program is stopped at after the step into', { 2 }, function()
    return signs(buf).DapStopped
  end)
  press('<leader>do')
  t.eq('the line the program is stopped at after the step out', { 5 }, function()
    return signs(buf).DapStopped
  end)
end)

t.check('The run to cursor key stops at the line the cursor is on', function()
  need_debugger()
  local buf = start(5)

  vim.api.nvim_win_set_cursor(0, { 7, 0 })
  press('<leader>dh')
  t.eq('the signs of the debugger', { DapBreakpoint = { 5 }, DapStopped = { 7 } }, function()
    return signs(buf)
  end)
end)

t.check('In a session, single keys go on stepping after a step key, until `<Esc>`', function()
  need_debugger()
  local buf = start(5)
  local function stopped()
    return signs(buf).DapStopped
  end
  -- Should the check fail with the key hints waiting for a key, or with keys
  -- waiting for the key hints, both are taken away. A key that the hints did
  -- not take for a debug key was handed to the editor, and has changed the
  -- text.
  t.cleanup(function()
    t.idle()
    while vim.fn.getchar(0) ~= 0 do
    end
    vim.cmd('silent edit!')
  end)

  type_keys('<leader>di')
  t.eq('the line the program is stopped at after the step into key', { 2 }, stopped)
  type_keys('o')
  t.eq('the line the program is stopped at after `o`', { 5 }, stopped)
  type_keys('n')
  t.eq('the line the program is stopped at after `n`', { 6 }, stopped)

  -- After `<Esc>` a key is what it always is.
  type_keys('<Esc>')
  b_must_only_move(buf)

  vim.api.nvim_win_set_cursor(0, { 7, 0 })
  type_keys('<leader>dh')
  t.eq('the line the program is stopped at after the run to cursor key', { 7 }, stopped)
  -- The start key is a single key too.
  type_keys('c')
  t.wait('the program to end', ended)
end)

-- Types a key for key hints that are up, but not before the program has
-- ended: until then the hints wait for a key, as they do for a person.
local function type_key_once_ended(key)
  t.idle()
  local timer = vim.uv.new_timer()
  t.cleanup(function()
    if not timer:is_closing() then
      timer:close()
    end
  end)
  timer:start(0, 50, function()
    vim.schedule(function()
      if not timer:is_closing() and ended() then
        timer:close()
        vim.api.nvim_input(key)
      end
    end)
  end)
  vim.api.nvim_feedkeys('', 'mx!', false)
end

t.check('The start key keeps the key hints where it continues, and not where it starts', function()
  need_debugger()
  local buf = start(5)
  local function stopped()
    return signs(buf).DapStopped
  end
  -- Should the check fail with the key hints waiting for a key, or with keys
  -- waiting for the key hints, both are taken away.
  t.cleanup(function()
    t.idle()
    while vim.fn.getchar(0) ~= 0 do
    end
  end)
  -- The key has started the program. A menu of targets would be sent the keys
  -- that bring the hints back.
  b_must_only_move(buf)

  -- It continues to a second breakpoint, and the next step is a single key.
  vim.api.nvim_win_set_cursor(0, { 6, 0 })
  press('<leader>db')
  type_keys('<leader>dc')
  t.eq('the line the program is stopped at after the start key', { 6 }, stopped)
  type_keys('n')
  t.eq('the line the program is stopped at after `n`', { 7 }, stopped)

  -- It continues to the end of the program. The hints are up while the
  -- program ends, and the key then starts the program again.
  type_keys('c')
  type_key_once_ended('c')
  t.eq('the line the program is stopped at in the second run', { 5 }, stopped)
  b_must_only_move(buf)
end)

t.check('After a step key, a key that is no debug key is what it always is', function()
  need_debugger()
  local buf = start(5)
  local text = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  -- Should the check fail, text has been deleted.
  t.cleanup(function()
    vim.cmd('silent edit!')
  end)

  type_keys('<leader>dn')
  t.eq('the line the program is stopped at after the step key', { 6 }, function()
    return signs(buf).DapStopped
  end)
  -- The key hints wait for a debug key, and `j` is none. They hand it to the
  -- editor with `<leader>d` before it.
  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  type_keys('j')
  t.eq('the text of the program after `j`', text, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  t.eq('the line the cursor is on after `j`', 6, vim.api.nvim_win_get_cursor(0)[1])
  -- And it leaves the hints.
  b_must_only_move(buf)

  -- The same in visual mode, where the debug group has a key too.
  vim.cmd('normal! v')
  type_keys('<leader>dj')
  t.eq('the mode after `j`', 'v', vim.fn.mode())
  t.eq('the line the cursor is on after `j`', 2, vim.api.nvim_win_get_cursor(0)[1])
  press('<Esc>')
  t.eq('the text of the program', text, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
end)

t.check('Without a session, a step key does not leave the key hints waiting for a key', function()
  need_debugger()
  local buf = t.open('../debug/answer.py')
  -- Should the check fail, a line has a breakpoint.
  t.cleanup(require('dap').clear_breakpoints)

  type_keys('<leader>dn')
  t.idle()
  b_must_only_move(buf)
end)

t.check('A breakpoint with a condition stops the program only if the condition holds', function()
  need_debugger()
  local buf = start(5)

  -- The key asks for the condition, and is given these. The first does not
  -- hold.
  local conditions = { 'answer == 0', 'answer == 42' }
  t.set(vim.ui, 'input', function(_, on_confirm)
    on_confirm(table.remove(conditions, 1))
  end)
  vim.api.nvim_win_set_cursor(0, { 6, 0 })
  press('<leader>dB')
  vim.api.nvim_win_set_cursor(0, { 7, 0 })
  press('<leader>dB')
  local expected = { DapBreakpoint = { 5 }, DapBreakpointCondition = { 6, 7 }, DapStopped = { 5 } }
  t.eq('the signs of the debugger', expected, signs(buf))

  continue()
  t.eq('the line the program is stopped at after it continued', { 7 }, function()
    return signs(buf).DapStopped
  end)
end)

t.check('The evaluate key shows the value of the word at the cursor, or of a selection', function()
  need_debugger()
  start(7)
  -- A value is shown in a floating window. Moving the cursor closes it, and
  -- here the end of the check does.
  local function value_shown()
    local win = float('dapui_hover')
    return win and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
  end
  t.cleanup(function()
    local win = float('dapui_hover')
    if win then
      vim.api.nvim_win_close(win, true)
    end
  end)

  -- The cursor goes to the start of `answer // 2`.
  local col = vim.api.nvim_get_current_line():find('answer // 2', 1, true) - 1
  vim.api.nvim_win_set_cursor(0, { 7, col })
  press('<leader>de')
  t.eq('the value shown for the word', { 'answer int = 42' }, value_shown)

  -- In visual mode, with everything up to the closing bracket selected.
  press('vt)<leader>de<Esc>')
  t.eq('the value shown for the selection', { 'answer // 2 int = 21' }, value_shown)
end)

t.check('The panels key hides the panels and shows them again', function()
  need_debugger()
  start(5)
  t.eq('the panels that are open', panels, shown_panels)

  press('<leader>du')
  t.eq('the panels that are open after the key is pressed', {}, shown_panels())
  press('<leader>du')
  t.eq('the panels that are open after the key is pressed again', panels, shown_panels())
end)

t.check('The run last key starts the last target again, without a menu', function()
  need_debugger()
  local buf = start(5)
  continue()
  t.wait('the program to end', ended)

  -- A menu of targets would get no answer here.
  t.set(vim.ui, 'select', function() end)
  press('<leader>dl')
  t.eq('the line the program is stopped at in the second run', { 5 }, function()
    return signs(buf).DapStopped
  end)
end)

-- The nearest test. The tests are in the project of the program.
t.files({
  ['../debug/test_words.py'] = table.concat({
    'def test_upper():',
    '    word = "a".upper()',
    '    assert word == "A"',
    '',
    '',
    'class TestWords:',
    '    def test_lower(self):',
    '        word = "A".lower()',
    '        assert word == "a"',
    '',
  }, '\n'),
})

-- Skips the check unless the interpreter that would run a test has pytest.
-- Which interpreter that is, is for the debugger to say: that of an active
-- virtual environment, or else the one in the `.venv` of the working
-- directory. It is asked the way it is asked when a session starts.
--
-- This looks inside the debugger, where no one at the keyboard can look, as a
-- check otherwise must not. It decides a skip and never a pass: with it, the
-- check is not attempted with an interpreter that cannot import pytest.
local function need_pytest()
  local python
  require('dap').adapters.python(function(adapter)
    adapter.enrich_config({}, function(config)
      python = config.pythonPath
    end)
  end, { request = 'launch' })
  if not python then
    error('the debugger did not name the interpreter it runs a program with', 0)
  elseif vim.system({ python, '-c', 'import pytest' }):wait().code ~= 0 then
    t.skip(python .. ' cannot import pytest')
  end
end

-- What pytest says of a run on its last line, in the output panel: `1 passed`
-- out of `===== 1 passed in 0.01s =====`. The panel breaks a line that is
-- wider than it is into several.
local function pytest_summary()
  return table.concat(panel_lines('dapui_console')):match('= ([^=]-) in [%d.]+s =')
end

-- Presses the test key in the test that has this line, with a breakpoint on
-- the line. Fails unless the debugger stops on the line, and pytest then runs
-- that test and not the other one in the file.
local function must_debug_test(line)
  enter_debug_project()
  need_pytest()
  -- The debugger finds the test with the parser for Python.
  t.parsers('python')
  local buf = t.open('../debug/test_words.py')

  vim.api.nvim_win_set_cursor(0, { line, 0 })
  press('<leader>db')
  press('<leader>dt')
  t.eq('the signs of the debugger', { DapBreakpoint = { line }, DapStopped = { line } }, function()
    return signs(buf)
  end)

  continue()
  t.eq('what pytest says of the run in the output panel', '1 passed', pytest_summary)
  t.wait('the program to end', ended)
end

t.check('The test key debugs the test under the cursor and stops at a breakpoint in it', function()
  need_debugger()
  must_debug_test(2)
end)

t.check('The test key debugs a test that is a method of a test class', function()
  need_debugger()
  must_debug_test(8)
end)

t.check('The floating window of a value has the rounded border of the other floats', function()
  need_debugger()
  start(6)
  -- The evaluate key shows the value of the word at the cursor, `answer`, in
  -- a floating window.
  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  press('<leader>de')
  local win = t.wait('the floating window to open', function()
    return float('dapui_hover')
  end)
  local border = vim.api.nvim_win_get_config(win).border
  vim.api.nvim_win_close(win, true)

  t.eq('the border', { '╭', '─', '╮', '│', '╯', '─', '╰', '│' }, border)
end)

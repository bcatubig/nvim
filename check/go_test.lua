local t = ...

-- Packages of the Go module in go/, each with the tests of one check: a test
-- that was run keeps its sign, and the checks run in the same Neovim.
local function tests(package, failing)
  return table.concat({
    'package ' .. package,
    '',
    'import "testing"',
    '',
    'func sum(a, b int) int {',
    '\treturn a + b',
    '}',
    '',
    'func TestPasses(t *testing.T) {',
    '\tif got := sum(2, 2); got != 4 {',
    '\t\tt.Errorf("sum(2, 2) = %d, want 4", got)',
    '\t}',
    '}',
    '',
    'func TestFails(t *testing.T) {',
    '\tif got := sum(2, 2); got != ' .. (failing and '5' or '4') .. ' {',
    '\t\tt.Errorf("sum(2, 2) = %d, want 5", got)',
    '\t}',
    '}',
    '',
    '// Below the tests.',
    '',
  }, '\n')
end

t.files({
  ['go/go.mod'] = 'module example.test/check\n\ngo 1.21\n',
  ['go/main.go'] = 'package main\n\nfunc main() {}\n',
  ['go/tests/cursor/cursor_test.go'] = tests('cursor', true),
  ['go/tests/whole/whole_test.go'] = tests('whole', true),
  ['go/tests/output/output_test.go'] = tests('output', true),
  ['go/tests/stops/stops_test.go'] = tests('stops', false),
  -- A test that fails where it is run with the race detector: Go builds the
  -- first of the two files below with the detector, and the second without.
  ['go/tests/plain/plain_test.go'] = table.concat({
    'package plain',
    '',
    'import "testing"',
    '',
    'func TestRuns(t *testing.T) {',
    '\tif raceDetector {',
    '\t\tt.Error("the race detector is on")',
    '\t}',
    '}',
    '',
  }, '\n'),
  ['go/tests/plain/detector_on_test.go'] = '//go:build race\n\n'
    .. 'package plain\n\nconst raceDetector = true\n',
  ['go/tests/plain/detector_off_test.go'] = '//go:build !race\n\n'
    .. 'package plain\n\nconst raceDetector = false\n',
})

-- Every check here needs `go`, which runs the tests.
local function need_go()
  t.need('go')
end

-- Types keys in the window that is shown.
local function press(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

-- The signs in a buffer, as the lines each sign is on: `neotest_passed` and
-- `neotest_failed` for a test that was run, `DapStopped` for the line a
-- program is stopped at.
local function signs(buf)
  local lines = {}
  for _, sign in ipairs(vim.fn.sign_getplaced(buf, { group = '*' })[1].signs) do
    lines[sign.name] = lines[sign.name] or {}
    table.insert(lines[sign.name], sign.lnum)
  end
  return lines
end

-- The floating windows that show the output of a test.
local function output_windows()
  return vim.tbl_filter(function(win)
    local floats = vim.api.nvim_win_get_config(win).relative ~= ''
    return floats and vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'neotest-output'
  end, vim.api.nvim_list_wins())
end

-- Closes the windows with the output of a test when the check ends.
local function close_output_window()
  t.cleanup(function()
    for _, win in ipairs(output_windows()) do
      vim.api.nvim_win_close(win, true)
    end
  end)
end

-- Whether the output of a test, as its window shows it, says that the test
-- failed.
local function shows_failure(win)
  local shown = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
  return vim.iter(shown):any(function(line)
    return line:find('--- FAIL: TestFails', 1, true) ~= nil
  end)
end

-- Waits until the tests that were started have all ended. A test gets its
-- sign as soon as it has ended, which can be before the run has: the files
-- and folders of the tests end last.
local function wait_for_run_to_end()
  local state = require('neotest').state
  t.wait('the run to end', function()
    local adapters = state.adapter_ids()
    return #adapters > 0
      and vim.iter(adapters):all(function(adapter)
        local counts = state.status_counts(adapter)
        return counts ~= nil and counts.running == 0
      end)
  end)
  t.idle()
end

t.check('The test key runs the test under the cursor and shows how it went', function()
  need_go()
  close_output_window()
  local buf = t.open('go/tests/cursor/cursor_test.go')
  vim.api.nvim_win_set_cursor(0, { 16, 0 })

  -- The run opens a window with the output of a failed test that the cursor
  -- is on, and the window closes when the cursor next moves. So that it is
  -- not missed, its border is noted as it opens.
  local border
  local noting = vim.api.nvim_create_autocmd('FileType', {
    pattern = 'neotest-output',
    callback = function(ev)
      border = vim.api.nvim_win_get_config(vim.fn.bufwinid(ev.buf)).border
    end,
  })
  t.cleanup(function()
    vim.api.nvim_del_autocmd(noting)
  end)

  press('<leader>tt')

  -- The other test of the file was not run.
  t.eq('the lines of the tests that failed', { 15 }, function()
    return signs(buf).neotest_failed
  end)
  t.eq('the lines of the tests that passed', nil, signs(buf).neotest_passed)

  t.eq('what is reported on the line that failed', { 'sum(2, 2) = 4, want 5' }, function()
    return vim.tbl_map(function(diagnostic)
      return diagnostic.message
    end, vim.diagnostic.get(buf, { lnum = 16 }))
  end)

  t.eq(
    'the border of the window with the output',
    { '╭', '─', '╮', '│', '╯', '─', '╰', '│' },
    function()
      return border
    end
  )
end)

t.check('The package key runs every test of the package', function()
  need_go()
  close_output_window()
  local buf = t.open('go/tests/whole/whole_test.go')
  -- On a line that is in no test.
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  press('<leader>tp')

  t.eq('the lines of the tests that passed', { 9 }, function()
    return signs(buf).neotest_passed
  end)
  t.eq('the lines of the tests that failed', { 15 }, function()
    return signs(buf).neotest_failed
  end)
end)

t.check('A test is run without the race detector', function()
  need_go()
  close_output_window()
  local buf = t.open('go/tests/plain/plain_test.go')
  vim.api.nvim_win_set_cursor(0, { 6, 0 })
  press('<leader>tt')

  t.eq('the lines of the tests that passed', { 5 }, function()
    return signs(buf).neotest_passed
  end)
  t.eq('the lines of the tests that failed', nil, signs(buf).neotest_failed)
end)

t.check('The output key puts the cursor in a window with the output of the test', function()
  need_go()
  close_output_window()
  local buf = t.open('go/tests/output/output_test.go')
  -- On the line below the tests, where the keys take the test above it. A
  -- run opens a window by itself only for a failed test that the cursor is
  -- in, and it can do so a moment after the run has ended: here no window is
  -- open but the one that the output key opens.
  vim.api.nvim_win_set_cursor(0, { 21, 0 })
  press('<leader>tt')
  t.eq('the lines of the tests that failed', { 15 }, function()
    return signs(buf).neotest_failed
  end)
  t.eq('the lines of the tests that passed', nil, signs(buf).neotest_passed)
  wait_for_run_to_end()
  t.eq('the windows with the output after the run', {}, output_windows())

  press('<leader>to')
  local win = t.wait('the cursor to be in a window with the output', function()
    local current = vim.api.nvim_get_current_win()
    return vim.list_contains(output_windows(), current) and current
  end)
  t.eq('whether the window shows that the test failed', true, shows_failure(win))
  t.eq('the number of windows with the output', 1, #output_windows())

  -- Leaving the window closes it.
  vim.api.nvim_set_current_win(vim.fn.bufwinid(buf))
  t.eq('the windows with the output after the cursor has left', {}, output_windows)
end)

t.check('The debug key stops at a breakpoint in the test under the cursor', function()
  need_go()
  t.need('dlv')
  local dap = require('dap')
  -- The checks that follow run in the same Neovim, so when the check ends
  -- the test is stopped, and the breakpoint and the panels are taken away.
  t.cleanup(function()
    dap.terminate()
    t.wait('the session to end', function()
      return dap.session() == nil
    end)
    dap.clear_breakpoints()
    require('dapui').close()
  end)

  local buf = t.open('go/tests/stops/stops_test.go')
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  press('<leader>db')
  press('<leader>td')

  t.eq('the line the test is stopped at', { 10 }, function()
    return signs(buf).DapStopped
  end)
  -- The other test of the file is not run.
  t.eq('the test that is debugged', { '-test.run', '^TestPasses$' }, dap.session().config.args)
end)

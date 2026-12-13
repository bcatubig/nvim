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
  ['go/tests/whole/other_test.go'] = [[
package whole

import "testing"

func TestOther(t *testing.T) {}
]],
  ['go/tests/whole/child/child_test.go'] = [[
package child

import (
	"os"
	"testing"
)

func TestChild(t *testing.T) {
	if err := os.WriteFile("ran", nil, 0600); err != nil {
		t.Fatal(err)
	}
}
]],
  ['../standalone/example_test.go'] = tests('standalone', false),
  ['go/tests/output/output_test.go'] = tests('output', true),
  ['go/tests/stops/stops_test.go'] = [[
package stops

import (
	"os"
	"testing"
)

func TestSelected(t *testing.T) {
	if err := os.WriteFile("selected", nil, 0600); err != nil {
		t.Fatal(err)
	}
}

func TestOther(t *testing.T) {
	if err := os.WriteFile("other", nil, 0600); err != nil {
		t.Fatal(err)
	}
}
]],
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

-- Types keys in the window that is shown.
local function press(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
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
  t.need('go')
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
    return t.signs(buf).neotest_failed
  end)
  t.eq('the lines of the tests that passed', nil, t.signs(buf).neotest_passed)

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

t.check('The package key runs all files in the package and skips child packages', function()
  t.need('go')
  close_output_window()
  local other = t.open('go/tests/whole/other_test.go')
  local child = t.open('go/tests/whole/child/child_test.go')
  local buf = t.open('go/tests/whole/whole_test.go')
  -- On a line that is in no test.
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  press('<leader>tp')

  t.eq('the lines of the tests that passed', { 9 }, function()
    return t.signs(buf).neotest_passed
  end)
  t.eq('the lines of the tests that failed', { 15 }, function()
    return t.signs(buf).neotest_failed
  end)
  wait_for_run_to_end()
  t.eq('the test in the second file', { 5 }, function()
    return t.signs(other).neotest_passed
  end)
  t.eq('whether the child package ran', 0, vim.fn.filereadable(t.path('go/tests/whole/child/ran')))
  -- The test is still marked as discovered and unrun.
  t.eq('the unrun test in the child package', { 8 }, function()
    return t.signs(child).neotest_test
  end)
end)

t.check('The package key reports a missing Go module', function()
  t.need('go')
  t.open('../standalone/example_test.go')
  local notified = t.notified()
  press('<leader>tp')
  t.wait('a message about the missing go.mod', function()
    return vim.list_contains(notified(), 'No go.mod found for this file')
  end)
end)

t.check('A test is run without the race detector', function()
  t.need('go')
  close_output_window()
  local buf = t.open('go/tests/plain/plain_test.go')
  vim.api.nvim_win_set_cursor(0, { 6, 0 })
  press('<leader>tt')

  t.eq('the lines of the tests that passed', { 5 }, function()
    return t.signs(buf).neotest_passed
  end)
  t.eq('the lines of the tests that failed', nil, t.signs(buf).neotest_failed)
end)

t.check('The output key puts the cursor in a window with the output of the test', function()
  t.need('go')
  close_output_window()
  local buf = t.open('go/tests/output/output_test.go')
  -- On the line below the tests, where the keys take the test above it. A
  -- run opens a window by itself only for a failed test that the cursor is
  -- in, and it can do so a moment after the run has ended: here no window is
  -- open but the one that the output key opens.
  vim.api.nvim_win_set_cursor(0, { 21, 0 })
  press('<leader>tt')
  t.eq('the lines of the tests that failed', { 15 }, function()
    return t.signs(buf).neotest_failed
  end)
  t.eq('the lines of the tests that passed', nil, t.signs(buf).neotest_passed)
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
  t.need('go')
  t.need('dlv')
  t.cleanup_debugger()

  local buf = t.open('go/tests/stops/stops_test.go')
  vim.api.nvim_win_set_cursor(0, { 9, 0 })
  press('<leader>db')
  press('<leader>td')

  t.eq('the line the test is stopped at', { 9 }, function()
    return t.signs(buf).DapStopped
  end)
  local dap = require('dap')
  dap.continue()
  t.wait('the debug session to end', function()
    return dap.session() == nil
  end)
  t.eq('whether the selected test ran', 1, vim.fn.filereadable(t.path('go/tests/stops/selected')))
  t.eq('whether the other test ran', 0, vim.fn.filereadable(t.path('go/tests/stops/other')))
end)

local t = ...

-- A Go module beside the project, with a program to debug. The keys and the
-- panels of the debugger are checked in debug.lua, on a Python program: they
-- are the same for every language.
t.files({
  ['../go_debug/go.mod'] = 'module example.test/debug\n\ngo 1.21\n',
  ['../go_debug/main.go'] = table.concat({
    'package main',
    '',
    'import "fmt"',
    '',
    'func double(n int) int {',
    '\treturn n * 2',
    '}',
    '',
    'func main() {',
    '\tanswer := double(21)',
    '\tfmt.Println("the answer is", answer)',
    '}',
    '',
  }, '\n'),
})

-- Every check here needs `go`, which builds the program, and delve, which
-- Mason installs only where `go` is.
local function need_debugger()
  t.need('go')
  t.need('dlv')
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

t.check('The Go debug adapter is the copy that Mason installed', function()
  need_debugger()
  -- Mason links the programs it has installed here, and Neovim looks here
  -- first.
  local mason_bin = vim.fs.normalize(vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin'))
  local found = vim.fs.normalize(vim.fn.exepath('dlv'))
  t.eq('the dlv that Neovim runs', vim.fs.joinpath(mason_bin, 'dlv'), found)
end)

t.check('Starting a Go program stops at a breakpoint, with the panels open', function()
  need_debugger()
  local dap = require('dap')
  -- The checks that follow run in the same Neovim, so when the check ends
  -- the program is stopped, and the breakpoint and the panels are taken away.
  t.cleanup(function()
    dap.terminate()
    t.wait('the session to end', function()
      return dap.session() == nil
    end)
    dap.clear_breakpoints()
    require('dapui').close()
  end)

  local buf = t.open('../go_debug/main.go')
  vim.api.nvim_win_set_cursor(0, { 10, 0 })
  vim.api.nvim_feedkeys(vim.keycode('<leader>db'), 'mx', false)
  -- The start key offers its targets in a menu.
  local offered = {}
  t.set(vim.ui, 'select', function(targets, opts, on_choice)
    offered = vim.tbl_map(opts.format_item, targets)
    on_choice(targets[vim.fn.index(offered, 'Debug') + 1])
  end)
  vim.api.nvim_feedkeys(vim.keycode('<leader>dc'), 'mx', false)
  if not vim.list_contains(offered, 'Debug') then
    error('the start key did not offer the target `Debug`, but ' .. vim.inspect(offered), 0)
  end

  t.eq('the signs of the debugger', { DapBreakpoint = { 10 }, DapStopped = { 10 } }, function()
    return signs(buf)
  end)
  local shown = vim.iter(vim.api.nvim_tabpage_list_wins(0)):any(function(win)
    return vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'dapui_scopes'
  end)
  t.eq('whether the panel of variables is open', true, shown)
end)

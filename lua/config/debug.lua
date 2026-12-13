-- Python, Go, Node.js and Chrome share the nvim-dap-ui panels and keys.
local map = vim.keymap.set

local dap = require('dap')
local dapui = require('dapui')

-- Every Python session runs through the debugpy that Mason installed, so a
-- project does not need debugpy of its own. The program runs with the
-- interpreter nvim-dap-python finds: that of an active virtual environment,
-- or else of a `.venv` in the working directory.
require('dap-python').setup('debugpy-adapter')
require('config.web.debug')

-- Every Go session runs through the delve that Mason installed, as `dlv`.
require('dap-go').setup()

-- Both adapters include test runners in the start menu by default.
dap.configurations.go = vim.tbl_filter(function(target)
  return target.mode ~= 'test'
end, dap.configurations.go)
dap.configurations.python = vim.tbl_filter(function(target)
  return target.module ~= 'doctest'
end, dap.configurations.python)

-- The panels: variables, breakpoints, the call stack and watches at the left,
-- a REPL and the program's output at the bottom. They open when a session
-- starts and stay open when it ends, so that the output can still be read.
-- Their floating windows get the border of the other floats: left alone,
-- nvim-dap-ui draws one of its own.
dapui.setup({ floating = { border = vim.o.winborder } })
-- The debugger hands a listener the session, which `dapui.open` would take
-- for its own options.
local function open_panels()
  dapui.open()
end
dap.listeners.before.attach.dapui_config = open_panels
dap.listeners.before.launch.dapui_config = open_panels

map('n', '<leader>db', dap.toggle_breakpoint, { desc = 'Toggle breakpoint' })
map('n', '<leader>dB', function()
  vim.ui.input({ prompt = 'Breakpoint condition: ' }, function(condition)
    -- An empty answer, or `<Esc>`, sets no breakpoint.
    if (condition or '') ~= '' then
      dap.set_breakpoint(condition)
    end
  end)
end, { desc = 'Breakpoint with a condition' })
-- Where the start key continues a stopped program it brings the key hints
-- back, as the step keys do in plugins.lua. That is decided here, as the key
-- is pressed: where it starts a program, the menu of targets would be sent
-- the keys. They are typed only in a buffer that has the hints.
map('n', '<leader>dc', function()
  local stopped = (dap.session() or {}).stopped_thread_id
  dap.continue()
  vim.schedule(function()
    if stopped and vim.fn.maparg('<leader>', 'n', false, true).buffer == 1 then
      vim.api.nvim_feedkeys(vim.keycode('<leader><Ignore>d'), 'm', false)
    end
  end)
end, { desc = 'Start or continue' })
map('n', '<leader>dl', dap.run_last, { desc = 'Run the last target again' })
-- The four keys that step. After one of them the next step is a single key:
-- the key hints, in plugins.lua, stay on the debug keys.
map('n', '<leader>dn', dap.step_over, { desc = 'Step over' })
map('n', '<leader>di', dap.step_into, { desc = 'Step into' })
map('n', '<leader>do', dap.step_out, { desc = 'Step out' })
map('n', '<leader>dh', dap.run_to_cursor, { desc = 'Run to the cursor' })
-- The word under the cursor, or a characterwise selection.
map({ 'n', 'x' }, '<leader>de', dapui.eval, { desc = 'Evaluate' })
map('n', '<leader>du', dapui.toggle, { desc = 'Toggle the panels' })
map('n', '<leader>dq', dap.terminate, { desc = 'Stop the session' })

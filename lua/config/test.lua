-- Tests: neotest, which finds the tests of a file, runs them and shows what
-- came of each. Go is the only language set up, through neotest-golang, and
-- nothing in the keys is specific to it.
--
-- A test that was run gets a sign beside it, passed or failed. A failed one
-- also gets its message as a diagnostic on the line that failed, and a
-- window with its output if the cursor is on it when the run ends.
local map = vim.keymap.set

local neotest = require('neotest')

neotest.setup({
  adapters = {
    -- Runs a Go test with `go test`. To debug one it uses nvim-dap-go and
    -- delve, which are set up in debug.lua.
    require('neotest-golang')({
      -- Left alone, it also passes `-race`. On Linux the race detector needs
      -- a C compiler, and without one no test would run. `-count=1` runs a
      -- test again where Go would repeat the result of the last run.
      go_test_args = { '-v', '-count=1' },
    }),
  },
})

map('n', '<leader>tt', function()
  neotest.run.run()
end, { desc = 'Run the test under the cursor' })
map('n', '<leader>tp', function()
  -- In Go, the folder of a file is its package.
  neotest.run.run(vim.fn.expand('%:p:h'))
end, { desc = 'Run the tests of the package' })
-- Stops at a breakpoint in the test: the debug keys take it from there.
map('n', '<leader>td', function()
  neotest.run.run({ suite = false, strategy = 'dap' })
end, { desc = 'Debug the test under the cursor' })
-- In a window of its own, with the cursor in it. Leaving the window closes it.
map('n', '<leader>to', function()
  neotest.output.open({ enter = true, auto_close = true })
end, { desc = 'Show the output of the test' })

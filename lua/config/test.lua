-- Go tests run through neotest-golang and debug through nvim-dap-go.
--
-- A test that was run gets a sign beside it, passed or failed. A failed one
-- also gets its message as a diagnostic on the line that failed, and a
-- window with its output if the cursor is on it when the run ends.
local map = vim.keymap.set

local neotest = require('neotest')

-- Run uncached, without the adapter's default -race (requires a C compiler).
local test_args = { '-v', '-count=1' }

-- The Go adapter runs a directory recursively. Keep its result processing
-- but run just the package in its working directory.
local function run_package(spec)
  spec.command = { 'go', 'test', '-json', '.', unpack(test_args) }
  return require('neotest.client.strategies.integrated')(spec)
end

-- Limit the expected results too. Otherwise neotest marks tests in child
-- packages as failed because they did not produce any output.
local function package_consumer(client)
  return require('nio').create(function(dir)
    -- The Go and Terraform adapters can both own this directory. Select
    -- by a Go test file before asking for its enclosing package.
    local test
    for name, kind in vim.fs.dir(dir) do
      if kind == 'file' and name:match('_test%.go$') then
        test = dir .. '/' .. name
        break
      end
    end
    local adapter = test and client:get_adapter(test)
    local tree = adapter and client:get_position(dir, { adapter = adapter })
    local files = {}
    for _, child in ipairs(tree and tree:children() or {}) do
      if child:data().type == 'file' then
        files[#files + 1] = child:to_list()
      end
    end
    if #files == 0 then
      vim.notify('No tests found in this package')
      return
    end
    table.insert(files, 1, tree:data())
    local package_tree = require('neotest.types').Tree.from_list(files, function(pos)
      return pos.id
    end)
    client:run_tree(package_tree, { adapter = adapter, strategy = run_package })
  end, 1)
end

local terraform = require('config.terraform.test')
neotest.setup({
  adapters = { require('neotest-golang')({ go_test_args = test_args }), terraform.adapter },
  consumers = { go_package = package_consumer, terraform = terraform.consumer },
})

-- The adapter's search for go.mod stops at $HOME and can loop forever at
-- the filesystem root when the file is outside it.
local function run_key(key, desc, run)
  map('n', '<leader>t' .. key, function()
    local root = vim.fs.root(0, 'go.mod')
    if not root or vim.fn.filereadable(root .. '/go.mod') == 0 then
      vim.notify('No go.mod found for this file', vim.log.levels.WARN)
      return
    end
    run()
  end, { desc = desc })
end

run_key('t', 'Run the test under the cursor', function()
  neotest.run.run()
end)
run_key('p', 'Run the tests of the package', function()
  neotest.go_package(vim.fn.expand('%:p:h'))
end)
run_key('d', 'Debug the test under the cursor', function()
  neotest.run.run({ strategy = 'dap' })
end)
-- In a window of its own, with the cursor in it. Leaving the window closes it.
map('n', '<leader>to', function()
  neotest.output.open({ enter = true, auto_close = true })
end, { desc = 'Show the output of the test' })

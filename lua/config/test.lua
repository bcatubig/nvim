-- Go tests run through neotest-golang and debug through nvim-dap-go.
--
-- A test that was run gets a sign beside it, passed or failed. A failed one
-- also gets its message as a diagnostic on the line that failed, and a
-- window with its output if the cursor is on it when the run ends.
local map = vim.keymap.set

local neotest = require('neotest')

-- Run uncached, without the adapter's default -race (requires a C compiler).
local test_args = { '-v', '-count=1' }

local golang = require('neotest-golang')({ go_test_args = test_args })
local go = vim.tbl_extend('force', {}, golang)

-- The integrated terminal writes chunks asynchronously. Out-of-order
-- chunks can split a Go JSON event and silently lose a passing test or
-- its diagnostic. Feed the adapter a single ordered batch at completion.
local function run_go(spec)
  local nio = require('nio')
  nio.scheduler()
  local done = nio.control.future()
  local output = vim.fn.tempname()
  local job = vim.system(
    spec.command,
    { cwd = spec.cwd, env = spec.env, text = true },
    vim.schedule_wrap(done.set)
  )
  return {
    output = function()
      return output
    end,
    is_complete = done.is_set,
    stop = function()
      job:kill(2)
    end,
    attach = function()
      vim.notify('Open Go test output when the run finishes')
    end,
    result = function()
      local result = done.wait()
      local lines =
        vim.split(result.stdout .. '\n' .. result.stderr, '\n', { plain = true, trimempty = true })
      vim.fn.writefile(lines, output)
      local parse = spec.context.parse_output(function()
        return lines
      end)
      parse()
      return result.code
    end,
  }
end

function go.build_spec(args)
  local spec = golang.build_spec(args)
  if not spec or args.strategy ~= 'integrated' then
    return spec
  end
  if args.go_package then
    -- The adapter would otherwise include all child packages.
    spec.command = { 'go', 'test', '-json', '.', unpack(test_args) }
  end
  if spec.stream and (args.go_package or args.tree:data().type == 'test') then
    spec.context.parse_output, spec.stream = spec.stream, nil
    spec.strategy = run_go
  end
  return spec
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
    client:run_tree(package_tree, { adapter = adapter, go_package = true })
  end, 1)
end

local terraform = require('config.terraform.test')
neotest.setup({
  adapters = { go, terraform.adapter },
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

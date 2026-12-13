local M = {}
local project = require('config.terraform.project')
local syntax = require('config.terraform.syntax')
local nio = require('nio')
local adapter = { name = 'terraform' }
M.adapter = adapter

function adapter.is_test_file(path)
  return project.kind(path) == 'test' and not project.cache(path)
end

function adapter.root(dir)
  if project.cache(dir .. '/') then
    return
  end
  if vim.fs.basename(dir) == 'tests' then
    dir = vim.fs.dirname(dir)
  end
  if #project.files(dir, 'test', true) > 0 then
    return dir
  end
end

function adapter.filter_dir(name, rel)
  return name == 'tests' and rel == 'tests'
end

function adapter.discover_positions(path)
  local blocks, _, src = syntax.parse(path, true)
  if not src then
    return
  end
  local nodes = {
    {
      id = path,
      name = vim.fs.basename(path),
      path = path,
      type = 'file',
      range = { 0, 0, select(2, src:gsub('\n', '')) + 1, 0 },
    },
  }
  for _, block in ipairs(blocks) do
    local name = block.labels[1]
    if block.kind == 'run' and name then
      table.insert(
        nodes,
        { id = path .. '::' .. name, name = name, path = path, type = 'test', range = block.range }
      )
    end
  end
  return require('neotest.types').Tree.from_list(nodes, function(pos)
    return pos.id
  end)
end

local last, running
local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local function test_files(root, target)
  if target == root then
    return project.files(root, 'test', true)
  end
  if target == root .. '/tests' then
    return vim.tbl_filter(function(file)
      return vim.fs.dirname(file) == target
    end, project.files(root, 'test', true))
  end
  return { target }
end

-- This is the final launch point for every Neotest entry point, including
-- runs from the summary and reruns. Never reuse a prior safety decision.
local function strategy(spec)
  nio.scheduler()
  local root, target = spec.context.root, spec.context.target
  local files = test_files(root, target)
  local done = nio.control.future()
  local output = vim.fn.tempname()
  local function complete(result)
    vim.fn.writefile(
      vim.split(result.stdout .. '\n' .. result.stderr, '\n', { plain = true }),
      output
    )
    done.set(result.code)
  end
  local job, interrupted
  local function stop()
    if job and not interrupted and not done.is_set() then
      interrupted = true
      job:kill(2)
      warn('Terraform interrupted. Wait for cleanup to finish before exiting.')
    end
  end
  local process = {
    output = function()
      return output
    end,
    result = done.wait,
    stop = stop,
    is_complete = done.is_set,
    attach = function()
      vim.notify('Open Terraform test output when the run finishes')
    end,
  }
  local function cancel(message)
    if message then
      warn(message)
    end
    spec.context.cancelled = true
    complete({ stdout = message or 'Cancelled', stderr = '', code = 1 })
    return process
  end
  if running then
    return cancel('A Terraform test is already running')
  end
  if #files == 0 then
    return cancel('No Terraform tests found')
  end
  if vim.fn.executable('terraform') == 0 then
    return cancel('terraform is missing from PATH')
  end
  local modified = project.modified(root)
  if modified then
    return cancel('Save ' .. modified .. ' before testing')
  end
  if not vim.uv.fs_stat(target) then
    return cancel('Test file no longer exists')
  end
  local scope = target == root and 'all tests in this module' or vim.fs.relpath(root, target)
  local ok, safe = pcall(require('config.terraform.safety').safe, root, files)
  if not ok or not safe then
    local message = ('Terraform test may apply changes to real infrastructure.\n%s\nRun %s?'):format(
      root,
      scope
    )
    if vim.fn.confirm(message, '&Cancel\n&Run', 1) ~= 2 then
      return cancel()
    end
  end
  local cmd = { 'terraform', 'test', '-json' }
  -- Run exactly the files checked above, including for a directory selected
  -- in the summary. A single process handles interruption and cleanup.
  for _, file in ipairs(files) do
    table.insert(cmd, '-filter=' .. vim.fs.relpath(root, file))
  end
  local progress = require('fidget.progress').handle.create({
    title = 'Test',
    message = scope,
    lsp_client = { name = 'Terraform' },
  })
  local started
  started, job = pcall(
    vim.system,
    cmd,
    { cwd = root, text = true },
    vim.schedule_wrap(function(out)
      running = nil
      progress:finish()
      if interrupted then
        warn('Check Terraform test output for resources left after cleanup')
      end
      complete(out)
    end)
  )
  if not started then
    progress:finish()
    return cancel(tostring(job))
  end
  running = stop
  last = spec.context
  return process
end

function adapter.build_spec(args)
  local pos = args.tree:data()
  local root = project.root(pos.path)
  if pos.type == 'dir' and vim.fs.basename(pos.path) ~= 'tests' then
    root = pos.path
  end
  return {
    cwd = root,
    context = { root = root, target = pos.path, adapter = args.adapter },
    strategy = strategy,
  }
end

local status = { pass = 'passed', fail = 'failed', error = 'failed', skip = 'skipped' }
function adapter.results(spec, result, tree)
  nio.scheduler()
  local results, lines = {}, {}
  local cleanup = false
  for _, line in ipairs(vim.fn.readfile(result.output)) do
    local ok, event = pcall(vim.json.decode, line)
    if ok and type(event) == 'table' then
      table.insert(lines, event['@message'] or '')
      local item = event.test_run or event.test_file or {}
      local file = event['@testfile'] or item.path
      local run = event['@testrun'] or item.run
      local id = file
        and vim.fs.normalize(spec.context.root .. '/' .. file) .. (run and '::' .. run or '')
      if id and status[item.status] then
        results[id] = results[id] or {}
        results[id].status = status[item.status]
      end
      local diag = event.diagnostic
      if diag then
        local message = vim.trim((diag.summary or '') .. '\n' .. (diag.detail or ''))
        table.insert(lines, message)
        if id and run and diag.severity == 'error' then
          local entry = results[id] or { status = 'failed' }
          entry.errors = entry.errors or {}
          local range = diag.range
          local lnum = range and range.filename == file and range.start.line - 1 or nil
          table.insert(entry.errors, { line = lnum, message = message })
          results[id] = entry
        end
        if message:lower():find('destroy') or message:lower():find('clean.?up') then
          cleanup = true
        end
      end
      if event.type == 'test_cleanup' or event.type == 'test_interrupt' then
        cleanup = true
        table.insert(lines, line)
      end
    else
      table.insert(lines, line)
    end
  end
  if result.code ~= 0 and not spec.context.cancelled and not next(results) then
    warn('Terraform test failed before reporting any runs. See :TerraformTestOutput.')
  end
  if cleanup then
    warn('Terraform reported cleanup problems. Inspect test output for remaining resources.')
  end
  vim.fn.writefile(lines, result.output)
  for _, pos in tree:iter() do
    -- Neotest places assertion marks when the results arrive. For a module
    -- run from main.tf, the failing test may not have a buffer yet. Load
    -- just those files before publishing, without changing windows.
    if results[pos.id] and results[pos.id].errors and vim.fn.filereadable(pos.path) == 1 then
      local buf = vim.fn.bufadd(pos.path)
      if not vim.api.nvim_buf_is_loaded(buf) then
        vim.fn.bufload(buf)
        vim.bo[buf].buflisted = true
      end
    end
    if not results[pos.id] then
      local passed = pos.type == 'dir' and result.code == 0
      results[pos.id] =
        { status = spec.context.cancelled and 'skipped' or passed and 'passed' or 'failed' }
    end
  end
  return results
end

function M.consumer(client)
  return nio.create(function(action, path)
    local root = project.root(path)
    if action == 'Last' then
      if not last then
        return warn('No Terraform tests run yet')
      end
      root, path = last.root, last.target
    elseif action == 'Module' or action == 'Summary' then
      path = root
    elseif not adapter.is_test_file(path) then
      return warn('Open a Terraform test file or use :TerraformTestModule')
    end
    local first = test_files(root, path)[1]
    if not first or not vim.uv.fs_stat(first) then
      return warn('No saved Terraform tests found')
    end
    -- Neotest assigns adapters inferred from open buffers to the editor cwd.
    -- In a monorepo that directory can be several levels above this module.
    local file, id = client:get_position(first)
    if not file then
      client:_update_adapters(root)
      id = adapter.name .. ':' .. root
      client:_update_positions(root, { adapter = id })
      file = client:get_position(first, { adapter = id })
    end
    if not file then
      return warn('Could not discover ' .. first)
    end
    nio.scheduler()
    if action == 'Summary' then
      return require('neotest').summary.toggle()
    end
    if action == '' then
      local nearest = client:get_nearest(path, vim.fn.line('.') - 1, { adapter = id })
      local name = nearest and nearest:data().type == 'test' and nearest:data().name
        or vim.fs.basename(path)
      vim.notify(
        'Testing ' .. name .. '. Terraform runs the entire test file, including sibling runs.'
      )
    end
    local tree = client:get_position(path, { adapter = id })
    if not tree then
      return warn('No Terraform test module found')
    end
    client:run_tree(tree, { adapter = id })
  end, 2)
end

function M.action(action, path)
  if action == 'Stop' then
    if running then
      running()
    else
      warn('No Terraform tests running')
    end
  elseif action == 'Output' then
    if not last then
      return warn('No Terraform tests run yet')
    end
    require('neotest').output.open({
      enter = true,
      auto_close = true,
      adapter = last.adapter,
      position_id = last.target,
    })
  else
    require('neotest').terraform(action, path)
  end
end
return M

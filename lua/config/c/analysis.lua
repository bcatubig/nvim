local compile = require('config.c.compile')
local M = {}
local running = false

local function diagnostics(log, cwd)
  local items = {}
  for line in vim.gsplit(log, '\n', { plain = true }) do
    local name, row, col, kind, text = line:match('^(.+):(%d+):(%d+): ([%a ]+): (.+)')
    if name and kind ~= 'note' then
      table.insert(items, {
        filename = name:sub(1, 1) == '/' and name or vim.fs.joinpath(cwd, name),
        lnum = tonumber(row),
        col = tonumber(col),
        type = kind == 'warning' and 'W' or 'E',
        text = text,
      })
    end
  end
  return items
end

local function analyze(file, settings, done)
  if settings.unsupported then
    return done({}, settings.unsupported)
  end
  local cmd =
    { 'clang', '--analyze', '-fno-color-diagnostics', '-fno-caret-diagnostics', '-o', '/dev/null' }
  vim.list_extend(cmd, settings.flags)
  vim.list_extend(cmd, { '--', file })
  local started, why = pcall(
    vim.system,
    cmd,
    { text = true, cwd = settings.cwd },
    vim.schedule_wrap(function(result)
      local err
      if result.code ~= 0 or result.signal ~= 0 then
        err = result.stderr:match('[^\n]+') or 'Clang exited with status ' .. result.code
      end
      done(diagnostics(result.stderr, settings.cwd), err)
    end)
  )
  if not started then
    done({}, tostring(why))
  end
end

local function finish(items, err, project)
  running = false
  local title = project and 'CAnalyzeProject' or 'CAnalyze'
  vim.fn.setqflist({}, ' ', { title = title, items = items })
  if err then
    return vim.notify(
      (project and 'Project analysis: ' or 'C analysis failed: ') .. err,
      vim.log.levels.ERROR
    )
  end
  local count = #items == 0 and 'no findings'
    or #items .. (#items == 1 and ' finding' or ' findings')
  vim.notify(title .. ': ' .. count)
end

local function analyze_project(database)
  local units, why = compile.units(database)
  if not units then
    return finish({}, why, true)
  end

  -- Run one analyzer at a time, keeping findings even if a later unit fails.
  local items, index, succeeded, failed = {}, 0, 0, 0
  local first_error
  local function next_file()
    index = index + 1
    local unit = units[index]
    if not unit then
      local message
      if failed > 0 then
        local status = succeeded > 0 and 'partial results' or 'all sources failed'
        local errors = failed == 1 and '1 error' or failed .. ' errors'
        message = ('%s (%s). %s'):format(status, errors, first_error)
      elseif succeeded == 0 then
        message = 'No C sources found in ' .. database
      end
      return finish(items, message, true)
    end
    local file = unit.file
    local function collect(results, err)
      vim.list_extend(items, results)
      if err then
        failed = failed + 1
        first_error = first_error or file .. ': ' .. err
      else
        succeeded = succeeded + 1
      end
      next_file()
    end
    vim.notify(('Analyzing %d/%d: %s'):format(index, #units, file))
    compile.inspect(file, function(settings, err)
      if err then
        return collect({}, err)
      end
      if not settings.is_c then
        return next_file()
      end
      analyze(file, settings, collect)
    end, unit.entry)
  end
  next_file()
end

local function run(project)
  if running then
    return vim.notify('C analysis is already running', vim.log.levels.WARN)
  end
  local file = vim.api.nvim_buf_get_name(0)
  if
    vim.bo.modified
    or (not project and not file:match('%.c$'))
    or vim.fn.filereadable(file) == 0
  then
    return vim.notify('Save and open a .c source before analysis', vim.log.levels.WARN)
  end
  for _, tool in ipairs({ 'clang', 'clangd' }) do
    if vim.fn.executable(tool) == 0 then
      return vim.notify(
        'Install ' .. tool .. ' and put it on PATH for C analysis',
        vim.log.levels.ERROR
      )
    end
  end
  running = true
  vim.notify('Analyzing ' .. file)
  compile.inspect(file, function(settings, err)
    if err then
      return finish({}, err, project)
    end
    if project then
      return analyze_project(settings.database)
    end
    if not settings.is_c then
      return finish({}, 'The selected command does not compile this source as C')
    end
    local problem = compile.input_error(file, settings.database)
    if problem then
      return finish({}, problem)
    end
    analyze(file, settings, finish)
  end)
end

function M.run()
  run(false)
end

function M.run_project()
  run(true)
end

return M

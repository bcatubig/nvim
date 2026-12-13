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

local function finish(items, err)
  running = false
  vim.fn.setqflist({}, ' ', { title = 'CAnalyze', items = items })
  if err then
    return vim.notify('C analysis failed: ' .. err, vim.log.levels.ERROR)
  end
  local count = #items == 0 and 'no findings'
    or #items .. (#items == 1 and ' finding' or ' findings')
  vim.notify('CAnalyze: ' .. count)
end

function M.run()
  if running then
    return vim.notify('C analysis is already running', vim.log.levels.WARN)
  end
  local file = vim.api.nvim_buf_get_name(0)
  if vim.bo.modified or not file:match('%.c$') or vim.fn.filereadable(file) == 0 then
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
  require('config.c.compile').inspect(file, function(settings, err)
    if err then
      return finish({}, err)
    end
    analyze(file, settings, finish)
  end)
end

return M

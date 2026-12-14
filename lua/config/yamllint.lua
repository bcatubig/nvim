local M = {}
local api = vim.api
local ns = api.nvim_create_namespace('config.yamllint')

-- Check the repository root itself before stopping, including .git files
-- in linked worktrees. Never inherit a personal configuration from home.
local function config(path)
  for dir in vim.fs.parents(path) do
    if dir == vim.uv.os_homedir() then
      return
    end
    for _, name in ipairs({ '.yamllint', '.yamllint.yaml', '.yamllint.yml' }) do
      if vim.fn.filereadable(vim.fs.joinpath(dir, name)) == 1 then
        return dir, name
      end
    end
    if vim.uv.fs_stat(vim.fs.joinpath(dir, '.git')) then
      return
    end
  end
end

local function diagnostics(buf, output)
  local items = {}
  for line in output:gmatch('[^\n]+') do
    local row, col, level, message, rule = line:match(':(%d+):(%d+): %[(%w+)%] (.+) %(([^()]+)%)$')
    if row then
      -- yamllint counts characters and may report an error just past EOF.
      local lnum = math.min(tonumber(row), api.nvim_buf_line_count(buf)) - 1
      local text = api.nvim_buf_get_lines(buf, lnum, lnum + 1, false)[1]
      table.insert(items, {
        lnum = lnum,
        col = vim.str_byteindex(text, 'utf-32', tonumber(col) - 1, false),
        severity = level == 'error' and vim.diagnostic.severity.ERROR
          or vim.diagnostic.severity.WARN,
        message = message,
        code = rule,
        source = 'yamllint',
      })
    end
  end
  return items
end

local runs = {}

local function cancel(buf, replacing)
  local run = runs[buf]
  if not run then
    return
  end
  runs[buf] = nil
  if run.timer then
    run.timer:close()
  elseif run.job then
    pcall(run.job.kill, run.job, 15)
  end
  if not replacing then
    vim.diagnostic.reset(ns, buf)
  end
end

api.nvim_create_autocmd({ 'BufFilePost', 'BufUnload', 'FileType' }, {
  group = api.nvim_create_augroup('config.yamllint', { clear = true }),
  callback = function(ev)
    cancel(ev.buf)
  end,
})

function M.saved(buf)
  local path = api.nvim_buf_get_name(buf)
  local dir, name = config(path)
  if not dir or vim.fn.executable('yamllint') == 0 then
    cancel(buf)
    return
  end
  -- Retain the last result while its replacement is pending.
  cancel(buf, true)

  -- Both ignore patterns and paths in the configuration are relative to it.
  local cmd = { 'yamllint', '-f', 'parsable', '-c', name, '--', vim.fs.relpath(dir, path) }
  local tick = api.nvim_buf_get_changedtick(buf)
  local run = {}
  runs[buf] = run
  local function current()
    if runs[buf] ~= run then
      return false
    end
    if api.nvim_buf_get_changedtick(buf) ~= tick then
      cancel(buf)
      return false
    end
    return true
  end

  -- Coalesce rapid writes. A program may finish even after cancellation.
  run.timer = vim.defer_fn(function()
    run.timer = nil
    if not current() then
      return
    end
    local ok, job = pcall(
      vim.system,
      cmd,
      { cwd = dir, text = true },
      vim.schedule_wrap(function(out)
        run.job = nil
        if not current() then
          return
        end
        local items = diagnostics(buf, out.stdout)
        if out.code ~= 0 and #items == 0 then
          vim.notify_once('yamllint: ' .. vim.trim(out.stderr), vim.log.levels.WARN)
        end
        vim.diagnostic.set(ns, buf, items)
      end)
    )
    if ok then
      run.job = job
    else
      cancel(buf)
      vim.notify_once(tostring(job), vim.log.levels.WARN)
    end
  end, 150)
end

return M

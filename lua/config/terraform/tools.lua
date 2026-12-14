local project = require('config.terraform.project')
local M = {}
local jobs, pending, previous = {}, {}, {}
local ns = vim.api.nvim_create_namespace('config.terraform.Lint')
local severity = vim.diagnostic.severity
local levels = { error = severity.ERROR, warning = severity.WARN, notice = severity.INFO }

local function parse(root, text)
  local report = vim.json.decode(text, { luanil = { object = true, array = true } })
  local diagnostics, errors = {}, {}
  local function add(file, start, level, message, code)
    if not file then
      table.insert(errors, message)
      return
    end
    local path = vim.fs.normalize(file:sub(1, 1) == '/' and file or root .. '/' .. file)
    local kind = project.kind(path)
    if
      not kind
      or project.cache(path)
      or kind == 'state'
      or kind == 'plan'
      or project.root(path) ~= root
    then
      return
    end
    local buf = vim.fn.bufadd(path)
    start = start or {}
    diagnostics[buf] = diagnostics[buf] or {}
    table.insert(diagnostics[buf], {
      lnum = math.max((start.line or 1) - 1, 0),
      col = math.max((start.column or 1) - 1, 0),
      severity = levels[(level or 'warning'):lower()] or severity.WARN,
      source = 'tflint',
      message = message,
      code = code,
    })
  end
  for _, item in ipairs(report.issues or {}) do
    local rule, range = item.rule or {}, item.range or {}
    if not item.fixed then
      add(range.filename, range.start, rule.severity, item.message, rule.name)
    end
  end
  for _, err in ipairs(report.errors or {}) do
    local range = err.range or {}
    add(range.filename, range.start, err.severity or 'error', err.message)
  end
  return diagnostics, errors
end

-- A rename preserves the buffer number. Drop the old module's claim on it
-- before that module's next lint run can clear findings for the new path.
vim.api.nvim_create_autocmd('BufFilePost', {
  group = 'config.terraform',
  callback = function(ev)
    for root, buffers in pairs(previous) do
      if buffers[ev.buf] then
        vim.diagnostic.reset(ns, ev.buf)
        buffers[ev.buf] = nil
        if not next(buffers) then
          previous[root] = nil
        end
      end
    end
  end,
})

-- Replace findings across the module without clearing those of its siblings.
local function publish(root, diagnostics)
  for buf in pairs(previous[root] or {}) do
    if vim.api.nvim_buf_is_valid(buf) then
      vim.diagnostic.reset(ns, buf)
    end
  end
  previous[root] = next(diagnostics) and diagnostics or nil
  for buf, items in pairs(diagnostics) do
    if not vim.bo[buf].modified then
      vim.diagnostic.set(ns, buf, items)
    end
  end
end

local function finish(root, out)
  local ok, diagnostics, errors = pcall(parse, root, out.stdout)
  local label = 'tflint (' .. vim.fs.basename(root) .. ')'
  if ok then
    publish(root, diagnostics)
    if #errors > 0 then
      return vim.notify_once(label .. ': ' .. table.concat(errors, '\n'), vim.log.levels.WARN)
    end
    -- TFLint also exits nonzero when it reports findings.
    if out.code == 0 or next(diagnostics) then
      return
    end
  end
  local detail = vim.trim(out.stderr or ''):match('[^\n]+') or 'No usable output'
  vim.notify_once(('%s failed (%d): %s'):format(label, out.code, detail), vim.log.levels.WARN)
end

local function lint(root)
  if vim.fn.executable('tflint') == 0 then
    return
  end
  local cmd = { 'tflint', '--format=json' }
  -- The nearest settings file, from the module up to the Git root. A project
  -- may link a shared one in, so a link to a file counts.
  local config = vim.fs.find('.tflint.hcl', {
    path = root,
    upward = true,
    stop = vim.fs.dirname(vim.fs.root(root, '.git') or root),
    type = 'file',
    follow = true,
  })[1]
  if config then
    table.insert(cmd, '--config=' .. config)
  end
  local progress = require('fidget.progress').handle.create({
    title = 'Lint',
    message = vim.fs.basename(root),
    lsp_client = { name = 'Terraform' },
  })
  local ok, job
  ok, job = pcall(
    vim.system,
    cmd,
    { cwd = root, text = true },
    vim.schedule_wrap(function(out)
      progress:finish()
      if jobs[root] ~= job then
        return
      end
      jobs[root] = nil
      finish(root, out)
    end)
  )
  if ok then
    jobs[root] = job
  else
    progress:finish()
    vim.notify_once(tostring(job), vim.log.levels.WARN)
  end
end

function M.saved(root)
  if jobs[root] then
    pcall(jobs[root].kill, jobs[root], 15)
    jobs[root] = nil
  end
  publish(root, {})
  if pending[root] then
    pending[root]:stop()
    pending[root]:close()
  end
  pending[root] = vim.defer_fn(function()
    pending[root] = nil
    lint(root)
  end, 500)
end

return M

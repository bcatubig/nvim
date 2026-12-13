local project = require('config.terraform.project')
local M = {}
local jobs, pending, previous = {}, {}, {}
local fixing, initialized = {}, {}
local sources = { Lint = 'tflint', Validate = 'terraform validate', Scan = 'trivy' }
local severity = vim.diagnostic.severity
local levels = {
  error = severity.ERROR,
  high = severity.ERROR,
  critical = severity.ERROR,
  warning = severity.WARN,
  medium = severity.WARN,
  low = severity.INFO,
  notice = severity.INFO,
}

local function command(root, action)
  if action == 'Scan' then
    local args = {
      'trivy',
      'config',
      '--misconfig-scanners',
      'terraform',
      '--tf-exclude-downloaded-modules',
      '--skip-dirs',
      '.terraform',
      '--format',
      'json',
    }
    for option, name in pairs({ ['--config'] = 'trivy.yaml', ['--ignorefile'] = '.trivyignore' }) do
      local path = project.config(root, name)
      if path then
        table.insert(args, option .. '=' .. path)
      end
    end
    table.insert(args, '.')
    return args
  elseif action == 'Validate' then
    return { 'terraform', 'validate', '-json' }
  elseif action == 'Init' or action == 'InitBackend' then
    return {
      'terraform',
      'init',
      '-input=false',
      '-no-color',
      action == 'Init' and '-backend=false' or nil,
    }
  end
  local config = project.config(root, '.tflint.hcl')
  local args = { 'tflint', action == 'LintInit' and '--init' or '--format=json' }
  if config then
    table.insert(args, '--config=' .. config)
  end
  if action == 'LintFix' then
    -- A fix must never change files in another local module.
    table.insert(args, '--call-module-type=none')
    table.insert(args, '--fix')
  end
  return args
end

local function parse(root, source, text)
  local report = vim.json.decode(text, { luanil = { object = true, array = true } })
  local diagnostics, errors, count = {}, {}, 0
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
      source = source,
      message = message,
      code = code,
    })
    count = count + 1
  end
  if source == 'tflint' then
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
  elseif source == 'terraform validate' then
    for _, item in ipairs(report.diagnostics or {}) do
      local range = item.range or {}
      add(
        range.filename,
        range.start,
        item.severity,
        vim.trim(item.summary .. '\n' .. (item.detail or ''))
      )
    end
  else
    for _, file in ipairs(report.Results or {}) do
      for _, item in ipairs(file.Misconfigurations or {}) do
        if not item.Status or item.Status == 'FAIL' then
          local cause = item.CauseMetadata or {}
          add(
            file.Target,
            { line = cause.StartLine },
            item.Severity,
            table.concat({ item.Message or item.Title, item.Resolution }, '\n'),
            item.ID
          )
        end
      end
    end
  end
  return diagnostics, errors, count
end

-- Each command owns its diagnostics, even on buffers outside the current
-- window. One module completing must not erase findings in a sibling.
local function publish(root, action, diagnostics)
  local ns = vim.api.nvim_create_namespace('config.terraform.' .. action)
  local key = root .. '/' .. action
  for buf in pairs(previous[key] or {}) do
    if vim.api.nvim_buf_is_valid(buf) then
      vim.diagnostic.reset(ns, buf)
    end
  end
  previous[key] = next(diagnostics) and diagnostics or nil
  for buf, items in pairs(diagnostics) do
    if not vim.bo[buf].modified then
      vim.diagnostic.set(ns, buf, items)
    end
  end
end

local function finish(root, action, out, quiet)
  local source = sources[action]
  local label = (source or 'Terraform' .. action) .. ' (' .. vim.fs.basename(root) .. ')'
  if source then
    local ok, diagnostics, errors, count = pcall(parse, root, source, out.stdout)
    publish(root, action, ok and diagnostics or {})
    if ok and #errors > 0 then
      local message = label .. ': ' .. table.concat(errors, '\n')
      return (quiet and vim.notify_once or vim.notify)(message, vim.log.levels.WARN)
    end
    if ok and (out.code == 0 or count > 0) then
      if not quiet then
        vim.notify(('%s: %d diagnostics'):format(label, count))
      end
      return
    end
  end
  if action == 'LintFix' then
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local path = vim.api.nvim_buf_get_name(buf)
      if
        project.kind(path) == 'module'
        and project.root(path) == root
        and not vim.bo[buf].modified
      then
        vim.cmd.checktime(buf)
      end
    end
    M.run(root, 'Lint', true)
    if out.code == 2 then
      return
    end
  end
  if out.code ~= 0 or source then
    local detail = vim.trim(out.stderr or ''):match('[^\n]+') or 'No usable output'
    local message = ('%s failed (%d): %s'):format(label, out.code, detail)
    return (quiet and vim.notify_once or vim.notify)(message, vim.log.levels.WARN)
  end
  if action == 'Init' or action == 'InitBackend' then
    -- A module without dependencies may not get a .terraform directory.
    initialized[root] = true
    project.reload(root)
    M.run(root, 'Validate', true)
  end
  vim.notify(label .. ' completed')
end

-- TFLint writes the module on disk. Preserve edits made after it started
-- and prevent a concurrent save from being overwritten by --fix.
vim.api.nvim_create_autocmd({ 'BufWritePre', 'FileWritePre', 'FileAppendPre' }, {
  pattern = { '*.tf', '*.tf.json' },
  callback = function(ev)
    if fixing[project.root(vim.fn.fnamemodify(ev.file, ':p'))] then
      error('Wait for TFLint to finish fixing this module before saving')
    end
  end,
})

local function cancel(root, action)
  local key = root .. '/' .. action
  if jobs[key] then
    pcall(jobs[key].kill, jobs[key], 15)
    jobs[key] = nil
  end
end

function M.run(root, action, quiet)
  if action == 'Reload' then
    return project.reload(root)
  end
  if action == 'Check' then
    for _, step in ipairs({ 'Lint', 'Validate', 'Scan' }) do
      M.run(root, step)
    end
    return
  end
  local key = root .. '/' .. action
  local mutable = not sources[action]
  if mutable then
    key = root .. '/write'
    if jobs[key] then
      return vim.notify('A Terraform setup or fix is still running', vim.log.levels.WARN)
    end
    local modified = project.modified(root)
    if modified then
      return vim.notify('Save ' .. modified .. ' first', vim.log.levels.WARN)
    end
  else
    cancel(root, action)
  end
  local cmd = command(root, action)
  if vim.fn.executable(cmd[1]) == 0 then
    if sources[action] then
      publish(root, action, {})
    end
    if not quiet then
      vim.notify(cmd[1] .. ' is missing from PATH', vim.log.levels.WARN)
    end
    return
  end
  local progress = require('fidget.progress').handle.create({
    title = action,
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
      if jobs[key] ~= job then
        return
      end
      jobs[key] = nil
      if action == 'LintFix' then
        fixing[root] = nil
      end
      finish(root, action, out, quiet)
    end)
  )
  if ok then
    jobs[key] = job
    if action == 'LintFix' then
      fixing[root] = true
    end
  else
    progress:finish()
    if sources[action] then
      publish(root, action, {})
    end
    (quiet and vim.notify_once or vim.notify)(tostring(job), vim.log.levels.WARN)
  end
end

function M.saved(root)
  for action in pairs(sources) do
    cancel(root, action)
    publish(root, action, {})
  end
  if pending[root] then
    pending[root]:stop()
    pending[root]:close()
  end
  pending[root] = vim.defer_fn(function()
    pending[root] = nil
    M.run(root, 'Lint', true)
    -- Lock files are often checked in, even in a freshly cloned project.
    if initialized[root] or vim.fn.isdirectory(root .. '/.terraform') == 1 then
      M.run(root, 'Validate', true)
    end
  end, 500)
end
return M

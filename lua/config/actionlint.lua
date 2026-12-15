-- actionlint: checks every workflow of a repository when one of them, or an
-- action, is saved
--
-- A workflow can be broken by a change to another file: to a reusable
-- workflow it calls, or to an action in the same repository. So each run is
-- for the whole repository, and its findings go to the workflows they are in,
-- opened or not.
local M = {}
local ns = vim.api.nvim_create_namespace('config.actionlint')

local severity = vim.diagnostic.severity
-- actionlint grades nothing: all it finds is an error to it. Only what
-- ShellCheck finds in a script comes with a level, ShellCheck's own.
local levels = {
  error = severity.ERROR,
  warning = severity.WARN,
  info = severity.INFO,
  style = severity.HINT,
}

-- The lines that actionlint read for a workflow. A buffer without unsaved
-- changes has them, and for a workflow that is not opened they are read from
-- the file, which stays unopened.
---@param buf integer
---@return string[]
local function lines(buf)
  if vim.api.nvim_buf_is_loaded(buf) then
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end
  local path = vim.api.nvim_buf_get_name(buf)
  return vim.fn.filereadable(path) == 1 and vim.fn.readfile(path) or {}
end

-- Where a place in the script of a step is in its workflow, or nil where
-- that takes more than counting lines: the script is on the line of its key,
-- or is a block whose lines YAML joins (`run: >`).
---@param text string[] the lines of the workflow
---@param key integer the line of the step's `run`, from 0
---@param line integer the line in the script, from 1
---@param column integer the character in that line, from 1
---@return integer? lnum
---@return integer? col
local function script_position(text, key, line, column)
  if not (text[key + 1] or ''):find(':%s*|[-+]?%s*$') then
    return
  end
  -- A block is indented as its first line with text is, and the script is
  -- what follows that indentation.
  local indent
  for i = key + 2, #text do
    if text[i]:find('%S') then
      indent = #text[i]:match('^ *')
      break
    end
  end
  local target = text[key + 1 + line]
  if not indent or not target or #target < indent then
    return
  end
  local script = target:sub(indent + 1)
  return key + line, indent + vim.str_byteindex(script, 'utf-32', column - 1, false)
end

-- What actionlint found, as the diagnostics of each workflow's buffer.
---@param root string the repository, which actionlint was run in
---@param output string
---@return table<integer, vim.Diagnostic[]>
local function diagnostics(root, output)
  local found, text = {}, {}
  for _, finding in ipairs(vim.json.decode(output)) do
    -- A workflow that was never opened gets a buffer, which stays unloaded.
    local buf = vim.fn.bufadd(vim.fs.joinpath(root, finding.filepath))
    local item = {
      -- actionlint counts from 1, and gives 0 where it has no place to name:
      -- text that is not YAML has a line and no column.
      lnum = math.max(finding.line - 1, 0),
      -- It counts bytes, as Neovim does, and names the last one.
      col = math.max(finding.column - 1, 0),
      end_col = finding.end_column,
      severity = severity.ERROR,
      source = 'actionlint',
      code = finding.kind,
      message = finding.message,
    }
    -- What ShellCheck finds, actionlint reports at the `run` of the step,
    -- with ShellCheck's level and the place in the script in the message.
    local level, line, column = finding.message:match('^shellcheck .-: SC%d+:(%a+):(%d+):(%d+):')
    if level then
      item.severity = levels[level] or item.severity
      text[buf] = text[buf] or lines(buf)
      local lnum, col = script_position(text[buf], item.lnum, tonumber(line), tonumber(column))
      if lnum then
        item.lnum, item.col, item.end_col = lnum, col, nil
      end
    end
    found[buf] = found[buf] or {}
    table.insert(found[buf], item)
  end
  return found
end

-- The buffers of each repository that show findings.
local shown = {} ---@type table<string, table<integer, true>>

-- Shows what a run found in a repository, in place of what the run before it
-- found there. A buffer with unsaved changes is left as it is: the run read
-- the file, whose lines are no longer the buffer's, and saving the buffer
-- starts a run for the text it then has.
---@param root string
---@param found table<integer, vim.Diagnostic[]>
local function publish(root, found)
  local now = {}
  for buf in pairs(shown[root] or {}) do
    if vim.api.nvim_buf_is_valid(buf) then
      if vim.bo[buf].modified then
        now[buf] = true
      elseif not found[buf] then
        vim.diagnostic.reset(ns, buf)
      end
    end
  end
  for buf, items in pairs(found) do
    if not vim.bo[buf].modified then
      vim.diagnostic.set(ns, buf, items)
      now[buf] = true
    end
  end
  shown[root] = now
end

vim.api.nvim_create_autocmd('BufFilePost', {
  group = vim.api.nvim_create_augroup('config.actionlint', { clear = true }),
  desc = 'Drop the findings that a renamed buffer had under its old name',
  callback = function(ev)
    -- The buffer keeps its number, and its findings are those of a file it
    -- no longer is. The next run in its old repository must not clear what
    -- it has been given under its new name since.
    for _, buffers in pairs(shown) do
      if buffers[ev.buf] then
        vim.diagnostic.reset(ns, ev.buf)
        buffers[ev.buf] = nil
      end
    end
  end,
})

-- Whether a repository has a workflow for actionlint to check. Without one
-- actionlint goes on to look in the repository around this one, and fails
-- where there is none.
---@param root string
---@return boolean
local function has_workflows(root)
  local found = vim.fs.find(function(name)
    return name:find('%.ya?ml$') ~= nil
  end, { path = vim.fs.joinpath(root, '.github', 'workflows'), type = 'file' })
  return #found > 0
end

-- For each repository, the timer of the run it is waiting for and the run
-- that is under way.
local pending = {} ---@type table<string, uv.uv_timer_t>
local running = {} ---@type table<string, vim.SystemObj>

-- Runs actionlint in a repository and shows what it finds.
---@param root string
local function run(root)
  -- Nothing to check, or nothing to check it with: nothing is said, and
  -- what an earlier run found is not kept.
  if not has_workflows(root) or vim.fn.executable('actionlint') == 0 then
    return publish(root, {})
  end
  -- No file is named: actionlint then checks the workflows of the repository
  -- it is run in, with the repository's settings, and reads an action only to
  -- check the workflows that use it.
  local ok, job
  ok, job = pcall(
    vim.system,
    { 'actionlint', '-format', '{{json .}}' },
    { cwd = root, text = true },
    vim.schedule_wrap(function(out)
      -- A later save has started a run of its own, or is about to.
      if running[root] ~= job then
        return
      end
      running[root] = nil
      -- actionlint ends with 1 when it has found something, and with more
      -- when it could not check: settings it cannot read, a ShellCheck that
      -- fails. Then it prints no findings, and what is shown stays.
      local done, found = pcall(diagnostics, root, out.stdout)
      if done and out.code <= 1 then
        return publish(root, found)
      end
      -- Said for each run that fails, not once: where nothing was found
      -- before, nothing else tells such a run from a clean one.
      local why = vim.trim(out.stderr or ''):match('[^\n]+') or 'No usable output'
      local message = 'actionlint (%s) failed (%d): %s'
      vim.notify(message:format(vim.fs.basename(root), out.code, why), vim.log.levels.WARN)
    end)
  )
  if ok then
    running[root] = job
  else
    vim.notify(tostring(job), vim.log.levels.WARN)
  end
end

-- Checks the workflows of a repository in which a workflow or an action was
-- saved.
---@param root string the directory that holds .git
function M.saved(root)
  -- Files that are saved together, or one soon after another, get one run,
  -- and a run that is under way is for text that has changed since.
  if pending[root] then
    pending[root]:close()
  end
  if running[root] then
    pcall(running[root].kill, running[root], 'sigterm')
    running[root] = nil
  end
  pending[root] = vim.defer_fn(function()
    pending[root] = nil
    run(root)
  end, 150)
end

return M

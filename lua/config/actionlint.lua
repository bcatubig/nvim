-- actionlint: checks every workflow of a repository when one of them, or an
-- action, is saved
--
-- A workflow can be broken by a change to another file: to a reusable
-- workflow it calls, or to an action in the same repository. So each run is
-- for the whole repository, and its findings go to the workflows they are in,
-- opened or not.
local M = {}
local ns = vim.api.nvim_create_namespace('config.actionlint')

-- What actionlint found, as the diagnostics of each workflow's buffer.
---@param root string the repository, which actionlint was run in
---@param output string
---@return table<integer, vim.Diagnostic[]>
local function diagnostics(root, output)
  local found = {}
  for _, finding in ipairs(vim.json.decode(output)) do
    -- A workflow that was never opened gets a buffer, which stays unloaded.
    local buf = vim.fn.bufadd(vim.fs.joinpath(root, finding.filepath))
    found[buf] = found[buf] or {}
    table.insert(found[buf], {
      lnum = finding.line - 1,
      -- actionlint counts bytes, as Neovim does, and names the last one.
      col = finding.column - 1,
      end_col = finding.end_column,
      severity = vim.diagnostic.severity.ERROR,
      source = 'actionlint',
      code = finding.kind,
      message = finding.message,
    })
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

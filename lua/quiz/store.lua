-- What outlasts a session of the quiz: the history of runs, the quiz that was
-- left unfinished, and the latest result of every task.
local A = require('quiz.analyze')
local C = require('quiz.challenges')

local M = {}

local DIR = vim.fs.joinpath(vim.fn.stdpath('data'), 'quiz')
M.history_path = vim.fs.joinpath(DIR, 'history.json')
M.unfinished_path = vim.fs.joinpath(DIR, 'unfinished.json')
M.tasks_path = vim.fs.joinpath(DIR, 'tasks.json')
local KEEP_RUNS = 30

-- The table in a JSON file, nil when there is no such file or it is not JSON.
local function read(path)
  local file = io.open(path, 'r')
  if not file then
    return
  end
  local text = file:read('*a')
  file:close()
  local ok, value = pcall(vim.json.decode, text)
  return (ok and type(value) == 'table') and value or nil
end

local function write(path, value)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local file = io.open(path, 'w')
  if file then
    file:write(vim.json.encode(value))
    file:close()
  end
end

local function percent(points, n)
  return n == 0 and 0 or math.floor(100 * points / n + 0.5)
end

--- Whether a run is of a whole quiz, as opposed to a drill of some tasks. A
--- whole quiz starts with a warm-up, can be stopped and carried on, and is
--- what the skill scores compare.
function M.is_whole(label)
  return label == 'full' or label == 'short'
end

-- Attempts and records
--
-- An attempt is one go at a task, as it is saved:
--   id      of the task
--   status  'par', 'over', 'far' or 'skipped'
--   keys    how many keys were typed
--   par     the par of the task at the time
--   secs    how long it took
--   at      when it ended
--   hint    true when the hint was shown
--   log     every key typed, as { k = name, m = mode }. Runs saved before the
--           keys were kept have none.
--   cmds    the Ex commands that were run, when there were any
--
-- A record is an attempt in memory, with its task and what its keys show:
--   task, skill, points
--   typed   the names of the keys
--   used    the techniques used, a set of ids from analyze.lua
--   habits  how often each habit shows
-- `typed` and `used` are nil when the keys were not kept.

--- The record of an attempt at `task`, which is prepared.
function M.record(task, attempt)
  local log, typed, used, habits = attempt.log, nil, nil, {}
  if log then
    local commands = A.commands(log)
    typed = vim.tbl_map(function(entry)
      return entry.k
    end, log)
    used = A.used(commands, log, attempt.cmds or {})
    habits = A.habits(commands, log)
  end
  return {
    task = task,
    id = task.id,
    skill = task.skill,
    status = attempt.status,
    -- A hint is worth half the task at most.
    points = math.min(A.points[attempt.status] or 0, attempt.hint and 0.5 or 1),
    keys = typed and #typed or attempt.keys or 0,
    par = attempt.par or task.par,
    secs = attempt.secs or 0,
    at = attempt.at,
    hint = attempt.hint or nil,
    log = log,
    cmds = attempt.cmds,
    typed = typed,
    used = used,
    habits = habits,
  }
end

--- The part of a record that is saved.
function M.attempt(record)
  return {
    id = record.id,
    status = record.status,
    keys = record.keys,
    par = record.par,
    secs = math.floor(record.secs * 10 + 0.5) / 10,
    at = record.at,
    hint = record.hint or nil,
    log = record.log,
    cmds = (record.cmds and #record.cmds > 0) and record.cmds or nil,
  }
end

-- Whether an attempt that was read from a file can be used. A file may have
-- been edited by hand, or written by a quiz with other statuses.
local function sound(attempt)
  return type(attempt) == 'table'
    and type(attempt.id) == 'string'
    and A.points[attempt.status] ~= nil
end

-- The history of runs

--- Earlier runs, oldest first.
function M.history()
  return vim.tbl_filter(function(run)
    return type(run) == 'table'
  end, read(M.history_path) or {})
end

--- Adds a run to the history file. It takes the place of an earlier run of
--- the same quiz: one that was stopped early and has been carried on since.
function M.save(run)
  local runs = vim.tbl_filter(function(earlier)
    return earlier.id == nil or earlier.id ~= run.id
  end, M.history())
  runs[#runs + 1] = run
  while #runs > KEEP_RUNS do
    table.remove(runs, 1)
  end
  write(M.history_path, runs)
end

--- The part of a quiz that is kept in the history.
---@param results table[] one record per scored task
---@param quiz table what the run is of:
---   id     when the quiz was begun: the same for each run of a quiz that is
---          stopped and carried on
---   label  'full', 'short', 'missed' or a technique id
---   secs   how long the quiz has taken
---   left   how many of its tasks are kept to carry on with, 0 for none
function M.summarize(results, quiz)
  local run = {
    id = quiz.id,
    at = os.time(),
    label = quiz.label,
    secs = math.floor(quiz.secs),
    left = quiz.left > 0 and quiz.left or nil,
    skills = {},
    tasks = {},
  }
  local total, by_skill = 0, {}
  for i, r in ipairs(results) do
    local skill = by_skill[r.skill] or { points = 0, n = 0 }
    skill.points, skill.n = skill.points + r.points, skill.n + 1
    by_skill[r.skill] = skill
    total = total + r.points
    run.tasks[i] = M.attempt(r)
  end
  for id, skill in pairs(by_skill) do
    run.skills[id] = { score = percent(skill.points, skill.n), n = skill.n }
  end
  run.score = percent(total, #results)
  return run
end

--- The records of a saved run. An attempt at a task that has gone from
--- challenges.lua since is left out.
function M.results(run)
  local results = {}
  for _, attempt in ipairs(type(run.tasks) == 'table' and run.tasks or {}) do
    local task = sound(attempt) and C.get(attempt.id)
    if task then
      local record = M.record(task, attempt)
      record.at = record.at or run.at
      results[#results + 1] = record
    end
  end
  return results
end

-- The unfinished quiz

--- The quiz that was left unfinished, as M.keep() was given it, if there is
--- one. An attempt in it that cannot be used is left out, so that its task is
--- asked again.
function M.unfinished()
  local quiz = read(M.unfinished_path)
  if not (quiz and quiz.label and type(quiz.ids) == 'table' and type(quiz.results) == 'table') then
    return nil
  end
  quiz.results = vim.tbl_filter(sound, quiz.results)
  return quiz
end

--- Keeps an unfinished quiz to carry on with, in place of an earlier one.
function M.keep(quiz)
  write(M.unfinished_path, quiz)
end

--- Forgets the unfinished quiz.
function M.forget()
  os.remove(M.unfinished_path)
end

-- The latest result of every task
--
-- Kept per task id, and never trimmed, so that what to study does not depend
-- on which tasks the last run happened to hold:
--   status, keys, hint   of the latest attempt
--   at         when that was
--   used       the techniques it used, a list of ids. Absent when its keys
--              were not kept.
--   closed     whether the task counts as known, by the rule below
--   practised  when it was last solved at par without closing
--
-- The later-day rule. Solving a task at par right after seeing its solution
-- shows a good memory, not a habit. So a task closes only when it is solved
-- at par, without a hint, either the first time it is seen or on a later
-- calendar day than the attempt before. A par solve on the same day counts as
-- practice. Any miss opens the task again.

--- The calendar day of a time, as text that sorts.
function M.day(time)
  return os.date('%Y-%m-%d', time)
end

-- The entry of a task after one more attempt at it. `before` is its entry
-- until now, nil when the task is new.
local function advance(before, record)
  local used
  if record.used then
    used = vim.tbl_keys(record.used)
    table.sort(used)
  end
  local entry = {
    status = record.status,
    keys = record.keys,
    hint = record.hint or nil,
    at = record.at,
    used = used,
    closed = false,
    practised = before and before.practised or nil,
  }
  if record.status ~= 'par' or record.hint then
    return entry
  end
  if not before or before.closed or M.day(record.at) > M.day(before.at) then
    entry.closed = true
  else
    entry.practised = record.at
  end
  return entry
end

-- The entries that the history of runs gives, for when there is no file.
local function rebuild()
  local tasks = {}
  for _, run in ipairs(M.history()) do
    for _, record in ipairs(M.results(run)) do
      tasks[record.id] = advance(tasks[record.id], record)
    end
  end
  return tasks
end

--- The latest result of every task attempted, by task id.
function M.tasks()
  local tasks = read(M.tasks_path)
  if not tasks then
    tasks = rebuild()
    write(M.tasks_path, tasks)
  end
  -- An entry that cannot be used is dropped: its task counts as not tried.
  for id, entry in pairs(tasks) do
    local usable = type(entry) == 'table'
      and A.points[entry.status] ~= nil
      and type(entry.at) == 'number'
    if not usable then
      tasks[id] = nil
    end
  end
  return tasks
end

--- Notes an attempt as the latest result of its task.
function M.note(record)
  local tasks = M.tasks()
  tasks[record.id] = advance(tasks[record.id], record)
  write(M.tasks_path, tasks)
end

--- The tasks whose latest result is not closed, to drill: those not attempted
--- today first, then today's.
function M.open()
  local kept, today = M.tasks(), M.day(os.time())
  local fresh, touched = {}, {}
  for _, task in ipairs(C.in_rounds()) do
    local last = kept[task.id]
    if last and not last.closed then
      table.insert(M.day(last.at) == today and touched or fresh, task)
    end
  end
  return vim.list_extend(fresh, touched)
end

return M

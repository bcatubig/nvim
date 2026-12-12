-- :Quiz check. The tasks are written by hand, and a solution that no longer
-- reaches its goal teaches the wrong thing: a mapping changed, a plugin was
-- updated, a task was edited. This replays every solution in this config and
-- checks what a task refers to.
local A = require('quiz.analyze')
local C = require('quiz.challenges')
local Replay = require('quiz.replay')
local ui = require('quiz.ui')

local M = {}

local api = vim.api

-- Every :help tag there is, as a set.
local function help_tags()
  local tags = {}
  for _, path in ipairs(api.nvim_get_runtime_file('doc/tags', true)) do
    for line in io.lines(path) do
      local tag = line:match('^([^\t]+)\t')
      if tag then
        tags[tag] = true
      end
    end
  end
  return tags
end

-- Replays a solution of a task. Returns nil when it solves the task, else
-- what went wrong, and the replay either way.
local function replay(task, keys)
  local result = Replay.run(task, keys)
  if result.error then
    return 'fails: ' .. result.error, result
  elseif not Replay.solves(task, result) then
    return 'does not reach the goal', result
  elseif not Replay.finished(result) then
    -- The replay ends an unfinished command by itself. Typing does not.
    return 'reaches the goal, but stops in the middle of a command: typed, the task would not end',
      result
  end
  return nil, result
end

--- Checks every task:
---   the par solution reaches the goal and ends the command it began, and
---   so does each alternative
---   the keys of par show the techniques the task lists
---   the steps, when the task has them, are the par keys
---   each technique is one of analyze.lua, and the first one is there
---   each :help tag exists
--- A task whose plugin is not loaded is checked without the replays.
---@return table[] tasks { id, problems = string[], notes = string[], solutions = integer }
function M.run()
  local tags = help_tags()
  local out = {}
  for _, task in ipairs(C.list) do
    C.prepare(task)
    local entry = { id = task.id, problems = {}, notes = {}, solutions = 0 }
    local function problem(text, ...)
      entry.problems[#entry.problems + 1] = text:format(...)
    end

    if not (task.tech and task.tech[1]) then
      problem('has no main technique')
    end
    for _, id in ipairs(task.tech or {}) do
      if not A.technique(id) then
        problem('lists the technique "%s", which analyze.lua does not have', id)
      end
    end
    for _, tag in ipairs(task.help or {}) do
      if not tags[tag] then
        problem('has no :help for "%s"', tag)
      end
    end
    if task.steps then
      local keys = {}
      for _, step in ipairs(task.steps) do
        vim.list_extend(keys, A.parse(step[1]))
      end
      if not vim.deep_equal(keys, task.solution) then
        problem('its steps are %s, not the par keys %s', A.show(keys), A.show(task.solution))
      end
    end

    if not C.available(task) then
      entry.notes[#entry.notes + 1] = ('not replayed: %s is not loaded'):format(task.needs)
    else
      local function wrong(name, keys, why, result)
        problem('%s %s %s', name, A.show(A.parse(keys)), why)
        if Replay.solves(task, result) then
          return
        end
        problem('  it gave  %s', vim.inspect(result.lines, { newline = ' ', indent = '' }))
        problem(
          '  wanted   %s',
          task.goal and vim.inspect(task.goal, { newline = ' ', indent = '' })
            or ('the cursor at ' .. vim.inspect(task.target, { newline = ' ', indent = '' }))
        )
        if not task.goal then
          problem('  cursor   %s', vim.inspect(result.cursor, { newline = ' ', indent = '' }))
        end
      end
      local why, result = replay(task, task.keys)
      entry.solutions = 1
      if why then
        wrong('par', task.keys, why, result)
      else
        local used = A.used(A.commands(result.log), result.log, result.cmds)
        for _, id in ipairs(task.tech or {}) do
          if A.technique(id) and not used[id] then
            problem('lists the technique "%s", which the keys of par do not show', id)
          end
        end
      end
      for _, other in ipairs(task.also or {}) do
        entry.solutions = entry.solutions + 1
        why, result = replay(task, other[1])
        if why then
          wrong('the alternative', other[1], why, result)
        end
      end
    end
    out[#out + 1] = entry
  end
  return out
end

--- The result of M.run() as lines of { text, highlight } chunks, and the
--- number of tasks with a problem.
function M.lines(tasks)
  local L, bad, solutions = {}, 0, 0
  for _, entry in ipairs(tasks) do
    solutions = solutions + entry.solutions
    local sound = #entry.problems == 0
    bad = bad + (sound and 0 or 1)
    L[#L + 1] = {
      { sound and ' ✓ ' or ' ✗ ', sound and 'QuizGood' or 'QuizBad' },
      { ui.pad(entry.id, 14) },
      { table.concat(entry.notes, ', '), 'QuizDim' },
    }
    for _, text in ipairs(entry.problems) do
      L[#L + 1] = { { '     ' .. text, 'QuizFair' } }
    end
  end
  local summary = bad == 0 and 'every task is sound'
    or ('%d of the tasks %s a problem'):format(bad, bad == 1 and 'has' or 'have')
  table.insert(L, 1, {
    { ' Quiz check', 'QuizTitle' },
    { (' · %d tasks · %d solutions replayed · '):format(#tasks, solutions), 'QuizDim' },
    { summary, bad == 0 and 'QuizGood' or 'QuizBad' },
  })
  table.insert(L, 2, {})
  return L, bad
end

--- Runs the check and shows the result: in a tab, or, without a screen, on
--- standard output, leaving Neovim with an error when a task has a problem.
function M.show()
  ui.set_highlights()
  local lines, bad = M.lines(M.run())
  if #api.nvim_list_uis() == 0 then
    -- A prompt of a replayed solution may have left the line unfinished.
    io.stdout:write('\n')
    for _, chunks in ipairs(lines) do
      local text = {}
      for i, chunk in ipairs(chunks) do
        text[i] = chunk[1]
      end
      io.stdout:write(table.concat(text), '\n')
    end
    if bad > 0 then
      vim.cmd('cquit 1')
    end
    return
  end
  -- The replays ran Ex commands as if typed, and @: would repeat the last of
  -- them, in whatever buffer I am in by then. It repeats the check instead.
  Replay.last_command('Quiz check')
  vim.cmd('tab split')
  local buf, win = ui.scratch(), api.nvim_get_current_win()
  ui.render(buf, lines)
  ui.set_win(win, { winfixbuf = false })
  api.nvim_win_set_buf(win, buf)
  ui.set_win(win, {
    number = false,
    relativenumber = false,
    list = false,
    signcolumn = 'no',
    statuscolumn = '',
    foldcolumn = '0',
    wrap = false,
    winbar = '',
  })
  vim.keymap.set('n', 'q', function()
    vim.cmd(#api.nvim_list_tabpages() > 1 and 'tabclose' or 'enew')
  end, { buffer = buf, nowait = true, desc = 'Close the quiz check' })
end

return M

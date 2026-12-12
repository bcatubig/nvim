-- The breakdown of a task: what it asks, the par solution, the attempt at it,
-- the other solutions and what to read. The report shows one under each task
-- and the float after a task expands into one.
--
-- Par is the technique the task teaches. It is not always the fewest keys, so
-- nothing here calls it the shortest: a shorter alternative is labelled as such.
local A = require('quiz.analyze')
local Replay = require('quiz.replay')
local ui = require('quiz.ui')

local M = {}

-- The width of the names of the parts, of a solution's keys, and of prose.
local LABEL, KEYS, PROSE = 9, 46, 76
-- A buffer of up to this many lines is shown whole. A longer one shows the
-- lines that change.
local WHOLE = 8

-- A line as chunks, with highlight groups painted over byte ranges
-- { from, to, group }. A later range covers an earlier one.
local function paint(text, ranges)
  local groups = {}
  for _, range in ipairs(ranges) do
    for i = range[1] + 1, math.min(range[2], #text) do
      groups[i] = range[3]
    end
  end
  local chunks, start = {}, 1
  for i = 2, #text + 1 do
    if i > #text or groups[i] ~= groups[start] then
      chunks[#chunks + 1] = { text:sub(start, i - 1), groups[start] }
      start = i
    end
  end
  return chunks
end

-- Shows the white space at the end of a line, which a task may be about.
local function show_trailing(chunks)
  for i = #chunks, 1, -1 do
    local body, tail = chunks[i][1]:match('^(.-)(%s*)$')
    chunks[i][1] = body .. tail:gsub(' ', '·'):gsub('\t', '»')
    if body ~= '' then
      break
    end
  end
  return chunks
end

-- The lines of a buffer to show, as rows of chunks.
--   marks   from ui.diff(): the lines that differ, and where
--   cursor  { line, col } to mark, or { line } for the whole line
--   brief   show the lines that differ and the one of the cursor, no more
local function excerpt(lines, marks, cursor, brief)
  local whole = not brief and (#lines <= WHOLE or next(marks) == nil)
  local numbered = #lines > 1
  local rows, skipped = {}, false
  for row, text in ipairs(lines) do
    local mark = marks[row]
    if whole or mark or (cursor and cursor[1] == row) then
      local ranges = {}
      if mark and mark[2] then
        ranges[1] = { mark[2], mark[3], 'QuizChangeText' }
      elseif mark then
        ranges[1] = { 0, #text, mark[1] }
      end
      local on_cursor = cursor and cursor[1] == row
      if on_cursor and not cursor[2] then
        ranges[#ranges + 1] = { 0, #text, 'QuizTargetLine' }
      elseif on_cursor then
        ranges[#ranges + 1] = { cursor[2], cursor[2] + 1, 'QuizTarget' }
      end
      local chunks = show_trailing(paint(text, ranges))
      -- A cursor on an empty line, or past the end of one, still shows.
      if on_cursor and (cursor[2] or 0) >= #text then
        chunks[#chunks + 1] = { ' ', cursor[2] and 'QuizTarget' or 'QuizTargetLine' }
      end
      if numbered then
        table.insert(chunks, 1, { ('%2d  '):format(row), 'QuizDim' })
      end
      rows[#rows + 1] = chunks
      skipped = false
    elseif not skipped and not brief then
      rows[#rows + 1] = { { ' ⋮', 'QuizDim' } }
      skipped = true
    end
  end
  return rows
end

-- Cuts prose into lines of at most `width` cells.
local function wrap(text, width)
  local lines, line = {}, ''
  for word in text:gmatch('%S+') do
    if line ~= '' and vim.fn.strdisplaywidth(line .. ' ' .. word) > width then
      lines[#lines + 1] = line
      line = word
    else
      line = line == '' and word or (line .. ' ' .. word)
    end
  end
  if line ~= '' then
    lines[#lines + 1] = line
  end
  return lines
end

-- The steps of the par solution as rows: the keys of each and what they do
-- and, under a step that changes the text or moves the cursor, the lines it
-- touched with the cursor marked. The text after the last step is the goal,
-- which the breakdown shows already.
local function step_rows(task)
  local width = 0
  for _, step in ipairs(task.steps) do
    width = math.max(width, vim.fn.strdisplaywidth(A.show(A.parse(step[1]))))
  end
  local rows, keys = {}, ''
  local before = { lines = task.start, cursor = task.cursor }
  for i, step in ipairs(task.steps) do
    keys = keys .. step[1]
    -- What a step does is prose, as wide as the rest with its keys beside it.
    for j, text in ipairs(wrap(step[2], PROSE - width - 3)) do
      local shown = j == 1 and A.show(A.parse(step[1])) or ''
      rows[#rows + 1] = { { ui.pad(shown, width + 3), 'QuizKey' }, { text } }
    end
    if i < #task.steps then
      local after = Replay.after(task, keys)
      local _, marks = ui.diff(before.lines, after.lines)
      local moved = not vim.deep_equal(before.cursor, after.cursor)
      if next(marks) or moved then
        for _, chunks in ipairs(excerpt(after.lines, marks, after.cursor, true)) do
          table.insert(chunks, 1, { string.rep(' ', width + 5) })
          rows[#rows + 1] = chunks
        end
      end
      before = after
    end
  end
  return rows
end

-- The keys of an attempt in groups, on as many lines as they need.
local function grouped(log, width)
  local lines, line = {}, ''
  for _, names in ipairs(A.groups(log)) do
    local group = A.show(names)
    if line ~= '' and vim.fn.strdisplaywidth(line .. ' ' .. group) > width then
      lines[#lines + 1] = line
      line = group
    else
      line = line == '' and group or (line .. ' ' .. group)
    end
  end
  if line ~= '' then
    lines[#lines + 1] = line
  end
  return lines
end

--- What the keys of an attempt are, next to the solutions the task lists:
--- 'par', 'also' (a listed alternative), 'under' (fewer keys than par, and
--- none of the listed solutions) or nil.
function M.standing(task, record)
  if not record.typed or record.status == 'skipped' then
    return
  end
  if vim.deep_equal(record.typed, task.solution) then
    return 'par'
  end
  for _, other in ipairs(task.also or {}) do
    if vim.deep_equal(record.typed, A.parse(other[1])) then
      return 'also'
    end
  end
  return record.keys < task.par and 'under' or nil
end

local STANDING = {
  par = 'The same keys as par.',
  also = 'The same keys as one of the other solutions below.',
  under = 'Fewer keys than par, by a way that is not listed here.',
}

--- The breakdown of a task as lines of { text, highlight } chunks.
---@param task table a prepared task
---@param record? table the attempt to show with it
---@param indent? string put before every line
function M.lines(task, record, indent)
  indent = indent or '  '
  local L = {}
  -- A part: its name beside its first row, the other rows under that one.
  local function part(name, rows)
    for i, chunks in ipairs(rows) do
      local line = { { indent .. ui.pad(i == 1 and name or '', LABEL), 'QuizDim' } }
      L[#L + 1] = vim.list_extend(line, chunks)
    end
  end
  local function gap()
    L[#L + 1] = {}
  end
  -- A solution: its keys and their number, then the notes on it.
  local function solution(name, keys, notes, count_note)
    local rows = {
      {
        { ui.pad(A.show(keys, KEYS - 2), KEYS), 'QuizKey' },
        { ui.count(#keys) },
        { count_note and ('   ' .. count_note) or '', 'QuizDim' },
      },
    }
    for _, note in ipairs(notes) do
      for _, text in ipairs(wrap(note, PROSE)) do
        rows[#rows + 1] = { { text, 'QuizDim' } }
      end
    end
    part(name, rows)
  end

  -- Before and after

  if task.goal then
    local of_start, of_goal = ui.diff(task.start, task.goal)
    part('Before', excerpt(task.start, of_start, task.cursor))
    part('After', excerpt(task.goal, of_goal))
  else
    -- A task that only moves the cursor: where it is, and where it is to go.
    part('From', excerpt(task.start, { [task.cursor[1]] = {} }, task.cursor))
    part('To', excerpt(task.start, { [task.target[1]] = {} }, task.target))
  end
  gap()

  -- The par solution: its keys, its steps when it has several, and why

  solution('Par', task.solution, { task.why })
  if task.steps and #task.steps > 1 then
    gap()
    part('Steps', step_rows(task))
  end
  if task.reason then
    gap()
    local rows = {}
    for i, text in ipairs(wrap(task.reason, PROSE)) do
      rows[i] = { { text } }
    end
    part('Why', rows)
  end

  -- The attempt

  if record and record.typed and #record.typed > 0 then
    gap()
    local rows = {}
    local skipped = record.status == 'skipped'
    local note = skipped and 'then skipped' or ('in %.0fs'):format(record.secs)
    if record.hint then
      note = note .. ', with a hint'
    end
    for i, text in ipairs(grouped(record.log, KEYS - 2)) do
      rows[i] = { { ui.pad(text, KEYS) } }
    end
    vim.list_extend(rows[1], {
      { ui.count(record.keys) },
      { '   ' .. note, 'QuizDim' },
    })
    -- What the quiz saw in the keys. It reports; it does not diagnose.
    local standing = M.standing(task, record)
    if standing then
      rows[#rows + 1] = { { STANDING[standing], 'QuizGood' } }
    end
    -- The warm-up has no technique.
    for _, id in ipairs(task.tech or {}) do
      local technique = A.technique(id)
      rows[#rows + 1] = {
        {
          record.used[id] and 'Used: ' or 'Not used: ',
          record.used[id] and 'QuizGood' or 'QuizFair',
        },
        { technique.name, 'QuizDim' },
      }
    end
    for _, habit in ipairs(A.habit_list) do
      local times = record.habits[habit.id]
      if times then
        rows[#rows + 1] = {
          { 'Seen: ', 'QuizFair' },
          { habit.what .. (times > 1 and (', %d times'):format(times) or '') .. '.', 'QuizDim' },
        }
        for _, text in ipairs(wrap(habit.fix, PROSE - 6)) do
          rows[#rows + 1] = { { '      ' .. text, 'QuizDim' } }
        end
      end
    end
    part('You', rows)
  end

  -- The other solutions

  for i, other in ipairs(task.also or {}) do
    if i == 1 then
      gap()
    end
    local keys = A.parse(other[1])
    solution(
      i == 1 and 'Also' or '',
      keys,
      { other[2], other[3] },
      #keys < task.par and 'fewer than par' or nil
    )
  end

  -- What to read

  if task.help then
    gap()
    part('Read', { { { ':help ' .. table.concat(task.help, '   :help '), 'QuizDim' } } })
  end
  return L
end

return M

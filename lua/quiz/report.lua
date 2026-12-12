-- The report of a run. Its first half is the run: the score, every task with
-- its breakdown under a fold, the habits, the slow tasks. Its second half is
-- where things stand over all the runs: what is still open and what to study.
local A = require('quiz.analyze')
local Breakdown = require('quiz.breakdown')
local C = require('quiz.challenges')
local Store = require('quiz.store')
local Study = require('quiz.study')
local ui = require('quiz.ui')

local M = {}

local api = vim.api
local pad, fit = ui.pad, ui.fit

-- A solved task took a while when it ran past this many seconds: time to read
-- it, plus time per key of the par solution.
local SLOW_BASE, SLOW_PER_KEY = 12, 1.5

-- How many techniques of the study list are shown in full.
local STUDY_IN_FULL = 3

local MARK = {
  par = { '●', 'QuizGood' },
  over = { '◐', 'QuizFair' },
  far = { '○', 'QuizBad' },
  skipped = { '✗', 'QuizBad' },
}
-- The tasks are listed with the gaps first.
local RANK = { skipped = 1, far = 2, over = 3, par = 4 }

local EVIDENCE = {
  never = { 'Never used', 'QuizBad' },
  some = { 'Used in some tasks, not others', 'QuizFair' },
  over = { 'Used, but over par', 'QuizFair' },
}

local function level(score)
  return score >= 80 and 'QuizGood' or score >= 50 and 'QuizFair' or 'QuizBad'
end

local function plural(n, one)
  return n == 1 and ('1 ' .. one) or (n .. ' ' .. one .. 's')
end

-- The score a skill had in the last whole quiz that tested it. A drill picks
-- its tasks by what was missed, so its score says little about the skill.
local function previous_score(history, skill_id)
  for i = #history, 1, -1 do
    local run = history[i]
    local skill = Store.is_whole(run.label) and run.skills and run.skills[skill_id]
    if skill then
      return skill.score
    end
  end
end

-- One task on one line: its mark, what it asked, the keys against par.
local function task_row(mark, text, keys, par, notes)
  return {
    { ' ' .. mark[1] .. ' ', mark[2] },
    { fit(text, 68) },
    keys > 0 and { ' ' .. ui.count(keys) } or { ' ' .. pad(' skipped', 8), 'QuizDim' },
    { ('   par %2d'):format(par), 'QuizDim' },
    { #notes > 0 and ('   ' .. table.concat(notes, ', ')) or '', 'QuizDim' },
  }
end

--- The report as lines of { text, highlight } chunks, and the line ranges
--- that fold.
---@param run table from Store.summarize()
---@param results table[] the records `run` was made from
---@param history table[] the runs before this one
---@return { lines: table[], folds: integer[][] }
function M.build(run, results, history)
  local L, folds = {}, {}
  local function line(...)
    L[#L + 1] = { ... }
  end
  local function heading(text, note)
    line()
    line({ ' ' .. text, 'QuizTitle' }, { note and ('   ' .. note) or '', 'QuizDim' })
  end
  -- Folds the lines from `first` to the last one so far. Closed, a fold
  -- shows its first line.
  local function fold(first)
    folds[#folds + 1] = { first, #L }
  end

  local n = { par = 0, over = 0, far = 0, skipped = 0, under = 0 }
  local typed, par = 0, 0
  for _, r in ipairs(results) do
    n[r.status] = n[r.status] + 1
    if r.status ~= 'skipped' then
      typed, par = typed + r.keys, par + r.par
      if r.keys < r.par then
        n.under = n.under + 1
      end
    end
  end

  line(
    { ' Editing quiz', 'QuizTitle' },
    { ' · ' .. run.label .. ' · ' .. os.date('%a %d %b %Y, %H:%M', run.at), 'QuizDim' }
  )

  -- This run

  heading('THIS RUN')
  local minutes = math.max(1, math.floor(run.secs / 60 + 0.5))
  local done = plural(#results, 'task')
  if run.left then
    done = ('%d of %d tasks'):format(#results, #results + run.left)
  end
  local took = ('   %s in %d min'):format(done, minutes)
  line({ ' Score ' }, { run.score .. '%', level(run.score) }, { took, 'QuizDim' })
  line(
    { ' ' },
    { MARK.par[1] .. ' ' .. n.par .. ' at par', MARK.par[2] },
    { n.under > 0 and (' (' .. n.under .. ' under it)') or '', 'QuizDim' },
    { '   ' },
    { MARK.over[1] .. ' ' .. n.over .. ' with a shorter way', MARK.over[2] },
    { '   ' },
    { MARK.far[1] .. ' ' .. n.far .. ' the long way', MARK.far[2] },
    { '   ' },
    { MARK.skipped[1] .. ' ' .. n.skipped .. ' skipped', MARK.skipped[2] }
  )
  if par > 0 then
    line({
      string.format(' Keystrokes on the solved tasks: %d typed, %d at par.', typed, par),
      'QuizDim',
    })
  end
  -- Par is the technique a task teaches, not a record to beat. A solution
  -- under it that is not among the listed ones gets a line here, no more.
  for _, r in ipairs(results) do
    if Breakdown.standing(r.task, r) == 'under' then
      line(
        { ' Under par by a way that is not listed: ', 'QuizDim' },
        { A.show(r.typed, 40), 'QuizKey' },
        { ' · ' .. r.task.task, 'QuizDim' }
      )
    end
  end

  -- Skills, for a whole quiz: a drill does not sample them.

  if Store.is_whole(run.label) then
    local skills = {}
    for _, skill in ipairs(C.skills) do
      local summary = (run.skills or {})[skill.id]
      if summary then
        local marks = {}
        for _, r in ipairs(results) do
          if r.skill == skill.id then
            marks[#marks + 1] = MARK[r.status]
          end
        end
        skills[#skills + 1] = {
          id = skill.id,
          name = skill.name,
          score = summary.score,
          marks = marks,
          order = #skills,
        }
      end
    end
    -- Equal scores keep the order of the skill list.
    table.sort(skills, function(a, b)
      return a.score == b.score and a.order < b.order or a.score < b.score
    end)

    heading('SKILLS, weakest first')
    for _, skill in ipairs(skills) do
      local filled = math.floor(skill.score / 10 + 0.5)
      local chunks = {
        { '   ' .. pad(skill.name, 42) },
        { string.rep('█', filled), level(skill.score) },
        { string.rep('░', 10 - filled), 'QuizDim' },
        { string.format(' %3d%%   ', skill.score) },
      }
      for _, mark in ipairs(skill.marks) do
        chunks[#chunks + 1] = { mark[1] .. ' ', mark[2] }
      end
      local before = previous_score(history, skill.id)
      if before then
        chunks[#chunks + 1] =
          { string.rep(' ', 2 * (4 - #skill.marks)) .. '  was ' .. before .. '%', 'QuizDim' }
      end
      line(unpack(chunks))
    end
  end

  -- Tasks: a line each, with the breakdown folded under it.

  local ordered = {}
  for i, r in ipairs(results) do
    ordered[i] = { r = r, idx = i }
  end
  table.sort(ordered, function(a, b)
    local x, y = RANK[a.r.status], RANK[b.r.status]
    return x == y and a.idx < b.idx or x < y
  end)

  heading('TASKS, gaps first', '<CR> opens one, zR all of them')
  for _, item in ipairs(ordered) do
    local r = item.r
    local notes = {}
    if r.status == 'skipped' and r.keys > 0 then
      notes[#notes + 1] = 'then skipped'
    elseif r.status ~= 'skipped' then
      notes[#notes + 1] = ('%.0fs'):format(r.secs)
    end
    if r.hint then
      notes[#notes + 1] = 'with a hint'
    end
    line(unpack(task_row(MARK[r.status], r.task.task, r.keys, r.par, notes)))
    local first = #L
    line()
    vim.list_extend(L, Breakdown.lines(r.task, r, '      '))
    line()
    fold(first)
  end

  -- Habits

  local counts = {}
  for _, r in ipairs(results) do
    for id, count in pairs(r.habits) do
      counts[id] = (counts[id] or 0) + count
    end
  end
  local shown = false
  for _, habit in ipairs(A.habit_list) do
    if counts[habit.id] then
      if not shown then
        heading('HABITS THAT COST KEYS')
        shown = true
      end
      line({ string.format('   %2d×  ', counts[habit.id]), 'QuizFair' }, { habit.what })
      line({ '        ' .. habit.fix, 'QuizDim' })
    end
  end

  -- Slow

  local slow = {}
  for _, r in ipairs(results) do
    local allowed = SLOW_BASE + SLOW_PER_KEY * r.par
    if r.status == 'par' and r.secs > allowed then
      slow[#slow + 1] = r
    end
  end
  if #slow > 0 then
    table.sort(slow, function(a, b)
      return a.secs > b.secs
    end)
    heading('RIGHT, BUT SLOW TO COME')
    for i = 1, math.min(5, #slow) do
      local r = slow[i]
      line(
        { '   ' .. fit(r.task.task, 68) },
        { string.format(' %3.0fs for %s', r.secs, plural(r.keys, 'key')), 'QuizDim' }
      )
    end
  end

  -- Where you stand: over every run, not this one alone.

  local kept = Store.tasks()
  local tried, closed = 0, 0
  for _, task in ipairs(C.in_rounds()) do
    local last = kept[task.id]
    if last then
      tried = tried + 1
      closed = closed + (last.closed and 1 or 0)
    end
  end
  local open = tried - closed

  heading('WHERE YOU STAND', 'by the latest result of every task tried so far')
  line(
    { (' %d of the %d tasks tried'):format(tried, #C.in_rounds()) },
    { '   ' },
    { closed .. ' closed', 'QuizGood' },
    { '   ' },
    { open .. ' open', open > 0 and 'QuizFair' or 'QuizGood' }
  )
  line({
    ' A task closes when it is solved at par, without a hint, on a later day than the attempt before.',
    'QuizDim',
  })

  -- What to study

  local study = Study.list(kept)
  local function next_step(row)
    local drill = ':Quiz ' .. row.technique.id
    -- A technique that is only ever the second one of a task has no :help of
    -- its own here.
    local read = 'read the breakdowns, '
    if #row.help > 0 then
      local tags = table.concat(vim.list_slice(row.help, 1, 2), '   :help ')
      read = 'read the breakdowns and :help ' .. tags .. '   '
    end
    if row.evidence == 'never' then
      return { { read .. 'then drill it: ' }, { drill, 'QuizKey' } }
    elseif row.evidence == 'some' then
      return { { 'skip the reading and drill it: ' }, { drill, 'QuizKey' } }
    elseif row.evidence == 'over' then
      return {
        { 'compare your keys with the steps in the breakdowns, then drill it: ' },
        { drill, 'QuizKey' },
      }
    end
    return { { drill, 'QuizKey' }, { ' drills it' } }
  end
  local function seen(row)
    if row.evidence == 'never' then
      return row.known == 1 and 'not in the 1 task tried'
        or ('in none of the %d tasks tried'):format(row.known)
    elseif row.evidence == 'some' then
      return ('in %d of the %d tasks tried'):format(row.used, row.known)
    elseif row.known == 1 then
      return 'in the 1 task tried'
    end
    return ('in all %d tasks tried'):format(row.known)
  end

  if #study > 0 then
    heading('WHAT TO STUDY, the first one first')
  end
  for i = 1, math.min(STUDY_IN_FULL, #study) do
    local row = study[i]
    if i > 1 then
      line()
    end
    line(
      { ('  %d  '):format(i), 'QuizDim' },
      { pad(row.technique.name, 50), 'QuizTitle' },
      { A.tiers[row.technique.tier], 'QuizDim' }
    )
    local evidence = EVIDENCE[row.evidence]
    if evidence then
      line({ '     ' }, { evidence[1], evidence[2] }, { ' · ' .. seen(row), 'QuizDim' })
    end
    line({ '     Next: ', 'QuizDim' }, unpack(next_step(row)))
    for _, miss in ipairs(row.misses) do
      local last, task = miss.last, C.prepare(miss.task)
      line({ '    ' }, unpack(task_row(MARK[last.status], task.task, last.keys, task.par, {})))
    end
  end
  if #study > STUDY_IN_FULL then
    line()
    line({ (' and %d more, a line each'):format(#study - STUDY_IN_FULL), 'QuizDim' })
    local first = #L
    for i = STUDY_IN_FULL + 1, #study do
      local row = study[i]
      local evidence = EVIDENCE[row.evidence]
      line(
        { ('  %2d  '):format(i), 'QuizDim' },
        { pad(row.technique.name, 50) },
        { pad(A.tiers[row.technique.tier], 12), 'QuizDim' },
        { pad(':Quiz ' .. row.technique.id, 18), 'QuizKey' },
        { plural(#row.misses, 'task') .. ' missed', 'QuizDim' },
        { evidence and (' · ' .. evidence[1]:lower()) or '', 'QuizDim' }
      )
    end
    fold(first)
  end

  -- Next

  heading('NEXT')
  local function command(name, what)
    line({ '   ' .. pad(name, 18), 'QuizKey' }, { what })
  end
  if run.left then
    command(':Quiz', 'carry on where you stopped: ' .. plural(run.left, 'task') .. ' to go')
  end
  if open > 0 then
    command(':Quiz missed', 'drill the ' .. plural(open, 'task') .. ' still open')
  end
  if study[1] then
    command(':Quiz ' .. study[1].technique.id, 'drill the first technique to study')
  end
  if not run.left then
    command(':Quiz', 'a whole quiz again; each skill shows what it scored last time')
  end
  command(':Quiz report', 'this report again')
  line()
  line(
    { ' <CR>', 'QuizKey' },
    { ' open or close a fold   ', 'QuizDim' },
    { 'zR', 'QuizKey' },
    { ' open them all   ', 'QuizDim' },
    { 'K', 'QuizKey' },
    { ' the :help under the cursor   ', 'QuizDim' },
    { 'q', 'QuizKey' },
    { ' close this report', 'QuizDim' }
  )
  line({ ' Runs are kept in ' .. vim.fn.fnamemodify(Store.history_path, ':~'), 'QuizDim' })
  return { lines = L, folds = folds }
end

-- Opens the :help tag under the cursor, or the first one on the line.
local function help_under_cursor()
  local text = api.nvim_get_current_line()
  local col = api.nvim_win_get_cursor(0)[2] + 1
  local tag, from, to, found = nil, nil, 0, nil
  while true do
    from, to, found = text:find(':help (%S+)', to + 1)
    if not from then
      break
    end
    if not tag or (col >= from and col <= to) then
      tag = found
    end
  end
  if not tag then
    return vim.notify('Quiz: no :help on this line.', vim.log.levels.INFO)
  end
  if not pcall(vim.cmd.help, tag) then
    vim.notify(('Quiz: no help for "%s".'):format(tag), vim.log.levels.WARN)
  end
end

--- Turns a window into the report of a run.
---@param win integer
---@param run table from Store.summarize()
---@param results table[] the records `run` was made from
---@param history table[] the runs before this one
function M.open(win, run, results, history)
  local report = M.build(run, results, history)
  local buf = ui.scratch()
  ui.render(buf, report.lines)
  ui.set_win(win, { winfixbuf = false })
  api.nvim_win_set_buf(win, buf)
  ui.set_win(win, {
    number = false,
    relativenumber = false,
    list = false,
    -- The line under the cursor is the one <CR> and K act on.
    cursorline = true,
    signcolumn = 'no',
    statuscolumn = '',
    wrap = false,
    winbar = '',
    winfixheight = false,
    -- A closed fold shows its first line as it is, with a mark in the fold
    -- column in place of the usual line of dots.
    foldenable = true,
    foldmethod = 'manual',
    foldtext = '',
    foldcolumn = '1',
    foldlevel = 0,
    fillchars = 'fold: ,foldopen:▾,foldclose:▸,foldsep: ',
    winhighlight = 'Folded:QuizPlain,FoldColumn:QuizDim',
  })
  api.nvim_win_call(win, function()
    vim.cmd('normal! zE')
    for _, range in ipairs(report.folds) do
      vim.cmd(('%d,%dfold'):format(range[1], range[2]))
    end
    api.nvim_win_set_cursor(win, { 1, 0 })
  end)
  api.nvim_set_current_win(win)

  local function map(lhs, action, desc)
    vim.keymap.set('n', lhs, action, { buffer = buf, nowait = true, desc = desc })
  end
  map('q', function()
    if #api.nvim_list_tabpages() > 1 then
      vim.cmd.tabclose()
    else
      vim.cmd.enew()
    end
  end, 'Close the quiz report')
  map('<CR>', function()
    if vim.fn.foldlevel('.') > 0 then
      vim.cmd('normal! za')
    end
  end, 'Open or close the fold under the cursor')
  map('K', help_under_cursor, 'Open the :help under the cursor')
end

return M

-- :Quiz: short editing tasks, each with its keystrokes counted against a
-- known short solution. The report at the end shows which parts of Neovim I
-- know, which I reach for, and which I work around.
--
-- This file runs a quiz. The rest of lua/quiz/:
--   challenges.lua  the tasks
--   analyze.lua     reads the keys of an attempt: commands, techniques, habits
--   store.lua       what is kept between sessions
--   report.lua      the report of a run
--   study.lua       what to study, from the latest result of every task
--   breakdown.lua   one task explained, for the report and the float after a task
--   replay.lua      runs keys on a task, to see what they do
--   state.lua       what a task changes outside its buffer, noted and put back
--   check.lua       :Quiz check
--   ui.lua          what the screens share
local A = require('quiz.analyze')
local Breakdown = require('quiz.breakdown')
local C = require('quiz.challenges')
local R = require('quiz.report')
local State = require('quiz.state')
local Store = require('quiz.store')
local ui = require('quiz.ui')

local M = {}

local api, uv = vim.api, vim.uv
local set_win, scratch, render, pad = ui.set_win, ui.scratch, ui.render, ui.pad
local ns = api.nvim_create_namespace('quiz')
local diff_ns = api.nvim_create_namespace('quiz.diff')
local key_ns = api.nvim_create_namespace('quiz.keys')
local SECONDS_PER_TASK = 35

-- The running quiz, nil when none is open.
--   tab, win, goal_win, prompt_win, goal_buf, prompt_buf: the layout
--   buf      the buffer being edited; a new one for every task
--   tasks    the tasks of this run; `idx` is the current one
--   phase    'intro', 'play', 'result' or 'report'
--   cur      the state of the current task, see show_task()
--   results  one record per scored task
--   modal    the floating window that has the keyboard, if any
--   id       when the quiz was begun; it stays when the quiz is carried on
--   started  when this sitting began; `before` is the seconds of earlier ones
local S

-- Window options. The three windows are stacked and as wide as the screen, so
-- that a long line and its goal are both in view.
local PLAIN_WIN = {
  signcolumn = 'no',
  foldcolumn = '0',
  foldenable = false,
  spell = false,
  wrap = false,
  conceallevel = 0,
  statuscolumn = '',
}
-- Trailing spaces and tabs are part of the text to match, so they show.
local TEXT_WIN = vim.tbl_extend('force', PLAIN_WIN, {
  number = true,
  list = true,
  listchars = 'tab:» ,trail:·,nbsp:␣',
})
local WORK_WIN = vim.tbl_extend('force', TEXT_WIN, {
  winbar = '%#QuizTitle# Edit here',
  -- Keeps the window's buffer against :bnext or a file picker.
  winfixbuf = true,
  winfixheight = true,
})
local GOAL_WIN = vim.tbl_extend('force', TEXT_WIN, {
  winbar = '%#QuizTitle# Goal',
  relativenumber = false,
  cursorline = false,
  winfixbuf = true,
})
local PROMPT_WIN = vim.tbl_extend('force', PLAIN_WIN, {
  number = false,
  relativenumber = false,
  cursorline = false,
  list = false,
  wrap = true,
  linebreak = true,
  winbar = '',
  winfixbuf = true,
  winfixheight = true,
})

-- Shows a buffer in the editing window. A window takes its local options
-- afresh for every new buffer, so they are set again. The buffer it showed
-- before is wiped on leaving the window.
local function show_in_work_win(buf)
  set_win(S.win, { winfixbuf = false })
  api.nvim_win_set_buf(S.win, buf)
  set_win(S.win, WORK_WIN)
end

-- Tasks

--- The tasks for :Quiz {arg}, and what the selection is called. Nil when
--- `arg` names no selection; the list is empty when it has no task to give.
---@return table[]? tasks
---@return string? name
local function pick(arg)
  if arg == 'full' then
    return C.in_rounds(), 'the full quiz'
  elseif arg == 'short' then
    return C.in_rounds(1), 'the short one, a task per skill'
  elseif arg == 'missed' then
    return Store.open(), 'the tasks still open'
  end
  local technique = A.technique(arg)
  if technique then
    return C.with_technique(arg), technique.name
  end
end

local is_whole = Store.is_whole

local function minutes(tasks)
  return math.max(1, math.floor(tasks * SECONDS_PER_TASK / 60 + 0.5))
end

-- Stopping and carrying on

-- The seconds a quiz has taken, over all its sittings.
local function elapsed(quiz)
  return quiz.before + (uv.hrtime() - quiz.started) / 1e9
end

-- Writes down how far a whole quiz has come, so that it can be carried on
-- after Neovim is closed. A drill is short enough to start over.
local function remember()
  if not is_whole(S.label) then
    return
  end
  local ids = {}
  for i = S.offset + 1, #S.tasks do
    ids[#ids + 1] = S.tasks[i].id
  end
  Store.keep({
    id = S.id,
    label = S.label,
    at = os.time(),
    secs = math.floor(elapsed(S)),
    ids = ids,
    results = vim.tbl_map(Store.attempt, S.results),
  })
end

-- The quiz that was left unfinished, ready to carry on with: its tasks, the
-- finished ones first, and the records of those. A task that has gone from
-- challenges.lua since is left out, and so is one whose plugin has.
local function unfinished()
  local kept = Store.unfinished()
  local sound = kept
    and is_whole(kept.label)
    and type(kept.ids) == 'table'
    and type(kept.results) == 'table'
  if not sound then
    return
  end
  local attempts = {}
  for _, attempt in ipairs(kept.results) do
    attempts[attempt.id] = attempt
  end
  local tasks, results, left = {}, {}, {}
  for _, id in ipairs(kept.ids) do
    local task, attempt = C.get(id), attempts[id]
    if task and attempt then
      results[#results + 1] = Store.record(task, attempt)
      tasks[#tasks + 1] = task
    elseif task and C.available(task) then
      left[#left + 1] = task
    end
  end
  if #results == 0 then
    return
  end
  return {
    id = kept.id,
    label = kept.label,
    at = kept.at,
    secs = kept.secs,
    results = results,
    tasks = vim.list_extend(tasks, left),
    left = #left,
  }
end

-- Floating windows that take the keyboard

local function close_modal()
  if S and S.modal then
    local win = S.modal.win
    S.modal = nil
    if api.nvim_win_is_valid(win) then
      api.nvim_win_close(win, true)
    end
  end
end

--- Opens a centered float. While it is open only the keys in `keys` do
--- anything: on_key() below swallows the rest.
---@param keys table<string, function> key name -> action
---@param footer? table[] chunks for the bottom border, where they stay in
---   view when the text is taller than the screen and scrolls
local function open_modal(title, lines, keys, footer)
  close_modal()
  local buf = scratch()
  local text = render(buf, lines)
  local width = 0
  for _, line in ipairs(text) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  width = math.min(width + 2, vim.o.columns - 4)
  local height = math.min(#text, vim.o.lines - 6)
  local win = api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.floor((vim.o.columns - width) / 2),
    style = 'minimal',
    -- With 'winborder' set, the float follows it.
    border = vim.o.winborder == '' and 'rounded' or nil,
    title = ' ' .. title .. ' ',
    title_pos = 'center',
    footer = footer,
    footer_pos = footer and 'center' or nil,
  })
  set_win(win, { wrap = false, cursorline = false })
  S.modal = { win = win, keys = keys }
end

-- An action that scrolls the float by a number of lines, as far as its text
-- goes. The keys that scroll are swallowed like any other, so it moves the
-- view itself.
local function scroll(lines)
  return function()
    local win = S and S.modal and S.modal.win
    if not (win and api.nvim_win_is_valid(win)) then
      return
    end
    api.nvim_win_call(win, function()
      local last = math.max(1, api.nvim_buf_line_count(0) - api.nvim_win_get_height(win) + 1)
      local top = math.min(math.max(1, vim.fn.line('w0') + lines), last)
      vim.fn.winrestview({ topline = top, lnum = top })
    end)
  end
end

-- The task on screen

local function fill_prompt()
  local cur = S.cur
  local task = cur.task
  local title = 'Warm-up · not scored'
  if task.skill then
    title = ('%s · task %d of %d'):format(C.skill_name(task.skill), S.idx - S.offset, S.count)
  end
  if cur.practice then
    title = title .. ' · practice, not scored'
  end
  local lines = {
    { { ' ' .. title, 'QuizTitle' } },
    {},
    { { ' ' .. task.task } },
  }
  if cur.hint then
    lines[#lines + 1] = { { ' Hint: ' .. (task.hint or 'none for this one.'), 'QuizFair' } }
  end
  lines[#lines + 1] = {}
  lines[#lines + 1] = {
    { ' ZH', 'QuizKey' },
    { ' hint   ', 'QuizDim' },
    { 'ZR', 'QuizKey' },
    { ' start the task over   ', 'QuizDim' },
    { 'ZS', 'QuizKey' },
    { " skip: I don't know a good way   ", 'QuizDim' },
    { 'ZQ', 'QuizKey' },
    { ' stop and see the report', 'QuizDim' },
  }
  render(S.prompt_buf, lines)
  -- As tall as its text: on a narrow screen the long lines wrap.
  api.nvim_win_set_height(S.prompt_win, api.nvim_win_text_height(S.prompt_win, {}).all)
end

local function fill_goal()
  local task = S.cur.task
  local lines = task.goal or { ' Nothing to edit: move the cursor to the highlighted place.' }
  vim.bo[S.goal_buf].modifiable = true
  api.nvim_buf_set_lines(S.goal_buf, 0, -1, false, lines)
  vim.bo[S.goal_buf].modifiable = false
  api.nvim_buf_clear_namespace(S.goal_buf, diff_ns, 0, -1)
  set_win(S.goal_win, { number = task.goal ~= nil })

  -- The editing window is as tall as its text, with its title and a spare
  -- line, so that the goal sits right under it. The goal takes the rest, and
  -- at least what it needs, up to half of the room on a small screen.
  local shared = api.nvim_win_get_height(S.win) + api.nvim_win_get_height(S.goal_win)
  local goal_height = math.min(#lines + 1, math.floor(shared / 2))
  local work_height = math.min(math.max(#task.start, #lines) + 2, shared - goal_height)
  api.nvim_win_set_height(S.win, work_height)
  api.nvim_win_set_height(S.goal_win, shared - work_height)
end

-- Highlights what still differs between the buffer and the goal, in both.
local function show_diff(have, want)
  local of_have, of_want = ui.diff(have, want)
  for buf, lines in pairs({ [S.buf] = of_have, [S.goal_buf] = of_want }) do
    api.nvim_buf_clear_namespace(buf, diff_ns, 0, -1)
    for row, mark in pairs(lines) do
      local group, from, to = mark[1], mark[2], mark[3]
      api.nvim_buf_set_extmark(buf, diff_ns, row - 1, 0, { line_hl_group = group })
      if from and to > from then
        api.nvim_buf_set_extmark(
          buf,
          diff_ns,
          row - 1,
          from,
          { end_col = to, hl_group = 'QuizChangeText' }
        )
      end
    end
  end
end

local finish_task, show_task, show_report

-- A key of the quiz itself (ZH, ZS...). Its keystrokes are not the player's.
-- Ends the recording of a macro that a task was left in the middle of.
local function stop_recording()
  if vim.fn.reg_recording() ~= '' then
    vim.cmd('normal! q')
  end
end

-- Puts back what the task in play changed outside its buffer: my registers,
-- search and histories are then as the task found them. Not after a task that
-- was left for another window: what was yanked or run there is mine, and it
-- cannot be told from what the task did.
local function put_back()
  local cur = S.cur
  if cur and cur.state then
    if not cur.left then
      State.restore(cur.state)
    end
    cur.state = nil
  end
end

local function control(lhs, action)
  local names = A.parse(lhs)
  return function()
    if not (S and S.phase == 'play') then
      return
    end
    local log = S.cur.log
    for i = #names, 1, -1 do
      if log[#log] and log[#log].k == names[i] then
        log[#log] = nil
      end
    end
    action()
  end
end

-- Puts the current task in a new buffer in the editing window.
local function fill_work()
  local task = S.cur.task
  local buf = ui.work_buffer(task)

  if task.target then
    local row, col = task.target[1] - 1, task.target[2]
    if col then
      api.nvim_buf_set_extmark(
        buf,
        ns,
        row,
        col,
        { end_col = col + 1, hl_group = 'QuizTarget', priority = 200 }
      )
    else
      api.nvim_buf_set_extmark(buf, ns, row, 0, { line_hl_group = 'QuizTargetLine' })
    end
  end

  local keys = {
    ZH = function()
      S.cur.hint = true
      fill_prompt()
    end,
    ZR = function()
      stop_recording()
      show_task(S.cur)
    end,
    ZS = function()
      finish_task('skipped')
    end,
    ZQ = function()
      show_report()
    end,
  }
  for lhs, action in pairs(keys) do
    vim.keymap.set('n', lhs, control(lhs, action), { buffer = buf, nowait = true })
  end

  show_in_work_win(buf)
  api.nvim_win_set_cursor(S.win, { task.cursor[1], task.cursor[2] })
  S.buf = buf
end

-- Ends the task once the buffer is what the task asks for.
local function check()
  if not (S and S.phase == 'play' and api.nvim_buf_is_valid(S.buf)) then
    return
  end
  local cur = S.cur
  local task = cur.task
  local tick = api.nvim_buf_get_changedtick(S.buf)
  if tick ~= cur.tick then
    cur.tick = tick
    local lines = api.nvim_buf_get_lines(S.buf, 0, -1, false)
    cur.matches = vim.deep_equal(lines, task.goal or task.start)
    if task.goal then
      show_diff(lines, task.goal)
    end
  end

  -- Nothing ends before a key is typed, or in the middle of a command.
  local idle = api.nvim_get_mode().mode == 'n' and api.nvim_get_current_buf() == S.buf
  if #cur.log == 0 or not idle or not cur.matches then
    return
  end
  if task.target then
    local pos = api.nvim_win_get_cursor(S.win)
    if pos[1] ~= task.target[1] or (task.target[2] and pos[2] ~= task.target[2]) then
      return
    end
  end
  finish_task('solved')
end

--- Shows the current task. `again` is the state of the attempt it restarts.
function show_task(again)
  local now = uv.hrtime()
  -- The highlight of an earlier search would show in the task. It goes off
  -- before the editor is noted, so that put_back() leaves it off: after a
  -- task my search pattern is back, and the next n shows it again.
  vim.cmd('nohlsearch')
  S.phase = 'play'
  S.cur = {
    task = S.tasks[S.idx],
    log = {}, -- { k = key name, m = mode } for every key typed
    cmds = {}, -- the Ex commands that were run
    practice = S.practice,
    shown = again and again.shown or now,
    restarts = again and again.restarts + 1 or 0,
    hint = again and again.hint,
    -- For put_back(): the editor as the task found it, and the window the
    -- task was left for, if it was. Both stay when the task is begun again.
    state = again and again.state or State.save(),
    left = again and again.left,
  }
  fill_work()
  fill_prompt()
  fill_goal()
  api.nvim_set_current_win(S.win)
  check()
end

local function next_task()
  close_modal()
  S.practice = nil
  S.idx = S.idx + 1
  if S.tasks[S.idx] then
    show_task()
  else
    show_report()
  end
end

local HEADLINE = {
  under = { '★ Under par', 'QuizGood' },
  par = { '● At par', 'QuizGood' },
  over = { '◐ Solved. There is a shorter way', 'QuizFair' },
  far = { '○ Solved, the long way', 'QuizBad' },
  skipped = { '✗ Skipped', 'QuizBad' },
}

--- Ends the current task, records it and shows how it went.
---@param outcome 'solved'|'skipped'
function finish_task(outcome)
  local cur = S.cur
  local task = cur.task
  S.phase = 'result'
  stop_recording()
  put_back()
  vim.bo[S.buf].modifiable = false

  local status = outcome == 'skipped' and 'skipped' or A.rate(#cur.log, task.par)
  local record = Store.record(task, {
    status = status,
    secs = (uv.hrtime() - cur.shown) / 1e9,
    at = os.time(),
    hint = cur.hint,
    log = cur.log,
    cmds = cur.cmds,
  })
  local typed = record.typed
  -- The warm-up and a second go at a task are not scored, and leave no trace.
  if task.skill and not cur.practice then
    S.results[#S.results + 1] = record
    Store.note(record)
    remember()
  end

  local headline = HEADLINE[(status == 'par' and #typed < task.par) and 'under' or status]
  local top = {
    {},
    { { '  ' .. headline[1], headline[2] }, { cur.hint and '  (with a hint)' or '', 'QuizDim' } },
    {},
  }
  local title = task.skill and ('Task %d of %d'):format(S.idx - S.offset, S.count) or 'Warm-up'
  local onward = S.tasks[S.idx + 1] and ' next task   ' or ' see the report   '
  local keys = {
    ['<CR>'] = next_task,
    r = function()
      close_modal()
      S.practice = true
      show_task()
    end,
    q = function()
      show_report()
    end,
  }
  local show_short, show_whole

  -- The short float: the solutions, a line each.
  function show_short()
    local lines = vim.list_extend({}, top)
    -- A solution: its keys and their number, with a note on the line below.
    local function row(label, solution, note, time)
      lines[#lines + 1] = {
        { '  ' .. pad(label, 6), 'QuizDim' },
        { pad(A.show(solution, 44), 46), label == 'you' and 'Normal' or 'QuizKey' },
        { ui.count(#solution) },
        { time and ('   in ' .. time) or '', 'QuizDim' },
      }
      if note then
        lines[#lines + 1] = { { '        ' .. note, 'QuizDim' } }
      end
    end
    if #typed > 0 then
      row('you', typed, nil, outcome == 'solved' and ('%.0fs'):format(record.secs) or nil)
    end
    row('par', task.solution, task.why)
    for _, other in ipairs(task.also or {}) do
      row('also', A.parse(other[1]), other[2])
    end
    if task.help then
      lines[#lines + 1] = {}
      lines[#lines + 1] = { { '  :help ' .. table.concat(task.help, '   :help '), 'QuizDim' } }
    end
    lines[#lines + 1] = {}
    lines[#lines + 1] = {
      { '  <CR>', 'QuizKey' },
      { onward, 'QuizDim' },
      { 'e', 'QuizKey' },
      { ' explain it   ', 'QuizDim' },
      { 'r', 'QuizKey' },
      { ' try it again   ', 'QuizDim' },
      { 'q', 'QuizKey' },
      { ' stop and see the report  ', 'QuizDim' },
    }
    open_modal(title, lines, vim.tbl_extend('force', keys, { e = show_whole }))
  end

  -- The whole breakdown, as the report has it. It may be taller than the
  -- screen, so it scrolls, with the keys on the border.
  function show_whole()
    local lines = vim.list_extend({}, top)
    vim.list_extend(lines, Breakdown.lines(task, record, '  '))
    lines[#lines + 1] = {}
    local half = math.max(1, math.floor((vim.o.lines - 6) / 2))
    local footer = {
      { ' j k ^D ^U', 'QuizKey' },
      { ' scroll   ', 'QuizDim' },
      { 'e', 'QuizKey' },
      { ' less   ', 'QuizDim' },
      { '<CR>', 'QuizKey' },
      { onward, 'QuizDim' },
      { 'r', 'QuizKey' },
      { ' try it again   ', 'QuizDim' },
      { 'q', 'QuizKey' },
      { ' stop ', 'QuizDim' },
    }
    open_modal(
      title,
      lines,
      vim.tbl_extend('force', keys, {
        e = show_short,
        j = scroll(1),
        k = scroll(-1),
        ['<Down>'] = scroll(1),
        ['<Up>'] = scroll(-1),
        ['<C-D>'] = scroll(half),
        ['<C-U>'] = scroll(-half),
      }),
      footer
    )
  end

  show_short()
end

-- Starting and stopping

local function on_key(_, typed)
  if not S then
    return
  end
  if S.modal then
    if not api.nvim_win_is_valid(S.modal.win) then
      S.modal = nil
    elseif api.nvim_get_current_win() == S.modal.win then
      local modal = S.modal
      local action = modal.keys[vim.fn.keytrans(typed)]
      if action then
        -- A second key can come before the action of the first has run. By
        -- then the float it was typed in may be closed, or another one.
        vim.schedule(function()
          if S and S.modal == modal then
            action()
          end
        end)
      end
      return ''
    end
    return
  end
  if S.phase ~= 'play' or typed == '' or api.nvim_get_current_buf() ~= S.buf then
    return
  end
  local log, mode = S.cur.log, api.nvim_get_mode().mode
  for _, key in ipairs(A.split(typed)) do
    local name = vim.fn.keytrans(key)
    if not A.is_noise(name) then
      log[#log + 1] = { k = name, m = mode }
    end
  end
  -- The key has not run yet: look at the buffer once it has.
  vim.schedule(check)
end

local function listen()
  vim.on_key(on_key, key_ns)
  local group = api.nvim_create_augroup('quiz', { clear = true })
  api.nvim_create_autocmd('CmdlineLeave', {
    group = group,
    desc = 'Note the Ex commands run during a quiz task',
    callback = function()
      local playing = S and S.phase == 'play' and api.nvim_get_current_buf() == S.buf
      if playing and vim.fn.getcmdtype() == ':' and not vim.v.event.abort then
        table.insert(S.cur.cmds, vim.fn.getcmdline())
      end
    end,
  })
  api.nvim_create_autocmd('WinEnter', {
    group = group,
    desc = 'Note that a quiz task was left for another window',
    callback = function()
      local win = api.nvim_get_current_win()
      local playing = S and S.phase == 'play'
      if playing and win ~= S.win and win ~= S.goal_win and win ~= S.prompt_win then
        S.cur.left = S.cur.left or win
      end
    end,
  })
  api.nvim_create_autocmd('CmdwinEnter', {
    group = group,
    desc = 'Take the command-line window for a part of a quiz task',
    callback = function()
      -- Neovim says that this window is the command-line window only after
      -- WinEnter: by now it is noted as another window.
      if S and S.phase == 'play' and S.cur.left == api.nvim_get_current_win() then
        S.cur.left = nil
      end
    end,
  })
  api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    desc = 'Keep what a quiz task changed out of what Neovim saves on exit',
    callback = function()
      if S then
        stop_recording()
        put_back()
      end
    end,
  })
  api.nvim_create_autocmd('WinClosed', {
    group = group,
    desc = 'End the quiz when one of its windows is closed',
    callback = function(ev)
      local win = tonumber(ev.match)
      if
        S
        and S.phase ~= 'report'
        and (win == S.win or win == S.goal_win or win == S.prompt_win)
      then
        vim.schedule(function()
          if S then
            show_report()
          end
        end)
      end
    end,
  })
end

local function open_layout()
  vim.cmd('tab split')
  S.tab = api.nvim_get_current_tabpage()
  S.win = api.nvim_get_current_win()
  -- An empty buffer, until the first task, in place of the one the tab opened with.
  show_in_work_win(scratch())
  S.goal_buf, S.prompt_buf = scratch(), scratch()
  S.goal_win = api.nvim_open_win(S.goal_buf, false, { split = 'below', win = S.win, height = 2 })
  S.prompt_win =
    api.nvim_open_win(S.prompt_buf, false, { split = 'above', win = S.win, height = 6 })
  set_win(S.goal_win, GOAL_WIN)
  set_win(S.prompt_win, PROMPT_WIN)
end

--- Closes the quiz without a report.
function M.stop()
  if not S then
    return
  end
  local session = S
  stop_recording()
  put_back()
  close_modal()
  S = nil
  vim.on_key(nil, key_ns)
  pcall(api.nvim_del_augroup_by_name, 'quiz')
  if api.nvim_tabpage_is_valid(session.tab) then
    -- After a :tabonly the quiz is in the last tab, which cannot be closed:
    -- an empty one takes its place.
    if #api.nvim_list_tabpages() == 1 then
      vim.cmd.tabnew()
    end
    pcall(vim.cmd.tabclose, api.nvim_tabpage_get_number(session.tab))
  end
end

--- Ends the quiz, or this sitting of it: saves the run and turns the quiz tab
--- into its report.
function show_report()
  if #S.results == 0 then
    return M.stop()
  end
  local session = S
  stop_recording()
  put_back()
  close_modal()
  S.phase = 'report'
  vim.on_key(nil, key_ns)
  pcall(api.nvim_del_augroup_by_name, 'quiz')
  S = nil

  local whole = is_whole(session.label)
  local left = whole and session.count - #session.results or 0
  if whole and left == 0 then
    Store.forget()
  end
  -- A run of this very quiz, from when it was stopped, is not an earlier run
  -- to compare with. This one takes its place.
  local history = vim.tbl_filter(function(earlier)
    return earlier.id ~= session.id
  end, Store.history())
  local run = Store.summarize(session.results, {
    id = session.id,
    label = session.label,
    secs = elapsed(session),
    left = left,
  })
  Store.save(run)

  -- The report takes over the editing window, or a new tab if that is gone.
  local win = session.win
  if api.nvim_win_is_valid(win) then
    for _, other in ipairs({ session.goal_win, session.prompt_win }) do
      if api.nvim_win_is_valid(other) then
        api.nvim_win_close(other, true)
      end
    end
  else
    vim.cmd('tab split')
    win = api.nvim_get_current_win()
  end
  R.open(win, run, session.results, history)
end

--- Opens the report of the latest run again, in a tab of its own.
function M.report()
  local history = Store.history()
  local run = table.remove(history)
  if not run then
    return vim.notify('Quiz: no run is kept yet. :Quiz starts one.', vim.log.levels.INFO)
  end
  ui.set_highlights()
  vim.cmd('tab split')
  R.open(api.nvim_get_current_win(), run, Store.results(run), history)
end

-- Begins the quiz of :Quiz {arg}, which is also the label its runs are kept under.
local function begin(arg)
  local tasks = pick(arg)
  close_modal()
  S.tasks = vim.tbl_map(C.prepare, tasks)
  S.label, S.count, S.offset = arg, #tasks, 0
  -- A warm-up shows how a task works before any is scored.
  if is_whole(arg) then
    table.insert(S.tasks, 1, C.prepare(C.warmup))
    S.offset = 1
  end
  S.id, S.started, S.before = os.time(), uv.hrtime(), 0
  S.idx = 1
  show_task()
end

-- Carries on with the unfinished quiz at its first task that is not done.
local function resume(quiz)
  S.tasks, S.results = quiz.tasks, quiz.results
  S.label, S.count, S.offset = quiz.label, #quiz.tasks, 0
  S.id, S.started, S.before = quiz.id, uv.hrtime(), quiz.secs
  S.idx = #quiz.results
  next_task()
end

local function intro(arg)
  local lines = {
    {},
    { { '  Each task shows some text to edit and, under it, what it should become.' } },
    { { '  Edit it the way you normally would. A task ends by itself as soon as the' } },
    { { '  text matches.' } },
    {},
    { { '  Every keystroke is counted and compared with a known short solution, so' } },
    { { '  the report can tell what you know from what you reach for.' } },
    {},
    {
      { '    ZH', 'QuizKey' },
      { '  hint                      ' },
      { 'ZS', 'QuizKey' },
      { "  skip: I don't know a good way" },
    },
    {
      { '    ZR', 'QuizKey' },
      { '  start the task over       ' },
      { 'ZQ', 'QuizKey' },
      { '  stop and see the report' },
    },
    {},
  }
  if arg == '' or is_whole(arg) then
    lines[#lines + 1] = { { '  A quiz that you stop is kept: :Quiz offers to carry on with it.' } }
    lines[#lines + 1] = {}
  end
  local function option(key, tasks, text)
    lines[#lines + 1] = {
      { '  ' .. pad(key, 6), 'QuizKey' },
      {
        ('%s: %d %s, about %d min'):format(
          text,
          #tasks,
          #tasks == 1 and 'task' or 'tasks',
          minutes(#tasks)
        ),
      },
    }
  end
  local keys = { q = M.stop }
  if arg == '' then
    option('<CR>', pick('full'))
    option('s', pick('short'))
    keys['<CR>'] = function()
      begin('full')
    end
    keys.s = function()
      begin('short')
    end
  else
    option('<CR>', pick(arg))
    keys['<CR>'] = function()
      begin(arg)
    end
  end
  lines[#lines + 1] = { { '  q     ', 'QuizKey' }, { 'not now' } }
  lines[#lines + 1] = {}
  S.phase = 'intro'
  open_modal('Editing quiz', lines, keys)
end

-- Asks whether to carry on with the quiz that was left unfinished. A new quiz
-- takes its place once the first of its tasks is done.
local function ask_to_resume(quiz, arg)
  local done, total = #quiz.results, #quiz.tasks
  local carry_on = ('see its report: all %d tasks are done'):format(total)
  if quiz.left > 0 then
    carry_on = ('carry on at task %d of %d, about %d min left'):format(
      done + 1,
      total,
      minutes(quiz.left)
    )
  end
  local stopped = os.date('%a %d %b', quiz.at)
  local lines = {
    {},
    { { ('  The %s quiz was left unfinished on %s.'):format(quiz.label, stopped) } },
    {},
    { { '  <CR>  ', 'QuizKey' }, { carry_on } },
    { { '  n     ', 'QuizKey' }, { 'a new quiz, in place of this one' } },
    { { '  q     ', 'QuizKey' }, { 'not now' } },
    {},
  }
  S.phase = 'intro'
  open_modal('Editing quiz', lines, {
    ['<CR>'] = function()
      resume(quiz)
    end,
    n = function()
      intro(arg)
    end,
    q = M.stop,
  })
end

--- Runs :Quiz {arg}. `arg` is '' (ask which quiz), 'full', 'short', 'missed'
--- or the id of a technique, which open a quiz, or 'report' or 'check'.
function M.start(arg)
  arg = vim.trim(arg or '')
  if S then
    if api.nvim_tabpage_is_valid(S.tab) then
      if arg == 'report' or arg == 'check' then
        vim.notify('Quiz: a quiz is open. ZQ stops it and shows its report.', vim.log.levels.WARN)
      end
      return api.nvim_set_current_tabpage(S.tab)
    end
    M.stop()
  end
  if arg == 'report' then
    return M.report()
  elseif arg == 'check' then
    return require('quiz.check').show()
  end
  if arg ~= '' then
    local tasks = pick(arg)
    if not tasks then
      local message = ('Quiz: no "%s". Use one of: %s'):format(
        arg,
        table.concat(M.complete(''), ' ')
      )
      return vim.notify(message, vim.log.levels.ERROR)
    elseif #tasks == 0 then
      local message = arg == 'missed'
          and 'Quiz: no task is open. A task opens when a quiz finds it missed.'
        or ('Quiz: the tasks of "%s" need a plugin that is not loaded.'):format(arg)
      return vim.notify(message, vim.log.levels.INFO)
    end
  end
  ui.set_highlights()
  S = { results = {} }
  open_layout()
  listen()
  local quiz = (arg == '' or is_whole(arg)) and unfinished()
  if quiz then
    ask_to_resume(quiz, arg)
  else
    intro(arg)
  end
end

--- The arguments :Quiz takes that start with `lead`.
function M.complete(lead)
  local names = { 'full', 'short', 'missed', 'report', 'check' }
  for _, technique in ipairs(A.techniques) do
    names[#names + 1] = technique.id
  end
  return vim.tbl_filter(function(name)
    return vim.startswith(name, lead)
  end, names)
end

--- The running quiz, for scripts that drive it.
function M.state()
  return S
end

return M

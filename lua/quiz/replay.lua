-- Replays keys on the start text of a task, to see what they do: for
-- :Quiz check, and for the text after each step of a solution.
--
-- The keys run here, in this Neovim, with my mappings, in a buffer set up like
-- the one a task is edited in. That is the only way to know what a solution
-- does in this config. It costs what typing the keys would: state.lua puts
-- back what it can, and names what it cannot. Of those, M.last_command() is
-- for the command that @: repeats.
local State = require('quiz.state')
local ui = require('quiz.ui')

local M = {}

local api = vim.api

-- A key that no solution holds. It is fed after the keys of a replay, and the
-- mode it arrives in tells whether they ended the command they began.
local END = '<F37>'

-- The keys M.feed() is to run.
local feeding

--- Runs the keys of the replay under way. For this module only: it is a
--- function of the module so that :silent can call it.
---@param flags? string for nvim_feedkeys()
function M.feed(flags)
  -- m: with mappings. t: as if typed, so that vim.on_key() tells them from
  -- what a mapping gives. x: run them now, and end an unfinished command.
  api.nvim_feedkeys(feeding, flags or 'mtx', false)
end

--- Runs keys, given in <> notation, on the start text of a task.
---@param task table a prepared task
---@param keys string
---@return { lines: string[], cursor: integer[], mode: string?, log: table[], cmds: string[], error: string? }
---   the text and the { line, col } of the cursor afterwards; the mode the
---   keys ended in, nil when they ended on a command that waits for a
---   character, like f; then what the quiz notes of an attempt: every key
---   with the mode it ran in, and the Ex commands that were run
function M.run(task, keys)
  local A = require('quiz.analyze')
  local buf = ui.work_buffer(task)
  local win = api.nvim_open_win(buf, false, {
    relative = 'editor',
    row = 0,
    col = 0,
    width = 120,
    height = 40,
    style = 'minimal',
    hide = true,
    focusable = false,
    noautocmd = true,
  })
  ui.set_win(win, { wrap = false, foldenable = false })
  local state = State.save()
  local log, cmds = {}, {}
  local ns = api.nvim_create_namespace('quiz.replay')
  local autocmd = api.nvim_create_autocmd('CmdlineLeave', {
    desc = 'Note the Ex commands a replayed solution runs',
    callback = function()
      if vim.fn.getcmdtype() == ':' and not vim.v.event.abort then
        cmds[#cmds + 1] = vim.fn.getcmdline()
      end
    end,
  })
  vim.on_key(function(_, typed)
    for _, key in ipairs(A.split(typed)) do
      local name = vim.fn.keytrans(key)
      if name ~= END then
        log[#log + 1] = { k = name, m = api.nvim_get_mode().mode }
      end
    end
  end, ns)
  local ended
  vim.keymap.set({ 'n', 'x', 's', 'o', 'i', 'c' }, END, function()
    ended = api.nvim_get_mode().mode
  end, { buffer = buf, desc = 'Note the mode a replay ends in' })
  feeding = vim.keycode(keys) .. vim.keycode(END)
  local ok, err = pcall(api.nvim_win_call, win, function()
    api.nvim_win_set_cursor(win, { task.cursor[1], task.cursor[2] })
    -- Silent: a message that fills the command line would wait for a key.
    api.nvim_cmd(
      { cmd = 'lua', args = { "require('quiz.replay').feed()" }, mods = { silent = true } },
      {}
    )
    if vim.fn.reg_recording() ~= '' then
      vim.cmd('normal! q')
    end
  end)
  vim.on_key(nil, ns)
  api.nvim_del_autocmd(autocmd)
  local result = {
    lines = api.nvim_buf_get_lines(buf, 0, -1, false),
    cursor = api.nvim_win_get_cursor(win),
    mode = ended,
    log = log,
    cmds = cmds,
    error = not ok and tostring(err) or nil,
  }
  State.restore(state)
  api.nvim_win_close(win, true)
  if api.nvim_buf_is_valid(buf) then
    api.nvim_buf_delete(buf, { force = true })
  end
  -- A prompt of the replay, like that of :s///c, is on the screen yet. After
  -- a redraw Neovim does not wait for a key to clear it.
  vim.cmd('redraw')
  return result
end

-- What M.after() found, by task id and keys. A replay costs the state that
-- state.lua cannot put back, so the same keys are run once in a session.
local cache = {}

--- The text and the cursor after keys are run on the start text of a task.
---@return { lines: string[], cursor: integer[] } the cursor as { line, col }
function M.after(task, keys)
  local key = task.id .. ' ' .. keys
  if not cache[key] then
    local result = M.run(task, keys)
    cache[key] = { lines = result.lines, cursor = result.cursor }
  end
  return cache[key]
end

--- Makes `text` the command line that @: repeats, without running it. This
--- works only while a command typed on the command line is running, as
--- :Quiz check is: Neovim notes the line that was typed last, and takes it for
--- @: when the running command ends. So the line is typed here, and left.
function M.last_command(text)
  local entries = State.listing('cmd')
  feeding = ':' .. text
  api.nvim_cmd(
    { cmd = 'lua', args = { "require('quiz.replay').feed('ntx')" }, mods = { silent = true } },
    {}
  )
  -- Typed, it went into the history. It stays there only if it was there.
  if not State.listed(entries, text) and vim.fn.histget('cmd', -1) == text then
    vim.fn.histdel('cmd', -1)
  end
  vim.cmd('redraw')
end

--- Whether the keys of a replay ended the command they began. Keys that
--- stop in Insert mode can reach the goal text, and typed they would not end
--- the task.
function M.finished(result)
  return result.mode == 'n'
end

--- Whether a replay ended where the task is solved: on its goal text, or on
--- its target with the text untouched.
function M.solves(task, result)
  if not vim.deep_equal(result.lines, task.goal or task.start) then
    return false
  end
  local target = task.target
  return not target
    or (result.cursor[1] == target[1] and (not target[2] or result.cursor[2] == target[2]))
end

return M

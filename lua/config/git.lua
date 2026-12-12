-- Git
local map = vim.keymap.set

local diff = require('mini.diff')
diff.setup({
  view = {
    style = 'sign',
    -- A thin bar for added and changed lines, an arrow where lines were removed.
    signs = { add = '▎', change = '▎', delete = '\u{f0da}' },
  },
  -- ]h and [h wrap around the ends of the file.
  options = { wrap_goto = true },
})
local git = require('mini.git')
git.setup({})

map('n', '<leader>go', diff.toggle_overlay, { desc = 'Toggle diff overlay' })
map({ 'n', 'x' }, '<leader>gs', git.show_at_cursor, { desc = 'Show git history at cursor' })

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end
local no_repo = 'Not in a git repository'

-- The path of the file a buffer shows, or nil for a buffer that is not a
-- file. Symlinks are followed, so a dotfile that is linked into place is
-- looked up in the repository it is kept in.
local function file_of(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name ~= '' and vim.bo[buf].buftype == '' then
    return vim.uv.fs_realpath(name) or name
  end
end

-- The same, with a notification for a buffer that is not a file.
local function buffer_file(buf)
  local path = file_of(buf)
  if not path then
    warn('This buffer is not a file')
  end
  return path
end

-- The root of the repository that holds the current file. A buffer that is
-- not a file stands for the working directory. Outside a repository: nil,
-- with a notification.
local function repo_root()
  local root = vim.fs.root(file_of(0) or vim.fn.getcwd(), '.git')
  if not root then
    warn(no_repo)
  end
  return root
end

-- Lazygit, in a floating terminal

local config_dir = vim.fn.stdpath('config')
-- The float lazygit runs in: { win, buf, origin }, `origin` being the window
-- that had the focus before it.
local float

local function close_lazygit()
  local closing = float
  float = nil
  if not closing then
    return
  end
  if vim.api.nvim_win_is_valid(closing.win) then
    vim.api.nvim_win_close(closing.win, true)
  end
  -- Deleting the terminal's buffer ends lazygit if it is still running.
  if vim.api.nvim_buf_is_valid(closing.buf) then
    vim.api.nvim_buf_delete(closing.buf, { force = true })
  end
  if vim.api.nvim_win_is_valid(closing.origin) then
    vim.api.nvim_set_current_win(closing.origin)
  end
end

-- Lazygit's config files: your own, then lazygit.yml of this config, whose
-- settings win. Lazygit takes them as one comma-separated list.
local function lazygit_configs()
  local dir = vim.system({ 'lazygit', '--print-config-dir' }, { text = true }):wait().stdout
  local own = vim.trim(dir or '') .. '/config.yml'
  local override = config_dir .. '/lazygit.yml'
  return vim.uv.fs_stat(own) and (own .. ',' .. override) or override
end

-- Nine tenths of the screen, centered, border included.
local function lazygit_window()
  local width, height = math.floor(0.9 * vim.o.columns), math.floor(0.9 * vim.o.lines)
  return {
    relative = 'editor',
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height - 2) / 2),
    col = math.floor((vim.o.columns - width - 2) / 2),
    style = 'minimal',
  }
end

-- Opens lazygit for the current repository. It starts fresh each time, and
-- the float closes when lazygit quits.
local function open_lazygit()
  if float and vim.api.nvim_win_is_valid(float.win) then
    -- Already open: go back to it.
    vim.api.nvim_set_current_win(float.win)
    return vim.cmd.startinsert()
  end
  if vim.fn.executable('lazygit') == 0 then
    return warn('lazygit is not installed')
  end
  local root = repo_root()
  if not root then
    return
  end
  local origin = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, true, lazygit_window())
  float = { win = win, buf = buf, origin = origin }
  vim.fn.jobstart({ 'lazygit', '--use-config-file', lazygit_configs() }, {
    term = true,
    cwd = root,
    -- Read by lazygit.yml to find the script that hands a file to this Neovim.
    env = { NVIM_LAZYGIT_EDIT = config_dir .. '/lazygit-edit.lua' },
    on_exit = vim.schedule_wrap(function()
      if float and float.buf == buf then
        close_lazygit()
      end
    end),
  })
  vim.cmd.startinsert()
end

local lazygit_group = vim.api.nvim_create_augroup('config.git.lazygit', { clear = true })
vim.api.nvim_create_autocmd('VimResized', {
  group = lazygit_group,
  desc = 'Keep the lazygit float at nine tenths of the screen',
  callback = function()
    if float and vim.api.nvim_win_is_valid(float.win) then
      vim.api.nvim_win_set_config(float.win, lazygit_window())
    end
  end,
})
vim.api.nvim_create_autocmd('WinClosed', {
  group = lazygit_group,
  desc = 'End lazygit when its float is closed by hand',
  callback = function(ev)
    if float and tonumber(ev.match) == float.win then
      -- Once the window is gone: its buffer cannot be deleted while it closes.
      vim.schedule(close_lazygit)
    end
  end,
})

map('n', '<leader>gg', open_lazygit, { desc = 'Open lazygit' })

-- Blame

local blame_ns = vim.api.nvim_create_namespace('config.git.blame')

-- How long ago a Unix time was, in words: "3 weeks ago".
local function age(time)
  local minutes = math.floor((os.time() - time) / 60)
  local hours, days = math.floor(minutes / 60), math.floor(minutes / 1440)
  local count, unit
  if minutes < 1 then
    return 'just now'
  elseif minutes < 60 then
    count, unit = minutes, 'minute'
  elseif hours < 24 then
    count, unit = hours, 'hour'
  elseif days < 14 then
    count, unit = days, 'day'
  elseif days < 70 then
    count, unit = math.floor(days / 7), 'week'
  elseif days < 365 then
    count, unit = math.floor(days / 30), 'month'
  else
    count, unit = math.floor(days / 365), 'year'
  end
  return ('%d %s%s ago'):format(count, unit, count == 1 and '' or 's')
end

-- Reads the output of `git blame --porcelain` into a table that holds, for
-- each line number, the commit that last changed it: { sha, author, time,
-- summary }. Lines that are in no commit yet have no entry.
local function parse_blame(output)
  local commits, lines, commit = {}, {}, nil
  for _, row in ipairs(vim.split(output, '\n', { plain = true })) do
    local sha, line = row:match('^(%x+) %d+ (%d+)')
    local key, value = row:match('^([%a-]+) (.*)$')
    if sha and #sha >= 40 then
      -- A commit's details follow only the first line it is listed for.
      commit = commits[sha] or { sha = sha }
      commits[sha] = commit
      -- Git gives uncommitted lines a hash of zeros.
      lines[tonumber(line)] = not sha:match('^0+$') and commit or nil
    elseif commit and key == 'author' then
      commit.author = value
    elseif commit and key == 'author-time' then
      commit.time = tonumber(value)
    elseif commit and key == 'summary' then
      commit.summary = value
    end
  end
  return lines
end

-- Blames lines `first` to `last` of a buffer and passes the result of
-- parse_blame() to `callback`. Git is given the buffer's text, not the file
-- on disk, so line numbers match what is on screen even with unsaved edits.
-- A file git does not know yet gives an empty result; any other failure is
-- shown as a notification and `callback` is not called.
local function blame(buf, first, last, callback)
  local path = buffer_file(buf)
  if not path then
    return
  end
  -- Git runs in the file's folder or, for a new file in a new folder, in the
  -- nearest folder above it that exists.
  local dir = vim.fs.dirname(path)
  while not vim.uv.fs_stat(dir) do
    dir = vim.fs.dirname(dir)
  end
  local range = ('%d,%d'):format(first, last)
  local cmd = { 'git', 'blame', '--porcelain', '--contents', '-', '-L', range }
  vim.list_extend(cmd, { '--', vim.fs.relpath(dir, path) })
  local eol = vim.bo[buf].fileformat == 'dos' and '\r\n' or '\n'
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), eol) .. eol
  vim.system(cmd, { cwd = dir, stdin = text, text = true }, function(result)
    vim.schedule(function()
      if result.code == 0 then
        callback(parse_blame(result.stdout))
      elseif result.stderr:find('no such path', 1, true) then
        callback({})
      elseif result.stderr:find('not a git repository', 1, true) then
        warn(no_repo)
      else
        vim.notify(vim.trim(result.stderr), vim.log.levels.ERROR)
      end
    end)
  end)
end

local blame_group = vim.api.nvim_create_augroup('config.git.blame', { clear = true })
-- The line whose blame is on screen: { buf, line, sha }.
local blamed

local function hide_line_blame()
  vim.api.nvim_clear_autocmds({ group = blame_group })
  if blamed and vim.api.nvim_buf_is_valid(blamed.buf) then
    vim.api.nvim_buf_clear_namespace(blamed.buf, blame_ns, 0, -1)
  end
  blamed = nil
end

-- Shows who last changed the cursor's line, at the end of that line. Used
-- again while that is showing, opens the commit.
local function blame_line()
  local buf, line = vim.api.nvim_get_current_buf(), vim.fn.line('.')
  if blamed and blamed.buf == buf and blamed.line == line and blamed.sha then
    local sha = blamed.sha
    hide_line_blame()
    return vim.cmd('vertical Git show ' .. sha)
  end

  blame(buf, line, line, function(lines)
    -- The answer is for a line the cursor has since left.
    if vim.api.nvim_get_current_buf() ~= buf or vim.fn.line('.') ~= line then
      return
    end
    local commit = lines[line]
    local text = commit and ('%s, %s · %s'):format(commit.author, age(commit.time), commit.summary)
      or 'Not committed yet'
    hide_line_blame()
    vim.api.nvim_buf_set_extmark(buf, blame_ns, line - 1, 0, {
      virt_text = { { '  ' .. text, 'GitBlame' } },
      virt_text_pos = 'eol',
    })
    blamed = { buf = buf, line = line, sha = commit and commit.sha }
    -- The text stays until the cursor leaves the line's position.
    vim.api.nvim_create_autocmd({ 'CursorMoved', 'InsertEnter', 'BufLeave' }, {
      group = blame_group,
      buffer = buf,
      desc = 'Hide the blame of a line when the cursor leaves it',
      callback = hide_line_blame,
    })
  end)
end

-- The blame split of a file window, if it has one.
local function blame_split(source)
  local split = vim.w[source].git_blame_win
  return split and vim.api.nvim_win_is_valid(split) and split or nil
end

-- Shows who last changed each line of the file, in a narrow split to its
-- left: hash, author and date. Used again, closes that split.
local function blame_file()
  local buf, source = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  local split = blame_split(source)
  if split then
    return vim.api.nvim_win_close(split, true)
  end

  local count = vim.api.nvim_buf_line_count(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  blame(buf, 1, count, function(lines)
    -- Git answered for the old text, another buffer or an already open split.
    local stale = not vim.api.nvim_win_is_valid(source) or vim.api.nvim_win_get_buf(source) ~= buf
    if stale or blame_split(source) or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
      return
    end
    local width = vim.fn.strdisplaywidth
    local author_width = 0
    for _, commit in pairs(lines) do
      author_width = math.max(author_width, width(commit.author))
    end

    local rows, row_width = {}, 0
    for line = 1, count do
      local commit = lines[line]
      if commit then
        local padding = (' '):rep(author_width - width(commit.author))
        local date = os.date('%Y-%m-%d', commit.time)
        rows[line] = ('%s %s%s %s'):format(commit.sha:sub(1, 8), commit.author, padding, date)
      else
        rows[line] = 'Not committed yet'
      end
      row_width = math.max(row_width, width(rows[line]))
    end

    local blame_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(blame_buf, 0, -1, false, rows)
    vim.bo[blame_buf].modifiable = false
    vim.bo[blame_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_call(blame_buf, function()
      vim.cmd([[syntax match GitBlameHash /^\x\{8}\ze /]])
      vim.cmd([[syntax match GitBlameDate /\d\{4}-\d\d-\d\d$/]])
      vim.cmd([[syntax match GitBlame /^Not committed yet$/]])
    end)
    local blame_win = vim.api.nvim_open_win(blame_buf, false, {
      split = 'left',
      win = source,
      width = row_width,
      style = 'minimal',
    })
    vim.w[source].git_blame_win = blame_win
    -- Other splits opening and closing leave its width alone.
    vim.wo[blame_win][0].winfixwidth = true
    -- The row for the cursor's line is marked the way the file marks that line.
    vim.wo[blame_win][0].cursorline = vim.wo[source][0].cursorline

    -- Line the split up with the file, then make the two scroll as one.
    vim.api.nvim_win_call(blame_win, function()
      vim.fn.winrestview({ topline = vim.fn.line('w0', source), lnum = vim.fn.line('.', source) })
    end)
    local scrollbind, cursorbind = vim.wo[source][0].scrollbind, vim.wo[source][0].cursorbind
    for _, win in ipairs({ source, blame_win }) do
      vim.wo[win][0].scrollbind, vim.wo[win][0].cursorbind = true, true
    end

    local group = vim.api.nvim_create_augroup('config.git.blame.' .. blame_win, { clear = true })
    local function set_bindings(scroll, cursor)
      if
        vim.api.nvim_win_is_valid(source)
        and vim.api.nvim_win_get_buf(source) == buf
        and vim.w[source].git_blame_win == blame_win
      then
        vim.wo[source][0].scrollbind, vim.wo[source][0].cursorbind = scroll, cursor
      end
    end
    local function close()
      pcall(vim.api.nvim_del_augroup_by_id, group)
      set_bindings(scrollbind, cursorbind)
      -- Neovim keeps its last window, which the split is once the file window
      -- has been closed from under it. It then stays until it is quit.
      pcall(vim.api.nvim_win_close, blame_win, true)
      if vim.api.nvim_win_is_valid(source) and vim.w[source].git_blame_win == blame_win then
        vim.w[source].git_blame_win = nil
      end
    end
    -- Neovim saves window options for each buffer before entering the next.
    vim.api.nvim_create_autocmd('BufLeave', {
      group = group,
      buffer = buf,
      desc = 'Restore the file window bindings before switching buffers',
      callback = function()
        if vim.api.nvim_get_current_win() == source then
          set_bindings(scrollbind, cursorbind)
        end
      end,
    })
    -- Each row describes one line of the snapshot sent to Git.
    vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI', 'TextChangedP', 'BufReadPost' }, {
      group = group,
      buffer = buf,
      desc = 'Close the blame split when its snapshot becomes stale',
      callback = function()
        if vim.api.nvim_buf_get_changedtick(buf) ~= tick then
          close()
        end
      end,
    })
    -- The split goes when either window closes or the file window shows
    -- another buffer. Scheduled, so a closing window is gone by then.
    vim.api.nvim_create_autocmd('WinClosed', {
      group = group,
      pattern = { tostring(source), tostring(blame_win) },
      desc = 'Close the blame split with its file window, and the other way round',
      callback = vim.schedule_wrap(close),
    })
    vim.api.nvim_create_autocmd('BufEnter', {
      group = group,
      desc = 'Close the blame split when its file window shows another buffer',
      callback = vim.schedule_wrap(function()
        if not vim.api.nvim_win_is_valid(source) or vim.api.nvim_win_get_buf(source) ~= buf then
          close()
        elseif vim.api.nvim_win_is_valid(blame_win) then
          -- Only the focus moved. The two windows are still paired.
          set_bindings(true, true)
        end
      end),
    })
    vim.api.nvim_create_autocmd('QuitPre', {
      group = group,
      desc = 'Close the blame split first, so :quit in its file window acts as without it',
      callback = function()
        if vim.api.nvim_get_current_win() == source then
          close()
        end
      end,
    })
  end)
end

map('n', '<leader>gb', blame_line, { desc = 'Blame line' })
map('n', '<leader>gB', blame_file, { desc = 'Blame file' })

-- Conflicts
--
-- A conflict is named by where its parts sit in the file, not by "ours" and
-- "theirs", which swap meaning between a merge and a rebase. The part under
-- <<<<<<< is current, the part above >>>>>>> is incoming, and the part under
-- ||||||| (written with the diff3 and zdiff3 conflict styles) is the ancestor.

-- The kind of conflict marker a line is: '<', '|', '=' or '>'. Git writes a
-- marker as seven of the character, then a space and a label or nothing.
local function marker(line)
  local char = line:match('^[<|=>]')
  if char and line:sub(1, 7) == char:rep(7) and (#line == 7 or line:sub(8, 8) == ' ') then
    return char
  end
end

-- Finds the conflicts in a list of lines. Each is a table of line numbers:
-- the conflict's first and last line (`start`, `finish`) and, for each of its
-- parts (`current`, `incoming`, and `ancestor` if it has one), the marker
-- line that names the part and the first and last line of its text.
local function find_conflicts(lines)
  local conflicts, open = {}, nil
  for number, line in ipairs(lines) do
    local kind = marker(line)
    if kind == '<' then
      open = { start = number }
    elseif open and kind == '|' and not open.middle then
      open.base = number
    elseif open and kind == '=' and not open.middle then
      open.middle = number
    elseif open and kind == '>' and open.middle then
      local start, base, middle = open.start, open.base, open.middle
      conflicts[#conflicts + 1] = {
        start = start,
        finish = number,
        current = { marker = start, first = start + 1, last = (base or middle) - 1 },
        ancestor = base and { marker = base, first = base + 1, last = middle - 1 },
        incoming = { marker = number, first = middle + 1, last = number - 1 },
      }
      open = nil
    end
  end
  return conflicts
end

-- Replaces the conflict under the cursor with one of its parts: 'current',
-- 'incoming', 'ancestor', or 'both' for current followed by incoming.
local function resolve_conflict(keep)
  local buf, cursor = vim.api.nvim_get_current_buf(), vim.fn.line('.')
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local function text(part)
    return vim.list_slice(lines, part.first, part.last)
  end
  for _, conflict in ipairs(find_conflicts(lines)) do
    if conflict.start <= cursor and cursor <= conflict.finish then
      local kept
      if keep == 'both' then
        kept = vim.list_extend(text(conflict.current), text(conflict.incoming))
      elseif conflict[keep] then
        kept = text(conflict[keep])
      else
        return warn('This conflict has no ancestor section')
      end
      vim.api.nvim_buf_set_lines(buf, conflict.start - 1, conflict.finish, false, kept)
      local first = math.min(conflict.start, vim.api.nvim_buf_line_count(buf))
      return vim.api.nvim_win_set_cursor(0, { first, 0 })
    end
  end
  warn('No conflict under the cursor')
end

local conflict_keys = {
  { '<leader>gcc', 'current', 'Conflict: keep current' },
  { '<leader>gci', 'incoming', 'Conflict: keep incoming' },
  { '<leader>gcb', 'both', 'Conflict: keep both' },
  { '<leader>gca', 'ancestor', 'Conflict: keep ancestor' },
}

local conflict_ns = vim.api.nvim_create_namespace('config.git.conflict')

-- Tints one part of a conflict ('current', 'ancestor' or 'incoming') and
-- labels the marker line that names it.
local function mark_part(buf, name, part)
  local title = name:sub(1, 1):upper() .. name:sub(2)
  vim.api.nvim_buf_set_extmark(buf, conflict_ns, part.marker - 1, 0, {
    line_hl_group = 'GitConflict' .. title .. 'Marker',
    virt_text = { { ' (' .. title .. ')', 'GitConflictLabel' } },
    virt_text_pos = 'eol',
    -- The label keeps the marker line's background.
    hl_mode = 'combine',
  })
  for line = part.first, part.last do
    local opts = { line_hl_group = 'GitConflict' .. title }
    vim.api.nvim_buf_set_extmark(buf, conflict_ns, line - 1, 0, opts)
  end
end

-- Tints the conflicts of a buffer, and gives it the resolve keys for as long
-- as it has any.
local function refresh_conflicts(buf)
  -- Let Neovim search in place before copying a whole file into Lua.
  if not vim.b[buf].git_conflicts then
    local first = vim.api.nvim_buf_call(buf, function()
      return vim.fn.search('^<<<<<<<', 'cnw')
    end)
    if first == 0 then
      return
    end
  end
  local conflicts = find_conflicts(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  vim.api.nvim_buf_clear_namespace(buf, conflict_ns, 0, -1)
  for _, conflict in ipairs(conflicts) do
    for _, name in ipairs({ 'current', 'ancestor', 'incoming' }) do
      if conflict[name] then
        mark_part(buf, name, conflict[name])
      end
    end
  end

  local had, has = vim.b[buf].git_conflicts or false, #conflicts > 0
  vim.b[buf].git_conflicts = has
  if has == had then
    return
  end
  -- The key hints name the group only in a buffer that has the keys.
  local hint = { mode = 'n', keys = '<Leader>gc', desc = '+Conflict' }
  vim.b[buf].miniclue_config = has and { clues = { hint } } or nil
  for _, key in ipairs(conflict_keys) do
    local lhs, keep, desc = unpack(key)
    if has then
      map('n', lhs, function()
        resolve_conflict(keep)
      end, { buffer = buf, desc = desc })
    else
      vim.keymap.del('n', lhs, { buffer = buf })
    end
  end
end

local pending = {}
local conflict_events = { 'BufReadPost', 'TextChanged', 'TextChangedI', 'InsertLeave' }
vim.api.nvim_create_autocmd(conflict_events, {
  group = vim.api.nvim_create_augroup('config.git.conflict', { clear = true }),
  desc = 'Tint merge conflicts and set their resolve keys',
  callback = function(ev)
    local buf = ev.buf
    if vim.bo[buf].buftype ~= '' then
      return
    end
    if ev.event == 'BufReadPost' then
      pending[buf] = nil
      return refresh_conflicts(buf)
    end
    -- A burst of edits needs one search. In a clean buffer wait until the
    -- user leaves Insert mode before looking for newly pasted markers.
    if ev.event == 'TextChangedI' and not vim.b[buf].git_conflicts then
      return
    end
    local timer
    timer = vim.defer_fn(function()
      if pending[buf] ~= timer then
        return
      end
      pending[buf] = nil
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == '' then
        refresh_conflicts(buf)
      end
    end, 100)
    pending[buf] = timer
  end,
})

local M = {}

-- Called by lazygit-edit.lua when a file is edited from the lazygit float:
-- closes the float and opens the file, at `line` if given, in the window that
-- was under it.
function M.edit_from_lazygit(path, line)
  vim.schedule(function()
    close_lazygit()
    vim.cmd.edit(vim.fn.fnameescape(path))
    if line then
      local last = vim.api.nvim_buf_line_count(0)
      vim.api.nvim_win_set_cursor(0, { math.min(line, last), 0 })
    end
  end)
end

return M

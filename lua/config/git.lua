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
map('n', '<leader>gh', require('mini.extra').pickers.git_hunks, { desc = 'Find git hunks' })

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
  local path = vim.api.nvim_buf_get_name(buf)
  if path == '' or vim.bo[buf].buftype ~= '' then
    return vim.notify('This buffer has no file to blame', vim.log.levels.WARN)
  end
  local range = ('%d,%d'):format(first, last)
  local cmd = { 'git', 'blame', '--porcelain', '--contents', '-', '-L', range }
  vim.list_extend(cmd, { '--', vim.fs.basename(path) })
  local eol = vim.bo[buf].fileformat == 'dos' and '\r\n' or '\n'
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), eol) .. eol
  vim.system(cmd, { cwd = vim.fs.dirname(path), stdin = text, text = true }, function(result)
    vim.schedule(function()
      if result.code == 0 then
        callback(parse_blame(result.stdout))
      elseif result.stderr:find('no such path', 1, true) then
        callback({})
      elseif result.stderr:find('not a git repository', 1, true) then
        vim.notify('Not in a git repository', vim.log.levels.WARN)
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
      callback = hide_line_blame,
    })
  end)
end

-- Shows who last changed each line of the file, in a narrow split to its
-- left: hash, author and date. Used again, closes that split.
local function blame_file()
  local buf, source = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  local open = vim.w[source].git_blame_win
  if open and vim.api.nvim_win_is_valid(open) then
    return vim.api.nvim_win_close(open, true)
  end

  local count = vim.api.nvim_buf_line_count(buf)
  blame(buf, 1, count, function(lines)
    if not vim.api.nvim_win_is_valid(source) or vim.api.nvim_win_get_buf(source) ~= buf then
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
    for _, win in ipairs({ source, blame_win }) do
      vim.wo[win][0].scrollbind, vim.wo[win][0].cursorbind = true, true
    end

    local group = vim.api.nvim_create_augroup('config.git.blame.' .. blame_win, { clear = true })
    local function close()
      pcall(vim.api.nvim_del_augroup_by_id, group)
      if vim.api.nvim_win_is_valid(blame_win) then
        vim.api.nvim_win_close(blame_win, true)
      end
      if vim.api.nvim_win_is_valid(source) then
        vim.wo[source][0].scrollbind, vim.wo[source][0].cursorbind = false, false
        vim.w[source].git_blame_win = nil
      end
    end
    -- The split goes when either window closes or the file window shows
    -- another buffer. Scheduled, so a closing window is gone by then.
    vim.api.nvim_create_autocmd('WinClosed', {
      group = group,
      pattern = { tostring(source), tostring(blame_win) },
      callback = vim.schedule_wrap(close),
    })
    vim.api.nvim_create_autocmd('BufEnter', {
      group = group,
      callback = vim.schedule_wrap(function()
        if not vim.api.nvim_win_is_valid(source) or vim.api.nvim_win_get_buf(source) ~= buf then
          close()
        end
      end),
    })
  end)
end

map('n', '<leader>gb', blame_line, { desc = 'Blame line' })
map('n', '<leader>gB', blame_file, { desc = 'Blame file' })

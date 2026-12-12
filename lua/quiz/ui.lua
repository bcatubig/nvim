-- What the screens of the quiz share: highlight groups, scratch buffers, and
-- text given as lines of { text, highlight } chunks.
local M = {}

local api = vim.api
local ns = api.nvim_create_namespace('quiz.text')

function M.set_highlights()
  local links = {
    QuizTitle = 'Title',
    QuizDim = 'Comment',
    QuizKey = 'Special',
    QuizGood = 'DiagnosticOk',
    QuizFair = 'DiagnosticWarn',
    QuizBad = 'DiagnosticError',
    QuizTarget = 'IncSearch',
    QuizTargetLine = 'Visual',
    QuizChange = 'DiffChange',
    QuizChangeText = 'DiffText',
    QuizAdd = 'DiffAdd',
    QuizDelete = 'DiffDelete',
  }
  for name, link in pairs(links) do
    api.nvim_set_hl(0, name, { link = link, default = true })
  end
  -- Nothing at all: a closed fold in the report looks like any other line.
  api.nvim_set_hl(0, 'QuizPlain', {})
end

function M.set_win(win, options)
  for name, value in pairs(options) do
    api.nvim_set_option_value(name, value, { win = win, scope = 'local' })
  end
end

--- A buffer that is not a file, with the plugins that would add noise turned off.
function M.scratch()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.b[buf].miniclue_disable = true
  vim.b[buf].minicompletion_disable = true
  vim.b[buf].miniindentscope_disable = true
  vim.b[buf].minihipatterns_disable = true
  return buf
end

-- Options of the buffer a task is edited in, the same for every task so that
-- the solutions do not depend on the settings of the day.
local WORK_OPTIONS = {
  expandtab = true,
  shiftwidth = 2,
  tabstop = 8,
  softtabstop = 0,
  autoindent = true,
  smartindent = false,
  cindent = false,
  indentexpr = '',
  textwidth = 0,
  formatoptions = 'j',
  commentstring = '# %s',
  iskeyword = '@,48-57,_,192-255',
  matchpairs = '(:),{:},[:]',
}

--- A buffer that holds the start text of a task, set up to be edited.
function M.work_buffer(task)
  local buf = M.scratch()
  -- Without undo levels the starting text is not something `u` can remove.
  vim.bo[buf].undolevels = -1
  api.nvim_buf_set_lines(buf, 0, -1, false, task.start)
  vim.bo[buf].undolevels = vim.go.undolevels
  for name, value in pairs(vim.tbl_extend('force', WORK_OPTIONS, task.opts or {})) do
    vim.bo[buf][name] = value
  end
  return buf
end

--- Fills a buffer with lines given as lists of { text, highlight } chunks.
---@return string[] the text of the lines
function M.render(buf, lines)
  local text, marks = {}, {}
  for row, chunks in ipairs(lines) do
    local parts, col = {}, 0
    for _, chunk in ipairs(chunks) do
      parts[#parts + 1] = chunk[1]
      if chunk[2] and chunk[1] ~= '' then
        marks[#marks + 1] = { row - 1, col, col + #chunk[1], chunk[2] }
      end
      col = col + #chunk[1]
    end
    text[row] = table.concat(parts)
  end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, text)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  return text
end

--- `text` filled with spaces to `width` cells.
function M.pad(text, width)
  return text .. string.rep(' ', math.max(0, width - vim.fn.strdisplaywidth(text)))
end

--- '  1 key ' or ' 12 keys': a key count, in a column.
function M.count(keys)
  return string.format('%3d %s', keys, keys == 1 and 'key ' or 'keys')
end

--- `text` cut to `width` cells, and filled to it.
function M.fit(text, width)
  if vim.fn.strdisplaywidth(text) > width then
    text = vim.fn.strcharpart(text, 0, width - 1) .. '…'
  end
  return M.pad(text, width)
end

-- The number of bytes two strings share at the start, and at the end.
local function common_ends(a, b)
  local head = 0
  while head < #a and head < #b and a:byte(head + 1) == b:byte(head + 1) do
    head = head + 1
  end
  local tail = 0
  while tail < #a - head and tail < #b - head and a:byte(#a - tail) == b:byte(#b - tail) do
    tail = tail + 1
  end
  return head, tail
end

--- What differs between two lists of lines. For each list, a table from the
--- number of a line that differs to { group, from, to }: the highlight group
--- for the line and, when the line is paired with one of the other list, the
--- byte range in which the two differ.
---@param have string[]
---@param want string[]
---@return table<integer, table> of_have
---@return table<integer, table> of_want
function M.diff(have, want)
  local of_have, of_want = {}, {}
  local hunks = vim.text.diff(
    table.concat(have, '\n') .. '\n',
    table.concat(want, '\n') .. '\n',
    { result_type = 'indices' }
  )
  for _, hunk in ipairs(hunks) do
    local a, a_count, b, b_count = hunk[1], hunk[2], hunk[3], hunk[4]
    if a_count == b_count then
      -- Changed lines pair up: the part of each line that differs.
      for i = 0, a_count - 1 do
        local x, y = have[a + i], want[b + i]
        local head, tail = common_ends(x, y)
        of_have[a + i] = { 'QuizChange', head, #x - tail }
        of_want[b + i] = { 'QuizChange', head, #y - tail }
      end
    else
      for row = a, a + a_count - 1 do
        of_have[row] = { 'QuizDelete' }
      end
      for row = b, b + b_count - 1 do
        of_want[row] = { 'QuizAdd' }
      end
    end
  end
  return of_have, of_want
end

return M

local t = ...

-- What a language server is busy with: fidget lists it at the bottom right,
-- and the statusline only names the server.

t.files({
  ['progress/busy.txt'] = 'A file for a language server that is busy.\n',
  ['progress/typing.txt'] = 'A file for a language server that is busy while you type.\n',
  ['progress/many.txt'] = 'A file for a language server that has much to do.\n',
})

-- Starts a language server for the buffer that is shown. It runs inside
-- Neovim and does nothing but report the tasks it is told to. Returns a
-- function that reports one: `begin` or `end`, and the title of the task.
---@param name string
---@return fun(kind: 'begin'|'end', title: string)
local function start_server(name)
  local send
  local closed = false
  local id = vim.lsp.start({
    name = name,
    cmd = function(dispatchers)
      send = dispatchers.notification
      return {
        request = function(method, _, callback)
          callback(nil, method == 'initialize' and { capabilities = {} } or nil)
          return true, 1
        end,
        notify = function(method)
          closed = closed or method == 'exit'
          return true
        end,
        is_closing = function()
          return closed
        end,
        terminate = function()
          closed = true
        end,
      }
    end,
  })
  t.cleanup(function()
    vim.lsp.get_client_by_id(id):stop()
  end)
  t.attached(vim.api.nvim_get_current_buf(), name)

  -- A task is reported once Neovim has told its listeners about it: fidget,
  -- which was listening first, has then decided whether to list it.
  local told = {}
  local listener = vim.api.nvim_create_autocmd('LspProgress', {
    callback = function(ev)
      local value = ev.data.params.value
      if ev.data.client_id == id then
        told[value.kind .. ' ' .. ev.data.params.token] = true
      end
    end,
  })
  t.cleanup(function()
    vim.api.nvim_del_autocmd(listener)
  end)

  return function(kind, title)
    send('$/progress', { token = title, value = { kind = kind, title = title } })
    t.wait(('Neovim to hear that %s has a task to %s'):format(name, kind), function()
      return told[kind .. ' ' .. title]
    end)
  end
end

-- The lines that fidget shows: none when it shows nothing. It writes each
-- line as virtual text on an empty line of its buffer.
local function listed()
  local lines = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'fidget' then
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
        local text = vim.tbl_map(function(chunk)
          return chunk[1]
        end, mark[4].virt_text or {})
        lines[#lines + 1] = vim.trim(table.concat(text))
      end
    end
  end
  return lines
end

-- Whether fidget lists a task with this title.
local function lists(title)
  return vim.iter(listed()):any(function(line)
    return line:find(title, 1, true) ~= nil
  end)
end

-- What the statusline of the current window shows.
local function statusline()
  return vim.api.nvim_eval_statusline(vim.wo.statusline, {}).str
end

t.check('A task of a language server is listed, and the statusline only names it', function()
  t.open('progress/busy.txt')
  local report = start_server('busy-server')
  t.eq('whether the statusline names the server', true, function()
    return statusline():find('busy-server', 1, true) ~= nil
  end)
  local idle = statusline()

  report('begin', 'Reading the workspace')
  t.eq('whether the task is listed', true, function()
    return lists('Reading the workspace')
  end)
  t.eq('the statusline while the server is busy', idle, statusline())

  report('end', 'Reading the workspace')
  t.eq('the statusline once the server has finished', idle, statusline())
end)

t.check('A task that begins while you type is not listed', function()
  t.open('progress/typing.txt')
  local report = start_server('typing-server')

  -- Insert mode, as long as it takes to report a task. `!` keeps the keys
  -- from ending insert mode by themselves: the <Esc> does that.
  local mode
  vim.schedule(function()
    mode = vim.fn.mode()
    report('begin', 'Begun in insert mode')
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'n', false)
  end)
  vim.api.nvim_feedkeys('i', 'nx!', false)
  t.eq('the mode in which the first task began', 'i', mode)
  t.eq('the mode after it', 'n', vim.fn.mode())

  -- A task that begins afterwards is listed, and by then the first one would
  -- have been.
  report('begin', 'Begun in normal mode')
  t.eq('whether the later task is listed', true, function()
    return lists('Begun in normal mode')
  end)
  t.eq('whether the task from insert mode is listed', false, lists('Begun in insert mode'))
end)

t.check('No more than three tasks of a language server are listed at a time', function()
  t.open('progress/many.txt')
  local report = start_server('many-server')

  local titles = { 'Task one', 'Task two', 'Task three', 'Task four', 'Task five' }
  for _, title in ipairs(titles) do
    report('begin', title)
  end
  -- The server's name is the last line that fidget writes.
  t.wait('the tasks to be listed', function()
    return lists('many-server')
  end)

  local tasks = vim.tbl_filter(function(line)
    return line:find('Task', 1, true) ~= nil
  end, listed())
  t.eq('the number of tasks listed', 3, #tasks)
end)

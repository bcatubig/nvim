local M = {}
local api = vim.api
local server

-- The nearest index wins. Don't walk out of the repository, or search
-- through the home directory for a standalone page.
local function find_root(dir)
  local current = dir
  while current and current ~= '/' and current ~= vim.uv.os_homedir() do
    if vim.fn.filereadable(current .. '/index.html') == 1 then
      return current
    end
    if vim.uv.fs_stat(current .. '/.git') then
      break
    end
    current = vim.fs.dirname(current)
  end
  return dir
end

function M.stop()
  if server then
    vim.fn.jobstop(server.job)
    server = nil
  end
end

function M.current()
  if server and server.origin then
    return server.origin .. server.page, server.root
  end
end

local function open()
  local url = M.current()
  if url then
    local _, err = vim.ui.open(url)
    if err then
      vim.notify(tostring(err), vim.log.levels.WARN)
    end
  end
end

local function start(root, page, explicit)
  if server and server.root == root then
    server.page = page
    server.explicit = explicit
    return open()
  end
  local cmd = require('config.web.tools').helper('preview')
  if not cmd then
    return
  end
  M.stop()
  table.insert(cmd, root)
  local state = { root = root, page = page, explicit = explicit }
  server = state
  state.job = vim.fn.jobstart(cmd, {
    on_stdout = function(_, data)
      if server == state and tonumber(data[1]) then
        state.origin = 'http://127.0.0.1:' .. data[1]
        open()
      end
    end,
    stderr_buffered = true,
    on_stderr = function(_, data)
      state.err = table.concat(data, '\n')
    end,
    on_exit = function(_, code)
      if server ~= state then
        return
      end
      server = nil
      if code ~= 0 then
        vim.notify('Preview failed: ' .. (state.err or code), vim.log.levels.WARN)
      end
    end,
  })
  if state.job <= 0 then
    server = nil
    vim.notify('Could not start web preview', vim.log.levels.WARN)
  end
end

function M.preview(directory)
  local file = vim.uv.fs_realpath(api.nvim_buf_get_name(0))
  if vim.bo.filetype == 'jinja' then
    return vim.notify('Preview the rendered HTML page', vim.log.levels.WARN)
  end
  local explicit = directory ~= nil
  local root
  if explicit then
    root = vim.uv.fs_realpath(vim.fn.fnamemodify(directory, ':p'))
  elseif file then
    if server and server.explicit and vim.fs.relpath(server.root, file) then
      root, explicit = server.root, true
    else
      root = find_root(vim.fs.dirname(file))
    end
  end
  if not root or root == '/' or root == vim.uv.os_homedir() or vim.fn.isdirectory(root) == 0 then
    return vim.notify(
      'Choose a website directory with :WebPreview {directory}',
      vim.log.levels.WARN
    )
  end
  local page = file and vim.bo.filetype == 'html' and vim.fs.relpath(root, file) or 'index.html'
  if vim.fn.filereadable(root .. '/' .. page) == 0 then
    return vim.notify('No saved HTML page under ' .. root, vim.log.levels.WARN)
  end
  start(root, '/' .. vim.uri_encode(page, 'rfc3986'):gsub('%%2[Ff]', '/'), explicit)
end

function M.setup(group)
  api.nvim_create_user_command('WebPreview', function(opts)
    M.preview(opts.fargs[1])
  end, { nargs = '?', complete = 'dir', desc = 'Preview the current page or website' })
  api.nvim_create_user_command('WebPreviewStop', M.stop, { desc = 'Stop the web preview' })
  api.nvim_create_user_command('WebPreviewRestart', function()
    local previous = server
    if not previous then
      return M.preview()
    end
    M.stop()
    start(previous.root, previous.page, previous.explicit)
  end, { desc = 'Restart the web preview' })
  api.nvim_create_autocmd('BufWritePost', {
    group = group,
    callback = function(ev)
      if not server then
        return
      end
      local file = vim.uv.fs_realpath(ev.file)
      if file and vim.fs.relpath(server.root, file) then
        vim.fn.chansend(server.job, 'reload\n')
      end
    end,
  })
  api.nvim_create_autocmd('VimLeavePre', { group = group, callback = M.stop })
end

return M

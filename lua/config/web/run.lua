local M = {}
local api = vim.api
local output

function M.cwd()
  return vim.fs.root(0, { { 'package.json', '.git' } }) or vim.fn.expand('%:p:h')
end

function M.run()
  local file = api.nvim_buf_get_name(0)
  if vim.bo.modified or vim.fn.filereadable(file) == 0 then
    return vim.notify('Save the script before running it', vim.log.levels.WARN)
  end
  local runtime = require('config.web.tools').runtime()
  if not runtime or vim.fn.executable(runtime) == 0 then
    return vim.notify(
      'Need Node.js for JS, tsx for TS or project-local tsx for JSX/TSX',
      vim.log.levels.WARN
    )
  end
  local cwd = M.cwd()
  local source = api.nvim_get_current_win()
  local win = output and vim.fn.bufwinid(output) or -1
  if output and api.nvim_buf_is_valid(output) then
    local job = vim.b[output].terminal_job_id
    if job and vim.fn.jobwait({ job }, 0)[1] == -1 then
      return vim.notify('The previous script is still running', vim.log.levels.WARN)
    end
  end
  if win == -1 then
    vim.cmd('botright 12new')
  else
    api.nvim_set_current_win(win)
    vim.cmd.enew()
  end
  output = api.nvim_get_current_buf()
  vim.bo.bufhidden = 'wipe'
  vim.fn.jobstart({ runtime, file }, { term = true, cwd = cwd })
  api.nvim_set_current_win(source)
end

return M

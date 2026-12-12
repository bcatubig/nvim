local dap = require('dap')
local preview = require('config.web.preview')
local run = require('config.web.run')

-- Mason supplies the standalone DAP server. Child sessions reconnect to
-- the same port through nvim-dap.
for _, kind in ipairs({ 'pwa-node', 'pwa-chrome' }) do
  dap.adapters[kind] = {
    type = 'server',
    host = '127.0.0.1',
    port = '${port}',
    executable = { command = 'js-debug-adapter', args = { '${port}', '127.0.0.1' } },
  }
end

local launch = {
  name = 'Run current script',
  type = 'pwa-node',
  request = 'launch',
  cwd = run.cwd,
  program = '${file}',
  runtimeExecutable = function()
    local runtime = require('config.web.tools').runtime()
    if runtime and vim.fn.executable(runtime) == 1 then
      return runtime
    end
    vim.notify('No script runtime available for this file', vim.log.levels.WARN)
    return dap.ABORT
  end,
  sourceMaps = true,
  skipFiles = { '<node_internals>/**' },
}
local attach = {
  name = 'Attach to Node.js',
  type = 'pwa-node',
  request = 'attach',
  cwd = run.cwd,
  processId = require('dap.utils').pick_process,
  sourceMaps = true,
}
local chrome = {
  name = 'Launch Chrome at URL',
  type = 'pwa-chrome',
  request = 'launch',
  url = function()
    local url = vim.fn.input('Development URL: ', 'http://localhost:5173/')
    return url ~= '' and url or dap.ABORT
  end,
  webRoot = run.cwd,
  userDataDir = vim.fn.stdpath('cache') .. '/web-debug-chrome',
  sourceMaps = true,
}
local live = vim.tbl_extend('force', chrome, {
  name = 'Debug web preview in Chrome',
  url = function()
    local url = preview.current()
    if url then
      return url
    end
    vim.notify('Start :WebPreview first', vim.log.levels.WARN)
    return dap.ABORT
  end,
  webRoot = function()
    local _, root = preview.current()
    return root or dap.ABORT
  end,
})

dap.configurations.html = { live, chrome }
for _, ft in ipairs({ 'javascript', 'javascriptreact', 'typescript', 'typescriptreact' }) do
  dap.configurations[ft] = { launch, attach, live, chrome }
end

-- Mason doesn't provide Emmet. Keep it in Neovim's data directory.
local M = {}
local prefix = vim.fn.stdpath('data') .. '/web'
local modules = prefix .. '/node_modules'
local version = '2.4.11'

function M.install()
  if vim.fn.executable('npm') == 0 then
    return
  end
  local ok, pkg = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(modules .. '/emmet/package.json')))
  end)
  if ok and type(pkg) == 'table' and pkg.version == version then
    return
  end
  vim.fn.mkdir(prefix, 'p')
  vim.system(
    {
      'npm',
      'install',
      '--prefix',
      prefix,
      '--ignore-scripts',
      '--no-save',
      '--no-package-lock',
      '--no-audit',
      '--no-fund',
      'emmet@' .. version,
    },
    { cwd = prefix, text = true },
    vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        vim.notify('Installing Emmet failed: ' .. result.stderr, vim.log.levels.WARN)
      end
    end)
  )
end

function M.emmet()
  if vim.fn.executable('node') == 0 then
    vim.notify('Emmet needs Node.js', vim.log.levels.WARN)
    return
  end
  return { 'node', vim.fn.stdpath('config') .. '/lua/config/web/emmet.cjs', modules }
end

return M

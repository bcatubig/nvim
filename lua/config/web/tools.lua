-- npm tools that Mason doesn't provide. Install into Neovim's data directory,
-- never into the project being edited.
local M = {}
local prefix = vim.fn.stdpath('data') .. '/web'
local modules = prefix .. '/node_modules'
local packages = { emmet = '2.4.11', tsx = '4.23.15', mrmime = '2.0.1' }

function M.install()
  if vim.fn.executable('npm') == 0 then
    return
  end
  local args = {
    'npm',
    'install',
    '--prefix',
    prefix,
    '--ignore-scripts',
    '--no-save',
    '--no-package-lock',
    '--no-audit',
    '--no-fund',
  }
  local missing = false
  for name, version in pairs(packages) do
    local ok, pkg = pcall(function()
      return vim.json.decode(
        table.concat(vim.fn.readfile(modules .. '/' .. name .. '/package.json'))
      )
    end)
    missing = missing or not ok or pkg.version ~= version
    table.insert(args, name .. '@' .. version)
  end
  if missing then
    vim.fn.mkdir(prefix, 'p')
    vim.system(
      args,
      { cwd = prefix, text = true },
      vim.schedule_wrap(function(result)
        if result.code ~= 0 then
          vim.notify('Installing web tools failed: ' .. result.stderr, vim.log.levels.WARN)
        end
      end)
    )
  end
end

function M.helper(name)
  if vim.fn.executable('node') == 0 then
    vim.notify('Web tools need Node.js', vim.log.levels.WARN)
    return
  end
  return { 'node', vim.fn.stdpath('config') .. '/web/' .. name .. '.cjs', modules }
end

function M.runtime()
  local ft = vim.bo.filetype
  if ft == 'javascript' then
    return vim.fn.exepath('node')
  end
  local local_tsx = vim.fs.find('node_modules/.bin/tsx', {
    path = vim.fn.expand('%:p:h'),
    upward = true,
  })[1]
  if local_tsx and vim.fn.executable(local_tsx) == 1 then
    return local_tsx
  end
  if ft == 'typescript' then
    return modules .. '/.bin/tsx'
  end
end

return M

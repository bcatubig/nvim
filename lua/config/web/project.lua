local M = {}

local function manifest(dir)
  local path = dir .. '/package.json'
  if vim.fn.filereadable(path) == 1 then
    local ok, pkg = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
    end)
    if ok and type(pkg) == 'table' then
      return pkg
    end
  end
  return {}
end

local function find_project(dir, boundary, matches)
  while dir and dir ~= vim.fs.dirname(dir) do
    if matches(dir) then
      return dir
    end
    if dir == boundary or vim.uv.fs_stat(dir .. '/.git') then
      break
    end
    dir = vim.fs.dirname(dir)
  end
end

function M.tailwind_root(path)
  local file = type(path) == 'number' and vim.api.nvim_buf_get_name(path) or path
  local start = vim.fn.isdirectory(file) == 1 and file or vim.fs.dirname(file)
  return find_project(start, nil, function(dir)
    for _, ext in ipairs({ 'js', 'ts', 'cjs', 'mjs', 'cts', 'mts' }) do
      if vim.uv.fs_stat(dir .. '/tailwind.config.' .. ext) then
        return true
      end
    end
    local pkg = manifest(dir)
    return vim.tbl_get(pkg, 'dependencies', 'tailwindcss')
      or vim.tbl_get(pkg, 'devDependencies', 'tailwindcss')
  end)
end

-- A package.json is a lint config only for the package containing that
-- field. Never add it to a shared list of filenames for subsequent buffers.
local locks =
  { 'package-lock.json', 'yarn.lock', 'pnpm-lock.yaml', 'bun.lockb', 'bun.lock', '.git' }

function M.lint_root(field, configs)
  return function(buf, on_dir)
    if vim.fs.root(buf, { { 'deno.json', 'deno.jsonc', 'deno.lock' } }) then
      return
    end
    local root = vim.fs.root(buf, { locks })
    local start = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
    local config = find_project(start, root, function(dir)
      return manifest(dir)[field]
        or vim.iter(configs):any(function(name)
          return vim.fn.filereadable(dir .. '/' .. name) == 1
        end)
    end)
    if config then
      on_dir(root or config)
    end
  end
end

return M

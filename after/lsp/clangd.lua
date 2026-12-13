local checks = {
  'bugprone-macro-parentheses',
  'bugprone-sizeof-expression',
  'bugprone-suspicious-memset-usage',
  'cert-msc30-c',
  'portability-simd-intrinsics',
  'readability-redundant-control-flow',
}

local warnings = {
  '-Wall',
  '-Wextra',
  '-Wshadow',
  '-Wformat=2',
  '-Wstrict-prototypes',
  '-Wmissing-prototypes',
  '-Wundef',
}

local function build_database(dir)
  return vim.uv.fs_stat(vim.fs.joinpath(dir, 'build', 'compile_commands.json'))
end

-- Use the closest marker so nested policies and build directories get
-- their own client even when the outer workspace contains a .clangd.
local function workspace(buf)
  local root = vim.fs.root(buf, { vim.lsp.config.clangd.root_markers })
  for dir in vim.fs.parents(vim.api.nvim_buf_get_name(buf)) do
    if dir == root or build_database(dir) then
      return dir
    end
  end
end

-- User config takes precedence over project YAML. Supply only defaults
-- for settings the user and project have left alone.
local function fallbacks(root, user)
  local policy = table.concat(user, '\n')
  local tidy, flags
  local dir = root
  while dir do
    local file = vim.fs.joinpath(dir, '.clangd')
    if vim.fn.filereadable(file) == 1 then
      policy = policy .. '\n' .. table.concat(vim.fn.readfile(file), '\n')
    end
    tidy = tidy or vim.uv.fs_stat(vim.fs.joinpath(dir, '.clang-tidy'))
    flags = flags
      or vim.uv.fs_stat(vim.fs.joinpath(dir, 'compile_flags.txt'))
      or vim.uv.fs_stat(vim.fs.joinpath(dir, 'compile_commands.json'))
      or build_database(dir)
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end

  local function configured(key)
    return policy:find('%f[%w]' .. key .. [[['"]?%s*:]])
  end

  local diagnostics = {}
  if not tidy and not configured('ClangTidy') then
    diagnostics.ClangTidy = { Add = checks }
  end
  for _, name in ipairs({ 'MissingIncludes', 'UnusedIncludes' }) do
    if not configured(name) then
      diagnostics[name] = 'Strict'
    end
  end

  local defaults = {}
  if next(diagnostics) then
    defaults.Diagnostics = diagnostics
  end
  if not flags and not configured('CompileFlags') then
    defaults.CompileFlags = { Add = warnings }
  end
  return defaults
end

-- Leave the actual user config in place. The server alone sees this copy
-- inside Neovim's temporary directory. clangd accepts JSON as YAML.
local function environment(root)
  local mac = vim.fn.has('mac') == 1
  local path = mac and 'Library/Preferences/clangd/config.yaml' or 'clangd/config.yaml'
  local base = mac and vim.env.HOME or vim.env.XDG_CONFIG_HOME or vim.fn.expand('~/.config')
  local file = vim.fs.joinpath(base, path)
  local user = vim.fn.filereadable(file) == 1 and vim.fn.readfile(file) or {}
  local defaults = fallbacks(root, user)
  if not next(defaults) then
    return
  end
  local home = vim.fn.tempname()
  local config = vim.fs.joinpath(home, path)
  vim.fn.mkdir(vim.fs.dirname(config), 'p')
  table.insert(user, '---')
  defaults.If = { PathMatch = [[.*\.c]] }
  table.insert(user, vim.json.encode(defaults))
  vim.fn.writefile(user, config)
  return mac and { HOME = home } or { XDG_CONFIG_HOME = home }
end

---@type vim.lsp.Config
return {
  root_dir = function(buf, on_dir)
    if vim.fn.executable('clangd') == 1 then
      on_dir(workspace(buf))
    end
  end,
  cmd = function(dispatchers, config)
    return vim.lsp.rpc.start({ 'clangd', '--clang-tidy' }, dispatchers, {
      cwd = config.root_dir,
      env = environment(config.root_dir),
    })
  end,
}

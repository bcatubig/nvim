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

-- The C defaults that nobody has replaced, as one clangd config fragment. A
-- key written in the user config or in a .clangd above the file, even for
-- some paths only, leaves that setting to its author in the whole workspace.
local function defaults(root, user)
  local set = {}
  local function scan(lines)
    for _, line in ipairs(lines) do
      if not line:match('^%s*#') then
        for _, key in ipairs({ 'ClangTidy', 'MissingIncludes', 'CompileFlags' }) do
          set[key] = set[key] or line:find(key, 1, true) ~= nil
        end
      end
    end
  end
  scan(user)
  local dir = root
  while dir do
    local file = vim.fs.joinpath(dir, '.clangd')
    if vim.fn.filereadable(file) == 1 then
      scan(vim.fn.readfile(file))
    end
    -- A project's own check selection and compile command count as well.
    set.ClangTidy = set.ClangTidy or vim.uv.fs_stat(vim.fs.joinpath(dir, '.clang-tidy'))
    set.CompileFlags = set.CompileFlags
      or vim.uv.fs_stat(vim.fs.joinpath(dir, 'compile_flags.txt'))
      or vim.uv.fs_stat(vim.fs.joinpath(dir, 'compile_commands.json'))
      or build_database(dir)
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end

  local diagnostics = {
    ClangTidy = not set.ClangTidy and { Add = checks } or nil,
    MissingIncludes = not set.MissingIncludes and 'Strict' or nil,
  }
  local fragment = {
    If = { PathMatch = [[.*\.c]] },
    CompileFlags = not set.CompileFlags and { Add = warnings } or nil,
    Diagnostics = next(diagnostics) and diagnostics or nil,
  }
  if fragment.CompileFlags or fragment.Diagnostics then
    return vim.json.encode(fragment)
  end
end

-- Leave the actual user config in place. The server alone sees this copy
-- inside Neovim's temporary directory. clangd accepts JSON as YAML.
local function environment(root)
  local mac = vim.fn.has('mac') == 1
  local path = mac and 'Library/Preferences/clangd/config.yaml' or 'clangd/config.yaml'
  local base = mac and vim.env.HOME or vim.env.XDG_CONFIG_HOME or vim.fn.expand('~/.config')
  local file = vim.fs.joinpath(base, path)
  local user = vim.fn.filereadable(file) == 1 and vim.fn.readfile(file) or {}
  local fragment = defaults(root, user)
  if not fragment then
    return
  end
  vim.list_extend(user, { '---', fragment })
  local home = vim.fn.tempname()
  local config = vim.fs.joinpath(home, path)
  vim.fn.mkdir(vim.fs.dirname(config), 'p')
  vim.fn.writefile(user, config)
  return mac and { HOME = home } or { XDG_CONFIG_HOME = home }
end

local command = { 'clangd', '--clang-tidy' }

local function reuse_client(client, config)
  return client.name == config.name
    and not client:is_stopped()
    and client.config.root_dir == config.root_dir
    and vim.deep_equal(client.config.cmd, config.cmd)
end

---@type vim.lsp.Config
return {
  filetypes = { 'c', 'cpp' },
  reuse_client = reuse_client,
  root_dir = function(buf, on_dir)
    if vim.fn.executable('clangd') == 0 then
      return
    end
    local root = workspace(buf)
    -- clangd matches .c and .C alike on macOS. Keep uppercase C++ sources
    -- on a client using the original user config, even in a shared root.
    if vim.fn.has('mac') == 1 and vim.api.nvim_buf_get_name(buf):match('%.C$') then
      local config = vim.deepcopy(vim.lsp.config.clangd)
      config.root_dir = root
      config.cmd = command
      vim.lsp.start(config, { bufnr = buf, reuse_client = reuse_client })
      return
    end
    on_dir(root)
  end,
  cmd = function(dispatchers, config)
    return vim.lsp.rpc.start(command, dispatchers, {
      cwd = config.root_dir,
      env = environment(config.root_dir),
    })
  end,
}

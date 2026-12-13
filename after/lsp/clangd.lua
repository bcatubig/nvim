-- clangd reads lint policy from YAML, with user config taking precedence
-- over the project. Only supply a default when neither sets a policy.
local function diagnostics(root, user)
  local policy = table.concat(user, '\n')
  if root then
    local files = vim.fs.find({ '.clangd', '.clang-tidy' }, {
      path = root,
      upward = true,
      limit = math.huge,
      type = 'file',
    })
    for _, path in ipairs(files) do
      if vim.fs.basename(path) == '.clang-tidy' then
        return {}
      end
      policy = policy .. '\n' .. table.concat(vim.fn.readfile(path), '\n')
    end
  end
  if policy:find('ClangTidy') then
    return {}
  end
  return {
    ClangTidy = {
      Add = {
        'bugprone-macro-parentheses',
        'bugprone-sizeof-expression',
        'bugprone-suspicious-memset-usage',
        'cert-msc30-c',
        'portability-simd-intrinsics',
        'readability-redundant-control-flow',
      },
    },
  }
end

-- Leave the actual user config in place. The server alone sees this copy
-- inside Neovim's temporary directory. clangd accepts JSON as YAML.
local function environment(root)
  local mac = vim.fn.has('mac') == 1
  local path = mac and 'Library/Preferences/clangd/config.yaml' or 'clangd/config.yaml'
  local base = mac and vim.env.HOME or vim.env.XDG_CONFIG_HOME or vim.fn.expand('~/.config')
  local file = vim.fs.joinpath(base, path)
  local user = vim.fn.filereadable(file) == 1 and vim.fn.readfile(file) or {}
  local defaults = diagnostics(root, user)
  if not next(defaults) then
    return
  end
  local home = vim.fn.tempname()
  local config = vim.fs.joinpath(home, path)
  vim.fn.mkdir(vim.fs.dirname(config), 'p')
  table.insert(user, '---')
  table.insert(user, vim.json.encode({ If = { PathMatch = [[.*\.c]] }, Diagnostics = defaults }))
  vim.fn.writefile(user, config)
  return mac and { HOME = home } or { XDG_CONFIG_HOME = home }
end

---@type vim.lsp.Config
return {
  root_dir = function(buf, on_dir)
    if vim.fn.executable('clangd') == 1 then
      -- A nested .clang-tidy can supersede an outer .clangd and vice versa.
      on_dir(vim.fs.root(buf, { { '.clangd', '.clang-tidy' } }))
    end
  end,
  cmd = function(dispatchers, config)
    return vim.lsp.rpc.start({ 'clangd', '--clang-tidy' }, dispatchers, {
      cwd = config.root_dir,
      env = environment(config.root_dir),
    })
  end,
}

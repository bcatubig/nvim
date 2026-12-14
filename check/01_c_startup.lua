-- Run before the Ansible checks load the YAML parser into this session.
local t = ...
local root = '../c-first-start/'
local source = '#if ENABLE_TRACE\n#endif\n#warning parsed_source\n'
t.files({
  [root .. 'main.c'] = source,
  [root .. 'project/.clangd'] = [[
If:
  PathMatch: vendor/.*
CompileFlags: { Add: [-Wno-shadow] }
]],
  [root .. 'project/main.c'] = source,
})

t.check('C warnings and a .clangd that replaces them need no YAML parser', function()
  t.need('clangd')
  local runtime = vim.o.runtimepath
  t.cleanup(function()
    vim.o.runtimepath = runtime
  end)
  for _, path in ipairs(vim.api.nvim_get_runtime_file('parser/yaml.*', true)) do
    vim.opt.runtimepath:remove(vim.fs.dirname(vim.fs.dirname(path)))
  end
  t.eq('YAML parser on the runtime path', {}, vim.api.nvim_get_runtime_file('parser/yaml.*', true))

  local standalone = t.open(root .. 'main.c')
  t.attached(standalone, 'clangd')
  t.wait('the warning about an undefined macro', function()
    return t.diagnostic(standalone, '-Wundef')
  end)

  local project = t.open(root .. 'project/main.c')
  t.attached(project, 'clangd')
  t.wait_message(project, 'parsed_source')
  t.eq('warnings in the project', nil, t.diagnostic(project, '-Wundef'))
end)

-- Run before the Ansible checks load the YAML parser into this session.
local t = ...
local project = '../c-warnings/first-start/'
t.files({
  [project .. '.clangd'] = [[
If:
  PathMatch: vendor/.*
  PathExclude: vendor/local/.*
CompileFlags: { Add: [-Wno-shadow] }
]],
  [project .. 'main.c'] = '#if ENABLE_TRACE\n#endif\n#warning parsed_source\n',
})

t.check('Conditional policies leave warnings to clangd without a YAML parser', function()
  t.need('clangd')
  local runtime = vim.o.runtimepath
  t.cleanup(function()
    vim.o.runtimepath = runtime
  end)
  for _, path in ipairs(vim.api.nvim_get_runtime_file('parser/yaml.*', true)) do
    vim.opt.runtimepath:remove(vim.fs.dirname(vim.fs.dirname(path)))
  end
  t.eq('YAML parser on the runtime path', {}, vim.api.nvim_get_runtime_file('parser/yaml.*', true))
  local buf = t.open(project .. 'main.c')
  t.attached(buf, 'clangd')
  t.wait_message(buf, 'parsed_source')
  t.eq('fallback warnings', nil, t.diagnostic(buf, '-Wundef'))
end)

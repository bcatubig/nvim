local t = ...

local source = [[
#define DOUBLE(n) n + n
#warning parsed_source
int main(void) { return DOUBLE(0); }
]]
t.files({ ['../c-tidy/main.c'] = source })

local function finding(buf)
  return t.diagnostic(buf, 'bugprone-macro-parentheses') ~= nil
end

t.check('clangd flags unprotected macro arguments in C until corrected', function()
  t.need('clangd')
  local buf = t.open('../c-tidy/main.c')
  t.attached(buf, 'clangd')
  t.eq('macro warning', true, function()
    return finding(buf)
  end)
  vim.api.nvim_buf_set_lines(buf, 0, 1, false, { '#define DOUBLE(n) ((n) + (n))' })
  t.eq('macro warning after correction', false, function()
    return finding(buf)
  end)
end)

t.files({
  ['../c-tidy/.clangd'] = 'CompileFlags: { Add: [-DPROJECT] }\n',
  ['../c-tidy/lib/.clang-tidy'] = "Checks: '-*,bugprone-sizeof-expression'\n",
  ['../c-tidy/lib/main.c'] = source,
  ['../c-tidy/vendor/.clangd'] = 'Diagnostics: { ClangTidy: { Add: [bugprone-sizeof-expression] } }\n',
  ['../c-tidy/vendor/src/main.c'] = source,
  ['../c-tidy/main.cpp'] = source,
  ['../c-tidy/upper.C'] = source,
  ['../c-tidy/api.h'] = 'namespace api {}\n' .. source,
})

t.check('Project clang-tidy policies and C++ files keep their own checks', function()
  t.need('clangd')
  for _, path in ipairs({ 'lib/main.c', 'vendor/src/main.c', 'main.cpp', 'upper.C', 'api.h' }) do
    local buf = t.open('../c-tidy/' .. path)
    t.attached(buf, 'clangd')
    t.wait_message(buf, 'parsed_source')
    t.eq(path .. ' macro warning', false, finding(buf))
  end
end)

t.files({
  ['../c-tidy/save.c'] = source,
})

t.check('Opening, editing and saving C runs no standalone lint, analysis, build or test', function()
  t.need('clangd')
  t.need('clang-format')
  t.forbid_tools('clang-tidy', 'clang', 'scan-build', 'make', 'ctest', 'a.out')
  local buf = t.open('../c-tidy/save.c')
  t.attached(buf, 'clangd')
  t.eq('integrated warning', true, function()
    return finding(buf)
  end)
  vim.cmd('normal! Go// edited')
  vim.cmd('silent write')
end)

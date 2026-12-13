local t = ...

local source = [[
#define DOUBLE(n) n + n
#warning parsed_source
int main(void) { return DOUBLE(0); }
]]
t.files({ ['../c-tidy/main.c'] = source })

local function finding(buf)
  for _, item in ipairs(vim.diagnostic.get(buf)) do
    if item.code == 'bugprone-macro-parentheses' then
      return true
    end
  end
  return false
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
  ['../c-tidy/api.h'] = 'namespace api {}\n' .. source,
})

t.check('Project clang-tidy policies and C++ files keep their own checks', function()
  t.need('clangd')
  for _, path in ipairs({ 'lib/main.c', 'vendor/src/main.c', 'main.cpp', 'api.h' }) do
    local buf = t.open('../c-tidy/' .. path)
    t.attached(buf, 'clangd')
    t.wait(path .. ' parsed', function()
      for _, item in ipairs(vim.diagnostic.get(buf)) do
        if item.message:lower():find('parsed_source') then
          return true
        end
      end
    end)
    t.eq(path .. ' macro warning', false, finding(buf))
  end
end)

local record = '#!/bin/sh\necho "$0" >> "$C_TOOL_LOG"\n'
t.files({
  ['../c-tidy/save.c'] = source,
  ['../c-tidy-tools/clang-tidy'] = record,
  ['../c-tidy-tools/clang'] = record,
  ['../c-tidy-tools/scan-build'] = record,
  ['../c-tidy-tools/make'] = record,
  ['../c-tidy-tools/ctest'] = record,
  ['../c-tidy-tools/a.out'] = record,
})

t.check('Opening, editing and saving C runs no standalone lint, analysis, build or test', function()
  t.need('clangd')
  t.need('clang-format')
  t.set(vim.env, 'C_TOOL_LOG', t.path('../c-tool-log'))
  t.set(vim.env, 'PATH', t.path('../c-tidy-tools') .. ':' .. vim.env.PATH)
  local buf = t.open('../c-tidy/save.c')
  t.attached(buf, 'clangd')
  t.eq('integrated warning', true, function()
    return finding(buf)
  end)
  vim.cmd('normal! Go// edited')
  vim.cmd('silent write')
  t.idle()
  t.eq('tool invocation log', 0, vim.fn.filereadable(vim.env.C_TOOL_LOG))
end)

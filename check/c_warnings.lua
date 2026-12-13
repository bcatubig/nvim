local t = ...

local source = [[
#include <stdio.h>
#if ENABLE_TRACE
#endif
int count;
int report(int count)
{
    return printf("%s", count);
}
]]
t.files({ ['../c-warnings/report.c'] = source })

local function warned(buf, code)
  for _, item in ipairs(vim.diagnostic.get(buf)) do
    if item.code == code then
      return true
    end
  end
  return false
end

local function open(name)
  local buf = t.open('../c-warnings/' .. name)
  t.attached(buf, 'clangd')
  -- A format mismatch is diagnosed even without extra warning flags.
  t.wait(name .. ' format diagnostic', function()
    return warned(buf, '-Wformat')
  end)
  return buf
end

t.check('Standalone C shows compiler warnings and clears them after an edit', function()
  t.need('clangd')
  local buf = open('report.c')
  for _, code in ipairs({ '-Wundef', '-Wshadow', '-Wmissing-prototypes' }) do
    t.eq(code, true, warned(buf, code))
  end
  vim.api.nvim_buf_set_lines(buf, 1, -1, false, {
    'int main(void)',
    '{',
    '    return printf("%d", 1);',
    '}',
  })
  t.eq('corrected diagnostics', {}, function()
    return vim.diagnostic.get(buf)
  end)
end)

t.files({
  ['../c-warnings/report.cpp'] = source,
  ['../c-warnings/mixed/.clangd'] = 'Diagnostics: { UnusedIncludes: None }\n',
  ['../c-warnings/mixed/.clang-tidy'] = "Checks: '-*,bugprone-sizeof-expression'\n",
  ['../c-warnings/mixed/flags/compile_flags.txt'] = '-Wno-shadow\n',
  ['../c-warnings/mixed/flags/report.c'] = source,
  ['../c-warnings/mixed/custom/.clangd'] = 'CompileFlags: { Add: [-Wno-shadow] }\n',
  ['../c-warnings/mixed/custom/report.c'] = source,
  ['../c-warnings/mixed/db/build/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path('../c-warnings/mixed/db'),
      file = 'report.c',
      arguments = { 'cc', '-Wno-shadow', '-c', 'report.c' },
    },
  }),
  ['../c-warnings/mixed/db/report.c'] = source,
})

t.check('C++ and project commands keep their own warning policy', function()
  t.need('clangd')
  for _, name in ipairs({
    'report.cpp',
    'mixed/flags/report.c',
    'mixed/custom/report.c',
    'mixed/db/report.c',
  }) do
    local buf = open(name)
    t.eq(name .. ' shadowing', false, warned(buf, '-Wshadow'))
    t.eq(name .. ' undefined macro', false, warned(buf, '-Wundef'))
  end
end)

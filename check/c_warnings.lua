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
  return t.diagnostic(buf, code) ~= nil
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
  ['../c-warnings/mixed/upper.C'] = source,
  ['../c-warnings/mixed/lower.c'] = source,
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

t.check('Opening a C++ .C source first keeps warnings separate in a mixed project', function()
  t.need('clangd')
  local cpp = open('mixed/upper.C')
  t.eq('uppercase .C filetype', 'cpp', vim.bo[cpp].filetype)
  t.eq('C++ undefined macro', false, warned(cpp, '-Wundef'))
  t.eq('C undefined macro', true, warned(open('mixed/lower.c'), '-Wundef'))
end)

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

t.files({
  ['../c-warnings/scoped/.clangd'] = [[
# CompileFlags: { Add: [-Wno-shadow] }
If: { PathMatch: ['vendor/.*', 'generated/.*'], PathExclude: vendor/local/.* }
CompileFlags: { Add: [-Wno-shadow] }
]],
  ['../c-warnings/scoped/main.c'] = source,
  ['../c-warnings/scoped/vendor/main.c'] = source,
  ['../c-warnings/scoped/vendor/local/main.c'] = source,
  ['../c-warnings/exclude/.clangd'] = [[
If:
  PathExclude: src/.*
CompileFlags: { Add: [-Wno-shadow] }
]],
  ['../c-warnings/exclude/src/main.c'] = source,
  ['../c-warnings/exclude/vendor/main.c'] = source,
})

t.check('Conditional clangd rules replace C warnings only for matching paths', function()
  t.need('clangd')
  t.parsers('yaml')
  for _, path in ipairs({ 'scoped/main.c', 'exclude/src/main.c', 'scoped/vendor/local/main.c' }) do
    t.eq(path, true, warned(open(path), '-Wshadow'))
  end
  for _, path in ipairs({ 'scoped/vendor/main.c', 'exclude/vendor/main.c' }) do
    t.eq(path, false, warned(open(path), '-Wundef'))
  end
end)

t.files({
  ['../c-warnings/first-start/.clangd'] = [[
If:
  PathMatch: vendor/.*
  PathExclude: vendor/local/.*
CompileFlags: { Add: [-Wno-shadow] }
]],
  ['../c-warnings/first-start/main.c'] = source,
})

t.check('Conditional policies leave warnings to clangd without a YAML parser', function()
  t.need('clangd')
  local parser = vim.treesitter.get_string_parser
  t.set(vim.treesitter, 'get_string_parser', function(text, lang, ...)
    if lang == 'yaml' then
      error('YAML parser unavailable')
    end
    return parser(text, lang, ...)
  end)
  t.eq('fallback warnings', false, warned(open('first-start/main.c'), '-Wundef'))
end)

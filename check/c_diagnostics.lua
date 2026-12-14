-- What clangd reports on a C or C++ file: under the policy of the config
-- where a project has none of its own, and under that of the project where
-- it has.
local t = ...

-- A macro whose argument is not in parentheses, which clang-tidy objects to.
local macro = 'bugprone-macro-parentheses'
local untidy = [[
#define DOUBLE(n) n + n
#warning parsed_source
int main(void) { return DOUBLE(0); }
]]

-- A macro that is not defined, a variable that hides another, a function
-- without a prototype and a value that does not fit its format.
local careless = [[
#include <stdio.h>
#if ENABLE_TRACE
#endif
int count;
int report(int count)
{
    return printf("%s", count);
}
]]

-- A header that is used only through another one, and one that is not used.
local includes = [[
#include "front.h"
#include "unused.h"

int main(void)
{
    return front() + detail();
}
]]
local marked = '#warning include_check\n'

t.files({
  ['../c-tidy/main.c'] = untidy,
  ['../c-tidy/save.c'] = untidy,
  ['../c-tidy/.clangd'] = 'CompileFlags: { Add: [-DPROJECT] }\n',
  ['../c-tidy/lib/.clang-tidy'] = "Checks: '-*,bugprone-sizeof-expression'\n",
  ['../c-tidy/lib/main.c'] = untidy,
  ['../c-tidy/vendor/.clangd'] = 'Diagnostics: { ClangTidy: { Add: [bugprone-sizeof-expression] } }\n',
  ['../c-tidy/vendor/src/main.c'] = untidy,
  ['../c-tidy/main.cpp'] = untidy,
  ['../c-tidy/api.h'] = 'namespace api {}\n' .. untidy,

  ['../c-warnings/report.c'] = careless,
  ['../c-warnings/report.cpp'] = careless,
  ['../c-warnings/mixed/.clangd'] = 'Diagnostics: { UnusedIncludes: None }\n',
  ['../c-warnings/mixed/.clang-tidy'] = "Checks: '-*,bugprone-sizeof-expression'\n",
  ['../c-warnings/mixed/lower.c'] = careless,
  ['../c-warnings/mixed/flags/compile_flags.txt'] = '-Wno-shadow\n',
  ['../c-warnings/mixed/flags/report.c'] = careless,
  ['../c-warnings/mixed/custom/.clangd'] = 'CompileFlags: { Add: [-Wno-shadow] }\n',
  ['../c-warnings/mixed/custom/report.c'] = careless,
  ['../c-warnings/mixed/db/build/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path('../c-warnings/mixed/db'),
      file = 'report.c',
      arguments = { 'cc', '-Wno-shadow', '-c', 'report.c' },
    },
  }),
  ['../c-warnings/mixed/db/report.c'] = careless,
  ['../c-warnings/scoped/.clangd'] = [[
If: { PathMatch: vendor/.* }
CompileFlags: { Add: [-Wno-shadow] }
]],
  ['../c-warnings/scoped/main.c'] = careless,
  ['../c-warnings/scoped/vendor/main.c'] = careless,
  ['../c-warnings/commented/.clangd'] = [[
# CompileFlags: { Add: [-Wno-shadow] }
Completion: { HeaderInsertion: Never }
]],
  ['../c-warnings/commented/main.c'] = careless,

  -- The three headers are those of c_includes.lua.
  ['../c-includes/detail.h'] = '#pragma once\nint detail(void);\n',
  ['../c-includes/front.h'] = '#pragma once\n#include "detail.h"\nint front(void);\n',
  ['../c-includes/unused.h'] = '#pragma once\nint unused(void);\n',
  ['../c-includes/intentional/public.h'] = [[
#pragma once
#include "../detail.h" // IWYU pragma: export
]],
  ['../c-includes/intentional/main.c'] = marked .. [[
#include "public.h"
#include "../unused.h" // IWYU pragma: keep
int main(void) { return detail(); }
]],
  ['../c-includes/disabled/.clangd'] = [[
Diagnostics:
  MissingIncludes: None
  UnusedIncludes: None
]],
  ['../c-includes/disabled/main.c'] = marked .. includes:gsub('#include "', '#include "../'),
  ['../c-includes/main.cpp'] = marked .. includes,
})

-- What shows that clangd has read a file, as a filter of t.diagnostics. Each
-- of the three texts above has something that is reported under any policy:
-- a `#warning`, or a value that does not fit its format.
local warned = { text = 'parsed_source' }
local misformatted = { code = '-Wformat' }
local include_checked = { text = 'include_check' }

-- Opens a file and waits until clangd has read it. A row is the path of the
-- file, with what shows that clangd has read it in `parsed`, the codes that
-- clangd must report on the file in `shows`, and the codes that it must not
-- in `hides`. Returns the buffer.
local function open(row)
  local path = row[1]
  local buf = t.open(path)
  t.attached(buf, 'clangd')
  t.wait('clangd to have read ' .. path, function()
    return t.diagnostics(buf, row.parsed)[1]
  end)
  for _, code in ipairs(row.shows or {}) do
    t.wait(code .. ' on ' .. path, function()
      return t.diagnostic(buf, code)
    end)
  end
  for _, code in ipairs(row.hides or {}) do
    local what = ('whether clangd reports %s on %s'):format(code, path)
    t.eq(what, false, t.diagnostic(buf, code) ~= nil)
  end
  return buf
end

t.needs('clangd')

t.check('clangd flags unprotected macro arguments in C until corrected', function()
  local buf = open({ '../c-tidy/main.c', parsed = warned, shows = { macro } })
  vim.api.nvim_buf_set_lines(buf, 0, 1, false, { '#define DOUBLE(n) ((n) + (n))' })
  t.eq('the macro warning after correction', nil, function()
    return t.diagnostic(buf, macro)
  end)
end)

t.check('Standalone C shows compiler warnings and clears them after an edit', function()
  local buf = open({
    '../c-warnings/report.c',
    parsed = misformatted,
    shows = { '-Wundef', '-Wshadow', '-Wmissing-prototypes' },
  })
  vim.api.nvim_buf_set_lines(buf, 1, -1, false, {
    'int main(void)',
    '{',
    '    return printf("%d", 1);',
    '}',
  })
  t.eq('corrected diagnostics', {}, function()
    return t.diagnostics(buf)
  end)
end)

-- The checks that only open files: the name of each, and its rows.
local policies = {
  {
    'Project clang-tidy policies and C++ files keep their own checks',
    { '../c-tidy/lib/main.c', parsed = warned, hides = { macro } },
    { '../c-tidy/vendor/src/main.c', parsed = warned, hides = { macro } },
    { '../c-tidy/main.cpp', parsed = warned, hides = { macro } },
    { '../c-tidy/api.h', parsed = warned, hides = { macro } },
  },
  {
    'A project that sets other clangd keys keeps the C compiler warnings',
    { '../c-warnings/mixed/lower.c', parsed = misformatted, shows = { '-Wundef' } },
  },
  {
    'C++ and project commands keep their own warning policy',
    { '../c-warnings/report.cpp', parsed = misformatted, hides = { '-Wshadow', '-Wundef' } },
    {
      '../c-warnings/mixed/flags/report.c',
      parsed = misformatted,
      hides = { '-Wshadow', '-Wundef' },
    },
    {
      '../c-warnings/mixed/custom/report.c',
      parsed = misformatted,
      hides = { '-Wshadow', '-Wundef' },
    },
    { '../c-warnings/mixed/db/report.c', parsed = misformatted, hides = { '-Wshadow', '-Wundef' } },
  },
  {
    'Compile flags in a project .clangd, even for some paths, replace the C warnings',
    { '../c-warnings/scoped/main.c', parsed = misformatted, hides = { '-Wundef' } },
    { '../c-warnings/scoped/vendor/main.c', parsed = misformatted, hides = { '-Wundef' } },
    -- Its flags are in a comment.
    { '../c-warnings/commented/main.c', parsed = misformatted, shows = { '-Wundef' } },
  },
  {
    'clangd respects exported and kept headers, project include policies and C++',
    {
      '../c-includes/disabled/main.c',
      parsed = include_checked,
      hides = { 'missing-includes', 'unused-includes' },
    },
    {
      '../c-includes/intentional/main.c',
      parsed = include_checked,
      hides = { 'missing-includes', 'unused-includes' },
    },
    { '../c-includes/main.cpp', parsed = include_checked, hides = { 'missing-includes' } },
  },
}

for _, policy in ipairs(policies) do
  t.check(policy[1], function()
    for i = 2, #policy do
      open(policy[i])
    end
  end)
end

t.needs('clangd', 'clang-format')

t.check('Opening, editing and saving C runs no standalone lint, analysis, build or test', function()
  t.forbid_tools('clang-tidy', 'clang', 'scan-build', 'make', 'ctest', 'a.out')
  open({ '../c-tidy/save.c', parsed = warned, shows = { macro } })
  vim.cmd('normal! Go// edited')
  vim.cmd('silent write')
end)

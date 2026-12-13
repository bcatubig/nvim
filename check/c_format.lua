local t = ...

local function disk()
  return table.concat(vim.fn.readfile(vim.api.nvim_buf_get_name(0), 'b'), '\n')
end

local function save(expected)
  vim.cmd('silent write')
  t.eq('buffer', expected, table.concat(vim.fn.getline(1, '$'), '\n') .. '\n')
  t.eq('saved file', expected, disk())
end

t.files({
  ['c-format/simple.c'] = [[
#include "z.h"
#include "a.h"

int*select_ptr(int * p){if(p){return p;}return 0;}]],
})

t.check('Mason clang-format gives standalone C K&R layout and preserves include order', function()
  t.need('clang-format')
  t.eq(
    'the clang-format on PATH',
    vim.fs.joinpath(vim.fn.stdpath('data'), 'mason/bin/clang-format'),
    vim.fn.exepath('clang-format')
  )
  t.open('c-format/simple.c')
  save([[
#include "z.h"
#include "a.h"

int *select_ptr(int *p)
{
    if (p) {
        return p;
    }
    return 0;
}
]])
end)

local untidy = 'int f(void){return 1;}\n'
local function project_style(width)
  return 'BasedOnStyle: LLVM\nAllowShortFunctionsOnASingleLine: None\nIndentWidth: '
    .. width
    .. '\n'
end

t.files({
  ['c-format/project/.clang-format'] = project_style(2),
  ['c-format/project/lib/_clang-format'] = project_style(6),
  ['c-format/project/src/main.c'] = untidy,
  ['c-format/project/lib/src/helper.c'] = untidy,
  ['c-format/project/lib/src/main.cpp'] = untidy,
  ['c-format/other.cpp'] = untidy,
})

t.check('C and C++ follow the nearest project style with either clang-format filename', function()
  t.need('clang-format')
  for name, width in pairs({
    ['src/main.c'] = 2,
    ['lib/src/helper.c'] = 6,
    ['lib/src/main.cpp'] = 6,
  }) do
    t.open('c-format/project/' .. name)
    save('int f(void) {\n' .. string.rep(' ', width) .. 'return 1;\n}\n')
  end
end)

t.check('C++ without a project style stays untouched even with clangd attached', function()
  t.need('clangd')
  t.need('clang-format')
  t.attached(t.open('c-format/other.cpp'), 'clangd')
  save(untidy)
end)

local tidy = 'int f(void)\n{\n    return 1;\n}\n'
t.files({
  ['c-format/switched.c'] = untidy,
  ['c-format/missing.c'] = untidy,
})

t.check('Manual C formatting works independently of the save toggle', function()
  t.need('clang-format')
  t.open('c-format/switched.c')
  t.set(vim.g, 'disable_autoformat', false)
  vim.cmd('normal \\f')
  save(untidy)
  vim.api.nvim_feedkeys(vim.keycode('<leader>cf'), 'mx', false)
  t.eq('manually formatted buffer', tidy, table.concat(vim.fn.getline(1, '$'), '\n') .. '\n')
  t.eq('disk before save', untidy, disk())
  vim.cmd('silent edit!')
  vim.cmd('normal \\f')
  save(tidy)
end)

t.check('Missing clang-format leaves C alone and reports the problem even with clangd', function()
  t.need('clangd')
  t.attached(t.open('c-format/missing.c'), 'clangd')
  t.set(vim.env, 'PATH', t.path_without('clang-format'))
  local messages = t.notified()
  save(untidy)
  t.idle()
  t.eq(
    'missing formatter',
    true,
    vim.list_contains(messages(), 'Formatters unavailable for c file')
  )
end)

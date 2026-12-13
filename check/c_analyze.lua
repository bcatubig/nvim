local t = ...
local root = '../c-analysis'
local defect = [[
int read_value(int *value)
{
    if (!value)
        return *value;
    return 0;
}
]]

t.files({
  [root .. '/single/sample.c'] = defect,
})

local function notified(messages, text)
  t.wait(text, function()
    for _, message in ipairs(messages()) do
      if message:find(text, 1, true) then
        return true
      end
    end
  end)
end

t.check('CAnalyze finds a null dereference and clears quickfix after a repair', function()
  t.need('clangd')
  t.need('clang')
  local buf = t.open(root .. '/single/sample.c')
  local messages = t.notified()
  vim.cmd.CAnalyze()
  notified(messages, 'Analyzing')
  notified(messages, '1 finding')
  local entry = vim.fn.getqflist()[1]
  t.eq('the null dereference', true, entry.text:find('core.NullDereference', 1, true) ~= nil)
  vim.cmd('silent cfirst')
  t.eq('the source', buf, vim.api.nvim_get_current_buf())
  t.eq('the failing line', 4, vim.fn.line('.'))
  vim.api.nvim_buf_set_lines(buf, 2, 3, false, { '    if (value)' })
  vim.cmd('silent write')
  vim.cmd.CAnalyze()
  notified(messages, 'no findings')
  t.eq('the clean result', {}, vim.fn.getqflist())
end)

local project = root .. '/configured project'
t.files({
  [project .. '/source.c'] = [[
#include "choice.h"
_Static_assert(sizeof(TITLE) == 10, "include the space");
#if CONFIGURED && SELECTED
]] .. defect .. '#endif\n',
  [project .. '/include dir/choice.h'] = '#define CONFIGURED 1\n',
  [project .. '/.clangd'] = 'CompileFlags: {CompilationDatabase: picked, Add: [-DSELECTED]}\n',
  [project .. '/picked/compiler'] = '#!/bin/sh\ntouch ran-compiler\n',
  [project .. '/picked/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path(project .. '/picked'),
      file = '../source.c',
      arguments = {
        './compiler',
        '-DTITLE="two words"',
        '-I',
        '../include dir',
        '-c',
        '../source.c',
        '-MD',
        '-o',
        'build.o',
      },
    },
  }),
})

t.check(
  'CAnalyze uses the selected working directory, flags and clangd edits without building',
  function()
    t.need('clangd')
    t.need('clang')
    local buf = t.open(project .. '/source.c')
    local messages = t.notified()
    vim.cmd.CAnalyze()
    notified(messages, '1 finding')
    local entry = vim.fn.getqflist()[1]
    t.eq('the source', buf, entry.bufnr)
    t.eq('the null dereference', true, entry.text:find('core.NullDereference', 1, true) ~= nil)
    t.eq(
      'build artifacts',
      { 'compile_commands.json', 'compiler' },
      vim.fn.readdir(t.path(project .. '/picked'), function(name)
        return name ~= '.cache'
      end)
    )
  end
)

t.files({
  [root .. '/bad.c'] = 'int value = ;\n',
  [root .. '/slow.c'] = 'int value;\n',
  [root .. '/bin/clang'] = [[#!/bin/sh
case "$*" in
  *--analyze*) touch "$C_STARTED"
    for i in 1 2 3 4 5 6 7 8 9 10; do
      [ -e "$C_READY" ] && exit 0
      sleep 0.05
    done
    exit 1 ;;
esac
]],
})

t.check('CAnalyze distinguishes failed analysis and missing Clang from a clean run', function()
  t.need('clangd')
  t.need('clang')
  t.open(root .. '/bad.c')
  local messages = t.notified()
  vim.cmd.CAnalyze()
  notified(messages, 'analysis failed')
  t.eq('the compiler error', 'E', vim.fn.getqflist()[1].type)
  t.set(vim.env, 'PATH', t.path_without('clang'))
  vim.cmd.CAnalyze()
  notified(messages, 'Install clang')
end)

t.check('Only an explicit CAnalyze starts analysis and editing can continue', function()
  t.need('clangd')
  t.set(vim.env, 'PATH', t.path(root .. '/bin') .. ':' .. vim.env.PATH)
  t.set(vim.env, 'C_STARTED', t.path(root .. '/started'))
  t.set(vim.env, 'C_READY', t.path(root .. '/ready'))
  t.open(root .. '/slow.c')
  vim.api.nvim_set_current_line('int answer;')
  vim.cmd('silent write')
  t.idle()
  t.eq('analysis on save', 0, vim.fn.filereadable(vim.env.C_STARTED))
  local messages = t.notified()
  vim.cmd.CAnalyze()
  t.eq('analysis on request', 1, function()
    return vim.fn.filereadable(vim.env.C_STARTED)
  end)
  vim.api.nvim_set_current_line('int changed;')
  vim.fn.writefile({}, vim.env.C_READY)
  notified(messages, 'no findings')
  t.eq('the later edit', 'int changed;', vim.api.nvim_get_current_line())
end)

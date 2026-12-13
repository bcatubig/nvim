local t = ...

t.files({
  ['../standalone/main.c'] = [[
#include <stdio.h>

int main(void)
{
    return puts("hello");
}
]],
  ['../c-lsp/compile_flags.txt'] = '-Iinclude\n',
  ['../c-lsp/include/area.h'] = 'int area(int width, int height);\n',
  ['../c-lsp/main.c'] = [[
#include "area.h"

int main(void)
{
    return area(3, 4);
}
]],
  ['../c-lsp/main.cpp'] = 'int main() {}\n',
  ['../c-lsp/notes.txt'] = 'Hello\n',
})

t.check('One Mason clangd resolves the C library in a standalone source', function()
  t.need('clangd')
  local buf = t.open('../standalone/main.c')
  t.attached(buf, 'clangd')
  t.eq(
    'the clangd on PATH',
    vim.fs.joinpath(vim.fn.stdpath('data'), 'mason/bin/clangd'),
    vim.fn.exepath('clangd')
  )
  t.eq('clangd clients', 1, #vim.lsp.get_clients({ bufnr = buf, name = 'clangd' }))

  -- An undeclared name forces clangd to publish diagnostics before we
  -- check that the corrected call (including its header) has no errors.
  vim.api.nvim_buf_set_lines(buf, 4, 5, false, { '    return puts(missing_message);' })
  t.wait_message(buf, 'missing_message')
  vim.api.nvim_buf_set_lines(buf, 4, 5, false, { '    return puts("hello");' })
  t.eq('errors after correction', {}, function()
    return vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR })
  end)
end)

t.check('The hint toggle shows and hides C parameter names', function()
  t.need('clangd')
  local buf = t.open('../c-lsp/main.c')
  t.attached(buf, 'clangd')
  t.cleanup(function()
    vim.lsp.inlay_hint.enable(false)
  end)
  local function width_shown()
    vim.cmd.redraw()
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      for _, chunk in ipairs(mark[4].virt_text or {}) do
        if chunk[2] == 'LspInlayHint' and chunk[1]:find('width') then
          return true
        end
      end
    end
    return false
  end
  vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true })
  t.eq('width hint shown', true, width_shown)
  vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true })
  t.eq('width hint hidden', false, width_shown)
end)

t.check('gd goes from a C call to its declaration in another file', function()
  t.need('clangd')
  t.attached(t.open('../c-lsp/main.c'), 'clangd')
  vim.api.nvim_win_set_cursor(0, { 5, 12 })
  vim.api.nvim_feedkeys('gd', 'mx', false)
  t.eq('the header', t.path('../c-lsp/include/area.h'), function()
    return vim.api.nvim_buf_get_name(0)
  end)
end)

t.check('clangd attaches to C++ but leaves unrelated files alone', function()
  t.need('clangd')
  t.attached(t.open('../c-lsp/main.cpp'), 'clangd')
  local notes = t.open('../c-lsp/notes.txt')
  t.idle()
  t.eq('clangd in a text file', {}, vim.lsp.get_clients({ bufnr = notes, name = 'clangd' }))
end)

t.files({
  ['../c-lsp/kernel.cu'] = 'int value;\n',
  ['../c-lsp/source.m'] = '@interface Widget\n@end\n',
  ['../c-lsp/source.mm'] = '@interface Widget\n@end\n',
})

t.check(
  'Installing clangd does not enable editing or save hooks for CUDA or Objective-C',
  function()
    t.need('clangd')
    t.attached(t.open('../c-lsp/main.cpp'), 'clangd')
    for _, name in ipairs({ 'kernel.cu', 'source.m', 'source.mm' }) do
      local buf = t.open('../c-lsp/' .. name)
      t.idle()
      t.eq(
        name .. ' clangd client',
        0,
        #vim.lsp.get_clients({ bufnr = buf, name = 'clangd', _uninitialized = true })
      )
    end
  end
)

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

t.needs('clangd')
t.check('One Mason clangd resolves the C library in a standalone source', function()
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
    return t.diagnostics(buf, { severity = vim.diagnostic.severity.ERROR })
  end)
end)

t.check('The hint toggle shows and hides C parameter names', function()
  local buf = t.open('../c-lsp/main.c')
  t.attached(buf, 'clangd')
  t.cleanup(function()
    vim.lsp.inlay_hint.enable(false)
  end)
  local function width_shown()
    return vim.iter(t.inlay_hints(buf)):any(function(hint)
      return hint:find('width') ~= nil
    end)
  end
  vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true })
  t.eq('width hint shown', true, width_shown)
  vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true })
  t.eq('width hint hidden', false, width_shown)
end)

t.check('clangd attaches to C++ but leaves unrelated files alone', function()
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

-- The key that switches between a source file and its header, which clangd
-- finds.
local root = '../c-switch/'
local source = root .. 'src/widget.c'
local header = root .. 'include/widget.h'

t.files({
  [root .. 'compile_flags.txt'] = '-Iinclude\n',
  [source] = '#include "widget.h"\nint widget(void) { return 1; }\n',
  [header] = 'int widget(void);\n',
  [root .. 'src/lone.cpp'] = 'int main() {}\n',
  [root .. 'notes.txt'] = 'notes\n',
})

local function switch()
  t.eq('buffer-local header key', 1, vim.fn.maparg('<leader>ch', 'n', false, true).buffer)
  t.keys('<leader>ch')
end

t.check(
  'The clangd key switches both ways between separate source and include directories',
  function()
    t.attached(t.open(source), 'clangd')
    for _, target in ipairs({ header, source }) do
      switch()
      t.eq('the matching file', t.path(target), function()
        return vim.api.nvim_buf_get_name(0)
      end)
      t.attached(0, 'clangd')
    end
  end
)

t.check(
  'A missing C++ counterpart leaves the source open and the key stays in clangd buffers',
  function()
    local buf = t.open(root .. 'src/lone.cpp')
    local client = t.attached(buf, 'clangd')
    local messages = t.notified()
    switch()
    t.wait('notice about the missing counterpart', function()
      return vim.list_contains(messages(), 'corresponding file cannot be determined')
    end)
    t.eq('the source stays open', buf, vim.api.nvim_get_current_buf())
    t.eq(
      'the directory contents',
      { 'lone.cpp', 'widget.c' },
      vim.fn.readdir(t.path(root .. 'src'))
    )
    vim.lsp.buf_detach_client(buf, client.id)
    t.eq('the key after detachment', 1, vim.fn.maparg('<leader>ch', 'n', false, true).buffer)
    t.open(root .. 'notes.txt')
    t.eq('the key in an unrelated buffer', '', vim.fn.maparg('<leader>ch', 'n'))
  end
)

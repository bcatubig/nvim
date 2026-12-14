local t = ...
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
  vim.api.nvim_feedkeys(' ch', 'mx', false)
end

t.check(
  'The clangd key switches both ways between separate source and include directories',
  function()
    t.need('clangd')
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
    t.need('clangd')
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

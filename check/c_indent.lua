local t = ...

local expected = [[
struct item {
    int value;
};

int lookup(struct item *p)
{
    int result = p->value +
        1;
#ifdef TRACE
    if (result) {
        trace(result);
    }
#endif
    switch (result) {
    case 1:
        goto cleanup;
    default:
        break;
    }
cleanup:
    return result;
]]
t.files({ ['c-indent/unfinished.c'] = expected:gsub('\n +', '\n') })

t.check('Native C indentation aligns cases, labels and directives before saving', function()
  local buf = t.open('c-indent/unfinished.c')
  vim.cmd('silent normal! gg=G')
  t.eq('unfinished function', vim.split(vim.trim(expected), '\n'), vim.fn.getline(1, '$'))
  t.eq('native C indentation', true, vim.bo[buf].cindent)
  t.eq('indent expression', '', vim.bo[buf].indentexpr)
end)

local sample = 'void f(void)\n{\nreturn;\n}\n'
t.files({
  ['c-indent/custom/.editorconfig'] = 'root = true\n[*.c]\nindent_style = space\nindent_size = 2\n',
  ['c-indent/custom/sample.c'] = sample,
  ['c-indent/other/sample.c'] = sample,
  ['c-indent/other/sample.cpp'] = sample,
  ['c-indent/other/notes.txt'] = 'notes\n',
})

t.check('EditorConfig overrides C indentation in its project alone', function()
  t.open('c-indent/custom/sample.c')
  vim.cmd('silent normal! gg=G')
  t.eq('project indent', '  return;', vim.fn.getline(3))

  t.open('c-indent/other/sample.c')
  vim.cmd('silent normal! gg=G')
  t.eq('default indent', '    return;', vim.fn.getline(3))
  t.eq('tab width', 4, vim.bo.tabstop)
  t.eq('soft tab width', 4, vim.bo.softtabstop)

  for _, name in ipairs({ 'sample.cpp', 'notes.txt' }) do
    t.open('c-indent/other/' .. name)
    t.eq(name .. ' case indentation', vim.go.cinoptions, vim.bo.cinoptions)
  end
end)

t.check('Switching a C header to C++ restores its case indentation', function()
  t.open('c-indent/change.h')
  vim.cmd('setlocal filetype=cpp')
  t.eq('case indentation', vim.go.cinoptions, vim.bo.cinoptions)
end)

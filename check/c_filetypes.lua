local t = ...

t.files({
  ['c-types/empty.h'] = '',
  ['c-types/api.h'] = 'int answer(void);\n',
  ['c-types/shared.h'] = [[
#ifdef __cplusplus
extern "C" {
#endif
int answer(void);
#ifdef __cplusplus
}
#endif
]],
  ['c-types/detail.h'] = 'namespace detail { int answer(); }\n',
  ['c-types/alias.h'] = 'using Id = unsigned long;\n',
  ['c-types/widget.h'] = '@interface Widget : NSObject\n@end\n',
  ['c-types/notes.md'] = '# Notes\n',
})

t.check(
  'Ambiguous headers default to C while C++ declarations and extensions select C++',
  function()
    t.parsers('c', 'cpp')
    local function expect(name, ft)
      local buf = t.open('c-types/' .. name)
      t.eq(name .. ' filetype', ft, vim.bo[buf].filetype)
    end
    for _, name in ipairs({ 'new.h', 'empty.h', 'api.h', 'shared.h', 'new.c' }) do
      expect(name, 'c')
    end
    for _, name in ipairs({ 'detail.h', 'a.hpp', 'a.hh', 'a.hxx', 'a.cpp', 'a.cc', 'a.cxx' }) do
      expect(name, 'cpp')
    end
    expect('notes.md', 'markdown')
  end
)

t.check('C++ aliases and Objective-C interfaces keep their own header editing', function()
  local alias = t.open('c-types/alias.h')
  t.eq('alias filetype', 'cpp', vim.bo[alias].filetype)
  t.eq('C analysis on an alias', 0, vim.fn.exists(':CAnalyze'))
  local widget = t.open('c-types/widget.h')
  local ft = vim.bo[widget].filetype
  t.eq('Objective-C filetype', true, ft == 'objc' or ft == 'objcpp')
  t.eq('C analysis on an interface', 0, vim.fn.exists(':CAnalyze'))
end)

for _, lang in ipairs({ 'c', 'cpp' }) do
  local name = 'c-types/answer.' .. lang
  t.files({ [name] = 'int answer(void)\n{\n    return 42;\n}\n' })
  t.check(lang .. ' functions have syntax highlighting and folds', function()
    t.parsers(lang)
    local buf = t.open(name)
    t.must_highlight(buf, lang, { 'answer', 'return' })
    t.eq('function fold', 1, function()
      return vim.fn.foldlevel(3)
    end)
  end)
end

for name, text in pairs({
  ['version.h'] = 'inline namespace v1 { int f(); }\n',
  ['state.h'] = 'enum class State{On,Off};\n',
  ['mode.h'] = 'enum struct Mode{Fast,Slow};\n',
}) do
  local path = 'c-types/' .. name
  t.files({ [path] = text })
  t.check(name .. ' keeps C++ editing and stays unchanged on save without a style', function()
    t.need('clang-format')
    local buf = t.open(path)
    t.eq('header filetype', 'cpp', vim.bo[buf].filetype)
    vim.cmd('silent write')
    t.eq('saved header', text, table.concat(vim.fn.readfile(t.path(path), 'b'), '\n'))
  end)
end

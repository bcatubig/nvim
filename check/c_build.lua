local t = ...

local rule = 'all:\n\t./program\n\t./tests\n'
local block = 'function(configure)\nif(UNIX)\nmessage("unix")\nendif()\nendfunction()\n'
t.files({
  ['c-build/Makefile'] = rule,
  ['c-build/rules.mk'] = rule,
  ['c-build/CMakeLists.txt'] = block,
  ['c-build/settings.cmake'] = block,
})

t.check('Make and CMake files highlight and fold rules and functions', function()
  t.parsers('make', 'cmake')
  for name, lang in pairs({
    Makefile = 'make',
    ['rules.mk'] = 'make',
    ['CMakeLists.txt'] = 'cmake',
    ['settings.cmake'] = 'cmake',
  }) do
    local buf = t.open('c-build/' .. name)
    t.eq(name .. ' filetype', lang, vim.bo[buf].filetype)
    t.must_highlight(buf, lang, { lang == 'make' and 'all' or 'function' })
    t.eq(name .. ' fold', 1, function()
      return vim.fn.foldlevel(1)
    end)
  end
end)

t.files({
  ['c-build/custom/.editorconfig'] = 'root = true\n[*]\nindent_style = space\nindent_size = 4\n',
  ['c-build/custom/settings.cmake'] = block,
  ['c-build/indent/CMakeLists.txt'] = block,
})

t.check('Nested CMake statements use two spaces unless EditorConfig sets the width', function()
  t.parsers('cmake')
  for name, width in pairs({ ['indent/CMakeLists.txt'] = 2, ['custom/settings.cmake'] = 4 }) do
    t.open('c-build/' .. name)
    vim.cmd('silent normal! gg=G')
    t.eq(
      name .. ' nested message',
      string.rep(' ', 2 * width) .. 'message("unix")',
      vim.fn.getline(3)
    )
    t.eq(name .. ' closing if', string.rep(' ', width) .. 'endif()', vim.fn.getline(4))
  end
end)

local record = '#!/bin/sh\necho "$0" >> "$C_BUILD_LOG"\n'
t.files({
  ['../c-build-bin/make'] = record,
  ['../c-build-bin/cmake'] = record,
  ['../c-build-bin/ctest'] = record,
  ['../c-build-bin/program'] = record,
  ['c-build/edit/Makefile'] = 'all:\n\tprogram\n',
  ['c-build/edit/CMakeLists.txt'] = 'project(example C)\n',
})

t.check('Editing build files preserves recipe tabs and runs no build, test or program', function()
  t.set(vim.env, 'C_BUILD_LOG', t.path('../c-build-log'))
  t.set(vim.env, 'PATH', t.path('../c-build-bin') .. ':' .. vim.env.PATH)
  t.open('c-build/edit/Makefile')
  vim.cmd('normal! ggoctest')
  vim.cmd('silent write')
  t.eq(
    'saved recipe lines',
    { 'all:', '\tctest', '\tprogram' },
    vim.fn.readfile(t.path('c-build/edit/Makefile'))
  )
  t.open('c-build/edit/CMakeLists.txt')
  vim.cmd('normal! oenable_testing()')
  vim.cmd('silent write')
  t.idle()
  t.eq('invocation log', 0, vim.fn.filereadable(vim.env.C_BUILD_LOG))
end)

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

-- Each invocation gets its own notification history. Stop on failure too,
-- so an unexpected error shows up immediately in the assertion.
local function outcome(command, during)
  local messages = t.notified()
  vim.cmd(command)
  if during then
    during()
  end
  local result = t.wait(command .. ' result', function()
    for _, message in ipairs(messages()) do
      if
        vim.startswith(message, command .. ': ')
        or vim.startswith(message, 'C analysis ')
        or vim.startswith(message, 'Project analysis: ')
        or vim.startswith(message, 'Install clang')
        or vim.startswith(message, 'Save and open a .c')
      then
        return message
      end
    end
  end)
  return result, messages()
end

local function expect_error(command, text)
  local result = outcome(command)
  t.eq(result, true, result:find(text, 1, true) ~= nil)
end

-- Leave Conform's once-per-filetype missing-tool notice for c_format.lua.
local function save_source()
  t.set(vim.g, 'disable_autoformat', true)
  vim.cmd('silent write')
end

t.check('CAnalyze finds a null dereference and clears quickfix after a repair', function()
  t.need('clangd')
  t.need('clang')
  local buf = t.open(root .. '/single/sample.c')
  local result, messages = outcome('CAnalyze')
  t.eq(
    'progress',
    true,
    vim.list_contains(messages, 'Analyzing ' .. vim.api.nvim_buf_get_name(buf))
  )
  t.eq('one finding', 'CAnalyze: 1 finding', result)
  local entry = vim.fn.getqflist()[1]
  t.eq('the null dereference', true, entry.text:find('core.NullDereference', 1, true) ~= nil)
  vim.cmd('silent cfirst')
  t.eq('the source', buf, vim.api.nvim_get_current_buf())
  t.eq('the failing line', 4, vim.fn.line('.'))
  vim.api.nvim_buf_set_lines(buf, 2, 3, false, { '    if (value)' })
  save_source()
  t.eq('clean run', 'CAnalyze: no findings', outcome('CAnalyze'))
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
        '-Wall',
        '-g',
        '-MD',
        '-MF',
        'build.d',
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
    t.eq('configured source', 'CAnalyze: 1 finding', outcome('CAnalyze'))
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
    while [ ! -e "$C_READY" ] && [ -e "$C_STARTED" ]; do
      sleep 0.05
    done ;;
esac
]],
})

t.check('CAnalyze distinguishes failed analysis and missing Clang from a clean run', function()
  t.need('clangd')
  t.need('clang')
  t.open(root .. '/bad.c')
  expect_error('CAnalyze', 'C analysis failed')
  t.eq('the compiler error', 'E', vim.fn.getqflist()[1].type)
  t.set(vim.env, 'PATH', t.path_without('clang'))
  expect_error('CAnalyze', 'Install clang')
end)

t.check('Only an explicit CAnalyze starts analysis and editing can continue', function()
  t.need('clangd')
  t.set(vim.env, 'PATH', t.path(root .. '/bin') .. ':' .. vim.env.PATH)
  t.set(vim.env, 'C_STARTED', t.path(root .. '/started'))
  t.set(vim.env, 'C_READY', t.path(root .. '/ready'))
  t.cleanup(function()
    vim.fn.writefile({}, vim.env.C_READY)
  end)
  t.open(root .. '/slow.c')
  vim.api.nvim_set_current_line('int answer;')
  save_source()
  t.idle()
  t.eq('analysis on save', 0, vim.fn.filereadable(vim.env.C_STARTED))
  local result = outcome('CAnalyze', function()
    t.eq('analysis on request', 1, function()
      return vim.fn.filereadable(vim.env.C_STARTED)
    end)
    vim.api.nvim_set_current_line('int changed;')
    vim.fn.writefile({}, vim.env.C_READY)
  end)
  t.eq('completed analysis', 'CAnalyze: no findings', result)
  t.eq('the later edit', 'int changed;', vim.api.nvim_get_current_line())
end)

local repo = root .. '/multi'
local function unit(dir, file, macro)
  return {
    directory = t.path(repo .. '/' .. dir),
    file = file,
    command = 'cc -Iinc -D' .. macro .. ' -c ' .. file,
  }
end

t.files({
  [repo .. '/.clangd'] = 'CompileFlags: { CompilationDatabase: selected }\n',
  [repo .. '/selected/compile_commands.json'] = vim.json.encode({
    unit('first', 'a.c', 'ALPHA'),
    unit('second', 'b.c', 'BETA'),
    unit('second', 'other.cpp', 'CPP'),
    {
      directory = t.path(repo .. '/second'),
      file = 'cpp.c',
      arguments = { 'cc', '-x', 'c++', '-c', 'cpp.c' },
    },
  }),
  [repo .. '/second/compile_commands.json'] = vim.json.encode({ unit('second', 'b.c', 'WRONG') }),
  [repo .. '/second/.clangd'] = 'CompileFlags: { CompilationDatabase: . }\n',
  [repo .. '/first/inc/condition.h'] = '#define ENABLED ALPHA\n',
  [repo .. '/second/inc/condition.h'] = '#define ENABLED BETA\n',
  [repo .. '/first/a.c'] = '#include "condition.h"\n#if ENABLED\n' .. defect .. '#endif\n',
  [repo .. '/second/b.c'] = '#include "condition.h"\n#if ENABLED\n' .. defect .. '#endif\n',
  [repo .. '/second/other.cpp'] = '#error C++ should be skipped\n',
  [repo .. '/second/cpp.c'] = '#error compiled as C++\n',
})

t.check(
  'CAnalyzeProject follows one database across nested builds and reports partial failures',
  function()
    t.need('clangd')
    t.need('clang')
    local a, b = repo .. '/first/a.c', repo .. '/second/b.c'
    t.open(a)
    t.eq('both sources', 'CAnalyzeProject: 2 findings', outcome('CAnalyzeProject'))
    vim.cmd('silent cfirst')
    t.eq('first source', t.path(a), vim.api.nvim_buf_get_name(0))
    vim.cmd('silent cnext')
    t.eq('second source', t.path(b), vim.api.nvim_buf_get_name(0))

    t.open(a)
    vim.fn.writefile({ 'int broken = ;' }, t.path(b))
    expect_error('CAnalyzeProject', 'partial results (1 error)')
    t.eq('error and finding', 2, #vim.fn.getqflist())

    vim.fn.writefile({ 'int repaired;' }, t.path(b))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'int repaired;' })
    save_source()
    t.eq('clean result', 'CAnalyzeProject: no findings', outcome('CAnalyzeProject'))
    t.eq('clean project', {}, vim.fn.getqflist())
  end
)

t.files({
  [root .. '/none/main.c'] = 'int main(void) { return 0; }\n',
  [root .. '/broken/main.c'] = 'int main(void) { return 0; }\n',
  [root .. '/broken/compile_commands.json'] = 'not JSON\n',
  [root .. '/failed/main.c'] = '#error cannot compile\n',
  [root .. '/failed/compile_commands.json'] = vim.json.encode({
    { directory = t.path(root .. '/failed'), file = 'main.c', command = 'cc -c main.c' },
  }),
})

t.check('CAnalyzeProject explains missing and invalid databases and total failure', function()
  t.need('clangd')
  t.need('clang')
  for scenario, text in pairs({
    none = 'Select compile_commands.json',
    broken = 'Check the compilation database',
    failed = 'all sources failed',
  }) do
    t.open(root .. '/' .. scenario .. '/main.c')
    expect_error('CAnalyzeProject', text)
  end
end)

local variants = root .. '/variants'
local dir = t.path(variants)
t.files({
  [variants .. '/compile_commands.json'] = vim.json.encode({
    { directory = dir, file = 'shared.c', command = 'cc -c shared.c' },
    { directory = dir, file = 'shared.c', command = 'cc -c shared.c -DSECOND' },
    { directory = dir, file = 'extra.src', command = 'cc -x "c" -c extra.src' },
  }),
  [variants .. '/shared.c'] = '#ifdef SECOND\n' .. defect .. '#endif\n',
  [variants .. '/extra.src'] = defect,
})

t.check('CAnalyzeProject checks repeated source variants and explicit C language inputs', function()
  t.need('clangd')
  t.need('clang')
  t.open(variants .. '/shared.c')
  t.eq('variants', 'CAnalyzeProject: 2 findings', outcome('CAnalyzeProject'))
  local sources = vim.tbl_map(function(item)
    return vim.fn.bufname(item.bufnr)
  end, vim.fn.getqflist())
  t.eq('both defects', { dir .. '/shared.c', dir .. '/extra.src' }, sources)
end)

local function guarded(name, flag, condition, shared)
  local dir = root .. '/' .. name
  t.files({ [dir .. '/main.c'] = '#if ' .. condition .. '\n' .. defect .. '#endif\n' })
  if shared then
    t.files({ [dir .. '/compile_flags.txt'] = flag .. '\n' })
  else
    t.files({
      [dir .. '/compile_commands.json'] = vim.json.encode({
        { directory = t.path(dir), file = 'main.c', command = 'cc ' .. flag .. ' -c main.c' },
      }),
    })
  end

  for _, command in ipairs(shared and { 'CAnalyze' } or { 'CAnalyze', 'CAnalyzeProject' }) do
    t.check(command .. ' preserves ' .. flag .. ' for guarded code', function()
      t.need('clangd')
      t.need('clang')
      t.open(dir .. '/main.c')
      t.eq('guarded defect', command .. ': 1 finding', outcome(command))
      local entry = vim.fn.getqflist()[1]
      t.eq(
        'null dereference',
        true,
        entry ~= nil and entry.text:find('core.NullDereference', 1, true) ~= nil
      )
    end)
  end
end

guarded('math', '-ffast-math', 'defined(__FAST_MATH__)')
guarded('dialect', '--std=c11', '__STDC_VERSION__ == 201112L', true)
guarded('standard', '--std c11', '__STDC_VERSION__ == 201112L')
guarded('predefined', '-undef', '!defined(__clang__)')
t.files({ [root .. '/resource/custom/include/feature.h'] = '\n' })
guarded('resource', '-resource-dir=custom', '__has_include(<feature.h>)')

for _, flag in ipairs({ '-fpack-struct=2', '-trigraphs' }) do
  local dir = root .. '/unsupported' .. flag
  t.files({
    [dir .. '/compile_flags.txt'] = flag .. '\n',
    [dir .. '/main.c'] = 'int value;\n',
  })

  t.check('CAnalyze reports unsupported semantic flag ' .. flag, function()
    t.need('clangd')
    t.need('clang')
    t.open(dir .. '/main.c')
    expect_error('CAnalyze', 'Unsupported analysis flag ' .. flag)
  end)
end

local universal = root .. '/universal'
t.files({
  [universal .. '/main.c'] = '#ifdef __x86_64__\n' .. defect .. '#endif\n',
  [universal .. '/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path(universal),
      file = 'main.c',
      command = 'clang -arch arm64 -arch "x86_64" -c main.c',
    },
  }),
})

t.check('Analysis reports incomplete coverage for a multi-architecture command', function()
  t.need('clangd')
  t.need('clang')
  t.open(universal .. '/main.c')
  for _, command in ipairs({ 'CAnalyzeProject', 'CAnalyze' }) do
    expect_error(command, 'multiple -arch')
  end
end)

local response = root .. '/response'
t.files({
  [response .. '/main.c'] = '#ifdef FEATURE\n' .. defect .. '#endif\n',
  [response .. '/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path(response),
      file = 'main.c',
      arguments = { 'clang', '@compiler flags.rsp', '-c', 'main.c' },
    },
  }),
})

t.check('Analysis requires response files relative to the compilation directory', function()
  t.need('clangd')
  t.need('clang')
  t.open(response .. '/main.c')
  for _, command in ipairs({ 'CAnalyzeProject', 'CAnalyze' }) do
    expect_error(command, 'compiler flags.rsp')
  end
  vim.fn.writefile({ '-DFEATURE' }, t.path(response .. '/compiler flags.rsp'))
  t.eq('restored build flags', 'CAnalyzeProject: 1 finding', outcome('CAnalyzeProject'))
end)

local generated = root .. '/generated'
local build = t.path(generated)
t.files({
  [generated .. '/main.c'] = 'int value;\n',
  [generated .. '/compile_commands.json'] = vim.json.encode({
    { directory = build, file = 'main.c', command = 'cc -c main.c' },
    { directory = build, file = 'missing.cpp', command = 'c++ -c missing.cpp' },
    { directory = build, file = 'missing.c', arguments = { 'cc', '-xc++', '-c', 'missing.c' } },
    { directory = build, file = 'forced.cpp', command = "cc -x 'c' -c forced.cpp" },
  }),
})

t.check('Only missing C inputs count as project failures in a mixed build', function()
  t.need('clangd')
  t.need('clang')
  t.open(generated .. '/main.c')
  local result = outcome('CAnalyzeProject')
  t.eq(result, true, result:find('partial results (1 error)', 1, true) ~= nil)
  t.eq('missing source compiled as C', true, result:find('forced.cpp', 1, true) ~= nil)
  vim.fn.writefile({ 'int generated;' }, t.path(generated .. '/forced.cpp'))
  t.eq('C++ sources still absent', 'CAnalyzeProject: no findings', outcome('CAnalyzeProject'))
end)

local selected = root .. '/selected'
t.files({
  [selected .. '/.clangd'] = [[
If: { PathMatch: 'src/.*', PathExclude: 'src/examples/.*' }
CompileFlags: { CompilationDatabase: out/debug }
]],
  [selected .. '/src/main.c'] = '#ifdef FEATURE\n' .. defect .. '#endif\n',
  [selected .. '/src/examples/demo.c'] = defect,
  [selected .. '/demo.c'] = defect,
  [selected .. '/src/standalone/.clangd'] = 'CompileFlags: { CompilationDatabase: None }\n',
  [selected .. '/src/standalone/demo.c'] = defect,
  [selected .. '/unconditional/.clangd'] = 'CompileFlags: { CompilationDatabase: missingbuild }\n',
  [selected .. '/unconditional/main.c'] = 'int answer;\n',
})

t.check('Both analysis commands report a missing explicit database', function()
  t.need('clangd')
  t.need('clang')
  t.parsers('yaml')
  t.open(selected .. '/unconditional/main.c')
  for _, command in ipairs({ 'CAnalyze', 'CAnalyzeProject' }) do
    expect_error(command, 'missingbuild')
  end
end)

t.check('CAnalyze distinguishes a missing selected build from standalone sources', function()
  t.need('clangd')
  t.need('clang')
  t.parsers('yaml')
  t.open(selected .. '/src/main.c')
  expect_error('CAnalyze', 'out/debug')
  for _, name in ipairs({ 'src/examples/demo.c', 'demo.c', 'src/standalone/demo.c' }) do
    t.open(selected .. '/' .. name)
    t.eq(name, 'CAnalyze: 1 finding', outcome('CAnalyze'))
  end
end)

local borrowed = root .. '/borrowed flags'
t.files({
  [borrowed .. '/new.c'] = '#ifdef FEATURE\n' .. defect .. '#endif\n',
  [borrowed .. '/other file.c'] = 'int example;\n',
  [borrowed .. '/compile_commands.json'] = vim.json.encode({
    {
      directory = t.path(borrowed),
      file = 'other file.c',
      arguments = { 'cc', '@flags.rsp', '-c', 'other file.c' },
    },
  }),
})

t.check('CAnalyze validates the command inferred for a new source', function()
  t.need('clangd')
  t.need('clang')
  t.open(borrowed .. '/new.c')
  expect_error('CAnalyze', 'Missing response file')
  vim.fn.writefile({ '-DFEATURE' }, t.path(borrowed .. '/flags.rsp'))
  t.eq('restored inferred flags', 'CAnalyze: 1 finding', outcome('CAnalyze'))
end)

local mixed = root .. '/mixed'
t.files({
  [mixed .. '/main.c'] = defect,
  [mixed .. '/thing.cpp'] = '#ifdef FEATURE\n' .. defect .. '#endif\n',
  [mixed .. '/compile_commands.json'] = vim.json.encode({
    { directory = t.path(mixed), file = 'main.c', command = 'cc -c main.c' },
    { directory = t.path(mixed), file = 'thing.cpp', command = 'cc @flags.rsp -c thing.cpp' },
  }),
})

t.check('A missing response file can change the language of a project source', function()
  t.need('clangd')
  t.need('clang')
  t.open(mixed .. '/main.c')
  local result = outcome('CAnalyzeProject')
  t.eq(result, true, result:find('partial results (1 error)', 1, true) ~= nil)
  t.eq(result, true, result:find('Missing response file', 1, true) ~= nil)
  t.eq('completed source', 1, #vim.fn.getqflist())
  vim.fn.writefile({ '-x c -DFEATURE' }, t.path(mixed .. '/flags.rsp'))
  t.eq('both C inputs', 'CAnalyzeProject: 2 findings', outcome('CAnalyzeProject'))
end)

for name, flags in pairs({
  joined = '-isysroot/ -DFEATURE -Iinc -isystemsys -iquotequoted',
  separate = '-isysroot / -D FEATURE -I inc -isystem sys -iquote quoted',
}) do
  local dir = root .. '/' .. name
  t.files({
    [dir .. '/inc/first.h'] = '\n',
    [dir .. '/sys/second.h'] = '\n',
    [dir .. '/quoted/third.h'] = '\n',
  })
  guarded(
    name,
    flags,
    'FEATURE && __has_include(<first.h>) && __has_include(<second.h>) && __has_include("third.h")'
  )
end

local stalled = root .. '/stalled'
t.files({
  [stalled .. '/first.c'] = 'int value;\n',
  [stalled .. '/second.c'] = defect,
  [stalled .. '/compile_commands.json'] = vim.json.encode({
    { directory = t.path(stalled), file = 'first.c', command = 'cc -c first.c' },
    { directory = t.path(stalled), file = 'second.c', command = 'cc -c second.c' },
  }),
  [stalled .. '/bin/clangd'] = [[#!/bin/sh
case "$*" in
  *first.c*--compile-commands-dir=*)
    for arg do
      case "$arg" in --compile-commands-dir=*) echo "${arg#*=}" > "$C_TEMP_DIR" ;; esac
    done
    trap '' TERM
    exec sleep 60 ;;
esac
exec "$C_REAL_CLANGD" "$@"
]],
  [stalled .. '/bin/clang'] = [[#!/bin/sh
case "$*" in
  *--analyze*first.c*) trap '' TERM; exec sleep 60 ;;
esac
exec "$C_REAL_CLANG" "$@"
]],
})

t.check(
  'A stalled tool releases analysis, removes temporary files and keeps other results',
  function()
    t.need('clangd')
    t.need('clang')
    t.open(stalled .. '/first.c')
    local path = vim.env.PATH
    t.set(vim.env, 'C_REAL_CLANGD', vim.fn.exepath('clangd'))
    t.set(vim.env, 'C_REAL_CLANG', vim.fn.exepath('clang'))
    t.set(vim.env, 'C_TEMP_DIR', t.path(stalled .. '/temp-dir'))
    t.set(vim.env, 'PATH', t.path(stalled .. '/bin') .. ':' .. path)
    t.set(vim.g, 'c_analysis_timeout_ms', 3000)
    local result = outcome('CAnalyzeProject')
    t.eq(result, true, result:find('partial results (1 error)', 1, true) ~= nil)
    t.eq(result, true, result:find('clangd timed out', 1, true) ~= nil)
    t.eq(
      'temporary database removed',
      0,
      vim.fn.isdirectory(vim.fn.readfile(vim.env.C_TEMP_DIR)[1])
    )
    t.eq('remaining source', 1, #vim.fn.getqflist())
    expect_error('CAnalyze', 'clang timed out')
    vim.env.PATH = path
    t.eq('next analysis', 'CAnalyze: no findings', outcome('CAnalyze'))
  end
)

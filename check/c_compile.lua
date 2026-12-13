local t = ...

-- Each build chooses a different directory containing the same header name.
-- A matching define makes the declaration visible and identifies the build.
local function database(root, variant)
  return vim.json.encode({
    {
      directory = t.path(root .. '/src'),
      file = 'main.c',
      arguments = { 'cc', '-std=c23', '-I../' .. variant, '-D' .. variant, '-c', 'main.c' },
    },
  })
end

local function project(root)
  t.files({
    [root .. '/src/main.c'] = [[
#include "board.h"
int main(void)
{
    return board_id;
}
#ifdef debug
#error selected_debug
#elif defined(release)
#error selected_release
#endif
]],
  })
  for _, variant in ipairs({ 'debug', 'release' }) do
    local header = [[
#ifdef %s
enum { board_id = 1 };
#endif
]]
    t.files({ [root .. '/' .. variant .. '/board.h'] = header:format(variant) })
  end
end

local selected, conventional, ancestor, shared =
  '../c-selected', '../c-build', '../c-db', '../c-shared'
for _, root in ipairs({ selected, conventional, ancestor, shared }) do
  project(root)
end
t.files({
  [selected .. '/.clangd'] = 'CompileFlags:\n  CompilationDatabase: debug\n',
  [selected .. '/build/compile_commands.json'] = database(selected, 'release'),
  [selected .. '/debug/compile_commands.json'] = database(selected, 'debug'),
  [conventional .. '/build/compile_commands.json'] = database(conventional, 'release'),
  [ancestor .. '/compile_commands.json'] = database(ancestor, 'debug'),
  [shared .. '/compile_flags.txt'] = '-Irelease\n-Drelease\n',
  ['../c-unconfigured/main.c'] = 'int main(void) { return 0; }\n',
})

local function inspect(source)
  local result = vim.system({ 'clangd', '--check=' .. t.path(source) }, { text = true }):wait(30000)
  return result.stderr
end

local function check_board(root, variant)
  local source = root .. '/src/main.c'
  local buf = t.open(source)
  t.attached(buf, 'clangd')
  local log = inspect(source)
  t.eq('the inspected macro', true, log:find('-D' .. variant, 1, true) ~= nil)
  t.wait('the expected board diagnostic', function()
    for _, item in ipairs(vim.diagnostic.get(buf)) do
      if item.message:lower():find('selected_' .. variant) then
        return true
      end
    end
  end)
  vim.api.nvim_win_set_cursor(0, { 4, 12 })
  vim.api.nvim_feedkeys('gd', 'mx', false)
  t.eq('the selected declaration', t.path(root .. '/' .. variant .. '/board.h'), function()
    return vim.api.nvim_buf_get_name(0)
  end)
end

t.check('The selected compilation database wins over build/ and stays local', function()
  t.need('clangd')
  check_board(selected, 'debug')
  check_board(conventional, 'release')
  check_board(selected, 'debug')
end)

t.check(
  'clangd uses ancestor databases and shared flags and identifies standalone files',
  function()
    t.need('clangd')
    check_board(ancestor, 'debug')
    check_board(shared, 'release')
    local log = inspect('../c-unconfigured/main.c')
    t.eq('standalone compilation', true, log:find('Generic fallback command') ~= nil)
  end
)

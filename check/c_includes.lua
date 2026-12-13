local t = ...

local source = [[
#include "front.h"
#include "unused.h"

int main(void)
{
    return front() + detail();
}
]]
t.files({
  ['../c-includes/detail.h'] = '#pragma once\nint detail(void);\n',
  ['../c-includes/front.h'] = '#pragma once\n#include "detail.h"\nint front(void);\n',
  ['../c-includes/unused.h'] = '#pragma once\nint unused(void);\n',
  ['../c-includes/main.c'] = source,
})

local function finding(buf, code)
  for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
    if diagnostic.code == code then
      return diagnostic
    end
  end
end

local function apply(buf, code, fix)
  local d = t.wait(code, function()
    return finding(buf, code)
  end)
  vim.api.nvim_win_set_cursor(0, { d.lnum + 1, d.col })
  vim.api.nvim_feedkeys(vim.keycode('<leader>ca'), 'mx', false)
  t.cleanup(function()
    if vim.bo.filetype == 'TelescopePrompt' then
      vim.api.nvim_feedkeys(vim.keycode('<Esc><Esc>'), 'mx', false)
    end
  end)
  t.wait(code .. ' code actions', function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local results = vim.api.nvim_win_get_buf(win)
      if vim.bo[results].filetype == 'TelescopeResults' then
        local rows = vim.api.nvim_buf_get_lines(results, 0, -1, false)
        for _, row in ipairs(rows) do
          if vim.startswith(row, '> ') and row:find(fix, 1, true) then
            return true
          end
        end
      end
    end
  end)
  vim.api.nvim_feedkeys(vim.keycode('<CR>'), 'mx', false)
  t.eq('cleared ' .. code, nil, function()
    return finding(buf, code)
  end)
end

t.check('C include warnings offer explicit fixes and leave headers alone on save', function()
  t.need('clangd')
  t.need('clang-format')
  local buf = t.open('../c-includes/main.c')
  t.attached(buf, 'clangd')
  t.wait('unused header', function()
    return finding(buf, 'unused-includes')
  end)
  vim.cmd('silent write')
  t.eq(
    'headers on disk',
    source,
    table.concat(vim.fn.readfile(t.path('../c-includes/main.c'), 'b'), '\n')
  )
  apply(buf, 'unused-includes', 'remove #include')
  t.eq('one header left', '', vim.fn.getline(2))
  apply(buf, 'missing-includes', 'detail.h')
  t.eq('direct dependencies', { '#include "detail.h"', '#include "front.h"' }, vim.fn.getline(1, 2))
end)

local parsed = '#warning include_check\n'
t.files({
  ['../c-includes/intentional/public.h'] = [[
#pragma once
#include "../detail.h" // IWYU pragma: export
]],
  ['../c-includes/intentional/main.c'] = parsed .. [[
#include "public.h"
#include "../unused.h" // IWYU pragma: keep
int main(void) { return detail(); }
]],
  ['../c-includes/disabled/.clangd'] = [[
Diagnostics:
  MissingIncludes: None
  UnusedIncludes: None
]],
  ['../c-includes/disabled/main.c'] = parsed .. source:gsub('#include "', '#include "../'),
  ['../c-includes/main.cpp'] = parsed .. source,
})

t.check('clangd respects exported and kept headers, project include policies and C++', function()
  t.need('clangd')
  for _, name in ipairs({ 'disabled/main.c', 'intentional/main.c', 'main.cpp' }) do
    local buf = t.open('../c-includes/' .. name)
    t.attached(buf, 'clangd')
    t.wait(name .. ' parsed', function()
      for _, item in ipairs(vim.diagnostic.get(buf)) do
        if item.message:lower():find('include_check') then
          return true
        end
      end
    end)
    t.eq(name .. ' missing includes', nil, finding(buf, 'missing-includes'))
    if name ~= 'main.cpp' then
      t.eq(name .. ' unused includes', nil, finding(buf, 'unused-includes'))
    end
  end
end)

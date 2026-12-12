local t = ...

local untidy = 'answer   =  [1,2]'
local tidied = 'answer = [1, 2]'

t.files({
  ['python/ruff.toml'] = 'line-length = 88\n',
  ['python/tidy.py'] = 'answer = 42\n',
  ['python/undefined.py'] = 'print(answer)\n',
  ['python/untidy.py'] = untidy .. '\n',
  ['python/unsaved.py'] = untidy .. '\n',
})

-- Opens a Python file and waits until ruff offers to format it. ruff says
-- that it formats a moment after it has attached, and a file that is saved
-- before that is saved as it is.
local function open_to_format(path)
  local buf = t.open(path)
  local ruff = t.attached(buf, 'ruff')
  t.wait('ruff to offer formatting', function()
    return ruff:supports_method('textDocument/formatting', buf)
  end)
  return buf
end

t.check('A Python file gets ruff', function()
  t.need('ruff')
  t.attached(t.open('python/tidy.py'), 'ruff')
end)

t.check('A Python file shows what ruff finds in it', function()
  t.need('ruff')
  local buf = t.open('python/undefined.py')
  local found = t.wait('ruff to find the undefined name', function()
    return vim.iter(vim.diagnostic.get(buf)):find(function(diagnostic)
      return diagnostic.source == 'Ruff' and diagnostic.code == 'F821'
    end)
  end)
  t.eq('the line of what ruff found', 1, found.lnum + 1)
end)

t.check('Saving an unformatted Python file formats it', function()
  t.need('ruff')
  local buf = open_to_format('python/untidy.py')
  vim.cmd('silent write')

  t.eq('the text of the buffer', { tidied }, function()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end)
  t.eq('the text of the file', { tidied }, vim.fn.readfile(t.path('python/untidy.py')))
end)

t.check('The format key formats a Python buffer and leaves its file alone', function()
  t.need('ruff')
  local buf = open_to_format('python/unsaved.py')
  vim.api.nvim_feedkeys(vim.keycode('<leader>cf'), 'mx', false)

  t.eq('the text of the buffer', { tidied }, function()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end)
  t.eq('the text of the file', { untidy }, vim.fn.readfile(t.path('python/unsaved.py')))
end)

-- A second project, beside the first one, that has a ruff of its own in its
-- virtual environment. This one stands in for it: it notes beside itself
-- what it was started with, and hands over to the ruff on PATH.
t.files({
  ['../python-own-ruff/ruff.toml'] = 'line-length = 88\n',
  ['../python-own-ruff/tidy.py'] = 'answer = 42\n',
  ['../python-own-ruff/.venv/bin/ruff'] = '#!/bin/sh\necho "$@" >> "$0.started"\nexec ruff "$@"\n',
})

t.check('A project with a ruff of its own in .venv gets that one', function()
  t.need('ruff')
  t.attached(t.open('../python-own-ruff/tidy.py'), 'ruff')
  local started = t.path('../python-own-ruff/.venv/bin/ruff.started')
  t.eq("what the project's own ruff was started with", { 'server' }, function()
    return vim.fn.filereadable(started) == 1 and vim.fn.readfile(started) or nil
  end)
end)

-- A third project, opened where ruff is missing. ruff stays turned on in a
-- Neovim that is running when Mason's copy is removed.
t.files({
  ['../python-no-ruff/ruff.toml'] = 'line-length = 88\n',
  ['../python-no-ruff/tidy.py'] = 'answer = 42\n',
})

t.check('Without ruff a Python file opens without a message', function()
  local said = t.notified()
  t.set(vim.env, 'PATH', t.path_without('ruff'))
  t.open('../python-no-ruff/tidy.py')
  -- A server is started a moment after its file is opened, and a message is
  -- shown a moment after it is made.
  t.idle()
  t.idle()
  t.eq('the notifications since the file was opened', {}, said())
end)

-- Saving sorts the imports of a file before it formats the file.

-- The text of a file that has these lines.
local function text(lines)
  return table.concat(lines, '\n') .. '\n'
end

-- Saves the current buffer. Fails unless the buffer and its file then both
-- have these lines.
local function save_gives(lines)
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd('silent write')
  t.eq('the text of the buffer', lines, function()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end)
  t.eq('the text of the file', lines, vim.fn.readfile(vim.api.nvim_buf_get_name(buf)))
end

-- The codes of what ruff reports in a buffer, in order.
local function reported(buf)
  local codes = {}
  for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
    if diagnostic.source == 'Ruff' then
      codes[#codes + 1] = diagnostic.code
    end
  end
  table.sort(codes)
  return codes
end

-- Imports that are out of order, above a line that is not formatted.
local unsorted = { 'import sys', 'import os', '', 'print(os.name,sys.argv)' }
local sorted = { 'import os', 'import sys', '', 'print(os.name, sys.argv)' }

t.files({
  ['python/unsorted.py'] = text(unsorted),
  ['python/detached.py'] = text(unsorted),
  -- A script, which is a Python file by its first line and not by its name.
  ['python/script'] = '#!/usr/bin/env python3\n' .. text(unsorted),
})

t.check('Saving a Python file sorts its imports and formats it', function()
  t.need('ruff')
  open_to_format('python/unsorted.py')
  save_gives(sorted)
end)

t.check('Saving a Python script with no .py in its name sorts its imports too', function()
  t.need('ruff')
  open_to_format('python/script')
  save_gives({ '#!/usr/bin/env python3', unpack(sorted) })
end)

t.check('Saving a Python file that ruff is not attached to saves it as it is', function()
  t.need('ruff')
  local buf = t.open('python/detached.py')
  vim.lsp.buf_detach_client(buf, t.attached(buf, 'ruff').id)
  save_gives(unsorted)
end)

-- A fourth project. Its ruff settings name the rules to go by, and the rule
-- about the order of imports (`I001`) is not one of them. The file has an
-- import that is not used (`F401`), so that ruff has something to report.
local with_unused = { 'import sys', 'import os', 'import json', '', 'print(os.name,sys.argv)' }
local sorted_with_unused =
  { 'import json', 'import os', 'import sys', '', 'print(os.name, sys.argv)' }

t.files({
  ['../python-few-rules/ruff.toml'] = '[lint]\nselect = ["F"]\n',
  ['../python-few-rules/unsorted.py'] = text(with_unused),
})

t.check('Saving sorts the imports where the rules of a project leave their order out', function()
  t.need('ruff')
  local buf = open_to_format('../python-few-rules/unsorted.py')
  t.wait('ruff to report on the file', function()
    return #reported(buf) > 0
  end)
  t.eq('what ruff reports', { 'F401' }, reported(buf))
  save_gives(sorted_with_unused)
end)

-- Two things that ruff offers to fix: an import that is not used (`F401`),
-- which it would remove, and an f-string with nothing to fill in (`F541`),
-- which it would make a plain string.
local fixable = { 'import sys', 'import os', 'import json', '', 'print(f"name",os.name,sys.argv)' }
local unfixed =
  { 'import json', 'import os', 'import sys', '', 'print(f"name", os.name, sys.argv)' }

t.files({
  ['python/fixable.py'] = text(fixable),
})

t.check('Saving a Python file makes none of the fixes that ruff offers', function()
  t.need('ruff')
  local buf = open_to_format('python/fixable.py')
  t.wait('ruff to report the unused import and the f-string', function()
    local codes = reported(buf)
    return vim.list_contains(codes, 'F401') and vim.list_contains(codes, 'F541')
  end)
  save_gives(unfixed)
end)

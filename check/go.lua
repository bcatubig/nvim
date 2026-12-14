local t = ...

t.files({
  ['go/go.mod'] = 'module example.test/check\n\ngo 1.21\n',
  ['go/main.go'] = 'package main\n\nfunc main() {}\n',
  -- The message of the error starts with a capital letter, which staticcheck
  -- objects to (ST1005) and gopls by itself does not. The package has no
  -- comment, which staticcheck objects to (ST1000) only where it is asked to.
  ['go/lint/lint.go'] = [[
package lint

import "errors"

func Fail() error {
	return errors.New("Something went wrong")
}
]],
  ['go/hints/hints.go'] = [[
package hints

func area(width, height int) int {
	return width * height
}

var total = area(3, 4)
]],
})

-- Skips a check where gopls is not installed. Mason builds it with `go`, and
-- the server is started only after asking `go` where its module cache is.
local function need_gopls()
  t.need('gopls')
  t.need('go')
end

-- The text of the inlay hints that are shown in a buffer. Neovim adds them to
-- the lines it draws, so the screen is drawn first.
local function hints_shown(buf)
  vim.cmd.redraw()
  local shown = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do
      if chunk[2] == 'LspInlayHint' then
        shown[#shown + 1] = chunk[1]
      end
    end
  end
  return shown
end

-- Types the key that turns inlay hints on and off, and returns what Neovim
-- says in answer.
local function press_hint_key()
  return vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true }).output
end

t.check('A Go file gets the Go language server', function()
  need_gopls()
  t.attached(t.open('go/main.go'), 'gopls')
end)

t.check('A Go file is checked by more of staticcheck than gopls runs by itself', function()
  need_gopls()
  local buf = t.open('go/lint/lint.go')
  t.eq('the lines that ST1005 is reported on', { 6 }, function()
    return vim
      .iter(vim.diagnostic.get(buf))
      :filter(function(diagnostic)
        -- gopls names the check as the source of what it reports.
        return diagnostic.source == 'ST1005'
      end)
      :map(function(diagnostic)
        return diagnostic.lnum + 1
      end)
      :totable()
  end)
end)

t.check('A Go file is not checked by what staticcheck itself leaves off', function()
  need_gopls()
  local buf = t.open('go/lint/lint.go')
  -- ST1005 shows that the checks have run.
  t.eq('the checks that report on the file', { 'ST1005' }, function()
    return vim.tbl_map(function(diagnostic)
      return diagnostic.source
    end, vim.diagnostic.get(buf))
  end)
end)

t.check('The inlay hint key shows hints in a Go file', function()
  need_gopls()
  local buf = t.open('go/hints/hints.go')
  t.attached(buf, 'gopls')
  t.cleanup(function()
    vim.lsp.inlay_hint.enable(false)
  end)
  t.eq('the hints before the key is typed', {}, hints_shown(buf))

  t.eq('what the key says', '  inlayhint', press_hint_key())
  -- The type of `total`, and the names of the two parameters of `area` where
  -- it is called.
  t.eq('the hints after the key is typed', { 'int', 'width:', 'height:' }, function()
    return hints_shown(buf)
  end)

  t.eq('what the key says the second time', 'noinlayhint', press_hint_key())
  t.eq('the hints after the key is typed again', {}, function()
    return hints_shown(buf)
  end)
end)

-- Saving sorts the imports of a file before it formats the file. gopls, which
-- formats a Go file, leaves an import that is missing out: only sorting the
-- imports adds it.
local missing_import = { 'package imports', '', 'func Name() string {', '\treturn os.Args[0]', '}' }
local with_import = {
  'package imports',
  '',
  'import "os"',
  '',
  'func Name() string {',
  '\treturn os.Args[0]',
  '}',
}

t.files({ ['go/imports/imports.go'] = table.concat(missing_import, '\n') .. '\n' })

t.check('Saving a Go file adds the import that it is missing', function()
  need_gopls()
  local buf = t.open('go/imports/imports.go')
  t.attached(buf, 'gopls')
  -- gopls has no import to add until it has read the package.
  t.wait_message(buf, 'undefined: os')
  vim.cmd('silent write')
  t.eq('the text of the buffer', with_import, function()
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end)
  t.eq('the text of the file', with_import, vim.fn.readfile(t.path('go/imports/imports.go')))
end)

-- A module of its own, beside the project: the check saves its file.
local test_file = '../go-edit/example_test.go'

t.files({
  ['../go-edit/go.mod'] = 'module example.test/edit\n\ngo 1.21\n',
  [test_file] = [[
package example

import "testing"

func TestExample(t *testing.T) {}
]],
})

t.check('Saving a Go test formats it and keeps its highlighting and analysis', function()
  need_gopls()
  t.parsers('go')
  local buf = t.open(test_file)
  t.attached(buf, 'gopls')
  t.must_highlight(buf, 'go', { 'func', 'TestExample' })

  vim.api.nvim_buf_set_lines(buf, 4, -1, false, {
    'func TestExample(t *testing.T){',
    't.Log(unknown)',
    '}',
  })
  vim.cmd('silent write')
  t.eq('formatted call', '\tt.Log(unknown)', vim.fn.readfile(t.path(test_file))[6])
  t.wait('a diagnostic for the undefined name', function()
    return vim.iter(vim.diagnostic.get(buf)):any(function(item)
      return item.lnum == 5 and item.message:find('unknown', 1, true)
    end)
  end)
end)

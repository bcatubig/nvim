local t = ...
local file = '../go-edit/example_test.go'

t.files({
  ['../go-edit/go.mod'] = 'module example.test/edit\n\ngo 1.21\n',
  [file] = [[
package example

import "testing"

func TestExample(t *testing.T) {}
]],
  ['../go-edit-bin/go'] = [[#!/bin/sh
echo "$1" >> "$0.calls"
if [ "$1" = test ]; then exit 1; fi
exec "$REAL_GO" "$@"
]],
})

t.check('Editing a Go test keeps analysis and formatting without running tests', function()
  t.need('go')
  t.need('gopls')
  t.parsers('go')
  local bin = t.path('../go-edit-bin')
  t.set(vim.env, 'REAL_GO', vim.fn.exepath('go'))
  t.set(vim.env, 'PATH', bin .. ':' .. vim.env.PATH)
  local buf = t.open(file)
  local client = t.attached(buf, 'gopls')
  t.must_highlight(buf, 'go', { 'func', 'TestExample' })
  for _, key in ipairs({ 'tt', 'tp', 'td', 'to' }) do
    t.eq('test key ' .. key, {}, vim.fn.maparg('<leader>' .. key, 'n', false, true))
  end
  t.eq('Neotest command', 0, vim.fn.exists(':Neotest'))
  t.eq('code actions', true, client:supports_method('textDocument/codeAction', buf))
  local response = assert(client:request_sync('textDocument/codeLens', {
    textDocument = vim.lsp.util.make_text_document_params(buf),
  }, 30000, buf))
  t.eq('code lens error', nil, response.err)
  t.eq('lenses over TestExample', {}, response.result or {})

  vim.api.nvim_buf_set_lines(buf, 4, -1, false, {
    'func TestExample(t *testing.T){',
    't.Log(unknown)',
    '}',
  })
  vim.cmd('silent write')
  t.eq('formatted call', '\tt.Log(unknown)', vim.fn.readfile(t.path(file))[6])
  t.wait('a diagnostic for the undefined name', function()
    return vim.iter(vim.diagnostic.get(buf)):any(function(item)
      return item.lnum == 5 and item.message:find('unknown', 1, true)
    end)
  end)
  local calls = vim.fn.readfile(bin .. '/go.calls')
  t.eq('go test invoked', false, vim.list_contains(calls, 'test'))
end)

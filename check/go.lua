local t = ...

t.files({
  ['go/go.mod'] = 'module example.test/check\n\ngo 1.21\n',
  ['go/main.go'] = 'package main\n\nfunc main() {}\n',
})

t.check('A Go file gets the Go language server', function()
  t.need('gopls')
  -- The server is started only after asking `go` where its module cache is.
  t.need('go')
  t.attached(t.open('go/main.go'), 'gopls')
end)

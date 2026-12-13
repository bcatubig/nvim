local t = ...

t.check('The editor starts without the optional quiz', function()
  t.eq('whether there is a :Quiz command', 0, vim.fn.exists(':Quiz'))
end)

local function check_editing_keys()
  for _, command in ipairs(vim.fn.getcompletion('Dap', 'command')) do
    t.eq('debugger command ' .. command, false, vim.startswith(command, 'Dap'))
  end
  t.eq('breakpoint sign', {}, vim.fn.sign_getdefined('DapBreakpoint'))
  for _, mode in ipairs({ 'n', 'x' }) do
    for _, key in ipairs({ 'd', 'db', 'dB', 'dc', 'dl', 'dn', 'di', 'do', 'dh', 'de', 'du', 'dq' }) do
      t.eq(
        'debugger key ' .. key .. ' in ' .. mode,
        {},
        vim.fn.maparg('<leader>' .. key, mode, false, true)
      )
    end
    t.eq(
      'code actions in ' .. mode,
      'Code action',
      vim.fn.maparg('<leader>ca', mode, false, true).desc
    )
  end
end

t.check('The editor starts with code actions and no debugger controls', check_editing_keys)

for _, case in ipairs({
  { 'go/main.go', 'gopls', 'gopls' },
  { 'python/tidy.py', 'ruff', 'ruff' },
  { 'web/index.html', 'html', 'vscode-html-language-server' },
  { 'web/script.ts', 'tsc', 'tsc' },
}) do
  local file, server, program = unpack(case)
  t.check(file .. ' keeps code actions without debugger controls after attachment', function()
    t.need(program)
    if server == 'gopls' then
      t.need('go')
    end
    t.attached(t.open(file), server)
    check_editing_keys()
  end)
end

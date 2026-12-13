-- Run before the other checks open their files and start language servers.
local t = ...

t.check('The editor starts without the optional quiz', function()
  t.eq('whether there is a :Quiz command', 0, vim.fn.exists(':Quiz'))
end)

local function check_editing_keys(client)
  for _, prefix in ipairs({ 'Dap', 'Neotest', 'Terraform', 'WebPreview' }) do
    t.eq(prefix .. ' commands', 0, vim.fn.exists(':' .. prefix))
  end
  for _, clue in ipairs(MiniClue.config.clues) do
    if type(clue) == 'table' and clue.keys then
      t.eq('retired group ' .. clue.keys, nil, vim.keycode(clue.keys):match('^ [dtw]$'))
    end
  end
  -- nvim-lspconfig enables reference counts in Terraform buffers.
  if client and client.name == 'terraformls' then
    local response = assert(client:request_sync('textDocument/codeLens', {
      textDocument = vim.lsp.util.make_text_document_params(0),
    }, 30000, 0))
    t.eq('code lens error', nil, response.err)
    for _, lens in ipairs(response.result or {}) do
      t.eq('navigation lens', 'client.showReferences', lens.command.command)
    end
  else
    t.eq('code lenses', false, vim.lsp.codelens.is_enabled({ bufnr = 0 }))
  end
  t.eq('rename', 'Rename symbol', vim.fn.maparg('<leader>cr', 'n', false, true).desc)
  t.eq('breakpoint sign', {}, vim.fn.sign_getdefined('DapBreakpoint'))
  for _, mode in ipairs({ 'n', 'x' }) do
    for key in ('d db dB dc dl dn di do dh de du dq tt tp td to rr wp ws cl'):gmatch('%S+') do
      t.eq(
        'retired key ' .. key .. ' in ' .. mode,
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

t.check('The editor starts with editing keys and no project execution controls', check_editing_keys)

for _, case in ipairs({
  { 'tf-nav/main.tf', 'terraformls', 'terraform-ls' },
  { 'go/main.go', 'gopls', 'gopls' },
  { 'python/tidy.py', 'ruff', 'ruff' },
  { 'web/index.html', 'html', 'vscode-html-language-server' },
  { 'web/script.ts', 'tsc', 'tsc' },
}) do
  local file, server, program = unpack(case)
  t.check(file .. ' keeps editing keys without execution controls after attachment', function()
    t.need(program)
    if server == 'gopls' then
      t.need('go')
    end
    check_editing_keys(t.attached(t.open(file), server))
  end)
end

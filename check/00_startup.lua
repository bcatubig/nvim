-- Run before the other checks open their files and start language servers.
local t = ...

t.check('The editor starts without the optional quiz', function()
  t.eq('whether there is a :Quiz command', 0, vim.fn.exists(':Quiz'))
end)

local function check_editing_keys(client)
  for _, prefix in ipairs({ 'Dap', 'Neotest', 'Terraform', 'WebPreview' }) do
    t.eq(prefix .. ' commands', 0, vim.fn.exists(':' .. prefix))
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

t.files({ ['../standalone/startup.c'] = 'int main(void) { return 0; }\n' })

for _, case in ipairs({
  { '../standalone/startup.c', 'clangd', 'clangd' },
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

-- The prefix waits for another key. Read the hints while it waits, then
-- dismiss them even when the expected window never appeared.
local function hints(prefix, retained)
  local api = vim.api
  local lines
  t.idle()
  vim.schedule(function()
    vim.wait(5000, function()
      for _, win in ipairs(api.nvim_list_wins()) do
        if api.nvim_win_get_config(win).relative ~= '' then
          local text = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, -1, false)
          if table.concat(text, '\n'):find(retained, 1, true) then
            lines = text
            return true
          end
        end
      end
    end, 50)
    api.nvim_input('<Esc>')
  end)
  api.nvim_feedkeys(vim.keycode(prefix), 'mx!', false)
  return assert(lines, 'missing hints for ' .. retained)
end

t.check('Key hints show Git and formatting without the retired groups', function()
  t.open('tf-nav/main.tf')
  for _, line in ipairs(hints('<leader>', '+Git')) do
    t.eq('retired leader hint', nil, line:match('^%s*[dtw]%s'))
  end
  -- The conflict keys are named in every buffer, with a conflict or without.
  hints('<leader>g', '+Conflict')
  for _, line in ipairs(hints('\\', 'Toggle format on save')) do
    t.eq('Terraform toggle aliases', nil, line:match('^%s*u%s'))
  end
end)

-- Autocmds
local group = vim.api.nvim_create_augroup('config', { clear = true })

vim.api.nvim_create_autocmd('FileType', {
  group = group,
  desc = 'Turn on TS for ft that has a parser',
  callback = function(ev)
    local lang = vim.treesitter.language.get_lang(ev.match)
    if not lang or not vim.treesitter.language.add(lang) then
      return
    end

    vim.treesitter.start(ev.buf, lang)

    if vim.treesitter.query.get(lang, 'folds') then
      vim.wo[0][0].foldmethod = 'expr'
      vim.wo[0][0].foldexpr = 'v:lua.vim.treesitter.foldexpr()'
    end

    -- Experimental: indentation
    if ev.match ~= 'c' and vim.treesitter.query.get(lang, 'indents') then
      vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

vim.api.nvim_create_autocmd('LspAttach', {
  group = group,
  desc = 'Map the symbol lists in a buffer that has a language server',
  callback = function(ev)
    -- Only for a server that has symbols to list. The snippet server, which
    -- attaches to every buffer, has none.
    local server = assert(vim.lsp.get_client_by_id(ev.data.client_id))
    local map = vim.keymap.set
    if server:supports_method('textDocument/documentSymbol', ev.buf) then
      map(
        'n',
        'gO',
        '<Cmd>Telescope lsp_document_symbols<CR>',
        { buffer = ev.buf, desc = 'Symbols in buffer' }
      )
    end
    if server:supports_method('workspace/symbol', ev.buf) then
      -- The language server searches as you type.
      map(
        'n',
        'gW',
        '<Cmd>Telescope lsp_dynamic_workspace_symbols<CR>',
        { buffer = ev.buf, desc = 'Symbols in workspace' }
      )
    end
  end,
})

vim.api.nvim_create_autocmd({ 'LspAttach', 'LspDetach' }, {
  group = group,
  desc = 'Switch between source and header while clangd is attached',
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not client or client.name ~= 'clangd' then
      return
    end
    local key = '<leader>ch'
    local command = '<Cmd>LspClangdSwitchSourceHeader<CR>'
    if ev.event == 'LspDetach' then
      vim.api.nvim_buf_call(ev.buf, function()
        local mapping = vim.fn.maparg(key, 'n', false, true)
        if mapping.buffer == 1 and mapping.rhs == command then
          vim.keymap.del('n', key, { buffer = ev.buf })
        end
      end)
    elseif vim.bo[ev.buf].filetype == 'c' or vim.bo[ev.buf].filetype == 'cpp' then
      vim.keymap.set('n', key, command, {
        buffer = ev.buf,
        desc = 'Switch source and header',
      })
    end
  end,
})

-- Saving a file sorts its imports here, and then formats it: conform does
-- that, and is set up in plugins.lua after these, so that it runs after them.
-- `\f` turns both off: see keymaps.lua.

vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  pattern = '*.go',
  desc = 'Organize Go imports before saving',
  callback = function(ev)
    local client = vim.lsp.get_clients({ bufnr = ev.buf, name = 'gopls' })[1]
    if not client or vim.g.disable_autoformat then
      return
    end

    local params = vim.lsp.util.make_range_params(0, client.offset_encoding)
    params.context = { only = { 'source.organizeImports' }, diagnostics = {} }

    local resp = client:request_sync('textDocument/codeAction', params, 2000, ev.buf)
    for _, action in ipairs(resp and resp.result or {}) do
      if action.edit then
        vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
      end
    end
  end,
})

-- No file pattern: ruff is attached to every Python file, and a script with
-- no `.py` in its name is one.
vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  desc = 'Organize Python imports before saving',
  callback = function(ev)
    local client = vim.lsp.get_clients({ bufnr = ev.buf, name = 'ruff' })[1]
    if not client or vim.g.disable_autoformat then
      return
    end

    local params = vim.lsp.util.make_range_params(0, client.offset_encoding)
    params.context = { only = { 'source.organizeImports' }, diagnostics = {} }

    local resp = client:request_sync('textDocument/codeAction', params, 2000, ev.buf)
    for _, action in ipairs(resp and resp.result or {}) do
      -- ruff leaves the edit out of the action, to be asked for separately.
      if not action.edit then
        local resolved = client:request_sync('codeAction/resolve', action, 2000, ev.buf)
        action = resolved and resolved.result or action
      end
      if action.edit then
        vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
      end
    end
  end,
})

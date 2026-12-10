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
    if vim.treesitter.query.get(lang, 'indents') then
      vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  pattern = '*.go',
  desc = 'Organize Go imports before saving',
  callback = function(ev)
    local client = vim.lsp.get_clients({ bufnr = ev.buf, name = 'gopls' })[1]
    if not client then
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

vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  desc = 'Format with LSP before saving',
  callback = function(ev)
    local clients = vim.lsp.get_clients({ bufnr = ev.buf, method = 'textDocument/formatting' })
    if #clients > 0 then
      vim.lsp.buf.format({ bufnr = ev.buf, timeout_ms = 2000 })
    end
  end,
})

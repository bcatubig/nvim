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
    if ev.match ~= 'c' and #vim.treesitter.query.get_files(lang, 'indents') > 0 then
      vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

vim.api.nvim_create_autocmd('LspAttach', {
  group = group,
  desc = 'Map the key that needs the language server of a buffer',
  callback = function(ev)
    -- The workspace symbol list, only for a server that has symbols to list.
    -- The snippet server, which attaches to every buffer, has none.
    local server = assert(vim.lsp.get_client_by_id(ev.data.client_id))
    if server:supports_method('workspace/symbol', ev.buf) then
      -- The language server searches as you type.
      vim.keymap.set(
        'n',
        'gW',
        '<Cmd>Telescope lsp_dynamic_workspace_symbols<CR>',
        { buffer = ev.buf, desc = 'Symbols in workspace' }
      )
    end
  end,
})

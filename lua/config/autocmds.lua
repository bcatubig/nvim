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
  desc = 'Map the keys that need the language server of a buffer',
  callback = function(ev)
    -- The symbol lists, only for a server that has symbols to list. The
    -- snippet server, which attaches to every buffer, has none.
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
    local ft = vim.bo[ev.buf].filetype
    if server.name == 'clangd' and (ft == 'c' or ft == 'cpp') then
      map('n', '<leader>ch', '<Cmd>LspClangdSwitchSourceHeader<CR>', {
        buffer = ev.buf,
        desc = 'Switch source and header',
      })
    end
  end,
})

-- Saving a file sorts its imports here, and then formats it: conform does
-- that, and is set up in plugins.lua after these, so that it runs after them.
-- `\f` turns both off: see keymaps.lua.

-- Sorts the imports of the buffer that is being saved, if the language server
-- `name` is attached to it.
---@param ev vim.api.keyset.create_autocmd.callback_args
---@param name string
local function organize_imports(ev, name)
  local client = vim.lsp.get_clients({ bufnr = ev.buf, name = name })[1]
  if not client or vim.g.disable_autoformat then
    return
  end

  -- The action is for the whole file, so the range is an empty one at its top.
  local top = { line = 0, character = 0 }
  local params = {
    textDocument = vim.lsp.util.make_text_document_params(ev.buf),
    range = { start = top, ['end'] = top },
    context = { only = { 'source.organizeImports' }, diagnostics = {} },
  }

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
end

vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  pattern = '*.go',
  desc = 'Organize Go imports before saving',
  callback = function(ev)
    organize_imports(ev, 'gopls')
  end,
})

-- No file pattern: ruff is attached to every Python file, and a script with
-- no `.py` in its name is one.
vim.api.nvim_create_autocmd('BufWritePre', {
  group = group,
  desc = 'Organize Python imports before saving',
  callback = function(ev)
    organize_imports(ev, 'ruff')
  end,
})

vim.api.nvim_create_autocmd('BufWritePost', {
  group = group,
  -- The names that `yamllint .` checks unless the project says otherwise.
  -- Neovim calls more files YAML than that: `.clang-format`, `yarn.lock`.
  pattern = { '*.yaml', '*.yml', '.yamllint' },
  desc = "Check saved YAML against the project's yamllint rules",
  callback = function(ev)
    local bo = vim.bo[ev.buf]
    -- `:w other.yml` writes another file and leaves the buffer's own as it was.
    local own = ev.match == vim.api.nvim_buf_get_name(ev.buf)
    -- Workflows and actions are linted as other YAML is. Ansible files have
    -- a linter of their own.
    local actions = require('config.github_actions').filetypes
    local yaml = bo.filetype == 'yaml' or vim.list_contains(actions, bo.filetype)
    if own and bo.buftype == '' and yaml then
      require('config.yamllint').saved(ev.buf)
    end
  end,
})

-- No file pattern: what a workflow or an action is, is its filetype, which
-- lua/config/github_actions.lua has decided again by now for the saved text.
vim.api.nvim_create_autocmd('BufWritePost', {
  group = group,
  desc = 'Check the workflows of the repository of a saved workflow or action',
  callback = function(ev)
    local actions = require('config.github_actions')
    -- `:w other.yml` writes another file and leaves the buffer's own as it was.
    local own = ev.match == vim.api.nvim_buf_get_name(ev.buf)
    -- The repository is looked for last: that is a walk up the folders of
    -- the file, which the save of another kind of file is not to cost.
    local root = own
      and vim.list_contains(actions.filetypes, vim.bo[ev.buf].filetype)
      and actions.root(ev.buf)
    if root then
      require('config.actionlint').saved(root)
    end
  end,
})

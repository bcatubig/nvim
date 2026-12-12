local M = {}
local api = vim.api
local tools = require('config.web.tools')
local emmet = {
  html = true,
  css = true,
  scss = true,
  less = true,
  javascriptreact = true,
  typescriptreact = true,
}
local templates = {
  html = 'html',
  htm = 'html',
  css = 'css',
  js = 'javascript',
  cjs = 'javascript',
  mjs = 'javascript',
  ts = 'typescript',
  jsx = 'javascriptreact',
  tsx = 'typescriptreact',
}

function M.template_type(file)
  return templates[file:match('%.([^./]+)%.[^./]+$')]
end

local scripts =
  { javascript = true, typescript = true, javascriptreact = true, typescriptreact = true }

function M.tailwind_root(path)
  local file = type(path) == 'number' and api.nvim_buf_get_name(path) or path
  local dir = vim.fn.isdirectory(file) == 1 and file or vim.fs.dirname(file)
  while dir and dir ~= vim.fs.dirname(dir) do
    for _, ext in ipairs({ 'js', 'ts', 'cjs', 'mjs', 'cts', 'mts' }) do
      if vim.uv.fs_stat(dir .. '/tailwind.config.' .. ext) then
        return dir
      end
    end
    local manifest = dir .. '/package.json'
    if vim.fn.filereadable(manifest) == 1 then
      local ok, pkg = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(manifest), '\n'))
      end)
      if
        ok
        and type(pkg) == 'table'
        and (
          vim.tbl_get(pkg, 'dependencies', 'tailwindcss')
          or vim.tbl_get(pkg, 'devDependencies', 'tailwindcss')
        )
      then
        return dir
      end
    end
    if vim.uv.fs_stat(dir .. '/.git') then
      break
    end
    dir = vim.fs.dirname(dir)
  end
end

local group = api.nvim_create_augroup('config.web', { clear = true })

function M.setup()
  tools.install()
  local edit = require('config.web.edit')
  local preview = require('config.web.preview')
  preview.setup(group)

  api.nvim_create_autocmd('FileType', {
    group = group,
    pattern = {
      'html',
      'css',
      'scss',
      'less',
      'javascript',
      'javascriptreact',
      'typescript',
      'typescriptreact',
      'jinja',
    },
    callback = function(ev)
      local ft, buf = ev.match, ev.buf
      local template = ft == 'jinja'
      if template then
        ft = M.template_type(ev.file)
        if not ft then
          return
        end
      end
      vim.bo[buf].expandtab = true
      vim.bo[buf].shiftwidth = 2
      vim.bo[buf].softtabstop = 2
      if emmet[ft] then
        vim.keymap.set(
          'i',
          '<C-g>e',
          edit.expand,
          { buffer = buf, desc = 'Expand Emmet abbreviation' }
        )
      end
      if ft ~= 'less' then
        vim.b[buf].miniai_config = { custom_textobjects = { x = edit.block } }
      end
      if template then
        return
      end
      if scripts[ft] then
        vim.keymap.set(
          'n',
          '<leader>rr',
          require('config.web.run').run,
          { buffer = buf, desc = 'Run current script' }
        )
      end
      vim.keymap.set(
        'n',
        '<leader>wp',
        '<Cmd>WebPreview<CR>',
        { buffer = buf, desc = 'Preview website' }
      )
      vim.keymap.set(
        'n',
        '<leader>ws',
        '<Cmd>WebPreviewStop<CR>',
        { buffer = buf, desc = 'Stop web preview' }
      )
    end,
  })

  api.nvim_create_autocmd('LspAttach', {
    group = group,
    callback = function(ev)
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if
        client and (client.name == 'html' or client.name == 'cssls' or client.name == 'tailwindcss')
      then
        vim.lsp.document_color.enable(
          true,
          { bufnr = ev.buf, client_id = client.id },
          { style = '■ ' }
        )
      end
    end,
  })
end

return M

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
  local ending = file:match('%.([^./]+)%.[^./]+$')
  return templates[ending], ending
end

local group = api.nvim_create_augroup('config.web', { clear = true })

function M.setup()
  tools.install()
  local edit = require('config.web.edit')

  api.nvim_create_autocmd('FileType', {
    group = group,
    pattern = {
      'html',
      'css',
      'scss',
      'less',
      'jinja',
      'javascript',
      'typescript',
      'javascriptreact',
      'typescriptreact',
    },
    callback = function(ev)
      local ft, buf = ev.match, ev.buf
      if ft == 'jinja' then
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

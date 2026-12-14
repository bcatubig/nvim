local M = {}
local api = vim.api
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
      if ft ~= 'less' then
        vim.b[buf].miniai_config = { custom_textobjects = { x = edit.block } }
      end
    end,
  })

  -- Show a color as a swatch beside it, not as a background.
  vim.lsp.document_color.enable(true, nil, { style = '■ ' })
end

return M

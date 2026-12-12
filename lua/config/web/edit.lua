local api = vim.api
local M = {}

-- Look at the character just typed. In particular, use CSS inside a style
-- element and don't expand markup inside a script or a Jinja expression.
local function syntax(row, col)
  local ft = vim.bo.filetype
  if ft == 'jinja' then
    ft = require('config.web').template_type(api.nvim_buf_get_name(0))
  end
  if ft == 'less' then
    return 'less'
  end
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then
    return
  end
  parser:parse({ row, row + 1 })
  local lang = parser:language_for_range({ row, col - 1, row, col }):lang()
  if lang == 'css' or lang == 'scss' or lang == 'html' then
    return lang
  end
  if lang == 'tsx' or (lang == 'javascript' and ft == 'javascriptreact') then
    return 'jsx'
  end
end

function M.expand()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  if col == 0 then
    return
  end
  local language = syntax(row - 1, col)
  if not language then
    return
  end
  local cmd = require('config.web.tools').helper('emmet')
  if not cmd then
    return
  end
  local input = {
    syntax = language,
    line = api.nvim_get_current_line():sub(1, col),
    indent = vim.bo.expandtab and string.rep(' ', vim.fn.shiftwidth()) or '\t',
  }
  local result = vim.system(cmd, { stdin = vim.json.encode(input), text = true }):wait(1500)
  if result.code ~= 0 then
    vim.notify('Emmet expansion failed: ' .. result.stderr, vim.log.levels.WARN)
    return
  end
  if result.stdout == '' then
    return
  end
  local snippet = vim.json.decode(result.stdout)
  require('mini.snippets').default_insert({
    body = snippet.body,
    region = { from = { line = row, col = snippet.start + 1 }, to = { line = row, col = col } },
  })
end

-- ix / ax select the content or the whole of the enclosing element or
-- brace-delimited block, using the innermost language at the cursor.
local blocks = {
  element = true,
  script_element = true,
  style_element = true,
  jsx_element = true,
  statement_block = true,
  block = true,
  object = true,
}

function M.block(kind)
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then
    return
  end
  local row = vim.fn.line('.') - 1
  parser:parse({ row, row + 1 })
  local node = vim.treesitter.get_node({ ignore_injections = false })
  while node and not blocks[node:type()] do
    node = node:parent()
  end
  if not node or node:child_count() < 2 then
    return
  end
  local r1, c1, r2, c2 = node:range()
  if kind == 'i' then
    r1, c1 = node:child(0):end_()
    r2, c2 = node:child(node:child_count() - 1):start()
  end
  local region = { from = { line = r1 + 1, col = c1 + 1 } }
  if r1 ~= r2 or c1 ~= c2 then
    region.to = c2 == 0 and { line = r2, col = vim.fn.col({ r2, '$' }) }
      or { line = r2 + 1, col = c2 }
  end
  return region
end

return M

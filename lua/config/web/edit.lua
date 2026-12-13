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
local elements = {
  element = true,
  script_element = true,
  style_element = true,
  jsx_element = true,
}

-- The HTML parser can include text after a void tag in the same element.
local void = {}
for name in ('area base br col embed hr img input link meta param source track wbr'):gmatch('%S+') do
  void[name] = true
end

local function is_void_tag(node)
  if node:type() ~= 'start_tag' then
    return false
  end
  local name = node:named_child(0)
  return name and void[vim.treesitter.get_node_text(name, 0):lower()]
end

local function block_range(node, kind)
  while node do
    local tag = node:type()
    if tag == 'jsx_self_closing_element' or tag == 'self_closing_tag' or is_void_tag(node) then
      if kind == 'a' then
        return node:range()
      end
      return
    end

    local first = node:child(0)
    local last = first and node:child(node:child_count() - 1)
    -- Match the delimiters, including in TypeScript types and destructuring.
    local braces = first and first:type() == '{' and last:type() == '}'
    if braces or (elements[tag] and first and not is_void_tag(first)) then
      if kind == 'a' then
        return node:range()
      end
      local row, col = first:end_()
      if braces or last:type() == 'end_tag' or last:type() == 'jsx_closing_element' then
        return row, col, last:start()
      end
      -- HTML permits omitted end tags, for example in a list of li elements.
      return row, col, node:end_()
    end
    node = node:parent()
  end
end

function M.block(kind)
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then
    return
  end
  local row = vim.fn.line('.') - 1
  parser:parse({ row, row + 1 })
  local node = vim.treesitter.get_node({ ignore_injections = false })
  local r1, c1, r2, c2 = block_range(node, kind)
  if not r1 then
    return
  end
  local region = { from = { line = r1 + 1, col = c1 + 1 } }
  if r1 ~= r2 or c1 ~= c2 then
    region.to = c2 == 0 and { line = r2, col = vim.fn.col({ r2, '$' }) }
      or { line = r2 + 1, col = c2 }
  end
  return region
end

return M

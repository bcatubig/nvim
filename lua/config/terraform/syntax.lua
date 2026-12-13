local M = {}
local project = require('config.terraform.project')
local text = vim.treesitter.get_node_text

local function clean(value)
  return (value:gsub('^"(.-)"$', '%1'))
end

-- Traverse the body itself. A search through descendants would also find
-- attributes of nested blocks, and patterned text searches match heredocs.
local function hcl(body, src)
  local blocks, attrs = {}, {}
  if body then
    for node in body:iter_children() do
      local tag = node:type()
      if tag == 'block' then
        local labels, inner = {}, nil
        for child in node:iter_children() do
          if child:type() == 'identifier' or child:type() == 'string_lit' then
            table.insert(labels, clean(text(child, src)))
          elseif child:type() == 'body' then
            inner = child
          end
        end
        local children, attributes = hcl(inner, src)
        table.insert(blocks, {
          kind = table.remove(labels, 1),
          labels = labels,
          range = { node:range() },
          children = children,
          attrs = attributes,
        })
      elseif tag == 'attribute' then
        for child in node:iter_children() do
          if child:type() == 'expression' then
            local name = text(node:named_child(0), src)
            attrs[name] =
              { value = clean(text(child, src)), range = { node:range() }, node = child }
          end
        end
      end
    end
  end
  return blocks, attrs
end

local labels = {
  resource = 2,
  data = 2,
  variable = 1,
  output = 1,
  module = 1,
  run = 1,
  provider = 1,
  mock_provider = 1,
  locals = 0,
  terraform = 0,
}

local function json(root, src)
  local blocks = {}
  local function walk(node, visit)
    if node:type() == 'array' then
      for child in node:iter_children() do
        if child:named() then
          walk(child, visit)
        end
      end
    else
      for child in node:iter_children() do
        if child:type() == 'pair' then
          visit(clean(text(child:field('key')[1], src)), child:field('value')[1], child)
        end
      end
    end
  end
  local function block(kind, names, node, pair)
    if #names < labels[kind] then
      walk(node, function(name, value, entry)
        block(kind, vim.list_extend(vim.list_slice(names), { name }), value, entry)
      end)
    else
      local attrs = {}
      walk(node, function(name, value, entry)
        attrs[name] = { value = clean(text(value, src)), range = { entry:range() }, node = value }
      end)
      table.insert(
        blocks,
        { kind = kind, labels = names, range = { pair:range() }, attrs = attrs, children = {} }
      )
    end
  end
  walk(root, function(kind, value, pair)
    if labels[kind] then
      block(kind, {}, value, pair)
    end
  end)
  return blocks
end

function M.parse(path, disk)
  local src = project.read(path, disk)
  if not src then
    return {}, false
  end
  local lang = path:match('%.json$') and 'json' or 'hcl'
  local parser = vim.treesitter.get_string_parser(src, lang, { error = false })
  if not parser then
    return {}, false
  end
  local tree = parser:parse()[1]:root()
  local blocks = {}
  for node in tree:iter_children() do
    if node:type() == 'body' then
      blocks = hcl(node, src)
    end
    if node:type() == 'object' then
      blocks = json(node, src)
    end
  end
  return blocks, not tree:has_error(), src
end
return M

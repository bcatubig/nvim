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
  local blocks, valid = {}, true
  local function walk(node, visit)
    if node:type() == 'array' then
      for child in node:iter_children() do
        if child:named() then
          walk(child, visit)
        end
      end
    elseif node:type() == 'object' then
      local seen = {}
      for child in node:iter_children() do
        if child:type() == 'pair' then
          local ok, name = pcall(vim.json.decode, text(child:field('key')[1], src))
          if not ok then
            valid = false
          else
            -- Keep every block for navigation, but flag ambiguous objects
            -- so they cannot authorize a test or a Registry request.
            if seen[name] then
              valid = false
            end
            seen[name] = true
            visit(name, child:field('value')[1], child)
          end
        end
      end
    else
      valid = false
    end
  end
  local function body(kind, node, pair, names)
    local attrs, children = {}, {}
    if kind == 'run' and node:type() ~= 'object' then
      valid = false
    end
    walk(node, function(name, value, entry)
      if kind == 'terraform' and name == 'required_providers' then
        table.insert(children, body(name, value, entry, {}))
      else
        if attrs[name] then
          valid = false
        end
        attrs[name] = { value = clean(text(value, src)), range = { entry:range() }, node = value }
      end
    end)
    return {
      kind = kind,
      labels = names,
      range = { pair:range() },
      attrs = attrs,
      children = children,
    }
  end
  local function block(kind, names, node, pair)
    if #names < labels[kind] then
      walk(node, function(name, value, entry)
        block(kind, vim.list_extend(vim.list_slice(names), { name }), value, entry)
      end)
    else
      table.insert(blocks, body(kind, node, pair, names))
    end
  end
  walk(root, function(kind, value, pair)
    if labels[kind] then
      block(kind, {}, value, pair)
    end
  end)
  return blocks, valid
end

-- HCL expressions wrap the provider object. JSON stores the object directly.
-- Only accept a single literal source in that object.
function M.provider_source(attr, src)
  local node = attr.node
  while node and node:type() ~= 'object' do
    node = node:named_child(0)
  end
  if not node then
    return
  end
  local source
  for child in node:iter_children() do
    local json = child:type() == 'pair'
    if json or child:type() == 'object_elem' then
      local key = text(child:field('key')[1], src)
      if key == 'source' or key == '"source"' then
        local value = child:field(json and 'value' or 'val')[1]
        if source or not value then
          return
        end
        source = text(value, src):match('^"(.-)"$')
        if not source then
          return
        end
      end
    end
  end
  return source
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
  if lang == 'json' then
    local root = tree:named_child(0)
    if not root or root:type() ~= 'object' or tree:named_child_count() ~= 1 then
      return {}, false, src
    end
    local blocks, valid = json(root, src)
    return blocks, valid and not tree:has_error(), src
  end
  for node in tree:iter_children() do
    if node:type() == 'body' then
      return hcl(node, src), not tree:has_error(), src
    end
  end
  return {}, not tree:has_error(), src
end
return M

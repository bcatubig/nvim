local M = {}

local function ancestor(node, tag, top)
  local found
  while node do
    if node:type() == tag then
      found = node
      if not top then
        break
      end
    end
    node = node:parent()
  end
  return found
end

local function object(tag, top)
  return function(kind)
    local parser = vim.treesitter.get_parser(0, nil, { error = false })
    if not parser then
      return
    end
    parser:parse()
    local node = ancestor(vim.treesitter.get_node(), tag, top)
    if not node then
      return
    end
    local r1, c1, r2, c2 = node:range()
    if kind == 'i' then
      if tag == 'attribute' then
        for child in node:iter_children() do
          if child:type() == 'expression' then
            r1, c1, r2, c2 = child:range()
          end
        end
      else
        for child in node:iter_children() do
          if child:type() == 'block_start' then
            r1, c1 = child:end_()
          end
          if child:type() == 'block_end' then
            r2, c2 = child:start()
          end
        end
      end
    end
    local region = { from = { line = r1 + 1, col = c1 + 1 } }
    if r1 ~= r2 or c1 ~= c2 then
      region.to = c2 == 0 and { line = r2, col = vim.fn.col({ r2, '$' }) }
        or { line = r2 + 1, col = c2 }
    end
    return region
  end
end

function M.setup(buf)
  vim.b[buf].miniai_config = {
    custom_textobjects = {
      x = object('block'),
      R = object('block', true),
      A = object('attribute'),
    },
  }
end
return M

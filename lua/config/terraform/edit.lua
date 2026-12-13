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

local function jump(forward, top)
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then
    return
  end
  local blocks = {}
  local function collect(node)
    if node:type() == 'block' then
      local row, col = node:start()
      blocks[#blocks + 1] = { row + 1, col }
      if top then
        return
      end
    end
    for child in node:iter_children() do
      if child:type() == 'block' or child:type() == 'body' then
        collect(child)
      end
    end
  end
  collect(parser:parse()[1]:root())
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local count = vim.v.count1
  for i = 1, #blocks do
    local pos = blocks[forward and i or #blocks - i + 1]
    if
      (pos[1] ~= row or pos[2] ~= col)
      and forward == (pos[1] > row or pos[1] == row and pos[2] > col)
    then
      count = count - 1
      if count == 0 then
        vim.cmd("normal! m'")
        vim.api.nvim_win_set_cursor(0, pos)
        return
      end
    end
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
  for _, prefix in ipairs({ '[', ']' }) do
    for _, suffix in ipairs({ 'x', 'X' }) do
      local desc = (prefix == ']' and 'Next' or 'Previous')
        .. (suffix == 'X' and ' top-level' or '')
        .. ' Terraform block'
      vim.keymap.set({ 'n', 'x', 'o' }, prefix .. suffix, function()
        jump(prefix == ']', suffix == 'X')
      end, { buffer = buf, desc = desc })
    end
  end
end
return M

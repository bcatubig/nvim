-- Read the keys, database selection and path conditions of each YAML fragment.
local M = {}

local function scalar(node, text)
  local value = vim.treesitter.get_node_text(node, text)
  if value:sub(1, 1) == '"' then
    return vim.json.decode(value)
  end
  return (value:gsub("^'(.*)'$", '%1'):gsub("''", "'"))
end

local function fragment(doc, text, dir)
  local fields = {}
  local function visit(node, paths)
    local kind = node:type()
    if paths and kind:match('_scalar$') then
      local pattern = scalar(node, text)
      if dir then
        -- Project paths are relative. User config paths are absolute.
        local base = dir:gsub('([%.%+%*%?%[%]%(%)%$%^%{%}%|\\])', '\\%1')
        pattern = base .. '/(' .. pattern:gsub('^%^', '') .. ')'
      end
      table.insert(paths, pattern)
      return
    end
    local key = node:field('key')[1]
    if key then
      local name = scalar(key, text)
      fields[name] = true
      if name == 'CompilationDatabase' then
        fields[name] = scalar(node:field('value')[1], text)
      end
      if name == 'PathMatch' or name == 'PathExclude' then
        fields[name] = {}
        visit(node:field('value')[1], fields[name])
        return
      end
    end
    for child in node:iter_children() do
      if child:named() then
        visit(child, paths)
      end
    end
  end
  visit(doc)
  return fields
end

function M.read(rules, lines, dir)
  if #lines == 0 then
    return
  end
  local text = table.concat(lines, '\n')
  local parsed = {}
  local ok = pcall(function()
    local parser = vim.treesitter.get_string_parser(text, 'yaml')
    local stream = parser:parse()[1]:root()
    assert(not stream:has_error())
    for node in stream:iter_children() do
      if node:type() == 'document' then
        table.insert(parsed, fragment(node, text, dir))
      end
    end
  end)
  if ok then
    vim.list_extend(rules, parsed)
    return
  end
  -- Before the parser is ready, treat explicit policies as unconditional.
  -- Only parsed fragments can supply lists of path patterns.
  local keys = {}
  for key in text:gmatch('(%w+)[\'"]?%s*:') do
    if key ~= 'PathMatch' and key ~= 'PathExclude' then
      keys[key] = true
    end
  end
  table.insert(rules, keys)
end

-- Invert the paths covered by project rules. For "match vendor except
-- vendor/local", supply defaults outside vendor and inside vendor/local.
function M.add(lines, rules, key, value)
  local skip, exception = {}, nil
  for _, rule in ipairs(rules) do
    if rule[key] then
      if rule.PathExclude and not exception then
        exception = rule
      elseif rule.PathMatch then
        vim.list_extend(skip, rule.PathMatch)
      else
        -- Unconditional policy, or overlapping exceptions we can't
        -- represent as one clangd condition. Leave the project in control.
        return
      end
    end
  end

  local function add(match, exclusions)
    local config = key == 'CompileFlags' and { CompileFlags = value }
      or { Diagnostics = { [key] = value } }
    config.If = { PathMatch = match, PathExclude = #exclusions > 0 and exclusions or nil }
    table.insert(lines, '---')
    table.insert(lines, vim.json.encode(config))
  end
  if exception then
    -- PathMatch is occupied. Exclude paths that do not end in ".c".
    add(exception.PathExclude, vim.list_extend({ [[.*([^.]c|[^c])]] }, skip))
    if not exception.PathMatch then
      return
    end
    vim.list_extend(skip, exception.PathMatch)
  end
  add([[.*\.c]], skip)
end

return M

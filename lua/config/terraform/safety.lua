local project = require('config.terraform.project')
local syntax = require('config.terraform.syntax')
local M = {}

-- An unaliased mock replaces the default provider of that name. Keep the
-- proof deliberately narrow: module calls, aliases, remapping, provisioners,
-- unknown block types and JSON applies all require confirmation.
local function mocked(root, mocks)
  if not next(mocks) then
    return false
  end
  local seen = false
  for _, path in ipairs(project.files(root, 'module', true)) do
    if path:match('%.json$') then
      return false
    end
    local blocks, valid = syntax.parse(path, true)
    if not valid then
      return false
    end
    for _, block in ipairs(blocks) do
      local kind = block.kind
      if kind == 'resource' or kind == 'data' then
        local provider = block.attrs.provider
        local name = provider and provider.value or (block.labels[1] or ''):match('^[^_]+')
        if name == 'terraform' or not mocks[name] then
          return false
        end
        for _, nested in ipairs(block.children) do
          if nested.kind == 'provisioner' or nested.kind == 'lifecycle' then
            return false
          end
        end
        seen = true
      elseif not vim.list_contains({ 'terraform', 'variable', 'locals', 'output' }, kind) then
        return false
      end
    end
  end
  return seen
end

local function safe_file(root, path)
  local blocks, valid, src = syntax.parse(path, true)
  if not valid then
    return false
  end
  -- Use the same run blocks as discovery. Decoding a JSON object into a
  -- table would silently drop all but the last occurrence of a repeated key.
  local json = path:match('%.json$')
  if json and src:find('\\', 1, true) then
    return false
  end
  local mocks, all_mocked, runs = {}, true, 0
  for _, block in ipairs(blocks) do
    if block.kind == 'mock_provider' and not block.attrs.alias and block.labels[1] then
      mocks[block.labels[1]] = true
    elseif block.kind == 'provider' then
      all_mocked = false
    end
  end
  for _, block in ipairs(blocks) do
    if block.kind == 'run' then
      runs = runs + 1
      local command = block.attrs.command
      if not command or command.value ~= 'plan' then
        if json or not all_mocked or block.attrs.providers then
          return false
        end
        for _, nested in ipairs(block.children) do
          if nested.kind == 'module' then
            return false
          end
        end
        if not mocked(root, mocks) then
          return false
        end
      end
    end
  end
  return runs > 0
end

function M.safe(root, files)
  if #files == 0 or vim.env.TF_CLI_ARGS or vim.env.TF_CLI_ARGS_test then
    return false
  end
  for _, path in ipairs(files) do
    if not safe_file(root, path) then
      return false
    end
  end
  return true
end
return M

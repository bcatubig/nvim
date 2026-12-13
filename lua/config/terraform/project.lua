local M = {}
local api = vim.api

-- Classify by name, not filetype. Terraform shares HCL with Packer and
-- Terragrunt, and several of its formats also have a JSON representation.
function M.kind(path)
  local file = vim.fs.basename(path)
  -- Terraform loads source and test files by suffix even when a name
  -- contains .tfstate. or .tfplan. earlier in the filename.
  if file == '.terraform.lock.hcl' then
    return 'lock'
  end
  if file == '.tflint.hcl' then
    return 'lint'
  end
  if file:match('%.tfbackend$') then
    return 'backend'
  end
  if file:match('%.tftpl$') then
    return 'template'
  end
  if file:match('%.tfmock%.hcl$') or file:match('%.tfmock%.json$') then
    return 'mock'
  end
  if file:match('%.tftest%.hcl$') or file:match('%.tftest%.json$') then
    return 'test'
  end
  if file:match('%.tfvars$') or file:match('%.tfvars%.json$') then
    return 'vars'
  end
  if file:match('%.tf$') or file:match('%.tf%.json$') then
    return 'module'
  end
  if file:match('%.tfstate$') or file:match('%.tfstate%.') or file:match('%.tfstate~$') then
    return 'state'
  end
  if file:match('%.tfplan$') or file:match('%.tfplan%.') or file == 'tfplan' then
    return 'plan'
  end
  -- A .plan file can just be plain text. Terraform's binary plan is a ZIP
  -- archive, unlike an unrelated itinerary or a project task list.
  if file:match('%.plan$') then
    local handle = io.open(path, 'rb')
    if handle then
      local header = handle:read(4)
      handle:close()
      if header == 'PK\003\004' then
        return 'plan'
      end
    end
  end
end

function M.cache(path)
  return path:find('/.terraform/', 1, true) ~= nil
end

function M.downloaded(buf)
  local path = api.nvim_buf_get_name(buf)
  return M.cache(path) and M.kind(path) ~= nil
end

function M.root(path)
  local dir = vim.fs.dirname(path)
  local kind = M.kind(path)
  if (kind == 'test' or kind == 'mock') and vim.fs.basename(dir) == 'tests' then
    return vim.fs.dirname(dir)
  end
  return dir
end

function M.config(root, name)
  local repo = vim.fs.root(root, '.git') or root
  local dir = root
  while dir do
    local file = dir .. '/' .. name
    if vim.fn.filereadable(file) == 1 then
      return file
    end
    if dir == repo then
      break
    end
    dir = vim.fs.dirname(dir)
  end
end

return M

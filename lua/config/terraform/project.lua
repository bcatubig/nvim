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

function M.root(path)
  local dir = vim.fs.dirname(path)
  local kind = M.kind(path)
  if (kind == 'test' or kind == 'mock') and vim.fs.basename(dir) == 'tests' then
    return vim.fs.dirname(dir)
  end
  return dir
end

function M.repo(root)
  return vim.fs.root(root, '.git') or root
end

function M.config(root, name)
  local repo = M.repo(root)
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

function M.modified(root)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local path = api.nvim_buf_get_name(buf)
    if vim.bo[buf].modified and M.kind(path) and M.root(path) == root then
      return path
    end
  end
end

function M.read(path, disk)
  if not disk then
    local buf = vim.fn.bufnr(path)
    if buf > 0 and api.nvim_buf_is_loaded(buf) then
      return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    end
  end
  local file = io.open(path, 'r')
  if file then
    local text = file:read('*a')
    file:close()
    return text
  end
end

-- Terraform only discovers direct children of the module and tests/.
-- Never apply ignore rules to the list used for test safety decisions.
function M.files(root, kind, disk)
  local files = {}
  local function add(path)
    local name = vim.fs.basename(path)
    if
      not name:match('^%.')
      and not name:match('~$')
      and M.kind(path) == kind
      and M.root(path) == root
    then
      files[path] = true
    end
  end
  local function scan(dir)
    for file, entry in vim.fs.dir(dir) do
      if entry ~= 'directory' then
        add(dir .. '/' .. file)
      end
    end
  end
  scan(root)
  if kind == 'test' then
    scan(root .. '/tests')
  end
  if not disk then
    for _, buf in ipairs(api.nvim_list_bufs()) do
      if api.nvim_buf_is_loaded(buf) then
        add(api.nvim_buf_get_name(buf))
      end
    end
  end
  local paths = vim.tbl_keys(files)
  table.sort(paths)
  return paths
end

function M.reload(root)
  for _, client in ipairs(vim.lsp.get_clients({ name = 'terraformls' })) do
    if client.root_dir == root then
      client:notify('workspace/didChangeWatchedFiles', {
        changes = {
          {
            uri = vim.uri_from_fname(root .. '/.terraform.lock.hcl'),
            type = vim.lsp.protocol.FileChangeType.Changed,
          },
        },
      })
    end
  end
end

return M

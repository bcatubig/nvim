local project = require('config.terraform.project')
local syntax = require('config.terraform.syntax')
local M = {}
local registry = 'https://registry.terraform.io'
local cache = {}

-- Only public registry identifiers and static language paths may enter a URL.
-- In particular, never try a module's git URL, local path or private registry.
local function version(value)
  return value and value:match('^%s*=?%s*(%d+%.%d+%.%d+[%w.%-]*)%s*$')
end

local function provider_source(root, name)
  for _, path in ipairs(project.files(root, 'module')) do
    local blocks, _, src = syntax.parse(path)
    for _, block in ipairs(blocks) do
      if block.kind == 'terraform' then
        for _, nested in ipairs(block.children) do
          local attr = nested.kind == 'required_providers' and nested.attrs[name]
          if attr then
            local function source(node)
              if node:type() == 'object_elem' then
                local key = vim.treesitter.get_node_text(node:field('key')[1], src)
                if key == 'source' or key == '"source"' then
                  return vim.treesitter.get_node_text(node:field('val')[1], src):match('^"(.-)"$')
                end
              end
              for child in node:iter_children() do
                local result = source(child)
                if result then
                  return result
                end
              end
            end
            local value = source(attr.node)
            if value then
              return value:gsub('^registry%.terraform%.io/', '')
            end
          end
        end
      end
    end
  end
  return 'hashicorp/' .. name
end

local function provider(root, block)
  local type_name = block.labels[1] or ''
  local attr = block.attrs.provider
  local name = attr and attr.value:match('^[%w_%-]+') or type_name:match('^[^_]+')
  if block.kind == 'provider' or block.kind == 'mock_provider' then
    name = type_name
  end
  if not name then
    return
  end
  local source = provider_source(root, name)
  if not source:match('^[%w_%-]+/[%w_%-]+$') then
    return
  end
  local selected = 'latest'
  for _, locked in ipairs(syntax.parse(root .. '/.terraform.lock.hcl')) do
    if
      locked.kind == 'provider'
      and locked.labels[1] == 'registry.terraform.io/' .. source
      and locked.attrs.version
    then
      selected = version(locked.attrs.version.value) or selected
    end
  end
  local base = '/providers/' .. source
  local category = ({ resource = 'resources', data = 'data-sources' })[block.kind]
  local slug = category and type_name:match('^[%w%-]+_([%w_%-]+)$')
  local page = slug and '/' .. category .. '/' .. slug or ''
  return {
    url = registry .. base .. '/' .. selected .. '/docs' .. page,
    api = registry .. '/v1' .. base .. (selected == 'latest' and '' or '/' .. selected),
    category = category or 'guides',
    slug = slug or 'index',
  }
end

local function module(block)
  local source = block.attrs.source
    and block.attrs.source.value:gsub('^registry%.terraform%.io/', '')
  if not source or not source:match('^[%w_%-]+/[%w_%-]+/[%w_%-]+$') then
    return
  end
  local pinned = block.attrs.version and version(block.attrs.version.value)
  local base = '/modules/' .. source
  return {
    url = registry .. base .. '/' .. (pinned or 'latest'),
    api = registry .. '/v1' .. base .. (pinned and '/' .. pinned or ''),
    module = true,
  }
end

local language = {
  variable = true,
  locals = true,
  output = true,
  terraform = true,
  module = true,
  resource = true,
  data = true,
  check = true,
  import = true,
  moved = true,
  provider = true,
  removed = true,
  ephemeral = true,
}
local meta = {
  count = true,
  for_each = true,
  lifecycle = true,
  depends_on = true,
  provider = true,
  providers = true,
}
local function page(path)
  return {
    url = 'https://developer.hashicorp.com/terraform/language/' .. path,
    api = 'https://raw.githubusercontent.com/hashicorp/web-unified-docs/main/content/terraform/v1.17.x/docs/language/'
      .. path
      .. (path == 'tests' and '/index' or '')
      .. '.mdx',
    raw = true,
  }
end

local function context()
  local path = vim.api.nvim_buf_get_name(0)
  local root = project.root(path)
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local node = vim.treesitter.get_node()
  if node and node:type() == 'identifier' and node:parent():type() == 'function_call' then
    local name = vim.treesitter.get_node_text(node, 0)
    if name:match('^[a-z][a-z0-9]+$') then
      return page('functions/' .. name)
    end
  end
  if node and node:type() == 'identifier' then
    local name = vim.treesitter.get_node_text(node, 0)
    if meta[name] and (node:parent():type() == 'attribute' or name == 'lifecycle') then
      return page('meta-arguments/' .. name)
    end
  end
  for _, block in ipairs(syntax.parse(path)) do
    local first, left, last, right = unpack(block.range)
    if
      (row - 1 > first or row - 1 == first and col >= left)
      and (row - 1 < last or row - 1 == last and col < right)
    then
      local kind = block.kind
      if kind == 'resource' or kind == 'data' or kind == 'provider' or kind == 'mock_provider' then
        local entry = provider(root, block)
        if entry then
          return entry
        end
      elseif kind == 'module' then
        local entry = module(block)
        if entry then
          return entry
        end
      end
      if language[kind] then
        return page('block/' .. kind)
      end
    end
  end
  if project.kind(path) == 'test' or project.kind(path) == 'mock' then
    return page('tests')
  end
  return page('syntax/configuration')
end

local function get(url, raw, callback)
  if cache[url] then
    return callback(cache[url])
  end
  if vim.fn.executable('curl') == 0 then
    return callback()
  end
  local ok = pcall(
    vim.system,
    { 'curl', '-q', '-fsS', '--max-time', '12', url },
    { text = true },
    vim.schedule_wrap(function(out)
      if out.code ~= 0 then
        return callback()
      end
      local value = out.stdout
      if not raw then
        local valid, parsed =
          pcall(vim.json.decode, value, { luanil = { object = true, array = true } })
        if not valid or type(parsed) ~= 'table' then
          return callback()
        end
        value = parsed
      end
      cache[url] = value
      callback(value)
    end)
  )
  if not ok then
    callback()
  end
end

function M.open(browser)
  local doc = context()
  if browser then
    return vim.ui.open(doc.url)
  end
  local function show(markdown)
    if type(markdown) ~= 'string' or vim.trim(markdown) == '' then
      vim.notify(
        'Documentation unavailable. Use <leader>cD to open ' .. doc.url,
        vim.log.levels.WARN
      )
      return
    end
    vim.lsp.util.open_floating_preview(vim.split(markdown, '\n', { plain = true }), 'markdown', {
      focus_id = 'terraform-docs',
      border = 'rounded',
      max_width = 100,
      max_height = math.floor(vim.o.lines * 0.75),
    })
  end
  get(doc.api, doc.raw, function(value)
    if not value or doc.raw then
      return show(value)
    end
    if doc.module then
      return show(vim.tbl_get(value, 'root', 'readme'))
    end
    for _, item in ipairs(value.docs or {}) do
      if
        item.language == 'hcl'
        and item.slug == doc.slug
        and (item.category == doc.category or doc.slug == 'index')
        and tostring(item.id):match('^%d+$')
      then
        return get(registry .. '/v2/provider-docs/' .. item.id, false, function(body)
          show(body and vim.tbl_get(body, 'data', 'attributes', 'content'))
        end)
      end
    end
    show()
  end)
end
return M

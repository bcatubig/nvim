local t = ...

t.files({
  ['yaml/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['yaml/explicit.json'] = [[
{
  "type": "object",
  "required": ["from-mapping"],
  "properties": {
    "key": {"type": "string", "description": "A friendly identifier"},
    "from-mapping": {"type": "string"}
  }
}
]],
  ['yaml/declared.json'] = '{"type":"object","required":["from-declaration"]}',
  ['yaml/basic.yaml'] = 'key: value\n',
  ['yaml/config/action.yml'] = 'unrelated: true\n',
  ['yaml/.pre-commit-config.yaml'] = 'key: value\n',
  ['../yaml-other/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['../yaml-other/other.yml'] = 'key: value\n',
})

local function open(path)
  local buf = t.open(path)
  local client = t.attached(buf, 'yamlls')
  t.eq('YAML clients', 1, #vim.lsp.get_clients({ bufnr = buf, name = 'yamlls' }))
  return client, buf
end

t.check('YAML files share a language server within each project', function()
  t.need('yaml-language-server')
  local client = open('yaml/basic.yaml')
  t.eq('same project', client.id, open('yaml/config/action.yml').id)
  t.eq('different project', false, client.id == open('../yaml-other/other.yml').id)
  t.eq('server formatting', false, client:supports_method('textDocument/formatting'))
  t.eq('automatic remote catalog', false, client.settings.yaml.schemaStore.enable)
end)

local function request(client, buf, method, params)
  local reply = assert(client:request_sync(method, params, 5000, buf))
  assert(not reply.err, vim.inspect(reply.err))
  return reply.result
end

t.check('YAML schema declarations beat explicit mappings, which beat the catalog', function()
  t.need('yaml-language-server')
  local client = open('yaml/basic.yaml')
  -- Let the server match its real catalog but supply the document offline.
  t.set(client.handlers, 'vscode/content', function(_, uri)
    if uri[1]:find('pre%-commit') then
      return '{"type":"object","required":["from-catalog"]}'
    end
  end)
  client:notify('yaml/registerContentRequest', {})
  local _, buf = open('yaml/.pre-commit-config.yaml')
  t.wait_message(buf, 'from-catalog')
  local function schemas()
    return request(client, buf, 'yaml/get/jsonSchema', vim.uri_from_bufnr(buf))
  end

  local mapping = vim.uri_from_fname(t.path('yaml/explicit.json'))
  t.set(client.settings.yaml, 'schemas', { [mapping] = '.pre-commit-config.yaml' })
  client:notify('workspace/didChangeConfiguration', { settings = client.settings })
  t.wait_message(buf, 'from-mapping')
  t.eq('mapped schemas', { { uri = mapping } }, schemas())

  local params = {
    textDocument = vim.lsp.util.make_text_document_params(buf),
    position = { line = 0, character = 1 },
  }
  local hover = request(client, buf, 'textDocument/hover', params)
  assert(vim.inspect(hover):find('A friendly identifier', 1, true), vim.inspect(hover))
  vim.api.nvim_buf_set_lines(buf, 1, 1, false, { '' })
  params.position = { line = 1, character = 0 }
  local result = request(client, buf, 'textDocument/completion', params)
  assert(
    vim.iter(result.items):any(function(item)
      return item.label == 'from-mapping'
    end),
    vim.inspect(result)
  )

  vim.api.nvim_buf_set_lines(
    buf,
    0,
    0,
    false,
    { '# yaml-language-server: $schema=./declared.json' }
  )
  t.wait_message(buf, 'from-declaration')
  t.eq(
    'declared schemas',
    { { uri = vim.uri_from_fname(t.path('yaml/declared.json')) } },
    schemas()
  )
  vim.cmd('silent edit!')

  _, buf = open('yaml/config/action.yml')
  t.eq('unrelated action schemas', {}, schemas())
end)

t.files({
  ['../yaml-other/bad.yml'] = 'key: [oops\n',
  ['../yaml-other/offline.yaml'] = '# yaml-language-server: $schema=http://127.0.0.1:1/missing.json\nkey: [oops\n',
})

t.check('YAML syntax errors are visible with no schema or an unavailable one', function()
  t.need('yaml-language-server')
  for _, path in ipairs({ '../yaml-other/bad.yml', '../yaml-other/offline.yaml' }) do
    local _, buf = open(path)
    t.wait_message(buf, 'flow sequence')
  end
end)

local t = ...
local api = vim.api

t.files({
  ['snippets/resize.c'] = '\n',
  ['snippets/example.lua'] = 'abc\n',
  ['snippets/test.sh'] = '#!/bin/sh\n',
  ['snippets/config.yaml'] = '---\n',
  ['snippets/main.tf'] = '\n',
  ['snippets/insert.lua'] = 'local x = \n',
  ['snippets/fields.lua'] = '\n',
})

local function available(path)
  t.open(path)
  local items = {}
  for _, item in ipairs(MiniSnippets.expand({ match = false, insert = false })) do
    items[item.prefix] = item
  end
  return items
end

t.check('Snippets follow the language and keep the local date definition', function()
  local lua = available('snippets/example.lua')
  t.eq('Lua function', 'Define a local function', lua.lfu.desc)
  t.eq('local date', "Today's date as YYYY-MM-DD", lua.date.desc)
  local shell = available('snippets/test.sh')
  t.eq('shell echo', 'Echo a message.', shell.echo.desc)
  t.eq('Lua function in shell', nil, shell.lfu)
end)

t.check('YAML snippets for Kubernetes and Compose stay out of Ansible', function()
  local yaml = available('snippets/config.yaml')
  local ansible = available('ansible/playbooks/site.yml')
  for _, prefix in ipairs({ 'k-ingress-tls', 'volumes' }) do
    t.eq(prefix .. ' in YAML', true, yaml[prefix] ~= nil)
    t.eq(prefix .. ' in Ansible', nil, ansible[prefix])
  end
  t.eq('global date in Ansible', 'date', ansible.date.prefix)
end)

t.check('Terraform example names are fields and HCL expressions stay literal', function()
  local items = available('snippets/main.tf')
  for _, item in pairs(items) do
    MiniSnippets.parse(item.body)
  end
  t.eq('variable name', 'variable "${1:myVariable}" { }', items['tf-variable'].body)
  local command = items['tf-local_exec_provisioner'].body
  t.eq(
    'escaped interpolation',
    true,
    command:find([[\${aws_instance.web.private_ip}]], 1, true) ~= nil
  )
end)

local function keys(text)
  api.nvim_feedkeys(vim.keycode(text), 'mx', false)
end

local function expand(prefix)
  keys('i' .. prefix .. '<C-j>')
  t.idle()
  local lines = api.nvim_buf_get_lines(0, 0, -1, false)
  if MiniSnippets.session.get() then
    MiniSnippets.session.stop()
  end
  return lines
end

-- Find the preview by its contents. Telescope creates a buffer per selection.
local function pick(binding, query, first_line)
  local history = require('telescope.actions.state').get_current_history()
  t.set(history, 'enabled', false)
  t.cleanup(function()
    keys('<Esc>')
    t.idle()
    if MiniSnippets.session.get() then
      MiniSnippets.session.stop()
    end
  end)
  keys(binding .. query)
  t.eq('the prompt', 'TelescopePrompt', vim.bo.filetype)
  return t.wait('preview of ' .. query, function()
    for _, win in ipairs(api.nvim_list_wins()) do
      local buf = api.nvim_win_get_buf(win)
      if api.nvim_buf_get_lines(buf, 0, 1, false)[1] == first_line then
        return buf
      end
    end
  end)
end

t.check('Searching a description previews code and marks the editable fields', function()
  local buf = t.open('snippets/example.lua')
  api.nvim_win_set_cursor(0, { 1, 1 })
  local preview = pick('<leader>si', 'numeric range', 'for i = 1, 10 do')
  t.must_highlight(preview, 'lua', { 'for', 'do' })
  local marks = api.nvim_buf_get_extmarks(preview, -1, 0, -1, { details = true })
  local fields = {}
  for _, mark in ipairs(marks) do
    local group = mark[4].hl_group
    if group and group:match('^MiniSnippets') then
      fields[#fields + 1] = { mark[2], mark[3], group, mark[4].virt_text ~= nil }
    end
  end
  t.eq('preview highlights', {
    { 0, 4, 'MiniSnippetsCurrentReplace', false },
    { 0, 8, 'MiniSnippetsUnvisited', false },
    { 0, 11, 'MiniSnippetsUnvisited', false },
    { 1, 1, 'MiniSnippetsFinal', true },
  }, fields)
  keys('<Esc>')
  t.idle()
  t.eq('original buffer', buf, api.nvim_get_current_buf())
  t.eq('original cursor', { 1, 1 }, api.nvim_win_get_cursor(0))
  t.eq('unchanged text', 'abc', api.nvim_get_current_line())
end)

t.check('Picking a snippet starts a session at its first field', function()
  t.open('snippets/fields.lua')
  pick('<leader>si', 'forn', 'for i = 1, 10 do')
  keys('<CR>')
  t.idle()
  keys('<Esc>')
  t.idle()
  t.eq('inserted loop', 'for i = 1, 10 do', api.nvim_get_current_line())
  t.eq('first field', '1', MiniSnippets.session.get().cur_tabstop)
end)

t.check('The Insert picker resumes at the end of the line on cancel and accept', function()
  t.open('snippets/insert.lua')
  pick('A<C-g>s', 'req', 'require(module)')
  keys('<Esc>')
  t.idle()
  keys('<Esc>')
  t.eq('after cancelling', 'local x = ', api.nvim_get_current_line())
  t.eq('where Insert mode ended', 11, vim.fn.col("'^"))
  pick('A<C-g>s', 'req', 'require(module)')
  keys('<CR>')
  t.idle()
  keys('<Esc>')
  t.eq('after inserting', 'local x = require(module)', api.nvim_get_current_line())
end)

t.check('The preview resolves file variables, linked fields, choices and empty fields', function()
  local buf = t.open('snippets/example.lua')
  t.set(vim.b[buf], 'minisnippets_config', {
    snippets = {
      {
        prefix = 'linkedfields',
        body = '-- $TM_FILENAME: ${2:é} ${1|one,two|} $1 $3$0',
      },
    },
  })
  local preview = pick('<leader>si', 'linkedfields', '-- example.lua: é one one ')
  local fields, empty = {}, false
  for _, mark in ipairs(api.nvim_buf_get_extmarks(preview, -1, 0, -1, { details = true })) do
    local info = mark[4]
    if info.hl_group == 'MiniSnippetsCurrentReplace' then
      fields[#fields + 1] = api.nvim_buf_get_text(preview, 0, mark[3], 0, info.end_col, {})[1]
    elseif info.hl_group == 'MiniSnippetsUnvisited' and info.virt_text then
      empty = true
    end
  end
  t.eq('linked fields', { 'one', 'one' }, fields)
  t.eq('marker for the empty field', true, empty)
end)

t.check(
  'A checked C reallocation previews the failure path and links edits to both pointers',
  function()
    local buf = t.open('snippets/resize.c')
    local preview =
      pick('<leader>si', 'reallocc', 'void *tmp = realloc(ptr, (count) * sizeof *ptr);')
    t.eq('default failure action', '    goto cleanup;', vim.fn.getbufline(preview, 3)[1])
    keys('<CR>')
    t.idle()
    for _, field in ipairs({ 'new_items', 'items', 'n + 1', 'return false;' }) do
      keys('i' .. field)
      -- Feedkeys returns before Neovim would announce the edit and sync linked fields.
      vim.cmd.doautocmd('TextChanged')
      keys('i<C-l>')
      t.idle()
    end
    t.eq('checked reallocation', {
      'void *new_items = realloc(items, (n + 1) * sizeof *items);',
      'if (new_items == NULL) {',
      '    return false;',
      '} else {',
      '    items = new_items;',
      '}',
    }, api.nvim_buf_get_lines(buf, 0, -1, false))
  end
)

t.check(
  'C allocation expressions use the pointed-to type and compose without a semicolon',
  function()
    for prefix, expression in pairs({
      malloc = 'malloc((count) * sizeof *ptr)',
      calloc = 'calloc(count, sizeof *ptr)',
      realloc = 'realloc(ptr, (count) * sizeof *ptr)',
    }) do
      t.open('snippets/' .. prefix .. '.c')
      t.eq(prefix, { expression }, expand(prefix))
    end
  end
)

t.check('Checked C allocation multiplies the whole count by the element size', function()
  t.open('snippets/mallocc.c')
  t.eq('allocation', 'int *ptr = malloc((count) * sizeof *ptr);', expand('mallocc')[1])
end)

t.check('C resource snippets supplement the collection and stay out of C++', function()
  t.parsers('cpp')
  local c = available('snippets/alloc.c')
  local cpp = available('snippets/alloc.cpp')
  for _, prefix in ipairs({
    'mallocc',
    'callocc',
    'reallocc',
    'openfd',
    'closefd',
    'fopenc',
    'perror',
    'cleanup',
    'getopt',
    'errcheck',
    'nullcheck',
  }) do
    t.eq(prefix .. ' in C', true, c[prefix] ~= nil)
    t.eq(prefix .. ' in C++', nil, cpp[prefix])
  end
  t.eq('upstream C printf', true, c.printf ~= nil)
end)

t.check('C entry points and assertions expand without depending on extra headers', function()
  for prefix, expected in pairs({
    main = {
      'int main(int argc, char *argv[])',
      '{',
      '    (void)argc;',
      '    (void)argv;',
      '    return 0;',
      '}',
    },
    mainn = { 'int main(void)', '{', '    /* ... */', '    return 0;', '}' },
    static_assert = { '_Static_assert(1, "message");' },
  }) do
    local buf = t.open('snippets/' .. prefix .. '.c')
    t.eq('empty source', { '' }, api.nvim_buf_get_lines(buf, 0, -1, false))
    t.eq(prefix, expected, expand(prefix))
  end
end)

t.check('A header guard previews the filename and links both the prefix and the macro', function()
  local items = available('snippets/net-io.h')
  t.eq('upstream #once', true, items['#once'] ~= nil)
  t.eq('guard', true, items.guard ~= nil)
  t.eq('empty header', '', api.nvim_get_current_line())
  pick('<leader>si', 'optional project prefix', '#ifndef NET_IO_H')
  keys('<CR>')
  t.idle()
  keys('iAPI_')
  vim.cmd.doautocmd('TextChanged')
  t.eq('linked guards', {
    '#ifndef API_NET_IO_H',
    '#define API_NET_IO_H',
    '',
    '',
    '',
    '#endif /* API_NET_IO_H */',
  }, api.nvim_buf_get_lines(0, 0, -1, false))
  keys('i<C-l>')
  t.idle()
  keys('iIO_H')
  vim.cmd.doautocmd('TextChanged')
  t.eq('renamed macro', '#endif /* API_IO_H */', vim.fn.getline(6))
end)

t.check('Guards for leading digits and punctuation avoid reserved names', function()
  for path, name in pairs({ ['3-d.h'] = 'HEADER_3_D_H', ['.private.h'] = 'HEADER_PRIVATE_H' }) do
    t.open('snippets/' .. path)
    t.eq(path, '#ifndef ' .. name, expand('guard')[1])
  end
end)

t.check('The optional linkage wrapper is confined to C', function()
  local c = available('snippets/linkage.h')
  t.eq('C linkage wrapper', true, c.externc ~= nil)
  t.eq('conditional linkage', {
    '#ifdef __cplusplus',
    'extern "C" {',
    '#endif',
    '',
    '',
    '',
    '#ifdef __cplusplus',
    '}',
    '#endif',
  }, expand('externc'))
  for _, file in ipairs({ 'snippets/example.cpp', 'snippets/example.lua' }) do
    local items = available(file)
    t.eq('externc in ' .. file, nil, items.externc)
    t.eq('guard in ' .. file, nil, items.guard)
  end
end)

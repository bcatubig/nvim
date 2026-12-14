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

t.check('Terraform files offer the local snippets without the collection Terraform set', function()
  local items = available('snippets/main.tf')
  t.eq('local date', "Today's date as YYYY-MM-DD", items.date.desc)
  t.eq('collection variable snippet', nil, items['tf-variable'])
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

-- Opens the snippet list, types `query` and waits until the row that Enter
-- would take shows `row`.
local function pick(binding, query, row)
  local state = require('telescope.actions.state')
  t.set(state.get_current_history(), 'enabled', false)
  t.cleanup(function()
    keys('<Esc>')
    t.idle()
    if MiniSnippets.session.get() then
      MiniSnippets.session.stop()
    end
  end)
  keys(binding .. query)
  t.eq('the prompt', 'TelescopePrompt', vim.bo.filetype)
  t.wait(row .. ' in the list for ' .. query, function()
    local entry = state.get_selected_entry()
    return entry and entry.ordinal:find(row, 1, true)
  end)
end

t.check('Searching a description finds its snippet and cancelling changes nothing', function()
  local buf = t.open('snippets/example.lua')
  api.nvim_win_set_cursor(0, { 1, 1 })
  pick('<leader>si', 'numeric range', 'forn')
  keys('<Esc>')
  t.idle()
  t.eq('original buffer', buf, api.nvim_get_current_buf())
  t.eq('original mode', 'n', vim.fn.mode())
  t.eq('original cursor', { 1, 1 }, api.nvim_win_get_cursor(0))
  t.eq('unchanged text', 'abc', api.nvim_get_current_line())
end)

t.check('Picking a snippet starts a session at its first field', function()
  t.open('snippets/fields.lua')
  pick('<leader>si', 'forn', 'forn')
  keys('<CR>')
  t.idle()
  keys('<Esc>')
  t.idle()
  t.eq('inserted loop', 'for i = 1, 10 do', api.nvim_get_current_line())
  t.eq('first field', '1', MiniSnippets.session.get().cur_tabstop)
end)

t.check('The Insert list resumes where typing stopped on cancel and accept', function()
  t.open('snippets/insert.lua')
  for _, case in ipairs({
    -- The keys that start Insert mode, the key pressed in the list, the line afterwards.
    { 'A', '<Esc>', 'local x = Z' },
    { '0ea', '<Esc>', 'localZ x = ' },
    { 'A', '<CR>', 'local x = require(module)' },
    { '0ea', '<CR>', 'localrequire(module) x = ' },
  }) do
    local start, key, line = unpack(case)
    pick(start .. '<C-g>s', 'req', 'Require module')
    keys(key)
    t.idle()
    -- Run from a check, Neovim resumes Insert mode only once it has handled a
    -- key: the first <Esc> is that key. After a cancel, a letter is typed.
    keys(key == '<CR>' and '<Esc>' or '<Esc>Z<Esc>')
    t.eq(start .. ' then ' .. key, line, api.nvim_get_current_line())
    if key == '<CR>' then
      t.eq('first field', '1', MiniSnippets.session.get().cur_tabstop)
      MiniSnippets.session.stop()
    end
    vim.cmd('edit!')
  end
end)

t.check('A checked C reallocation defaults to cleanup and links edits to both pointers', function()
  local buf = t.open('snippets/resize.c')
  pick('<leader>si', 'reallocc', 'reallocc')
  keys('<CR>')
  t.idle()
  for i, field in ipairs({ 'new_items', 'items', 'n + 1', 'return false;' }) do
    keys('i' .. field)
    if i == 1 then
      t.eq('default failure action', '    goto cleanup;', vim.fn.getline(3))
    end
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
end)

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

t.check('A header guard takes the filename and links both the prefix and the macro', function()
  local items = available('snippets/net-io.h')
  t.eq('upstream #once', true, items['#once'] ~= nil)
  t.eq('guard', true, items.guard ~= nil)
  t.eq('empty header', '', api.nvim_get_current_line())
  pick('<leader>si', 'optional project prefix', 'guard')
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

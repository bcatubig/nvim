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
  ['snippets/origin.lua'] = '\n',
  ['snippets/bystander.lua'] = 'local y = \n',
  ['snippets/order.lua'] = 'local format_total = 1\nlocal forward_count = 2\n',
  -- Ansible files, by the folder they are in.
  ['ansible/playbooks/site.yml'] = '---\n',
  ['ansible/playbooks/sole.yml'] = '---\n- name: Play\n  hosts: all\n',
})

-- The snippets that the list has for the place of the cursor, by their prefix.
local function listed()
  local items = {}
  for _, item in ipairs(MiniSnippets.expand({ match = false, insert = false })) do
    items[item.prefix] = item
  end
  return items
end

local function available(path)
  t.open(path)
  return listed()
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

local function expand(prefix)
  t.keys('i' .. prefix .. '<C-j>')
  t.idle()
  local lines = t.lines()
  if MiniSnippets.session.get() then
    MiniSnippets.session.stop()
  end
  return lines
end

-- The row of the open list that Enter would take, as the list shows it: the
-- one with the mark in front.
local function marked_row()
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'TelescopeResults' then
      return vim.iter(t.lines(buf)):find(function(line)
        return vim.startswith(line, '> ')
      end)
    end
  end
end

-- Opens the snippet list, types `query` and waits until the row that Enter
-- would take shows `row`.
local function pick(binding, query, row)
  -- Accepting a search normally appends it to the user's Telescope history.
  t.set(require('telescope.actions.state').get_current_history(), 'enabled', false)
  t.cleanup(function()
    t.keys('<Esc>')
    t.idle()
    if MiniSnippets.session.get() then
      MiniSnippets.session.stop()
    end
  end)
  t.keys(binding .. query)
  t.eq('the prompt', 'TelescopePrompt', vim.bo.filetype)
  t.wait(row .. ' in the list for ' .. query, function()
    return (marked_row() or ''):find(row, 1, true)
  end)
end

t.check('Searching a description finds its snippet and cancelling changes nothing', function()
  local buf = t.open('snippets/example.lua')
  api.nvim_win_set_cursor(0, { 1, 1 })
  pick('<leader>si', 'numeric range', 'forn')
  t.keys('<Esc>')
  t.idle()
  t.eq('original buffer', buf, api.nvim_get_current_buf())
  t.eq('original mode', 'n', vim.fn.mode())
  t.eq('original cursor', { 1, 1 }, api.nvim_win_get_cursor(0))
  t.eq('unchanged text', 'abc', api.nvim_get_current_line())
end)

t.check('Picking a snippet starts a session at its first field', function()
  t.open('snippets/fields.lua')
  pick('<leader>si', 'forn', 'forn')
  t.keys('<CR>')
  t.idle()
  t.keys('<Esc>')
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
    t.keys(key)
    t.idle()
    -- Run from a check, Neovim resumes Insert mode only once it has handled a
    -- key: the first <Esc> is that key. After a cancel, a letter is typed.
    t.keys(key == '<CR>' and '<Esc>' or '<Esc>Z<Esc>')
    t.eq(start .. ' then ' .. key, line, api.nvim_get_current_line())
    if key == '<CR>' then
      t.eq('first field', '1', MiniSnippets.session.get().cur_tabstop)
      MiniSnippets.session.stop()
    end
    vim.cmd('edit!')
  end
end)

t.check('A snippet picked after its window has closed is not put into another', function()
  local bystander = t.open('snippets/bystander.lua')
  vim.cmd.split()
  t.open('snippets/origin.lua')
  local origin = api.nvim_get_current_win()
  pick('<leader>si', 'forn', 'forn')
  api.nvim_win_close(origin, true)
  t.keys('<CR>')
  t.idle()
  -- As above, Insert mode would start only once a key has been handled.
  t.keys('<Esc>')
  t.eq('the buffer in front', bystander, api.nvim_get_current_buf())
  t.eq('its text', { 'local y = ' }, t.lines(bystander))
  t.eq('a snippet session', nil, MiniSnippets.session.get())
end)

t.check('A sole snippet goes in at the cursor without a list, and only once', function()
  local today = os.date('%Y-%m-%d')
  for _, case in ipairs({
    -- The keys pressed on the last line, and that line afterwards.
    { 'A<C-g>s', '  hosts: all' .. today },
    { '0<leader>si', today .. '  hosts: all' },
  }) do
    local keys, line = unpack(case)
    -- An Ansible file offers the local date snippet and no other.
    t.open('ansible/playbooks/sole.yml')
    t.keys('G' .. keys)
    t.idle()
    t.keys('<Esc>')
    t.eq(keys, line, api.nvim_get_current_line())
    vim.cmd('edit!')
    -- Nothing is left to go in when Insert mode next starts, here or elsewhere.
    t.open('snippets/insert.lua')
    t.keys('AZ<Esc>')
    t.eq('typing elsewhere after ' .. keys, 'local x = Z', api.nvim_get_current_line())
    vim.cmd('edit!')
  end
end)

t.check('A checked C reallocation defaults to cleanup and links edits to both pointers', function()
  local buf = t.open('snippets/resize.c')
  pick('<leader>si', 'reallocc', 'reallocc')
  t.keys('<CR>')
  t.idle()
  for i, field in ipairs({ 'new_items', 'items', 'n + 1', 'return false;' }) do
    t.keys('i' .. field)
    if i == 1 then
      t.eq('default failure action', '    goto cleanup;', vim.fn.getline(3))
    end
    -- Feedkeys returns before Neovim would announce the edit and sync linked fields.
    vim.cmd.doautocmd('TextChanged')
    t.keys('i<C-l>')
    t.idle()
  end
  t.eq('checked reallocation', {
    'void *new_items = realloc(items, (n + 1) * sizeof *items);',
    'if (new_items == NULL) {',
    '    return false;',
    '} else {',
    '    items = new_items;',
    '}',
  }, t.lines(buf))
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
    t.eq('empty source', { '' }, t.lines(buf))
    t.eq(prefix, expected, expand(prefix))
  end
end)

t.check('A header guard takes the filename and links both the prefix and the macro', function()
  local items = available('snippets/net-io.h')
  t.eq('upstream #once', true, items['#once'] ~= nil)
  t.eq('guard', true, items.guard ~= nil)
  t.eq('empty header', '', api.nvim_get_current_line())
  pick('<leader>si', 'optional project prefix', 'guard')
  t.keys('<CR>')
  t.idle()
  t.keys('iAPI_')
  vim.cmd.doautocmd('TextChanged')
  t.eq('linked guards', {
    '#ifndef API_NET_IO_H',
    '#define API_NET_IO_H',
    '',
    '',
    '',
    '#endif /* API_NET_IO_H */',
  }, t.lines())
  t.keys('i<C-l>')
  t.idle()
  t.keys('iIO_H')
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

-- The rows of the completion menu that typing `typed` opens, top first, or
-- nil when no menu has a row for `label`. Nothing is accepted.
local function menu(typed, label)
  local rows
  -- Choosing the row, which `t.complete` does before it turns it down, is
  -- when Neovim next says what the menu holds.
  local watch = api.nvim_create_autocmd('CompleteChanged', {
    callback = function()
      rows = vim.fn.complete_info({ 'matches' }).matches
    end,
  })
  local found = t.complete(typed, label, '<C-e>')
  api.nvim_del_autocmd(watch)
  return found and rows
end

-- Workflows and actions, in a repository of their own. A file that is not
-- there yet is a workflow or an action by its place, like these two.
t.files({
  ['snippets/actions/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['snippets/actions/.github/workflows/build.yml'] = 'name: Build\n',
  ['snippets/actions/action.yml'] = 'name: Build\n',
  ['snippets/actions/.github/workflows/script.yml'] = [[
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: |
          make
          make check
]],
  ['snippets/actions/.github/workflows/script-expression.yml'] = [[
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: |
          make
          echo "${{ github.sha }}"
          make check
]],
  ['snippets/actions/.github/workflows/expressions.yml'] = [[
name: Build ${{ github.ref_name }}
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - if: github.ref_name == 'main'
        run: |
          echo "${{ runner.os }}"
]],
  -- Named like an action, but not where GitHub looks for one, and not one yet.
  ['snippets/actions/tools/build/action.yml'] = 'name: Build\ndescription: Builds\n',
  ['snippets/other'] = '\n',
})
local workflow = 'snippets/actions/.github/workflows/build.yml'
local action = 'snippets/actions/action.yml'

-- Types keys that end with the prefix of a snippet, and puts the snippet in
-- as it is, with nothing typed in its fields.
local function put(keys)
  t.keys(keys .. '<C-j>')
  t.idle()
  MiniSnippets.session.stop()
end

-- The snippets that are listed with the cursor at the first place where
-- `text` is in the current buffer, by their prefix. Which ones they are
-- depends on the language of that place, which a screen would have worked
-- out to highlight it.
local function listed_at(text)
  t.highlights(0, text)
  api.nvim_win_set_cursor(0, { 1, 0 })
  vim.fn.search('\\V' .. text, 'c')
  return listed()
end

-- Fails if GitHub's language server finds something wrong with a buffer, and
-- skips the check without the server. A server that finds nothing says
-- nothing, so a mistake is added, which must be all that it finds.
local function nothing_wrong(buf)
  t.need('gh-actions-language-server')
  t.attached(buf, 'gh_actions_ls')
  t.keys('Go<C-u>mistake: true')
  t.wait('the mistake to be found', function()
    return t.diagnostics(buf, { text = 'mistake' })[1]
  end)
  local findings = vim.tbl_map(function(found)
    return found.message
  end, t.diagnostics(buf))
  t.eq('what the language server finds', { "Unexpected value 'mistake'" }, findings)
end

t.check('YAML snippets for Kubernetes and Compose stay out of workflows and actions', function()
  local yaml = available('snippets/config.yaml')
  for _, path in ipairs({ workflow, action }) do
    local items = available(path)
    for _, prefix in ipairs({ 'k-ingress-tls', 'volumes' }) do
      t.eq(prefix .. ' in YAML', true, yaml[prefix] ~= nil)
      t.eq(prefix .. ' in ' .. path, nil, items[prefix])
    end
    t.eq('local date in ' .. path, "Today's date as YYYY-MM-DD", items.date.desc)
    t.eq('collection time stamp in ' .. path, 'ISO date time stamp', items.diso.desc)
  end
end)

t.check('Workflows and actions list their own snippets and the ones they share', function()
  -- A file of no language lists the snippets that every file has.
  local everywhere = available('snippets/other')
  local function own(path)
    local prefixes = vim.tbl_filter(function(prefix)
      return not everywhere[prefix]
    end, vim.tbl_keys(available(path)))
    table.sort(prefixes)
    return prefixes
  end
  t.eq('the snippets of a workflow', {
    'concurrency',
    'expression',
    'job',
    'jobcall',
    'matrix',
    'oncall',
    'ondispatch',
    'onpr',
    'onschedule',
    'permissions',
    'step',
    'stepenv',
    'uses',
    'workflow',
  }, own(workflow))
  t.eq('the snippets of an action', {
    'composite',
    'docker',
    'expression',
    'input',
    'javascript',
    'output',
    'step',
    'stepenv',
    'uses',
  }, own(action))
end)

t.check('A script in a workflow has the snippets of the shell and of the workflow', function()
  t.parsers('yaml', 'bash')
  local items = available('snippets/actions/.github/workflows/script.yml')
  t.eq('shell echo outside the script', nil, items.echo)
  t.must_highlight(0, 'bash', { 'make' })
  items = listed_at('make')
  t.eq('shell echo', 'Echo a message.', items.echo.desc)
  t.eq('local date', "Today's date as YYYY-MM-DD", items.date.desc)
  t.eq('a step', 'Step that runs a script', items.step.desc)
  t.eq('an expression', 'Expression', items.expression.desc)
  t.eq('the volumes of Compose', nil, items.volumes)
end)

t.check('A script with an expression in it has the snippets of the shell all the same', function()
  t.parsers('yaml', 'bash', 'ghactions')
  local buf = t.open('snippets/actions/.github/workflows/script-expression.yml')
  -- Two parsers read such a script: one its shell, one its expression.
  t.must_highlight(buf, 'bash', { 'echo' })
  t.must_highlight(buf, 'ghactions', { 'github' })
  for _, text in ipairs({ 'make', 'echo', 'github.sha', 'make check' }) do
    local items = listed_at(text)
    t.eq('shell echo at ' .. text, 'Echo a message.', items.echo.desc)
    t.eq('a step at ' .. text, 'Step that runs a script', items.step.desc)
    t.eq('the volumes of Compose at ' .. text, nil, items.volumes)
  end
end)

t.check('A place with an expression in it has the snippets of the workflow', function()
  t.parsers('yaml', 'bash')
  t.open('snippets/actions/.github/workflows/expressions.yml')
  for _, text in ipairs({ 'github.ref_name', "== 'main'", 'runner.os' }) do
    local items = listed_at(text)
    t.eq('a step at ' .. text, 'Step that runs a script', items.step.desc)
    t.eq('an expression at ' .. text, 'Expression', items.expression.desc)
    t.eq('local date at ' .. text, "Today's date as YYYY-MM-DD", items.date.desc)
    t.eq('the volumes of Compose at ' .. text, nil, items.volumes)
  end
end)

t.check('A file that becomes an action gets the snippets of one', function()
  t.parsers('yaml')
  local buf = t.open('snippets/actions/tools/build/action.yml')
  t.eq('the filetype at first', 'yaml', vim.bo[buf].filetype)
  t.eq('the volumes of Compose at first', true, listed().volumes ~= nil)
  t.eq('a step at first', nil, listed().step)
  -- What a file named action.yml is, is decided again when it is saved.
  t.keys('Goruns:<CR>  using: composite<Esc>')
  vim.cmd('silent write')
  t.eq('the filetype once saved', 'yaml.ghaction', vim.bo[buf].filetype)
  t.eq('the volumes of Compose once saved', nil, listed().volumes)
  t.eq('a step once saved', 'Composite step that runs a script', listed().step.desc)
end)

t.check('A step is a job step in a workflow and a composite step in an action', function()
  t.eq('in a workflow', 'Step that runs a script', available(workflow).step.desc)
  t.eq('in an action', 'Composite step that runs a script', available(action).step.desc)
  t.open('snippets/actions/.github/workflows/step.yml')
  t.eq('the job step', { '- name: Name', '  run: command' }, expand('step'))
  t.open('snippets/actions/.github/actions/step/action.yml')
  t.eq('the composite step', { '- name: Name', '  shell: bash', '  run: command' }, expand('step'))
  for _, path in ipairs({ 'snippets/config.yaml', 'ansible/playbooks/site.yml' }) do
    t.eq('a step in ' .. path, nil, available(path).step)
  end
end)

t.check('A step takes an expression through a variable that its script reads', function()
  -- Ends the snippet of a part that fails, so the next check starts without it.
  t.cleanup(MiniSnippets.session.stop)
  for path, case in pairs({
    -- The fields before the name of the variable, and the lines that only
    -- one of the two has.
    ['snippets/actions/.github/workflows/stepenv.yml'] = { 1, {} },
    ['snippets/actions/.github/actions/stepenv/action.yml'] = { 2, { '  shell: bash' } },
  }) do
    local fields, own = unpack(case)
    t.eq('a step with a variable in ' .. path, true, available(path).stepenv ~= nil)
    t.keys('istepenv<C-j>')
    t.idle()
    for _ = 1, fields do
      t.keys('i<C-l>')
      t.idle()
    end
    t.keys('iTITLE')
    -- Feedkeys returns before Neovim would announce the edit and sync linked fields.
    vim.cmd.doautocmd('TextChanged')
    local lines = vim.list_extend({ '- name: Name' }, own)
    t.eq(
      'the expression and the variable in ' .. path,
      vim.list_extend(lines, {
        '  env:',
        '    TITLE: ${{ expression }}',
        '  run: echo "$TITLE"',
      }),
      t.lines()
    )
    MiniSnippets.session.stop()
  end
end)

t.check('Workflows and actions share the step that uses an action, and the expression', function()
  t.cleanup(MiniSnippets.session.stop)
  for _, path in ipairs({
    'snippets/actions/.github/workflows/shared.yml',
    'snippets/actions/.github/actions/shared/action.yml',
  }) do
    local items = available(path)
    t.eq('a step that uses an action in ' .. path, true, items.uses ~= nil)
    t.eq('an expression in ' .. path, true, items.expression ~= nil)
    -- The action and its ref are fields: no action and no version is filled in.
    t.keys('iuses<C-j>octocat/hello')
    -- Feedkeys returns before Neovim would announce the edit and clear the field.
    vim.cmd.doautocmd('TextChanged')
    t.keys('i<C-l>')
    t.idle()
    t.keys('imain')
    vim.cmd.doautocmd('TextChanged')
    MiniSnippets.session.stop()
    t.keys('oif: expression<C-j>github.actor')
    t.eq(
      'the step and its condition in ' .. path,
      { '- uses: octocat/hello@main', '  if: ${{ github.actor }}' },
      t.lines()
    )
    MiniSnippets.session.stop()
  end
  for _, path in ipairs({ 'snippets/config.yaml', 'ansible/playbooks/site.yml' }) do
    local items = available(path)
    t.eq('a step that uses an action in ' .. path, nil, items.uses)
    t.eq('an expression in ' .. path, nil, items.expression)
  end
end)

t.check('A workflow is put together from its snippets', function()
  local buf = t.open('snippets/actions/.github/workflows/whole.yml')
  put('iworkflow')
  -- The outline ends where the first step goes.
  put('GAstep')
  -- The events that start it, in place of the one of the outline. A new line
  -- is as deep as the one above it: <C-u> takes that away.
  put('4G^Conpr')
  put('5Go<C-u>  ondispatch')
  put('10Go<C-u>  onschedule')
  put('12Go<C-u>  oncall')
  -- More jobs, below the one of the outline: one with steps and one that
  -- calls another workflow.
  put('Go<C-u>  job')
  put('GAuses')
  put('Go<C-u>  jobcall')
  -- What the first job may do and what it runs for, then what the workflow
  -- does about a run that is under way.
  put('23Go<C-u>    matrix')
  put('23Go<C-u>    permissions')
  put('20Go<C-u>concurrency')
  t.eq('the workflow', {
    'name: Name',
    '',
    'on:',
    '  pull_request:',
    '    branches: [main]',
    '  workflow_dispatch:',
    '    inputs:',
    '      name:',
    '        description: Description',
    '        type: string',
    '  schedule:',
    "    - cron: '0 0 * * *'",
    '  workflow_call:',
    '    inputs:',
    '      name:',
    '        description: Description',
    '        type: string',
    '',
    'permissions:',
    '  contents: read',
    'concurrency:',
    '  group: ${{ github.workflow }}-${{ github.ref }}',
    '  cancel-in-progress: true',
    '',
    'jobs:',
    '  build:',
    '    permissions:',
    '      contents: read',
    '    strategy:',
    '      matrix:',
    '        name: [values]',
    '    runs-on: ubuntu-latest',
    '    steps:',
    '      - name: Name',
    '        run: command',
    '  job:',
    '    runs-on: ubuntu-latest',
    '    steps:',
    '      - uses: owner/repo@ref',
    '  call:',
    '    uses: ./.github/workflows/workflow.yml',
    '    with:',
    '      input: value',
  }, t.lines())
  nothing_wrong(buf)
end)

t.check('A composite action is put together from its snippets', function()
  local buf = t.open('snippets/actions/.github/actions/whole/action.yml')
  put('icomposite')
  -- The outline ends where the first step goes.
  put('GAstep')
  put('Go<C-u>    uses')
  -- What the action gives and what it takes, above what it runs.
  put('2Gooutputs:<CR>  output')
  put('2Goinputs:<CR>  input')
  t.eq('the action', {
    'name: Name',
    'description: Description',
    'inputs:',
    '  name:',
    '    description: Description',
    '    required: true',
    'outputs:',
    '  name:',
    '    description: Description',
    '    value: ${{ steps.id.outputs.name }}',
    '',
    'runs:',
    '  using: composite',
    '  steps:',
    '    - name: Name',
    '      shell: bash',
    '      run: command',
    '    - uses: owner/repo@ref',
  }, t.lines())
  nothing_wrong(buf)
end)

t.check('A Docker action starts from its outline', function()
  local buf = t.open('snippets/actions/.github/actions/docker/action.yml')
  put('idocker')
  t.eq('the action', {
    'name: Name',
    'description: Description',
    '',
    'runs:',
    '  using: docker',
    '  image: Dockerfile',
  }, t.lines())
  nothing_wrong(buf)
end)

t.check('A JavaScript action starts from an outline with no version of Node', function()
  t.cleanup(MiniSnippets.session.stop)
  local buf = t.open('snippets/actions/.github/actions/javascript/action.yml')
  t.keys('ijavascript<C-j>')
  t.idle()
  t.eq('the action', {
    'name: Name',
    'description: Description',
    '',
    'runs:',
    '  using: node<version>',
    '  main: dist/index.js',
  }, t.lines())
  -- The version is a field, the third one.
  for _ = 1, 2 do
    t.keys('i<C-l>')
    t.idle()
  end
  t.keys('inode20')
  -- Feedkeys returns before Neovim would announce the edit and clear the field.
  vim.cmd.doautocmd('TextChanged')
  MiniSnippets.session.stop()
  t.eq('the version that was typed', '  using: node20', vim.fn.getline(5))
  nothing_wrong(buf)
end)

t.check('The completion menu of a workflow lists its snippets and puts one in', function()
  t.cleanup(MiniSnippets.session.stop)
  local buf = t.open('snippets/actions/.github/workflows/menu.yml')
  t.attached(buf, 'mini.snippets')
  local rows = menu('is', 'stepenv')
  t.eq('a menu with the step', true, rows ~= nil)
  local kinds = {}
  for _, row in ipairs(rows) do
    kinds[row.word] = row.kind:find('Snippet') and 'a snippet' or row.kind
  end
  t.eq('what the menu says the step is', 'a snippet', kinds.stepenv)
  t.eq('the services of Compose in the menu', nil, kinds.ser)
  -- Accepting the row puts the snippet in, with the expression and the
  -- variable of the shell as they are written.
  t.complete('Sstepe', 'stepenv')
  t.idle()
  t.eq('the step', {
    '- name: Name',
    '  env:',
    '    VALUE: ${{ expression }}',
    '  run: echo "$VALUE"',
  }, t.lines())
  t.eq('the first field', '1', MiniSnippets.session.get().cur_tabstop)
  -- Tab goes on to the next field and Shift-Tab back.
  for _, case in ipairs({ { '<Tab>', '2' }, { '<S-Tab>', '1' } }) do
    local key, field = unpack(case)
    t.keys('i' .. key)
    t.idle()
    t.eq('the field after ' .. key, field, MiniSnippets.session.get().cur_tabstop)
  end
end)

t.check('The lists of a workflow and an action find their snippets by what they do', function()
  t.open('snippets/actions/.github/workflows/list.yml')
  pick('<leader>si', 'reusable', 'jobcall')
  t.keys('<CR>')
  t.idle()
  -- Run from a check, Neovim resumes Insert mode only once it has handled a key.
  t.keys('<Esc>')
  t.eq('the job', {
    'call:',
    '  uses: ./.github/workflows/workflow.yml',
    '  with:',
    '    input: value',
  }, t.lines())
  MiniSnippets.session.stop()
  t.open('snippets/actions/.github/actions/list/action.yml')
  pick('i<C-g>s', 'container', 'docker')
  t.keys('<CR>')
  t.idle()
  t.keys('<Esc>')
  t.eq('where the action runs', '  using: docker', vim.fn.getline(5))
end)

t.needs('lua-language-server')

t.check('The completion menu lists snippets below everything else that matches', function()
  local buf = t.open('snippets/order.lua')
  t.attached(buf, 'lua_ls')
  -- The language server offers the variables only once it has read the file.
  local rows = t.wait('a menu with the variables', function()
    -- Reloading the file, below, detaches the snippet source for a moment.
    t.attached(buf, 'mini.snippets')
    local found = menu('Gofo', 'forward_count')
    vim.cmd('edit!')
    return found
  end)
  local kinds, words = {}, {}
  for i, row in ipairs(rows) do
    kinds[i] = row.kind:find('Snippet') and 's' or '-'
    words[row.word] = kinds[i]
  end
  t.eq('a variable', '-', words.format_total)
  t.eq('a snippet of the collection', 's', words.forn)
  t.eq('a snippet of the language server', 's', words['for .. pairs'])
  t.eq('the variables, then the snippets', '--' .. ('s'):rep(#rows - 2), table.concat(kinds))
end)

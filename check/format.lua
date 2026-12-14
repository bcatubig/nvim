local t = ...

-- Formatting: conform formats a file when it is saved and on <leader>cf, with
-- a program for the filetypes below and the language server for the others,
-- which check/lua.lua and check/python.lua cover. `\f` turns formatting on
-- save off and on.

-- The text of a file that has these lines.
local function text(lines)
  return table.concat(lines, '\n') .. '\n'
end

local untidy_yaml = { 'name:   check', 'items:', '    - one', '    -   two' }
local tidy_yaml = { 'name: check', 'items:', '  - one', '  - two' }

-- One file of each filetype that a program formats: what it is, the program,
-- the file, its filetype, its lines and the lines the program makes of them.
local formatted = {
  { 'a YAML', 'prettier', 'format/untidy.yaml', 'yaml', untidy_yaml, tidy_yaml },
  -- A workflow and the metadata of an action are YAML to Prettier.
  {
    'a GitHub workflow',
    'prettier',
    'format/.github/workflows/untidy.yml',
    'yaml.ghworkflow',
    untidy_yaml,
    tidy_yaml,
  },
  {
    'a GitHub action',
    'prettier',
    'format/.github/actions/untidy/action.yml',
    'yaml.ghaction',
    untidy_yaml,
    tidy_yaml,
  },
  {
    'an extensionless Ansible lint configuration',
    'prettier',
    'format/.ansible-lint',
    'yaml',
    { 'profile:   production' },
    { 'profile: production' },
  },
  {
    'a Markdown',
    'prettier',
    'format/untidy.md',
    'markdown',
    { '# Check', '', '*  one', '*  two' },
    { '# Check', '', '- one', '- two' },
  },
  {
    'a JSON',
    'prettier',
    'format/untidy.json',
    'json',
    { '{"name":"check",   "items":[1,2]}' },
    { '{ "name": "check", "items": [1, 2] }' },
  },
  {
    'a JSON-with-comments',
    'prettier',
    'format/untidy.jsonc',
    'jsonc',
    { '// A note.', '{"name":"check",   "items":[1,2]}' },
    { '// A note.', '{ "name": "check", "items": [1, 2] }' },
  },
  {
    'a shell',
    'shfmt',
    'format/untidy.sh',
    'sh',
    { '#!/bin/sh', 'echo   "one";echo "two"' },
    { '#!/bin/sh', 'echo "one"', 'echo "two"' },
  },
  -- Neovim gives a Bash file the filetype of a shell file.
  {
    'a Bash',
    'shfmt',
    'format/untidy.bash',
    'sh',
    { '#!/bin/bash', '[[ -n "$1" ]]&&echo   "$1"' },
    { '#!/bin/bash', '[[ -n "$1" ]] && echo "$1"' },
  },
  {
    'a TOML',
    'taplo',
    'format/untidy.toml',
    'toml',
    { 'name="check"', 'items=[1,2]' },
    { 'name = "check"', 'items = [1, 2]' },
  },
  {
    'a Terraform',
    'terraform',
    'format/untidy.tf',
    'terraform',
    { 'locals {', 'name="check"', '  longer_name = "x"', '}' },
    { 'locals {', '  name        = "check"', '  longer_name = "x"', '}' },
  },
  {
    'a Terraform variables',
    'terraform',
    'format/untidy.tfvars',
    'terraform-vars',
    { 'name="check"', 'longer_name   = "x"' },
    { 'name        = "check"', 'longer_name = "x"' },
  },
  -- No language server formats this one: a Packer file.
  {
    'an HCL',
    'terraform',
    'format/untidy.pkr.hcl',
    'hcl',
    { 'build {', 'sources=["source.null.check"]', '}' },
    { 'build {', '  sources = ["source.null.check"]', '}' },
  },
}

-- Half a second after a Terraform file is saved, the config has tflint look
-- at its folder. By then a later check is running, and what tflint has to
-- say is shown there. This one stands in for it: it notes beside itself that
-- it has run, and finds nothing.
local tflint_ran = '../format-tools/tflint.ran'
t.files({
  ['../format-tools/tflint'] = '#!/bin/sh\n: >> "$0.ran"\necho \'{"issues":[],"errors":[]}\'\n',
})

-- The filetypes whose files tflint is run for.
local linted = { 'terraform', 'terraform-vars' }

-- Whether the `terraform` on PATH runs. One that a version manager stands in
-- for is on PATH wherever the manager is, and runs only where the manager
-- finds its settings. tfenv looks for them in the config home, which is not
-- the usual one when the checks are run from a second checkout: see
-- check.lua. Asked once, for the three files that `terraform` formats.
local runs
local function terraform_runs()
  if runs == nil then
    runs = vim.system({ 'terraform', 'version' }):wait().code == 0
  end
  return runs
end

for _, case in ipairs(formatted) do
  local what, program, file, filetype, untidy, tidy = unpack(case)
  t.files({ [file] = text(untidy) })

  t.needs(program)
  t.check(('Saving %s file that is not formatted formats it'):format(what), function()
    if program == 'terraform' and not terraform_runs() then
      t.skip('terraform is on PATH and does not run')
    end
    if vim.list_contains(linted, filetype) then
      t.set(vim.env, 'PATH', t.path('../format-tools') .. ':' .. vim.env.PATH)
      vim.fn.delete(t.path(tflint_ran))
    end
    local buf = t.open(file)
    t.eq('the filetype', filetype, vim.bo[buf].filetype)
    t.save_gives(tidy)
    if vim.list_contains(linted, filetype) then
      -- The check ends only then: after it, the tflint on PATH is the real
      -- one again.
      t.wait('the stand-in for tflint to have run', function()
        return vim.uv.fs_stat(t.path(tflint_ran))
      end)
    end
  end)
end

-- Plain YAML, a workflow and the metadata of an action.
local unsaved = {
  'format/unsaved.yaml',
  'format/.github/workflows/unsaved.yaml',
  'format/.github/actions/unsaved/action.yaml',
}
for _, file in ipairs(unsaved) do
  t.files({ [file] = text(untidy_yaml) })
end

t.needs('prettier')
t.check('The format key formats a YAML buffer and leaves its file alone', function()
  for _, file in ipairs(unsaved) do
    local buf = t.open(file)
    t.keys('<leader>cf')
    t.eq('the text of the buffer of ' .. file, tidy_yaml, function()
      return t.lines(buf)
    end)
    t.eq('the text of ' .. file, untidy_yaml, vim.fn.readfile(t.path(file)))
    vim.cmd('silent edit!')
  end
end)

-- A second project, beside the first one, that has a prettier of its own.
-- This one stands in for it: it notes beside itself that it was started, and
-- hands over to the prettier on PATH.
t.files({
  ['../format-own-prettier/package.json'] = '{ "name": "check" }\n',
  ['../format-own-prettier/untidy.yaml'] = text(untidy_yaml),
  ['../format-own-prettier/node_modules/.bin/prettier'] = '#!/bin/sh\n: >> "$0.started"\nexec prettier "$@"\n',
})

t.check('A project with a prettier of its own in node_modules gets that one', function()
  t.open('../format-own-prettier/untidy.yaml')
  t.save_gives(tidy_yaml)
  local started = t.path('../format-own-prettier/node_modules/.bin/prettier.started')
  t.eq("whether the project's own prettier was started", true, vim.uv.fs_stat(started) ~= nil)
end)

t.files({
  ['format/missing.yaml'] = text(untidy_yaml),
  ['format/failing/node_modules/.bin/prettier'] = '#!/bin/sh\n: > "$0.started"\nexit 1\n',
  ['format/failing/check.yml'] = text(untidy_yaml),
})

t.check('Missing Prettier leaves YAML alone even with yamlls attached', function()
  t.need('yaml-language-server')
  local buf = t.open('format/missing.yaml')
  t.attached(buf, 'yamlls')
  t.set(vim.env, 'PATH', t.path_without('prettier'))
  local _, use_lsp = require('conform').list_formatters_to_run(buf)
  t.eq('language server formatting', false, use_lsp)
  t.save_gives(untidy_yaml)
end)

t.check('A failed project Prettier still allows a YAML write', function()
  t.open('format/failing/check.yml')
  vim.api.nvim_set_current_line('name:   changed')
  t.save_gives({ 'name:   changed', 'items:', '    - one', '    -   two' })
  t.eq(
    'Prettier tried',
    1,
    vim.fn.filereadable(t.path('format/failing/node_modules/.bin/prettier.started'))
  )
end)

-- Where a program is missing. No other check saves a JSON file without
-- prettier: conform says that a filetype has no formatter once.
t.files({ ['format/missing.json'] = '{"name":"check"}\n' })

t.needs()
t.check('Without prettier a JSON file is saved as it is, and Neovim says so once', function()
  t.set(vim.env, 'PATH', t.path_without('prettier'))
  t.open('format/missing.json')
  local said = t.notified()
  t.save_gives({ '{"name":"check"}' })
  t.idle()
  t.eq(
    'the notifications since the file was saved',
    { 'Formatters unavailable for json file' },
    said()
  )

  t.save_gives({ '{"name":"check"}' })
  t.idle()
  t.eq('the number of notifications after a second save', 1, #said())
end)

-- The switch. Each of these checks leaves formatting on save turned on.

-- Types `\f` and returns what Neovim says in answer.
local function press_switch()
  t.cleanup(function()
    vim.g.disable_autoformat = nil
  end)
  return t.answer('\\f')
end

local unsorted = { 'import sys', 'import os', '', 'print(os.name,sys.argv)' }

t.files({
  ['format/switched-key.yaml'] = text(untidy_yaml),
  ['format/switched-twice.yaml'] = text(untidy_yaml),
  ['format/switched-statusline.yaml'] = text(tidy_yaml),
  ['python/ruff.toml'] = 'line-length = 88\n',
  ['python/switched.py'] = text(unsorted),
})

t.check('The key for formatting on save says what it has done', function()
  t.eq('what the first press says', 'noautoformat', press_switch())
  t.eq('what the second press says', '  autoformat', press_switch())
end)

t.needs('prettier')
t.check('With formatting on save turned off, the format key still formats', function()
  local buf = t.open('format/switched-key.yaml')
  press_switch()
  t.keys('<leader>cf')
  t.eq('the text of the buffer', tidy_yaml, function()
    return t.lines(buf)
  end)
end)

t.needs('ruff')
t.check(
  'With formatting on save turned off, the imports of a Python file stay as they are',
  function()
    local buf = t.open('python/switched.py')
    local ruff = t.attached(buf, 'ruff')
    t.wait('ruff to offer formatting', function()
      return ruff:supports_method('textDocument/formatting', buf)
    end)
    press_switch()
    t.save_gives(unsorted)
  end
)

t.needs('prettier')
t.check('Formatting on save that is turned on again formats', function()
  t.open('format/switched-twice.yaml')
  press_switch()
  t.save_gives(untidy_yaml)
  press_switch()
  t.save_gives(tidy_yaml)
end)

t.needs()
t.check('The statusline says so while formatting on save is turned off', function()
  t.open('format/switched-statusline.yaml')
  local function marked()
    return t.statusline():find('noautoformat', 1, true) ~= nil
  end
  t.eq('whether the statusline has the mark at first', false, marked())
  press_switch()
  t.eq('whether it has the mark once formatting is off', true, marked)
  press_switch()
  t.eq('whether it has the mark once formatting is on again', false, marked)
end)

-- Ansible files. Saving formats them with prettier, as it does other YAML,
-- and the format key is still theirs: it has ansible-lint fix the file.

local untidy_playbook = {
  '---',
  '- name:   Set up the queue servers',
  '  hosts: queue',
  '  vars:',
  '      queue_ports: [5672,   15672]   # the broker and its console',
  '  tasks:',
  '      - name: Install the queue',
  '        ansible.builtin.package:',
  '            name: rabbitmq-server',
  '            state: present',
}
local tidy_playbook = {
  '---',
  '- name: Set up the queue servers',
  '  hosts: queue',
  '  vars:',
  '    queue_ports: [5672, 15672] # the broker and its console',
  '  tasks:',
  '    - name: Install the queue',
  '      ansible.builtin.package:',
  '        name: rabbitmq-server',
  '        state: present',
}

t.files({
  ['ansible/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['ansible/playbooks/untidy.yml'] = text(untidy_playbook),
  -- A project for the linter that is installed on this machine: it has no
  -- virtual environment, so the linter is the one on PATH.
  ['../format-ansible/.ansible-lint'] = '---\nprofile: production\n',
  ['../format-ansible/ansible.cfg'] = '[defaults]\n',
  ['../format-ansible/site.yml'] = text(untidy_playbook),
})

t.needs('prettier')
t.check('Saving an Ansible file that is not formatted formats it', function()
  local buf = t.open('ansible/playbooks/untidy.yml')
  t.eq('the filetype', 'yaml.ansible', vim.bo[buf].filetype)
  t.save_gives(tidy_playbook)
end)

t.needs('prettier', 'ansible-lint')
t.check('ansible-lint leaves an Ansible file as prettier formatted it', function()
  -- The linter keeps a cache below ANSIBLE_HOME: here in a folder of this
  -- run, which is removed with it.
  t.set(vim.env, 'ANSIBLE_HOME', t.path('../format-ansible-home'))
  local path = '../format-ansible/site.yml'
  local buf = t.open(path)
  local said = t.notified()
  t.save_gives(tidy_playbook)

  t.keys('<leader>cf')
  t.wait('the linter to have been started', function()
    return vim.uv.fs_stat(t.path('../format-ansible-home')) ~= nil
  end)
  t.wait('the linter to have ended', function()
    return vim.fn.executable('pgrep') == 0
      or vim.system({ 'pgrep', '-f', t.path(path) }):wait().code ~= 0
  end)
  t.idle()
  t.eq('the text of the buffer', tidy_playbook, t.lines(buf))
  t.eq('the text of the file', tidy_playbook, vim.fn.readfile(t.path(path)))
  t.eq('the notifications since the file was opened', {}, said())
end)

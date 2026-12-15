local t = ...

-- A repository in actions/, one folder below the top of the project.
t.files({ ['actions/.git/HEAD'] = 'ref: refs/heads/main\n' })

-- Adds the files, and a check that each of them opens with this filetype.
local function opens_as(filetype, name, files)
  t.files(files)
  t.check(name, function()
    for path in vim.spairs(files) do
      t.eq('the filetype of ' .. path, filetype, vim.bo[t.open(path)].filetype)
    end
  end)
end

opens_as('yaml.ghworkflow', 'A file directly in .github/workflows is a workflow', {
  ['actions/.github/workflows/ci.yml'] = 'on: push\n',
  ['actions/.github/workflows/release.yaml'] = 'on: workflow_call\n',
  ['actions/.github/workflows/empty.yml'] = '',
  ['actions/.github/workflows/action.yml'] = 'on: push\n',
})

opens_as('yaml', 'Other YAML below .github stays plain YAML', {
  ['actions/.github/workflows/data/matrix.yml'] = 'on: push\n',
  ['actions/.github/dependabot.yml'] = 'version: 2\n',
})

-- Action metadata where GitHub looks for it: at the top of a repository and
-- below .github/actions. There the name is enough, so a new file is one too.
opens_as('yaml.ghaction', 'action.yml in a conventional place is action metadata', {
  ['actions/action.yml'] = '',
  ['actions/.github/actions/setup/action.yaml'] = '',
  ['actions/.github/actions/deploy/staging/action.yml'] = 'name: Deploy\n',
})

t.check('New workflows and actions are recognised before their first save', function()
  for path, filetype in pairs({
    ['actions/.github/workflows/new.yaml'] = 'yaml.ghworkflow',
    ['actions/.github/actions/new/action.yml'] = 'yaml.ghaction',
    ['actions/action.yaml'] = 'yaml.ghaction',
    ['../actions-new/action.yaml'] = 'yaml',
  }) do
    t.eq('what there is of ' .. path, nil, vim.uv.fs_stat(t.path(path)))
    t.eq('the filetype of ' .. path, filetype, vim.bo[t.open(path)].filetype)
  end
end)

opens_as('yaml', 'Other files beside action metadata stay plain YAML', {
  ['actions/.github/actions/setup/inputs.yml'] = 'name: Setup\n',
  ['actions/config.yml'] = 'name: Setup\n',
})

-- An action.yml anywhere else is told by what every action has: a top-level
-- `runs` that says what the action is run with.
local composite = [[
name: Greet
description: Greets someone
inputs:
  who:
    description: Whom to greet
    default: World
runs:
  using: composite
  steps:
    - run: echo "Hello ${{ inputs.who }}"
      shell: bash
]]

t.check('An action.yml elsewhere is action metadata when it says what runs it', function()
  t.parsers('yaml')
  for path, filetype in pairs({
    ['actions/tools/greet/action.yml'] = 'yaml.ghaction',
    ['actions/tools/node/action.yaml'] = 'yaml.ghaction',
    ['actions/tools/docker/action.yml'] = 'yaml.ghaction',
    ['actions/tools/settings/action.yml'] = 'yaml',
    ['actions/tools/nested/action.yml'] = 'yaml',
    ['actions/tools/blank/action.yaml'] = 'yaml',
    ['actions/tools/broken/action.yml'] = 'yaml',
  }) do
    t.eq('the filetype of ' .. path, filetype, vim.bo[t.open(path)].filetype)
  end
end)

t.files({
  ['actions/tools/greet/action.yml'] = composite,
  ['actions/tools/node/action.yaml'] = [[
---
# A JavaScript action.
name: Node
description: Runs a script
runs:
  using: node24
  main: dist/index.js
]],
  ['actions/tools/docker/action.yml'] = [[
name: Docker
description: Runs a container
runs:
  using: docker
  image: Dockerfile
]],
  ['actions/tools/settings/action.yml'] = 'runs: 3\nusing: composite\n',
  ['actions/tools/nested/action.yml'] = 'job:\n  runs:\n    using: composite\n',
  ['actions/tools/blank/action.yaml'] = '',
  ['actions/tools/broken/action.yml'] = 'runs:\n  using: [composite\n',
})

-- A repository with ansible.cfg at its top, where everything is Ansible that
-- is not something else: a workflow, the metadata of an action. A task file
-- that happens to be named action.yml is still a task file.
t.files({
  ['mixed/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['mixed/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
})

opens_as('yaml.ghworkflow', 'A workflow below ansible.cfg is a workflow', {
  ['mixed/.github/workflows/lint.yaml'] = 'on: push\n',
})

t.check('Action metadata below ansible.cfg is action metadata', function()
  t.parsers('yaml')
  for _, path in ipairs({ 'mixed/action.yml', 'mixed/deploy/action.yml' }) do
    t.eq('the filetype of ' .. path, 'yaml.ghaction', vim.bo[t.open(path)].filetype)
  end
end)

t.files({
  ['mixed/action.yml'] = '',
  ['mixed/deploy/action.yml'] = composite,
})

opens_as('yaml.ansible', 'Other YAML below ansible.cfg is still Ansible beside actions', {
  ['mixed/site.yml'] = '---\n',
  ['mixed/deploy/vars.yml'] = '---\n',
  ['mixed/roles/web/tasks/main.yml'] = '---\n',
  ['mixed/roles/web/tasks/action.yml'] = '---\n- name: Act\n  ansible.builtin.ping:\n',
})

t.files({ ['actions/README.md'] = '# Actions\n' })

t.check('Nothing is kept about a file that is neither a workflow nor an action', function()
  for _, path in ipairs({ 'actions/README.md', 'actions/config.yml', 'mixed/site.yml' }) do
    local buf = t.open(path)
    -- What `:let b:` lists for the file.
    local kept = vim.tbl_filter(function(name)
      return name:find('filetype') ~= nil
    end, vim.tbl_keys(vim.fn.getbufvar(buf, '')))
    t.eq('what is kept about the filetype of ' .. path, {}, kept)
  end
end)

-- Replaces the text of the current buffer and saves it. Returns the filetype
-- that the buffer has then.
local function save_as(text)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(text, '\n'))
  vim.cmd('silent write')
  return vim.bo.filetype
end

local settings = 'name: Draft\n'
local broken = 'runs:\n  using: [composite\n'

t.files({ ['actions/tools/draft/action.yml'] = settings })

t.check('Saving decides again what an action.yml is, and broken text decides nothing', function()
  t.parsers('yaml')
  t.set(vim.g, 'disable_autoformat', true)
  t.open('actions/tools/draft/action.yml')
  t.eq('the filetype at first', 'yaml', vim.bo.filetype)
  t.eq('the filetype once it says what runs it', 'yaml.ghaction', save_as(composite))
  t.eq('the filetype of an action with broken text', 'yaml.ghaction', save_as(broken))
  t.eq('the filetype once it is an action no more', 'yaml', save_as(settings))
  t.eq('the filetype of other YAML with broken text', 'yaml', save_as(broken))
end)

t.check('Text that is first saved as a workflow or an action becomes one', function()
  t.set(vim.g, 'disable_autoformat', true)
  for path, filetype in pairs({
    ['../actions-saved/.github/workflows/saved.yml'] = 'yaml.ghworkflow',
    ['../actions-saved/.github/actions/saved/action.yml'] = 'yaml.ghaction',
  }) do
    -- A buffer without a name, which is YAML because it was said to be.
    vim.cmd.enew()
    vim.cmd('setlocal filetype=yaml')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'name: Saved' })
    vim.cmd('silent write ++p ' .. vim.fn.fnameescape(t.path(path)))
    t.eq('the filetype of ' .. path, filetype, vim.bo.filetype)
  end
end)

-- Gives the current buffer another name, as `:file` and `:saveas` do. Returns
-- the filetype that the buffer has then.
local function rename(path)
  vim.cmd.file(vim.fn.fnameescape(t.path(path)))
  return vim.bo.filetype
end

t.files({
  ['actions/notes/checks.yml'] = 'on: push\n',
  ['actions/tools/renamed/action.yml'] = composite,
  ['mixed/moved.yml'] = '---\n',
})

t.check('Renaming a file decides again what it is', function()
  t.parsers('yaml')
  t.open('actions/notes/checks.yml')
  t.eq('the filetype at first', 'yaml', vim.bo.filetype)
  t.eq('as a workflow', 'yaml.ghworkflow', rename('actions/.github/workflows/checks.yml'))
  -- Neovim knows no filetype for this name, and the text is still YAML.
  t.eq(
    'as a workflow that is put aside',
    'yaml',
    rename('actions/.github/workflows/checks.yml.off')
  )
  t.eq('as a workflow again', 'yaml.ghworkflow', rename('actions/.github/workflows/checks.yml'))
  t.eq('as a file below the workflows', 'yaml', rename('actions/.github/workflows/old/checks.yml'))
  t.eq('as a workflow once more', 'yaml.ghworkflow', rename('actions/.github/workflows/checks.yml'))
  t.eq('as a file of another kind', 'text', rename('actions/notes/checks.txt'))

  t.open('actions/tools/renamed/action.yml')
  t.eq('the filetype of the action at first', 'yaml.ghaction', vim.bo.filetype)
  t.eq('under a name that no action has', 'yaml', rename('actions/tools/renamed/metadata.yml'))
  t.eq('as an action again', 'yaml.ghaction', rename('actions/tools/renamed/action.yaml'))

  -- The format key of an Ansible file is its own, and goes with the filetype.
  local function format_key()
    return vim.fn.maparg('<leader>cf', 'n', false, true).desc
  end
  local usual = format_key()
  t.open('mixed/moved.yml')
  t.eq('the filetype of the Ansible file at first', 'yaml.ansible', vim.bo.filetype)
  t.eq('the format key of the Ansible file', 'Fix with ansible-lint', format_key())
  t.eq('as a workflow', 'yaml.ghworkflow', rename('mixed/.github/workflows/moved.yml'))
  t.eq('the format key of the workflow', usual, format_key())
  t.eq('as an Ansible file again', 'yaml.ansible', rename('mixed/moved.yaml'))
  t.eq('the format key of the Ansible file again', 'Fix with ansible-lint', format_key())
end)

t.files({
  ['actions/tools/chosen/action.yml'] = settings,
  ['actions/tools/chosen-broken/action.yml'] = broken,
  ['actions/.github/actions/chosen/action.yml'] = composite,
  ['actions/.github/workflows/chosen.yml'] = 'on: push\n',
})

t.check('A filetype that was chosen by hand outlasts saving and renaming', function()
  t.parsers('yaml')
  t.set(vim.g, 'disable_autoformat', true)
  local function choose(path, filetype)
    t.open(path)
    vim.cmd('setlocal filetype=' .. filetype)
  end

  choose('actions/tools/chosen/action.yml', 'yaml.ghaction')
  t.eq('other YAML that was made an action', 'yaml.ghaction', save_as(settings .. 'author: Me\n'))

  -- Text that says nothing about what the file is does not unmake the choice.
  choose('actions/tools/chosen-broken/action.yml', 'yaml.ghaction')
  t.eq('broken YAML that was made an action', 'yaml.ghaction', save_as(settings))

  -- A playbook can be named action.yml as well.
  choose('actions/.github/actions/chosen/action.yml', 'yaml.ansible')
  t.eq('an action that was made Ansible', 'yaml.ansible', save_as('- hosts: all\n'))
  t.eq(
    'the same under another name',
    'yaml.ansible',
    rename('actions/.github/actions/chosen/action.yaml')
  )

  choose('actions/.github/workflows/chosen.yml', 'yaml')
  t.eq(
    'a workflow that was made plain YAML',
    'yaml',
    rename('actions/.github/workflows/chosen.yaml')
  )

  -- Opening the file again is how the choice is given up.
  vim.cmd('silent write | edit')
  t.eq('the workflow opened again', 'yaml.ghworkflow', vim.bo.filetype)
end)

-- The same text as a workflow, as the metadata of an action and as plain
-- YAML, for the check that edits all three.
local job = [[
---
build:
  enabled: true
  steps:
    - checkout
    - test
]]
t.files({
  ['actions/.github/workflows/edited.yml'] = job,
  ['actions/.github/actions/edited/action.yml'] = job,
  ['actions/edited.yml'] = job,
})

-- Opens a file and returns what the editor does with its text: how the first
-- key is highlighted, where the folds are, and what the lines are after one
-- is commented out with `gcc` and one is opened with `o` below a key. The
-- file is not saved, and the buffer is left as it was.
local function yaml_behaviour(path, filetype)
  local buf = t.open(path)
  t.eq('the filetype of ' .. path, filetype, vim.bo[buf].filetype)

  local seen = {}
  vim.cmd.redraw()
  seen.highlights = t.highlights(buf, 'build', 'yaml')
  seen.folds = vim.tbl_map(vim.fn.foldlevel, vim.fn.range(1, vim.api.nvim_buf_line_count(buf)))

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  vim.cmd('normal gcc')
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  vim.cmd('normal otimeout: 5')
  seen.lines = t.lines(buf)
  vim.cmd('silent edit!')
  return seen
end

t.check('Workflows and actions are highlighted, folded, commented and indented as YAML', function()
  t.parsers('yaml')
  local plain = yaml_behaviour('actions/edited.yml', 'yaml')
  t.eq('the lines of plain YAML after editing', {
    '---',
    'build:',
    '  timeout: 5',
    '  # enabled: true',
    '  steps:',
    '    - checkout',
    '    - test',
  }, plain.lines)
  t.eq('whether a key of plain YAML is highlighted', true, #plain.highlights > 0)
  t.eq('whether plain YAML has folds', true, math.max(unpack(plain.folds)) > 0)

  local workflow = yaml_behaviour('actions/.github/workflows/edited.yml', 'yaml.ghworkflow')
  t.eq('the workflow, compared with the same text as plain YAML', plain, workflow)
  local metadata = yaml_behaviour('actions/.github/actions/edited/action.yml', 'yaml.ghaction')
  t.eq('the action, compared with the same text as plain YAML', plain, metadata)
end)

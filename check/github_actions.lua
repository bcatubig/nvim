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

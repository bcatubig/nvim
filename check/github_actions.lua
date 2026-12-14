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

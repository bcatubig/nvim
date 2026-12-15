local t = ...

-- The repositories of check/github_actions.lua, with a workflow and the
-- actions it uses in the first one.
local action = [[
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

t.files({
  ['actions/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['actions/.github/workflows/greet.yml'] = [[
name: Greet
on: push
jobs:
  greet:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ./tools/greet
]],
  ['actions/.github/actions/greet/action.yml'] = action,
  -- An action by its place alone: the file is empty.
  ['actions/action.yml'] = '',
  ['actions/tools/greet/action.yml'] = action,
  ['mixed/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['mixed/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['mixed/.github/workflows/lint.yaml'] = 'on: push\n',
  -- A linked worktree of the first repository, inside it: .git is a file.
  ['actions/worktrees/next/.git'] = 'gitdir: ../../.git/worktrees/next\n',
  ['actions/worktrees/next/.github/workflows/greet.yml'] = 'on: push\n',
})

local name = 'gh_actions_ls'

-- The number of language servers of each of these names that a buffer has.
local function servers(buf, ...)
  local count = {}
  for _, server in ipairs({ ... }) do
    count[server] = #vim.lsp.get_clients({ bufnr = buf, name = server })
  end
  return count
end

-- Opens a file and waits for GitHub's language server. Fails if the buffer
-- has two of them, or a server for other YAML.
local function open(path)
  local buf = t.open(path)
  local client = t.attached(buf, name)
  t.eq(
    'the language servers of ' .. path,
    { gh_actions_ls = 1, yamlls = 0, ansiblels = 0 },
    servers(buf, name, 'yamlls', 'ansiblels')
  )
  return client, buf
end

-- A repository of its own, beside the project, opened where the server is
-- missing. The server stays turned on in a Neovim that is running when
-- Mason's copy is removed.
t.files({
  ['../actions-no-server/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['../actions-no-server/.github/workflows/ci.yml'] = 'on: push\n',
  ['../actions-no-server/action.yml'] = action,
})

t.check("Without GitHub's language server workflows and actions open without a message", function()
  local said = t.notified()
  t.set(vim.env, 'PATH', t.path_without('gh-actions-language-server'))
  for path, filetype in pairs({
    ['../actions-no-server/.github/workflows/ci.yml'] = 'yaml.ghworkflow',
    ['../actions-no-server/action.yml'] = 'yaml.ghaction',
  }) do
    local buf = t.open(path)
    -- A server is started a moment after its file is opened, and a message
    -- is shown a moment after it is made.
    t.idle()
    t.idle()
    t.eq('the filetype of ' .. path, filetype, vim.bo[buf].filetype)
    t.eq('the language servers of ' .. path, { gh_actions_ls = 0 }, servers(buf, name))
  end
  t.eq('the notifications since the files were opened', {}, said())
end)

t.needs('gh-actions-language-server')

t.check("Workflows and actions share GitHub's language server within a repository", function()
  t.parsers('yaml')
  local client = open('actions/.github/workflows/greet.yml')
  t.eq('where the server was started', t.path('actions'), client.root_dir)
  for _, path in ipairs({
    'actions/.github/actions/greet/action.yml',
    'actions/action.yml',
    'actions/tools/greet/action.yml',
  }) do
    t.eq('the server of ' .. path, client.id, open(path).id)
  end
  for _, repository in ipairs({
    { 'mixed', 'mixed/.github/workflows/lint.yaml' },
    { 'actions/worktrees/next', 'actions/worktrees/next/.github/workflows/greet.yml' },
  }) do
    local root, path = unpack(repository)
    local other = open(path)
    t.eq('whether ' .. root .. ' has the same server', false, other.id == client.id)
    t.eq('where the server of ' .. root .. ' was started', t.path(root), other.root_dir)
  end
end)

-- The floating windows that show this text.
local function floats_showing(text)
  return vim.tbl_filter(function(win)
    local shown = table.concat(t.lines(vim.api.nvim_win_get_buf(win)), '\n')
    return vim.api.nvim_win_get_config(win).relative ~= '' and shown:find(text, 1, true) ~= nil
  end, vim.api.nvim_list_wins())
end

-- Puts the cursor on the first place where `text` is and presses K. Fails
-- unless the documentation that is shown then has `expected` in it.
local function hover_shows(text, expected)
  vim.fn.search(text, 'cw')
  t.keys('K')
  -- The window is closed whatever comes of the check: with it open, the
  -- next K would move the cursor into it.
  t.cleanup(function()
    vim.iter(floats_showing('')):each(function(win)
      vim.api.nvim_win_close(win, true)
    end)
  end)
  local shown = t.wait(('the documentation of %s to show "%s"'):format(text, expected), function()
    local wins = floats_showing(expected)
    return wins[1] and wins
  end)
  vim.iter(shown):each(function(win)
    vim.api.nvim_win_close(win, true)
  end)
end

-- A workflow with two mistakes in it, and an input that its action lacks.
t.files({
  ['actions/.github/workflows/mistaken.yml'] = [[
name: Mistaken
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: ./tools/greet
        with:
          nobody: Nobody
      - run: echo "${{ github.shaa }}"
        shel: bash
]],
})

t.check('A workflow has diagnostics, documentation and completion', function()
  -- The server needs no account: it is not to ask the GitHub CLI for one,
  -- or the person at the keyboard.
  t.forbid_tools('gh')
  local said = t.notified()
  local _, buf = open('actions/.github/workflows/mistaken.yml')
  t.wait_message(buf, "Unexpected value 'shel'")
  t.wait_message(buf, 'Context access might be invalid: shaa')
  -- The server is told nothing of the repository, so it does not know the
  -- inputs of an action in it. actionlint does, and says so once a workflow
  -- or an action of the repository has been saved.
  local of_input = vim.tbl_filter(function(item)
    return item.source ~= 'actionlint'
  end, t.diagnostics(buf, { text = 'nobody' }))
  t.eq('what the server says of the input', {}, of_input)

  hover_shows('runs-on', 'type of machine')
  t.eq('a property of a context', 'sha', t.complete('10Gf.lcw<C-Space>', 'sha'))
  t.eq('a key of a job', 'timeout-minutes', t.complete('5Gotimeout', 'timeout-minutes'))
  t.eq('the lines with what was chosen', {
    '    timeout-minutes: ',
    '      - run: echo "${{ github.sha }}"',
  }, { t.lines(buf)[6], t.lines(buf)[11] })
  vim.cmd('silent edit!')
  t.eq('the notifications since the workflow was opened', {}, said())
end)

-- A composite action with two mistakes in it, outside the folders that hold
-- workflows and actions by convention.
t.files({
  ['actions/tools/mistaken/action.yml'] = [[
name: Mistaken
description: Greets someone
inputs:
  who:
    description: Whom to greet
    default: World
runs:
  using: composite
  steps:
    - run: echo "Hello ${{ inputs.who }}"
colour: red
]],
})

t.check('A composite action has diagnostics, documentation and completion', function()
  t.parsers('yaml')
  local _, buf = open('actions/tools/mistaken/action.yml')
  -- What only the metadata of an action has to have, and may not have.
  t.wait_message(buf, 'Required property is missing: shell')
  t.wait_message(buf, "Unexpected value 'colour'")
  -- A workflow may not have `runs`, and has to have jobs.
  t.eq('what the server says of `runs`', {}, t.diagnostics(buf, { text = "'runs'" }))
  t.eq('what the server says of jobs', {}, t.diagnostics(buf, { text = 'jobs' }))

  hover_shows('using', 'runtime used to execute the action')
  hover_shows('inputs.who', 'inputs')
  -- The line of the step is given another input, and gets the same one.
  t.eq('an input in a step', 'who', t.complete('10Gf.lcw<C-Space>', 'who'))
  t.eq('a top-level key', 'branding', t.complete('Gobrand', 'branding'))
  t.eq('the lines with what was chosen', {
    '    - run: echo "Hello ${{ inputs.who }}"',
    'branding:',
  }, { t.lines(buf)[10], vim.trim(t.lines(buf)[12]) })
  vim.cmd('silent edit!')
end)

-- An action.yml that is not an action yet, where only its text can say so.
local draft = 'name: Draft\ncolour: red\n'
t.files({ ['actions/tools/draft-server/action.yml'] = draft })

-- Replaces the text of the current buffer and saves it.
local function save_as(text)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(text, '\n'))
  vim.cmd('silent write')
end

t.check('A file that becomes an action changes its language server, and back', function()
  t.need('yaml-language-server')
  t.parsers('yaml')
  t.set(vim.g, 'disable_autoformat', true)
  local buf = t.open('actions/tools/draft-server/action.yml')
  t.attached(buf, 'yamlls')
  t.eq('the servers of other YAML', { gh_actions_ls = 0, yamlls = 1 }, servers(buf, name, 'yamlls'))

  save_as(draft .. 'runs:\n  using: composite\n  steps: []\n')
  local client = t.attached(buf, name)
  t.eq('the servers of the action', { gh_actions_ls = 1, yamlls = 0 }, servers(buf, name, 'yamlls'))
  t.wait_message(buf, "Unexpected value 'colour'")

  -- Saving again starts nothing.
  local running = #vim.lsp.get_clients({ name = name })
  for _ = 1, 3 do
    vim.cmd('silent write')
    t.idle()
  end
  t.eq('the servers of the action after more saves', { gh_actions_ls = 1 }, servers(buf, name))
  t.eq('the server of the action after more saves', client.id, t.attached(buf, name).id)
  t.eq('the number of servers that are running', running, #vim.lsp.get_clients({ name = name }))

  save_as(draft)
  t.attached(buf, 'yamlls')
  t.eq(
    'the servers of other YAML again',
    { gh_actions_ls = 0, yamlls = 1 },
    servers(buf, name, 'yamlls')
  )
  t.eq('what is left of what the server found', {}, t.diagnostics(buf, { text = 'colour' }))

  -- A new name does what new text does.
  vim.cmd.file(vim.fn.fnameescape(t.path('actions/.github/workflows/draft-server.yml')))
  t.attached(buf, name)
  t.eq(
    'the servers of the workflow',
    { gh_actions_ls = 1, yamlls = 0 },
    servers(buf, name, 'yamlls')
  )
  -- Under a name that is no workflow's, the workflow's server goes as well.
  vim.cmd.file(vim.fn.fnameescape(t.path('actions/.github/workflows/draft-server.yml.off')))
  t.attached(buf, 'yamlls')
  t.eq(
    'the servers of a workflow that is put aside',
    { gh_actions_ls = 0, yamlls = 1 },
    servers(buf, name, 'yamlls')
  )
  vim.cmd.file(vim.fn.fnameescape(t.path('actions/.github/workflows/draft-server.yml')))
  t.attached(buf, name)
  vim.cmd.file(vim.fn.fnameescape(t.path('actions/tools/draft-server/settings.yml')))
  t.attached(buf, 'yamlls')
  t.eq(
    'the servers under its last name',
    { gh_actions_ls = 0, yamlls = 1 },
    servers(buf, name, 'yamlls')
  )
end)

t.files({
  ['yaml/basic.yaml'] = 'key: value\n',
  ['mixed/site.yml'] = '---\n',
  ['mixed/action.yml'] = '',
})

t.check('The servers of other YAML and of Ansible leave workflows and actions alone', function()
  t.need('yaml-language-server')
  t.need('ansible-language-server')
  local paths = {
    'actions/.github/workflows/greet.yml',
    'actions/tools/greet/action.yml',
    'mixed/.github/workflows/lint.yaml',
    'mixed/action.yml',
  }
  local bufs = vim.tbl_map(t.open, paths)
  -- Neovim gives a file to its servers in the order the files are opened. So
  -- once files that are opened last have their servers, the others have
  -- theirs.
  t.attached(t.open('yaml/basic.yaml'), 'yamlls')
  t.attached(t.open('mixed/site.yml'), 'ansiblels')
  for i, path in ipairs(paths) do
    t.eq(
      'the language servers of ' .. path,
      { gh_actions_ls = 1, yamlls = 0, ansiblels = 0 },
      servers(bufs[i], name, 'yamlls', 'ansiblels')
    )
  end
end)

-- Run before the other checks open their files and start language servers.
local t = ...

-- What only YAML and GitHub Actions need is loaded when a file calls for it.
-- The checks for that come first, and in this order: each looks at what
-- Neovim has loaded so far, which every file that is opened adds to.

-- What has been loaded of the parts that only YAML, workflows and actions
-- need: the catalog of schemas, and what runs yamllint and actionlint.
local function loaded()
  return vim.tbl_filter(function(name)
    return package.loaded[name] ~= nil
  end, { 'schemastore', 'config.yamllint', 'config.actionlint' })
end

-- The number of language servers of each of these names that are running,
-- for one buffer or for all.
local function servers(buf, ...)
  local count = {}
  for _, name in ipairs({ ... }) do
    count[name] = #vim.lsp.get_clients({ bufnr = buf, name = name })
  end
  return count
end

t.check('Neovim starts without anything that only YAML or GitHub Actions need', function()
  t.eq('what is loaded', {}, loaded())
  t.eq(
    'the language servers that are running',
    { yamlls = 0, gh_actions_ls = 0, ansiblels = 0 },
    servers(nil, 'yamlls', 'gh_actions_ls', 'ansiblels')
  )
end)

-- A repository with a workflow and with rules for yamllint, so that both
-- actionlint and yamllint have something to check in it. It is beside the
-- project, as the other folders of these checks are.
local repo = '../on-demand'
local workflow = [[
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: make
]]
t.files({
  [repo .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [repo .. '/.yamllint'] = 'rules:\n  truthy: enable\n',
  [repo .. '/.github/workflows/ci.yml'] = workflow,
  [repo .. '/notes.txt'] = 'To do\n',
})

-- Opens a file, types a line at its end and saves it, without formatting.
-- Neovim's working directory follows the repository of a file that is
-- opened, and is put back when the check ends.
local function change(path)
  t.set(vim.g, 'disable_autoformat', true)
  local project = vim.fn.getcwd()
  t.cleanup(function()
    -- It follows a moment after the file is opened.
    t.idle()
    vim.fn.chdir(project)
  end)
  local buf = t.open(path)
  t.keys('Go# more<Esc>')
  vim.cmd('silent write')
  return buf
end

t.check('A text file beside a workflow is changed and saved without loading more', function()
  -- Counts the times a file's repository is looked for, which is a walk up
  -- its folders that only a workflow or an action is to cost.
  local actions = require('config.github_actions')
  local root, looked = actions.root, 0
  t.set(actions, 'root', function(...)
    looked = looked + 1
    return root(...)
  end)
  local buf = change(repo .. '/notes.txt')
  t.eq('the filetype', 'text', vim.bo[buf].filetype)
  t.eq('the times its repository was looked for', 0, looked)
  -- Without what runs them, neither linter was started or is about to be.
  t.eq('what is loaded', {}, loaded())
  t.eq(
    'the language servers that are running',
    { yamlls = 0, gh_actions_ls = 0 },
    servers(nil, 'yamlls', 'gh_actions_ls')
  )
end)

t.files({
  -- Ansible, by the folder it is in.
  [repo .. '/playbooks/site.yml'] = '---\n- hosts: localhost\n  tasks: []\n',
  [repo .. '/settings.yaml'] = 'colour: blue\n',
})

t.check('An Ansible file beside a workflow is changed and saved without loading more', function()
  local buf = change(repo .. '/playbooks/site.yml')
  t.eq('the filetype', 'yaml.ansible', vim.bo[buf].filetype)
  t.eq('what is loaded', {}, loaded())
end)

t.check("Other YAML has its own language server, and Ansible neither that nor GitHub's", function()
  t.need('yaml-language-server')
  t.need('gh-actions-language-server')
  local playbook = t.open(repo .. '/playbooks/site.yml')
  local settings = change(repo .. '/settings.yaml')
  t.attached(settings, 'yamlls')
  -- The catalog of schemas and what runs yamllint, and nothing of workflows.
  t.eq('what is loaded', { 'schemastore', 'config.yamllint' }, loaded())
  -- The three files are of one repository, for which a server is started
  -- once. So when the file that is opened last has its server, a file that
  -- was opened before it and were to have that server has it too.
  local ci = t.open(repo .. '/.github/workflows/ci.yml')
  t.attached(ci, 'gh_actions_ls')
  for what, file in pairs({
    ['other YAML'] = { settings, { yamlls = 1, gh_actions_ls = 0 } },
    ['an Ansible file'] = { playbook, { yamlls = 0, gh_actions_ls = 0 } },
    ['a workflow'] = { ci, { yamlls = 0, gh_actions_ls = 1 } },
  }) do
    local buf, expected = unpack(file)
    t.eq('the language servers of ' .. what, expected, servers(buf, 'yamlls', 'gh_actions_ls'))
  end
end)

-- Stand-ins for actionlint and yamllint. Each notes the repository it was
-- run in, and reports one finding in the workflow of that repository, by
-- which its run is seen to have ended.
local bin = '../on-demand-bin'
-- A second repository. A save in it starts both linters, and when they have
-- ended there, a run that was started before them in the first repository
-- has had the time to note itself.
local control = '../on-demand-control'
t.files({
  [bin .. '/actionlint'] = [=[#!/bin/sh
echo "actionlint in $(basename "$PWD")" >> "$CHECK_LINT_LOG"
echo '[{"filepath":".github/workflows/ci.yml","line":1,"column":1,"end_column":2,"kind":"control","message":"checked"}]'
exit 1
]=],
  [bin .. '/yamllint'] = [=[#!/bin/sh
for file do :; done
echo "yamllint in $(basename "$PWD")" >> "$CHECK_LINT_LOG"
echo "$file:1:1: [warning] checked (control)"
]=],
  [control .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [control .. '/.yamllint'] = 'rules:\n  truthy: enable\n',
  [control .. '/.github/workflows/ci.yml'] = workflow,
  -- Not the metadata of an action as it stands, and not where one is
  -- looked for by its name alone.
  [repo .. '/tools/build/action.yml'] = 'name: Build\n',
})

-- Puts the stand-ins first on PATH until the check ends, and takes away
-- then what they reported. Returns a function that returns the runs they
-- have noted, sorted.
local function linters()
  local log = vim.fn.tempname()
  t.set(vim.env, 'CHECK_LINT_LOG', log)
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  t.cleanup(function()
    for _, item in ipairs(vim.diagnostic.get(nil)) do
      if item.code == 'control' then
        vim.diagnostic.reset(item.namespace, item.bufnr)
      end
    end
  end)
  return function()
    local runs = vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
    table.sort(runs)
    return runs
  end
end

-- Saves the workflow of a repository and waits until both linters have
-- reported on it.
local function save_workflow(repository)
  local buf = change(repository .. '/.github/workflows/ci.yml')
  t.eq(
    'the linters that have checked the workflow that was saved',
    { 'actionlint', 'yamllint' },
    function()
      local sources = vim.tbl_map(function(item)
        return item.source
      end, t.diagnostics(buf, { code = 'control' }))
      table.sort(sources)
      return sources
    end
  )
end

-- Types keys into the current buffer. Neovim says that the text has changed
-- and the cursor has moved when it comes to wait for the next key, and for
-- the keys of a check it never waits: they reach it together. So that is
-- said here, as it is after each key that a person types.
local function type_keys(keys)
  t.keys(keys)
  vim.api.nvim_exec_autocmds({ 'TextChangedI', 'CursorMovedI', 'TextChanged', 'CursorMoved' }, {})
end

t.check('Typing in a workflow or an action checks nothing, and decides nothing again', function()
  t.parsers('yaml')
  local runs = linters()
  local ci = t.open(repo .. '/.github/workflows/ci.yml')
  type_keys('Go# more<Esc>')
  local action = t.open(repo .. '/tools/build/action.yml')
  t.cleanup(function()
    for _, buf in ipairs({ ci, action }) do
      vim.api.nvim_buf_call(buf, function()
        vim.cmd('silent edit!')
      end)
    end
  end)
  t.eq('the filetype of a file that is named as an action is', 'yaml', vim.bo[action].filetype)
  type_keys('Goruns:<CR>  using: node20<Esc>')
  t.eq('its text', { 'name: Build', 'runs:', '  using: node20' }, t.lines(action))
  -- The text now says that it is one, and the file is given its filetype
  -- when it is saved.
  t.eq('what it would be opened as', 'yaml.ghaction', vim.filetype.match({ buf = action }))
  t.eq('its filetype', 'yaml', vim.bo[action].filetype)

  save_workflow(control)
  t.eq(
    'the runs of the linters',
    { 'actionlint in on-demand-control', 'yamllint in on-demand-control' },
    runs()
  )
  t.eq('its filetype', 'yaml', vim.bo[action].filetype)
end)

-- A third repository, whose files the next check changes.
local unwatched = '../on-demand-unwatched'
t.files({
  [unwatched .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [unwatched .. '/.yamllint'] = 'rules:\n  truthy: enable\n',
  [unwatched .. '/.github/workflows/ci.yml'] = workflow,
  [unwatched .. '/.github/workflows/release.yml'] = workflow,
  [unwatched .. '/.github/actions/tool/action.yml'] = 'name: Tool\ndescription: A tool\n',
  [unwatched .. '/notes.txt'] = 'To do\n',
})

-- The files and directories that Neovim is told of when they change.
local function watched()
  local paths = {}
  vim.uv.walk(function(handle)
    local kind = vim.uv.handle_get_type(handle)
    if (kind == 'fs_event' or kind == 'fs_poll') and handle:is_active() then
      paths[#paths + 1] = handle:getpath()
    end
  end)
  return paths
end

t.check('Nothing watches a repository for changes to its workflows and actions', function()
  linters()
  -- Neovim itself watches each file that is opened, of whatever kind, for
  -- changes that are made to it elsewhere.
  local opened = {
    unwatched .. '/notes.txt',
    unwatched .. '/.github/workflows/ci.yml',
    unwatched .. '/.github/actions/tool/action.yml',
  }
  vim.iter(opened):each(change)
  save_workflow(unwatched)
  local root = t.path(unwatched)
  -- What a watch for workflows would be on: the repository, or something
  -- in its .github other than the two files that are opened.
  local others = vim.tbl_filter(function(path)
    local ours = path == root or vim.startswith(path, root .. '/.github')
    return ours and not vim.list_contains(vim.tbl_map(t.path, opened), path)
  end, watched())
  t.eq('what is watched besides the files that are opened', {}, others)
end)

-- Stand-ins for the programs that fetch things from the network. They give
-- no answer: each waits until the check has ended.
local offline = '../on-demand-offline/bin'
local silent = [=[#!/bin/sh
while [ ! -e "$CHECK_NETWORK_BACK" ]; do sleep 0.05; done
]=]
t.files({
  [offline .. '/curl'] = silent,
  [offline .. '/wget'] = silent,
  [offline .. '/gh'] = silent,
  [offline .. '/npm'] = silent,
})

t.check('Neovim starts on a workflow while the network gives no answer', function()
  local back = vim.fn.tempname()
  t.cleanup(function()
    vim.fn.writefile({}, back)
  end)
  -- A second Neovim, which starts as this one did, with this config. It
  -- says what the file is once it has started, and that it never does if
  -- starting waits for an answer. Its data directory holds this one's
  -- plugins and nothing else, so what it finds missing and sets out to
  -- install does not get in the way of what this one is installing.
  local data = t.path('../on-demand-offline/data')
  local site = vim.fs.joinpath(data, 'nvim', 'site')
  vim.fn.mkdir(site, 'p')
  local plugins = vim.fs.joinpath(vim.fn.stdpath('data'), 'site', 'pack')
  assert(vim.uv.fs_symlink(plugins, vim.fs.joinpath(site, 'pack')))
  local neovim = vim.system({
    vim.v.progpath,
    '--headless',
    '-c',
    'lua io.stdout:write(vim.bo.filetype)',
    '-c',
    'qall!',
    t.path(repo .. '/.github/workflows/ci.yml'),
  }, {
    text = true,
    env = {
      PATH = t.path(offline) .. ':' .. vim.env.PATH,
      CHECK_NETWORK_BACK = back,
      XDG_DATA_HOME = data,
      XDG_STATE_HOME = t.path('../on-demand-offline/state'),
    },
  })
  local result = neovim:wait(30000)
  t.eq('how Neovim ended', { code = 0, signal = 0 }, { code = result.code, signal = result.signal })
  t.eq('what it says the file is', 'yaml.ghworkflow', result.stdout)
end)

t.files({
  ['tf-nav/main.tf'] = [[
variable "region_code" {
  type = string
}
output "zone" {
  value = var.region_code
}
]],
})

t.check('The rename and code action keys say what they do', function()
  t.eq('rename', 'Rename symbol', vim.fn.maparg('<leader>cr', 'n', false, true).desc)
  for _, mode in ipairs({ 'n', 'x' }) do
    t.eq(
      'code actions in ' .. mode,
      'Code action',
      vim.fn.maparg('<leader>ca', mode, false, true).desc
    )
  end
end)

-- The prefix waits for another key. Read the hints while it waits, then
-- dismiss them even when the expected window never appeared.
local function hints(prefix, retained)
  local api = vim.api
  local lines
  t.idle()
  vim.schedule(function()
    vim.wait(5000, function()
      for _, win in ipairs(api.nvim_list_wins()) do
        if api.nvim_win_get_config(win).relative ~= '' then
          local text = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, -1, false)
          if table.concat(text, '\n'):find(retained, 1, true) then
            lines = text
            return true
          end
        end
      end
    end, 50)
    api.nvim_input('<Esc>')
  end)
  api.nvim_feedkeys(vim.keycode(prefix), 'mx!', false)
  return assert(lines, 'missing hints for ' .. retained)
end

t.check('Key hints show Git, the conflict keys and the format switch', function()
  t.open('tf-nav/main.tf')
  hints('<leader>', '+Git')
  -- The conflict keys are named in every buffer, with a conflict or without.
  hints('<leader>g', '+Conflict')
  hints('\\', 'Toggle format on save')
end)

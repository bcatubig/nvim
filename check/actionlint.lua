local t = ...
local severity = vim.diagnostic.severity
local bin = '../actionlint-bin'

-- A stand-in for actionlint. It notes how it was run in the directory it was
-- run in, and reports what that directory's `findings.json` held when it
-- started. Where there is a file `slow` it takes that file away and goes on
-- only once there is a file `release`, even if it is told to stop. Where
-- there is a file `broken` it fails as actionlint does.
t.files({
  [bin .. '/actionlint'] = [=[#!/bin/sh
echo "$*" >> actionlint.args
found=$(cat findings.json 2>/dev/null)
if [ -e slow ]; then
  trap '' TERM
  rm slow
  touch started
  while [ ! -e release ]; do sleep 0.05; done
  rm release
  touch finished
fi
if [ -e broken ]; then
  echo 'could not parse config file ".github/actionlint.yaml"' >&2
  echo 'yaml: line 1: did not find expected key' >&2
  exit 3
fi
echo "${found:-[]}"
test -z "$found"
]=],
})

-- Undoes at the end of a check what it would leave to the checks after it:
-- what actionlint found, and Neovim's working directory, which follows the
-- repository of the file that is opened.
local function tidy_at_end()
  local project = vim.fn.getcwd()
  t.cleanup(function()
    -- The working directory follows a file a moment after it is opened.
    t.idle()
    vim.fn.chdir(project)
    for _, item in ipairs(vim.diagnostic.get(nil)) do
      if item.source == 'actionlint' then
        vim.diagnostic.reset(item.namespace, item.bufnr)
      end
    end
  end)
end

local function tools()
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  tidy_at_end()
end

-- What the stand-in reports for a repository from now on: a list of
-- { workflow, line, column, last column, rule, message }, counted as
-- actionlint counts them, from 1.
local function report(repo, findings)
  local items = vim.tbl_map(function(finding)
    local name, line, column, end_column, kind, message = unpack(finding)
    return {
      filepath = '.github/workflows/' .. name,
      line = line,
      column = column,
      end_column = end_column,
      kind = kind,
      message = message,
    }
  end, findings)
  vim.fn.writefile({ vim.json.encode(items) }, t.path(repo .. '/findings.json'))
end

-- Opens a file of a repository and takes Neovim out of the repository
-- again, which it went to with the file: actionlint must find the repository
-- wherever Neovim is.
local function open_from_outside(repo, path)
  local buf = t.open(path)
  t.eq('the working directory', t.path(repo), vim.fn.getcwd)
  vim.fn.chdir(t.path(''))
  return buf
end

local function workflow(repo, name)
  return repo .. '/.github/workflows/' .. name
end

-- The buffer of a file, which the file has once it was opened or has
-- findings.
local function buffer(path)
  local buf = vim.fn.bufnr(t.path(path))
  return buf ~= -1 and buf or nil
end

-- What actionlint found in a file, as { line, column, rule } from 0.
local function findings(path)
  local buf = buffer(path)
  local found = buf and t.diagnostics(buf, { source = 'actionlint' }) or {}
  table.sort(found, function(a, b)
    return a.lnum < b.lnum
  end)
  return vim.tbl_map(function(item)
    return { item.lnum, item.col, item.code }
  end, found)
end

-- Makes a file that the stand-in looks for, and waits for one that it makes.
local function mark(repo, name)
  vim.fn.writefile({}, t.path(repo .. '/' .. name))
end

local function wait_for(repo, name)
  t.wait(name, function()
    return vim.fn.filereadable(t.path(repo .. '/' .. name)) == 1
  end)
  vim.fn.delete(t.path(repo .. '/' .. name))
end

local function runs(repo)
  local log = t.path(repo .. '/actionlint.args')
  return vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
end

local reusable = [[
on:
  workflow_call:
    inputs:
      target:
        type: string
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - run: echo deploying
]]
local caller = [[
on: push
jobs:
  call:
    uses: ./.github/workflows/reuse.yml
    with:
      target: production
]]

local once = '../actionlint-once'
t.files({
  [once .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [once .. '/.github/actions/tool/action.yml'] = 'name: Tool\ndescription: A tool\n',
  [workflow(once, 'reuse.yml')] = reusable,
  [workflow(once, 'caller.yml')] = caller,
})

t.check('Saving an action and a workflow checks the workflows of their repository once', function()
  tools()
  report(once, { { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  -- Three saves, of an action and of a workflow, each from a working
  -- directory that is not the repository.
  local tool = open_from_outside(once, once .. '/.github/actions/tool/action.yml')
  t.eq('the filetype of the action', 'yaml.ghaction', vim.bo[tool].filetype)
  vim.cmd('silent write')
  open_from_outside(once, workflow(once, 'reuse.yml'))
  vim.cmd('silent write')
  vim.cmd('silent write')

  t.eq('the finding in the caller', { { 5, 6, 'workflow-call' } }, function()
    return findings(workflow(once, 'caller.yml'))
  end)
  local buf = assert(buffer(workflow(once, 'caller.yml')))
  t.eq('the caller was opened', false, vim.api.nvim_buf_is_loaded(buf))
  local found = t.diagnostics(buf, { source = 'actionlint' })[1]
  t.eq('its end', { 5, 12 }, { found.end_lnum, found.end_col })
  t.eq('its severity', severity.ERROR, found.severity)
  t.eq('its message', 'input "target" is not defined', found.message)
  -- What `Space s d` lists.
  t.eq(
    'the findings of the workspace',
    { buf },
    vim.tbl_map(function(item)
      return item.bufnr
    end, vim.diagnostic.get(nil, { namespace = found.namespace }))
  )
  -- No file is named, so actionlint looks for the workflows itself.
  t.eq('how actionlint was run', { '-format {{json .}}' }, runs(once))
end)

local repair = '../actionlint-repair'
t.files({
  [repair .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(repair, 'reuse.yml')] = reusable,
  [workflow(repair, 'caller.yml')] = caller,
  [workflow(repair, 'other.yml')] = caller,
})

t.check('A run that finds less clears what was repaired, and a clean one everything', function()
  tools()
  report(repair, {
    { 'caller.yml', 4, 11, 39, 'workflow-call', 'input "target" is required' },
    { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' },
    -- Text that is not YAML is reported without a column.
    { 'other.yml', 6, 0, 0, 'syntax-check', 'could not parse as YAML' },
  })
  t.open(workflow(repair, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq(
    'two findings in one workflow',
    { { 3, 10, 'workflow-call' }, { 5, 6, 'workflow-call' } },
    function()
      return findings(workflow(repair, 'caller.yml'))
    end
  )
  t.eq('one in the other', { { 5, 0, 'syntax-check' } }, findings(workflow(repair, 'other.yml')))

  report(repair, { { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  vim.cmd('silent write')
  t.eq('the other workflow is repaired', {}, function()
    return findings(workflow(repair, 'other.yml'))
  end)
  t.eq(
    'one finding is left',
    { { 5, 6, 'workflow-call' } },
    findings(workflow(repair, 'caller.yml'))
  )

  report(repair, {})
  vim.cmd('silent write')
  t.eq('everything is repaired', {}, function()
    return findings(workflow(repair, 'caller.yml'))
  end)
end)

-- A repository with a linked worktree and three repositories inside it: one
-- with workflows of its own, one without a workflow directory, and one whose
-- workflow directory holds no workflow. And a workflow outside any repository.
local outer = '../actionlint-roots'
local linked = outer .. '/worktree'
local inner = outer .. '/vendor/inner'
local bare = outer .. '/vendor/bare'
local empty = outer .. '/vendor/empty'
local action = 'name: Tool\ndescription: A tool\nruns:\n  using: composite\n  steps: []\n'
t.files({
  [outer .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(outer, 'ci.yml')] = caller,
  [linked .. '/.git'] = 'gitdir: ../.git/worktrees/worktree\n',
  [workflow(linked, 'ci.yml')] = caller,
  [inner .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(inner, 'ci.yml')] = caller,
  [bare .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [bare .. '/action.yml'] = action,
  [empty .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [empty .. '/action.yml'] = action,
  [empty .. '/.github/workflows/README.md'] = '# Workflows\n',
  [workflow('../actionlint-nowhere', 'ci.yml')] = caller,
})

t.check('A repository is checked by itself, and only if it has workflows', function()
  tools()
  local notified = t.notified()
  for _, repo in ipairs({ outer, linked, inner }) do
    report(repo, { { 'ci.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  end
  local function save(path, filetype)
    local buf = t.open(path)
    t.eq('the filetype of ' .. path, filetype, vim.bo[buf].filetype)
    vim.cmd('silent write')
  end
  local function wait_finding(repo)
    t.eq('the finding in ' .. repo, { { 5, 6, 'workflow-call' } }, function()
      return findings(workflow(repo, 'ci.yml'))
    end)
  end

  -- actionlint would take these three for part of the repository around them.
  save(bare .. '/action.yml', 'yaml.ghaction')
  save(empty .. '/action.yml', 'yaml.ghaction')
  save(workflow('../actionlint-nowhere', 'ci.yml'), 'yaml.ghworkflow')
  save(workflow(linked, 'ci.yml'), 'yaml.ghworkflow')
  wait_finding(linked)
  save(workflow(inner, 'ci.yml'), 'yaml.ghworkflow')
  wait_finding(inner)
  t.eq('runs in the linked worktree', 1, #runs(linked))
  t.eq('runs in the repository inside', 1, #runs(inner))
  for _, repo in ipairs({ outer, bare, empty, '../actionlint-nowhere' }) do
    t.eq('runs in ' .. repo, {}, runs(repo))
  end
  t.eq('findings in the repository around them', {}, findings(workflow(outer, 'ci.yml')))

  save(workflow(outer, 'ci.yml'), 'yaml.ghworkflow')
  wait_finding(outer)
  -- A clean run in one of them clears nothing in the others.
  report(linked, {})
  save(workflow(linked, 'ci.yml'), 'yaml.ghworkflow')
  t.eq('the linked worktree is repaired', {}, function()
    return findings(workflow(linked, 'ci.yml'))
  end)
  wait_finding(outer)
  wait_finding(inner)
  t.eq('runs in each', { 1, 2, 1 }, { #runs(outer), #runs(linked), #runs(inner) })
  t.eq('messages', {}, notified())
end)

local race = '../actionlint-race'
local beside = '../actionlint-race-beside'
for _, repo in ipairs({ race, beside }) do
  t.files({
    [repo .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
    [workflow(repo, 'reuse.yml')] = reusable,
    [workflow(repo, 'caller.yml')] = caller,
  })
end

t.check('A run that ends after a later one has ended changes nothing', function()
  tools()
  t.cleanup(function()
    mark(race, 'release')
  end)
  local function found()
    return findings(workflow(race, 'caller.yml'))
  end
  report(race, { { 'caller.yml', 4, 11, 39, 'workflow-call', 'input "target" is required' } })
  t.open(workflow(race, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq('the first finding', { { 3, 10, 'workflow-call' } }, found)

  report(race, { { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  mark(race, 'slow')
  vim.cmd('silent write')
  wait_for(race, 'started')
  report(race, {})
  vim.cmd('silent write')
  t.eq('the repair', {}, found)
  mark(race, 'release')
  wait_for(race, 'finished')
  -- By the end of a run that starts now, in another repository, Neovim has
  -- seen the slow one end.
  report(beside, { { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  t.open(workflow(beside, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq('the finding in the other repository', { { 5, 6, 'workflow-call' } }, function()
    return findings(workflow(beside, 'caller.yml'))
  end)
  t.eq('what the slow run found', {}, found())
  t.eq('runs', 3, #runs(race))
end)

local failing = '../actionlint-failing'
t.files({
  [failing .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(failing, 'reuse.yml')] = reusable,
  [workflow(failing, 'caller.yml')] = caller,
})

t.check(
  'A run that fails says so and clears nothing, and a missing actionlint is silent',
  function()
    local without = t.path_without('actionlint')
    tools()
    local notified = t.notified()
    local function found()
      return findings(workflow(failing, 'caller.yml'))
    end
    local finding = { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' }
    report(failing, { finding })
    t.open(workflow(failing, 'reuse.yml'))
    vim.cmd('silent write')
    t.eq('the finding', { { 5, 6, 'workflow-call' } }, found)

    -- Each failed run says so: with nothing found before it, nothing else
    -- tells it from a clean one.
    local message = 'actionlint (actionlint-failing) failed (3): '
      .. 'could not parse config file ".github/actionlint.yaml"'
    mark(failing, 'broken')
    for count = 1, 2 do
      vim.cmd('silent write')
      t.eq('messages after failure ' .. count, vim.fn['repeat']({ message }, count), notified)
      t.eq('the finding after failure ' .. count, { { 5, 6, 'workflow-call' } }, found())
    end

    vim.fn.delete(t.path(failing .. '/broken'))
    report(failing, {})
    vim.cmd('silent write')
    t.eq('the repair', {}, found)

    report(failing, { finding })
    vim.cmd('silent write')
    t.eq('the finding again', { { 5, 6, 'workflow-call' } }, found)
    t.set(vim.env, 'PATH', without)
    vim.cmd('silent write')
    t.eq('the finding without actionlint', {}, found)
    t.eq('messages in the end', { message, message }, notified())
  end
)

local unsaved = '../actionlint-unsaved'
t.files({
  [unsaved .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(unsaved, 'reuse.yml')] = reusable,
  [workflow(unsaved, 'caller.yml')] = caller,
  [workflow(unsaved, 'other.yml')] = caller,
})

t.check('A workflow with unsaved changes keeps its findings until it is saved', function()
  tools()
  t.cleanup(function()
    mark(unsaved, 'release')
    vim.cmd('silent! edit!')
  end)
  local notified = t.notified()
  local function found()
    return findings(workflow(unsaved, 'caller.yml'))
  end
  report(unsaved, { { 'caller.yml', 4, 11, 39, 'workflow-call', 'input "target" is required' } })
  local buf = t.open(workflow(unsaved, 'caller.yml'))
  t.open(workflow(unsaved, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq('the first finding', { { 3, 10, 'workflow-call' } }, found)

  -- The caller is changed while the next run is under way. That run no
  -- longer finds what the caller shows, and finds something else in it.
  local later = {
    { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' },
    { 'other.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' },
  }
  report(unsaved, later)
  mark(unsaved, 'slow')
  vim.cmd('silent write')
  wait_for(unsaved, 'started')
  vim.api.nvim_buf_set_lines(buf, -1, -1, false, { '# Not saved yet' })
  mark(unsaved, 'release')
  t.eq('what the run found elsewhere', { { 5, 6, 'workflow-call' } }, function()
    return findings(workflow(unsaved, 'other.yml'))
  end)
  t.eq('the findings of the changed caller', { { 3, 10, 'workflow-call' } }, found())
  t.eq('runs so far', 2, #runs(unsaved))

  vim.api.nvim_set_current_buf(buf)
  vim.cmd('silent write')
  t.eq('the findings of the saved caller', { { 5, 6, 'workflow-call' } }, found)
  t.eq('runs', 3, #runs(unsaved))
  t.eq('messages', {}, notified())
end)

local moved = '../actionlint-moved'
t.files({
  [moved .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(moved, 'reuse.yml')] = reusable,
  [workflow(moved, 'caller.yml')] = caller,
  [workflow(moved, 'removed.yml')] = caller,
})

t.check('A workflow that is removed or renamed loses the findings of its old file', function()
  tools()
  local function finding(name)
    return { name, 6, 7, 12, 'workflow-call', 'input "target" is not defined' }
  end
  report(moved, { finding('caller.yml'), finding('removed.yml') })
  local buf = t.open(workflow(moved, 'caller.yml'))
  local function found()
    return #t.diagnostics(buf, { source = 'actionlint' })
  end
  t.open(workflow(moved, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq('findings in the caller', 1, found)
  t.eq('findings in the other workflow', 1, #findings(workflow(moved, 'removed.yml')))

  -- Removed outside Neovim, so the next run finds nothing in it.
  vim.fn.delete(t.path(workflow(moved, 'removed.yml')))
  report(moved, { finding('caller.yml') })
  vim.cmd('silent write')
  t.eq('findings in the removed workflow', {}, function()
    return findings(workflow(moved, 'removed.yml'))
  end)
  t.eq('findings in the caller after that', 1, found())

  vim.api.nvim_set_current_buf(buf)
  vim.cmd.file(vim.fn.fnameescape(t.path(workflow(moved, 'renamed.yml'))))
  t.eq('findings under the new name, before a run', 0, found())
  report(moved, { finding('renamed.yml') })
  vim.cmd('silent write')
  t.eq('findings under the new name, after a run', 1, found)
end)

-- Scripts as actionlint gives them to ShellCheck: a block that keeps its
-- lines, a script on the line of its key, a block whose lines are joined,
-- and a block that starts with an empty line.
local scripts = '../actionlint-scripts'
t.files({
  [scripts .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(scripts, 'reuse.yml')] = reusable,
  [workflow(scripts, 'shell.yml')] = [[
on: push
jobs:
  script:
    runs-on: ubuntu-latest
    steps:
      - name: Block
        run: |
          echo "héllo"
          if true; then
            echo "é" $UNQUOTED
          fi
      - run: echo $INLINE
      - run: >
          echo folded
          $FOLDED
      - run: |-

          echo $AFTER_BLANK
]],
})

t.check('What ShellCheck finds in a script is shown on the line of the script', function()
  tools()
  local function shell(line, position)
    local message =
      'shellcheck reported issue in this script: SC2086:%s: Double quote to prevent globbing'
    return { 'shell.yml', line, 9, 12, 'shellcheck', message:format(position) }
  end
  -- Where actionlint reports them: at the `run` of each step, with the place
  -- in the script, counted in characters from 1, in the message.
  report(scripts, {
    shell(7, 'info:3:12'),
    shell(12, 'warning:1:6'),
    shell(13, 'error:1:13'),
    shell(16, 'style:2:6'),
  })
  local function found()
    local buf = buffer(workflow(scripts, 'shell.yml'))
    return vim.tbl_map(function(item)
      return { item.lnum, item.col, item.severity, item.code }
    end, buf and t.diagnostics(buf, { source = 'actionlint' }) or {})
  end
  local expected = {
    -- In a block: on the line of the script, at the byte of the character.
    { 9, 22, severity.INFO, 'shellcheck' },
    -- On the line of the key, and where lines are joined: at the key.
    { 11, 8, severity.WARN, 'shellcheck' },
    { 12, 8, severity.ERROR, 'shellcheck' },
    { 17, 15, severity.HINT, 'shellcheck' },
  }

  -- Read from the file while the workflow is not opened, and from its
  -- buffer once it is.
  t.open(workflow(scripts, 'reuse.yml'))
  vim.cmd('silent write')
  t.eq('the findings in the unopened workflow', expected, found)
  t.eq(
    'the workflow was opened',
    false,
    vim.api.nvim_buf_is_loaded(buffer(workflow(scripts, 'shell.yml')))
  )
  t.open(workflow(scripts, 'shell.yml'))
  vim.diagnostic.reset(nil, 0)
  vim.cmd('silent write')
  t.eq('the findings in the opened workflow', expected, found)
end)

-- From here on actionlint is the real one: a workflow that uses an action
-- and a reusable workflow of its repository.
local real = '../actionlint-real'
t.files({
  [real .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [real .. '/.github/actions/greet/action.yml'] = [[
name: Greet
description: Says hello
inputs:
  whom:
    description: Who to greet
    required: true
runs:
  using: composite
  steps:
    - run: echo "Hello, $WHOM"
      shell: bash
      env:
        WHOM: ${{ inputs.whom }}
]],
  [workflow(real, 'reuse.yml')] = reusable,
  [workflow(real, 'ci.yml')] = [[
name: CI
on: push
jobs:
  greet:
    runs-on: ubuntu-latest
    steps:
      - uses: ./.github/actions/greet
        with:
          whom: world
  deploy:
    needs: greet
    uses: ./.github/workflows/reuse.yml
    with:
      target: production
]],
})

t.needs('actionlint')

t.check('With formatting off, a renamed input and a job cycle show in the workflow', function()
  t.set(vim.g, 'disable_autoformat', true)
  tidy_at_end()
  local notified = t.notified()
  local function found()
    return findings(workflow(real, 'ci.yml'))
  end
  -- Changes one line of the current buffer and saves it.
  local function change(line, text)
    vim.api.nvim_buf_set_lines(0, line, line + 1, false, { text })
    vim.cmd('silent write')
  end

  -- An input of the action: the workflow passes one that is gone, and not
  -- the one that is required now.
  local buf = t.open(real .. '/.github/actions/greet/action.yml')
  t.eq('the filetype of the action', 'yaml.ghaction', vim.bo[buf].filetype)
  change(3, '  name:')
  t.eq('the findings for the action', { { 6, 14, 'action' }, { 8, 10, 'action' } }, found)
  local ci = assert(buffer(workflow(real, 'ci.yml')))
  t.eq('the workflow was opened', false, vim.api.nvim_buf_is_loaded(ci))
  t.eq('the findings in the action itself', {}, t.diagnostics(buf, { source = 'actionlint' }))
  local items = t.diagnostics(ci, { source = 'actionlint', severity = severity.ERROR })
  table.sort(items, function(a, b)
    return a.lnum < b.lnum
  end)
  t.eq('what is missing', true, items[1].message:find('missing input "name"', 1, true) ~= nil)
  t.eq(
    'what is unknown',
    true,
    items[2].message:find('input "whom" is not defined', 1, true) ~= nil
  )
  -- actionlint marks the key with its colon.
  t.eq('the end of the unknown input', 15, items[2].end_col)
  -- The list of all diagnostics has the workflow, which is not opened.
  t.cleanup(function()
    t.keys('<Esc>')
  end)
  t.keys('<leader>sdmissing input')
  t.eq('the finding is in the list', true, function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local list = vim.api.nvim_win_get_buf(win)
      if vim.bo[list].filetype == 'TelescopeResults' then
        -- A row is the place, the message and the file.
        return vim.iter(vim.api.nvim_buf_get_lines(list, 0, -1, false)):any(function(row)
          return row:find('7:15 .*missing input "name".*workflows/ci%.yml$') ~= nil
        end)
      end
    end
  end)
  t.keys('<Esc>')
  change(3, '  whom:')
  t.eq('the findings once the action is repaired', {}, found)

  -- An input of the reusable workflow.
  t.open(workflow(real, 'reuse.yml'))
  change(3, '      environment:')
  t.eq('the findings for the reusable workflow', { { 13, 6, 'workflow-call' } }, found)
  change(3, '      target:')
  t.eq('the findings once the reusable workflow is repaired', {}, found)

  -- Two jobs that wait for each other.
  t.open(workflow(real, 'ci.yml'))
  vim.api.nvim_buf_set_lines(0, 4, 4, false, { '    needs: deploy' })
  vim.cmd('silent write')
  t.eq('the finding for the cycle', { { 3, 2, 'job-needs' } }, found)
  vim.api.nvim_buf_set_lines(0, 4, 5, false, {})
  vim.cmd('silent write')
  t.eq('the findings once the cycle is repaired', {}, found)
  t.eq('messages', {}, notified())
end)

-- A repository whose settings tell actionlint to pass over one of the two
-- things it finds, and a linked worktree of it without settings.
local settings = '../actionlint-settings'
local needs = [[
name: CI
on: push
jobs:
  first:
    runs-on: ubuntu-latest
    needs: nothing
    steps:
      - run: echo first
  second:
    runs-on: ubuntu-latest
    needs: nowhere
    steps:
      - run: echo second
]]
t.files({
  [settings .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [settings .. '/.github/actionlint.yaml'] = [[
paths:
  .github/workflows/*.yml:
    ignore:
      - needs job "nothing"
]],
  [workflow(settings, 'ci.yml')] = needs,
  [settings .. '/tree/.git'] = 'gitdir: ../.git/worktrees/tree\n',
  [workflow(settings .. '/tree', 'ci.yml')] = needs,
})

t.check('actionlint follows the settings of the repository that a workflow is in', function()
  tidy_at_end()
  -- The settings name workflows from the top of the repository, which need
  -- not be where Neovim is.
  open_from_outside(settings, workflow(settings, 'ci.yml'))
  vim.cmd('silent write')
  t.eq('the findings in the repository', { { 8, 2, 'job-needs' } }, function()
    return findings(workflow(settings, 'ci.yml'))
  end)
  t.open(workflow(settings .. '/tree', 'ci.yml'))
  vim.cmd('silent write')
  t.eq(
    'the findings in its linked worktree',
    { { 3, 2, 'job-needs' }, { 8, 2, 'job-needs' } },
    function()
      return findings(workflow(settings .. '/tree', 'ci.yml'))
    end
  )
  t.eq('the findings in the repository after that', 1, #findings(workflow(settings, 'ci.yml')))
end)

local shell = '../actionlint-shell'
t.files({
  [shell .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [workflow(shell, 'ci.yml')] = [[
name: CI
on: push
jobs:
  script:
    runs-on: ubuntu-latest
    needs: nothing
    steps:
      - name: Block
        run: |
          echo "héllo"
          if true; then
            echo "é" $UNQUOTED
          fi
      - run: echo $INLINE
]],
})

t.check('actionlint checks scripts with ShellCheck, and without it checks the rest', function()
  t.need('shellcheck')
  tidy_at_end()
  local notified = t.notified()
  local function found()
    local buf = buffer(workflow(shell, 'ci.yml'))
    local items = buf and t.diagnostics(buf, { source = 'actionlint' }) or {}
    table.sort(items, function(a, b)
      return a.lnum < b.lnum
    end)
    return vim.tbl_map(function(item)
      return { item.lnum, item.col, item.severity, item.code }
    end, items)
  end
  local buf = t.open(workflow(shell, 'ci.yml'))
  vim.cmd('silent write')
  t.eq('the findings with ShellCheck', {
    { 3, 2, severity.ERROR, 'job-needs' },
    { 11, 22, severity.INFO, 'shellcheck' },
    { 13, 8, severity.INFO, 'shellcheck' },
  }, found)
  t.eq('the rule of ShellCheck', true, t.diagnostics(buf, { text = 'SC2086:info:3:12' })[1] ~= nil)

  t.set(vim.env, 'PATH', t.path_without('shellcheck'))
  vim.cmd('silent write')
  t.eq('the findings without ShellCheck', { { 3, 2, severity.ERROR, 'job-needs' } }, found)
  t.eq('messages', {}, notified())
end)

-- A stand-in for yamllint that finds something on the line where actionlint
-- and the language server each find something too.
local others = '../actionlint-others'
t.files({
  [others .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [others .. '/.yamllint'] = 'rules:\n  truthy: enable\n',
  [workflow(others, 'ci.yml')] = [[
name: CI
on: push
jobs:
  script:
    runs-on: ubuntu-latest
    needs: nothing
    steps:
      - run: echo checked
]],
  ['../actionlint-yamllint/yamllint'] = [=[#!/bin/sh
for file do :; done
echo "$file:4:3: [warning] found by yamllint (control)"
]=],
})

t.check('actionlint leaves what the language server and yamllint find as it is', function()
  t.need('gh-actions-language-server')
  tidy_at_end()
  t.set(vim.env, 'PATH', t.path('../actionlint-yamllint') .. ':' .. vim.env.PATH)
  local buf = t.open(workflow(others, 'ci.yml'))
  -- Who found something on the line of the job. The language server names
  -- no source.
  local function on_job_line()
    local sources = {}
    for _, item in ipairs(vim.diagnostic.get(buf, { lnum = 3 })) do
      sources[#sources + 1] = item.source or 'language server'
    end
    table.sort(sources)
    return sources
  end
  t.attached(buf, 'gh_actions_ls')
  t.eq('found before a save', { 'language server' }, on_job_line)
  vim.cmd('silent write')
  t.eq('found after a save', { 'actionlint', 'language server', 'yamllint' }, on_job_line)

  -- The language server follows the text, and actionlint the file.
  vim.api.nvim_buf_set_lines(buf, 5, 6, false, {})
  t.eq('found after the repair, before a save', { 'actionlint', 'yamllint' }, on_job_line)
  vim.cmd('silent write')
  t.eq('found after the repair is saved', { 'yamllint' }, on_job_line)
end)

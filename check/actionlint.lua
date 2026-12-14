local t = ...
local severity = vim.diagnostic.severity
local bin = '../actionlint-bin'

-- A stand-in for actionlint. It notes how it was run in the directory it was
-- run in, and reports what that directory's `findings.json` held when it
-- started. Where there is a file `slow` it takes that file away and goes on
-- only once there is a file `release`, even if it is told to stop.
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
echo "${found:-[]}"
test -z "$found"
]=],
})

local function tools()
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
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
  [workflow(once, 'reuse.yml')] = reusable,
  [workflow(once, 'caller.yml')] = caller,
})

t.check('Saving a workflow checks all workflows of its repository, in one run', function()
  tools()
  report(once, { { 'caller.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' } })
  t.open(workflow(once, 'reuse.yml'))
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
    { 'other.yml', 6, 7, 12, 'workflow-call', 'input "target" is not defined' },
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
  t.eq('one in the other', { { 5, 6, 'workflow-call' } }, findings(workflow(repair, 'other.yml')))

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

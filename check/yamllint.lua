local t = ...

local rules = 'rules:\n  truthy: enable\n'
t.files({
  ['yaml/.yamllint'] = rules,
  ['yaml/stale.yml'] = 'enabled: yes\n',
  ['yaml/root.yml'] = 'enabled: yes\n',
  ['yaml/nested/.yamllint.yaml'] = [[
ignore-from-file: .ignored
rules:
  key-duplicates: enable
]],
  ['yaml/nested/.ignored'] = '/sub/generated.yml\n',
  ['yaml/nested/sub/data.yaml'] = 'enabled: yes\nenabled: no\n',
  ['yaml/nested/sub/generated.yml'] = 'enabled: yes\nenabled: no\n',
  ['yaml/nested/repo/.git'] = 'gitdir: ../.git\n',
  ['yaml/nested/repo/plain.yml'] = 'enabled: yes\n',
  ['../yaml-other/.yamllint.yml'] = 'rules:\n  document-start: enable\n',
  ['../yaml-other/lint.yml'] = 'key: value\n',
  ['yaml/control.yml'] = 'enabled: true\n',
  ['../yaml-watch/yamllint'] = [[#!/bin/sh
for file do :; done
echo "$file" >> "$CHECK_YAML_LOG"
echo "$file:1:1: [warning] lint completed (control)"
]],
  ['yaml/playbooks/site.yml'] = '---\n- hosts: localhost\n',
})

local function findings(buf)
  return vim.tbl_filter(function(item)
    return item.source == 'yamllint'
  end, vim.diagnostic.get(buf))
end

local function wait_finding(buf, what)
  return t.wait(what .. ' in ' .. vim.api.nvim_buf_get_name(buf), function()
    return findings(buf)[1]
  end)
end

local function save(path)
  local buf = t.open(path)
  vim.cmd('silent write')
  return buf
end

t.check(
  'With formatting off, yamllint follows the nearest project rules and clears fixes',
  function()
    t.need('yamllint')
    t.set(vim.g, 'disable_autoformat', true)
    local first = save('yaml/root.yml')
    local nested = save('yaml/nested/sub/data.yaml')
    local second = save('../yaml-other/lint.yml')
    t.eq('first project', 'truthy', wait_finding(first, 'first project finding').code)
    local duplicate = wait_finding(nested, 'nested project finding')
    t.eq('nested configuration', 'key-duplicates', duplicate.code)
    t.eq('line', 1, duplicate.lnum)
    t.eq('duplicate key severity', vim.diagnostic.severity.ERROR, duplicate.severity)
    t.eq('second project', 'document-start', wait_finding(second, 'second project finding').code)
    vim.api.nvim_buf_set_lines(second, 0, 0, false, { '---' })
    vim.cmd('silent write')
    t.eq('fixed', {}, function()
      return findings(second)
    end)
    t.eq('other buffers unaffected', 'truthy', wait_finding(first, 'unaffected finding').code)
  end
)

t.check('Relative yamllint exclusions take effect on the next save', function()
  t.need('yamllint')
  local ignore = t.path('yaml/nested/.ignored')
  vim.fn.writefile({}, ignore)
  local buf = save('yaml/nested/sub/generated.yml')
  wait_finding(buf, 'initial finding')
  vim.fn.writefile({ '/sub/generated.yml' }, ignore)
  vim.cmd('silent write')
  t.eq('ignored', {}, function()
    return findings(buf)
  end)
end)

t.check('yamllint skips Ansible and stops at an unconfigured worktree root', function()
  t.set(vim.g, 'disable_autoformat', true)
  t.set(vim.env, 'PATH', t.path('../yaml-watch') .. ':' .. vim.env.PATH)
  t.set(vim.env, 'CHECK_YAML_LOG', t.path('yaml/invocations'))
  t.set(vim.env, 'YAMLLINT_CONFIG_FILE', t.path('yaml/.yamllint'))
  save('yaml/nested/repo/plain.yml')
  local buf = save('yaml/playbooks/site.yml')
  -- Wait for a later eligible save so deferred invocations are visible.
  local control = save('yaml/control.yml')
  t.wait('control lint', function()
    return t.diagnostic(control, 'control')
  end)
  t.eq('linted files', { 'control.yml' }, vim.fn.readfile(vim.env.CHECK_YAML_LOG))
  t.eq('playbook type', 'yaml.ansible', vim.bo[buf].filetype)
  t.eq('YAML server', {}, vim.lsp.get_clients({ bufnr = buf, name = 'yamlls' }))
end)

-- A workflow and two actions in the project whose rules object to `yes`. The
-- second action is one only once its text says so.
t.files({
  ['yaml/.github/workflows/lint.yml'] = 'enabled: yes\n',
  ['yaml/.github/actions/lint/action.yml'] = 'enabled: yes\n',
  ['yaml/tools/lint/action.yml'] = 'enabled: yes\n',
})

t.check('yamllint follows the project rules in workflows and actions', function()
  t.need('yamllint')
  t.parsers('yaml')
  t.set(vim.g, 'disable_autoformat', true)
  for path, filetype in pairs({
    ['yaml/.github/workflows/lint.yml'] = 'yaml.ghworkflow',
    ['yaml/.github/actions/lint/action.yml'] = 'yaml.ghaction',
  }) do
    local buf = save(path)
    t.eq('the filetype of ' .. path, filetype, vim.bo[buf].filetype)
    t.eq('the rule in ' .. path, 'truthy', wait_finding(buf, 'finding').code)
  end

  -- The save that makes a file an action is linted like any other.
  local buf = save('yaml/tools/lint/action.yml')
  t.eq('the rule in other YAML', 'truthy', wait_finding(buf, 'finding').code)
  vim.api.nvim_buf_set_lines(buf, 0, 0, false, { 'runs:', '  using: composite', '  steps: []' })
  vim.cmd('silent write')
  t.eq('the filetype once it is an action', 'yaml.ghaction', vim.bo[buf].filetype)
  t.eq('the line of the finding in the action', 3, function()
    local found = findings(buf)[1]
    return found and found.lnum
  end)
end)

t.files({
  ['yaml/.clang-format'] = 'BasedOnStyle: LLVM\n',
  ['yaml/source.yml'] = 'enabled: yes\n',
})

t.check(
  'yamllint runs only for names `yamllint .` checks and for the file that was saved',
  function()
    t.set(vim.g, 'disable_autoformat', true)
    t.set(vim.env, 'PATH', t.path('../yaml-watch') .. ':' .. vim.env.PATH)
    t.set(vim.env, 'CHECK_YAML_LOG', t.path('yaml/saves'))
    local style = save('yaml/.clang-format')
    t.eq('type of .clang-format', 'yaml', vim.bo[style].filetype)
    t.open('yaml/source.yml')
    vim.cmd('silent write ' .. vim.fn.fnameescape(t.path('yaml/copy.yml')))
    -- Wait for a later eligible save so deferred invocations are visible.
    -- Neovim gives the rules file no type of its own.
    local rules = t.open('yaml/.yamllint')
    vim.bo[rules].filetype = 'yaml'
    vim.cmd('silent write')
    t.wait('lint of the rules file', function()
      return t.diagnostic(rules, 'control')
    end)
    t.eq('linted files', { '.yamllint' }, vim.fn.readfile(vim.env.CHECK_YAML_LOG))
  end
)

t.check('yamllint clears stale findings on rename, filetype change and missing tools', function()
  t.need('yamllint')
  local buf = save('yaml/stale.yml')
  wait_finding(buf, 'initial finding')
  vim.cmd.file(vim.fn.fnameescape(t.path('yaml/moved.yml')))
  t.eq('rename', {}, findings(buf))
  vim.cmd('silent write')
  wait_finding(buf, 'finding at new name')
  vim.bo[buf].filetype = 'yaml.ansible'
  t.eq('type change', {}, findings(buf))
  vim.bo[buf].filetype = 'yaml'
  vim.cmd('silent write')
  wait_finding(buf, 'finding after restoring YAML')
  t.set(vim.env, 'PATH', t.path_without('yamllint'))
  vim.cmd('silent write')
  t.eq('missing linter', {}, findings(buf))
end)

t.files({
  ['yaml/race.yml'] = 'run: first\n',
  ['../yaml-bin/yamllint'] = [[#!/bin/sh
trap '' TERM
run=$(cut -d' ' -f2 race.yml)
touch "$run.started"
for i in $(seq 1 200); do
  test -f "$run.release" && break
  sleep .02
done
echo "race.yml:1:1: [warning] $run ($run)"
touch "$run.finished"
]],
})

t.check('yamllint discards superseded results and protects unsaved edits', function()
  t.set(vim.g, 'disable_autoformat', true)
  t.set(vim.env, 'PATH', t.path('../yaml-bin') .. ':' .. vim.env.PATH)
  local function wait(name)
    t.wait(name, function()
      return vim.fn.filereadable(t.path('yaml/' .. name)) == 1
    end)
  end
  local function release(name)
    vim.fn.writefile({}, t.path('yaml/' .. name .. '.release'))
    wait(name .. '.finished')
    t.idle()
  end
  local buf = save('yaml/race.yml')
  wait('first.started')
  vim.api.nvim_set_current_line('run: second')
  vim.cmd('silent write')
  wait('second.started')
  release('second')
  t.wait('second finding', function()
    return t.diagnostic(buf, 'second')
  end)
  release('first')
  vim.api.nvim_set_current_line('run: third')
  vim.cmd('silent write')
  wait('third.started')
  t.eq('first result discarded', nil, t.diagnostic(buf, 'first'))
  vim.api.nvim_set_current_line('run: unsaved')
  release('third')
  t.eq('unsaved text', nil, t.diagnostic(buf, 'third'))
  vim.cmd('silent edit!')
end)

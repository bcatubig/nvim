local t = ...
local root = 'tf-tests/'
local file = root .. 'tests/example.tftest.hcl'
local bin = '../tf-test-bin/'
local plan = 'run "first" { command = plan }\nrun "second" { command = plan }\n'
t.files({
  [root .. 'main.tf'] = 'resource "random_pet" "example" {}\n',
  [file] = plan,
  [root .. 'unsafe.tftest.hcl'] = 'run "changes" {}\n',
  [root .. 'mock.tftest.hcl'] = 'mock_provider "random" {}\nrun "mock" {}\n',
  [bin .. 'terraform'] = [=[#!/bin/sh
if [ "$1" = test ]; then
  echo "$@" >> "$0.args"
  cat <<'JSON'
{"type":"test_run","test_run":{"path":"tests/example.tftest.hcl","run":"first","status":"pass"}}
{"type":"test_run","test_run":{"path":"tests/example.tftest.hcl","run":"second","status":"fail"}}
{"type":"diagnostic","@testfile":"tests/example.tftest.hcl","@testrun":"second","diagnostic":{"severity":"error","summary":"Assertion failed","detail":"Wrong value","range":{"filename":"tests/example.tftest.hcl","start":{"line":2}}}}
{"type":"test_file","test_file":{"path":"tests/example.tftest.hcl","status":"fail"}}
JSON
  exit 1
fi
]=],
})

t.check(
  'Terraform nearest runs the file and reruns recheck all saved runs before launch',
  function()
    t.parsers('hcl')
    local buf = t.open(file)
    local args = t.path(bin .. 'terraform.args')
    t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
    t.set(vim.env, 'TF_CLI_ARGS', nil)
    t.set(vim.env, 'TF_CLI_ARGS_test', nil)
    local prompts = {}
    t.set(vim.fn, 'confirm', function(message, choices, default)
      table.insert(prompts, { message, choices, default })
      return 1
    end)
    vim.cmd.TerraformTest()
    t.eq('passed runs', { 1 }, function()
      return t.signs(buf).neotest_passed
    end)
    t.eq('failed runs', { 2 }, function()
      return t.signs(buf).neotest_failed
    end)
    local ns = vim.api.nvim_create_namespace('neotest')
    local actual = t.wait('a Neotest assertion', function()
      return vim.diagnostic.get(buf, { namespace = ns })[1]
    end)
    t.eq('assertion line', 1, actual.lnum)
    t.eq('assertion detail', true, actual.message:find('Wrong value', 1, true) ~= nil)
    t.eq('plan prompts', 0, #prompts)
    t.eq(
      'test file scope',
      { 'test -json -filter=tests/example.tftest.hcl' },
      vim.fn.readfile(args)
    )
    vim.fn.writefile({ 'run "first" { command = plan }', 'run "second" {}' }, t.path(file))
    vim.cmd.TerraformTestLast()
    t.eq('rerun prompt', 1, function()
      return #prompts
    end)
    t.eq('default choice', 1, prompts[1][3])
    t.eq('first choice', '&Cancel', prompts[1][2]:match('^[^\n]+'))
    t.idle()
    vim.cmd.TerraformTestModule()
    t.eq('whole module prompt', 2, function()
      return #prompts
    end)
    t.idle()
    t.eq('commands after cancellation', 1, #vim.fn.readfile(args))
  end
)

t.check('An implicit apply needs proof every provider is mocked', function()
  t.parsers('hcl')
  local safe = require('config.terraform.safety').safe
  t.set(vim.env, 'TF_CLI_ARGS', nil)
  t.set(vim.env, 'TF_CLI_ARGS_test', nil)
  t.eq('matching mock', true, safe(t.path(root), { t.path(root .. 'mock.tftest.hcl') }))
  t.eq('missing mock', false, safe(t.path(root), { t.path(root .. 'unsafe.tftest.hcl') }))
end)

local unopened = 'tf-module/unopened/'
t.files({
  [unopened .. 'main.tf'] = 'locals { value = 42 }\n',
  [unopened .. 'tests/example.tftest.hcl'] = plan,
})

t.check('Running a module from main.tf retains failures in a previously unopened test', function()
  t.parsers('hcl')
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  t.set(vim.env, 'TF_CLI_ARGS', nil)
  t.set(vim.env, 'TF_CLI_ARGS_test', nil)
  local buf = t.open(unopened .. 'main.tf')
  local test = t.path(unopened .. 'tests/example.tftest.hcl')
  vim.cmd.TerraformTestModule()
  local ns = vim.api.nvim_create_namespace('neotest')
  local failure = t.wait('the assertion in the unopened test file', function()
    local other = vim.fn.bufnr(test)
    return other > 0 and vim.diagnostic.get(other, { namespace = ns })[1]
  end)
  t.eq('assertion location', 1, failure.lnum)
  t.eq('active file', buf, vim.api.nvim_get_current_buf())
end)

local stopping = 'tf-stopping/'
local stop_bin = '../tf-stop-bin/'
t.files({
  [stopping .. 'tests/slow.tftest.hcl'] = 'run "slow" { command = plan }\n',
  [stop_bin .. 'terraform'] = [=[#!/bin/sh
if [ "$1" = test ]; then
  trap 'echo cleaned > cleanup; echo "{\"type\":\"test_interrupt\"}"; exit 1' INT
  echo started > running
  for n in 1 2 3 4 5; do sleep 1; done
fi
]=],
})

t.check(
  'Stopping a Terraform test requests an interrupt and preserves its cleanup report',
  function()
    t.parsers('hcl')
    t.set(vim.env, 'PATH', t.path(stop_bin) .. ':' .. vim.env.PATH)
    t.set(vim.env, 'TF_CLI_ARGS', nil)
    t.set(vim.env, 'TF_CLI_ARGS_test', nil)
    t.open(stopping .. 'tests/slow.tftest.hcl')
    local messages = t.notified()
    vim.cmd.TerraformTestFile()
    t.eq('test started', 1, function()
      return vim.fn.filereadable(t.path(stopping .. 'running'))
    end)
    vim.cmd.TerraformTestStop()
    t.eq('test cleanup', 1, function()
      return vim.fn.filereadable(t.path(stopping .. 'cleanup'))
    end)
    t.wait('cleanup warning', function()
      return vim.inspect(messages()):find('remaining resources', 1, true)
    end)
  end
)

local scope = 'tf-scope/'
local scope_bin = '../tf-scope-bin/'
t.files({
  [scope .. 'main.tf'] = 'resource "random_pet" "example" {}\n',
  [scope .. 'extra.tfstate.tf'] = 'resource "other_pet" "example" {}\n',
  [scope .. 'prod.tfplan.tftest.hcl'] = 'run "apply" {}\n',
  [scope .. 'tests/a.tftest.hcl'] = 'run "a" { command = plan }\n',
  [scope .. 'tests/b.tftest.json'] = '{"run":[{"b":{"command":"plan"}}]}\n',
  [scope_bin .. 'terraform'] = [=[#!/bin/sh
if [ "$1" = test ]; then
  echo "$*" >> "$0.args"
  echo '{"type":"test_run","test_run":{"path":"tests/a.tftest.hcl","run":"a","status":"pass"}}'
  echo '{"type":"test_run","test_run":{"path":"tests/b.tftest.json","run":"b","status":"pass"}}'
fi
]=],
})

t.check('JSON test safety retains repeated keys and rejects ambiguous commands', function()
  t.parsers('json')
  t.set(vim.env, 'TF_CLI_ARGS', nil)
  t.set(vim.env, 'TF_CLI_ARGS_test', nil)
  local safe = require('config.terraform.safety').safe
  local path = t.path('ambiguous.tftest.json')
  for _, json in ipairs({
    '{"run":{"first":{}},"run":{"second":{"command":"plan"}}}',
    '{"run":{"first":{"command":"apply","command":"plan"}}}',
    '{"run":{"first":[{},{"command":"plan"}]}}',
    '{"run":[{"first":{}},{"second":{"command":"plan"}}]}',
  }) do
    vim.fn.writefile({ json }, path)
    t.eq('confirmation for ' .. json, false, safe(t.path('.'), { path }))
  end
  vim.fn.writefile({ '{"run":{"first":{"command":"plan"}}}' }, path)
  t.eq('single plan', true, safe(t.path('.'), { path }))
end)

t.check('Module and summary runs filter exactly the files checked for applies', function()
  t.parsers('hcl', 'json')
  t.set(vim.env, 'PATH', t.path(scope_bin) .. ':' .. vim.env.PATH)
  t.set(vim.env, 'TF_CLI_ARGS', nil)
  t.set(vim.env, 'TF_CLI_ARGS_test', nil)
  local args = t.path(scope_bin .. 'terraform.args')
  local root = t.path('tf-scope')
  local prompts = 0
  t.set(vim.fn, 'confirm', function()
    prompts = prompts + 1
    return 1
  end)
  t.open(scope .. 'main.tf')
  local safe = require('config.terraform.safety').safe
  t.eq(
    'unmocked resource in extra.tfstate.tf',
    false,
    safe(root, { t.path('tf-tests/mock.tftest.hcl') })
  )
  vim.cmd.TerraformTestModule()
  t.eq('apply in prod.tfplan.tftest.hcl', 1, function()
    return prompts
  end)
  t.idle()
  t.eq('no launch on cancel', 0, vim.fn.filereadable(args))

  -- This is the action Neotest binds to running a directory from the summary.
  require('neotest').run.run({ root .. '/tests', adapter = 'terraform:' .. root })
  local function commands()
    return vim.fn.filereadable(args) == 1 and vim.fn.readfile(args) or {}
  end
  local tests = 'test -json -filter=tests/a.tftest.hcl -filter=tests/b.tftest.json'
  t.eq('both files in one command', { tests }, commands)
  t.eq('no prompt for just plans', 1, prompts)
  t.wait('summary run to finish', function()
    return require('neotest').state.status_counts('terraform:' .. root).running == 0
  end)
  vim.fn.writefile({ 'run "a" {}' }, root .. '/tests/a.tftest.hcl')
  vim.cmd.TerraformTestLast()
  t.eq('directory rerun rechecks the files', 2, function()
    return prompts
  end)
  t.idle()
  t.eq('cancelled rerun', { tests }, commands())
  vim.fn.writefile({ 'run "a" { command = plan }' }, root .. '/tests/a.tftest.hcl')
  vim.cmd.TerraformTestLast()
  t.eq('rerun excludes the root test', { tests, tests }, commands)
  t.wait('rerun to finish', function()
    return require('neotest').state.status_counts('terraform:' .. root).running == 0
  end)
  vim.fn.writefile({ 'run "apply" { command = plan }' }, root .. '/prod.tfplan.tftest.hcl')
  vim.cmd.TerraformTestModule()
  t.eq('module scope', {
    tests,
    tests,
    'test -json -filter=prod.tfplan.tftest.hcl -filter=tests/a.tftest.hcl -filter=tests/b.tftest.json',
  }, commands)
end)

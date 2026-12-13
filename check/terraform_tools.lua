local t = ...

-- The tools have no access to a backend. Each leaves its arguments in its
-- working directory and reports a finding in a file other than the one saved.
local root = '../tf-tools/modules/example'
local bin = '../tf-tools-bin'
local files = {
  ['../tf-tools/.git/HEAD'] = 'ref: refs/heads/main\n',
  ['../tf-tools/.tflint.hcl'] = '',
  ['../tf-tools/.trivyignore'] = '',
  [root .. '/main.tf'] = 'locals { name = "example" }\n',
  [root .. '/variables.tf'] = '# Inputs\nvariable "count" {}\n',
  [root .. '/tests/main.tftest.hcl'] = 'run "example" { command = plan }\n',
  [root .. '/examples/basic/main.tf'] = 'locals { name = "child" }\n',
  [root .. '/examples/basic/.tflint.hcl'] = '',
  [root .. '/examples/basic/.terraform.lock.hcl'] = '',
  [root .. '/.terraform/placeholder'] = '',
  [bin .. '/terraform'] = [=[
#!/bin/sh
case "$1" in
  init) echo "$*" >> init.args ;;
  validate)
    echo "$*" >> validate.args
    echo '{"diagnostics":[{"severity":"error","summary":"Bad input","detail":"Missing value","range":{"filename":"variables.tf","start":{"line":2,"column":4}}}]}'
    exit 1 ;;
esac
]=],
  [bin .. '/tflint'] = [=[
#!/bin/sh
echo "$*" >> lint.args
case "$*" in
  *--fix*) echo fixed > fixed ;;
  *--init*) echo installed > installed ;;
esac
if [ -e fixed ]; then
  echo '{"issues":[],"errors":[]}'
else
  echo '{"issues":[{"rule":{"name":"unused","severity":"warning"},"message":"Unused input","range":{"filename":"variables.tf","start":{"line":2,"column":1}}}]}'
  exit 2
fi
]=],
  [bin .. '/trivy'] = [=[
#!/bin/sh
echo "$*" >> scan.args
echo '{"Results":[{"Target":"variables.tf","Misconfigurations":[{"ID":"TEST-1","Severity":"HIGH","Message":"Unsafe input","Resolution":"Restrict access","Status":"FAIL","CauseMetadata":{"StartLine":2}}]}]}'
]=],
}
t.files(files)

local function tools()
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  t.set(vim.g, 'disable_autoformat', true)
end

local function runs(name)
  local path = t.path(root .. '/' .. name)
  return vim.fn.filereadable(path) == 1 and vim.fn.readfile(path) or {}
end

local function finding(buf, source)
  for _, item in ipairs(vim.diagnostic.get(buf)) do
    if item.source == source then
      return item
    end
  end
end

t.check('Saving twice checks one initialized module once, without scanning it', function()
  tools()
  local other = t.open(root .. '/variables.tf')
  t.open(root .. '/main.tf')
  vim.cmd('silent write')
  vim.cmd('silent write')
  local lint = t.wait('lint warning', function()
    return finding(other, 'tflint')
  end)
  local invalid = t.wait('validation error', function()
    return finding(other, 'terraform validate')
  end)
  t.eq('lint line and severity', { 1, vim.diagnostic.severity.WARN }, { lint.lnum, lint.severity })
  t.eq('validation location', { 1, 3 }, { invalid.lnum, invalid.col })
  t.eq('lint runs', 1, #runs('lint.args'))
  t.eq(
    'shared config',
    true,
    runs('lint.args')[1]:find(t.path('../tf-tools/.tflint.hcl'), 1, true) ~= nil
  )
  t.eq('validation runs', { 'validate -json' }, runs('validate.args'))
  t.eq('no scan', {}, runs('scan.args'))
  t.eq('no init', {}, runs('init.args'))
end)

t.check(
  'A nested example uses its own linter config and a lock file alone does not trigger validation',
  function()
    tools()
    local dir = 'examples/basic/'
    t.open(root .. '/' .. dir .. 'main.tf')
    vim.cmd('silent write')
    local args = t.wait('nested lint', function()
      return runs(dir .. 'lint.args')[1]
    end)
    t.eq(
      'local config',
      true,
      args:find(t.path(root .. '/' .. dir .. '.tflint.hcl'), 1, true) ~= nil
    )
    t.eq('no validation', {}, runs(dir .. 'validate.args'))
  end
)

t.check('The test directory belongs to its module and Trivy has independent diagnostics', function()
  tools()
  local other = t.open(root .. '/variables.tf')
  t.open(root .. '/tests/main.tftest.hcl')
  vim.cmd.TerraformScan()
  local warning = t.wait('Trivy finding', function()
    return finding(other, 'trivy')
  end)
  t.eq('location and code', { 1, 'TEST-1' }, { warning.lnum, warning.code })
  t.eq('resolution', true, warning.message:find('Restrict access', 1, true) ~= nil)
  t.eq(
    'inherited ignore file',
    true,
    runs('scan.args')[1]:find(t.path('../tf-tools/.trivyignore'), 1, true) ~= nil
  )
  vim.cmd.TerraformLint()
  t.wait('lint alongside scan', function()
    return finding(other, 'tflint')
  end)
  t.eq('scan preserved', 'TEST-1', finding(other, 'trivy').code)
end)

t.check('An explicit fix respects unsaved files and clears resolved diagnostics', function()
  tools()
  local buf = t.open(root .. '/variables.tf')
  t.cleanup(function()
    if vim.bo[buf].modified then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd('edit!')
      end)
    end
  end)
  vim.api.nvim_buf_set_lines(buf, 0, 1, false, { '# Pending edit' })
  t.open(root .. '/main.tf')
  local messages = t.notified()
  vim.cmd.TerraformLintFix()
  t.wait('a warning about unsaved variables', function()
    return vim.inspect(messages()):find('variables.tf', 1, true)
  end)
  t.eq('no fixes', {}, runs('fixed'))
  vim.api.nvim_buf_call(buf, function()
    vim.cmd('edit!')
  end)
  vim.cmd.TerraformLintFix()
  t.eq('fix applied', { 'fixed' }, function()
    return runs('fixed')
  end)
  t.eq('lint cleared', nil, function()
    return finding(buf, 'tflint')
  end)
end)

t.check('Only the explicit backend action permits backend initialization', function()
  tools()
  t.open(root .. '/main.tf')
  local before = #runs('validate.args')
  vim.cmd.TerraformInit()
  t.wait('validation after init', function()
    return #runs('validate.args') > before
  end)
  t.eq('default mode', true, runs('init.args')[1]:find('-backend=false', 1, true) ~= nil)
  vim.cmd.TerraformInitBackend()
  t.wait('second init', function()
    return runs('init.args')[2]
  end)
  t.eq('normal mode', nil, runs('init.args')[2]:find('-backend=false', 1, true))
end)

t.files({
  ['../tf-fmt-bin/terraform'] = [=[#!/bin/sh
if [ "$1" = fmt ]; then
  pwd >> "$0.cwd"
  cat
fi
]=],
  ['tf-fmt/nested/main.tf'] = 'locals { example = 42 }\n',
  ['tf-fmt/nested/tests/plan.tftest.hcl'] = 'run "example" { command = plan }\n',
})

t.check('Terraform formatting selects the module version for sources and tests', function()
  local shim = t.path('../tf-fmt-bin')
  t.set(vim.env, 'PATH', shim .. ':' .. vim.env.PATH)
  local module = t.path('tf-fmt/nested')
  for _, name in ipairs({ 'main.tf', 'tests/plan.tftest.hcl' }) do
    t.open('tf-fmt/nested/' .. name)
    vim.cmd('silent write')
  end
  t.eq('formatter directories', { module, module }, vim.fn.readfile(shim .. '/terraform.cwd'))
end)

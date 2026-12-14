local t = ...
local api = vim.api
local repo = '../tf-tools'
local root = repo .. '/modules/example'
local nested = root .. '/examples/basic'
local fresh = root .. '/fresh'
local bin = '../tf-tools-bin'

-- Record the working directory and arguments without contacting a backend.
t.files({
  [repo .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [repo .. '/.tflint.hcl'] = '',
  [root .. '/.terraform/placeholder'] = '',
  [nested .. '/.tflint.hcl'] = '',
  [nested .. '/.terraform.lock.hcl'] = '',
  [bin .. '/terraform'] = [=[#!/bin/sh
case "$1" in
  providers|version|-version) exit 0 ;;
  fmt) pwd >> fmt.cwd; sed 's/=/ = /' ;;
  *) echo "terraform $*" >> "$TF_CHECK_OPERATIONS" ;;
esac
]=],
  [bin .. '/tflint'] = [=[#!/bin/sh
echo "$*" >> lint.args
if [ -e slow ]; then
  trap '' TERM
  touch started
  while [ ! -e release ] && [ -e main.tf ]; do sleep 0.05; done
  touch finished
elif [ -e clean ]; then
  echo '{"issues":[],"errors":[]}'
  touch cleaned
  exit 0
fi
echo '{"issues":[{"rule":{"name":"unused","severity":"warning"},"message":"Unused input","range":{"filename":"variables.tf","start":{"line":2,"column":4}}}]}'
exit 2
]=],
})

local function tools(dir)
  t.set(vim.env, 'TF_CHECK_OPERATIONS', t.path(dir .. '/operations'))
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  t.set(vim.g, 'disable_autoformat', false)
end

local function finding(buf)
  return t.diagnostics(buf, { source = 'tflint' })[1]
end

local function wait_for_file(path)
  t.wait(path, function()
    return vim.fn.filereadable(t.path(path)) == 1
  end)
end

for _, case in ipairs({
  { 'an initialized module', root, repo },
  { 'a fresh module', fresh, repo },
  { 'a nested example with only a lock file', nested, nested },
}) do
  local description, dir, config = unpack(case)
  t.files({
    [dir .. '/main.tf'] = 'locals { example=42 }\n',
    [dir .. '/variables.tf'] = '# Inputs\nvariable "count" {}\n',
  })
  t.check('Rapid saves run TFLint once in ' .. description, function()
    tools(dir)
    local other = t.open(dir .. '/variables.tf')
    local main = t.open(dir .. '/main.tf')
    vim.cmd('silent write')
    api.nvim_set_current_line('locals { example=42 }')
    vim.cmd('silent write')
    t.eq(
      'formatted on disk',
      { 'locals { example = 42 }' },
      vim.fn.readfile(t.path(dir .. '/main.tf'))
    )
    local lint = t.wait('lint warning in variables.tf', function()
      return finding(other)
    end)
    t.eq('no misplaced warning', nil, finding(main))
    t.eq(
      'lint location and severity',
      { 1, 3, vim.diagnostic.severity.WARN },
      { lint.lnum, lint.col, lint.severity }
    )
    t.eq(
      'module lint runs',
      { '--format=json --config=' .. t.path(config .. '/.tflint.hcl') },
      vim.fn.readfile(t.path(dir .. '/lint.args'))
    )
    t.eq('no infrastructure operations', 0, vim.fn.filereadable(t.path(dir .. '/operations')))
  end)
end

-- A project can link a settings file in from elsewhere, for several
-- repositories to share.
local linked = '../tf-linked'
local shared = '../tf-linked-shared/tflint.hcl'
t.files({
  [shared] = '',
  [linked .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [linked .. '/modules/vpc/main.tf'] = 'locals {}\n',
  [linked .. '/modules/vpc/variables.tf'] = '# Inputs\nvariable "count" {}\n',
})

t.check('TFLint takes a settings file that is a link at the Git root', function()
  local dir, link = linked .. '/modules/vpc', t.path(linked .. '/.tflint.hcl')
  assert(vim.uv.fs_symlink(t.path(shared), link))
  tools(dir)
  local other = t.open(dir .. '/variables.tf')
  t.open(dir .. '/main.tf')
  vim.cmd('silent write')
  t.wait('lint warning in variables.tf', function()
    return finding(other)
  end)
  t.eq(
    'lint arguments',
    { '--format=json --config=' .. link },
    vim.fn.readfile(t.path(dir .. '/lint.args'))
  )
end)

local race = root .. '/race'
t.files({
  [race .. '/example/main.tf'] = 'locals {}\n',
  [race .. '/example/variables.tf'] = '# Inputs\nvariable "count" {}\n',
  [race .. '/main.tf'] = 'locals {}\n',
  [race .. '/variables.tf'] = '# Inputs\nvariable "count" {}\n',
})

t.check('A clean save clears findings and a superseded lint cannot restore them', function()
  tools(race)
  local other = t.open(race .. '/variables.tf')
  t.open(race .. '/main.tf')
  vim.cmd('silent write')
  t.wait('first finding', function()
    return finding(other)
  end)

  local function mark(name)
    vim.fn.writefile({}, t.path(race .. '/' .. name))
  end
  t.cleanup(function()
    mark('release')
  end)
  mark('slow')
  vim.cmd('silent write')
  wait_for_file(race .. '/started')
  vim.fn.delete(t.path(race .. '/slow'))
  mark('clean')
  vim.cmd('silent write')
  wait_for_file(race .. '/cleaned')
  t.eq('resolved warning', nil, finding(other))
  mark('release')
  wait_for_file(race .. '/finished')
  -- Let another module report a finding while the late process exits.
  local sibling = t.open(race .. '/example/variables.tf')
  t.open(race .. '/example/main.tf')
  vim.cmd('silent write')
  t.wait('independent example', function()
    return finding(sibling)
  end)
  t.eq('stale warning', nil, finding(other))
end)

local fmt = 'tf-fmt/nested'
t.files({
  [fmt .. '/main.tf'] = 'locals { example=42 }\n',
  [fmt .. '/tests/plan.tftest.hcl'] = 'run "example" { command=plan }\n',
  [fmt .. '/.terraform/modules/example/main.tf'] = 'locals { example=42 }\n',
})

t.check('The format key and save toggle use the module formatter for sources and tests', function()
  tools(fmt)
  local log = t.path(fmt .. '/fmt.cwd')
  t.open(fmt .. '/main.tf')
  t.answer('\\f')
  vim.cmd('silent write')
  t.eq('formatting off', 0, vim.fn.filereadable(log))
  t.keys('<leader>cf')
  t.eq('manual formatting', 'locals { example = 42 }', api.nvim_get_current_line())
  vim.cmd('silent write')
  t.answer('\\f')
  t.open(fmt .. '/tests/plan.tftest.hcl')
  vim.cmd('silent write')
  t.eq('test formatted', 'run "example" { command = plan }', api.nvim_get_current_line())
  t.open(fmt .. '/.terraform/modules/example/main.tf')
  t.keys('<leader>cf')
  vim.cmd('silent write')
  t.eq('downloaded module', 'locals { example=42 }', api.nvim_get_current_line())
  t.eq('formatter directories', { t.path(fmt), t.path(fmt) }, vim.fn.readfile(log))
  wait_for_file(fmt .. '/lint.args')
  t.eq(
    'downloaded module excluded from linting',
    0,
    vim.fn.filereadable(t.path(fmt .. '/.terraform/modules/example/lint.args'))
  )
end)

local rename = 'tf-rename'
local cache = rename .. '/.terraform/modules/example'
t.files({
  [rename .. '/main.tf'] = 'locals { example=42 }\n',
  [cache .. '/cached.tf'] = 'locals { cached=42 }\n',
})

t.check('Renaming across the downloaded module boundary updates formatting and linting', function()
  tools(rename)
  t.open(rename .. '/main.tf')
  vim.cmd.file(vim.fn.fnameescape(t.path(cache .. '/main.tf')))
  t.keys('<leader>cf')
  vim.cmd('silent write')
  t.eq('renamed into cache', 'locals { example=42 }', api.nvim_get_current_line())
  t.open(cache .. '/cached.tf')
  vim.cmd.file(vim.fn.fnameescape(t.path(rename .. '/cached.tf')))
  vim.cmd('silent write')
  t.eq('renamed out of cache', 'locals { cached = 42 }', api.nvim_get_current_line())
  wait_for_file(rename .. '/lint.args')
  t.eq('no lint inside cache', 0, vim.fn.filereadable(t.path(cache .. '/lint.args')))
end)

t.files({
  ['tf-move/one/main.tf'] = 'locals {}\n',
  ['tf-move/one/variables.tf'] = '# Inputs\nvariable "count" {}\n',
  ['tf-move/two/main.tf'] = 'locals {}\n',
})

t.check('A renamed buffer only shows lint findings from its current module', function()
  tools('tf-move')
  local buf = t.open('tf-move/one/variables.tf')
  local function save_and_wait()
    vim.cmd('silent write')
    t.wait('warning in variables.tf', function()
      return finding(buf)
    end)
  end
  save_and_wait()
  vim.cmd.file(vim.fn.fnameescape(t.path('tf-move/two/variables.tf')))
  t.eq('old warning after rename', nil, finding(buf))
  save_and_wait()
  t.open('tf-move/one/main.tf')
  vim.cmd('silent write')
  t.eq('second module warning after saving the first', true, finding(buf) ~= nil)
  vim.api.nvim_set_current_buf(buf)
  vim.cmd.file(vim.fn.fnameescape(t.path(cache .. '/variables.tf')))
  t.eq('warning in downloaded module', nil, finding(buf))
end)

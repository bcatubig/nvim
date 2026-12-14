local t = ...
local root = 'tf-tests/'
local bin = '../tf-test-bin/'
local sources = {
  { 'example.tftest.hcl', 'run "example" { command = plan }', 'run' },
  { 'example.tfmock.hcl', 'mock_resource "random_pet" {}', 'mock_resource' },
}

t.files({
  [root .. 'main.tf'] = 'resource "random_pet" "example" {}\n',
  [bin .. 'terraform'] = [[#!/bin/sh
case "$1" in
  fmt) echo fmt >> fmt.calls; sed 's/  "/ "/' ;;
  test) echo "$*" >> "$0.tests"; exit 1 ;;
esac
]],
  [bin .. 'tflint'] = [=[#!/bin/sh
echo lint >> lint.calls
echo '{"issues":[{"rule":{"name":"unused","severity":"warning"},"message":"Unused resource","range":{"filename":"main.tf","start":{"line":1,"column":1}}}]}'
]=],
})
for _, source in ipairs(sources) do
  t.files({ [root .. 'tests/' .. source[1]] = source[2] .. '\n' })
end

t.check('Saving Terraform tests and mocks formats and lints in the parent module', function()
  t.parsers('hcl')
  t.set(vim.env, 'PATH', t.path(bin) .. ':' .. vim.env.PATH)
  local main = t.open(root .. 'main.tf')
  for _, source in ipairs(sources) do
    local name, _, keyword = unpack(source)
    local path = root .. 'tests/' .. name
    local buf = t.open(path)
    t.must_highlight(buf, 'hcl', { keyword })
    vim.api.nvim_set_current_line(keyword .. '  "edited" {}')
    vim.cmd('silent write')
    t.eq(name .. ' formatted on disk', { keyword .. ' "edited" {}' }, vim.fn.readfile(t.path(path)))
    t.wait(name .. ' lint warning in main.tf', function()
      return vim.iter(vim.diagnostic.get(main)):any(function(item)
        return item.source == 'tflint' and item.code == 'unused'
      end)
    end)
  end
  t.eq('parent module formatting', { 'fmt', 'fmt' }, vim.fn.readfile(t.path(root .. 'fmt.calls')))
  t.eq('parent module linting', { 'lint', 'lint' }, vim.fn.readfile(t.path(root .. 'lint.calls')))
  t.eq('terraform test invocations', 0, vim.fn.filereadable(t.path(bin .. 'terraform.tests')))
end)

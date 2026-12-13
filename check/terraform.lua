local t = ...

t.files({
  ['terraform/main.tf'] = 'locals {\n  name = "check"\n}\n',
  ['../tf-retry/.terraform/placeholder'] = '',
  ['../tf-retry/.terraform.lock.hcl'] = '',
  ['../tf-retry/main.tf'] = 'locals {\n  name = "check"\n}\n',
  ['../tf-broken/terraform'] = '#!/removed/interpreter\n',
  -- Validation can finish before the schema retry has been observed.
  -- Keep its output separate from the provider command we are testing.
  ['../tf-working/terraform'] = [=[#!/bin/sh
case "$1" in
  providers) echo "$@" > "$0.args" ;;
  validate) echo '{"valid":true,"diagnostics":[]}' ;;
esac
]=],
})

t.check('A Terraform file gets the Terraform language server', function()
  t.need('terraform-ls')
  t.attached(t.open('terraform/main.tf'), 'terraformls')
end)

t.check('Saving without a working Terraform CLI still allows a later schema reload', function()
  t.need('terraform-ls')
  local buf = t.open('../tf-retry/main.tf')
  t.attached(buf, 'terraformls')
  t.set(vim.g, 'disable_autoformat', true)
  local path = t.path_without('terraform')
  t.set(vim.env, 'PATH', path)
  vim.cmd('silent write')
  vim.env.PATH = t.path('../tf-broken') .. ':' .. path
  vim.cmd('silent write')
  vim.env.PATH = t.path('../tf-working') .. ':' .. path
  vim.cmd('silent write')
  local args = t.path('../tf-working/terraform.args')
  t.eq('the retried command', { 'providers' }, function()
    return vim.fn.filereadable(args) == 1 and vim.fn.readfile(args) or nil
  end)
end)

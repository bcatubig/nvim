local t = ...

t.files({
  ['terraform/main.tf'] = 'locals {\n  name = "check"\n}\n',
  ['../tf-retry/.terraform/placeholder'] = '',
  ['../tf-retry/.terraform.lock.hcl'] = [[
provider "registry.terraform.io/hashicorp/sample" {
  version = "1.0.0"
}
]],
  ['../tf-retry/main.tf'] = 'resource "sample_item" "example" {\n  \n}\nBROKEN\n',
  ['../tf-broken/terraform'] = '#!/removed/interpreter\n',
  ['../tf-working/terraform'] = [=[#!/bin/sh
case "$1" in
  version|-version) echo '{"terraform_version":"1.10.0","provider_selections":{"registry.terraform.io/hashicorp/sample":"1.0.0"}}' ;;
  providers)
    if grep -q BROKEN main.tf; then
      [ "$2" = schema ] && touch "$0.failed"
      exit 1
    fi
    if [ "$2" = schema ]; then
      echo '{"format_version":"1.0","provider_schemas":{"registry.terraform.io/hashicorp/sample":{"provider":{"version":0,"block":{}},"resource_schemas":{"sample_item":{"version":0,"block":{"attributes":{"sample_value":{"type":"string","optional":true}}}}}}}}'
    else
      echo "$*" > "$0.args"
    fi ;;
esac
]=],
})

t.check('A Terraform file gets the Terraform language server', function()
  t.need('terraform-ls')
  local buf = t.open('terraform/main.tf')
  t.attached(buf, 'terraformls')
  t.eq('TFLint clients', 0, #vim.lsp.get_clients({ name = 'tflint', bufnr = buf }))
  t.eq('manual reload', 0, vim.fn.exists(':TerraformReload'))
end)

t.check(
  'Completion recovers after a broken file and a temporarily unavailable Terraform CLI',
  function()
    t.need('terraform-ls')
    local shim = t.path('../tf-working/terraform')
    local path = t.path_without('terraform')
    local working = t.path('../tf-working') .. ':' .. path
    t.set(vim.env, 'PATH', working)
    local buf = t.open('../tf-retry/main.tf')
    local client = t.attached(buf, 'terraformls')
    t.set(vim.g, 'disable_autoformat', true)
    local function offers_attribute()
      local response = client:request_sync('textDocument/completion', {
        textDocument = { uri = vim.uri_from_bufnr(buf) },
        position = { line = 1, character = 2 },
      }, 2000, buf)
      local result = response and response.result
      return vim.iter(result and (result.items or result) or {}):any(function(item)
        return item.label == 'sample_value'
      end)
    end
    t.wait('failed schema load', function()
      return vim.fn.filereadable(shim .. '.failed') == 1
    end)
    t.eq('before correction', false, offers_attribute())
    vim.api.nvim_buf_set_lines(buf, 3, -1, false, {})
    vim.env.PATH = path
    vim.cmd('silent write')
    vim.env.PATH = t.path('../tf-broken') .. ':' .. path
    vim.cmd('silent write')
    vim.env.PATH = working
    vim.cmd('silent write')
    t.eq('the retried command', { 'providers' }, function()
      return vim.fn.filereadable(shim .. '.args') == 1 and vim.fn.readfile(shim .. '.args') or nil
    end)
    t.eq('completion after correction', true, offers_attribute)
  end
)

local t = ...
local api = vim.api
local main = 'tf-edit/main.tf'
t.files({
  [main] = [[
resource "random_password" "example" {
  provider = alternate.west
  length = length(["secret"])
  nested {
    value = "braces } {"
  }
}
module "network" {
  source = "terraform-aws-modules/vpc/aws"
  version = "5.1.0"
}
]],
  ['tf-edit/versions.tf'] = [[
terraform {
  required_providers {
    alternate = {
      source = "hashicorp/random"
    }
  }
}
]],
  ['tf-edit/.terraform.lock.hcl'] = [[
provider "registry.terraform.io/hashicorp/random" {
  version = "3.7.2"
}
]],
})

t.check('Terraform objects and motions use parsed blocks, ignoring braces in strings', function()
  t.parsers('terraform')
  t.open(main)
  local function press(keys)
    api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
  end
  t.cleanup(function()
    press('<Esc>')
  end)
  local function selection(obj)
    api.nvim_win_set_cursor(0, { 5, 14 })
    press('v' .. obj)
    local lines = vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = vim.fn.mode() })
    press('<Esc>')
    return vim.trim(table.concat(lines, '\n'))
  end
  t.eq('value', '"braces } {"', selection('iA'))
  t.eq('assignment', 'value = "braces } {"', selection('aA'))
  t.eq('inside nested block', 'value = "braces } {"', selection('ix'))
  t.eq('nested block', 'nested {\n    value = "braces } {"\n  }', selection('ax'))
  t.eq('top-level block', true, selection('aR'):match('^resource') ~= nil)
  t.eq('inside top-level block', true, selection('iR'):match('^provider') ~= nil)
  api.nvim_win_set_cursor(0, { 1, 0 })
  for _, item in ipairs({ { ']x', 4 }, { ']X', 8 }, { '[x', 4 }, { '[X', 1 } }) do
    press(item[1])
    t.eq('destination of ' .. item[1], item[2], vim.fn.line('.'))
  end
end)

t.check(
  'Terraform documentation uses provider aliases, locked versions and public identifiers',
  function()
    t.parsers('terraform', 'hcl')
    t.open(main)
    local url
    t.set(vim.ui, 'open', function(value)
      url = value
    end)
    local function browse(row, col)
      api.nvim_win_set_cursor(0, { row, col })
      vim.cmd.TerraformDocsBrowser()
      return url
    end
    t.eq(
      'locked provider',
      'https://registry.terraform.io/providers/hashicorp/random/3.7.2/docs/resources/password',
      browse(1, 1)
    )
    t.eq(
      'function',
      'https://developer.hashicorp.com/terraform/language/functions/length',
      browse(3, 12)
    )
    t.eq(
      'module',
      'https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/5.1.0',
      browse(9, 10)
    )
  end
)

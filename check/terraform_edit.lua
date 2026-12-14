local t = ...
local api = vim.api
local main = 'tf-edit/main.tf'
t.files({
  [main] = [[
resource "random_password" "example" {
  provider = random.west
  length = 16
  nested {
    value = "braces } {"
  }
}
module "network" {
  source = "./network"
}
]],
  -- A merge conflict, as git writes one.
  ['tf-conflict/main.tf'] = [[
resource "random_pet" "name" {
<<<<<<< HEAD
  length = 2
=======
  length = 3
>>>>>>> other
}
]],
  ['tf-nav/main.tf'] = [[
variable "region_code" {
  type = string
}
output "zone" {
  value = var.region_code
}
]],
})

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

t.check(']x and [x jump between the conflict markers of a Terraform file', function()
  t.open('tf-conflict/main.tf')
  api.nvim_win_set_cursor(0, { 1, 0 })
  for _, item in ipairs({ { ']x', 2 }, { ']x', 4 }, { ']X', 6 }, { '[x', 4 }, { '[X', 2 } }) do
    press(item[1])
    t.eq('destination of ' .. item[1], item[2], vim.fn.line('.'))
  end
end)

t.check('New Terraform and HCL files indent with two spaces before the first save', function()
  for _, name in ipairs({ 'tf-indent/new.tf', 'tf-indent/new.tftest.hcl' }) do
    local buf = t.open(name)
    t.cleanup(function()
      vim.bo[buf].modified = false
    end)
    press('irun "example" {<CR>command = plan<Esc>')
    t.eq('the line typed inside a block of ' .. name, '  command = plan', vim.fn.getline(2))
  end
end)

t.check('Terraform objects use parsed blocks, ignoring braces in strings', function()
  t.parsers('terraform')
  t.open(main)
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
end)

t.check('K shows a Terraform variable and gd jumps to its declaration', function()
  t.need('terraform-ls')
  local buf = t.open('tf-nav/main.tf')
  t.attached(buf, 'terraformls')
  api.nvim_win_set_cursor(0, { 5, 16 })
  press('K')
  t.wait('variable hover', function()
    for _, win in ipairs(api.nvim_list_wins()) do
      local other = api.nvim_win_get_buf(win)
      if other ~= buf then
        local text = table.concat(api.nvim_buf_get_lines(other, 0, -1, false), '\n')
        if text:find('var.region_code', 1, true) then
          return true
        end
      end
    end
  end)
  press('gd')
  t.eq('definition', 'variable "region_code" {', function()
    return api.nvim_get_current_line()
  end)
end)

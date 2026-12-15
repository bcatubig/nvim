-- Run before the other checks open their files and start language servers.
local t = ...

t.files({
  ['tf-nav/main.tf'] = [[
variable "region_code" {
  type = string
}
output "zone" {
  value = var.region_code
}
]],
})

t.check('The rename and code action keys say what they do', function()
  t.eq('rename', 'Rename symbol', vim.fn.maparg('<leader>cr', 'n', false, true).desc)
  for _, mode in ipairs({ 'n', 'x' }) do
    t.eq(
      'code actions in ' .. mode,
      'Code action',
      vim.fn.maparg('<leader>ca', mode, false, true).desc
    )
  end
end)

-- The prefix waits for another key. Read the hints while it waits, then
-- dismiss them even when the expected window never appeared.
local function hints(prefix, retained)
  local api = vim.api
  local lines
  t.idle()
  vim.schedule(function()
    vim.wait(5000, function()
      for _, win in ipairs(api.nvim_list_wins()) do
        if api.nvim_win_get_config(win).relative ~= '' then
          local text = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, -1, false)
          if table.concat(text, '\n'):find(retained, 1, true) then
            lines = text
            return true
          end
        end
      end
    end, 50)
    api.nvim_input('<Esc>')
  end)
  api.nvim_feedkeys(vim.keycode(prefix), 'mx!', false)
  return assert(lines, 'missing hints for ' .. retained)
end

t.check('Key hints show Git, the conflict keys and the format switch', function()
  t.open('tf-nav/main.tf')
  hints('<leader>', '+Git')
  -- The conflict keys are named in every buffer, with a conflict or without.
  hints('<leader>g', '+Conflict')
  hints('\\', 'Toggle format on save')
end)

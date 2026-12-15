-- Run before the other checks open their files and start language servers.
local t = ...

-- What YAML and GitHub Actions need is loaded when a file calls for it, and
-- the checks for that come first: they say what Neovim has loaded so far,
-- which is the same for every check that follows in this Neovim.

-- What has been loaded of the parts that only YAML, workflows and actions
-- need: the catalog of schemas, and what runs yamllint and actionlint.
local function loaded()
  return vim.tbl_filter(function(name)
    return package.loaded[name] ~= nil
  end, { 'schemastore', 'config.yamllint', 'config.actionlint' })
end

-- The number of language servers of each of these names that are running,
-- for one buffer or for all.
local function servers(buf, ...)
  local count = {}
  for _, name in ipairs({ ... }) do
    count[name] = #vim.lsp.get_clients({ bufnr = buf, name = name })
  end
  return count
end

t.check('Neovim starts without anything that only YAML or GitHub Actions need', function()
  t.eq('what is loaded', {}, loaded())
  t.eq(
    'the language servers that are running',
    { yamlls = 0, gh_actions_ls = 0, ansiblels = 0 },
    servers(nil, 'yamlls', 'gh_actions_ls', 'ansiblels')
  )
end)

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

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

-- A repository with a workflow and with rules for yamllint, so that both
-- actionlint and yamllint have something to check in it.
local repo = 'on-demand'
local workflow = [[
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: make
]]
t.files({
  [repo .. '/.git/HEAD'] = 'ref: refs/heads/main\n',
  [repo .. '/.yamllint'] = 'rules:\n  truthy: enable\n',
  [repo .. '/.github/workflows/ci.yml'] = workflow,
  [repo .. '/notes.txt'] = 'To do\n',
})

-- Opens a file, types a line at its end and saves it, without formatting.
-- Neovim's working directory follows the repository of a file that is
-- opened, and is put back when the check ends.
local function change(path)
  t.set(vim.g, 'disable_autoformat', true)
  local project = vim.fn.getcwd()
  t.cleanup(function()
    -- It follows a moment after the file is opened.
    t.idle()
    vim.fn.chdir(project)
  end)
  local buf = t.open(path)
  t.keys('Go# more<Esc>')
  vim.cmd('silent write')
  return buf
end

t.check('A file of another kind is changed and saved without them, beside a workflow', function()
  local buf = change(repo .. '/notes.txt')
  t.eq('the filetype', 'text', vim.bo[buf].filetype)
  -- Without what runs them, neither linter was started or is about to be.
  t.eq('what is loaded', {}, loaded())
  t.eq(
    'the language servers that are running',
    { yamlls = 0, gh_actions_ls = 0 },
    servers(nil, 'yamlls', 'gh_actions_ls')
  )
end)

t.files({
  -- Ansible, by the folder it is in.
  [repo .. '/playbooks/site.yml'] = '---\n- hosts: localhost\n  tasks: []\n',
  [repo .. '/settings.yaml'] = 'colour: blue\n',
})

t.check('An Ansible file is changed and saved without them, beside a workflow', function()
  local buf = change(repo .. '/playbooks/site.yml')
  t.eq('the filetype', 'yaml.ansible', vim.bo[buf].filetype)
  t.eq('what is loaded', {}, loaded())
end)

t.check("Other YAML has its own language server, and Ansible neither that nor GitHub's", function()
  t.need('yaml-language-server')
  t.need('gh-actions-language-server')
  local playbook = t.open(repo .. '/playbooks/site.yml')
  local settings = change(repo .. '/settings.yaml')
  t.attached(settings, 'yamlls')
  -- The catalog of schemas and what runs yamllint, and nothing of workflows.
  t.eq('what is loaded', { 'schemastore', 'config.yamllint' }, loaded())
  -- The three files are of one repository, for which a server is started
  -- once. So when the file that is opened last has its server, a file that
  -- was opened before it and were to have that server has it too.
  local ci = t.open(repo .. '/.github/workflows/ci.yml')
  t.attached(ci, 'gh_actions_ls')
  for what, file in pairs({
    ['other YAML'] = { settings, { yamlls = 1, gh_actions_ls = 0 } },
    ['an Ansible file'] = { playbook, { yamlls = 0, gh_actions_ls = 0 } },
    ['a workflow'] = { ci, { yamlls = 0, gh_actions_ls = 1 } },
  }) do
    local buf, expected = unpack(file)
    t.eq('the language servers of ' .. what, expected, servers(buf, 'yamlls', 'gh_actions_ls'))
  end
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

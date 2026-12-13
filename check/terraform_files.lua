local t = ...
local api = vim.api

local cases = {
  -- Name, filetype, whether to keep undo on disk, whether navigation applies.
  { 'empty.tf', 'terraform', true, true },
  { 'dev.tfvars', 'terraform-vars', false, true },
  { 'prod.auto.tfvars', 'terraform-vars', false, true },
  { 'variables.tf.json', 'json', true, true },
  { 'dev.tfvars.json', 'json', false, true },
  { 'tests/check.tftest.json', 'json', true, true },
  { 'tests/check.tftest.hcl', 'hcl', true, true },
  { 'tests/local.tfmock.hcl', 'hcl', true, true },
  { 'dev.tfbackend', 'hcl', false, true },
  { 'hello.tftpl', 'terraform-template', true, true },
  { 'main.tfstate', 'terraform-state', false, false },
  { 'main.tfstate.backup', 'terraform-state', false, false },
  { 'binary.plan', 'terraform-plan', false, false },
  { 'saved.tfplan.backup', 'terraform-plan', false, false },
  { 'saved.tfplan', 'terraform-plan', false, false },
  { 'terragrunt.hcl', 'hcl', true, false },
  { 'other.json', 'json', true, false },
  { '.terraform/modules/example/main.tf', 'terraform', true, false },
}

for _, case in ipairs(cases) do
  local name = case[1]
  local text = name:match('%.json$') and '{}\n' or ''
  if case[2] == 'terraform-plan' then
    text = 'PK\003\004private payload'
  end
  t.files({ ['tf-files/' .. name] = text })
end

t.check('Terraform file handling is local to the file and protects values on disk', function()
  local visits = require('mini.visits')
  t.set(visits.config.track, 'delay', 0)
  local function visited(path)
    return vim.tbl_contains(visits.list_paths(''), t.path('tf-files/' .. path))
  end
  for _, case in ipairs(cases) do
    local name, ft, undo, commands = unpack(case)
    local buf = t.open('tf-files/' .. name)
    local bo = vim.bo[buf]
    if name == 'empty.tf' then
      t.wait('ordinary file in visit history', function()
        return visited(name)
      end)
    end
    t.eq(name .. ' filetype', ft, bo.filetype)
    t.eq(name .. ' persistent undo', undo, bo.undofile)
    t.eq(name .. ' navigation', commands, vim.fn.exists(':TerraformDeclarations') == 2)
    for action in
      ('Init InitBackend Reload Lint LintInit LintFix Validate Scan Check'):gmatch('%S+')
    do
      t.eq(name .. ' ' .. action, 0, vim.fn.exists(':Terraform' .. action))
    end
    for key in ('I L F v ui ur ul us uc'):gmatch('%S+') do
      t.eq(name .. ' retired key ' .. key, {}, vim.fn.maparg('\\' .. key, 'n', false, true))
    end
    for key in ('irlsc'):gmatch('.') do
      local mapping = vim.fn.maparg('\\' .. key, 'n', false, true)
      t.eq(name .. ' local key ' .. key, false, mapping.buffer == 1)
    end
    for _, clue in ipairs((vim.b[buf].miniclue_config or {}).clues or {}) do
      t.eq(name .. ' option aliases', false, clue.keys == '\\u')
    end
    if ft == 'terraform-state' or ft == 'terraform-plan' then
      t.eq(name .. ' read only', true, bo.readonly)
      t.eq(name .. ' modifiable', false, bo.modifiable)
      t.eq(name .. ' in buffer list', false, bo.buflisted)
      t.eq(name .. ' autoformat', true, vim.b[buf].disable_autoformat)
      local messages = t.notified()
      api.nvim_feedkeys(vim.keycode('<leader>Sw'), 'mx', false)
      t.wait('session save blocked', function()
        return vim.inspect(messages()):find('Close Terraform secrets', 1, true)
      end)
      t.eq(name .. ' in visit history', false, visited(name))
      if ft == 'terraform-plan' then
        t.eq('hidden plan', nil, api.nvim_get_current_line():find('private payload', 1, true))
      end
    else
      t.eq(name .. ' editable', true, bo.modifiable)
    end
  end
end)

t.check('A brand new Terraform file has editor support before the first keystroke', function()
  t.parsers('terraform')
  local buf = t.open('tf-files/new.tf')
  t.eq('new filetype', 'terraform', vim.bo[buf].filetype)
  t.eq('highlighting', true, vim.treesitter.highlighter.active[buf] ~= nil)
  t.eq('format toggle', 0, vim.fn.maparg('\\f', 'n', false, true).buffer)
  t.eq('hint toggle', 0, vim.fn.maparg('\\t', 'n', false, true).buffer)
  t.need('terraform-ls')
  local client = t.attached(buf, 'terraformls')
  local function toggle(key)
    api.nvim_exec2(([[call feedkeys('\%s', 'mx')]]):format(key), { output = true })
  end
  for key, option in pairs({
    c = 'cursorline',
    i = 'ignorecase',
    l = 'list',
    r = 'relativenumber',
    s = 'spell',
  }) do
    local before = vim.o[option]
    toggle(key)
    t.eq(option, not before, vim.o[option])
    toggle(key)
    t.eq(option .. ' restored', before, vim.o[option])
  end
  toggle('t')
  t.eq('inlay hints enabled', true, vim.lsp.inlay_hint.is_enabled())
  toggle('t')
  t.eq('inlay hints disabled', false, vim.lsp.inlay_hint.is_enabled())
  t.eq('uninitialized module root', t.path('tf-files'), client.root_dir)
  t.eq('TFLint clients', 0, #vim.lsp.get_clients({ name = 'tflint', bufnr = buf }))
end)

for _, file in ipairs({
  '.terraform.lock.hcl',
  '.tflint.hcl',
  'service.nomad.hcl',
  '.terraform/modules/cache/main.tf',
  'notes.plan',
}) do
  t.files({ ['tf-files/' .. file] = 'name="unaligned"\n' })
  t.check('Saving ' .. file .. ' leaves the original layout intact', function()
    local buf = t.open('tf-files/' .. file)
    vim.cmd('silent write')
    t.eq('saved file', { 'name="unaligned"' }, vim.fn.readfile(api.nvim_buf_get_name(buf)))
  end)
end

t.files({
  ['tf-picker/main.tf'] = 'variable "old_name" {}\n',
  ['tf-picker/other.tf'] = 'variable "disk_name" {}\n',
  ['tf-picker/nested/main.tf'] = 'variable "nested_name" {}\n',
  ['tf-picker/.terraform/modules/cache/main.tf'] = 'variable "cached_name" {}\n',
})

t.check('The variables picker reads unsaved declarations and stays within one module', function()
  t.parsers('terraform')
  local buf = t.open('tf-picker/main.tf')
  t.cleanup(function()
    if vim.bo.filetype == 'TelescopePrompt' then
      api.nvim_feedkeys(vim.keycode('<Esc><Esc>'), 'mx', false)
    end
    api.nvim_buf_delete(buf, { force = true })
  end)
  api.nvim_buf_set_lines(buf, 0, -1, false, { 'variable "edited_name" {}' })
  api.nvim_feedkeys(vim.keycode('<LocalLeader>V'), 'mx', false)
  local rows = t.wait('the variables from both files', function()
    for _, win in ipairs(api.nvim_list_wins()) do
      local results = api.nvim_win_get_buf(win)
      if vim.bo[results].filetype == 'TelescopeResults' then
        local text = table.concat(api.nvim_buf_get_lines(results, 0, -1, false), '\n')
        if text:find('edited_name') and text:find('disk_name') then
          return text
        end
      end
    end
  end)
  for _, name in ipairs({ 'old_name', 'nested_name', 'cached_name' }) do
    t.eq(name .. ' in variables', false, rows:find(name, 1, true) ~= nil)
  end
end)

t.files({
  ['../tf-roots/.gitignore'] = 'ignored/\n',
  ['../tf-roots/dev/main.tf'] = 'locals {}\n',
  ['../tf-roots/examples/basic/main.tf.json'] = '{}\n',
  ['../tf-roots/ignored/main.tf'] = 'locals {}\n',
  ['../tf-roots/dev/.terraform/modules/hidden/main.tf'] = 'locals {}\n',
})

t.check('Project roots include nested examples and skip ignored files and dependencies', function()
  t.need('git')
  local root = t.path('../tf-roots')
  t.eq('git init', 0, vim.system({ 'git', 'init', '-q' }, { cwd = root }):wait().code)
  t.open('../tf-roots/dev/main.tf')
  t.cleanup(function()
    api.nvim_feedkeys(vim.keycode('<Esc><Esc>'), 'mx', false)
  end)
  vim.cmd.TerraformRoots()
  local rows = t.wait('the two module roots', function()
    for _, win in ipairs(api.nvim_list_wins()) do
      local buf = api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype == 'TelescopeResults' then
        local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
        if text:find('dev/main.tf', 1, true) and text:find('examples/basic', 1, true) then
          return text
        end
      end
    end
  end)
  t.eq('ignored module', nil, rows:find('ignored', 1, true))
  t.eq('downloaded module', nil, rows:find('.terraform', 1, true))
end)

t.check('First saves and renames disable persistent undo for Terraform secrets', function()
  t.set(vim.g, 'disable_autoformat', true)
  for _, name in ipairs({ 'first.tfvars', 'first.tfvars.json', 'first.tfbackend' }) do
    vim.cmd.enew()
    local path = t.path('tf-files/' .. name)
    t.eq('initial undo setting', true, vim.bo.undofile)
    api.nvim_buf_set_lines(0, 0, -1, false, { 'secret = "sample"' })
    vim.cmd('silent saveas ' .. vim.fn.fnameescape(path))
    t.eq(name .. ' persistent undo', false, vim.bo.undofile)
    t.eq(name .. ' undo file', 0, vim.fn.filereadable(vim.fn.undofile(path)))
  end
  vim.cmd.enew()
  vim.cmd('file ' .. vim.fn.fnameescape(t.path('tf-files/renamed.tfvars')))
  t.eq('undo after rename', false, vim.bo.undofile)
end)

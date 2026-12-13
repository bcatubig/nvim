local t = ...
local api = vim.api

local cases = {
  -- Name, filetype, whether to keep undo on disk, whether HCL block motions apply.
  { 'empty.tf', 'terraform', true, true },
  { 'dev.tfvars', 'terraform-vars', false, true },
  { 'prod.auto.tfvars', 'terraform-vars', false, true },
  { 'variables.tf.json', 'json', true, false },
  { 'dev.tfvars.json', 'json', false, false },
  { 'tests/check.tftest.json', 'json', true, false },
  { 'tests/local.tfmock.json', 'json', true, false },
  { 'tests/check.tftest.hcl', 'hcl', true, true },
  { 'tests/local.tfmock.hcl', 'hcl', true, true },
  { 'dev.tfbackend', 'hcl', false, true },
  { 'hello.tftpl', 'terraform-template', true, false },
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
    local name, ft, undo, motions = unpack(case)
    local buf = t.open('tf-files/' .. name)
    local bo = vim.bo[buf]
    if name == 'empty.tf' then
      t.wait('ordinary file in visit history', function()
        return visited(name)
      end)
    end
    t.eq(name .. ' filetype', ft, bo.filetype)
    t.eq(name .. ' persistent undo', undo, bo.undofile)
    t.eq(name .. ' block motion', motions, vim.fn.maparg(']x', 'n', false, true).buffer == 1)
    t.eq(name .. ' commands', {}, vim.fn.getcompletion('Terraform', 'command'))
    for key in ('I L F v ui ur ul us uc a R V o m M T'):gmatch('%S+') do
      t.eq(name .. ' retired key ' .. key, {}, vim.fn.maparg('\\' .. key, 'n', false, true))
    end
    for _, key in ipairs({ '<leader>cd', '<leader>cD' }) do
      t.eq(name .. ' documentation key ' .. key, {}, vim.fn.maparg(key, 'n', false, true))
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

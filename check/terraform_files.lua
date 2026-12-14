local t = ...
local api = vim.api

local cases = {
  -- Name, filetype, whether to keep undo on disk, whether the Terraform text objects apply.
  { 'plain.tf', 'terraform', true, true },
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

-- What `aA`, one of the Terraform text objects, selects in a file they apply
-- to. The other files hold it too where their filetype lets them.
local attribute = 'name = "check"'

for _, case in ipairs(cases) do
  local name, ft = unpack(case)
  local text = name:match('%.json$') and '{}\n' or ''
  if ft == 'terraform-plan' then
    text = 'PK\003\004private payload'
  elseif ft ~= 'json' and ft ~= 'terraform-state' then
    text = attribute .. '\n'
  end
  t.files({ ['tf-files/' .. name] = text })
end

-- Whether `vaA` selects the attribute on the first line of the file shown.
local function selects_attribute()
  t.keys('ggvaA')
  local mode = vim.fn.mode()
  local selected = mode == 'v'
    and vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = mode })
  t.keys('<Esc>')
  return vim.deep_equal(selected, { attribute })
end

t.check('Terraform file handling is local to the file and protects values on disk', function()
  t.parsers('terraform', 'hcl')
  local visits = require('mini.visits')
  t.set(visits.config.track, 'delay', 0)
  local function visited(path)
    return vim.tbl_contains(visits.list_paths(''), t.path('tf-files/' .. path))
  end
  for _, case in ipairs(cases) do
    local name, ft, undo, objects = unpack(case)
    local buf = t.open('tf-files/' .. name)
    local bo = vim.bo[buf]
    if name == 'plain.tf' then
      t.wait('ordinary file in visit history', function()
        return visited(name)
      end)
    end
    t.eq(name .. ' filetype', ft, bo.filetype)
    t.eq(name .. ' persistent undo', undo, bo.undofile)
    t.eq(name .. ' attribute text object', objects, selects_attribute())
    if ft == 'terraform-state' or ft == 'terraform-plan' then
      t.eq(name .. ' read only', true, bo.readonly)
      t.eq(name .. ' modifiable', false, bo.modifiable)
      t.eq(name .. ' in buffer list', false, bo.buflisted)
      t.eq(name .. ' autoformat', true, vim.b[buf].disable_autoformat)
      local messages = t.notified()
      t.keys('<leader>Sw')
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
  t.need('terraform-ls')
  local client = t.attached(buf, 'terraformls')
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

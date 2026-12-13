local M = {}
local api = vim.api
local project = require('config.terraform.project')

local function commands(buf)
  local function command(key, name, description, action)
    name = 'Terraform' .. name
    api.nvim_buf_create_user_command(buf, name, action, { desc = description })
    vim.keymap.set('n', key, '<Cmd>' .. name .. '<CR>', { buffer = buf, desc = description })
  end

  -- Keep access to the five mini.basics toggles these local keys shadow.
  for key in ('iclsr'):gmatch('.') do
    local toggle = vim.fn.maparg('\\' .. key, 'n', false, true)
    if toggle.rhs then
      vim.keymap.set('n', '<localleader>u' .. key, toggle.rhs, { buffer = buf, desc = toggle.desc })
    end
  end
  vim.b[buf].miniclue_config =
    { clues = { { mode = 'n', keys = '\\u', desc = '+Option toggles' } } }

  for _, entry in ipairs({
    { 'i', 'Init', 'Initialize without a backend' },
    { 'I', 'InitBackend', 'Initialize including the backend' },
    { 'v', 'Validate', 'Validate module' },
    { 'l', 'Lint', 'Lint module with TFLint' },
    { 'L', 'LintInit', 'Install TFLint plugins' },
    { 'F', 'LintFix', 'Fix module with TFLint' },
    { 's', 'Scan', 'Scan module with Trivy' },
    { 'c', 'Check', 'Lint, validate and scan module' },
    { 'r', 'Reload', 'Reload Terraform provider schemas' },
  }) do
    command('<localleader>' .. entry[1], entry[2], entry[3], function()
      require('config.terraform.tools').run(project.root(api.nvim_buf_get_name(buf)), entry[2])
    end)
  end

  for _, entry in ipairs({
    { 'a', 'Declarations', 'module declarations' },
    { 'R', 'Resources', 'resources and data sources' },
    { 'V', 'Variables', 'variables' },
    { 'o', 'Outputs', 'outputs' },
    { 'm', 'Modules', 'module calls' },
    { 'M', 'Roots', 'module roots in repository' },
    { 'T', 'Tests', 'test files and runs' },
  }) do
    command('<localleader>' .. entry[1], entry[2], 'Find ' .. entry[3], function()
      require('config.terraform.pick').open(project.root(api.nvim_buf_get_name(buf)), entry[2])
    end)
  end
  command('<leader>cd', 'Docs', 'Read Terraform documentation', function()
    require('config.terraform.docs').open(false)
  end)
  command('<leader>cD', 'DocsBrowser', 'Open Terraform documentation in browser', function()
    require('config.terraform.docs').open(true)
  end)

  for _, entry in ipairs({
    { 't', '', 'Run nearest Terraform test (whole file)' },
    { 'f', 'File', 'Run Terraform test file' },
    { 'p', 'Module', 'Run module tests' },
    { 'l', 'Last', 'Rerun last Terraform tests' },
    { 'o', 'Output', 'Show Terraform test output' },
    { 's', 'Summary', 'Toggle test summary' },
    { 'x', 'Stop', 'Interrupt Terraform tests and allow cleanup' },
  }) do
    command('<leader>t' .. entry[1], 'Test' .. entry[2], entry[3], function()
      require('config.terraform.test').action(entry[2], api.nvim_buf_get_name(buf))
    end)
  end
end

local function protect(buf, kind)
  local bo = vim.bo[buf]
  if kind == 'vars' or kind == 'backend' or kind == 'state' or kind == 'plan' then
    bo.undofile = false
  end
  if kind == 'state' or kind == 'plan' then
    vim.b[buf].minivisits_disable = true
    vim.b[buf].terraform_private = true
    vim.b[buf].disable_autoformat = true
    bo.readonly, bo.modifiable, bo.buflisted, bo.modeline = true, false, false, false
  end
end

function M.setup()
  local group = api.nvim_create_augroup('config.terraform', { clear = true })
  vim.filetype.add({
    extension = {
      tf = 'terraform',
      tfvars = 'terraform-vars',
      tfbackend = 'hcl',
      tftpl = 'terraform-template',
    },
    pattern = {
      ['.*%.tfstate.*'] = function(path)
        if project.kind(path) == 'state' then
          return 'terraform-state'
        end
      end,
      ['.*%.tfplan.*'] = function(path)
        if project.kind(path) == 'plan' then
          return 'terraform-plan'
        end
      end,
      ['.*%.plan'] = function(path)
        if project.kind(path) == 'plan' then
          return 'terraform-plan'
        end
      end,
    },
    filename = { tfplan = 'terraform-plan' },
  })
  vim.treesitter.language.register('terraform', 'terraform-vars')
  vim.treesitter.language.register('json', 'terraform-state')
  -- Don't feed a saved plan's binary payload to an editor buffer. Leave
  -- generic .plan files to normal detection, since they can be plain text.
  api.nvim_create_autocmd('BufReadCmd', {
    group = group,
    pattern = { '*.tfplan', 'tfplan' },
    callback = function(ev)
      local bo = vim.bo[ev.buf]
      bo.buftype = 'nowrite'
      bo.modifiable = true
      api.nvim_buf_set_lines(ev.buf, 0, -1, false, { 'Saved Terraform plan. Contents hidden.' })
      bo.modified = false
      bo.filetype = 'terraform-plan'
      protect(ev.buf, 'plan')
    end,
  })
  api.nvim_create_autocmd(
    { 'BufReadPre', 'BufNewFile', 'BufReadPost', 'BufFilePost', 'BufWritePre' },
    {
      group = group,
      callback = function(ev)
        local kind = project.kind(ev.file)
        if kind then
          protect(ev.buf, kind)
        end
      end,
    }
  )
  api.nvim_create_autocmd('FileType', {
    group = group,
    pattern = { 'terraform', 'terraform-vars', 'hcl', 'json', 'terraform-template' },
    callback = function(ev)
      local buf = ev.buf
      local path = api.nvim_buf_get_name(buf)
      local kind = project.kind(path)
      if not kind or vim.bo[buf].buftype ~= '' then
        return
      end
      if project.cache(path) then
        vim.b[buf].disable_autoformat = true
        return
      end
      if kind == 'plan' or kind == 'state' then
        return
      end
      if vim.b[buf].terraform_setup then
        return
      end
      vim.b[buf].terraform_setup = true
      commands(buf)
      if ev.match ~= 'json' and kind ~= 'template' then
        require('config.terraform.edit').setup(buf)
      end
      if kind == 'module' or kind == 'vars' or kind == 'test' or kind == 'mock' then
        api.nvim_create_autocmd('BufWritePost', {
          group = group,
          buffer = buf,
          callback = function(event)
            require('config.terraform.tools').saved(project.root(api.nvim_buf_get_name(event.buf)))
          end,
        })
      end
    end,
  })
end
return M

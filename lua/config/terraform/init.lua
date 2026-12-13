local M = {}
local api = vim.api
local project = require('config.terraform.project')

local function commands(buf)
  local function command(key, name, description, action)
    name = 'Terraform' .. name
    api.nvim_buf_create_user_command(buf, name, action, { desc = description })
    vim.keymap.set('n', key, '<Cmd>' .. name .. '<CR>', { buffer = buf, desc = description })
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

local function hide_plan(buf)
  local bo = vim.bo[buf]
  bo.buftype = 'nowrite'
  bo.modifiable = true
  bo.undolevels = -1
  api.nvim_buf_set_lines(buf, 0, -1, false, { 'Saved Terraform plan. Contents hidden.' })
  bo.modified = false
  bo.filetype = 'terraform-plan'
  protect(buf, 'plan')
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
      hide_plan(ev.buf)
    end,
  })
  api.nvim_create_autocmd(
    { 'BufReadPre', 'BufNewFile', 'BufReadPost', 'BufFilePost', 'BufWritePre' },
    {
      group = group,
      callback = function(ev)
        local kind = project.kind(ev.file)
        -- Backups and binary .plan files share suffixes with ordinary files.
        if kind == 'plan' and ev.event == 'BufReadPost' then
          hide_plan(ev.buf)
        elseif kind then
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
      if project.cache(path) or kind == 'plan' or kind == 'state' then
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
    end,
  })
  -- A rename can move a buffer into or out of the downloaded module cache.
  api.nvim_create_autocmd('BufWritePost', {
    group = group,
    callback = function(ev)
      local path = api.nvim_buf_get_name(ev.buf)
      if vim.bo[ev.buf].buftype ~= '' or project.cache(path) then
        return
      end
      local kind = project.kind(path)
      if kind == 'module' or kind == 'vars' or kind == 'test' or kind == 'mock' then
        require('config.terraform.tools').saved(project.root(path))
      end
    end,
  })
end
return M

-- Terraform language server: https://github.com/hashicorp/terraform-ls
-- Mason installs it: see the install list in lua/config/plugins.lua.
-- Adds to the config that nvim-lspconfig ships for this server: see init.lua.
-- What it adds includes `root_dir`, and where a config has one Neovim finds
-- the root with it, and not with the `root_markers` that nvim-lspconfig sets.

local project = require('config.terraform.project')

-- terraform-ls reads provider schemas (the resource and data source types it
-- completes) once, at startup, with `terraform providers schema -json`. That
-- command fails while any saved file in the root does not parse, and the
-- server never tries again, so completion stays empty until a restart.
-- This asks for the schemas again on the first save that leaves the root
-- loadable, then stops watching.
---@param client vim.lsp.Client
local function reload_schemas_after_save(client)
  local root = client.root_dir
  local lock = root and vim.fs.joinpath(root, '.terraform.lock.hcl')
  if not lock or not vim.uv.fs_stat(lock) then
    return -- not an initialized root, so there are no schemas to load
  end

  local checking = false
  vim.api.nvim_create_autocmd('BufWritePost', {
    group = vim.api.nvim_create_augroup('terraformls_schemas_' .. client.id, {}),
    callback = function(ev)
      if client:is_stopped() then
        return true -- removes this autocmd
      end
      if checking or not client.attached_buffers[ev.buf] or vim.fn.executable('terraform') == 0 then
        return
      end
      -- Loads the configuration the same way the schema command does, without
      -- starting the providers. A broken shim can be executable but fail to
      -- start. Keep the next save eligible to retry in that case.
      local started = pcall(vim.system, { 'terraform', 'providers' }, { cwd = root }, function(out)
        vim.schedule(function()
          checking = false
          if out.code ~= 0 or client:is_stopped() then
            return
          end
          -- terraform-ls reloads schemas when told the lock file changed.
          client:notify('workspace/didChangeWatchedFiles', {
            changes = {
              { uri = vim.uri_from_fname(lock), type = vim.lsp.protocol.FileChangeType.Changed },
            },
          })
          pcall(vim.api.nvim_del_augroup_by_name, 'terraformls_schemas_' .. client.id)
        end)
      end)
      checking = started
    end,
  })
end

---@type vim.lsp.Config
return {
  -- A checkout may have several independent, as yet uninitialized modules.
  root_dir = function(buf, on_dir)
    local path = vim.api.nvim_buf_get_name(buf)
    if not project.cache(path) then
      on_dir(project.root(path))
    end
  end,
  -- terraform-ls reads its settings from the initialize call only.
  init_options = {
    indexing = {
      -- Skip the downloaded module cache. Every git-sourced module call clones
      -- its whole repository there, and with all of that indexed each code lens
      -- request takes 10s or more and holds up formatting and completion.
      ignorePaths = { '.terraform/modules' },
    },
  },
  on_init = reload_schemas_after_save,
}

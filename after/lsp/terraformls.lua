local project = require('config.terraform.project')

return {
  -- A checkout may have several independent, as yet uninitialized modules.
  root_dir = function(buf, on_dir)
    local path = vim.api.nvim_buf_get_name(buf)
    if not project.cache(path) then
      on_dir(project.root(path))
    end
  end,
}

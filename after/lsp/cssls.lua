-- Teach the server the Tailwind directives in projects that use them.
-- Keep reporting unknown at-rules, including misspelled directives.
local project = require('config.web.project')
return {
  -- Custom data applies to the entire client. Give nested Tailwind sites
  -- their own client even when they share a package with ordinary CSS.
  root_dir = function(buf, on_dir)
    on_dir(project.tailwind_root(buf) or vim.fs.root(buf, { 'package.json', '.git' }))
  end,
  on_init = function(client)
    if client.root_dir and project.tailwind_root(client.root_dir) then
      -- The notification takes one positional argument, a list of URIs.
      local data = vim.uri_from_fname(vim.fn.stdpath('config') .. '/lua/config/web/tailwind.json')
      client:notify('css/customDataChanged', { { data } })
    end
  end,
}

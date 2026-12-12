-- Teach the server the Tailwind directives in projects that use them.
-- Keep reporting unknown at-rules, including misspelled directives.
return {
  on_init = function(client)
    if client.root_dir and require('config.web').tailwind_root(client.root_dir) then
      -- The notification takes one positional argument, a list of URIs.
      local data = vim.uri_from_fname(vim.fn.stdpath('config') .. '/web/tailwind.json')
      client:notify('css/customDataChanged', { { data } })
    end
  end,
}

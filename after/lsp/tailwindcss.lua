-- A Git checkout or PostCSS config alone doesn't imply Tailwind.
return {
  filetypes = {
    'html',
    'css',
    'scss',
    'less',
    'javascript',
    'javascriptreact',
    'typescript',
    'typescriptreact',
  },
  root_dir = function(buf, on_dir)
    local root = require('config.web.project').tailwind_root(buf)
    if root then
      on_dir(root)
    end
  end,
}

local stylesheets = { 'css', 'scss', 'less' }
return {
  root_dir = require('config.web.project').lint_root('stylelint', {
    '.stylelintrc',
    '.stylelintrc.js',
    '.stylelintrc.mjs',
    '.stylelintrc.cjs',
    '.stylelintrc.json',
    '.stylelintrc.yaml',
    '.stylelintrc.yml',
    'stylelint.config.js',
    'stylelint.config.mjs',
    'stylelint.config.cjs',
    'stylelint.config.ts',
  }),
  filetypes = stylesheets,
  settings = { stylelint = { validate = stylesheets, snippet = stylesheets } },
}

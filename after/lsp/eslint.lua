-- Only Prettier formats. ESLint fixes are available through code actions.
return {
  settings = { format = false },
  root_dir = require('config.web.project').lint_root('eslintConfig', {
    '.eslintrc',
    '.eslintrc.js',
    '.eslintrc.cjs',
    '.eslintrc.yaml',
    '.eslintrc.yml',
    '.eslintrc.json',
    'eslint.config.js',
    'eslint.config.mjs',
    'eslint.config.cjs',
    'eslint.config.ts',
    'eslint.config.mts',
    'eslint.config.cts',
  }),
}

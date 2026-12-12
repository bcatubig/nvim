-- The upstream root check already requires a project Stylelint config.
local stylesheets = { 'css', 'scss', 'less' }
return {
  filetypes = stylesheets,
  settings = { stylelint = { validate = stylesheets, snippet = stylesheets } },
}

-- A template is also highlighted as the language it generates: a Jinja
-- template, and a Go template.
--
-- A template is named after the file it becomes: `app.properties.j2` is a
-- properties file once its Jinja parts are filled in, and `index.html.tmpl`
-- a page once its `{{ }}` parts are. So the ending before the last one names
-- the language, and a template with another ending there, or with none, is
-- highlighted as a template only. A `.gohtml` file is a page whatever comes
-- before its ending.
--
-- This is this file, queries/jinja/injections.scm and
-- queries/gotmpl/injections.scm, the four parsers it adds to the list under
-- "Treesitter" in lua/config/plugins.lua, and check/template_host.lua. This
-- file is in plugin/, where Neovim loads it by itself, so that all of it can
-- be removed without a change to init.lua.

-- The parser for each ending.
local languages = {
  properties = 'properties',
  yaml = 'yaml',
  yml = 'yaml',
  xml = 'xml',
  html = 'html',
  sh = 'bash',
  service = 'ini',
  conf = 'ini',
  cfg = 'ini',
  ini = 'ini',
  tf = 'terraform',
  json = 'json',
  toml = 'toml',
}

-- Names the language of a template's text. The two injections.scm files call
-- this for the text between the template parts of anything that is read as
-- Jinja or as a Go template, and that can also be a piece of a file of
-- another kind.
vim.treesitter.query.add_directive(
  'set-lang-from-template-name!',
  function(_, _, source, _, metadata)
    -- The source is a buffer, or the text itself when a string is parsed.
    local filetype = type(source) == 'number' and vim.bo[source].filetype
    if filetype ~= 'jinja' and filetype ~= 'gotmpl' then
      return
    end
    local name = vim.api.nvim_buf_get_name(source)
    if name:match('%.gohtml$') then
      metadata['injection.language'] = 'html'
      return
    end
    local ending = name:match('%.([^./]+)%.[^./]+$')
    metadata['injection.language'] = languages[ending]
  end,
  -- Loading this file again replaces the directive.
  { force = true }
)

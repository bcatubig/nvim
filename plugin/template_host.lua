-- A trial: a Jinja template is also highlighted as the language it generates.
--
-- A template is named after the file it becomes: `app.properties.j2` is a
-- properties file once its Jinja parts are filled in. So the ending before
-- the last one names the language, and a template with another ending there,
-- or with none, is highlighted as Jinja only.
--
-- The trial is this file, queries/jinja/injections.scm, the three parsers it
-- adds to the list under "Treesitter" in lua/config/plugins.lua, and
-- check/template_host.lua. This file is in plugin/, where Neovim loads it by
-- itself, so that the trial can be removed without a change to init.lua.

-- The parser for each ending.
local languages = {
  properties = 'properties',
  yaml = 'yaml',
  yml = 'yaml',
  xml = 'xml',
  sh = 'bash',
  service = 'ini',
  conf = 'ini',
  cfg = 'ini',
  ini = 'ini',
  tf = 'terraform',
  json = 'json',
  toml = 'toml',
}

-- Names the language of a template's text. queries/jinja/injections.scm calls
-- this for the text between the Jinja parts of anything that is read as
-- Jinja, and that can also be a piece of a file of another kind.
vim.treesitter.query.add_directive(
  'set-lang-from-template-name!',
  function(_, _, source, _, metadata)
    -- The source is a buffer, or the text itself when a string is parsed.
    if type(source) ~= 'number' or vim.bo[source].filetype ~= 'jinja' then
      return
    end
    local file = vim.api.nvim_buf_get_name(source)
    local ft = require('config.web').template_type(file)
    local ending = file:match('%.([^./]+)%.[^./]+$')
    metadata['injection.language'] = ft and vim.treesitter.language.get_lang(ft)
      or languages[ending]
  end,
  -- Loading this file again replaces the directive.
  { force = true }
)

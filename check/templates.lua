local t = ...

local templates = 'ansible/roles/web/templates/'

t.files({
  [templates .. 'web.properties.j2'] = table.concat({
    'listen.port={{ app_port | default(8080) }}',
    '{# Logging is quiet unless it is asked for. #}',
    '{% if app_debug %}',
    'log.level=debug',
    '{% endif %}',
    '',
  }, '\n'),
  [templates .. 'motd.j2'] = 'Welcome to {{ inventory_hostname }}.\n',
  [templates .. 'motd.jinja2'] = 'Welcome to {{ inventory_hostname }}.\n',
  [templates .. 'motd.jinja'] = 'Welcome to {{ inventory_hostname }}.\n',
  -- Neovim by itself takes a file that starts with a `#` line for a config
  -- file, and one that starts with `#!` for a script.
  [templates .. 'app.properties.j2'] = table.concat({
    '# Settings of the example service.',
    'listen.port={{ app_port | default(8080) }}',
    '',
  }, '\n'),
  [templates .. 'start.sh.j2'] = '#!/bin/sh\nexec {{ app_command }}\n',
  [templates .. 'limits.yml.j2'] = 'max_clients: {{ app_max_clients }}\n',
})

-- Highlighting comes first, before any other check here opens a template.
-- The config builds missing parsers in the background after Neovim has
-- started, so on a new machine they are not there yet when the checks begin.
-- Neovim reads the highlighting rules of a language once, when the first
-- buffer of that language opens, and `jinja` lacks most of its rules until
-- `jinja_inline` is built as well. A template opened before that would leave
-- every later one with little more than its braces highlighted.

-- Whether Neovim has what it needs to highlight a language: a parser, and the
-- rules that say which part of the text gets which highlight.
local function can_highlight(lang)
  local function found(file)
    return #vim.api.nvim_get_runtime_file(file:format(lang), false) > 0
  end
  return found('parser/%s.*') and found('queries/%s/highlights.scm')
end

-- Opens a template once Jinja can be highlighted. The tool that builds the
-- parsers is one that Mason installs, so there is always something to wait
-- for.
local function open_highlighted(name)
  t.wait('the Jinja parsers to be built', function()
    return can_highlight('jinja') and can_highlight('jinja_inline')
  end)
  return t.open(templates .. name)
end

-- The names of the Jinja highlights at the first place where `text` is.
local function jinja_highlights(buf, text)
  local row, col
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    col = line:find(text, 1, true)
    if col then
      row = i
      break
    end
  end
  if not row then
    error(('the template does not contain %s'):format(text), 0)
  end

  -- Neovim highlights the lines that are on screen, and here there is no
  -- screen.
  local parser = vim.treesitter.get_parser(buf)
  if parser then
    parser:parse(true)
  end

  local names = {}
  for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
    -- `spell` marks text for the spelling checker and has no colour.
    if capture.lang == 'jinja' and capture.capture ~= 'spell' then
      names[#names + 1] = capture.capture
    end
  end
  return names
end

-- Fails unless each of the texts has a Jinja highlight.
local function highlighted(buf, texts)
  for _, text in ipairs(texts) do
    if #jinja_highlights(buf, text) == 0 then
      error(('%s has no Jinja highlight'):format(text), 0)
    end
  end
end

t.check('An expression in a template is highlighted as Jinja', function()
  local buf = open_highlighted('web.properties.j2')
  highlighted(buf, { '{{', 'app_port', 'default', '}}' })
end)

t.check('A statement in a template is highlighted as Jinja', function()
  local buf = open_highlighted('web.properties.j2')
  highlighted(buf, { '{%', 'if app_debug', 'app_debug', '%}', 'endif' })
end)

t.check('A comment in a template is highlighted as Jinja', function()
  local buf = open_highlighted('web.properties.j2')
  highlighted(buf, { '{#', 'Logging is quiet' })
end)

t.check('The text around the Jinja in a template is not highlighted as Jinja', function()
  local buf = open_highlighted('web.properties.j2')
  -- Each of the two texts is next to Jinja that is highlighted, so finding
  -- nothing on them does not mean that nothing is highlighted at all.
  highlighted(buf, { 'app_port', 'if app_debug' })
  t.eq('the highlights before an expression', {}, jinja_highlights(buf, 'listen.port'))
  t.eq('the highlights between two statements', {}, jinja_highlights(buf, 'log.level'))
end)

local function filetype(name)
  return vim.bo[t.open(templates .. name)].filetype
end

t.check('A template ending in .j2 is a Jinja file', function()
  for _, name in ipairs({ 'motd.j2', 'app.properties.j2', 'start.sh.j2', 'limits.yml.j2' }) do
    t.eq('the filetype of ' .. name, 'jinja', filetype(name))
  end
end)

t.check('A template ending in .jinja2 is a Jinja file', function()
  t.eq('the filetype', 'jinja', filetype('motd.jinja2'))
end)

t.check('A file ending in .jinja is still a Jinja file', function()
  t.eq('the filetype', 'jinja', filetype('motd.jinja'))
end)

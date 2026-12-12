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
-- Neovim reads the highlighting rules of a language once, when the first
-- buffer of that language opens, and `jinja` lacks most of its rules until
-- `jinja_inline` is built as well. A template opened before that would leave
-- every later one with little more than its braces highlighted.

-- Opens a template once Jinja can be highlighted.
local function open(name)
  t.parsers('jinja', 'jinja_inline')
  return t.open(templates .. name)
end

t.check('An expression in a template is highlighted as Jinja', function()
  t.must_highlight(open('web.properties.j2'), 'jinja', { '{{', 'app_port', 'default', '}}' })
end)

t.check('A statement in a template is highlighted as Jinja', function()
  local statement = { '{%', 'if app_debug', 'app_debug', '%}', 'endif' }
  t.must_highlight(open('web.properties.j2'), 'jinja', statement)
end)

t.check('A comment in a template is highlighted as Jinja', function()
  t.must_highlight(open('web.properties.j2'), 'jinja', { '{#', 'Logging is quiet' })
end)

t.check('The text around the Jinja in a template is not highlighted as Jinja', function()
  local buf = open('web.properties.j2')
  -- Each of the two texts is next to Jinja that is highlighted, so finding
  -- nothing on them does not mean that nothing is highlighted at all.
  t.must_highlight(buf, 'jinja', { 'app_port', 'if app_debug' })
  t.eq('the highlights before an expression', {}, t.highlights(buf, 'listen.port', 'jinja'))
  t.eq('the highlights between two statements', {}, t.highlights(buf, 'log.level', 'jinja'))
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

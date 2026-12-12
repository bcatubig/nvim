local t = ...

local templates = 'ansible/roles/web/templates/'

t.files({
  [templates .. 'broker.properties.j2'] = table.concat({
    '# Settings of the example broker.',
    'listen.port={{ broker_port | default(9092) }}',
    'advertised.url=http://{{ broker_host }}:9092/',
    '{# Logging is quiet unless it is asked for. #}',
    '{% if broker_debug %}',
    'log.level=verbose',
    '{% endif %}',
    '',
  }, '\n'),
  [templates .. 'broker.yaml.j2'] = 'max_clients: {{ broker_max_clients }}\n',
  [templates .. 'broker.yml.j2'] = 'max_clients: {{ broker_max_clients }}\n',
  [templates .. 'broker.xml.j2'] = '<broker port="{{ broker_port }}"/>\n',
  [templates .. 'broker.html.j2'] = '<p class="broker">{{ broker_port }}</p>\n',
  [templates .. 'broker.sh.j2'] = '#!/bin/sh\nexec {{ broker_command }}\n',
  [templates .. 'broker.service.j2'] = '[Service]\nExecStart={{ broker_command }}\n',
  [templates .. 'broker.conf.j2'] = '[broker]\nport={{ broker_port }}\n',
  [templates .. 'broker.cfg.j2'] = '[broker]\nport={{ broker_port }}\n',
  [templates .. 'broker.ini.j2'] = '[broker]\nport={{ broker_port }}\n',
  [templates .. 'broker.tf.j2'] = 'variable "port" {\n  default = {{ broker_port }}\n}\n',
  [templates .. 'broker.json.j2'] = '{ "port": {{ broker_port }} }\n',
  [templates .. 'broker.toml.j2'] = 'port = {{ broker_port }}\n',
  [templates .. 'broker.toml.jinja2'] = 'port = {{ broker_port }}\n',
  [templates .. 'broker.toml.jinja'] = 'port = {{ broker_port }}\n',
  -- No language is known for `env`, and the last one is named after none.
  [templates .. 'broker.env.j2'] = 'BROKER_PORT={{ broker_port }}\n',
  [templates .. 'broker.j2'] = 'BROKER_PORT={{ broker_port }}\n',
})

-- These checks come before the ones in templates.lua, and are the first to
-- open a template. The config builds missing parsers in the background, and
-- on a new machine only after Mason has installed the tool that builds them.
-- Neovim decides once, when it first reads a template, whether it has what it
-- needs for each language in it. So no template is opened here until every
-- parser that these checks rely on is built: the two for Jinja, and the one
-- for the language of the template.

-- Whether Neovim has what it needs to highlight a language: a parser, and the
-- rules that say which part of the text gets which highlight.
local function can_highlight(lang)
  local function found(file)
    return #vim.api.nvim_get_runtime_file(file:format(lang), false) > 0
  end
  return found('parser/%s.*') and found('queries/%s/highlights.scm')
end

-- Opens a template once Jinja and the language `lang` can be highlighted.
local function open(name, lang)
  t.wait(('the parsers for Jinja and %s to be built'):format(lang), function()
    return can_highlight('jinja') and can_highlight('jinja_inline') and can_highlight(lang)
  end)
  return t.open(templates .. name)
end

-- The highlights at the first place where `text` is, each as the language
-- that gives it and its name: `properties.string`.
local function highlights(buf, text)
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

  local found = {}
  for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
    -- `spell` marks text for the spelling checker and has no colour.
    if capture.capture ~= 'spell' then
      found[#found + 1] = capture.lang .. '.' .. capture.capture
    end
  end
  table.sort(found)
  return found
end

-- The languages that highlight the first place where `text` is.
local function languages(buf, text)
  local found = {}
  for _, highlight in ipairs(highlights(buf, text)) do
    local lang = highlight:match('^[^.]+')
    if not vim.list_contains(found, lang) then
      found[#found + 1] = lang
    end
  end
  return found
end

t.check('The text of a properties template is highlighted as a properties file', function()
  local buf = open('broker.properties.j2', 'properties')
  t.eq('the languages that highlight a key', { 'properties' }, languages(buf, 'listen.port'))
  t.eq('the languages that highlight a value', { 'properties' }, languages(buf, 'verbose'))
  t.eq('the languages that highlight a comment', { 'properties' }, languages(buf, 'Settings of'))
end)

t.check('The text of a template is highlighted as the language its name gives', function()
  -- Each template, a piece of its text, and the language of that text.
  local kinds = {
    { 'broker.yaml.j2', 'max_clients', 'yaml' },
    { 'broker.yml.j2', 'max_clients', 'yaml' },
    { 'broker.xml.j2', 'broker', 'xml' },
    { 'broker.html.j2', 'class', 'html' },
    { 'broker.sh.j2', 'exec', 'bash' },
    { 'broker.service.j2', 'ExecStart', 'ini' },
    { 'broker.conf.j2', 'port', 'ini' },
    { 'broker.cfg.j2', 'port', 'ini' },
    { 'broker.ini.j2', 'port', 'ini' },
    { 'broker.tf.j2', 'variable', 'terraform' },
    { 'broker.json.j2', '"port"', 'json' },
    { 'broker.toml.j2', 'port', 'toml' },
    { 'broker.toml.jinja2', 'port', 'toml' },
    { 'broker.toml.jinja', 'port', 'toml' },
  }
  for _, kind in ipairs(kinds) do
    local name, text, lang = unpack(kind)
    local buf = open(name, lang)
    local what = ('the languages that highlight `%s` in %s'):format(text, name)
    t.eq(what, { lang }, languages(buf, text))
  end
end)

t.check('Text that a Jinja expression interrupts is highlighted as one piece', function()
  local buf = open('broker.properties.j2', 'properties')
  -- The value of `advertised.url` has an expression in the middle. Read by
  -- itself, the part after the expression would be taken for a key.
  t.eq('the languages that highlight its start', { 'properties' }, languages(buf, 'http:'))
  local what = 'the highlights of the rest of the value, which are those of its start'
  t.eq(what, highlights(buf, 'http:'), highlights(buf, ':9092/'))
end)

t.check('Jinja in a template of another language is still highlighted as Jinja', function()
  local buf = open('broker.properties.j2', 'properties')
  -- An expression, a filter, an expression in the middle of a value, a
  -- comment and a statement.
  local jinja = { '{{', 'broker_port', 'default', 'broker_host', 'Logging is quiet', '{%', 'endif' }
  for _, text in ipairs(jinja) do
    if not vim.list_contains(languages(buf, text), 'jinja') then
      error(('%s is not highlighted as Jinja'):format(text), 0)
    end
  end
end)

t.check('A template of an unknown kind is highlighted as Jinja only', function()
  for _, name in ipairs({ 'broker.env.j2', 'broker.j2' }) do
    local buf = open(name, 'jinja')
    t.eq('the languages that highlight the text of ' .. name, {}, languages(buf, 'BROKER_PORT'))
    local what = 'the languages that highlight an expression in ' .. name
    t.eq(what, { 'jinja' }, languages(buf, 'broker_port'))
  end
end)

-- Ansible files. The strings of an Ansible file are read as Jinja as well,
-- since the Jinja in them is highlighted (queries/yaml/injections.scm). So the
-- rule for templates is also asked about the text between their Jinja parts.
-- They are not templates: whatever such a file is called, that text stays a
-- string. These task files all have the same text, with that of the
-- properties template above in a string. One has a plain name. The others
-- have two endings, as a template has: one for each ending that names a
-- language.
local tasks = 'ansible/roles/web/tasks/'
local task = [[
---
- name: Write the settings of the broker
  ansible.builtin.copy:
    dest: "/etc/broker/{{ broker_name }}.properties"
    mode: "0644"
    content: |
      # Settings of the example broker.
      listen.port={{ broker_port | default(9092) }}
      advertised.url=http://{{ broker_host }}:9092/
      {% if broker_debug %}
      log.level=verbose
      {% endif %}
]]
-- Each ending, and the language that a template with that ending is read as.
local endings = {
  { 'properties', 'properties' },
  { 'yaml', 'yaml' },
  { 'yml', 'yaml' },
  { 'xml', 'xml' },
  { 'html', 'html' },
  { 'sh', 'bash' },
  { 'service', 'ini' },
  { 'conf', 'ini' },
  { 'cfg', 'ini' },
  { 'ini', 'ini' },
  { 'tf', 'terraform' },
  { 'json', 'json' },
  { 'toml', 'toml' },
}
t.files({ [tasks .. 'broker.yml'] = task })
for _, ending in ipairs(endings) do
  t.files({ [tasks .. ('broker.%s.yml'):format(ending[1])] = task })
end

-- Opens a task file once YAML, Jinja and the language `lang` can be
-- highlighted. Were the parser for `lang` not built yet, finding none of its
-- highlights in the file would say nothing.
local function open_task(name, lang)
  t.wait(('the parsers for YAML, Jinja and %s to be built'):format(lang), function()
    return can_highlight('yaml')
      and can_highlight('jinja')
      and can_highlight('jinja_inline')
      and can_highlight(lang)
  end)
  local buf = t.open(tasks .. name)
  t.eq('the filetype of ' .. name, 'yaml.ansible', vim.bo[buf].filetype)
  return buf
end

-- Every highlight of a buffer: for each line, the places where the highlights
-- change and what they are from there on. The buffer is read again for this.
-- With `whole` it is read from end to end, as `highlights` above reads it.
-- Without, it is read as Neovim reads it for the screen: the lines that are
-- shown and no others, which in a file this short are all of them. Neovim
-- does not go the same way for the two, and it is the second that is seen.
local function all_highlights(buf, whole)
  local parser = assert(vim.treesitter.get_parser(buf))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  parser:invalidate(true)
  parser:parse(whole or { 0, #lines })

  local found = {}
  for row, line in ipairs(lines) do
    local last
    for col = 1, #line do
      local names = {}
      for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
        if capture.capture ~= 'spell' then
          names[#names + 1] = capture.lang .. '.' .. capture.capture
        end
      end
      -- Two languages that highlight the same place come in no fixed order.
      table.sort(names)
      local here = table.concat(names, ' ')
      if here ~= last then
        found[#found + 1] = ('%d:%d %s'):format(row, col, here)
        last = here
      end
    end
  end
  return found
end

t.check('The strings of an Ansible file are not highlighted as another language', function()
  local buf = open_task('broker.yml', 'properties')
  local plain = all_highlights(buf)
  -- The text that the properties template has highlighted as properties.
  for _, text in ipairs({ 'Settings of', 'listen.port', 'http:', ':9092/', 'log.level', 'verbose' }) do
    t.eq(('the languages that highlight `%s`'):format(text), { 'yaml' }, languages(buf, text))
  end
  -- Finding no other language means something only where the strings are
  -- read as Jinja.
  for _, text in ipairs({ '{{', 'broker_port', 'default', 'broker_host', '{%', 'endif' }) do
    if not vim.list_contains(languages(buf, text), 'jinja') then
      error(('%s is not highlighted as Jinja'):format(text), 0)
    end
  end
  t.eq('the highlights of broker.yml, read from end to end', plain, all_highlights(buf, true))

  -- The name makes no difference.
  for _, ending in ipairs(endings) do
    local name = ('broker.%s.yml'):format(ending[1])
    local named = open_task(name, ending[2])
    local what = ('the highlights of %s, which are those of broker.yml'):format(name)
    t.eq(what, plain, all_highlights(named))
    t.eq(what .. ', read from end to end', plain, all_highlights(named, true))
  end
end)

t.check('An Ansible file is highlighted where plugin/template_host.lua is not loaded', function()
  -- `nvim --noplugin` does not load plugin/, so nothing answers the rule for
  -- templates there, and asking it is an error. A template has that error.
  -- An Ansible file must not: the rule first asks whether it is looking at
  -- one, and then goes no further. This puts Neovim in that state.
  local directive = 'set-lang-from-template-name!'
  local with_rule = all_highlights(open_task('broker.properties.yml', 'properties'))
  vim.treesitter.query.add_directive(directive, function()
    error('No handler for ' .. directive, 0)
  end, { force = true })
  local ok, err = pcall(function()
    local buf = open_task('broker.properties.yml', 'properties')
    local what = 'the highlights of broker.properties.yml, which are those it has with the rule'
    t.eq(what, with_rule, all_highlights(buf))
    t.eq(what .. ', read from end to end', with_rule, all_highlights(buf, true))
  end)
  -- Loads the file again, whatever came of that.
  vim.cmd.runtime('plugin/template_host.lua')
  if not ok then
    error(err, 0)
  end

  -- The rule is back: the properties template, read again, is as it was.
  local template = open('broker.properties.j2', 'properties')
  vim.treesitter.get_parser(template):invalidate(true)
  t.eq('the languages that highlight a key', { 'properties' }, languages(template, 'listen.port'))
end)

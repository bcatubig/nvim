local t = ...

-- Templates of a Go module, in go/.
local templates = 'go/web/templates/'

t.files({
  ['go/go.mod'] = 'module example.test/check\n\ngo 1.21\n',
  ['go/main.go'] = 'package main\n\nfunc main() {}\n',
  [templates .. 'index.html.tmpl'] = table.concat({
    '<h1 class="title">{{ .Title }}</h1>',
    '{{/* The list of items. */}}',
    '{{ range .Items }}',
    '<li>{{ . | printf "%s" }}</li>',
    '{{ end }}',
    '',
  }, '\n'),
  [templates .. 'app.yaml.gotmpl'] = 'replicas: {{ .Replicas }}\n',
  [templates .. 'nginx.conf.tmpl'] = '[server]\nport={{ .Port }}\n',
  [templates .. 'page.gohtml'] = '<p class="note">{{ .Note }}</p>\n',
  [templates .. 'comment.html.tmpl'] = '<h1>{{ .Title }}</h1>\n',
  [templates .. 'comment.gohtml'] = '<h1>{{ .Title }}</h1>\n',
  [templates .. 'comment.yaml.gotmpl'] = 'replicas: {{ .Replicas }}\n',
  -- Named after no language.
  [templates .. 'motd.tmpl'] = 'Welcome to {{ .Host }}.\n',
  -- The value of `href` has a `{{ }}` part in the middle.
  [templates .. 'link.html.tmpl'] = '<a href="/users/{{ .ID }}/edit" class="link">Edit</a>\n',
  -- Its second line ends a block that was not begun.
  [templates .. 'broken.tmpl'] = '<p>{{ .Name }}</p>\n{{ end }}\n',
  [templates .. 'comment.tmpl'] = 'Welcome to the site.\n',
})

-- Opens a template once Go templates and the language `lang` can be
-- highlighted. The config builds missing parsers in the background, and a
-- template that is opened before its parsers are there is not highlighted by
-- them.
local function open(name, lang)
  t.parsers('gotmpl', lang)
  return t.open(templates .. name)
end

-- The languages that highlight the first place where `text` is.
local function languages(buf, text)
  local found = {}
  for _, lang in ipairs({ 'gotmpl', 'html', 'yaml', 'ini' }) do
    if #t.highlights(buf, text, lang) > 0 then
      found[#found + 1] = lang
    end
  end
  return found
end

t.check('A file ending in .tmpl, .gotmpl or .gohtml is a Go template', function()
  t.parsers('gotmpl', 'html', 'yaml')
  for _, name in ipairs({ 'index.html.tmpl', 'app.yaml.gotmpl', 'page.gohtml', 'motd.tmpl' }) do
    local buf = t.open(templates .. name)
    t.eq('the filetype of ' .. name, 'gotmpl', vim.bo[buf].filetype)
  end
end)

t.check('The {{ }} parts of a Go template are highlighted', function()
  local buf = open('index.html.tmpl', 'html')
  -- A field, a comment, a statement and a function.
  t.must_highlight(buf, 'gotmpl', { '{{', 'Title', 'The list of items', 'range', 'printf', 'end' })
end)

t.check('The text of a Go template is highlighted as the language its name gives', function()
  -- Each template, a piece of its text, and the language of that text.
  local kinds = {
    { 'index.html.tmpl', 'h1', 'html' },
    { 'app.yaml.gotmpl', 'replicas', 'yaml' },
    { 'nginx.conf.tmpl', 'port', 'ini' },
    -- Whatever comes before its ending, a `.gohtml` file is a page.
    { 'page.gohtml', 'class', 'html' },
  }
  for _, kind in ipairs(kinds) do
    local name, text, lang = unpack(kind)
    local buf = open(name, lang)
    local what = ('the languages that highlight `%s` in %s'):format(text, name)
    t.eq(what, { lang }, languages(buf, text))
  end
end)

t.check('Text that a {{ }} part interrupts is highlighted as one piece', function()
  local buf = open('link.html.tmpl', 'html')
  -- Read by itself, the part of the value after the `{{ }}` would not be in
  -- quotes, and `class` would not be the name of an attribute.
  local what = 'the highlights of the rest of the value, which are those of its start'
  t.eq(what, t.highlights(buf, '/users/', 'html'), t.highlights(buf, '/edit', 'html'))
  t.eq('the languages that highlight the next attribute', { 'html' }, languages(buf, 'class'))
end)

t.check('A Go template of an unknown kind is highlighted as a Go template only', function()
  local buf = open('motd.tmpl', 'gotmpl')
  t.eq('the languages that highlight its text', {}, languages(buf, 'Welcome'))
  t.eq('the languages that highlight a field', { 'gotmpl' }, languages(buf, 'Host'))
end)

t.check('A mistake in a Go template is reported by the Go language server', function()
  t.need('gopls')
  t.need('go')
  local buf = t.open(templates .. 'broken.tmpl')
  t.attached(buf, 'gopls')
  t.eq('the lines with an error', { 2 }, function()
    return vim.tbl_map(function(diagnostic)
      return diagnostic.lnum + 1
    end, vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR }))
  end)
end)

t.check('Commenting a line disables Go template actions even in HTML and YAML', function()
  for _, name in ipairs({
    'comment.tmpl',
    'comment.html.tmpl',
    'comment.gohtml',
    'comment.yaml.gotmpl',
  }) do
    local buf = t.open(templates .. name)
    local line = vim.api.nvim_get_current_line()
    -- Put the cursor in the host language after its highlighting is active.
    vim.treesitter.get_parser(buf):parse(true)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_feedkeys('gcc', 'mx', false)
    t.eq('the comment in ' .. name, '{{/* ' .. line .. ' */}}', vim.api.nvim_get_current_line())
    vim.api.nvim_feedkeys('gcc', 'mx', false)
    t.eq('the restored line in ' .. name, line, vim.api.nvim_get_current_line())
  end
end)

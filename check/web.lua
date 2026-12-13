local t = ...
local api = vim.api
local page = table.concat({
  '<style>.box { color: red; }</style>',
  '<main>Hello</main>',
  '<script>function answer() { return 42 }</script>',
  '',
}, '\n')

t.files({
  ['web/index.html'] = page,
  ['web/layout.html.j2'] = page .. '<p>{{ title }}</p>\n',
  ['web/theme.css.j2'] = '.box { color: {{ color }}; }\n',
  ['web/tags.html'] = '\n',
  ['web/emmet.html'] = '<style>\n.box {\n}\n</style>\n<script>\n</script>\n',
  ['web/main.js'] = 'const answer=42\nconsole.log(answer)\n',
  ['web/script.ts'] = 'enum Answer { Yes = 42 }\nconsole.log(Answer.Yes)\n',
  ['web/component.jsx'] = '\n',
  ['web/component.tsx'] = 'const C = () => <button>OK</button>\n',
  ['web/nested.tsx'] = 'const V = () => <main>Before<Button />After</main>\n',
  ['web/object.ts'] = 'function f() { type Person = { name: string }; return 1 }\n',
  ['web/list.html'] = '<ul><li>First<li>Second</ul>\n',
  ['web/void.html'] = '<p>Before<img src="test.png">After</p>\n',
  ['web/style.css'] = 'a { color: red; background: #ff00ff; }\n',
  ['web/style.scss'] = '$color: red;\n',
  ['web/style.less'] = '@color: red;\n',
  ['web/checked.js'] = '// @ts-check\n/** @type {number} */\nconst count = "wrong";\n',
  ['web/plain.js'] = '/** @type {number} */\nconst size = "wrong";\n',
  ['web/lint/package.json'] = '{"eslintConfig":{},"stylelint":{"rules":{"block-no-empty":true}}}\n',
  ['web/lint/checked.css'] = '.test {}\n',
  ['web/no-lint/plain.css'] = '.test {}\n',
  ['web/config/stylelint.config.js'] = 'module.exports = { rules: {} }\n',
  ['web/config/style.css'] = '.test {}\n',
  ['web/lint/checked.js'] = 'let x = 1\n',
  ['web/no-lint/package.json'] = '{}\n',
  ['web/no-lint/plain.js'] = 'let y = 1\n',
  ['web/config/eslint.config.mjs'] = 'export default []\n',
  ['web/config/main.js'] = 'let z = 1\n',
  ['web/tw/package.json'] = '{"devDependencies":{"tailwindcss":"4"}}\n',
  ['web/tw/style.css'] = '@theme { --color-test: #fff; }\n.box { @apply flex; }\n@bad {}\n',
  ['web/site/package.json'] = '{}\n',
  ['web/site/plain.css'] = '.box { @apply flex; }\n',
  ['web/site/nested/tailwind.config.js'] = 'module.exports = {}\n',
  ['web/site/nested/style.css'] = '.box { @apply flex; }\n@bad {}\n',
})

local function keys(text)
  api.nvim_feedkeys(vim.keycode(text), 'mx', false)
end

local function edit(path)
  local buf = t.open('web/' .. path)
  t.cleanup(function()
    if MiniSnippets.session.get() then
      MiniSnippets.session.stop()
    end
    if vim.bo[buf].modified then
      vim.cmd('edit!')
    end
  end)
  return buf
end

t.check('HTML and its Jinja template highlight embedded styles and scripts', function()
  t.parsers('html', 'css', 'javascript', 'jinja', 'jinja_inline')
  for _, name in ipairs({ 'index.html', 'layout.html.j2' }) do
    local buf = edit(name)
    t.must_highlight(buf, 'html', { 'main' })
    t.must_highlight(buf, 'css', { 'color' })
    t.must_highlight(buf, 'javascript', { 'return' })
    api.nvim_win_set_cursor(0, { 3, 30 })
    keys('yix')
    t.eq('the script block', ' return 42 ', vim.fn.getreg('"'))
  end
  t.eq('template type', 'jinja', vim.bo.filetype)
  t.eq('tag automation in a template', '', vim.fn.maparg('>', 'i'))
  vim.cmd('silent write')
  t.eq(
    'unchanged template',
    vim.split(page .. '<p>{{ title }}</p>', '\n'),
    api.nvim_buf_get_lines(0, 0, -1, false)
  )
  t.must_highlight(edit('theme.css.j2'), 'css', { 'color' })
end)

t.check('Closing, renaming and void HTML tags work together', function()
  t.parsers('html')
  edit('tags.html')
  keys('i<section><Esc>')
  t.eq('the closing tag', '<section></section>', api.nvim_get_current_line())
  keys('0lciwmain<Esc>')
  t.eq('renamed tags', '<main></main>', api.nvim_get_current_line())
  keys('o<img><Esc>')
  t.eq('void element', '<img>', vim.trim(api.nvim_get_current_line()))
  api.nvim_set_current_line('<article>')
  keys('A</<Esc>')
  t.eq('closing on slash', '<article></article>', vim.trim(api.nvim_get_current_line()))
end)

t.check('Block edits leave the surrounding element or function intact', function()
  t.parsers('tsx', 'typescript', 'html')
  edit('nested.tsx')
  vim.fn.search('Button')
  keys('dix')
  t.eq(
    'no content to delete',
    'const V = () => <main>Before<Button />After</main>',
    api.nvim_get_current_line()
  )
  keys('dax')
  t.eq(
    'only the component',
    'const V = () => <main>BeforeAfter</main>',
    api.nvim_get_current_line()
  )
  vim.cmd('edit!')
  edit('object.ts')
  vim.fn.search('name')
  keys('dix')
  t.eq(
    'only the type members',
    'function f() { type Person = {}; return 1 }',
    api.nvim_get_current_line()
  )
  vim.cmd('edit!')
  edit('list.html')
  vim.fn.search('First')
  keys('dix')
  t.eq('implicit end tag', '<ul><li><li>Second</ul>', api.nvim_get_current_line())
  vim.cmd('edit!')
  edit('void.html')
  vim.fn.search('img')
  keys('dax')
  t.eq('only the void element', '<p>BeforeAfter</p>', api.nvim_get_current_line())
end)

-- Type in Insert mode and read what Neovim sends to the popup menu. Accept
-- the item labelled `label` and return true. Return false when a menu
-- without it stays up, or when none appears.
local function complete(typed, label)
  local ns = api.nvim_create_namespace('check.web.completion')
  local found, left, settle = false, false, nil
  -- Once only: a second <Esc> would wait in the queue for the next keys.
  local function leave()
    if not left then
      left = true
      api.nvim_input('<Esc>')
    end
  end
  vim.ui_attach(ns, { ext_popupmenu = true }, function(event, items)
    if event ~= 'popupmenu_show' or found then
      return
    end
    for i, item in ipairs(items) do
      if item[1] == label then
        found = true
        vim.schedule(function()
          api.nvim_input(('<C-n>'):rep(i) .. '<C-y>')
        end)
        return
      end
    end
    settle = settle or vim.defer_fn(leave, 1000)
  end)
  -- Let the completion insert its snippet before leaving insert mode.
  local done = api.nvim_create_autocmd('CompleteDone', {
    callback = function()
      if found then
        vim.schedule(leave)
      end
    end,
  })
  local timeout = vim.defer_fn(leave, 10000)
  api.nvim_feedkeys(vim.keycode(typed), 'mx!', false)
  for _, timer in ipairs({ timeout, settle }) do
    if not timer:is_closing() then
      timer:close()
    end
  end
  api.nvim_del_autocmd(done)
  vim.ui_detach(ns)
  return found
end

local function emmet(path)
  t.need('emmet-language-server')
  local buf = edit(path)
  t.attached(buf, 'emmet_language_server')
  return buf
end

t.check('Emmet completes in markup and styles but not scripts, with editable fields', function()
  t.parsers('html', 'javascript', 'css')
  emmet('emmet.html')
  t.eq('CSS offered in a style element', true, complete('2Godf', 'display: flex;'))
  t.eq('CSS expansion', 'display: flex;', vim.trim(api.nvim_get_current_line()))
  vim.cmd('edit!')
  t.eq('nothing offered in a script', false, complete('5Godf', 'display: flex;'))
  vim.cmd('edit!')
  t.eq('HTML offered', true, complete('Goul>li.item*2', 'ul>li.item*2'))
  t.eq(
    'HTML repetition',
    { '<ul>', '  <li class="item"></li>', '  <li class="item"></li>', '</ul>' },
    api.nvim_buf_get_lines(0, 6, -1, false)
  )
  t.eq('snippet session', true, MiniSnippets.session.get() ~= nil)
end)

t.check('JSX uses className and TSX recognizes components', function()
  t.parsers('javascript', 'tsx')
  emmet('component.jsx')
  t.eq('JSX offered', true, complete('idiv.box', 'div.box'))
  t.eq('JSX expansion', '<div className="box"></div>', api.nvim_get_current_line())
  MiniSnippets.session.stop()
  vim.cmd('edit!')
  keys('iconst C = () => <Card><Esc>')
  t.eq('closing tag', 'const C = () => <Card></Card>', api.nvim_get_current_line())
  keys('0f<lciwPanel<Esc>')
  t.eq('renamed tags', 'const C = () => <Panel></Panel>', api.nvim_get_current_line())
  vim.cmd('edit!')
  local buf = edit('component.tsx')
  t.must_highlight(buf, 'tsx', { 'const' })
  keys('o<Button /><Esc>')
  t.eq('self-closing component', '<Button />', vim.trim(api.nvim_get_current_line()))
end)

t.check('Standalone web files get language servers and Prettier without project linters', function()
  t.need('prettier')
  t.need('vscode-html-language-server')
  t.need('vscode-css-language-server')
  t.need('tsc')
  for file, name in pairs({
    ['index.html'] = 'html',
    ['style.css'] = 'cssls',
    ['style.scss'] = 'cssls',
    ['style.less'] = 'cssls',
    ['main.js'] = 'tsc',
    ['script.ts'] = 'tsc',
    ['component.jsx'] = 'tsc',
    ['component.tsx'] = 'tsc',
  }) do
    local buf = t.open('web/' .. file)
    local client = t.attached(buf, name)
    t.eq(file .. ' preview commands', {}, vim.fn.getcompletion('WebPreview', 'command'))
    t.eq(file .. ' code lenses', false, vim.lsp.codelens.is_enabled({ bufnr = buf }))
    for _, key in ipairs({ 'rr', 'wp', 'ws', 'cl' }) do
      t.eq(file .. ' execution key ' .. key, {}, vim.fn.maparg('<leader>' .. key, 'n', false, true))
    end
    if name == 'tsc' then
      t.eq(file .. ' native server', 'typescript-go', client.server_info.name)
      t.eq(
        file .. ' compiler version',
        true,
        vim.version.parse(client.server_info.version).major >= 7
      )
    end
    t.eq(file .. ' formatter', 'prettier', require('conform').list_formatters(buf)[1].name)
    for _, excluded in ipairs({ 'tailwindcss', 'eslint', 'stylelint_lsp', 'ts_ls', 'tsgo' }) do
      t.eq(excluded .. ' in ' .. file, {}, vim.lsp.get_clients({ bufnr = buf, name = excluded }))
    end
  end
  t.open('web/main.js')
  vim.cmd('silent write')
  t.eq(
    'formatted on disk',
    { 'const answer = 42;', 'console.log(answer);' },
    vim.fn.readfile(t.path('web/main.js'))
  )
end)

t.check('CSS colors have inline swatches', function()
  t.need('vscode-css-language-server')
  local buf = t.open('web/style.css')
  t.attached(buf, 'cssls')
  local column = api.nvim_get_current_line():find('#ff00ff', 1, true) - 1
  t.wait('swatch beside #ff00ff', function()
    vim.cmd.redraw()
    local marks = api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })
    for _, mark in ipairs(marks) do
      local text = mark[4].virt_text
      if mark[3] == column and text and text[1][1] == '■ ' then
        return true
      end
    end
  end)
end)

t.check('ESLint activation stays local to configured projects', function()
  t.need('vscode-eslint-language-server')
  t.need('tsc')
  t.attached(t.open('web/lint/checked.js'), 'eslint')
  local plain = t.open('web/no-lint/plain.js')
  t.attached(t.open('web/config/main.js'), 'eslint')
  t.attached(plain, 'tsc')
  t.eq(
    'ESLint in the unrelated package',
    0,
    #vim.lsp.get_clients({ bufnr = plain, name = 'eslint' })
  )
end)

t.check('Stylelint activation respects package settings and standalone configs', function()
  t.need('stylelint-language-server')
  t.need('vscode-css-language-server')
  t.attached(t.open('web/lint/checked.css'), 'stylelint_lsp')
  local plain = t.open('web/no-lint/plain.css')
  t.attached(t.open('web/config/style.css'), 'stylelint_lsp')
  t.attached(plain, 'cssls')
  t.eq(
    'Stylelint in the unrelated package',
    0,
    #vim.lsp.get_clients({ bufnr = plain, name = 'stylelint_lsp' })
  )
end)

t.check('JavaScript type checking is opt-in', function()
  t.need('tsc')
  local plain = t.open('web/plain.js')
  t.attached(plain, 'tsc')
  local checked = t.open('web/checked.js')
  t.attached(checked, 'tsc')
  local function mismatch(buf)
    for _, d in ipairs(vim.diagnostic.get(buf)) do
      if tonumber(d.code) == 2322 then
        return true
      end
    end
    return false
  end
  t.wait('type mismatch under @ts-check', function()
    return mismatch(checked)
  end)
  t.eq('mismatch without @ts-check', false, mismatch(plain))
end)

local function check_directives(path, expected, tailwind)
  local buf = t.open(path)
  if tailwind then
    t.attached(buf, 'tailwindcss')
  end
  t.attached(buf, 'cssls')
  t.eq('unknown directives in ' .. path, { expected }, function()
    local names = {}
    for _, d in ipairs(vim.diagnostic.get(buf)) do
      if d.code == 'unknownAtRules' then
        table.insert(names, d.message:match('@%w+'))
      end
    end
    return names
  end)
end

t.check('Tailwind directives are recognized only in the configured project', function()
  t.need('tailwindcss-language-server')
  t.need('vscode-css-language-server')
  check_directives('web/tw/style.css', '@bad', true)
  check_directives('web/site/plain.css', '@apply', false)
  check_directives('web/site/nested/style.css', '@bad', true)
end)

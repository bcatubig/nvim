local t = ...
local api = vim.api
local inline = '<body><script>const end = "</body>";</script><!-- </body> --></body>'
local page = table.concat({
  '<style>.box { color: red; }</style>',
  '<main>Hello</main>',
  '<script>function answer() { return 42 }</script>',
  '',
}, '\n')

t.files({
  ['web/index.html'] = page,
  ['web/inline.html'] = inline,
  ['web/pages/about us.html'] = '<p>About</p>\n',
  ['web/.env'] = 'private\n',
  ['web/layout.html.j2'] = page .. '<p>{{ title }}</p>\n',
  ['web/theme.css.j2'] = '.box { color: {{ color }}; }\n',
  ['web/tags.html'] = '\n',
  ['web/emmet.html'] = '<style>.box { df }</style>\n<script>df</script>\n',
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
  ['web/local/node_modules/.bin/tsx'] = '#!/bin/sh\necho "local tsx"\n',
  ['web/local/example.ts'] = 'console.log("wrong runtime")\n',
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

local function need_helper(name)
  t.need('node')
  if not vim.uv.fs_stat(vim.fn.stdpath('data') .. '/web/node_modules/' .. name) then
    t.skip(name .. ' is not installed')
  end
end

t.check('Explicit Emmet follows style and script boundaries and creates editable fields', function()
  need_helper('emmet')
  t.parsers('html', 'javascript', 'css')
  edit('emmet.html')
  keys('1G0fda<Right><C-g>e<Esc>')
  t.eq('CSS expansion', '<style>.box { display: flex; }</style>', api.nvim_get_current_line())
  keys('2G0fda<Right><C-g>e<Esc>')
  t.eq('no expansion in JS', '<script>df</script>', api.nvim_get_current_line())
  keys('oul>li.item*2<C-g>e<Esc>')
  t.eq(
    'HTML repetition',
    { '<ul>', '  <li class="item"></li>', '  <li class="item"></li>', '</ul>' },
    api.nvim_buf_get_lines(0, 2, -1, false)
  )
  t.eq('snippet session', true, MiniSnippets.session.get() ~= nil)
end)

t.check('JSX uses className and TSX recognizes components', function()
  need_helper('emmet')
  t.parsers('javascript', 'tsx')
  edit('component.jsx')
  keys('idiv.box<C-g>e<Esc>')
  t.eq('JSX expansion', '<div className="box"></div>', api.nvim_get_current_line())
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

t.check('Running scripts reuses one split and prefers the local tsx', function()
  need_helper('tsx')
  -- Background checks can open and close notification floats during a run.
  -- Count the splits the script runner owns independently of those floats.
  local function splits()
    return vim.tbl_filter(function(win)
      return api.nvim_win_get_config(win).relative == ''
    end, api.nvim_tabpage_list_wins(0))
  end
  local start = #splits()
  local output
  local terminal
  t.cleanup(function()
    if terminal and api.nvim_buf_is_valid(terminal) then
      api.nvim_buf_delete(terminal, { force = true })
    end
  end)
  local cases = {
    { 'main.js', '42' },
    { 'script.ts', '42' },
    { 'local/example.ts', 'local tsx' },
  }
  for _, pair in ipairs(cases) do
    local buf = t.open('web/' .. pair[1])
    keys('<leader>rr')
    t.eq('focused script', buf, api.nvim_get_current_buf())
    local windows = splits()
    t.eq('split count', start + 1, #windows)
    output = output or windows[#windows]
    t.eq('same output split', output, windows[#windows])
    terminal = api.nvim_win_get_buf(output)
    t.eq('the output from ' .. pair[1], pair[2], function()
      return api.nvim_buf_get_lines(terminal, 0, 1, false)[1]
    end)
    t.wait('script exit', function()
      return vim.fn.jobwait({ vim.b[terminal].terminal_job_id }, 0)[1] ~= -1
    end)
  end
end)

t.check(
  'Live preview serves the nested page, reuses the port and honors a root override',
  function()
    need_helper('mrmime')
    t.need('curl')
    local preview = require('config.web.preview')
    local opened
    t.set(vim.ui, 'open', function(url)
      opened = url
    end)
    t.cleanup(preview.stop)
    t.open('web/pages/about us.html')
    vim.cmd.WebPreview()
    local url = t.wait('preview URL', function()
      return opened
    end)
    local origin = assert(url:match('^(http://127%.0%.0%.1:%d+)/pages/about%%20us.html$'), url)
    local function fetch(path)
      return vim.system({ 'curl', '--max-time', '3', '-fsS', path }, { text = true }):wait()
    end
    local body = fetch(url).stdout
    t.eq('page', true, body:find('<p>About</p>', 1, true) ~= nil)
    t.eq('reload script', true, body:find('EventSource', 1, true) ~= nil)
    local served = fetch(origin .. '/inline.html').stdout
    t.eq('intact inline script and comment', true, served:find(inline, 1, true) ~= nil)
    t.eq('reload after the page', true, served:find('EventSource', #inline + 1, true) ~= nil)
    for _, path in ipairs({ '/.env', '/layout.html.j2' }) do
      t.eq('private file ' .. path, 22, fetch(origin .. path).code)
    end
    vim.cmd.WebPreview()
    t.eq('same URL', url, opened)
    t.eq('debugger target', url, require('dap').configurations.html[1].url())
    opened = nil
    vim.cmd.WebPreview(t.path('web/pages'))
    t.wait('explicit root', function()
      return opened
    end)
    t.eq('page below override', true, opened:match('/about%%20us.html$') ~= nil)
    vim.cmd.WebPreviewStop()
    t.eq('stopped', nil, preview.current())
  end
)

t.check('A saved page sends a reload event and restart keeps the same page', function()
  need_helper('mrmime')
  t.need('curl')
  local preview = require('config.web.preview')
  t.set(vim.ui, 'open', function() end)
  t.cleanup(preview.stop)
  t.open('web/pages/about us.html')
  vim.cmd.WebPreview()
  local first = t.wait('preview URL', preview.current)
  local connected, reload
  local stream = vim.fn.jobstart({
    'curl',
    '-NsS',
    '--max-time',
    '8',
    (first:gsub('/pages/.*', '/__nvim_reload')),
  }, {
    on_stdout = function(_, lines)
      for _, line in ipairs(lines) do
        if line == ': connected' then
          connected = true
        end
        if line == 'data: reload' then
          reload = true
        end
      end
    end,
  })
  t.cleanup(function()
    if vim.fn.jobwait({ stream }, 0)[1] == -1 then
      vim.fn.jobstop(stream)
    end
  end)
  t.wait('the browser connection', function()
    return connected
  end)
  vim.cmd('silent write')
  t.wait('the reload event', function()
    return reload
  end)
  vim.cmd.WebPreviewRestart()
  local next_url = t.wait('the restarted server', preview.current)
  t.eq('the page after restarting', '/pages/about%20us.html', next_url:match('/pages/.*'))
end)

t.check('The TypeScript debugger stops at a breakpoint in the original source', function()
  need_helper('tsx')
  t.need('js-debug-adapter')
  local dap = require('dap')
  local buf = t.open('web/script.ts')
  t.cleanup_debugger()
  api.nvim_win_set_cursor(0, { 2, 0 })
  dap.toggle_breakpoint()
  dap.run(dap.configurations.typescript[1])
  t.wait('the TypeScript breakpoint', function()
    local session = dap.session()
    return session and session.stopped_thread_id and api.nvim_get_current_buf() == buf
  end)
  t.eq('line', 2, vim.fn.line('.'))
end)

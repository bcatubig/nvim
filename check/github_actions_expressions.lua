local t = ...

-- A workflow with expressions in each place where one is written.
local workflow = 'expressions/.github/workflows/release.yml'
local workflow_text = [[
name: Release
on:
  push:
    branches: [main]
env:
  LABEL: github.actor == 'octocat'
  CACHE: ${{ runner.os }}-build-${{ hashFiles('**/go.sum') }}
jobs:
  build:
    if: github.ref == 'refs/heads/main' && !cancelled()
    runs-on: ubuntu-latest
    strategy:
      matrix:
        go: ['1.22', '1.23']
    steps:
      - uses: actions/checkout@v4
      - name: "Build with ${{ matrix.go }}"
        run: go build ./...
      - name: 'Test on ${{ runner.arch }}'
        if: ${{ always() && github.event_name != 'pull_request' }}
        run: go test ./...
      - name: Publish
        if: >-
          ${{
            success() &&
            (github.run_attempt < 3 || inputs.force == true) &&
            github.event.release.draft != null
          }}
        run: |
          echo "Publishing ${{ github.sha }} from $HOME"
          ./publish --tag "${{ github.ref_name }}"
]]

t.files({ [workflow] = workflow_text })

-- Opens a file once everything in these files can be highlighted: YAML, the
-- shell of a script, and the two parsers that read expressions. `ghactions`
-- reads what is written between "${{" and "}}", and `gh_actions_expressions`
-- a condition that is written without them.
local function open(path)
  t.parsers('yaml', 'bash', 'ghactions', 'gh_actions_expressions')
  return t.open(path)
end

t.check('An expression in a workflow is highlighted', function()
  local buf = open(workflow)
  t.eq('the filetype', 'yaml.ghworkflow', vim.bo[buf].filetype)
  -- The first of the two expressions in the value of CACHE.
  for text, highlights in pairs({
    ['${{ runner.os'] = { 'keyword' },
    ['runner.os'] = { 'variable', 'module.builtin' },
    ['os }}-build'] = { 'variable', 'property' },
    ['}}-build'] = { 'keyword' },
  }) do
    t.eq('the highlights of ' .. text, highlights, t.highlights(buf, text, 'ghactions'))
  end
  -- The second one, and the text between the two, which is a string and no
  -- more.
  t.must_highlight(buf, 'ghactions', { '${{ hashFiles', 'hashFiles', "'**/go.sum'", '}}' })
  t.eq('the highlights between two expressions', { 'yaml.string' }, t.highlights(buf, '-build-'))
end)

t.check('A condition written without "${{ }}" is highlighted', function()
  local buf = open(workflow)
  -- The `if` of the job.
  for text, highlights in pairs({
    ["github.ref == 'refs"] = { 'variable.builtin' },
    ["ref == 'refs"] = { 'variable.member' },
    ["== 'refs"] = { 'operator' },
    ["'refs/heads/main' &&"] = { 'string' },
    ['&& !cancelled'] = { 'operator' },
    ['!cancelled'] = { 'operator' },
    ['cancelled()'] = { 'function.builtin' },
    ['()'] = { 'punctuation.bracket' },
  }) do
    local what = 'the highlights of ' .. text
    t.eq(what, highlights, t.highlights(buf, text, 'gh_actions_expressions'))
  end
  -- The same words in the value of another key are a string and no more.
  t.eq('the highlights of a value of `env`', { 'yaml.string' }, t.highlights(buf, 'github.actor'))
end)

-- A workflow with a key named `if` in each place where it is a condition,
-- and in two where it is not.
local conditions = 'expressions/.github/workflows/conditions.yml'

t.files({
  [conditions] = [[
on: push
env:
  if: github.repository
jobs:
  build:
    if: github.event_name == 'push'
    runs-on: ubuntu-latest
    steps:
      - if: runner.os == 'Linux'
        run: make
      - name: Tell
        if: env.TELL == 'yes'
        uses: ./tools/tell
        with:
          if: github.actor
]],
})

t.check('A key named `if` is a condition in a job and in a step, and nowhere else', function()
  local buf = open(conditions)
  for text, where in pairs({
    ['github.event_name'] = 'a job',
    ['runner.os'] = 'a step, as its first key',
    ['env.TELL'] = 'a step, as a later key',
  }) do
    local what = 'the highlights of the condition of ' .. where
    t.eq(what, { 'variable.builtin' }, t.highlights(buf, text, 'gh_actions_expressions'))
  end
  -- The steps of a composite action are checked with the rest of one, below.
  for text, where in pairs({
    ['github.repository'] = 'a variable',
    ['github.actor'] = 'an input of an action',
  }) do
    t.eq('the highlights of ' .. where .. ' named `if`', { 'yaml.string' }, t.highlights(buf, text))
  end
end)

t.check('An expression in a quoted string is highlighted', function()
  local buf = open(workflow)
  for text, highlights in pairs({
    -- In double quotes, and in single ones.
    ['matrix.go }}"'] = { 'variable', 'module.builtin' },
    ['go }}"'] = { 'variable', 'property' },
    ["runner.arch }}'"] = { 'variable', 'module.builtin' },
    ["arch }}'"] = { 'variable', 'property' },
  }) do
    t.eq('the highlights of ' .. text, highlights, t.highlights(buf, text, 'ghactions'))
  end
  for _, text in ipairs({ '"Build with', "'Test on" }) do
    t.eq('the highlights of ' .. text, { 'yaml.string' }, t.highlights(buf, text))
  end
end)

t.check('Every kind of part of an expression is highlighted, over several lines too', function()
  local buf = open(workflow)
  for text, highlights in pairs({
    -- The condition of a step, on one line.
    ['always()'] = { 'variable', 'function.call', 'function.builtin' },
    ['() && github.event_name'] = { 'punctuation.bracket' },
    ['&& github.event_name'] = { 'operator' },
    ["!= 'pull_request'"] = { 'operator' },
    ["'pull_request'"] = { 'string' },
    -- The condition of the next step, which takes five lines.
    ['success()'] = { 'variable', 'function.call', 'function.builtin' },
    ['(github.run_attempt'] = { 'punctuation.bracket' },
    ['github.run_attempt'] = { 'variable', 'module.builtin' },
    ['.run_attempt'] = { 'punctuation.delimiter' },
    ['run_attempt'] = { 'variable', 'property' },
    ['< 3'] = { 'operator' },
    ['3 ||'] = { 'number' },
    ['|| inputs'] = { 'operator' },
    ['== true'] = { 'operator' },
    ['true)'] = { 'boolean' },
    ['release.draft'] = { 'variable', 'property' },
    ['!= null'] = { 'operator' },
    ['null'] = { 'constant.builtin' },
  }) do
    t.eq('the highlights of ' .. text, highlights, t.highlights(buf, text, 'ghactions'))
  end
end)

t.check('A script keeps its shell highlighting beside an expression', function()
  local buf = open(workflow)
  t.must_highlight(buf, 'bash', { 'echo "Publishing', '$HOME', 'HOME"' })
  t.eq(
    'the highlights of an expression in a script',
    { 'variable', 'module.builtin' },
    t.highlights(buf, 'github.sha', 'ghactions')
  )
  t.must_highlight(buf, 'ghactions', { '${{ github.sha', 'sha }} from', 'github.ref_name' })
end)

-- Every highlight of a buffer: for each line, the places where the highlights
-- change and what they are from there on, each with its language before it.
-- With `keep`, only the highlights of the languages that it is true for.
local function all_highlights(buf, keep)
  assert(vim.treesitter.get_parser(buf)):parse(true)
  local found = {}
  for row, line in ipairs(t.lines(buf)) do
    local last = ''
    for col = 1, #line do
      local names = {}
      for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
        if capture.capture ~= 'spell' and (not keep or keep(capture.lang)) then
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

-- The languages that highlight anything in a buffer, sorted.
local function languages(buf)
  local langs = {}
  for _, place in ipairs(all_highlights(buf)) do
    for lang in place:gmatch(' ([%w_]+)%.') do
      langs[lang] = true
    end
  end
  return vim.fn.sort(vim.tbl_keys(langs))
end

local with_expressions = { 'bash', 'gh_actions_expressions', 'ghactions', 'yaml' }

t.check('A workflow that is given another filetype loses its expressions, and back', function()
  -- These wait for the Jinja parsers too: as an Ansible file, the workflow
  -- has Jinja between its braces.
  t.parsers('jinja', 'jinja_inline')
  local buf = open(workflow)
  t.eq('the languages of the workflow', with_expressions, languages(buf))

  vim.bo[buf].filetype = 'yaml'
  t.eq('the languages as plain YAML', { 'bash', 'yaml' }, languages(buf))
  vim.bo[buf].filetype = 'yaml.ghworkflow'
  t.eq('the languages as a workflow again', with_expressions, languages(buf))

  vim.bo[buf].filetype = 'yaml.ansible'
  t.eq('the languages as an Ansible file', { 'bash', 'jinja', 'yaml' }, languages(buf))
  vim.bo[buf].filetype = 'yaml.ghaction'
  t.eq('the languages as an action', with_expressions, languages(buf))

  vim.cmd('silent edit!')
  t.eq('the filetype of the workflow opened again', 'yaml.ghworkflow', vim.bo[buf].filetype)
end)

-- Whether a language is one of the two that read expressions.
local function reads_expressions(lang)
  return lang == 'ghactions' or lang == 'gh_actions_expressions'
end

t.check('Every highlight of an expression has a colour in the colour scheme', function()
  local buf = open(workflow)
  local seen = 0
  for _, place in ipairs(all_highlights(buf, reads_expressions)) do
    for lang, capture in place:gmatch(' ([%w_]+)%.([%w.]+)') do
      seen = seen + 1
      -- A highlight without a colour of its own has that of the name it is
      -- a kind of: `function.builtin` that of `function`.
      local name = ('@%s.%s'):format(capture, lang)
      while name and not next(vim.api.nvim_get_hl(0, { name = name, link = false })) do
        name = name:match('^(.+)%.[^.]+$')
      end
      t.eq(('whether %s.%s has a colour'):format(lang, capture), true, name ~= nil)
    end
  end
  t.eq('whether the workflow has such highlights', true, seen > 0)
end)

-- The metadata of a composite action.
local action = 'expressions/.github/actions/setup/action.yml'

t.files({
  [action] = [[
name: Set up
description: Installs the tools
inputs:
  version:
    description: The version to install
    default: latest
outputs:
  path:
    description: Where the tools are
    value: ${{ steps.install.outputs.path }}
runs:
  using: composite
  steps:
    - if: inputs.version != '' && runner.os == 'Linux'
      run: echo "Installing ${{ inputs.version }}"
      shell: bash
    - id: install
      run: |
        echo "path=${{ github.action_path }}/bin" >> "$GITHUB_OUTPUT"
      shell: bash
]],
})

t.check('The expressions of a composite action are highlighted', function()
  local buf = open(action)
  t.eq('the filetype', 'yaml.ghaction', vim.bo[buf].filetype)
  for text, highlights in pairs({
    -- The value of an output, a script on the line of its key, and a script
    -- on lines of its own.
    ['${{ steps.install'] = { 'keyword' },
    ['steps.install'] = { 'variable', 'module.builtin' },
    ['install.outputs'] = { 'variable', 'property' },
    ['inputs.version }}'] = { 'variable', 'module.builtin' },
    ['github.action_path'] = { 'variable', 'module.builtin' },
    ['action_path'] = { 'variable', 'property' },
  }) do
    t.eq('the highlights of ' .. text, highlights, t.highlights(buf, text, 'ghactions'))
  end
  -- The condition of a step, written without "${{ }}".
  for text, highlights in pairs({
    ["inputs.version != ''"] = { 'variable.builtin' },
    ["version != ''"] = { 'variable.member' },
    ["!= ''"] = { 'operator' },
    ['runner.os'] = { 'variable.builtin' },
    ["'Linux'"] = { 'string' },
  }) do
    local what = 'the highlights of ' .. text
    t.eq(what, highlights, t.highlights(buf, text, 'gh_actions_expressions'))
  end
  t.must_highlight(buf, 'bash', { 'echo "Installing', 'echo "path=', '$GITHUB_OUTPUT' })
  t.must_highlight(buf, 'yaml', { 'name', 'Set up', 'using', 'composite', 'shell' })
end)

-- The text of the workflow in a file that is not one.
local plain = 'expressions/release.yml'

t.files({ [plain] = workflow_text })

t.check(
  'The text of a workflow has no expressions as plain YAML, and nothing else differs',
  function()
    local as_workflow = open(workflow)
    local others = all_highlights(as_workflow, function(lang)
      return not reads_expressions(lang)
    end)
    -- Finding no expression means something only where there could be one.
    t.eq('the languages of the workflow', with_expressions, languages(as_workflow))

    local as_yaml = open(plain)
    t.eq('the filetype of ' .. plain, 'yaml', vim.bo[as_yaml].filetype)
    t.eq('the languages of the same text as plain YAML', { 'bash', 'yaml' }, languages(as_yaml))
    local what =
      'the highlights of the workflow as YAML and as shell, which are those of plain YAML'
    t.eq(what, all_highlights(as_yaml), others)
  end
)

-- Files of other kinds with "${{" and with a key named `if` in them: a task
-- file of the Ansible role, the values of a Helm chart, and YAML in a
-- Markdown file.
local task = 'ansible/roles/web/tasks/expressions.yml'
local values = 'expressions/charts/web/values.yaml'
local notes = 'expressions/notes.md'

t.files({
  [task] = [[
---
- name: Say which commit is deployed
  ansible.builtin.debug:
    msg: "Deployed ${{ github.sha }}"
  vars:
    if: github.ref == 'refs/heads/main'
]],
  [values] = [[
---
image:
  tag: "${{ .Values.tag }}"
deploy:
  if: github.ref == 'refs/heads/main'
]],
  [notes] = [[
# Release

```yaml
jobs:
  build:
    if: github.ref == 'refs/heads/main'
    steps:
      - run: echo "${{ github.sha }}"
```
]],
})

t.check('Expressions are highlighted in workflows and actions only', function()
  t.parsers('jinja', 'jinja_inline', 'markdown', 'markdown_inline')
  -- Finding no expression means something only where there could be one.
  t.eq('the languages of the workflow', with_expressions, languages(open(workflow)))

  for path, kind in pairs({
    [task] = { filetype = 'yaml.ansible', lang = 'jinja' },
    [values] = { filetype = 'yaml', lang = 'yaml' },
    [notes] = { filetype = 'markdown', lang = 'bash' },
  }) do
    local buf = open(path)
    t.eq('the filetype of ' .. path, kind.filetype, vim.bo[buf].filetype)
    local langs = languages(buf)
    -- The text was read: as Jinja in the Ansible file, and as YAML with a
    -- script in it in the Markdown file.
    t.eq(
      ('whether %s has %s highlights'):format(path, kind.lang),
      true,
      vim.list_contains(langs, kind.lang)
    )
    t.eq('the languages of expressions in ' .. path, {}, vim.tbl_filter(reads_expressions, langs))
  end
end)

-- An action.yml that is not in one of the places where GitHub looks for one:
-- its text says whether it is the metadata of an action.
local draft = 'expressions/tools/lint/action.yml'
local settings = 'name: Lint\nsummary: ${{ github.repository }} is linted\n'
local metadata = settings
  .. 'runs:\n  using: composite\n  steps:\n'
  .. '    - run: echo "${{ inputs.paths }}"\n      shell: bash\n'

t.files({ [draft] = settings })

t.check('A file that becomes an action on being saved gets its expressions, and back', function()
  t.set(vim.g, 'disable_autoformat', true)
  local buf = open(draft)
  local function save_as(text)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(vim.trim(text), '\n'))
    vim.cmd('silent write')
    return vim.bo[buf].filetype
  end
  t.eq('the filetype at first', 'yaml', vim.bo[buf].filetype)
  t.eq('the languages at first', { 'yaml' }, languages(buf))

  t.eq('the filetype once it says what runs it', 'yaml.ghaction', save_as(metadata))
  t.eq('the languages of the action', { 'bash', 'ghactions', 'yaml' }, languages(buf))
  t.eq(
    'the highlights of an expression that was there before',
    { 'variable', 'module.builtin' },
    t.highlights(buf, 'github.repository', 'ghactions')
  )

  t.eq('the filetype once it is an action no more', 'yaml', save_as(settings))
  t.eq('the languages afterwards', { 'yaml' }, languages(buf))
end)

-- A workflow to type in.
local typed = 'expressions/.github/workflows/typed.yml'

t.files({ [typed] = 'on: push\nenv:\n  SHA: none\n' })

t.check('An expression is highlighted while it is typed, without an error', function()
  local buf = open(typed)
  local key = t.highlights(buf, 'SHA', 'yaml')
  t.eq('whether the key is highlighted', true, #key > 0)

  -- Types keys and returns the last line, once Neovim has drawn it.
  local function type_keys(keys)
    t.keys(keys)
    vim.cmd.redraw()
    t.eq('the error that Neovim reports after ' .. keys, '', vim.v.errmsg)
    t.eq('the highlights of the key after ' .. keys, key, t.highlights(buf, 'SHA', 'yaml'))
    return t.lines(buf)[3]
  end
  local function expression(text)
    return t.highlights(buf, text, 'ghactions')
  end

  -- The closing braces come by themselves: mini.pairs adds them.
  t.eq('the line', '  SHA: ${{}}', type_keys('Gcc  SHA: ${{<Esc>'))
  t.eq('the highlights of the braces alone', { 'keyword' }, expression('${{'))

  t.eq('the line', '  SHA: ${{ github}}', type_keys('a github<Esc>'))
  t.eq('the highlights of a name', { 'variable' }, expression('github'))

  -- A name that still lacks what comes after its dot.
  t.eq('the line', '  SHA: ${{ github.}}', type_keys('a.<Esc>'))
  t.eq('the highlights before an unfinished name', { 'keyword' }, expression('${{'))

  t.eq('the line', '  SHA: ${{ github.sha }}', type_keys('asha <Esc>'))
  t.eq('the highlights of the context', { 'variable', 'module.builtin' }, expression('github'))
  t.eq('the highlights of the property', { 'variable', 'property' }, expression('sha'))

  -- An expression that is not closed.
  t.eq('the line', '  SHA: ${{ github.sha ', type_keys('$xx'))
  t.eq('the highlights of the context', { 'variable', 'module.builtin' }, expression('github'))

  vim.cmd('silent edit!')
end)

-- What a workflow looks like on a machine that lacks the parsers for
-- expressions, or has only a part of what they need. A second Neovim shows
-- it: this one has them, and cannot be without. It is started without
-- init.lua, so that it installs nothing, and with a data directory that
-- holds links to what it is to have of this one's parsers and rules.
local printer = '../expressions-tools/highlights.lua'

t.files({
  -- Prints the filetype of the file that Neovim was started with, and the
  -- highlights of four places in it.
  [printer] = [[
local buf = vim.api.nvim_get_current_buf()
vim.treesitter.start(buf)
vim.treesitter.get_parser(buf):parse(true)
vim.cmd.redraw()
io.stdout:write(vim.bo[buf].filetype, '\n')
for _, text in ipairs({ 'jobs', 'echo', 'github.sha', "github.ref == 'refs" }) do
  local names = {}
  for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local col = line:find(text, 1, true)
    if col then
      for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
        if capture.capture ~= 'spell' then
          names[#names + 1] = capture.lang .. '.' .. capture.capture
        end
      end
      break
    end
  end
  table.sort(names)
  io.stdout:write(text, ': ', table.concat(names, ' '), '\n')
end
]],
})

-- Starts a Neovim that has these parsers and the rules of these languages,
-- on the workflow. Returns what it printed, and what it printed as errors.
local function shown_with(name, parsers, rules)
  local site = vim.fs.joinpath(t.path('../expressions-data'), name, 'nvim', 'site')
  for kind, langs in pairs({ parser = parsers, queries = rules }) do
    vim.fn.mkdir(vim.fs.joinpath(site, kind), 'p')
    for _, lang in ipairs(langs) do
      local found = kind == 'parser'
          and vim.api.nvim_get_runtime_file(('parser/%s.*'):format(lang), false)[1]
        or vim.fs.dirname(
          vim.api.nvim_get_runtime_file(('queries/%s/highlights.scm'):format(lang), false)[1]
        )
      assert(vim.uv.fs_symlink(found, vim.fs.joinpath(site, kind, vim.fs.basename(found))))
    end
  end
  local neovim = vim.system(
    {
      vim.v.progpath,
      '--headless',
      '-u',
      'NORC',
      '-c',
      'luafile ' .. vim.fn.fnameescape(t.path(printer)),
      '-c',
      'qall!',
      t.path(workflow),
    },
    { text = true, env = { XDG_DATA_HOME = vim.fs.joinpath(t.path('../expressions-data'), name) } }
  )
  local result = neovim:wait(30000)
  return result.stdout, result.stderr
end

t.check(
  'Without the parsers for expressions a workflow is highlighted as YAML and shell',
  function()
    t.parsers('yaml', 'bash', 'ghactions', 'gh_actions_expressions')
    local usual = { 'yaml', 'bash' }
    local everything = { 'yaml', 'bash', 'ghactions', 'gh_actions_expressions' }

    -- The second Neovim shows expressions when it has what they need, so that
    -- showing none means something.
    local complete, errors = shown_with('complete', everything, everything)
    t.eq('what Neovim printed as errors with everything', '', errors)
    t.eq(
      'what a workflow looks like with everything',
      table.concat({
        'yaml.ghworkflow',
        'jobs: yaml.property yaml.string',
        'echo: bash.function.builtin bash.function.call yaml.string',
        'github.sha: ghactions.module.builtin ghactions.variable yaml.string',
        "github.ref == 'refs: gh_actions_expressions.variable.builtin yaml.string",
        '',
      }, '\n'),
      complete
    )

    local without = table.concat({
      'yaml.ghworkflow',
      'jobs: yaml.property yaml.string',
      'echo: bash.function.builtin bash.function.call yaml.string',
      'github.sha: yaml.string',
      "github.ref == 'refs: yaml.string",
      '',
    }, '\n')
    for name, has in pairs({
      -- Before the parsers are built, and where they cannot be.
      ['neither parsers nor rules'] = { parsers = usual, rules = usual },
      -- An install that stopped half-way, either way round.
      ['parsers without their rules'] = { parsers = everything, rules = usual },
      ['rules without their parsers'] = { parsers = usual, rules = everything },
    }) do
      local shown, printed = shown_with(name:gsub(' ', '-'), has.parsers, has.rules)
      t.eq('what Neovim printed as errors with ' .. name, '', printed)
      t.eq('what a workflow looks like with ' .. name, without, shown)
    end
  end
)

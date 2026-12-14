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

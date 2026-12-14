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

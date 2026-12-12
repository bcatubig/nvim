local t = ...

-- A task file of the role, with Jinja in its strings.
local tasks = 'ansible/roles/web/tasks/release.yml'

t.files({
  [tasks] = [[
---
- name: Unpack the release
  ansible.builtin.unarchive:
    src: "{{ web_release_dir }}/web-{{ web_version | default('latest') }}.tar.gz"
    dest: /srv/web

- name: List the servers behind the proxy
  ansible.builtin.copy:
    dest: /etc/web/upstreams.conf
    mode: "0644"
    content: |
      {% for host in groups['web'] %}
      server {{ host }}:8080;
      {% endfor %}

- name: Count the files of the release
  ansible.builtin.shell:
    cmd: find {{ web_root }} -type f | wc -l
  changed_when: false
]],
})

-- YAML that is not Ansible and has braces of its own: a GitHub workflow, and
-- the values of a Helm chart. The workflow is not the one of check/ansible.lua,
-- which is opened there before these checks have waited for the YAML parser.
local workflow = '.github/workflows/lint.yml'
local values = 'charts/web/values.yaml'

t.files({
  [workflow] = [[
name: CI
on: push
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: echo "Linting ${{ github.sha }}"
]],
  [values] = [[
---
image:
  repository: "{{ .Values.registry }}/web"
]],
})

-- A playbook that nothing marks as Ansible: it has no ansible.cfg above it
-- and is in none of the usual folders.
local playbook = 'restart.yml'

t.files({
  [playbook] = [[
---
- name: Restart the web servers one at a time
  hosts: web
  serial: 1
  tasks:
    - name: Restart the web server
      ansible.builtin.service:
        name: "{{ web_service }}"
        state: restarted
]],
})

-- Opens a file once everything in these files can be highlighted. A file
-- with Jinja in it that is highlighted before both Jinja parsers are there
-- spoils the Jinja highlighting of every later one (see check/templates.lua).
local function open(path)
  t.parsers('yaml', 'bash', 'jinja', 'jinja_inline')
  return t.open(path)
end

t.check('An expression in a string of an Ansible file is highlighted as Jinja', function()
  local expression = { '{{', 'web_release_dir', '}}', 'web_version', 'default', "'latest'" }
  t.must_highlight(open(tasks), 'jinja', expression)
end)

t.check('The text around an expression is still highlighted as a string', function()
  local buf = open(tasks)
  -- Both texts are in a string that has expressions which are highlighted.
  t.must_highlight(buf, 'jinja', { 'web_release_dir', 'web_version' })
  for _, text in ipairs({ '/web-', '.tar.gz' }) do
    t.eq('the YAML highlights of ' .. text, { 'string' }, t.highlights(buf, text, 'yaml'))
    t.eq('the Jinja highlights of ' .. text, {}, t.highlights(buf, text, 'jinja'))
  end
end)

t.check('A statement in a string of several lines is highlighted as Jinja', function()
  local buf = open(tasks)
  local statement = { '{%', 'for host', 'groups', '%}', '{{ host', 'host }}', 'endfor' }
  t.must_highlight(buf, 'jinja', statement)
  t.eq('the Jinja highlights between the statements', {}, t.highlights(buf, 'server', 'jinja'))
end)

t.check('A command in an Ansible file is still highlighted as shell', function()
  local buf = open(tasks)
  t.must_highlight(buf, 'bash', { 'find', '-type f', '| wc', 'wc -l' })
  t.must_highlight(buf, 'jinja', { 'web_root' })
end)

-- Fails unless a file is plain YAML and these texts in it are highlighted as
-- YAML only. Returns its buffer.
local function expect_no_jinja(path, texts)
  -- Finding no Jinja highlight means something only where there could be one.
  t.must_highlight(open(tasks), 'jinja', { 'web_release_dir' })

  local buf = open(path)
  t.eq('the filetype of ' .. path, 'yaml', vim.bo[buf].filetype)
  t.must_highlight(buf, 'yaml', texts)
  for _, text in ipairs(texts) do
    t.eq('the Jinja highlights of ' .. text, {}, t.highlights(buf, text, 'jinja'))
  end
  return buf
end

t.check('An expression in a GitHub workflow is not highlighted as Jinja', function()
  expect_no_jinja(workflow, { '{{', 'github.sha', '}}' })
end)

t.check('A template in the values of a Helm chart is not highlighted as Jinja', function()
  expect_no_jinja(values, { '{{', 'Values.registry', '}}' })
end)

t.check('Jinja highlighting follows a filetype that is set by hand', function()
  local buf = expect_no_jinja(playbook, { '{{', 'web_service', '}}' })

  vim.bo[buf].filetype = 'yaml.ansible'
  t.must_highlight(buf, 'jinja', { '{{', 'web_service', '}}' })

  vim.bo[buf].filetype = 'yaml'
  t.eq('the Jinja highlights as plain YAML again', {}, t.highlights(buf, 'web_service', 'jinja'))
end)

-- YAML in a file of another kind: a block in a Markdown file.
local notes = 'notes/release.md'

t.files({
  [notes] = [[
# Release

```yaml
web_version: "1.4.2"
```
]],
})

t.check('Neovim started with -u NORC reads a YAML block in Markdown without an error', function()
  t.parsers('yaml')
  -- Neovim started that way does not read init.lua. It still finds the rules
  -- for the Jinja in YAML, which ask whether they are looking at an Ansible
  -- buffer, and it asks them about every piece of YAML it reads.
  local read_all = 'lua vim.treesitter.get_parser(0):parse(true)'
  local say_language_of_block = 'lua io.stdout:write('
    .. 'vim.treesitter.get_parser(0):language_for_range({ 3, 0, 3, 11 }):lang())'
  local neovim = vim.system({
    vim.v.progpath,
    '--headless',
    '-u',
    'NORC',
    '-c',
    read_all,
    '-c',
    say_language_of_block,
    '-c',
    'qall!',
    t.path(notes),
  }, { text = true })
  local result = neovim:wait(30000)
  t.eq('what Neovim printed', '', result.stderr)
  -- No error means something only where the block was read as YAML.
  t.eq('the language the block was read as', 'yaml', result.stdout)
end)

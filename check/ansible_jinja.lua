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
-- which is opened there before these checks have waited for the YAML parser:
-- a file that is opened before its parser is built is not highlighted until
-- it is opened again.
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

-- Whether Neovim has what it needs to highlight a language: a parser, and the
-- rules that say which part of the text gets which highlight.
local function can_highlight(lang)
  local function found(file)
    return #vim.api.nvim_get_runtime_file(file:format(lang), false) > 0
  end
  return found('parser/%s.*') and found('queries/%s/highlights.scm')
end

-- Opens a file once everything in these files can be highlighted. The config
-- builds missing parsers in the background, and on a new machine only after
-- Mason has installed the tool that builds them, so there is always something
-- to wait for. A file with Jinja in it that is highlighted before both Jinja
-- parsers are there spoils the Jinja highlighting of every later one (see
-- check/templates.lua).
local function open_highlighted(path)
  t.wait('the YAML, shell and Jinja parsers to be built', function()
    for _, lang in ipairs({ 'yaml', 'bash', 'jinja', 'jinja_inline' }) do
      if not can_highlight(lang) then
        return false
      end
    end
    return true
  end)
  return t.open(path)
end

-- The names of the highlights that a language gives the first place where
-- `text` is: `yaml` for the file itself, `jinja` and `bash` for what is
-- written in those inside its strings.
local function highlights(buf, lang, text)
  local row, col
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    col = line:find(text, 1, true)
    if col then
      row = i
      break
    end
  end
  if not row then
    error(('%s does not contain %s'):format(vim.api.nvim_buf_get_name(buf), text), 0)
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
    if capture.lang == lang and capture.capture ~= 'spell' then
      names[#names + 1] = capture.capture
    end
  end
  return names
end

-- Fails unless each of the texts has a highlight of this language.
local function highlighted(buf, lang, texts)
  for _, text in ipairs(texts) do
    if #highlights(buf, lang, text) == 0 then
      error(('%s has no %s highlight'):format(text, lang), 0)
    end
  end
end

t.check('An expression in a string of an Ansible file is highlighted as Jinja', function()
  local buf = open_highlighted(tasks)
  highlighted(buf, 'jinja', { '{{', 'web_release_dir', '}}', 'web_version', 'default', "'latest'" })
end)

t.check('The text around an expression is still highlighted as a string', function()
  local buf = open_highlighted(tasks)
  -- Both texts are in a string that has expressions which are highlighted.
  highlighted(buf, 'jinja', { 'web_release_dir', 'web_version' })
  for _, text in ipairs({ '/web-', '.tar.gz' }) do
    t.eq('the YAML highlights of ' .. text, { 'string' }, highlights(buf, 'yaml', text))
    t.eq('the Jinja highlights of ' .. text, {}, highlights(buf, 'jinja', text))
  end
end)

t.check('A statement in a string of several lines is highlighted as Jinja', function()
  local buf = open_highlighted(tasks)
  highlighted(buf, 'jinja', { '{%', 'for host', 'groups', '%}', '{{ host', 'host }}', 'endfor' })
  t.eq('the Jinja highlights between the statements', {}, highlights(buf, 'jinja', 'server'))
end)

t.check('A command in an Ansible file is still highlighted as shell', function()
  local buf = open_highlighted(tasks)
  highlighted(buf, 'bash', { 'find', '-type f', '| wc', 'wc -l' })
  highlighted(buf, 'jinja', { 'web_root' })
end)

-- Fails unless a file is plain YAML and these texts in it are highlighted as
-- YAML only. Returns its buffer.
local function not_jinja(path, texts)
  -- Finding no Jinja highlight means something only where there could be one.
  highlighted(open_highlighted(tasks), 'jinja', { 'web_release_dir' })

  local buf = open_highlighted(path)
  t.eq('the filetype of ' .. path, 'yaml', vim.bo[buf].filetype)
  highlighted(buf, 'yaml', texts)
  for _, text in ipairs(texts) do
    t.eq('the Jinja highlights of ' .. text, {}, highlights(buf, 'jinja', text))
  end
  return buf
end

t.check('An expression in a GitHub workflow is not highlighted as Jinja', function()
  not_jinja(workflow, { '{{', 'github.sha', '}}' })
end)

t.check('A template in the values of a Helm chart is not highlighted as Jinja', function()
  not_jinja(values, { '{{', 'Values.registry', '}}' })
end)

t.check('Jinja highlighting follows a filetype that is set by hand', function()
  local buf = not_jinja(playbook, { '{{', 'web_service', '}}' })

  vim.bo[buf].filetype = 'yaml.ansible'
  highlighted(buf, 'jinja', { '{{', 'web_service', '}}' })

  vim.bo[buf].filetype = 'yaml'
  t.eq('the Jinja highlights as plain YAML again', {}, highlights(buf, 'jinja', 'web_service'))
end)

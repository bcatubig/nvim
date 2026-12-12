local t = ...

-- An Ansible project in ansible/, one folder below the top: a playbook, a
-- role with a Molecule scenario, an inventory and the list of collections.
t.files({
  ['ansible/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['ansible/playbooks/site.yml'] = [[
---
- name: Set up the web servers
  hosts: web
  roles:
    - web
]],
  ['ansible/roles/web/tasks/main.yml'] = [[
---
- name: Install the web server
  ansible.builtin.package:
    name: nginx
    state: present
  notify: Restart the web server
]],
  ['ansible/roles/web/handlers/main.yml'] = [[
---
- name: Restart the web server
  ansible.builtin.service:
    name: nginx
    state: restarted
]],
  ['ansible/roles/web/defaults/main.yml'] = '---\nweb_port: 8080\n',
  ['ansible/roles/web/vars/main.yml'] = '---\nweb_user: www-data\n',
  ['ansible/roles/web/meta/main.yml'] = '---\ndependencies: []\n',
  ['ansible/roles/web/molecule/default/molecule.yml'] = '---\nplatforms:\n  - name: instance\n',
  ['ansible/inventories/example/hosts.yaml'] = '---\nweb:\n  hosts:\n    web1.example.test:\n',
  ['ansible/requirements.yml'] = '---\ncollections:\n  - name: ansible.posix\n',
})

-- Third-party code: the same role in an installed collection, in Ansible's
-- cache, and in a collection that pip put into the virtual environment.
local third_party = [[
---
- name: Install the agent
  ansible.builtin.package:
    name: acme-agent
]]
t.files({
  ['ansible/collections/ansible_collections/acme/tools/roles/agent/tasks/main.yml'] = third_party,
  ['ansible/.ansible/roles/acme.agent/tasks/main.yaml'] = third_party,
  ['.venv/lib/python3.12/site-packages/ansible_collections/acme/tools/roles/agent/tasks/main.yml'] = third_party,
})

-- Ansible folders at the top of the project, with no ansible.cfg above them.
t.files({
  ['playbooks/db.yml'] = '---\n- name: Set up the database servers\n  hosts: db\n  roles:\n    - db\n',
  ['roles/db/tasks/main.yml'] = [[
---
- name: Install the database
  ansible.builtin.package:
    name: postgresql
    state: present
]],
  ['roles/db/handlers/main.yml'] = [[
---
- name: Restart the database
  ansible.builtin.service:
    name: postgresql
    state: restarted
]],
  ['roles/db/defaults/main.yaml'] = '---\ndb_port: 5432\n',
  ['roles/db/vars/main.yml'] = '---\ndb_user: postgres\n',
  ['roles/db/meta/main.yml'] = '---\ndependencies: []\n',
  ['group_vars/all.yml'] = '---\ntimezone: UTC\n',
  ['host_vars/db1.yaml'] = '---\ndb_port: 5433\n',
})

-- YAML that is not Ansible: a GitHub workflow, the same one in a project
-- that keeps ansible.cfg at the top of its repository, and a file that a
-- role copies to its hosts.
local workflow = [[
name: CI
on: push
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: echo "Linting ${{ github.sha }}"
]]
t.files({
  ['.github/workflows/ci.yml'] = workflow,
  ['ansible/.github/workflows/ci.yml'] = workflow,
  ['roles/db/files/compose.yaml'] = '---\nservices:\n  db:\n    image: postgres\n',
})

-- The lint configuration, at the top of the project.
t.files({
  ['.ansible-lint'] = '---\nprofile: production\n',
})

-- The same text as an Ansible file and as a plain YAML file, for the check
-- that edits both.
local settings = [[
---
web_tls:
  enabled: true
  ciphers:
    - ECDHE
    - CHACHA20
]]
t.files({
  ['ansible/group_vars/web.yml'] = settings,
  ['yaml/settings.yml'] = settings,
})

-- Fails unless each of the files opens with this filetype.
local function opens_as(filetype, paths)
  for _, path in ipairs(paths) do
    t.eq('the filetype of ' .. path, filetype, vim.bo[t.open(path)].filetype)
  end
end

t.check('YAML below a directory that holds ansible.cfg is Ansible', function()
  opens_as('yaml.ansible', {
    'ansible/playbooks/site.yml',
    'ansible/roles/web/tasks/main.yml',
    'ansible/roles/web/handlers/main.yml',
    'ansible/roles/web/defaults/main.yml',
    'ansible/roles/web/vars/main.yml',
    'ansible/roles/web/meta/main.yml',
    'ansible/inventories/example/hosts.yaml',
  })
end)

t.check('A Molecule scenario and a requirements file in an Ansible project are Ansible', function()
  opens_as('yaml.ansible', {
    'ansible/roles/web/molecule/default/molecule.yml',
    'ansible/requirements.yml',
  })
end)

t.check('YAML in one of the usual Ansible folders is Ansible without ansible.cfg', function()
  opens_as('yaml.ansible', {
    'playbooks/db.yml',
    'roles/db/tasks/main.yml',
    'roles/db/handlers/main.yml',
    'roles/db/defaults/main.yaml',
    'roles/db/vars/main.yml',
    'roles/db/meta/main.yml',
    'group_vars/all.yml',
    'host_vars/db1.yaml',
  })
end)

t.check('Third-party code inside an Ansible project stays plain YAML', function()
  opens_as('yaml', {
    'ansible/collections/ansible_collections/acme/tools/roles/agent/tasks/main.yml',
    'ansible/.ansible/roles/acme.agent/tasks/main.yaml',
    '.venv/lib/python3.12/site-packages/ansible_collections/acme/tools/roles/agent/tasks/main.yml',
  })
end)

t.check('YAML that is not Ansible stays plain YAML', function()
  opens_as('yaml', {
    '.github/workflows/ci.yml',
    'ansible/.github/workflows/ci.yml',
    'roles/db/files/compose.yaml',
  })
end)

t.check('The ansible-lint configuration is YAML', function()
  opens_as('yaml', { '.ansible-lint' })
end)

-- Opens a file and returns what the editor does with its text: how the first
-- key is highlighted, where the folds are, and what the lines are after one
-- is commented out with `gcc` and one is opened with `o` below a key. The
-- file is not saved, and the buffer is left as it was.
local function yaml_behaviour(path, filetype)
  local buf = t.open(path)
  t.eq('the filetype of ' .. path, filetype, vim.bo[buf].filetype)

  local seen = {}
  vim.cmd.redraw()
  seen.highlights = t.highlights(buf, 'web_tls', 'yaml')
  seen.folds = vim.tbl_map(vim.fn.foldlevel, vim.fn.range(1, vim.api.nvim_buf_line_count(buf)))

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  vim.cmd('normal gcc')
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  vim.cmd('normal oport: 8443')
  seen.lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  vim.cmd('silent edit!')
  return seen
end

t.check('An Ansible file is highlighted, folded, commented and indented as YAML', function()
  -- The two files are opened here for the first time, once the parser is
  -- there: no other check opens them.
  t.parsers('yaml')
  local ansible = yaml_behaviour('ansible/group_vars/web.yml', 'yaml.ansible')
  local plain = yaml_behaviour('yaml/settings.yml', 'yaml')

  t.eq('the lines of the Ansible file after editing', {
    '---',
    'web_tls:',
    '  port: 8443',
    '  # enabled: true',
    '  ciphers:',
    '    - ECDHE',
    '    - CHACHA20',
  }, ansible.lines)
  t.eq('whether a key of the Ansible file is highlighted', true, #ansible.highlights > 0)
  t.eq('whether the Ansible file has folds', true, math.max(unpack(ansible.folds)) > 0)
  t.eq('the Ansible file, compared with the same text as plain YAML', plain, ansible)
end)

local t = ...

-- The checks of filetypes. The config goes by where a file is and not by what
-- is in it, so each file holds nothing but the start of a YAML document. The
-- ones here are the exception: other check files use them, with this text.
local texts = {
  ['ansible/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['ansible/requirements.yml'] = '---\ncollections:\n  - name: ansible.posix\n',
  ['.ansible-lint'] = '---\nprofile: production\n',
}
t.files(texts)

-- Adds the files, and a check that each of them opens with this filetype.
local function opens_as(filetype, name, paths)
  for _, path in ipairs(paths) do
    t.files({ [path] = texts[path] or '---\n' })
  end
  t.check(name, function()
    for _, path in ipairs(paths) do
      t.eq('the filetype of ' .. path, filetype, vim.bo[t.open(path)].filetype)
    end
  end)
end

-- An Ansible project in ansible/, one folder below the top: a playbook, a
-- role and an inventory.
opens_as('yaml.ansible', 'YAML below a directory that holds ansible.cfg is Ansible', {
  'ansible/playbooks/site.yml',
  'ansible/roles/web/tasks/main.yml',
  'ansible/roles/web/handlers/main.yml',
  'ansible/roles/web/defaults/main.yml',
  'ansible/roles/web/vars/main.yml',
  'ansible/roles/web/meta/main.yml',
  'ansible/inventories/example/hosts.yaml',
})

opens_as(
  'yaml.ansible',
  'A Molecule scenario and a requirements file in an Ansible project are Ansible',
  {
    'ansible/roles/web/molecule/default/molecule.yml',
    'ansible/requirements.yml',
  }
)

-- Ansible folders at the top of the project, with no ansible.cfg above them.
opens_as(
  'yaml.ansible',
  'YAML in one of the usual Ansible folders is Ansible without ansible.cfg',
  {
    'playbooks/db.yml',
    'roles/db/tasks/main.yml',
    'roles/db/handlers/main.yml',
    'roles/db/defaults/main.yaml',
    'roles/db/vars/main.yml',
    'roles/db/meta/main.yml',
    'group_vars/all.yml',
    'host_vars/db1.yaml',
  }
)

-- The same role in an installed collection, in Ansible's cache, and in a
-- collection that pip put into the virtual environment.
opens_as('yaml', 'Third-party code inside an Ansible project stays plain YAML', {
  'ansible/collections/ansible_collections/acme/tools/roles/agent/tasks/main.yml',
  'ansible/.ansible/roles/acme.agent/tasks/main.yaml',
  '.venv/lib/python3.12/site-packages/ansible_collections/acme/tools/roles/agent/tasks/main.yml',
})

-- GitHub's settings, the same ones in a project that keeps ansible.cfg at
-- the top of its repository, and a file that a role copies to its hosts.
opens_as('yaml', 'YAML that is not Ansible stays plain YAML', {
  '.github/dependabot.yml',
  'ansible/.github/dependabot.yml',
  'roles/db/files/compose.yaml',
})

-- A GitHub workflow, and the same one below ansible.cfg. check/github_actions.lua
-- has the checks of what makes a file a workflow or an action.
opens_as('yaml.ghworkflow', 'A GitHub workflow is not Ansible, below ansible.cfg either', {
  '.github/workflows/ci.yml',
  'ansible/.github/workflows/ci.yml',
})

-- The lint configuration, at the top of the project.
opens_as('yaml', 'The ansible-lint configuration is YAML', { '.ansible-lint' })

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
  seen.lines = t.lines(buf)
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

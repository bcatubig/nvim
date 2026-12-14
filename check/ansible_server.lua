local t = ...

-- A playbook that upgrades a package, which is something a linter objects to.
local upgrade = [[
---
- name: Upgrade the web servers
  hosts: web
  tasks:
    - name: Upgrade the web server
      ansible.builtin.package:
        name: nginx
        state: latest
]]

-- The project of check/ansible.lua, with two more playbooks: one below
-- ansible.cfg, and one at the top, where only the lint configuration is.
t.files({
  ['.ansible-lint'] = '---\nprofile: production\n',
  ['ansible/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['ansible/playbooks/upgrade.yml'] = upgrade,
  ['playbooks/restart.yml'] = [[
---
- name: Restart the database servers
  hosts: db
  tasks:
    - name: Restart the database
      ansible.builtin.service:
        name: postgresql
        state: restarted
]],
})

-- YAML in the project that is not the project's Ansible: a GitHub workflow,
-- and a playbook of an installed collection. With them, a playbook that no
-- other check opens.
t.files({
  ['ansible/playbooks/rollback.yml'] = upgrade,
  ['.github/workflows/upgrade.yml'] = 'name: Upgrade\non: workflow_dispatch\n',
  ['ansible/collections/ansible_collections/acme/tools/playbooks/upgrade.yml'] = upgrade,
})

-- Stands in for ansible-lint, so that the checks need no Ansible and know
-- what the linter will find. It has one rule: a package is not installed
-- with `state: latest`. Each finding says with which PATH the linter was
-- run, which is how a check gets to see it.
local linter = [==[
#!/bin/sh
for file; do :; done
separator='['
for line in $(grep -n 'state: latest' "$file" | cut -d: -f1); do
  printf '%s{"type": "issue", "check_name": "package-latest", "severity": "minor"' "$separator"
  printf ', "url": "https://example.test/rules/package-latest"'
  printf ', "description": "PATH=%s"' "$PATH"
  printf ', "location": {"path": "%s", "lines": {"begin": %s}}}' "${file#"$(pwd -P)"/}" "$line"
  separator=', '
done
[ "$separator" = '[' ] && printf '['
echo ']'
]==]

-- The project's virtual environment, at the top of the project as `uv` makes
-- it. It counts as the project's because it holds Ansible, which here is a
-- program that does nothing.
t.files({
  ['.venv/bin/ansible'] = '#!/bin/sh\n',
  ['.venv/bin/ansible-lint'] = linter,
})

-- More projects, beside the first one so that its virtual environment is not
-- above them, and a folder that holds the linter, to be put on PATH. A
-- language server is started once for a project, so each check that needs it
-- started in a particular way has a project to itself.
for _, project in ipairs({ 'no-venv', 'no-linter', 'no-ansible' }) do
  t.files({
    [('../%s/ansible.cfg'):format(project)] = '[defaults]\n',
    [('../%s/upgrade.yml'):format(project)] = upgrade,
  })
end
t.files({ ['../tools/ansible-lint'] = linter })

-- The virtual environment of a project that has Ansible and no linter. Its
-- `ansible-playbook` stands in for the one of Ansible, which can check a
-- playbook for errors. This one takes `state: latest` for an error, and
-- reports it the way Ansible reports one.
t.files({
  ['../no-linter/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../no-linter/.venv/bin/ansible-playbook'] = [[
#!/bin/sh
line=$(grep -n 'state: latest' "$1" | cut -d: -f1)
[ -n "$line" ] || exit 0
echo 'ERROR! A package is upgraded.' >&2
echo "The error appears to be in '$1': line $line, column 9, but may be elsewhere." >&2
exit 4
]],
})

-- Opens a file while Neovim's PATH is `path`, which it stays until the check
-- ends, so that a language server that is started for the file is started
-- with that PATH.
local function open_with_path(path, file)
  t.set(vim.env, 'PATH', path)
  local buf = t.open(file)
  -- Neovim may start the server one turn of its event loop after the file
  -- has been opened.
  t.idle()
  return buf
end

-- Skips the check where the Ansible language server is not installed. Mason
-- installs it with `npm`, and leaves it out where there is none.
local function need_server()
  t.need('npm')
  t.need('ansible-language-server')
end

-- Waits for a finding of the stand-in linter on a buffer, and returns the
-- PATH that the linter was run with, as a list of folders.
local function linter_path(buf)
  local what = 'a finding of the linter on ' .. vim.api.nvim_buf_get_name(buf)
  return t.wait(what, function()
    for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
      local path = diagnostic.message:match('^PATH=(.*)$')
      if path then
        return vim.split(path, ':')
      end
    end
  end)
end

-- How often a language server has told Neovim what it found in a buffer. It
-- also tells when it has found nothing, so this shows when it is done.
local reports = {}
vim.api.nvim_create_autocmd('DiagnosticChanged', {
  callback = function(ev)
    reports[ev.buf] = (reports[ev.buf] or 0) + 1
  end,
})

-- Waits until a language server has reported on a buffer more often than
-- `seen` times.
local function reported(buf, seen)
  local what = 'a language server to report on ' .. vim.api.nvim_buf_get_name(buf)
  t.wait(what, function()
    return (reports[buf] or 0) > seen
  end)
end

t.check('The Ansible language server starts in the folder of ansible.cfg', function()
  need_server()
  local server = t.attached(t.open('ansible/playbooks/upgrade.yml'), 'ansiblels')
  t.eq('the folder the server was started in', t.path('ansible'), server.root_dir)
end)

t.check('Without ansible.cfg the Ansible language server starts beside .ansible-lint', function()
  need_server()
  local server = t.attached(t.open('playbooks/restart.yml'), 'ansiblels')
  t.eq(
    'the folder the server was started in',
    vim.fs.dirname(t.path('.ansible-lint')),
    server.root_dir
  )
end)

t.check("The Ansible language server runs the project's own linter", function()
  need_server()
  local path = linter_path(t.open('ansible/playbooks/upgrade.yml'))
  t.eq('where the linter looked for programs first', t.path('.venv/bin'), path[1])
end)

t.check('The Ansible language server runs the linter on PATH where a project has none', function()
  need_server()
  local path = t.path('../tools') .. ':' .. vim.env.PATH
  local ran_with = linter_path(open_with_path(path, '../no-venv/upgrade.yml'))
  t.eq('the PATH the linter ran with', vim.split(path, ':'), ran_with)
end)

t.check('The Ansible language server leaves other YAML alone', function()
  need_server()
  local others = {
    '.github/workflows/upgrade.yml',
    'ansible/collections/ansible_collections/acme/tools/playbooks/upgrade.yml',
  }
  local bufs = vim.tbl_map(t.open, others)
  -- Neovim gives a file to its servers in the order the files are opened. So
  -- once an Ansible file that is opened last has its server, the others have
  -- theirs.
  t.attached(t.open('ansible/playbooks/rollback.yml'), 'ansiblels')
  for i, path in ipairs(others) do
    local servers = vim.lsp.get_clients({ bufnr = bufs[i], name = 'ansiblels' })
    t.eq('the number of Ansible language servers on ' .. path, 0, #servers)
  end
end)

t.check('Without ansible-lint the Ansible language server has Ansible check a playbook', function()
  need_server()
  local said = t.notified()
  local buf = open_with_path(t.path_without('ansible-lint'), '../no-linter/upgrade.yml')
  local found = t.wait('Ansible to find something in the playbook', function()
    return vim.iter(vim.diagnostic.get(buf)):find(function(diagnostic)
      return diagnostic.source == 'Ansible'
    end)
  end)
  t.eq('the line of what Ansible found', 8, found.lnum + 1)
  t.eq('the notifications since the file was opened', {}, said())
end)

t.check('Without ansible-lint and Ansible a file opens and saves without a message', function()
  need_server()
  local said = t.notified()
  local path = t.path_without('ansible-lint', 'ansible-playbook')
  local buf = open_with_path(path, '../no-ansible/upgrade.yml')
  t.attached(buf, 'ansiblels')
  reported(buf, 0)
  local seen = reports[buf]
  vim.cmd('silent write')
  reported(buf, seen)
  t.eq('the notifications since the file was opened', {}, said())
  t.eq('what the server found in the file', {}, vim.diagnostic.get(buf))
end)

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
-- with `state: latest`. Each finding says with which PATH, which ansible.cfg
-- in its environment and which arguments the linter was run, which is how a
-- check gets to see them.
local linter = [==[
#!/bin/sh
for file; do :; done
separator='['
for line in $(grep -n 'state: latest' "$file" | cut -d: -f1); do
  printf '%s{"type": "issue", "check_name": "package-latest", "severity": "minor"' "$separator"
  printf ', "url": "https://example.test/rules/package-latest"'
  printf ', "description": "PATH=%s ANSIBLE_CONFIG=%s arguments=%s"' "$PATH" "${ANSIBLE_CONFIG-none}" "$*"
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
for _, project in ipairs({ 'no-venv', 'moved-venv', 'no-server', 'no-linter', 'no-ansible' }) do
  t.files({
    [('../%s/ansible.cfg'):format(project)] = '[defaults]\n',
    [('../%s/upgrade.yml'):format(project)] = upgrade,
  })
end
t.files({ ['../tools/ansible-lint'] = linter })

-- The virtual environment of a project that was moved after the environment
-- was made. Its programs name the environment's Python by the old path, on
-- their first line, and so cannot be started.
t.files({
  ['../moved-venv/.venv/bin/ansible'] = '#!/moved/away/.venv/bin/python\n',
  ['../moved-venv/.venv/bin/ansible-lint'] = '#!/moved/away/.venv/bin/python\n',
})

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

-- Projects for a Neovim that was started from a shell which names the
-- ansible.cfg of another project, as a shell does in which direnv has loaded
-- that project's settings. One has ansible.cfg, one has the lint
-- configuration only, and one has a second ansible.cfg in a folder below
-- it, for its own shell to name.
t.files({
  ['../elsewhere/ansible.cfg'] = '[defaults]\n',
  ['../own-config/ansible.cfg'] = '[defaults]\n',
  ['../own-config/upgrade.yml'] = upgrade,
  ['../no-config/.ansible-lint'] = '---\nprofile: production\n',
  ['../no-config/playbooks/upgrade.yml'] = upgrade,
  ['../chosen-config/ansible.cfg'] = '[defaults]\n',
  ['../chosen-config/staging/ansible.cfg'] = '[defaults]\n',
  ['../chosen-config/upgrade.yml'] = upgrade,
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

-- Waits for a finding of the stand-in linter on a buffer, and returns what
-- the linter was run with: the PATH, the ansible.cfg that its environment
-- named (`none` when it named none) and the arguments.
local function linter_run(buf)
  local what = 'a finding of the linter on ' .. vim.api.nvim_buf_get_name(buf)
  return t.wait(what, function()
    for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
      local path, config, arguments =
        diagnostic.message:match('^PATH=(.*) ANSIBLE_CONFIG=(.*) arguments=(.*)$')
      if path then
        return {
          path = vim.split(path, ':'),
          config = config,
          arguments = vim.split(arguments, ' '),
        }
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
  local run = linter_run(t.open('ansible/playbooks/upgrade.yml'))
  t.eq('where the linter looked for programs first', t.path('.venv/bin'), run.path[1])
end)

-- This looks at what matters, which is that the linter is told to stay off
-- the network. It does not show that the setting in after/lsp/ansiblels.lua
-- is what tells it: today's server adds `--offline` by itself, and the check
-- passes without the setting. The setting is there for a server that stops
-- doing so. How often the linter is told is not looked at.
t.check('The Ansible language server runs the linter offline', function()
  need_server()
  local run = linter_run(t.open('ansible/playbooks/upgrade.yml'))
  if not vim.tbl_contains(run.arguments, '--offline') then
    error('the linter was run without --offline: ' .. table.concat(run.arguments, ' '), 0)
  end
end)

t.check('The Ansible language server runs the linter on PATH where a project has none', function()
  need_server()
  local path = t.path('../tools') .. ':' .. vim.env.PATH
  local run = linter_run(open_with_path(path, '../no-venv/upgrade.yml'))
  t.eq('the PATH the linter ran with', vim.split(path, ':'), run.path)
end)

t.check('The Ansible language server skips a virtual environment that cannot run', function()
  need_server()
  local path = t.path('../tools') .. ':' .. vim.env.PATH
  local run = linter_run(open_with_path(path, '../moved-venv/upgrade.yml'))
  t.eq('the PATH the linter ran with', vim.split(path, ':'), run.path)
end)

-- Opens a file in a Neovim whose environment names an ansible.cfg, as it
-- does when Neovim is started from a shell that names one, and returns what
-- the linter on PATH was then run with.
local function linter_run_from_shell_of(config, file)
  t.set(vim.env, 'ANSIBLE_CONFIG', t.path(config))
  return linter_run(open_with_path(t.path('../tools') .. ':' .. vim.env.PATH, file))
end

t.check("The linter reads a project's ansible.cfg, whatever the shell named", function()
  need_server()
  local run = linter_run_from_shell_of('../elsewhere/ansible.cfg', '../own-config/upgrade.yml')
  t.eq('the ansible.cfg the linter was run with', t.path('../own-config/ansible.cfg'), run.config)
end)

t.check('The linter is not given an ansible.cfg that belongs to another project', function()
  need_server()
  local playbook = '../no-config/playbooks/upgrade.yml'
  local run = linter_run_from_shell_of('../elsewhere/ansible.cfg', playbook)
  t.eq('the ansible.cfg the linter was run with', 'none', run.config)
end)

t.check('The linter keeps an ansible.cfg that the shell named inside the project', function()
  need_server()
  local chosen = '../chosen-config/staging/ansible.cfg'
  local run = linter_run_from_shell_of(chosen, '../chosen-config/upgrade.yml')
  t.eq('the ansible.cfg the linter was run with', t.path(chosen), run.config)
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

t.check('Without the Ansible language server an Ansible file opens without a message', function()
  local said = t.notified()
  open_with_path(t.path_without('ansible-language-server'), '../no-server/upgrade.yml')
  t.eq('the notifications since the file was opened', {}, said())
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

-- The checks below are made on a real project, the one given on the command
-- line. They only read it, and everything they use is found in it.

-- A task of the project that uses a module.
---@class check.Use
---@field file string
---@field row integer the line of the task's module, counted from 0
---@field col integer the column where the module's name starts, counted from 0
---@field module string

-- The first task in a list of files whose module is one that `wanted` accepts.
---@return check.Use?
local function first_use(files, wanted)
  for _, file in ipairs(files) do
    local row = 0
    for line in io.lines(file) do
      local col, module = line:match('^%s+()([%w_.]+):')
      if col and wanted(module) then
        return { file = file, row = row, col = col - 1, module = module }
      end
      row = row + 1
    end
  end
end

-- What the checks need from the project. It is looked up once: the project's
-- own modules, by name, a task that uses a module of ansible.builtin and a
-- task that uses one of the project's own. Hidden folders are left out, and
-- so is what this config does not take for the project's Ansible.
local explored
local function explore()
  local project = t.project()
  need_server()
  if explored then
    return explored
  end

  local files, modules = {}, {}
  local function shown(dir)
    return not vim.fs.basename(dir):match('^%.')
  end
  for name, kind in vim.fs.dir(project, { depth = 12, skip = shown }) do
    local path = vim.fs.joinpath(project, name)
    if kind == 'file' and vim.filetype.match({ filename = path }) == 'yaml.ansible' then
      files[#files + 1] = path
    elseif kind == 'file' and path:match('/library/[^/]+%.py$') then
      modules[vim.fn.fnamemodify(path, ':t:r')] = path
    end
  end
  table.sort(files)

  explored = {
    top = project,
    modules = modules,
    builtin = first_use(files, function(module)
      return vim.startswith(module, 'ansible.builtin.')
    end),
    own = first_use(files, function(module)
      return modules[module] ~= nil
    end),
    -- The notifications since, which is before a file of the project is
    -- opened.
    said = t.notified(),
  }
  return explored
end

-- The buffers of the project's files that the checks have opened.
local opened = {}

-- Shows the file of a task and returns its buffer, once the Ansible language
-- server has it. The file is opened once: editing a file that is already
-- shown reads it again, and the server then starts over with it.
---@param use? check.Use
---@param missing string why the check is skipped when there is no such task
local function open_use(use, missing)
  if not use then
    t.skip(missing)
  end
  if opened[use.file] then
    vim.api.nvim_set_current_buf(opened[use.file])
  else
    vim.cmd.edit(vim.fn.fnameescape(use.file))
    opened[use.file] = vim.api.nvim_get_current_buf()
  end
  local buf = opened[use.file]
  return buf, t.attached(buf, 'ansiblels')
end

-- Asks a language server about a place in a buffer and returns its answer.
local function ask(server, buf, method, row, col)
  local params = {
    textDocument = { uri = vim.uri_from_bufnr(buf) },
    position = { line = row, character = col },
  }
  local answer = server:request_sync(method, params, 30000, buf)
  if not answer or answer.err then
    error(('no answer to %s: %s'):format(method, vim.inspect(answer and answer.err)), 0)
  end
  return answer.result
end

t.check('In the project, completion after ansible.builtin. offers module names', function()
  local use = explore().builtin
  local buf, server = open_use(use, 'no task of the project uses a module of ansible.builtin')
  local answer = ask(server, buf, 'textDocument/completion', use.row, use.col + #'ansible.builtin.')
  local offered = vim.tbl_map(function(item)
    return item.label
  end, answer and (answer.items or answer) or {})
  local what = 'whether ansible.builtin.copy is among the %d completions'
  t.eq(what:format(#offered), true, vim.tbl_contains(offered, 'ansible.builtin.copy'))
end)

t.check('In the project, hovering over a module shows its documentation', function()
  local use = explore().builtin
  local buf, server = open_use(use, 'no task of the project uses a module of ansible.builtin')
  local answer = ask(server, buf, 'textDocument/hover', use.row, use.col)
  local lines = vim.lsp.util.convert_input_to_markdown_lines(answer and answer.contents or {})
  t.eq('whether the hover has text', true, #table.concat(lines) > 0)
end)

-- Every piece of documentation has a full stop, and the server writes each
-- one with a backslash before it.
t.check("In the project, a module's documentation arrives as plain Markdown", function()
  local use = explore().builtin
  local buf, server = open_use(use, 'no task of the project uses a module of ansible.builtin')
  local answer = ask(server, buf, 'textDocument/hover', use.row, use.col)
  local text = answer and answer.contents and answer.contents.value or ''
  t.eq('whether the documentation has a full stop', true, text:find('.', 1, true) ~= nil)
  t.eq('the first HTML tag in the documentation', nil, text:match('</?%a+>'))
  t.eq('the first full stop or comma with a backslash', nil, text:match('\\[.,]'))
end)

t.check('In the project, go to definition on a module of its own opens the source', function()
  local project = explore()
  local use = project.own
  open_use(use, 'no task of the project uses a module of its own')
  vim.api.nvim_win_set_cursor(0, { use.row + 1, use.col })
  vim.lsp.buf.definition()
  t.eq('the file that is open', vim.uv.fs_realpath(project.modules[use.module]), function()
    return vim.uv.fs_realpath(vim.api.nvim_buf_get_name(0))
  end)
end)

-- The findings of the project's own lint run on a file: ansible-lint, offline,
-- run at the top of the project with the project's virtual environment and
-- its ansible.cfg, the way a project's own tooling runs it. Each finding is
-- given as its line, its rule and whether it is a warning or an error.
local function own_findings(project, file)
  local env = {
    ANSIBLE_CONFIG = vim.fs.find('ansible.cfg', { path = vim.fs.dirname(file), upward = true })[1],
  }
  local lint = 'ansible-lint'
  local bin = vim.fs.joinpath(project, '.venv', 'bin')
  if vim.fn.executable(vim.fs.joinpath(bin, lint)) == 1 then
    lint = vim.fs.joinpath(bin, lint)
    env.PATH = bin .. ':' .. vim.env.PATH
  elseif vim.fn.executable(lint) == 0 then
    t.skip('ansible-lint is not installed')
  end

  local command = { lint, '--offline', '--nocolor', '-f', 'codeclimate', file }
  local run = vim.system(command, { cwd = project, env = env, text = true }):wait(120000)
  local ok, report = pcall(vim.json.decode, run.stdout)
  if not ok then
    error(('ansible-lint gave no report on %s:\n%s'):format(file, run.stderr), 0)
  end

  local findings = {}
  for _, issue in ipairs(report) do
    local at = issue.location.positions and issue.location.positions.begin
      or issue.location.lines.begin
    local line = type(at) == 'table' and at.line or at
    local kind = issue.severity == 'minor' and 'warning' or 'error'
    findings[#findings + 1] = ('line %d: %s, %s'):format(line, issue.check_name, kind)
  end
  table.sort(findings)
  return findings
end

-- The findings of ansible-lint that a buffer shows, given in the same way.
local function shown_findings(buf)
  local findings = {}
  for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
    if diagnostic.source == 'ansible-lint' then
      local kind = diagnostic.severity == vim.diagnostic.severity.WARN and 'warning' or 'error'
      findings[#findings + 1] = ('line %d: %s, %s'):format(
        diagnostic.lnum + 1,
        diagnostic.code,
        kind
      )
    end
  end
  table.sort(findings)
  return findings
end

t.check("In the project, a file shows the findings of the project's own lint run", function()
  local project = explore()
  -- The files that the checks above open: one or two.
  local uses = {}
  for _, use in pairs({ project.builtin, project.own }) do
    uses[use.file] = use
  end
  if not next(uses) then
    t.skip('no task of the project uses a module of ansible.builtin or one of its own')
  end
  local compared = 0
  for file, use in pairs(uses) do
    local buf = open_use(use, '')
    reported(buf, 0)
    local own = own_findings(project.top, file)
    t.eq('the findings shown in ' .. file, own, shown_findings(buf))
    compared = compared + #own
  end
  t.eq("the notifications since the project's files were opened", {}, project.said())
  -- A file in which the linter finds nothing shows nothing, and so does one
  -- whose server never runs the linter.
  if compared == 0 then
    t.skip('ansible-lint finds nothing in the files that were opened, so nothing was compared')
  end
end)

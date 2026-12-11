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
-- with `state: latest`. Each finding says with which PATH and arguments the
-- linter was run, which is how a check gets to see them.
local linter = [==[
#!/bin/sh
for file; do :; done
separator='['
for line in $(grep -n 'state: latest' "$file" | cut -d: -f1); do
  printf '%s{"type": "issue", "check_name": "package-latest", "severity": "minor"' "$separator"
  printf ', "url": "https://example.test/rules/package-latest"'
  printf ', "description": "PATH=%s arguments=%s"' "$PATH" "$*"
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

-- Four more projects, beside the first one so that its virtual environment
-- is not above them, and a folder that holds the linter, to be put on PATH.
-- A language server is started once for a project, so each check that needs
-- it started in a particular way has a project to itself.
for _, project in ipairs({ 'no-venv', 'moved-venv', 'no-server', 'no-linter' }) do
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

-- The absolute path of a file beside the first project.
local function beside(path)
  return vim.fs.normalize(t.path('../' .. path))
end

-- Neovim's PATH as it would be if a program were not installed: each folder
-- that holds the program is replaced by a folder of links to the other
-- programs in it.
local function path_without(program)
  local dirs = vim.split(vim.env.PATH, ':')
  for i, dir in ipairs(dirs) do
    if vim.fn.executable(vim.fs.joinpath(dir, program)) == 1 then
      local links = beside(('without-%s/%d'):format(program, i))
      vim.fn.mkdir(links, 'p')
      for name in vim.fs.dir(dir) do
        if name ~= program then
          vim.uv.fs_symlink(vim.fs.joinpath(dir, name), vim.fs.joinpath(links, name))
        end
      end
      dirs[i] = links
    end
  end
  return table.concat(dirs, ':')
end

-- Opens a file while Neovim's PATH is `path`, so that a language server that
-- is started for the file is started with that PATH.
local function open_with_path(path, file)
  local saved = vim.env.PATH
  vim.env.PATH = path
  local ok, buf = pcall(t.open, file)
  -- Neovim may start the server one turn of its event loop after the file
  -- has been opened.
  local turned = false
  vim.schedule(function()
    turned = true
  end)
  vim.wait(1000, function()
    return turned
  end)
  vim.env.PATH = saved
  if not ok then
    error(buf, 0)
  end
  return buf
end

-- Skips the check where the Ansible language server is not installed. Mason
-- installs it with `npm`, and leaves it out where there is none.
local function need_server()
  t.need('npm')
  t.need('ansible-language-server')
end

-- Waits for a finding of the stand-in linter on a buffer, and returns the
-- PATH and the arguments the linter was run with.
local function linter_run(buf)
  local what = 'a finding of the linter on ' .. vim.api.nvim_buf_get_name(buf)
  return t.wait(what, function()
    for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
      local path, arguments = diagnostic.message:match('^PATH=(.*) arguments=(.*)$')
      if path then
        return { path = vim.split(path, ':'), arguments = vim.split(arguments, ' ') }
      end
    end
  end)
end

-- The notifications so far, as the notification history (<leader>n) has them.
local function notifications()
  return vim.tbl_map(function(notification)
    return notification.msg
  end, require('mini.notify').get_all())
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

t.check('The Ansible language server runs the linter offline', function()
  need_server()
  local run = linter_run(t.open('ansible/playbooks/upgrade.yml'))
  if not vim.tbl_contains(run.arguments, '--offline') then
    error('the linter was run without --offline: ' .. table.concat(run.arguments, ' '), 0)
  end
end)

t.check('The Ansible language server runs the linter on PATH where a project has none', function()
  need_server()
  local path = beside('tools') .. ':' .. vim.env.PATH
  local run = linter_run(open_with_path(path, '../no-venv/upgrade.yml'))
  t.eq('the PATH the linter ran with', vim.split(path, ':'), run.path)
end)

t.check('The Ansible language server skips a virtual environment that cannot run', function()
  need_server()
  local path = beside('tools') .. ':' .. vim.env.PATH
  local run = linter_run(open_with_path(path, '../moved-venv/upgrade.yml'))
  t.eq('the PATH the linter ran with', vim.split(path, ':'), run.path)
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
  local before = #notifications()
  open_with_path(path_without('ansible-language-server'), '../no-server/upgrade.yml')
  t.eq(
    'the notifications since the file was opened',
    {},
    vim.list_slice(notifications(), before + 1)
  )
end)

t.check('Without ansible-lint an Ansible file opens and saves without a message', function()
  need_server()
  local before = #notifications()
  local buf = open_with_path(path_without('ansible-lint'), '../no-linter/upgrade.yml')
  t.attached(buf, 'ansiblels')
  reported(buf, 0)
  local seen = reports[buf]
  vim.cmd('silent write')
  reported(buf, seen)
  t.eq(
    'the notifications since the file was opened',
    {},
    vim.list_slice(notifications(), before + 1)
  )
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
    -- The notifications that were there before a file of the project was
    -- opened.
    notifications = #notifications(),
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
  for file, use in pairs(uses) do
    local buf = open_use(use, '')
    reported(buf, 0)
    t.eq('the findings shown in ' .. file, own_findings(project.top, file), shown_findings(buf))
  end
  local since = vim.list_slice(notifications(), project.notifications + 1)
  t.eq("the notifications since the project's files were opened", {}, since)
end)

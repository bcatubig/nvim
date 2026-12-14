local t = ...

-- A playbook whose task names its module in short, which a linter can fix.
local short = [[
---
- name: Set up the cache servers
  hosts: cache
  tasks:
    - name: Install the cache
      package:
        name: redis
        state: present
]]

-- The playbook as the lines of a buffer, and as it is once the linter has
-- fixed it.
local before_fix = vim.split(vim.trim(short), '\n')
local fixed = {
  '---',
  '- name: Set up the cache servers',
  '  hosts: cache',
  '  tasks:',
  '    - name: Install the cache',
  '      ansible.builtin.package:',
  '        name: redis',
  '        state: present',
}

-- The fixed playbook where it installs another package: what the linter
-- makes of a playbook after `type_valkey`.
local fixed_valkey = vim.deepcopy(fixed)
fixed_valkey[7] = '        name: valkey'

-- A playbook with that and with something a linter objects to and cannot fix:
-- it upgrades a package.
local latest = short:gsub('state: present', 'state: latest')

-- Stands in for ansible-lint, so that the checks need no Ansible and know
-- what the linter will do. It has two rules. A module is named in full:
-- `package` is not, and with `--fix` it is made `ansible.builtin.package` in
-- the file. A package is not installed with `state: latest`, which it cannot
-- fix. It ends as ansible-lint does: with 2 when it leaves a finding, with 8
-- when it fixed the file and leaves none, with 0 when there was nothing to
-- find. Told to skip the first rule with `--skip-list`, it does not fix it.
-- Each run with `--fix` adds a line to the file `runs` beside its folder:
-- where it ran and with which arguments.
local linter = [==[
#!/bin/sh
for file; do :; done
fix=no
fqcn=yes
format=text
for argument; do
  case $argument in
    --fix) fix=yes ;;
    --skip-list=*fqcn*) fqcn=no ;;
    codeclimate) format=json ;;
  esac
done
status=0
if [ $fix = yes ]; then
  printf '%s\t%s\n' "$(pwd -P)" "$*" >> "$(dirname "$0")/../runs"
  if [ $fqcn = yes ] && grep -q '^ *package:' "$file"; then
    text=$(sed 's/^\( *\)package:/\1ansible.builtin.package:/' "$file")
    printf '%s\n' "$text" > "$file"
    status=8
  fi
fi
separator='['
finding() {
  for line in $(grep -n "$2" "$file" | cut -d: -f1); do
    status=2
    if [ $format = text ]; then
      printf '%s: %s:%s\n' "$1" "$file" "$line"
    else
      printf '%s{"type": "issue", "check_name": "%s", "severity": "major"' "$separator" "$1"
      printf ', "url": "https://example.test/rules/%s", "description": "%s"' "$1" "$1"
      printf ', "location": {"path": "%s", "lines": {"begin": %s}}}' "${file#"$(pwd -P)"/}" "$line"
      separator=', '
    fi
  done
}
finding fqcn '^ *package:'
finding package-latest 'state: latest'
if [ $format = json ]; then
  [ "$separator" = '[' ] && printf '['
  echo ']'
fi
exit $status
]==]

-- A project beside the first one, with the first one's shape: the lint
-- configuration and the virtual environment at the top, ansible.cfg one
-- folder down. Beside, so that the first project's linter is not above it.
-- The environment counts as the project's because it holds Ansible, which
-- here is a program that does nothing. At its top, where nothing is Ansible,
-- it has a YAML file that the linter could fix, and a Lua file.
t.files({
  ['../fix/.ansible-lint'] = '---\nprofile: production\n',
  ['../fix/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../fix/.venv/bin/ansible-lint'] = linter,
  ['../fix/ansible/ansible.cfg'] = '[defaults]\n',
  ['../fix/packages.yml'] = short,
  ['../fix/packages.lua'] = 'return { "redis" }\n',
})

-- A check that has a file fixed has that file to itself.
for _, name in ipairs({
  'keys',
  'shown',
  'undone',
  'run',
  'waiting',
  'typing',
  'closed',
  'twice',
  'saved',
  'exempt',
}) do
  t.files({ [('../fix/ansible/playbooks/%s.yml'):format(name)] = short })
end

-- The project exempts one playbook from the rule that the linter can fix, as
-- the linter reads it: by the playbook's path from where the linter is run.
t.files({
  ['../fix/ansible/.ansible-lint-ignore'] = table.concat({
    '# What is not to be changed yet.',
    'playbooks/exempt.yml yaml[line-length] skip',
    'playbooks/exempt.yml fqcn  # until the role is ported',
    'playbooks/elsewhere.yml package-latest',
    '',
  }, '\n'),
})

t.files({
  ['../fix/ansible/playbooks/upgrade.yml'] = latest,
  ['../fix/ansible/playbooks/findings.yml'] = latest,
})

-- Projects whose linter does not work, each with a playbook `site.yml` and
-- a virtual environment that holds the linter. One linter ends with an error
-- before it has looked at a file. One cannot be started: its first line
-- names a Python that is not there, as that of a linter does whose Python
-- was removed, or whose project was moved after the environment was made.
for project, broken_linter in pairs({
  ['fix-broken'] = [[
#!/bin/sh
echo 'Traceback (most recent call last):' >&2
echo "ModuleNotFoundError: No module named 'ansiblelint'" >&2
exit 1
]],
  ['fix-gone'] = '#!/removed/python3\n',
}) do
  t.files({
    [('../%s/ansible.cfg'):format(project)] = '[defaults]\n',
    [('../%s/site.yml'):format(project)] = short,
    [('../%s/.venv/bin/ansible'):format(project)] = '#!/bin/sh\n',
    [('../%s/.venv/bin/ansible-lint'):format(project)] = broken_linter,
  })
end

t.files({
  -- A project for the linter that is installed on this machine: it has no
  -- virtual environment, so the linter is the one on PATH.
  ['../fix-real/.ansible-lint'] = '---\nprofile: production\n',
  ['../fix-real/ansible.cfg'] = '[defaults]\n',
  ['../fix-real/site.yml'] = short,
  -- It exempts a second playbook from naming modules in full. That one also
  -- has a task's name begin in lower case, which the linter fixes.
  ['../fix-real/.ansible-lint-ignore'] = 'exempt.yml fqcn[action-core]\n',
  ['../fix-real/exempt.yml'] = short:gsub('Install the cache', 'install the cache'),
  -- A project that has no virtual environment, for a machine that has no
  -- linter either.
  ['../fix-none/ansible.cfg'] = '[defaults]\n',
  ['../fix-none/site.yml'] = short,
  -- A playbook in no project: nothing above it says where one begins. It is
  -- Ansible by the name of its folder.
  ['../fix-loose/playbooks/site.yml'] = short,
  -- A project whose virtual environment holds a linter and no Ansible, so
  -- that it does not count as the project's. Its linter fixes nothing.
  ['../fix-other/ansible.cfg'] = '[defaults]\n',
  ['../fix-other/site.yml'] = short,
  ['../fix-other/.venv/bin/ansible-lint'] = '#!/bin/sh\nexit 1\n',
})

-- The path of a playbook of the project `fix`, as `t.open` takes it.
local function playbook(name)
  return ('../fix/ansible/playbooks/%s.yml'):format(name)
end

-- Opens a playbook of that project and returns its buffer.
local function open(name)
  return t.open(playbook(name))
end

-- Fails unless a buffer comes to show these lines.
local function must_show(buf, expected)
  t.eq('the text of the buffer', expected, function()
    return t.lines(buf)
  end)
end

-- The copies of a file that a formatter leaves beside it: conform has a
-- program that rewrites a file work on a copy named `.conform.<number>.<name>`.
local function left_beside(path)
  local left = {}
  for name in vim.fs.dir(vim.fs.dirname(t.path(path))) do
    if name:match('^%.conform%.') then
      left[#left + 1] = name
    end
  end
  return left
end

-- Changes the package that the playbook in a buffer installs, without saving.
local function type_valkey(buf)
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { '        name: valkey' })
end

-- The runs of the stand-in linter with `--fix` so far, oldest first: where
-- each one ran and with which arguments.
local function fix_runs()
  local runs = {}
  local log = t.path('../fix/.venv/runs')
  for _, line in ipairs(vim.uv.fs_stat(log) and vim.fn.readfile(log) or {}) do
    local cwd, arguments = unpack(vim.split(line, '\t'))
    runs[#runs + 1] = { cwd = cwd, arguments = vim.split(arguments, ' ') }
  end
  return runs
end

-- Waits until no linter is at work on a file any more, or on a copy of it.
local function linter_ended(path)
  local file = t.path(path)
  -- As `pgrep` reads it: the file's name, with or without what makes it the
  -- name of a copy.
  local either = ('%s/(\\.conform\\.[0-9]+\\.)?%s'):format(
    vim.fs.dirname(file),
    vim.fs.basename(file)
  )
  t.wait('the linter to have ended', function()
    return vim.fn.executable('pgrep') == 0 or vim.system({ 'pgrep', '-f', either }):wait().code ~= 0
  end)
  t.idle()
end

-- Waits until a fix that the format key started on a file has come to its
-- end, whatever came of it: the stand-in linter has been run more often than
-- `runs` times, and its copy of the file is gone, which is the last thing
-- before the buffer is given the fix.
local function fix_ended(path, runs)
  t.wait('the linter to have been started', function()
    return #fix_runs() > runs
  end)
  t.eq('the copies beside ' .. path, {}, function()
    return left_beside(path)
  end)
  t.idle()
end

-- Opens a file where the Ansible language server is not installed, which it
-- stays until the check ends. The server has things of its own to say about
-- a linter that does not work.
local function open_without_server(file)
  return t.open_with_path(t.path_without('ansible-language-server'), file)
end

-- Which mapping <leader>cf has in the buffer that is shown, as
-- `:nmap <buffer> <leader>cf` and `:nmap <leader>cf` tell it.
local function format_key()
  local mapping = vim.fn.maparg('<leader>cf', 'n', false, true)
  if vim.tbl_isempty(mapping) then
    return 'none'
  end
  return mapping.buffer == 1 and "the buffer's own" or 'the one every buffer has'
end

-- Types the format key in a buffer where it is not to fix anything, and
-- fails if it has the linter run all the same.
local function must_not_fix(path)
  local runs = #fix_runs()
  t.keys('<leader>cf')
  -- A linter that the key started has been started by now, and has said so
  -- once it has ended.
  linter_ended(path)
  t.eq('the number of times the linter was run for ' .. path, runs, #fix_runs())
end

-- On a fresh setup Mason can finish installing tools while a fix runs.
-- Installer progress cannot signal that the linter has finished. Keep
-- installation errors and all other unexpected notifications visible.
local function fix_notifications()
  local notified = t.notified()
  return function()
    return vim.tbl_filter(function(message)
      return not message:match('^[%w._%-]+: installing$')
        and not message:match('^[%w._%-]+: successfully installed$')
    end, notified())
  end
end

-- Types the format key, and fails unless a notification follows that has
-- `text` in it.
local function must_say_after_format_key(text)
  local said = fix_notifications()
  t.keys('<leader>cf')
  t.wait('a notification', function()
    return #said() > 0
  end)
  t.idle()
  local with_text = vim.tbl_filter(function(message)
    return message:find(text, 1, true) ~= nil
  end, said())
  if #with_text == 0 then
    error(('no notification has `%s` in it: %s'):format(text, vim.inspect(said())), 0)
  end
end

-- What `:ConformInfo` shows of what the formatters have had to say: the
-- lines of conform's log.
local function formatter_log()
  local log = require('conform.log').get_logfile()
  return vim.uv.fs_stat(log) and table.concat(vim.fn.readfile(log), '\n') or ''
end

-- Fails unless the format key, typed in a file whose linter does not work,
-- says that the formatter failed, has `why` among what `:ConformInfo` shows
-- and leaves the file as it was.
local function must_refuse(file, why)
  local buf = open_without_server(file)
  local before = t.lines(buf)
  must_say_after_format_key('Formatter failed')
  local what = ('whether `%s` is in what :ConformInfo shows:\n%s'):format(why, formatter_log())
  t.eq(what, true, formatter_log():find(why, 1, true) ~= nil)
  t.eq('the text of the buffer', before, t.lines(buf))
  t.eq('the text of the file', before, vim.fn.readfile(t.path(file)))
  t.eq('the copies beside the file', {}, left_beside(file))
end

t.check('In other YAML and in Lua the format key does not run ansible-lint', function()
  -- Both files are in a project that has a linter to run.
  for _, path in ipairs({ '../fix/packages.yml', '../fix/packages.lua' }) do
    local buf = t.open(path)
    local before = t.lines(buf)
    t.eq('the format key in ' .. path, 'the one every buffer has', format_key())
    must_not_fix(path)
    t.eq('the text of ' .. path, before, t.lines(buf))
  end
end)

t.check('A buffer that is made plain YAML gets the format key back', function()
  local buf = open('keys')
  local before = t.lines(buf)
  vim.bo[buf].filetype = 'yaml'
  t.eq('the format key as plain YAML', 'the one every buffer has', format_key())
  must_not_fix(playbook('keys'))
  t.eq('the text of the buffer as plain YAML', before, t.lines(buf))

  -- Made Ansible again, the buffer has the key that fixes its file.
  vim.bo[buf].filetype = 'yaml.ansible'
  t.keys('<leader>cf')
  must_show(buf, fixed)
end)

t.check(
  'The format key fixes an Ansible file with ansible-lint, as edits that are not saved',
  function()
    local buf = open('shown')
    local said = fix_notifications()
    t.keys('<leader>cf')
    must_show(buf, fixed)
    -- The fix is an edit like any other: the file has it once it is saved.
    t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
    t.eq('the text of the file', before_fix, vim.fn.readfile(t.path(playbook('shown'))))
    -- The linter ends with a status of its own when it has fixed a file.
    t.idle()
    t.eq('the notifications since the key', {}, said())
    -- The linter works on a copy beside the file, which is gone afterwards.
    t.eq('the files beside the playbook that the fix left', {}, left_beside(playbook('shown')))
  end
)

t.check('One undo after the format key brings back the text from before the key', function()
  local buf = open('undone')
  type_valkey(buf)
  -- Prettier would collapse these spaces on an ordinary save.
  vim.api.nvim_buf_set_lines(buf, 2, 3, false, { '  hosts:     cache' })
  local before = t.lines(buf)
  t.keys('<leader>cf')
  local expected = vim.deepcopy(fixed_valkey)
  expected[3] = before[3]
  must_show(buf, expected)

  vim.cmd('silent undo')
  -- With what was typed before the key and not saved then: the undo takes
  -- back the linter's changes and no more.
  t.eq('the text of the buffer after one undo', before, t.lines(buf))
  t.eq('whether the buffer has unsaved changes after it', true, vim.bo[buf].modified)
  if vim.fn.executable('prettier') == 1 then
    vim.cmd('silent write')
    t.eq('spacing after an ordinary save', '  hosts: cache', t.lines(buf)[3])
  end
end)

t.check("The format key runs the project's own ansible-lint, offline and in the project", function()
  local buf = open('run')
  local runs = #fix_runs()
  t.keys('<leader>cf')
  must_show(buf, fixed)

  -- The stand-in that keeps this list is the one in the project's virtual
  -- environment, which is in a folder above the project's root.
  local all = fix_runs()
  t.eq("the number of runs of the project's own linter", runs + 1, #all)
  local run = all[#all]
  t.eq('whether the linter was told to fix', true, vim.tbl_contains(run.arguments, '--fix'))
  t.eq('whether the linter was run offline', true, vim.tbl_contains(run.arguments, '--offline'))
  -- In the folder of ansible.cfg, which is where the language server is
  -- started and has the file linted.
  t.eq('the folder the linter was run in', t.path('../fix/ansible'), run.cwd)
  -- On a copy of the buffer beside the file, so that the linter takes it for
  -- what its folder makes it: a playbook, the tasks of a role.
  local given = run.arguments[#run.arguments]
  local folder = t.path('../fix/ansible/playbooks')
  t.eq('the folder of the file the linter was given', folder, vim.fs.dirname(given))
  local what = ('whether %s is a copy of run.yml'):format(vim.fs.basename(given))
  t.eq(what, true, vim.fs.basename(given):match('^%.conform%.%d+%.run%.yml$') ~= nil)
end)

t.check(
  'The format key has ansible-lint skip what the ignore file exempts the file from',
  function()
    local buf = open('exempt')
    local runs = #fix_runs()
    t.keys('<leader>cf')
    fix_ended(playbook('exempt'), runs)
    t.eq('the text of the buffer', before_fix, t.lines(buf))
    -- The rules listed for this playbook, and not those listed for another.
    local all = fix_runs()
    t.eq(
      'the rules the linter was told to skip',
      true,
      vim.tbl_contains(all[#all].arguments, '--skip-list=yaml[line-length],fqcn')
    )
  end
)

t.check('A file in no project is fixed with ansible-lint run in its own folder', function()
  -- The linter is the one on PATH, which for this check is the stand-in.
  local path = t.path('../fix/.venv/bin') .. ':' .. t.path_without('ansible-language-server')
  local buf = t.open_with_path(path, '../fix-loose/playbooks/site.yml')
  t.keys('<leader>cf')
  must_show(buf, fixed)
  -- Where the language server has it linted, and not where Neovim happens to
  -- be, which may be a project with a lint configuration of its own.
  local runs = fix_runs()
  t.eq('the folder the linter was run in', t.path('../fix-loose/playbooks'), runs[#runs].cwd)
end)

t.check('The format key runs the linter that the language server has run', function()
  -- The server takes no linter from an environment without Ansible: it has
  -- the one on PATH run, which for this check is the stand-in.
  local path = t.path('../fix/.venv/bin') .. ':' .. t.path_without('ansible-language-server')
  local buf = t.open_with_path(path, '../fix-other/site.yml')
  t.keys('<leader>cf')
  must_show(buf, fixed)
end)

t.check('The format key does not hold up the editor while ansible-lint runs', function()
  local buf = open('waiting')
  local before = t.lines(buf)
  t.keys('<leader>cf')
  -- The key has been dealt with, and the next one could be typed.
  t.eq('the text of the buffer before the linter is done', before, t.lines(buf))
  must_show(buf, fixed)
end)

t.check('What is typed while ansible-lint runs is kept, and the fix is dropped', function()
  local buf = open('typing')
  local said = fix_notifications()
  local runs = #fix_runs()
  t.keys('<leader>cf')
  -- Typed before Neovim has had the time to hear from the linter.
  type_valkey(buf)
  local typed = t.lines(buf)

  -- The fix was made for a text that the buffer no longer has, and the key
  -- is there to be typed again.
  fix_ended(playbook('typing'), runs)
  t.eq('the text of the buffer', typed, t.lines(buf))
  t.eq('the text of the file', before_fix, vim.fn.readfile(t.path(playbook('typing'))))
  t.eq('the notifications since the key', {}, said())
end)

t.check('A file that is closed while ansible-lint runs is left alone, without a message', function()
  local buf = open('closed')
  local said = fix_notifications()
  -- What `:messages` shows, which is where an error ends up that nobody
  -- asked for.
  local function messages()
    return vim.split(vim.fn.execute('messages'), '\n', { trimempty = true })
  end
  local shown = #messages()
  local runs = #fix_runs()
  t.keys('<leader>cf')
  vim.cmd.bwipeout(buf)

  fix_ended(playbook('closed'), runs)
  t.eq('the text of the file', before_fix, vim.fn.readfile(t.path(playbook('closed'))))
  t.eq('the messages since the key', {}, vim.list_slice(messages(), shown + 1))
  t.eq('the notifications since the key', {}, said())
end)

t.check('The format key typed twice is still undone with one undo', function()
  local buf = open('twice')
  local before = t.lines(buf)
  t.keys('<leader>cf')
  t.keys('<leader>cf')
  must_show(buf, fixed)
  -- Both keys have been dealt with.
  t.eq('the copies beside the playbook', {}, function()
    return left_beside(playbook('twice'))
  end)
  t.idle()

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, t.lines(buf))
end)

-- conform says that a formatter failed, and no more: what the formatter
-- itself had to say is what `:ConformInfo` shows.
t.check('When ansible-lint fails the format key says so and leaves the file alone', function()
  must_refuse('../fix-broken/site.yml', "ModuleNotFoundError: No module named 'ansiblelint'")
end)

t.check('The format key says nothing when ansible-lint leaves a finding', function()
  local buf = open('upgrade')
  local said = fix_notifications()
  t.keys('<leader>cf')

  -- What the linter can fix is fixed, and what it cannot is still there.
  local expected = vim.deepcopy(fixed)
  expected[8] = '        state: latest'
  must_show(buf, expected)
  t.idle()
  t.eq('the notifications since the key', {}, said())
end)

-- conform says that a formatter failed once, and not again until that
-- formatter has worked: the fix above is what lets it speak here.
t.check('When ansible-lint cannot be started the format key says so', function()
  -- The file is left as it was: no other linter is run in place of the
  -- project's. One further along PATH would fix the file by rules that are
  -- not the project's.
  must_refuse('../fix-gone/site.yml', 'ansible-lint')
end)

t.check('Without ansible-lint the format key says so and leaves the file alone', function()
  local buf = t.open_with_path(t.path_without('ansible-lint'), '../fix-none/site.yml')
  type_valkey(buf)
  local before = t.lines(buf)

  must_say_after_format_key('ansible-lint')
  -- Nothing is saved when nothing can be fixed.
  t.eq('the text of the buffer', before, t.lines(buf))
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
  t.eq('the text of the file', before_fix, vim.fn.readfile(t.path('../fix-none/site.yml')))
end)

-- Waits until a linter that was started now would be done, without knowing
-- of one: for the time a run of the linter takes. Where the Ansible language
-- server has the buffer, that is the run it starts when the file is saved,
-- which it announces and reports the end of. Elsewhere the stand-in linter
-- is run on the file, to look at it only.
--
-- This is how a check can tell that saving starts nothing that changes the
-- file: what a save does itself is done when the save is, and what it starts
-- in the background has had a linter's time to show. It is not proof: a
-- program that takes longer than the linter is not waited for.
---@param buf integer
---@param save fun() saves the buffer
local function save_and_outwait_linter(buf, save)
  local server = vim.lsp.get_clients({ bufnr = buf, name = 'ansiblels' })[1]
  if not server then
    save()
    local file = vim.api.nvim_buf_get_name(buf)
    local stand_in = t.path('../fix/.venv/bin/ansible-lint')
    -- Twice, and Neovim is left to itself after each run: once for a linter
    -- that the save started to end, once for Neovim to act on its end.
    for _ = 1, 2 do
      vim.system({ stand_in, '--offline', file }, { cwd = t.path('../fix/ansible') }):wait()
      t.idle()
    end
    return
  end

  -- The server's lint runs since the save, by the token each one is given:
  -- false while one runs, true once it has ended.
  local runs = {}
  local watch = vim.api.nvim_create_autocmd('LspProgress', {
    callback = function(ev)
      local progress = ev.data.params
      if ev.data.client_id ~= server.id then
        return
      elseif progress.value.kind == 'begin' and progress.value.title == 'ansible-lint' then
        runs[progress.token] = false
      elseif progress.value.kind == 'end' and runs[progress.token] == false then
        runs[progress.token] = true
      end
    end,
  })
  t.cleanup(function()
    vim.api.nvim_del_autocmd(watch)
  end)
  save()
  t.wait('the language server to have the saved file linted', function()
    return vim.tbl_contains(vim.tbl_values(runs), true)
  end)
end

t.check('Saving an Ansible file changes nothing in it', function()
  local buf = open('saved')
  if vim.fn.executable('ansible-language-server') == 1 then
    t.attached(buf, 'ansiblels')
  end

  -- A change, so that there is something to save. The linter could fix the
  -- line above it.
  type_valkey(buf)
  local typed = t.lines(buf)
  save_and_outwait_linter(buf, function()
    vim.cmd('silent write')
  end)
  t.idle()

  t.eq('the text of the buffer', typed, t.lines(buf))
  t.eq('the text of the file', typed, vim.fn.readfile(t.path(playbook('saved'))))
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  for _, run in ipairs(fix_runs()) do
    local file = run.arguments[#run.arguments]
    t.eq('whether the linter was told to fix ' .. file, false, vim.endswith(file, 'saved.yml'))
  end
end)

t.needs('npm', 'ansible-language-server')
t.check('What ansible-lint could not fix is shown in the file afterwards', function()
  local buf = open('findings')
  t.attached(buf, 'ansiblels')
  -- The findings of the linter that the buffer shows, as line and rule.
  local function findings()
    local shown = vim.tbl_map(function(diagnostic)
      return ('line %d: %s'):format(diagnostic.lnum + 1, diagnostic.code)
    end, t.diagnostics(buf, { source = 'ansible-lint' }))
    table.sort(shown)
    return shown
  end
  t.eq('the findings before the key', { 'line 6: fqcn', 'line 8: package-latest' }, findings)

  t.keys('<leader>cf')
  -- The one that was fixed is gone, and the other is still there. The file
  -- need not be saved for that.
  t.eq('the findings after the key', { 'line 8: package-latest' }, findings)
  t.eq('the line that was fixed', '      ansible.builtin.package:', t.lines(buf)[6])
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
end)

-- The checks above use a stand-in. This one has the linter that is installed
-- fix a file, and is skipped where there is none.
t.needs('ansible-lint')
t.check('ansible-lint itself names a module in full, and one undo takes that back', function()
  -- The linter keeps a cache in Ansible's home folder, which is ~/.ansible.
  -- For this check it is a folder of this run, which is removed with it. It
  -- is set before the file is opened: the language server has the file
  -- linted then, and runs the linter with the environment it was started in.
  local home = t.path('../fix-real-home')
  t.set(vim.env, 'ANSIBLE_HOME', home)
  local buf = t.open('../fix-real/site.yml')
  local said = fix_notifications()
  type_valkey(buf)
  local before = t.lines(buf)
  t.keys('<leader>cf')
  must_show(buf, fixed_valkey)
  t.eq('the text of the file', before_fix, vim.fn.readfile(t.path('../fix-real/site.yml')))
  t.idle()
  t.eq('the notifications since the key', {}, said())
  t.eq('the copies beside the playbook', {}, left_beside('../fix-real/site.yml'))

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, t.lines(buf))
  -- The linter's cache is where it was told to keep it.
  t.eq(
    'whether the linter kept its cache in the folder of this run',
    true,
    vim.uv.fs_stat(home) ~= nil
  )
end)

t.check(
  'ansible-lint itself fixes the rest of a file that the ignore file exempts from a rule',
  function()
    t.set(vim.env, 'ANSIBLE_HOME', t.path('../fix-real-home'))
    local buf = t.open('../fix-real/exempt.yml')
    t.keys('<leader>cf')
    -- The name of the task is fixed, and its module is still named in short.
    must_show(buf, before_fix)
  end
)

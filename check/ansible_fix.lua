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

-- The same playbook once the linter has fixed it, as the lines of a buffer.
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
-- find. Each run with `--fix` adds a line to the file `runs` beside its
-- folder: where it ran, with which PATH, with which ansible.cfg named in
-- its environment and with which arguments.
--
-- A check can hold it back between reading a file and writing it, which is
-- where a real linter spends a second or more: while there is a file named
-- `<file>.hold.1`, the first run on that file waits before it writes, the
-- second while there is `<file>.hold.2`.
local linter = [==[
#!/bin/sh
for file; do :; done
fix=no
format=text
for argument; do
  case $argument in
    --fix) fix=yes ;;
    codeclimate) format=json ;;
  esac
done
status=0
if [ $fix = yes ]; then
  printf '%s\t%s\t%s\t%s\n' "$(pwd -P)" "$PATH" "${ANSIBLE_CONFIG-none}" "$*" \
    >> "$(dirname "$0")/../runs"
  if grep -q '^ *package:' "$file"; then
    text=$(sed 's/^\( *\)package:/\1ansible.builtin.package:/' "$file")
    if ls "$file".hold.* > /dev/null 2>&1; then
      run=1
      until mkdir "$file.run.$run" 2> /dev/null; do run=$((run + 1)); done
      while [ -e "$file.hold.$run" ]; do sleep 0.1; done
    fi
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
  'asked',
  'unsaved',
  'undone',
  'long',
  'run',
  'waiting',
  'typing',
  'writing',
  'closed',
  'twice',
  'saved',
}) do
  t.files({ [('../fix/ansible/playbooks/%s.yml'):format(name)] = short })
end

t.files({
  ['../fix/ansible/playbooks/upgrade.yml'] = latest,
  ['../fix/ansible/playbooks/findings.yml'] = latest,
})

-- Projects whose linter does not work, each with a playbook `site.yml` and
-- a virtual environment that holds the linter. One linter ends with an error
-- before it has looked at a file. One is too old to fix anything: it does not
-- know `--fix`, and ends as a program does that is given an option it does
-- not know, which is with 2, the status that otherwise means findings are
-- left. One cannot be started: its first line names a Python that is not
-- there, as that of a linter does whose Python was removed.
for project, broken_linter in pairs({
  ['fix-broken'] = [[
#!/bin/sh
echo 'Traceback (most recent call last):' >&2
echo "ModuleNotFoundError: No module named 'ansiblelint'" >&2
exit 1
]],
  ['fix-old'] = [[
#!/bin/sh
echo 'usage: ansible-lint [-h] [--offline] [lintables ...]' >&2
echo 'ansible-lint: error: unrecognized arguments: --fix' >&2
exit 2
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
  -- A project that has no virtual environment, for a machine that has no
  -- linter either.
  ['../fix-none/ansible.cfg'] = '[defaults]\n',
  ['../fix-none/site.yml'] = short,
  -- A playbook in no project: nothing above it says where one begins. It is
  -- Ansible by the name of its folder.
  ['../fix-loose/playbooks/site.yml'] = short,
})

-- The path of a playbook of the project `fix`, as `t.open` takes it.
local function playbook(name)
  return ('../fix/ansible/playbooks/%s.yml'):format(name)
end

-- Opens a playbook of that project and returns its buffer.
local function open(name)
  return t.open(playbook(name))
end

local function lines(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

-- Fails unless a buffer comes to show these lines.
local function must_show(buf, expected)
  t.eq('the text of the buffer', expected, function()
    return lines(buf)
  end)
end

-- Changes the package that the playbook in a buffer installs, without saving.
local function type_valkey(buf)
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { '        name: valkey' })
end

-- The runs of the stand-in linter with `--fix` so far, oldest first: where
-- each one ran, with which PATH, with which ansible.cfg named in its
-- environment (`none` when none was) and with which arguments.
local function fix_runs()
  local runs = {}
  local log = t.path('../fix/.venv/runs')
  for _, line in ipairs(vim.uv.fs_stat(log) and vim.fn.readfile(log) or {}) do
    local cwd, path, config, arguments = unpack(vim.split(line, '\t'))
    runs[#runs + 1] = {
      cwd = cwd,
      path = vim.split(path, ':'),
      config = config,
      arguments = vim.split(arguments, ' '),
    }
  end
  return runs
end

-- Has Neovim's environment name the ansible.cfg of another project until the
-- check ends, as it does when Neovim is started from a shell that names it.
local function start_from_another_project()
  t.set(vim.env, 'ANSIBLE_CONFIG', t.path('../fix-none/ansible.cfg'))
end

-- Waits until no linter is at work on a file any more. Neovim hears from the
-- linter after the linter has written the file.
local function linter_ended(path)
  t.wait('the linter to have ended', function()
    return vim.fn.executable('pgrep') == 0
      or vim.system({ 'pgrep', '-f', t.path(path) }):wait().code ~= 0
  end)
  t.idle()
end

-- Opens a file where the Ansible language server is not installed, which it
-- stays until the check ends. The server has things of its own to say about
-- a linter that does not work.
local function open_without_server(file)
  t.set(vim.env, 'PATH', t.path_without('ansible-language-server'))
  local buf = t.open(file)
  -- Neovim may start a server one turn of its event loop after the file has
  -- been opened.
  t.idle()
  return buf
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

-- Types <leader>cf in the buffer that is shown.
local function press_format_key()
  vim.api.nvim_feedkeys(vim.keycode('<leader>cf'), 'mx', false)
end

-- Types the format key in a buffer where it is not to fix anything, and
-- fails if it has the linter run all the same.
local function must_not_fix(path)
  local runs = #fix_runs()
  press_format_key()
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

-- Types the format key, and fails unless one notification follows, with
-- `text` in it.
local function must_say_after_format_key(text)
  local said = fix_notifications()
  press_format_key()
  t.wait('a notification', function()
    return #said() > 0
  end)
  -- One more would be there by the time Neovim is idle again.
  t.idle()
  t.eq('the number of notifications', 1, #said())
  local what = ('whether the notification has `%s` in it'):format(text)
  t.eq(what, true, said()[1]:find(text, 1, true) ~= nil)
end

-- Fails unless the format key, typed in a file whose linter does not work,
-- gives one notification with `why` in it and leaves the file as it was.
local function must_refuse(file, why)
  local buf = open_without_server(file)
  local before = lines(buf)
  must_say_after_format_key(why)
  t.eq('the text of the buffer', before, lines(buf))
  t.eq('the text of the file', before, vim.fn.readfile(t.path(file)))
end

t.check('In other YAML and in Lua the format key does not run ansible-lint', function()
  -- Both files are in a project that has a linter to run.
  for _, path in ipairs({ '../fix/packages.yml', '../fix/packages.lua' }) do
    local buf = t.open(path)
    local before = lines(buf)
    t.eq('the format key in ' .. path, 'the one every buffer has', format_key())
    must_not_fix(path)
    t.eq('the text of ' .. path, before, lines(buf))
  end
end)

t.check('A buffer that is made plain YAML gets the format key back', function()
  local buf = open('keys')
  local before = lines(buf)
  vim.bo[buf].filetype = 'yaml'
  t.eq('the format key as plain YAML', 'the one every buffer has', format_key())
  must_not_fix(playbook('keys'))
  t.eq('the text of the buffer as plain YAML', before, lines(buf))

  -- Made Ansible again, the buffer has the key that fixes its file.
  vim.bo[buf].filetype = 'yaml.ansible'
  press_format_key()
  must_show(buf, fixed)
end)

t.check('The format key shows an Ansible file as ansible-lint fixed it', function()
  local buf = open('shown')
  local said = fix_notifications()
  press_format_key()
  must_show(buf, fixed)
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  t.eq('the text of the file', fixed, vim.fn.readfile(t.path(playbook('shown'))))
  -- The linter ends with a status of its own when it has fixed a file.
  t.idle()
  t.eq('the notifications since the key', {}, said())
end)

t.check('The fixed file is shown where Neovim would ask before reading it again', function()
  local buf = open('asked')
  -- Without this option Neovim asks what to do with a file that was changed
  -- by another program.
  t.set(vim.o, 'autoread', false)
  press_format_key()
  must_show(buf, fixed)
end)

t.check('The format key saves an Ansible file before ansible-lint fixes it', function()
  local buf = open('unsaved')
  type_valkey(buf)
  press_format_key()
  must_show(buf, fixed_valkey)
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  t.eq('the text of the file', fixed_valkey, vim.fn.readfile(t.path(playbook('unsaved'))))
end)

t.check('One undo after the format key brings back the text from before the key', function()
  local buf = open('undone')
  type_valkey(buf)
  -- Prettier would collapse these spaces on an ordinary save.
  vim.api.nvim_buf_set_lines(buf, 2, 3, false, { '  hosts:     cache' })
  local before = lines(buf)
  press_format_key()
  local expected = vim.deepcopy(fixed_valkey)
  expected[3] = before[3]
  must_show(buf, expected)

  vim.cmd('silent undo')
  -- With what was typed before the key and not saved then: the undo takes
  -- back the linter's changes and no more.
  t.eq('the text of the buffer after one undo', before, lines(buf))
  t.eq('whether the buffer has unsaved changes after it', true, vim.bo[buf].modified)
  if vim.fn.executable('prettier') == 1 then
    vim.cmd('silent write')
    t.eq('spacing after an ordinary save', '  hosts: cache', lines(buf)[3])
  end
end)

t.check('The undo works whatever Neovim is set to keep when a file is read again', function()
  local buf = open('long')
  local before = lines(buf)
  -- Neovim keeps a buffer for undo when its file is read again, unless the
  -- buffer has more lines than this option says.
  t.set(vim.o, 'undoreload', 1)
  press_format_key()
  must_show(buf, fixed)

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, lines(buf))
end)

t.check('The format key runs ansible-lint as the Ansible language server does', function()
  start_from_another_project()
  local buf = open('run')
  press_format_key()
  must_show(buf, fixed)

  local runs = fix_runs()
  local run = runs[#runs]
  local file = t.path(playbook('run'))
  t.eq('the file that the linter was given', file, run.arguments[#run.arguments])
  t.eq('whether the linter was run offline', true, vim.tbl_contains(run.arguments, '--offline'))
  -- In the folder of ansible.cfg, with the project's virtual environment
  -- first on PATH and the project's ansible.cfg: where and how the language
  -- server is started.
  t.eq('the folder the linter was run in', t.path('../fix/ansible'), run.cwd)
  local path = vim.list_extend({ t.path('../fix/.venv/bin') }, vim.split(vim.env.PATH, ':'))
  t.eq('the PATH the linter was run with', path, run.path)
  t.eq('the ansible.cfg the linter was run with', t.path('../fix/ansible/ansible.cfg'), run.config)
end)

t.check('A file in no project is fixed with ansible-lint run in its own folder', function()
  start_from_another_project()
  -- The linter is the one on PATH, which for this check is the stand-in.
  local path = t.path('../fix/.venv/bin') .. ':' .. t.path_without('ansible-language-server')
  t.set(vim.env, 'PATH', path)
  local buf = t.open('../fix-loose/playbooks/site.yml')
  t.idle()
  press_format_key()
  must_show(buf, fixed)
  -- Where the language server has it linted, and not where Neovim happens to
  -- be, which may be a project with a lint configuration of its own. The
  -- ansible.cfg of another project is not for this file either.
  local runs = fix_runs()
  t.eq('the folder the linter was run in', t.path('../fix-loose/playbooks'), runs[#runs].cwd)
  t.eq('the ansible.cfg the linter was run with', 'none', runs[#runs].config)
end)

t.check('The format key does not hold up the editor while ansible-lint runs', function()
  local buf = open('waiting')
  local before = lines(buf)
  press_format_key()
  -- The key has been dealt with, and the next one could be typed.
  t.eq('the text of the buffer before the linter is done', before, lines(buf))
  must_show(buf, fixed)
end)

t.check('What is typed while ansible-lint runs is kept', function()
  local buf = open('typing')
  local said = fix_notifications()
  press_format_key()
  -- Typed before Neovim has had the time to hear from the linter.
  type_valkey(buf)
  local typed = lines(buf)

  -- The linter has fixed the file. The buffer is not made to show that:
  -- it holds something the file does not.
  t.wait('a notification', function()
    return #said() > 0
  end)
  t.idle()
  t.eq('the number of notifications', 1, #said())
  t.eq('the text of the buffer', typed, lines(buf))
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
  t.eq('the text of the file', fixed, vim.fn.readfile(t.path(playbook('typing'))))
  -- The buffer and its file now differ, which Neovim would ask about when it
  -- next looks at the file. The checks that follow are spared that.
  vim.cmd.bwipeout({ buf, bang = true })
end)

t.check('A save during an Ansible fix keeps the new edits for a later write', function()
  local buf = open('writing')
  local file = t.path(playbook('writing'))
  local hold = file .. '.hold.1'
  vim.fn.writefile({}, hold)
  t.cleanup(function()
    vim.fn.delete(hold)
  end)
  local said = fix_notifications()
  press_format_key()
  t.wait('the linter to read the old text', function()
    return vim.uv.fs_stat(file .. '.run.1')
  end)
  type_valkey(buf)
  local typed = lines(buf)
  local ok, err = pcall(vim.cmd, 'silent write')
  vim.fn.delete(hold)
  t.eq('whether the second save succeeded', false, ok)
  t.eq('whether the error explains why', true, err:find('still fixing', 1, true) ~= nil)
  t.wait('the linter to finish', function()
    return #said() > 0
  end)
  t.eq('the unsaved text', typed, lines(buf))
  t.eq('whether the buffer is still modified', true, vim.bo[buf].modified)
  t.eq('the file the linter fixed', fixed, vim.fn.readfile(file))
  vim.cmd('silent write!')
  t.eq('the saved edits', typed, vim.fn.readfile(file))
end)

t.check('A file that is closed while ansible-lint runs is fixed without a message', function()
  local buf = open('closed')
  local said = fix_notifications()
  -- What `:messages` shows, which is where an error ends up that nobody
  -- asked for.
  local function messages()
    return vim.split(vim.fn.execute('messages'), '\n', { trimempty = true })
  end
  local shown = #messages()
  press_format_key()
  vim.cmd.bwipeout(buf)

  t.eq('the text of the file', fixed, function()
    return vim.fn.readfile(t.path(playbook('closed')))
  end)
  linter_ended(playbook('closed'))
  t.eq('the messages since the key', {}, vim.list_slice(messages(), shown + 1))
  t.eq('the notifications since the key', {}, said())
end)

t.check('The format key typed twice is still undone with one undo', function()
  local buf = open('twice')
  local before = lines(buf)
  local file = t.path(playbook('twice'))
  -- The linter is held back twice over, so that a second run, if the second
  -- key starts one, writes the file after the first run is over and the
  -- buffer shows what it did. That is what a linter that takes a second
  -- makes of two keys typed a moment apart.
  for run = 1, 2 do
    local hold = ('%s.hold.%d'):format(file, run)
    vim.fn.writefile({}, hold)
    t.cleanup(function()
      vim.fn.delete(hold)
    end)
  end
  press_format_key()
  press_format_key()

  vim.fn.delete(file .. '.hold.1')
  must_show(buf, fixed)
  vim.fn.delete(file .. '.hold.2')
  linter_ended(playbook('twice'))

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, lines(buf))
end)

t.check('When ansible-lint fails the format key says why and leaves the file alone', function()
  must_refuse('../fix-broken/site.yml', "ModuleNotFoundError: No module named 'ansiblelint'")
end)

t.check('The format key says nothing when ansible-lint leaves a finding', function()
  local buf = open('upgrade')
  local said = fix_notifications()
  press_format_key()

  -- What the linter can fix is fixed, and what it cannot is still there.
  local expected = vim.deepcopy(fixed)
  expected[8] = '        state: latest'
  must_show(buf, expected)
  t.idle()
  t.eq('the notifications since the key', {}, said())
end)

t.check('The format key says so when ansible-lint is too old to fix a file', function()
  must_refuse('../fix-old/site.yml', 'ansible-lint: error: unrecognized arguments: --fix')
end)

t.check('Without ansible-lint the format key says so and leaves the file alone', function()
  t.set(vim.env, 'PATH', t.path_without('ansible-lint'))
  local buf = t.open('../fix-none/site.yml')
  -- Neovim may start a server one turn of its event loop after the file has
  -- been opened.
  t.idle()
  type_valkey(buf)
  local before = lines(buf)

  must_say_after_format_key('ansible-lint')
  -- Nothing is saved when nothing can be fixed.
  t.eq('the text of the buffer', before, lines(buf))
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
  t.eq(
    'the text of the file',
    vim.split(vim.trim(short), '\n'),
    vim.fn.readfile(t.path('../fix-none/site.yml'))
  )
end)

t.check('When ansible-lint cannot be started the format key says so', function()
  -- The file is left as it was: no other linter is run in place of the
  -- project's. One further along PATH would fix the file by rules that are
  -- not the project's.
  must_refuse('../fix-gone/site.yml', 'ansible-lint')
end)

t.check('In a buffer that has no file the format key says so and runs no linter', function()
  -- Neovim is in the folder of a project, so that there is a linter to run.
  local kept = vim.fn.chdir(t.path('../fix/ansible'))
  t.cleanup(function()
    vim.fn.chdir(kept)
  end)
  -- A new buffer, made Ansible by hand.
  t.set(vim.env, 'PATH', t.path_without('ansible-language-server'))
  vim.cmd.enew()
  vim.bo.filetype = 'yaml.ansible'
  t.idle()

  local runs = #fix_runs()
  must_say_after_format_key('no file')
  -- Given no file, the linter would take the whole project for what to fix.
  t.eq('the number of times the linter was run', runs, #fix_runs())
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
  local typed = lines(buf)
  save_and_outwait_linter(buf, function()
    vim.cmd('silent write')
  end)
  t.idle()

  t.eq('the text of the buffer', typed, lines(buf))
  t.eq('the text of the file', typed, vim.fn.readfile(t.path(playbook('saved'))))
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  for _, run in ipairs(fix_runs()) do
    local file = run.arguments[#run.arguments]
    t.eq('whether the linter was told to fix ' .. file, false, vim.endswith(file, '/saved.yml'))
  end
end)

t.check('What ansible-lint could not fix is shown in the file afterwards', function()
  t.need('npm')
  t.need('ansible-language-server')
  local buf = open('findings')
  t.attached(buf, 'ansiblels')
  -- The findings of the linter that the buffer shows, as line and rule.
  local function findings()
    local shown = {}
    for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
      if diagnostic.source == 'ansible-lint' then
        shown[#shown + 1] = ('line %d: %s'):format(diagnostic.lnum + 1, diagnostic.code)
      end
    end
    table.sort(shown)
    return shown
  end
  t.eq('the findings before the key', { 'line 6: fqcn', 'line 8: package-latest' }, findings)

  press_format_key()
  -- The one that was fixed is gone, and the other is still there.
  t.eq('the findings after the key', { 'line 8: package-latest' }, findings)
  t.eq('the line that was fixed', '      ansible.builtin.package:', lines(buf)[6])
end)

-- The checks above use a stand-in. This one has the linter that is installed
-- fix a file, and is skipped where there is none.
t.check('ansible-lint itself names a module in full, and one undo takes that back', function()
  t.need('ansible-lint')
  -- The linter keeps a cache in Ansible's home folder, which is ~/.ansible.
  -- For this check it is a folder of this run, which is removed with it. It
  -- is set before the file is opened: the language server has the file
  -- linted then, and runs the linter with the environment it was started in.
  local home = t.path('../fix-real-home')
  t.set(vim.env, 'ANSIBLE_HOME', home)
  local buf = t.open('../fix-real/site.yml')
  local said = fix_notifications()
  type_valkey(buf)
  local before = lines(buf)
  press_format_key()
  must_show(buf, fixed_valkey)
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  t.eq('the text of the file', fixed_valkey, vim.fn.readfile(t.path('../fix-real/site.yml')))
  t.idle()
  t.eq('the notifications since the key', {}, said())

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, lines(buf))
  t.eq('whether the buffer has unsaved changes after it', true, vim.bo[buf].modified)
  -- The linter's cache is where it was told to keep it.
  t.eq(
    'whether the linter kept its cache in the folder of this run',
    true,
    vim.uv.fs_stat(home) ~= nil
  )
end)

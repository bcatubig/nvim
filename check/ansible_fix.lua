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
-- folder: where it ran, with which PATH and with which arguments.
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
  printf '%s\t%s\t%s\n' "$(pwd -P)" "$PATH" "$*" >> "$(dirname "$0")/../runs"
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
-- here is a program that does nothing.
t.files({
  ['../fix/.ansible-lint'] = '---\nprofile: production\n',
  ['../fix/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../fix/.venv/bin/ansible-lint'] = linter,
  ['../fix/ansible/ansible.cfg'] = '[defaults]\n',
  ['yaml/fix.yml'] = short,
  ['lua/fix.lua'] = 'return 42\n',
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
  'closed',
  'twice',
  'saved',
}) do
  t.files({ [('../fix/ansible/playbooks/%s.yml'):format(name)] = short })
end

-- The absolute path of a file beside the first project.
local function beside(path)
  return vim.fs.normalize(t.path('../' .. path))
end

-- A project whose linter does not work: it ends with an error before it has
-- looked at a file.
t.files({
  ['../fix-broken/ansible.cfg'] = '[defaults]\n',
  ['../fix-broken/site.yml'] = short,
  ['../fix-broken/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../fix-broken/.venv/bin/ansible-lint'] = [[
#!/bin/sh
echo 'Traceback (most recent call last):' >&2
echo "ModuleNotFoundError: No module named 'ansiblelint'" >&2
exit 1
]],
})

t.files({
  ['../fix/ansible/playbooks/upgrade.yml'] = latest,
  ['../fix/ansible/playbooks/findings.yml'] = latest,
})

-- A project for the linter that is installed on this machine: it has no
-- virtual environment, so the linter is the one on PATH.
t.files({
  ['../fix-real/.ansible-lint'] = '---\nprofile: production\n',
  ['../fix-real/ansible.cfg'] = '[defaults]\n',
  ['../fix-real/site.yml'] = short,
})

-- A project that has no virtual environment, for a machine that has no
-- linter either.
t.files({
  ['../fix-none/ansible.cfg'] = '[defaults]\n',
  ['../fix-none/site.yml'] = short,
})

-- A playbook in no project: nothing above it says where one begins. It is
-- Ansible by the name of its folder.
t.files({ ['../fix-loose/playbooks/site.yml'] = short })

-- A project whose linter cannot be started: its first line names a Python
-- that is not there, as that of a linter does whose Python was removed.
t.files({
  ['../fix-gone/ansible.cfg'] = '[defaults]\n',
  ['../fix-gone/site.yml'] = short,
  ['../fix-gone/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../fix-gone/.venv/bin/ansible-lint'] = '#!/removed/python3\n',
})

-- A project whose linter is too old to fix anything: it does not know
-- `--fix`, and ends as a program does that is given an option it does not
-- know. That is with 2, the status that otherwise means findings are left.
t.files({
  ['../fix-old/ansible.cfg'] = '[defaults]\n',
  ['../fix-old/site.yml'] = short,
  ['../fix-old/.venv/bin/ansible'] = '#!/bin/sh\n',
  ['../fix-old/.venv/bin/ansible-lint'] = [[
#!/bin/sh
echo 'usage: ansible-lint [-h] [--offline] [lintables ...]' >&2
echo 'ansible-lint: error: unrecognized arguments: --fix' >&2
exit 2
]],
})

-- The path of a playbook of that project, as `t.open` takes it.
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

-- Changes the package that the playbook in a buffer installs, without
-- saving, and returns the playbook's lines with that change once the linter
-- has fixed it.
local function install_valkey(buf)
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { '        name: valkey' })
  local with_valkey = vim.deepcopy(fixed)
  with_valkey[7] = '        name: valkey'
  return with_valkey
end

-- The runs of the stand-in linter with `--fix` so far, oldest first: where
-- each one ran, with which PATH and with which arguments.
local function fix_runs()
  local runs = {}
  local log = beside('fix/.venv/runs')
  for _, line in ipairs(vim.uv.fs_stat(log) and vim.fn.readfile(log) or {}) do
    local cwd, path, arguments = unpack(vim.split(line, '\t'))
    runs[#runs + 1] = {
      cwd = cwd,
      path = vim.split(path, ':'),
      arguments = vim.split(arguments, ' '),
    }
  end
  return runs
end

-- Neovim's PATH as it would be if a program were not installed: each folder
-- that holds the program is replaced by a folder of links to the other
-- programs in it.
local function path_without(program)
  local dirs = vim.split(vim.env.PATH, ':')
  for i, dir in ipairs(dirs) do
    if vim.fn.executable(vim.fs.joinpath(dir, program)) == 1 then
      local links = beside(('fix-without-%s/%d'):format(program, i))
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

-- Does something while Neovim's PATH is `path`, and returns what it returns.
local function with_path(path, fn)
  local saved = vim.env.PATH
  vim.env.PATH = path
  local ok, result = pcall(fn)
  vim.env.PATH = saved
  if not ok then
    error(result, 0)
  end
  return result
end

-- Lets Neovim do what it has put off until it is idle. Not to be called
-- while waiting for something with `t.wait` or `t.eq`: a wait inside a wait
-- keeps the outer one from ever giving up.
local function idle()
  local turned = false
  vim.schedule(function()
    turned = true
  end)
  vim.wait(1000, function()
    return turned
  end)
end

-- Opens a file where the Ansible language server is not installed. The
-- server has things of its own to say about a linter that does not work.
local function open_without_server(file)
  return with_path(path_without('ansible-language-server'), function()
    local buf = t.open(file)
    -- Neovim may start a server one turn of its event loop after the file
    -- has been opened.
    idle()
    return buf
  end)
end

-- The notifications so far, as the notification history (<leader>n) has them.
-- A notification is shown once Neovim is idle, so one that was just made is
-- not among them yet.
local function notifications()
  return vim.tbl_map(function(notification)
    return notification.msg
  end, require('mini.notify').get_all())
end

-- What <leader>cf does in the buffer that is shown, as `:nmap <leader>cf`
-- tells it: the description of the mapping, and whether the mapping is the
-- buffer's own.
local function format_key()
  local mapping = vim.fn.maparg('<leader>cf', 'n', false, true)
  return { does = mapping.desc, own = mapping.buffer == 1 }
end

-- Types <leader>cf in the buffer that is shown.
local function press_format_key()
  vim.api.nvim_feedkeys(vim.keycode('<leader>cf'), 'mx', false)
end

-- Types the format key and returns the notifications that follow, once
-- there is one. `seen` is how many there were before.
local function said_after_format_key(seen)
  press_format_key()
  t.wait('a notification', function()
    return #notifications() > seen
  end)
  -- One more would be there by the time Neovim is idle again.
  idle()
  return vim.list_slice(notifications(), seen + 1)
end

t.check('In an Ansible file the format key fixes the file with ansible-lint', function()
  open('keys')
  t.eq('the format key', { does = 'Fix with ansible-lint', own = true }, format_key())
end)

t.check('In other YAML and in Lua the format key still formats', function()
  for _, path in ipairs({ 'yaml/fix.yml', 'lua/fix.lua' }) do
    t.open(path)
    t.eq(
      'the format key in ' .. path,
      { does = 'Format buffer with LSP', own = false },
      format_key()
    )
  end
end)

t.check('A buffer that is made plain YAML gets the format key back', function()
  local buf = open('keys')
  vim.bo[buf].filetype = 'yaml'
  t.eq('the format key', { does = 'Format buffer with LSP', own = false }, format_key())
  vim.bo[buf].filetype = 'yaml.ansible'
  t.eq('the format key', { does = 'Fix with ansible-lint', own = true }, format_key())
end)

t.check('The format key shows an Ansible file as ansible-lint fixed it', function()
  local buf = open('shown')
  idle()
  local seen = #notifications()
  press_format_key()
  t.eq('the text of the buffer', fixed, function()
    return lines(buf)
  end)
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  t.eq('the text of the file', fixed, vim.fn.readfile(t.path(playbook('shown'))))
  -- The linter ends with a status of its own when it has fixed a file.
  idle()
  t.eq('the notifications since the key', {}, vim.list_slice(notifications(), seen + 1))
end)

t.check('The fixed file is shown where Neovim would ask before reading it again', function()
  local buf = open('asked')
  -- Without this option Neovim asks what to do with a file that was changed
  -- by another program.
  local kept = vim.o.autoread
  vim.o.autoread = false
  press_format_key()
  local ok, err = pcall(t.eq, 'the text of the buffer', fixed, function()
    return lines(buf)
  end)
  vim.o.autoread = kept
  if not ok then
    error(err, 0)
  end
end)

t.check('The format key saves an Ansible file before ansible-lint fixes it', function()
  local buf = open('unsaved')
  local expected = install_valkey(buf)
  press_format_key()
  t.eq('the text of the buffer', expected, function()
    return lines(buf)
  end)
  t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
  t.eq('the text of the file', expected, vim.fn.readfile(t.path(playbook('unsaved'))))
end)

t.check('One undo after the format key brings back the text from before the key', function()
  local buf = open('undone')
  local expected = install_valkey(buf)
  local before = lines(buf)
  press_format_key()
  t.eq('the text of the buffer', expected, function()
    return lines(buf)
  end)

  vim.cmd('silent undo')
  -- With what was typed before the key and not saved then: the undo takes
  -- back the linter's changes and no more.
  t.eq('the text of the buffer after one undo', before, lines(buf))
  t.eq('whether the buffer has unsaved changes after it', true, vim.bo[buf].modified)
end)

t.check('The undo works whatever Neovim is set to keep when a file is read again', function()
  local buf = open('long')
  local before = lines(buf)
  -- Neovim keeps a buffer for undo when its file is read again, unless the
  -- buffer has more lines than this option says.
  local kept = vim.o.undoreload
  vim.o.undoreload = 1
  press_format_key()
  local ok, err = pcall(t.eq, 'the text of the buffer', fixed, function()
    return lines(buf)
  end)
  vim.o.undoreload = kept
  if not ok then
    error(err, 0)
  end

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, lines(buf))
end)

t.check('The format key runs ansible-lint as the Ansible language server does', function()
  local buf = open('run')
  press_format_key()
  t.eq('the text of the buffer', fixed, function()
    return lines(buf)
  end)

  local runs = fix_runs()
  local run = runs[#runs]
  local file = beside('fix/ansible/playbooks/run.yml')
  t.eq('the file that the linter was given', file, run.arguments[#run.arguments])
  t.eq('whether the linter was run offline', true, vim.tbl_contains(run.arguments, '--offline'))
  -- In the folder of ansible.cfg, with the project's virtual environment
  -- first on PATH: where and how the language server is started.
  t.eq('the folder the linter was run in', beside('fix/ansible'), run.cwd)
  local path = vim.list_extend({ beside('fix/.venv/bin') }, vim.split(vim.env.PATH, ':'))
  t.eq('the PATH the linter was run with', path, run.path)
end)

t.check('A file in no project is fixed with ansible-lint run in its own folder', function()
  -- The linter is the one on PATH, which for this check is the stand-in.
  local path = beside('fix/.venv/bin') .. ':' .. path_without('ansible-language-server')
  with_path(path, function()
    local buf = t.open('../fix-loose/playbooks/site.yml')
    idle()
    press_format_key()
    t.eq('the text of the buffer', fixed, function()
      return lines(buf)
    end)
  end)
  -- Where the language server has it linted, and not where Neovim happens to
  -- be, which may be a project with a lint configuration of its own.
  local runs = fix_runs()
  t.eq('the folder the linter was run in', beside('fix-loose/playbooks'), runs[#runs].cwd)
end)

t.check('The format key does not hold up the editor while ansible-lint runs', function()
  local buf = open('waiting')
  local before = lines(buf)
  press_format_key()
  -- The key has been dealt with, and the next one could be typed.
  t.eq('the text of the buffer before the linter is done', before, lines(buf))
  t.eq('the text of the buffer', fixed, function()
    return lines(buf)
  end)
end)

t.check('What is typed while ansible-lint runs is kept', function()
  local buf = open('typing')
  idle()
  local seen = #notifications()
  press_format_key()
  -- Typed before Neovim has had the time to hear from the linter.
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { '        name: valkey' })
  local typed = lines(buf)

  -- The linter has fixed the file. The buffer is not made to show that:
  -- it holds something the file does not.
  t.wait('a notification', function()
    return #notifications() > seen
  end)
  idle()
  t.eq('the number of notifications', 1, #vim.list_slice(notifications(), seen + 1))
  t.eq('the text of the buffer', typed, lines(buf))
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
  t.eq('the text of the file', fixed, vim.fn.readfile(t.path(playbook('typing'))))
  -- The buffer and its file now differ, which Neovim would ask about when it
  -- next looks at the file. The checks that follow are spared that.
  vim.cmd.bwipeout({ buf, bang = true })
end)

t.check('A file that is closed while ansible-lint runs is fixed without a message', function()
  local buf = open('closed')
  idle()
  local seen = #notifications()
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
  -- Neovim hears from the linter after the linter has written the file.
  t.wait('the linter to have ended', function()
    return vim.fn.executable('pgrep') == 0
      or vim.system({ 'pgrep', '-f', 'playbooks/closed.yml' }):wait().code ~= 0
  end)
  idle()
  t.eq('the messages since the key', {}, vim.list_slice(messages(), shown + 1))
  t.eq('the notifications since the key', {}, vim.list_slice(notifications(), seen + 1))
end)

t.check('The format key typed twice is still undone with one undo', function()
  local buf = open('twice')
  local before = lines(buf)
  local file = t.path(playbook('twice'))
  -- The linter is held back twice over, so that a second run, if the second
  -- key starts one, writes the file after the first run is over and the
  -- buffer shows what it did. That is what a linter that takes a second
  -- makes of two keys typed a moment apart.
  local holds = { file .. '.hold.1', file .. '.hold.2' }
  for _, hold in ipairs(holds) do
    vim.fn.writefile({}, hold)
  end
  press_format_key()
  press_format_key()

  vim.fn.delete(holds[1])
  local ok, err = pcall(t.eq, 'the text of the buffer', fixed, function()
    return lines(buf)
  end)
  vim.fn.delete(holds[2])
  if not ok then
    error(err, 0)
  end
  t.wait('the linter to have ended', function()
    return vim.fn.executable('pgrep') == 0
      or vim.system({ 'pgrep', '-f', 'playbooks/twice.yml' }):wait().code ~= 0
  end)
  idle()

  vim.cmd('silent undo')
  t.eq('the text of the buffer after one undo', before, lines(buf))
end)

t.check('When ansible-lint fails the format key says why and leaves the file alone', function()
  local buf = open_without_server('../fix-broken/site.yml')
  local before = lines(buf)
  local said = said_after_format_key(#notifications())
  t.eq('the number of notifications', 1, #said)
  local why = "ModuleNotFoundError: No module named 'ansiblelint'"
  t.eq(
    'whether the notification has the error of the linter',
    true,
    said[1]:find(why, 1, true) ~= nil
  )
  t.eq('the text of the buffer', before, lines(buf))
  t.eq('the text of the file', before, vim.fn.readfile(beside('fix-broken/site.yml')))
end)

t.check('The format key says nothing when ansible-lint leaves a finding', function()
  local buf = open('upgrade')
  idle()
  local seen = #notifications()
  press_format_key()

  -- What the linter can fix is fixed, and what it cannot is still there.
  local expected = vim.deepcopy(fixed)
  expected[8] = '        state: latest'
  t.eq('the text of the buffer', expected, function()
    return lines(buf)
  end)
  idle()
  t.eq('the notifications since the key', {}, vim.list_slice(notifications(), seen + 1))
end)

t.check('The format key says so when ansible-lint is too old to fix a file', function()
  local buf = open_without_server('../fix-old/site.yml')
  local before = lines(buf)
  local said = said_after_format_key(#notifications())
  t.eq('the number of notifications', 1, #said)
  local why = 'ansible-lint: error: unrecognized arguments: --fix'
  t.eq(
    'whether the notification has the error of the linter',
    true,
    said[1]:find(why, 1, true) ~= nil
  )
  t.eq('the text of the buffer', before, lines(buf))
  t.eq('the text of the file', before, vim.fn.readfile(beside('fix-old/site.yml')))
end)

t.check('Without ansible-lint the format key says so and leaves the file alone', function()
  local path = path_without('ansible-lint')
  local file = '../fix-none/site.yml'
  local buf = with_path(path, function()
    local buf = t.open(file)
    -- Neovim may start a server one turn of its event loop after the file
    -- has been opened.
    idle()
    return buf
  end)
  install_valkey(buf)
  local before = lines(buf)

  local said = with_path(path, function()
    return said_after_format_key(#notifications())
  end)
  t.eq('the number of notifications', 1, #said)
  t.eq(
    'whether the notification names the linter',
    true,
    said[1]:find('ansible-lint', 1, true) ~= nil
  )
  -- Nothing is saved when nothing can be fixed.
  t.eq('the text of the buffer', before, lines(buf))
  t.eq('whether the buffer has unsaved changes', true, vim.bo[buf].modified)
  t.eq(
    'the text of the file',
    vim.split(vim.trim(short), '\n'),
    vim.fn.readfile(beside('fix-none/site.yml'))
  )
end)

t.check('When ansible-lint cannot be started the format key says so', function()
  local buf = open_without_server('../fix-gone/site.yml')
  local before = lines(buf)
  local said = said_after_format_key(#notifications())
  t.eq('the number of notifications', 1, #said)
  t.eq(
    'whether the notification names the linter',
    true,
    said[1]:find('ansible-lint', 1, true) ~= nil
  )
  t.eq('the text of the buffer', before, lines(buf))
  -- No other linter is run in its place: one further along PATH would fix
  -- the file by rules that are not the project's.
  t.eq('the text of the file', before, vim.fn.readfile(beside('fix-gone/site.yml')))
end)

t.check('In a buffer that has no file the format key says so and runs no linter', function()
  -- Neovim is in the folder of a project, so that there is a linter to run.
  local kept = vim.fn.chdir(beside('fix/ansible'))
  local ok, err = pcall(function()
    -- A new buffer, made Ansible by hand.
    with_path(path_without('ansible-language-server'), function()
      vim.cmd.enew()
      vim.bo.filetype = 'yaml.ansible'
      idle()
    end)
    local runs = #fix_runs()
    local said = said_after_format_key(#notifications())
    t.eq('the number of notifications', 1, #said)
    t.eq(
      'whether the notification says there is no file',
      true,
      said[1]:find('no file', 1, true) ~= nil
    )
    -- Given no file, the linter would take the whole project for what to fix.
    t.eq('the number of times the linter was run', runs, #fix_runs())
  end)
  vim.fn.chdir(kept)
  if not ok then
    error(err, 0)
  end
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
    local linter = beside('fix/.venv/bin/ansible-lint')
    -- Twice, and Neovim is left to itself after each run: once for a linter
    -- that the save started to end, once for Neovim to act on its end.
    for _ = 1, 2 do
      vim.system({ linter, '--offline', file }, { cwd = beside('fix/ansible') }):wait()
      idle()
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
  save()
  local ok, err = pcall(t.wait, 'the language server to have the saved file linted', function()
    return vim.tbl_contains(vim.tbl_values(runs), true)
  end)
  vim.api.nvim_del_autocmd(watch)
  if not ok then
    error(err, 0)
  end
end

t.check('Saving an Ansible file changes nothing in it', function()
  local buf = open('saved')
  if vim.fn.executable('ansible-language-server') == 1 then
    t.attached(buf, 'ansiblels')
  end

  -- A change, so that there is something to save. The linter could fix the
  -- line above it.
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { '        name: valkey' })
  local typed = lines(buf)
  save_and_outwait_linter(buf, function()
    vim.cmd('silent write')
  end)
  idle()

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
  local home = beside('fix-real-home')
  local kept = vim.env.ANSIBLE_HOME
  vim.env.ANSIBLE_HOME = home
  local ok, err = pcall(function()
    local buf = t.open('../fix-real/site.yml')
    idle()
    local seen = #notifications()
    local expected = install_valkey(buf)
    local before = lines(buf)
    press_format_key()
    t.eq('the text of the buffer', expected, function()
      return lines(buf)
    end)
    t.eq('whether the buffer has unsaved changes', false, vim.bo[buf].modified)
    t.eq('the text of the file', expected, vim.fn.readfile(beside('fix-real/site.yml')))
    idle()
    t.eq('the notifications since the key', {}, vim.list_slice(notifications(), seen + 1))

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
  vim.env.ANSIBLE_HOME = kept
  if not ok then
    error(err, 0)
  end
end)

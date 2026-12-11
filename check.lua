-- Checks that this config behaves as intended. Run from the repo root:
--
--   nvim -l check.lua [project]
--
-- This starts a second, headless Neovim on the config in this checkout (the
-- one this file is in, wherever that is), opens files of a small project that
-- it builds in a temporary directory, and prints one line per check: pass,
-- fail or skip. A check is skipped when a tool it needs is not installed.
-- The exit status is 0 when no check failed, 1 when one did, and 2 when the
-- run could not be carried out.
--
-- `project` is the path of a real project. Checks that need one are skipped
-- without it, and they only read from it.
--
-- Plugins, parsers and tools come from Neovim's usual data directory. State
-- and cache are kept in the temporary directory, which is removed at the end,
-- so a run adds nothing to your recent files, undo history or logs. Anything
-- Neovim prints while it runs is shown after the checks.
--
-- The checks are the files in check/. Each one names the files it needs in
-- the project and the checks to make on them:
--
--   local t = ...
--
--   t.files({ ['notes/todo.md'] = '# To do\n' })
--
--   t.check('A Markdown file is recognised', function()
--     local buf = t.open('notes/todo.md')
--     t.eq('the filetype', 'markdown', vim.bo[buf].filetype)
--   end)
--
-- A check fails when it raises an error. It looks only at what a person at
-- the keyboard could see: filetypes, attached language servers, buffer text,
-- diagnostics, highlighting. Every check runs in the same Neovim, started in
-- the project's directory, and on the same project, in the order of the file
-- names. A check that changes a file should have that file to itself.
--
--   t.files(files)        Adds files to the project, as path = text. Two
--                         check files may name the same file if they agree
--                         on its text. Text that starts with `#!` makes the
--                         file executable.
--   t.check(name, fn)     Adds a check.
--   t.path(path)          The absolute path of a project file.
--   t.open(path)          Edits a project file and returns its buffer.
--   t.attached(buf, name) Waits until the language server `name` is attached
--                         to the buffer and returns it.
--   t.eq(what, expected, actual)
--                         Fails unless the two are equal. If `actual` is a
--                         function, waits until what it returns is equal.
--   t.wait(what, fn)      Waits until `fn` returns something other than nil
--                         or false, and returns that.
--   t.need(tool)          Skips the check unless `tool` is on PATH.
--   t.skip(reason)        Skips the check.
--   t.project()           The project given on the command line. Skips the
--                         check when there is none.
--
-- Waiting never sleeps for a fixed time: it ends as soon as the awaited thing
-- is there, and fails the check when it is not there after 30 seconds.

local uv = vim.uv

local script = assert(uv.fs_realpath(debug.getinfo(1, 'S').source:sub(2)))
local checkout = vim.fs.dirname(script)

-- How long to wait for something that happens in the background, in seconds.
local patience = 30

local function say(text)
  io.stdout:write(text, '\n')
  io.stdout:flush()
end

-- Ends a run that cannot be carried out.
local function abort(message)
  io.stderr:write('check.lua: ', message, '\n')
  vim.cmd('2cquit')
end

-- The Neovim under test: loads the checks, builds the project, runs each
-- check and reports it. Returns the number of checks that failed.
---@param root string the temporary directory of this run
---@param project? string
local function run_checks(root, project)
  local config = uv.fs_realpath(vim.fn.stdpath('config'))
  if config ~= checkout then
    error(('this Neovim took its config from %s, not from %s'):format(config, checkout), 0)
  end

  local project_dir = vim.fs.joinpath(root, 'project')
  local files = {} ---@type table<string, { text: string, source: string }>
  local checks = {} ---@type { name: string, fn: function }[]
  local source ---@type string the check file being loaded

  local t = {}

  function t.files(new)
    for path, text in pairs(new) do
      local known = files[path]
      if known and known.text ~= text then
        local message = '%s and %s give different text for %s'
        error(message:format(known.source, source, path), 0)
      end
      files[path] = { text = text, source = source }
    end
  end

  function t.check(name, fn)
    checks[#checks + 1] = { name = name, fn = fn }
  end

  function t.path(path)
    return vim.fs.joinpath(project_dir, path)
  end

  function t.open(path)
    vim.cmd.edit(vim.fn.fnameescape(t.path(path)))
    return vim.api.nvim_get_current_buf()
  end

  function t.wait(what, fn)
    local found
    vim.wait(patience * 1000, function()
      found = fn()
      return found and true or false
    end, 50)
    if not found then
      error(('timed out after %ds waiting for %s'):format(patience, what), 0)
    end
    return found
  end

  function t.eq(what, expected, actual)
    local got = actual
    if type(actual) == 'function' then
      vim.wait(patience * 1000, function()
        got = actual()
        return vim.deep_equal(got, expected)
      end, 50)
    end
    if not vim.deep_equal(got, expected) then
      local message = '%s:\n  expected %s\n  got      %s'
      error(message:format(what, vim.inspect(expected), vim.inspect(got)), 0)
    end
  end

  function t.attached(buf, name)
    local what = ('%s to attach to %s'):format(name, vim.api.nvim_buf_get_name(buf))
    return t.wait(what, function()
      return vim.lsp.get_clients({ bufnr = buf, name = name })[1]
    end)
  end

  function t.skip(reason)
    error({ skip = reason })
  end

  function t.need(tool)
    if vim.fn.executable(tool) == 0 then
      t.skip(tool .. ' is not on PATH')
    end
  end

  function t.project()
    return project or t.skip('no project was given')
  end

  local sources = {}
  for name in vim.fs.dir(vim.fs.joinpath(checkout, 'check')) do
    if name:match('%.lua$') then
      sources[#sources + 1] = 'check/' .. name
    end
  end
  table.sort(sources)
  for _, name in ipairs(sources) do
    source = name
    assert(loadfile(vim.fs.joinpath(checkout, name)))(t)
  end
  if #checks == 0 then
    error('there are no checks in ' .. vim.fs.joinpath(checkout, 'check'), 0)
  end

  for path, file in pairs(files) do
    local full = t.path(path)
    vim.fn.mkdir(vim.fs.dirname(full), 'p')
    local fd = assert(io.open(full, 'w'))
    fd:write(file.text)
    fd:close()
    if vim.startswith(file.text, '#!') then
      assert(uv.fs_chmod(full, tonumber('755', 8)))
    end
  end

  say('Config: ' .. config)
  say('Data:   ' .. vim.fn.stdpath('data') .. '\n')

  local count = { pass = 0, fail = 0, skip = 0 }
  for _, check in ipairs(checks) do
    local ok, err = pcall(check.fn)
    if ok then
      count.pass = count.pass + 1
      say('pass  ' .. check.name)
    elseif type(err) == 'table' and err.skip then
      count.skip = count.skip + 1
      say(('skip  %s (%s)'):format(check.name, err.skip))
    else
      count.fail = count.fail + 1
      say('fail  ' .. check.name)
      say('      ' .. tostring(err):gsub('\n', '\n      '))
    end
  end
  say(('\n%d passed, %d failed, %d skipped'):format(count.pass, count.fail, count.skip))
  return count.fail
end

-- Removes the temporary directory. Language servers can still be writing to
-- their caches for a moment after the Neovim that started them has gone.
local function remove(root)
  vim.wait(5000, function()
    pcall(vim.fs.rm, root, { recursive = true, force = true })
    return uv.fs_stat(root) == nil
  end, 100)
end

-- The driver: starts the Neovim under test, passes on what it reports and
-- cleans up after it. Returns the exit status of the run.
---@param args string[]
local function drive(args)
  local project = args[1] and uv.fs_realpath(args[1])
  if #args > 1 then
    abort('usage: nvim -l check.lua [project]')
  elseif args[1] and vim.fn.isdirectory(project or '') == 0 then
    abort('not a directory: ' .. args[1])
  end

  -- Inside this Neovim's own temporary directory, which Neovim removes when
  -- it exits, however it exits.
  local root = vim.fn.tempname()
  vim.fn.mkdir(vim.fs.joinpath(root, 'project'), 'p')
  root = assert(uv.fs_realpath(root))

  -- The Neovim under test runs in this environment, except that its state
  -- and cache are kept in the temporary directory. It writes its own log.
  local env = vim.fn.environ()
  env.NVIM_LOG_FILE = nil
  env.CHECK_ROOT = root
  env.CHECK_PROJECT = project
  env.XDG_STATE_HOME = vim.fs.joinpath(root, 'state')
  env.XDG_CACHE_HOME = vim.fs.joinpath(root, 'cache')

  -- Neovim reads its config from the config home. Where that is not this
  -- checkout (a git worktree, a second clone), the Neovim under test gets a
  -- config home of its own that holds nothing but a link to this checkout.
  if uv.fs_realpath(vim.fn.stdpath('config')) ~= checkout then
    env.XDG_CONFIG_HOME = vim.fs.joinpath(root, 'config')
    local link = vim.fs.joinpath(env.XDG_CONFIG_HOME, vim.env.NVIM_APPNAME or 'nvim')
    vim.fn.mkdir(vim.fs.dirname(link), 'p')
    assert(uv.fs_symlink(checkout, link))
  end

  local messages = {}
  local child = vim.system({
    vim.v.progpath,
    '--headless',
    '-c',
    'luafile ' .. vim.fn.fnameescape(script),
  }, {
    cwd = vim.fs.joinpath(root, 'project'),
    env = env,
    clear_env = true,
    stdout = function(_, data)
      io.stdout:write(data or '')
      io.stdout:flush()
    end,
    stderr = function(_, data)
      messages[#messages + 1] = data
    end,
  })
  -- A run that is still going after this long is stuck. It is asked to end,
  -- so that it can remove its own temporary files, and killed only if it
  -- does not.
  local minutes = 10
  local in_time = vim.wait(minutes * 60 * 1000, function()
    return child:is_closing()
  end, 100)
  if not in_time then
    child:kill('sigterm')
  end
  local result = child:wait(5000)
  remove(root)

  local printed = vim.trim(table.concat(messages))
  if printed ~= '' then
    io.stderr:write('\nNeovim printed:\n', printed, '\n')
  end
  if not in_time then
    io.stderr:write(('check.lua: not finished after %d minutes, stopped\n'):format(minutes))
  elseif result.signal ~= 0 then
    io.stderr:write(('check.lua: Neovim was ended by signal %d\n'):format(result.signal))
  end
  return (in_time and result.signal == 0 and result.code <= 1) and result.code or 2
end

if vim.tbl_contains(vim.v.argv, '-l') then
  -- Started as a script. A driver never starts from inside a run: the Neovim
  -- under test is started without `-l`, and this stops one that is not.
  if vim.env.CHECK_ROOT then
    abort('a run is already in progress in this environment (CHECK_ROOT is set)')
  end
  local status = drive(arg)
  if status ~= 0 then
    vim.cmd(status .. 'cquit')
  end
elseif vim.env.CHECK_ROOT then
  -- Sourced by the Neovim under test, before it has finished starting.
  vim.api.nvim_create_autocmd('VimEnter', {
    once = true,
    callback = vim.schedule_wrap(function()
      local ok, failed = pcall(run_checks, vim.env.CHECK_ROOT, vim.env.CHECK_PROJECT)
      if not ok then
        abort(failed)
      end
      vim.cmd(failed > 0 and '1cquit' or 'qall!')
    end),
  })
else
  error('run this with: nvim -l check.lua', 0)
end

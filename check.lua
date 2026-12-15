-- Checks that this config behaves as intended. Run from the repo root:
--
--   nvim -l check.lua
--
-- This starts a second, headless Neovim on the config in this checkout (the
-- one this file is in, wherever that is), opens files of a small project that
-- it builds in a temporary directory, and prints one line per check: pass,
-- fail or skip, with the seconds that the check took. A check is skipped
-- when a tool it needs is not installed.
-- The exit status is 0 when no check failed, 1 when one did, and 2 when the
-- run could not be carried out.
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
--   t.needs(tool, ...)    The checks that are added after this, in the same
--                         file, are skipped unless each of these programs is
--                         on PATH. A later call replaces this one, and a
--                         call that names no program ends it. A check that
--                         must run without a program goes before the call
--                         that names it.
--   t.need(tool)          Skips the check that is running unless `tool` is
--                         on PATH: for a check that needs a program for its
--                         last part only.
--   t.skip(reason)        Skips the check that is running.
--   t.path(path)          The absolute path of a project file. A path that
--                         starts with `../` is beside the project: a second
--                         project, a folder of tools.
--   t.open(path)          Edits a project file and returns its buffer.
--   t.attached(buf, name) Waits until the language server `name` is attached
--                         to the buffer and returns it.
--   t.servers(buf, name, ...)
--                         The number of language servers of each of these
--                         names that a buffer has, by name: `{ yamlls = 1 }`.
--                         With nil for the buffer, the number that are
--                         running.
--   t.eq(what, expected, actual)
--                         Fails unless the two are equal. If `actual` is a
--                         function, waits until what it returns is equal.
--   t.wait(what, fn)      Waits until `fn` returns something other than nil
--                         or false, and returns that.
--   t.diagnostics(buf, filter)
--                         The diagnostics of a buffer that match each field
--                         of `filter`: `source`, `code`, `severity` (one of
--                         vim.diagnostic.severity) and `text`, a part of the
--                         message in any case. All of them without a filter.
--   t.diagnostic(buf, code) Returns the first diagnostic with that code, or nil.
--   t.wait_message(buf, text) Waits for a diagnostic containing the given text.
--
-- Waiting never sleeps for a fixed time: it ends as soon as the awaited thing
-- is there, and fails the check when it is not there after 30 seconds.
--
-- Typing, and reading what is shown:
--
--   t.keys(keys)          Types keys as a person would, mappings included,
--                         and returns once Neovim has dealt with them:
--                         `<leader>cf`, `ggdd`, `<Esc>`. As with keys that
--                         are typed, one undo takes back what they changed
--                         and leaves what was changed before them.
--   t.answer(keys)        Types keys as `t.keys` does and returns what Neovim
--                         says in answer, which is then not shown: `\t`.
--   t.complete(typed, label, action)
--                         Types keys that end in Insert mode and waits for a
--                         completion menu with an item that contains `label`.
--                         Chooses that item and types `action` (`<C-y>` to
--                         accept it, which is what happens without one, or
--                         `<C-e>` to turn it down), leaves Insert mode and
--                         returns the whole text of the item. Returns nil
--                         when no menu has such an item: a second after a
--                         menu without it, or after 30 seconds without one.
--   t.lines(buf)          The lines of a buffer, or of the current one.
--   t.save_gives(lines)   Saves the current buffer. Fails unless the buffer
--                         and its file then both have these lines.
--   t.statusline()        What the statusline of the current window shows.
--   t.inlay_hints(buf)    The text of each inlay hint shown in a buffer.
--
-- Highlighting. The config builds missing parsers in the background, and on
-- a new machine only after Mason has installed the tool that builds them. A
-- file that is opened before its parser is there is not highlighted by it
-- until it is opened again, so a check waits for the parsers it relies on
-- before it opens the file.
--
--   t.parsers(lang, ...)  Waits until Neovim can highlight each of these
--                         languages: it has the parser, and the rules that
--                         say which part of the text gets which highlight.
--   t.highlights(buf, text, lang)
--                         The names of the highlights that the parser of
--                         `lang` gives the first place where `text` is: for
--                         a YAML file `yaml`, and `jinja` or `bash` for what
--                         is written in those inside its strings. Without
--                         `lang`, the highlights that any parser gives that
--                         place, sorted, each with its language before it:
--                         `properties.string`.
--   t.highlights_at(buf, row, col, lang)
--                         The same for the place at a line and a column,
--                         both counted from 1.
--   t.languages(buf, text) The languages whose parsers give the first place
--                         where `text` is a highlight, sorted.
--   t.must_highlight(buf, lang, texts)
--                         Fails unless the parser of `lang` gives each of
--                         these texts a highlight.
--
-- Notifications and the environment:
--
--   t.idle()              Lets Neovim do what it has put off until it is
--                         idle: show a notification, start a language server
--                         for a file that was just opened. Not to be called
--                         from inside `t.wait` or `t.eq`.
--   t.notified()          Returns a function that returns the notifications
--                         made since, as the notification history has them.
--   t.path_without(program, ...)
--                         Neovim's PATH as it would be if these programs were
--                         not installed.
--   t.forbid_tools(...)   Put stand-ins on PATH and fail the check if any
--                         named program was invoked, even during idle time.
--   t.set(where, name, value)
--                         Sets `where[name]` until the check ends: an option
--                         in `vim.o`, a variable in `vim.env`.
--   t.open_with_path(path, file)
--                         Opens a project file while Neovim's PATH is `path`,
--                         which it stays until the check ends, so that a
--                         language server that is started for the file is
--                         started with that PATH. Returns the buffer.
--   t.cleanup(fn)         Calls `fn` when the check ends, whatever came of
--                         the check.
--   t.restore_cwd()       Puts Neovim's working directory back when the
--                         check ends. It follows the repository of a file
--                         that is opened, a moment after the file is.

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
local function run_checks(root)
  local config = uv.fs_realpath(vim.fn.stdpath('config'))
  if config ~= checkout then
    error(('this Neovim took its config from %s, not from %s'):format(config, checkout), 0)
  end

  local project_dir = vim.fs.joinpath(root, 'project')
  local files = {} ---@type table<string, { text: string, source: string }>
  local checks = {} ---@type { name: string, fn: function, needs: string[] }[]
  local source ---@type string the check file being loaded
  local needs = {} ---@type string[] the programs that the checks being added need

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
    checks[#checks + 1] = { name = name, fn = fn, needs = needs }
  end

  function t.needs(...)
    needs = {}
    -- A program may be given as nil, by a table of cases that names one for
    -- some of its cases only.
    for i = 1, select('#', ...) do
      needs[#needs + 1] = (select(i, ...))
    end
  end

  function t.path(path)
    return vim.fs.normalize(vim.fs.joinpath(project_dir, path))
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

  function t.servers(buf, ...)
    local count = {}
    for _, name in ipairs({ ... }) do
      count[name] = #vim.lsp.get_clients({ bufnr = buf, name = name })
    end
    return count
  end

  function t.keys(keys)
    -- `t`: typed. Without it Neovim takes the keys to come from a mapping,
    -- and undoes what they change together with what was changed before.
    vim.api.nvim_feedkeys(vim.keycode(keys), 'mtx', false)
  end

  function t.answer(keys)
    -- What a command says can be kept from the screen, so a command types
    -- the keys. They reach it in a variable: its own text cannot hold a key
    -- that ends a line.
    vim.g.check_keys = vim.keycode(keys)
    return vim.api.nvim_exec2([[call feedkeys(g:check_keys, 'mtx')]], { output = true }).output
  end

  function t.complete(typed, label, action)
    local ns = vim.api.nvim_create_namespace('check.complete')
    local found, left, settle
    -- Once only: a second <Esc> would wait in the queue for the next keys.
    local function leave()
      if not left then
        left = true
        vim.api.nvim_input('<Esc>')
      end
    end
    -- Neovim tells a screen that draws the menu itself what the menu holds.
    vim.ui_attach(ns, { ext_popupmenu = true }, function(event, items)
      if event ~= 'popupmenu_show' or found then
        return
      end
      for i, item in ipairs(items) do
        if item[1]:find(label, 1, true) then
          found = item[1]
          vim.schedule(function()
            vim.api.nvim_input(('<C-n>'):rep(i) .. (action or '<C-y>'))
          end)
          return
        end
      end
      -- A menu without the item: a later one may still have it.
      settle = settle or vim.defer_fn(leave, 1000)
    end)
    -- Insert mode is left only once the completion has made its changes.
    local done = vim.api.nvim_create_autocmd('CompleteDone', {
      callback = function()
        if found then
          vim.schedule(leave)
        end
      end,
    })
    local timeout = vim.defer_fn(leave, patience * 1000)
    -- Returns when Insert mode is left.
    vim.api.nvim_feedkeys(vim.keycode(typed), 'mtx!', false)
    for _, timer in ipairs({ timeout, settle }) do
      if not timer:is_closing() then
        timer:close()
      end
    end
    vim.api.nvim_del_autocmd(done)
    vim.ui_detach(ns)
    return found
  end

  function t.lines(buf)
    return vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false)
  end

  function t.save_gives(lines)
    local buf = vim.api.nvim_get_current_buf()
    vim.cmd('silent write')
    t.eq('the text of the buffer', lines, function()
      return t.lines(buf)
    end)
    t.eq('the text of the file', lines, vim.fn.readfile(vim.api.nvim_buf_get_name(buf)))
  end

  function t.statusline()
    return vim.api.nvim_eval_statusline(vim.wo.statusline, {}).str
  end

  function t.inlay_hints(buf)
    -- Neovim adds the hints to the lines it draws, so the screen is drawn
    -- first.
    vim.cmd.redraw()
    local shown = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      for _, chunk in ipairs(mark[4].virt_text or {}) do
        if chunk[2] == 'LspInlayHint' then
          shown[#shown + 1] = chunk[1]
        end
      end
    end
    return shown
  end

  function t.diagnostics(buf, filter)
    filter = filter or {}
    return vim.tbl_filter(function(item)
      -- A server gives a code as a number or as text.
      return (filter.source == nil or item.source == filter.source)
        and (filter.code == nil or tostring(item.code) == tostring(filter.code))
        and (filter.severity == nil or item.severity == filter.severity)
        and (filter.text == nil or item.message:lower():find(filter.text:lower(), 1, true) ~= nil)
    end, vim.diagnostic.get(buf))
  end

  function t.diagnostic(buf, code)
    return t.diagnostics(buf, { code = code })[1]
  end

  function t.wait_message(buf, text)
    return t.wait('diagnostic containing ' .. text, function()
      return t.diagnostics(buf, { text = text })[1]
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

  function t.parsers(...)
    local langs = { ... }
    local what = ('Neovim to have what it needs to highlight %s'):format(table.concat(langs, ', '))
    t.wait(what, function()
      for _, lang in ipairs(langs) do
        -- Both, and not the parser alone: the parser is put in place a moment
        -- before its rules are, and Neovim reads the rules of a language
        -- once. A file opened between the two has no highlighting, and
        -- neither has any later file of that language.
        if #vim.api.nvim_get_runtime_file('parser/' .. lang .. '.*', false) == 0 then
          return false
        end
        -- This checkout can extend a query before the base query is installed.
        local queries = vim.api.nvim_get_runtime_file('queries/' .. lang .. '/highlights.scm', true)
        if
          not vim.iter(queries):any(function(path)
            return not vim.startswith(uv.fs_realpath(path) or path, checkout .. '/')
          end)
        then
          return false
        end
      end
      return true
    end)
  end

  function t.highlights_at(buf, row, col, lang)
    -- Neovim highlights the lines that are on screen, and here there is no
    -- screen.
    local parser = vim.treesitter.get_parser(buf, nil, { error = false })
    if parser then
      parser:parse(true)
    end

    local names = {}
    for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row - 1, col - 1)) do
      -- Spell checking and private captures such as @_host add no colour.
      if capture.capture ~= 'spell' and not vim.startswith(capture.capture, '_') then
        if not lang then
          names[#names + 1] = capture.lang .. '.' .. capture.capture
        elseif capture.lang == lang then
          names[#names + 1] = capture.capture
        end
      end
    end
    if not lang then
      -- Two languages that highlight the same place come in no fixed order.
      table.sort(names)
    end
    return names
  end

  function t.highlights(buf, text, lang)
    for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
      local col = line:find(text, 1, true)
      if col then
        return t.highlights_at(buf, row, col, lang)
      end
    end
    error(('%s does not contain %s'):format(vim.api.nvim_buf_get_name(buf), text), 0)
  end

  function t.languages(buf, text)
    local langs = {}
    for _, name in ipairs(t.highlights(buf, text)) do
      local lang = name:match('^[^.]+')
      if not vim.list_contains(langs, lang) then
        langs[#langs + 1] = lang
      end
    end
    return langs
  end

  function t.must_highlight(buf, lang, texts)
    for _, text in ipairs(texts) do
      if #t.highlights(buf, text, lang) == 0 then
        error(('%s has no %s highlight'):format(text, lang), 0)
      end
    end
  end

  function t.idle()
    local turned = false
    vim.schedule(function()
      turned = true
    end)
    vim.wait(1000, function()
      return turned
    end)
  end

  function t.notified()
    local function notifications()
      return vim.tbl_map(function(notification)
        return notification.msg
      end, require('mini.notify').get_all())
    end
    -- A notification is shown once Neovim is idle, so one that was made just
    -- before is not counted as made since.
    t.idle()
    local before = #notifications()
    return function()
      return vim.list_slice(notifications(), before + 1)
    end
  end

  function t.path_without(...)
    local programs = { ... }
    -- Each folder that holds one of the programs is replaced by a folder of
    -- links to the other programs in it.
    local replacements = vim.fs.joinpath(root, 'without', table.concat(programs, '+'))
    local dirs = vim.split(vim.env.PATH, ':')
    for i, dir in ipairs(dirs) do
      local holds_one = vim.iter(programs):any(function(program)
        return vim.fn.executable(vim.fs.joinpath(dir, program)) == 1
      end)
      local links = vim.fs.normalize(vim.fs.joinpath(replacements, dir))
      if holds_one and not uv.fs_stat(links) then
        vim.fn.mkdir(links, 'p')
        for name in vim.fs.dir(dir) do
          if not vim.list_contains(programs, name) then
            uv.fs_symlink(vim.fs.joinpath(dir, name), vim.fs.joinpath(links, name))
          end
        end
      end
      dirs[i] = holds_one and links or dir
    end
    return table.concat(dirs, ':')
  end

  local cleanups = {} ---@type function[] of the check that is running

  function t.cleanup(fn)
    cleanups[#cleanups + 1] = fn
  end

  function t.set(where, name, value)
    local kept = where[name]
    where[name] = value
    t.cleanup(function()
      where[name] = kept
    end)
  end

  function t.restore_cwd()
    local cwd = vim.fn.getcwd()
    t.cleanup(function()
      t.idle()
      vim.fn.chdir(cwd)
    end)
  end

  function t.open_with_path(path, file)
    t.set(vim.env, 'PATH', path)
    local buf = t.open(file)
    -- Neovim may start a server one turn of its event loop after the file
    -- has been opened.
    t.idle()
    return buf
  end

  function t.forbid_tools(...)
    local bin = vim.fn.tempname()
    vim.fn.mkdir(bin)
    for _, name in ipairs({ ... }) do
      local path = vim.fs.joinpath(bin, name)
      vim.fn.writefile({ '#!/bin/sh', 'echo "$0" >> "$CHECK_TOOL_LOG"' }, path)
      assert(uv.fs_chmod(path, tonumber('755', 8)))
    end
    local log = vim.fs.joinpath(bin, 'invocations')
    t.set(vim.env, 'CHECK_TOOL_LOG', log)
    t.set(vim.env, 'PATH', bin .. ':' .. vim.env.PATH)
    t.cleanup(function()
      t.idle()
      t.eq(
        'unexpected invocations',
        {},
        vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
      )
    end)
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
    needs = {}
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
    local started = uv.hrtime()
    local ok, err = pcall(function()
      vim.iter(check.needs):each(t.need)
      check.fn()
    end)
    -- What the check asked to have done at its end, last first.
    while #cleanups > 0 do
      local done, why_not = pcall(table.remove(cleanups))
      if ok and not done then
        ok, err = false, why_not
      end
    end
    local seconds = (uv.hrtime() - started) / 1e9
    if ok then
      count.pass = count.pass + 1
      say(('pass  %s (%.1fs)'):format(check.name, seconds))
    elseif type(err) == 'table' and err.skip then
      count.skip = count.skip + 1
      say(('skip  %s (%s)'):format(check.name, err.skip))
    else
      count.fail = count.fail + 1
      say(('fail  %s (%.1fs)'):format(check.name, seconds))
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
  if #args > 0 then
    abort('usage: nvim -l check.lua')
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
      local ok, failed = pcall(run_checks, vim.env.CHECK_ROOT)
      if not ok then
        abort(failed)
      end
      vim.cmd(failed > 0 and '1cquit' or 'qall!')
    end),
  })
else
  error('run this with: nvim -l check.lua', 0)
end

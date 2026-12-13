-- Ask the same clangd that handles editing to resolve the database, working
-- directory and flags. This accounts for conditional .clangd fragments, too.
local M = {}

-- clangd prints a space-separated argument list, double quoting and escaping
-- individual arguments where necessary. Never pass the command to a shell.
local peg = vim.lpeg
local escaped = peg.P('\\') * peg.C(1) / '%1'
local quoted = peg.P('"') * peg.Cs((escaped + (1 - peg.P('"'))) ^ 0) * '"'
local word = peg.C((1 - peg.S(' "')) ^ 1)
local arguments = peg.Ct(((quoted + word) * peg.P(' ') ^ 0) ^ 1) * -peg.P(1)

-- Only carry compilation inputs. Discard the driver itself and options such
-- as -o, -MF, -Xclang and -fplugin that could write files or load code.
local paired = {
  '-D',
  '-U',
  '-I',
  '-F',
  '-isystem',
  '-isysroot',
  '-resource-dir',
  '-iquote',
  '-idirafter',
  '-include',
  '-imacros',
  '-iframework',
  '-target',
  '--target',
  '--sysroot',
  '--std',
  '-arch',
  '-x',
}
local plain = {
  '-undef',
  '-pthread',
  '-ffast-math',
  '-fno-fast-math',
  '-ffinite-math-only',
  '-fno-finite-math-only',
  '-fno-builtin',
  '-fno-strict-aliasing',
  '-fstrict-aliasing',
  '-fwrapv',
  '-fopenmp',
  '-fcommon',
  '-fno-common',
  '-fno-omit-frame-pointer',
  '-fomit-frame-pointer',
  '-fstack-protector',
  '-fstack-protector-strong',
  '-fPIC',
  '-fpic',
  '-fPIE',
  '-fpie',
  '-fblocks',
  '-fms-extensions',
  '-fshort-wchar',
  '-fshort-enums',
  '-fsigned-char',
  '-funsigned-char',
  '-ffreestanding',
  '-nostdinc',
  '-nostdlibinc',
  '-m32',
  '-m64',
  '-ansi',
  '-xc',
}
local joined = {
  '-D',
  '-U',
  '-I',
  '-F',
  '-std=',
  '--std=',
  '-resource-dir=',
  '-isystem',
  '-iquote',
  '--target=',
  '--sysroot=',
  '-march=',
  '-mcpu=',
  '-mtune=',
  '-mabi=',
  '-mmacosx-version-min=',
  '-fvisibility=',
}

-- Skip only known build outputs, diagnostics and debug settings.
local output = { '-o', '-MF', '-MT', '-MQ', '-MJ' }
local ignored = {
  '-c',
  '-pipe',
  '-MD',
  '-MMD',
  '-MP',
  '-W',
  '-w',
  '-pedantic',
  '-pedantic-errors',
  '-fcolor-diagnostics',
  '-fno-color-diagnostics',
}

local function ignorable(flag)
  return vim.list_contains(ignored, flag)
    or flag:match('^%-M[FTQJ].')
    or flag:match('^%-o.+%.o$')
    or flag:match('^%-W[%w%-]+$')
    or flag:match('^%-W[%w%-]+=')
    or flag:match('^%-g[0-3]?$')
    or flag:match('^%-ggdb[0-3]?$')
    or flag:match('^%-gdwarf%-%d$')
end

-- clangd injects its bundled headers when the project supplies no resource
-- directory. In that case the analyzer should use system Clang's headers.
local function clangd_resources(flag)
  local prefix = flag:match('^%-resource%-dir=(.+)/lib/clang/[%d.]+$')
  local server = prefix and vim.uv.fs_realpath(vim.fn.exepath('clangd'))
  return server and vim.fs.dirname(vim.fs.dirname(server)) == prefix
end

local function flags(argv)
  local inputs = {}
  local i = 2
  while i <= #argv and argv[i] ~= '--' do
    local flag = argv[i]
    local discard = vim.list_contains(output, flag)
    if discard or vim.list_contains(paired, flag) then
      local value = argv[i + 1]
      if not value or value:find('^[@%-]') then
        return nil, 'Invalid value for ' .. flag
      end
      if not discard then
        vim.list_extend(inputs, { flag, value })
      end
      i = i + 1
    elseif
      vim.list_contains(plain, flag)
      or flag:match('^%-O[%dsgz]?$')
      or flag == '-Ofast'
      or vim.iter(joined):any(function(prefix)
        return vim.startswith(flag, prefix)
      end)
    then
      if not clangd_resources(flag) then
        table.insert(inputs, flag)
      end
    elseif not ignorable(flag) then
      -- A missing semantic switch can hide entire branches. Never present
      -- an incomplete analysis as clean, or pass through arbitrary options.
      return nil, 'Unsupported analysis flag ' .. flag
    end
    i = i + 1
  end
  return inputs
end

local function inspect(file, callback, database)
  -- Only the compile command is needed. Limit clangd's per-token self-tests.
  local cmd = { 'clangd', '--check=' .. file, '--check-lines=1-1' }
  if database then
    -- A nested .clangd may otherwise switch to a different build.
    table.insert(cmd, '--compile-commands-dir=' .. vim.fs.dirname(database))
  end
  local started, why = pcall(
    vim.system,
    cmd,
    { text = true },
    vim.schedule_wrap(function(result)
      -- A source with errors can still have a valid compile command.
      local log = result.stderr
      local cwd, command = log:match('command [^\n]-is: %[(.-)%] ([^\n]+)')
      local argv = command and arguments:match(command)
      if
        not argv
        or vim.fn.isdirectory(cwd) == 0
        or log:match('Failed to load compilation database')
      then
        return callback(nil, 'Check the compilation database and clangd --check=' .. file)
      end
      local loaded = log:match('Loaded compilation database from ([^\n]+)')
      if database and (loaded ~= database or not log:find('Compile command from CDB', 1, true)) then
        return callback(nil, 'Could not find the compile command in ' .. database)
      end
      -- The driver can compile a .c file as C++. Check its resolved input
      -- language, including -x options and implicit driver defaults.
      local language = log:match('internal %(cc1%) args are: [^\n]* %-x (%S+)')
      if not language then
        return callback(nil, 'Cannot determine the language. Check clangd --check=' .. file)
      end
      local inputs, unsupported = flags(argv)
      callback({
        unsupported = unsupported,
        cwd = cwd,
        flags = inputs,
        database = loaded,
        is_c = language == 'c' or language == 'cpp-output',
      })
    end)
  )
  if not started then
    callback(nil, tostring(why))
  end
end

-- Isolate each command so clangd cannot substitute another target's
-- settings for a repeated file. Keep the entry's original working directory.
function M.inspect(file, callback, entry)
  if not entry then
    return inspect(file, callback)
  end
  local dir = vim.fn.tempname()
  local database = vim.fs.joinpath(dir, 'compile_commands.json')
  local function done(settings, err)
    vim.fn.delete(dir, 'rf')
    callback(settings, err)
  end
  local ok, err = pcall(function()
    vim.fn.mkdir(dir)
    vim.fn.writefile({ vim.json.encode({ entry }) }, database)
  end)
  if not ok then
    return done(nil, tostring(err))
  end
  inspect(file, done, database)
end

function M.units(database)
  if not database or vim.fs.basename(database) ~= 'compile_commands.json' then
    return nil, 'Select compile_commands.json with CompileFlags.CompilationDatabase in .clangd'
  end
  local ok, entries = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(database), '\n'))
  end)
  if not ok or not vim.islist(entries) then
    return nil, 'Invalid compilation database: ' .. database
  end
  local units = {}
  for _, entry in ipairs(entries) do
    if
      type(entry) ~= 'table'
      or type(entry.file) ~= 'string'
      or type(entry.directory) ~= 'string'
    then
      return nil, 'Invalid compilation entry in ' .. database
    end
    local file = entry.file
    if file:sub(1, 1) ~= '/' then
      file = vim.fs.joinpath(entry.directory, file)
    end
    file = vim.fs.normalize(file, { expand_env = false })
    if
      not (type(entry.command) == 'string' and entry.command:find('%S'))
      and not (
        vim.islist(entry.arguments)
        and type(entry.arguments[1]) == 'string'
        and entry.arguments[1]:find('%S')
      )
    then
      return nil, 'Missing compiler command in ' .. database
    end
    table.insert(units, { file = file, entry = entry })
  end
  return units
end

return M

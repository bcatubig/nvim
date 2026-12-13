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
  '-iquote',
  '-idirafter',
  '-include',
  '-imacros',
  '-iframework',
  '-target',
  '--target',
  '--sysroot',
  '-arch',
  '-x',
}
local plain = {
  '-pthread',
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
  '-isystem',
  '-iquote',
  '--target=',
  '--sysroot=',
  '-march=',
  '-mcpu=',
}

local function flags(argv)
  local inputs = {}
  local i = 2
  while i <= #argv and argv[i] ~= '--' do
    local flag = argv[i]
    if vim.list_contains(paired, flag) then
      local value = argv[i + 1]
      if not value or value:find('^[@%-]') then
        return nil
      end
      vim.list_extend(inputs, { flag, value })
      i = i + 1
    elseif
      vim.list_contains(plain, flag)
      or flag:match('^%-O[%dsgz]$')
      or vim.iter(joined):any(function(prefix)
        return vim.startswith(flag, prefix)
      end)
    then
      table.insert(inputs, flag)
    end
    i = i + 1
  end
  return inputs
end

function M.inspect(file, callback, database)
  local cmd = { 'clangd', '--check=' .. file }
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
      local inputs = argv and flags(argv)
      if
        not inputs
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
      callback({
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

-- Enumerate files only. clangd reads each compile command, including quoted
-- shell syntax in a "command" entry. No command in the database is executed.
function M.sources(database)
  if not database or vim.fs.basename(database) ~= 'compile_commands.json' then
    return nil, 'Select compile_commands.json with CompileFlags.CompilationDatabase in .clangd'
  end
  local ok, entries = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(database), '\n'))
  end)
  if not ok or not vim.islist(entries) then
    return nil, 'Invalid compilation database: ' .. database
  end
  local files, seen = {}, {}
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
    local command = entry.command
    if not command and vim.islist(entry.arguments) then
      local valid, joined_args = pcall(table.concat, entry.arguments, ' ')
      command = valid and joined_args
    end
    if type(command) ~= 'string' or command == '' then
      return nil, 'Missing compiler command in ' .. database
    end
    if (file:match('%.[ci]$') or command:match('%-x%s*c%f[%s%z]')) and not seen[file] then
      table.insert(files, file)
      seen[file] = true
    end
  end
  return files
end

return M

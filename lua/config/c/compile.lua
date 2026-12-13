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

function M.inspect(file, callback)
  local started, why = pcall(
    vim.system,
    { 'clangd', '--check=' .. file },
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
      callback({
        cwd = cwd,
        flags = inputs,
        database = log:match('Loaded compilation database from ([^\n]+)'),
      })
    end)
  )
  if not started then
    callback(nil, tostring(why))
  end
end

return M

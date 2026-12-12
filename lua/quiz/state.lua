-- What keys typed on a task change of the editor outside the task's buffer,
-- noted before they run and put back after. A task of the quiz and a replay
-- both use it, so that neither leaves a trace in my registers or histories.
--
-- Put back: the registers, the search pattern and whether it is highlighted,
-- the histories, the character that ; repeats and 'operatorfunc'. Not put
-- back, as Neovim gives no way to set them: the change that `.` repeats, the
-- last substitute, the last inserted text, the register that Q runs and, when
-- a whole Ex command was run, the command that @: repeats.
-- A history that is full drops its oldest entry for each one that is added.
local M = {}

-- The registers keys may write: unnamed, yanked, deleted, named, search.
local REGISTERS = '"0123456789abcdefghijklmnopqrstuvwxyz-/'

-- Ex commands, searches, expressions of <C-r>= and what input() was given.
local HISTORIES = { 'cmd', 'search', 'expr', 'input' }

--- The entries of a history, as :history lists them.
function M.listing(name)
  return vim.fn.execute('history ' .. name) .. '\n'
end

--- Whether a listing holds an entry. A long entry is cut short in a listing
--- and is not found.
function M.listed(entries, entry)
  return entries:find('  ' .. entry .. '\n', 1, true) ~= nil
end

--- Notes the state, for M.restore().
function M.save()
  local registers = {}
  for name in REGISTERS:gmatch('.') do
    registers[name] = vim.fn.getreginfo(name)
  end
  local history = {}
  for _, name in ipairs(HISTORIES) do
    -- The listing is to tell afterwards which entries were there already.
    history[name] = { last = vim.fn.histnr(name), entries = M.listing(name) }
  end
  return {
    registers = registers,
    hlsearch = vim.v.hlsearch,
    history = history,
    charsearch = vim.fn.getcharsearch(),
    operatorfunc = vim.go.operatorfunc,
  }
end

--- Puts back what M.save() noted.
function M.restore(state)
  -- A register that was empty is emptied again.
  local function put_back(name)
    local info = state.registers[name]
    vim.fn.setreg(name, next(info) and info or {})
  end
  -- Emptying the unnamed register empties register 0, so that comes before
  -- register 0 is put back. Filling it comes last: it says which register
  -- the unnamed one stands for.
  local unnamed_was_empty = next(state.registers['"']) == nil
  if unnamed_was_empty then
    put_back('"')
  end
  for name in pairs(state.registers) do
    if name ~= '"' then
      put_back(name)
    end
  end
  if not unnamed_was_empty then
    put_back('"')
  end
  -- What was run or searched for since leaves the histories again. An entry
  -- that was there before is not a new one: Neovim has moved it to the end,
  -- and deleting it would lose a command of mine. It stays, as the newest.
  for name, was in pairs(state.history) do
    for nr = vim.fn.histnr(name), was.last + 1, -1 do
      local entry = vim.fn.histget(name, nr)
      if entry ~= '' and not M.listed(was.entries, entry) then
        vim.fn.histdel(name, nr)
      end
    end
  end
  vim.fn.setcharsearch(state.charsearch)
  vim.go.operatorfunc = state.operatorfunc
  vim.v.hlsearch = state.hlsearch
end

return M

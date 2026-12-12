-- Reads the keys typed during a quiz task: counts them, groups them into
-- commands, and reports the techniques used and the habits that cost keys.
local M = {}

-- In a key string a special key is three bytes that start with 0x80, and a
-- modifier (<M-…>) is such a triple, with 0xfc second, in front of its key.
local K_SPECIAL, KS_MODIFIER = 0x80, 0xfc

--- Splits raw key bytes, as vim.on_key() passes them, into single keys.
---@param raw string
---@return string[]
function M.split(raw)
  local keys, i = {}, 1
  while i <= #raw do
    local first = i
    while raw:byte(i) == K_SPECIAL and raw:byte(i + 1) == KS_MODIFIER do
      i = i + 3
    end
    local b = raw:byte(i)
    if not b then
      i = #raw + 1
    elseif b == K_SPECIAL then
      i = i + 3
    else
      local len = b < 0x80 and 1 or b < 0xe0 and 2 or b < 0xf0 and 3 or 4
      i = i + 1
      for _ = 2, len do
        -- Inside a character the byte 0x80 is stored escaped, as three bytes.
        i = i + (raw:byte(i) == K_SPECIAL and 3 or 1)
      end
    end
    keys[#keys + 1] = raw:sub(first, i - 1)
  end
  return keys
end

--- The names of the keys in a string in <> notation, like 'ci"ok<Esc>'.
---@param notation string
---@return string[]
function M.parse(notation)
  return vim.tbl_map(vim.fn.keytrans, M.split(vim.keycode(notation)))
end

--- Whether a key name is an event that arrives as a key: the mouse, focus.
function M.is_noise(name)
  return name:find('Mouse') ~= nil
    or name:find('Drag') ~= nil
    or name:find('Release') ~= nil
    or name:find('ScrollWheel') ~= nil
    or name:find('^<Focus') ~= nil
end

local PRETTY = { ['<lt>'] = '<', ['<Bslash>'] = '\\', ['<Bar>'] = '|', ['<Space>'] = '␣' }

--- Key names as one readable string, cut to `width` cells when given.
---@param names string[]
---@param width? integer
function M.show(names, width)
  local parts = {}
  for i, name in ipairs(names) do
    parts[i] = PRETTY[name] or name
  end
  local text = table.concat(parts)
  if width and vim.fn.strdisplaywidth(text) > width then
    text = vim.fn.strcharpart(text, 0, width - 1) .. '…'
  end
  return text
end

-- Scoring

--- How a solution of `keys` keystrokes compares with par:
--- 'par' (at or near it), 'over' (a shorter way exists) or 'far'.
function M.rate(keys, par)
  if keys <= par + math.max(1, math.floor(par * 0.15)) then
    return 'par'
  elseif keys <= math.max(par + 3, par * 2) then
    return 'over'
  end
  return 'far'
end

M.points = { par = 1, over = 0.6, far = 0.25, skipped = 0 }

-- Commands

-- Keys that take the next key as an argument, and keys that start a
-- two-key command.
local CHAR_ARG =
  { f = 1, F = 1, t = 1, T = 1, r = 1, m = 1, ["'"] = 1, ['`'] = 1, ['"'] = 1, ['@'] = 1 }
local PREFIX = { g = 1, z = 1, Z = 1, ['['] = 1, [']'] = 1, ['<C-W>'] = 1 }
-- The g operators, which are doubled for a line: gUU, gcc, grr.
local G_OPERATOR =
  { U = 1, u = 1, ['~'] = 1, c = 1, r = 1, x = 1, m = 1, s = 1, ['='] = 1, q = 1, w = 1 }
-- mini.surround commands and how many characters each reads.
local SURROUND_ARGS = { sd = 1, sr = 2, sf = 1, sF = 1, sh = 1 }

-- Normal, Visual and Operator-pending mode: where keys are commands.
local function is_command_mode(mode)
  local first = mode:sub(1, 1)
  return first == 'n' or first == 'v' or first == 'V' or first == '\22'
end

-- Splits logged keys into tokens. A token is a command with the keys it
-- takes as arguments (`fx`, `"a`, `iw`), or a run of keys typed as text, in
-- Insert mode or on the command line:
--   c      the command, as its key names in a row; nil for text
--   m      the mode its first key was typed in
--   names  its key names
--   text   true for a run of text
-- Good enough to spot habits; not a full parser.
local function tokens(log)
  local out, i, recording = {}, 1, false
  local surround = _G.MiniSurround ~= nil
  local function take()
    i = i + 1
    return log[i] and log[i].k or ''
  end

  while i <= #log do
    local entry, first = log[i], i
    if is_command_mode(entry.m) then
      local key = entry.k
      local pending = entry.m:sub(1, 2) == 'no'
      local visual = entry.m:sub(1, 1) ~= 'n'
      local cmd = key
      if key == 'q' and not pending then
        if recording then
          recording = false
        else
          cmd, recording = key .. take(), true
        end
      elseif CHAR_ARG[key] then
        cmd = key .. take()
      elseif (key == 'i' or key == 'a') and (pending or visual) then
        cmd = key .. take()
      elseif PREFIX[key] then
        local second = take()
        cmd = key .. second
        if key == 'g' and G_OPERATOR[second] and log[i + 1] and log[i + 1].k == second then
          cmd = cmd .. take()
        end
      elseif key == 's' and surround and not pending then
        cmd = key .. take()
        if cmd == 'sa' and not visual then
          -- sa is an operator: its motion follows, then the character.
          while log[i + 1] and log[i + 1].m:sub(1, 2) == 'no' do
            cmd = cmd .. take()
          end
          cmd = cmd .. take()
        elseif cmd == 'sa' then
          cmd = cmd .. take()
        else
          for _ = 1, SURROUND_ARGS[cmd] or 0 do
            cmd = cmd .. take()
          end
        end
      end
      local names = {}
      for j = first, math.min(i, #log) do
        names[#names + 1] = log[j].k
      end
      out[#out + 1] = { c = cmd, m = entry.m, names = names }
    elseif out[#out] and out[#out].text then
      table.insert(out[#out].names, entry.k)
    else
      out[#out + 1] = { text = true, m = entry.m, names = { entry.k } }
    end
    i = i + 1
  end
  return out
end

--- Groups logged keys into commands. A pending argument stays with its
--- command, and keys typed in Insert mode or on the command line are left out.
---@param log { k: string, m: string }[] key name and the mode it was typed in
---@return { c: string, m: string }[]
function M.commands(log)
  return vim.tbl_filter(function(token)
    return not token.text
  end, tokens(log))
end

--- The keys of an attempt in the groups a reader takes them in: an operator
--- with its motion (d4w), a selection with what is done to it (vi"P), and the
--- text typed with the command that began it (ci"ok<Esc>, :sort u<CR>).
---@param log { k: string, m: string }[]
---@return string[][] the key names of each group
function M.groups(log)
  local groups, cur = {}, nil
  for _, token in ipairs(tokens(log)) do
    local normal = not token.text and token.m:sub(1, 1) == 'n' and token.m:sub(1, 2) ~= 'no'
    if not cur or (normal and not cur.unfinished) then
      cur = { names = {} }
      groups[#groups + 1] = cur
    end
    vim.list_extend(cur.names, token.names)
    -- A count or a register comes before the command it belongs to. A 0
    -- that does not follow a digit is a motion of its own.
    cur.count = normal
      and (token.c:match('^[1-9]$') ~= nil or (cur.count == true and token.c == '0'))
    cur.unfinished = cur.count or (normal and token.c:match('^".$') ~= nil)
  end
  return vim.tbl_map(function(group)
    return group.names
  end, groups)
end

-- Techniques

-- A task names the techniques its short solutions rest on, the main one first
-- (`tech` in challenges.lua), and M.used() below tells which of them the keys
-- of an attempt show.
--
-- `tier` says how often a technique earns its keys in everyday editing, as an
-- index into M.tiers. A gap in an earlier tier is the one to study first. The
-- tiers are an opinion, not a measurement: move a technique when its tier
-- does not match the work.
M.tiers = { 'Everyday', 'Regular', 'Occasional' }

M.techniques = {
  { id = 'count', tier = 1, name = 'Counts (4w, d2j, 14G)' },
  { id = 'find', tier = 1, name = 'f and t, with ; to repeat' },
  { id = 'search', tier = 1, name = 'Search as a motion (/ * n gn)' },
  { id = 'match', tier = 1, name = '% to the matching bracket' },
  { id = 'para', tier = 2, name = '{ and } between blank lines' },
  { id = 'operator', tier = 1, name = 'Operator + motion (dG, d4w, ct")' },
  { id = 'object', tier = 1, name = 'Text objects (iw, i", ap)' },
  { id = 'dot', tier = 1, name = '. to repeat a change' },
  { id = 'vblock', tier = 2, name = 'Visual block (Ctrl-V)' },
  { id = 'macro', tier = 3, name = 'Macros (q, @)' },
  { id = 'sub', tier = 2, name = ':substitute' },
  { id = 'global', tier = 3, name = ':global and :vglobal' },
  { id = 'sort', tier = 3, name = 'Sorting (:sort, gs)' },
  { id = 'put', tier = 2, name = 'Put and the registers (ddp, P over a selection)' },
  { id = 'register', tier = 2, name = 'Registers ("x, Ctrl-R)' },
  { id = 'incr', tier = 3, name = 'Ctrl-A and Ctrl-X' },
  { id = 'case', tier = 2, name = 'Case operators (gU, gu, ~)' },
  { id = 'join', tier = 2, name = 'J to join lines' },
  { id = 'indent', tier = 2, name = '> and < to indent' },
  { id = 'surround', tier = 2, name = 'mini.surround (sa, sd, sr)' },
  { id = 'comment', tier = 2, name = 'gc to comment' },
  { id = 'exchange', tier = 3, name = 'gx to exchange (mini.operators)' },
  { id = 'splitjoin', tier = 3, name = 'gS to split or join arguments' },
}

--- The technique with this id, nil when there is none.
function M.technique(id)
  for _, technique in ipairs(M.techniques) do
    if technique.id == id then
      return technique
    end
  end
end

-- Command modifiers that may stand before a range, each with the fewest
-- letters that name it.
local MODIFIERS = {
  silent = 3,
  keeppatterns = 5,
  keepjumps = 5,
  keepmarks = 3,
  lockmarks = 5,
  noautocmd = 3,
}

local function is_modifier(word)
  for name, least in pairs(MODIFIERS) do
    if #word >= least and vim.startswith(name, word) then
      return true
    end
  end
  return false
end

-- What follows the pattern that `text` begins with: an address /like this/
-- or ?this?.
local function after_pattern(text)
  local delimiter, i = text:sub(1, 1), 2
  while i <= #text do
    local char = text:sub(i, i)
    if char == '\\' then
      i = i + 2
    elseif char == delimiter then
      return text:sub(i + 1)
    else
      i = i + 1
    end
  end
  return ''
end

-- The part of an Ex command after its modifiers and its line range: the
-- s/a/b/ of :silent '<,'>s/a/b/ and of :/begin/,/end/s/a/b/.
local function ex_body(cmdline)
  local body = cmdline
  while true do
    local rest = body:gsub('^[%s:%%%$%.,;%d+%-]+', '')
    local word, tail = rest:match('^(%a+)!?(.*)$')
    if word and is_modifier(word) then
      rest = tail
    elseif rest:match("^'.") or rest:match('^\\[/?&]') then
      -- A mark, or the last pattern: \/, \? or \&.
      rest = rest:sub(3)
    elseif rest:match('^[/?]') then
      rest = after_pattern(rest)
    end
    if rest == body then
      return body
    end
    body = rest
  end
end

-- The operators: built in, and those of mini.operators and of commenting.
local OPERATOR = {}
for _, name in ipairs({ 'd', 'c', 'y', '>', '<lt>', '=', '!' }) do
  OPERATOR[name] = true
end
for _, name in ipairs({ 'gU', 'gu', 'g~', 'g?', 'gq', 'gw', 'gc', 'gx', 'gr', 'gs', 'gm', 'g=' }) do
  OPERATOR[name] = true
end

-- Whether the command at `idx` is an operator that is given a motion: dG,
-- dt) or d4w, but not a text object (di") and not the operator doubled (dd).
local function takes_motion(commands, idx)
  local operator = commands[idx]
  if not (OPERATOR[operator.c] and operator.m == 'n') then
    return false
  end
  local function pending(command)
    return command ~= nil and command.m:sub(1, 2) == 'no'
  end
  -- A count comes first, as in d4w. A 0 that does not follow a digit is the
  -- motion to the start of the line.
  local j, digit = idx + 1, '^[1-9]$'
  while pending(commands[j]) and commands[j].c:match(digit) do
    j, digit = j + 1, '^%d$'
  end
  local motion = commands[j]
  return pending(motion) and motion.c ~= operator.c and not motion.c:match('^[ia].')
end

--- The techniques a task's keys used, as a set of ids from M.techniques.
---@param commands { c: string, m: string }[]
---@param log { k: string, m: string }[]
---@param cmdlines string[] the Ex commands that were run
---@return table<string, boolean>
function M.used(commands, log, cmdlines)
  local used = {}
  for idx, t in ipairs(commands) do
    local c = t.c
    local pending = t.m:sub(1, 2) == 'no'
    local visual = t.m:sub(1, 1) ~= 'n'
    -- An operator with a motion is often another technique as well: >2j
    -- indents, d4w has a count.
    if takes_motion(commands, idx) then
      used.operator = true
    end
    if c:match('^[1-9]$') then
      used.count = true
    elseif c:match('^[fFtT].') or c == ';' or c == ',' then
      used.find = true
    elseif
      c == '/'
      or c == '?'
      or c == '*'
      or c == '#'
      or c == 'n'
      or c == 'N'
      or c == 'gn'
      or c == 'gN'
    then
      used.search = true
    elseif c == '%' then
      used.match = true
    elseif c == '{' or c == '}' then
      used.para = true
    elseif (pending or visual) and c:match('^[ia].') then
      used.object = true
    elseif c == '.' then
      used.dot = true
    elseif c == '<C-V>' then
      used.vblock = true
    elseif c:match('^[q@].') or c == 'Q' then
      used.macro = true
    elseif c:match('^".') then
      used.register = true
    elseif c == 'p' or c == 'P' or c:match('^[g%[%]][pP]$') then
      used.put = true
    elseif c:match('^g?<C%-[AX]>$') then
      used.incr = true
    elseif c:match('^g[Uu~]') or c == '~' or (visual and (c == 'U' or c == 'u')) then
      used.case = true
    elseif c == 'J' or c == 'gJ' then
      used.join = true
    elseif c == '>' or c == '<lt>' then
      used.indent = true
    elseif c:match('^s[adr]') and _G.MiniSurround then
      used.surround = true
    elseif c:match('^gc') then
      used.comment = true
    elseif c:match('^gx') then
      used.exchange = true
    elseif c == 'gS' then
      used.splitjoin = true
    elseif c:match('^gs') then
      used.sort = true
    end
  end
  for _, entry in ipairs(log) do
    local mode = entry.m:sub(1, 1)
    if entry.k == '<C-R>' and (mode == 'i' or mode == 'c') then
      used.register = true
    end
  end
  for _, cmdline in ipairs(cmdlines) do
    local body = ex_body(cmdline)
    local global = body:match('^[gv]!?%p') or body:match('^v?global')
    if global then
      used.global = true
    end
    if body:match('^s%A') or body:match('^sub') or (global and body:find('%ps%p')) then
      used.sub = true
    end
    if body:match('^sor') or body:match('^!%s*sort') then
      used.sort = true
    end
  end
  return used
end

-- Habits

M.habit_list = {
  {
    id = 'hjkl',
    what = 'h, j, k or l four or more times in a row',
    fix = 'A count (6j), a word or f motion, } or a search gets there in two or three keys.',
  },
  {
    id = 'arrows',
    what = 'Arrow keys',
    fix = 'h j k l keep your hands in place. In Insert mode, leave it and use a motion.',
  },
  {
    id = 'x',
    what = 'x three or more times in a row',
    fix = 'Delete with a motion: dw, dt), d3l.',
  },
  {
    id = 'words',
    what = 'w, b or e four or more times in a row',
    fix = 'f or t to a character, a count (4w), or a search.',
  },
  {
    id = 'backspace',
    what = 'Backspace four or more times in a row',
    fix = 'In Insert mode Ctrl-W deletes the word before the cursor and Ctrl-U the whole insert.',
  },
  {
    id = 'visual',
    what = 'Visual mode for a span one motion names',
    fix = 'Give the motion to the operator: diw, not viwd. It is shorter and repeats with .',
  },
  {
    id = 'delete-insert',
    what = 'd, then i',
    fix = 'c deletes and starts Insert mode in one command (cw, ct), C), and repeats with .',
  },
  {
    id = 'ends',
    what = '$a or 0i',
    fix = 'A appends at the end of the line, I inserts at its start.',
  },
}

local ARROW = { ['<Left>'] = 1, ['<Right>'] = 1, ['<Up>'] = 1, ['<Down>'] = 1 }

--- How often each habit of M.habit_list shows in a task's keys.
---@param commands { c: string, m: string }[]
---@param log { k: string, m: string }[]
---@return table<string, integer>
function M.habits(commands, log)
  local found = {}
  local function add(id)
    found[id] = (found[id] or 0) + 1
  end

  -- The same command over and over.
  local i = 1
  while i <= #commands do
    local c, last = commands[i].c, i
    while commands[last + 1] and commands[last + 1].c == c do
      last = last + 1
    end
    local n = last - i + 1
    if n >= 4 and c:match('^[hjkl]$') then
      add('hjkl')
    elseif n >= 3 and (c == 'x' or c == 'X') then
      add('x')
    elseif n >= 4 and c:match('^[wbeWBE]$') then
      add('words')
    end
    i = last + 1
  end

  for idx, t in ipairs(commands) do
    local c, nxt = t.c, commands[idx + 1]
    if ARROW[c] then
      add('arrows')
    elseif c == 'v' and t.m == 'n' then
      -- v, an optional count, one motion or text object, then the operator.
      local j = idx + 1
      while commands[j] and commands[j].c:match('^%d$') do
        j = j + 1
      end
      local motion, operator = commands[j], commands[j + 1]
      if
        motion
        and operator
        and operator.m == 'v'
        and operator.c:match('^[dcyx]$')
        and not motion.c:match('^[dcyxvVoO]$')
      then
        add('visual')
      end
    elseif c == 'd' and t.m == 'n' then
      local j = idx + 1
      while commands[j] and commands[j].m:sub(1, 2) == 'no' do
        j = j + 1
      end
      if commands[j] and commands[j].c == 'i' and commands[j].m == 'n' then
        add('delete-insert')
      end
    elseif nxt and nxt.m == 'n' and t.m == 'n' then
      -- The 0 of a count, as in 10i, is not the motion.
      local before = commands[idx - 1]
      local in_count = c == '0' and before and before.m == 'n' and before.c:match('^%d$')
      local to_start = (c == '0' and not in_count) or c == '^'
      if (c == '$' and nxt.c == 'a') or (to_start and nxt.c == 'i') then
        add('ends')
      elseif c == 'D' and nxt.c == 'a' then
        add('delete-insert')
      end
    end
  end

  -- Insert mode.
  local backspaces = 0
  for idx, entry in ipairs(log) do
    local insert = entry.m:sub(1, 1) == 'i'
    if insert and ARROW[entry.k] then
      add('arrows')
    end
    backspaces = (insert and entry.k == '<BS>') and backspaces + 1 or 0
    local next_entry = log[idx + 1]
    local run_ends = not (next_entry and next_entry.m:sub(1, 1) == 'i' and next_entry.k == '<BS>')
    if backspaces >= 4 and run_ends then
      add('backspace')
    end
  end
  return found
end

return M

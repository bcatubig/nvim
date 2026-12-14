local t = ...
local api = vim.api

local source = {
  'int main(void)',
  '{',
  '    return sensor_cou;',
  '}',
}

local function fixture(dir)
  t.files({
    [dir .. '/compile_flags.txt'] = '-I.\n',
    [dir .. '/sensor.h'] = '#pragma once\nextern int sensor_count;\n',
    [dir .. '/sensor.c'] = '#include "sensor.h"\nint sensor_count;\n',
    [dir .. '/main.c'] = table.concat(source, '\n') .. '\n',
  })
end

fixture('../c-iwyu')
fixture('../c-no-insert')
t.files({ ['../c-no-insert/.clangd'] = 'Completion:\n  HeaderInsertion: Never\n' })

local function open(dir)
  local client = t.attached(t.open(dir .. '/sensor.c'), 'clangd')
  t.wait('sensor_count in the project index', function()
    local reply = client:request_sync('workspace/symbol', { query = 'sensor_count' }, 1000)
    return reply and reply.result and #reply.result > 0
  end)
  local buf = t.open(dir .. '/main.c')
  t.attached(buf, 'clangd')
  t.wait_message(buf, 'sensor_cou')
  return buf
end

-- Asks for completion at the end of the unfinished name, chooses
-- `sensor_count` and types `action`. Returns what the menu showed for it.
local function complete(action)
  vim.fn.search('sensor_cou;', 'cw')
  return t.complete('$i<C-Space>', 'sensor_count', action)
end

t.needs('clangd')

t.check('C completion marks a missing header and inserts it once, only on acceptance', function()
  local buf = open('../c-iwyu')
  local label = complete('<C-e>')
  t.eq('label', '•sensor_count', label)
  t.eq('cancelled', source, t.lines(buf))

  complete('<C-y>')
  local expected = {
    '#include "sensor.h"',
    'int main(void)',
    '{',
    '    return sensor_count;',
    '}',
  }
  t.eq('accepted', expected, t.lines(buf))
  api.nvim_buf_set_lines(buf, 3, 4, false, { source[3] })
  t.eq('included label', ' sensor_count', complete('<C-y>'))
  t.eq('included once', expected, t.lines(buf))
end)

t.check('C completion respects a project that disables header insertion', function()
  local buf = open('../c-no-insert')
  t.eq('no indicator', ' sensor_count', complete('<C-y>'))
  t.eq('no include', { source[1], source[2], '    return sensor_count;', source[4] }, t.lines(buf))
end)

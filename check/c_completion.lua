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
  t.need('clangd')
  local client = t.attached(t.open(dir .. '/sensor.c'), 'clangd')
  t.wait('sensor_count in the project index', function()
    local reply = client:request_sync('workspace/symbol', { query = 'sensor_count' }, 1000)
    return reply and reply.result and #reply.result > 0
  end)
  local buf = t.open(dir .. '/main.c')
  t.attached(buf, 'clangd')
  t.wait('incomplete variable', function()
    for _, d in ipairs(vim.diagnostic.get(buf)) do
      if d.message:find('sensor_cou') then
        return true
      end
    end
  end)
  return buf
end

-- Read the labels Neovim sends to the popup menu while still in insert mode.
local function complete(action)
  local ns = api.nvim_create_namespace('check.c.completion')
  local label
  vim.ui_attach(ns, { ext_popupmenu = true }, function(event, items)
    if event ~= 'popupmenu_show' or label then
      return
    end
    for i, item in ipairs(items) do
      if item[1]:find('sensor_count', 1, true) then
        label = item[1]
        vim.schedule(function()
          api.nvim_input(('<C-n>'):rep(i) .. action)
        end)
        break
      end
    end
  end)
  -- Let the completion apply any extra edits before leaving insert mode.
  local done = api.nvim_create_autocmd('CompleteDone', {
    callback = vim.schedule_wrap(function()
      api.nvim_input('<Esc>')
    end),
  })
  local timeout = vim.defer_fn(function()
    api.nvim_input('<Esc>')
  end, 30000)
  vim.fn.search('sensor_cou;', 'cw')
  api.nvim_feedkeys(vim.keycode('$i<C-Space>'), 'mx!', false)
  if not timeout:is_closing() then
    timeout:close()
  end
  api.nvim_del_autocmd(done)
  vim.ui_detach(ns)
  return assert(label, 'sensor_count missing from completion menu')
end

t.check('C completion marks a missing header and inserts it once, only on acceptance', function()
  local buf = open('../c-iwyu')
  local label = complete('<C-e>')
  t.eq('label', '•sensor_count', label)
  t.eq('cancelled', source, api.nvim_buf_get_lines(buf, 0, -1, false))

  complete('<C-y>')
  local expected = {
    '#include "sensor.h"',
    'int main(void)',
    '{',
    '    return sensor_count;',
    '}',
  }
  t.eq('accepted', expected, api.nvim_buf_get_lines(buf, 0, -1, false))
  api.nvim_buf_set_lines(buf, 3, 4, false, { source[3] })
  t.eq('included label', ' sensor_count', complete('<C-y>'))
  t.eq('included once', expected, api.nvim_buf_get_lines(buf, 0, -1, false))
end)

t.check('C completion respects a project that disables header insertion', function()
  local buf = open('../c-no-insert')
  t.eq('no indicator', ' sensor_count', complete('<C-y>'))
  t.eq(
    'no include',
    { source[1], source[2], '    return sensor_count;', source[4] },
    api.nvim_buf_get_lines(buf, 0, -1, false)
  )
end)

local t = ...

-- Messages and the command line: lua/config/messages.lua turns ui2 on.
--
-- ui2 draws on a screen, and the Neovim under test has none, so that it
-- draws the messages is not checked here. What is checked is that it can be
-- turned on, and what happens where it cannot.

local warning = 'ui2 could not be turned on, so messages are shown the old way:\n'

-- The notifications that are about ui2, of all that were made so far.
local function warnings()
  t.idle()
  local found = {}
  for _, notification in ipairs(require('mini.notify').get_all()) do
    if notification.msg:find('ui2', 1, true) then
      found[#found + 1] = notification.msg
    end
  end
  return found
end

t.check('Neovim starts with no warning that ui2 could not be turned on', function()
  t.eq('the warnings about ui2', {}, warnings())
end)

t.check('Where ui2 cannot be turned on, a warning says why and Neovim carries on', function()
  -- A Neovim that has no ui2: asking for its module fails.
  local module = 'vim._core.ui2'
  local kept = package.loaded[module]
  package.loaded[module] = nil
  package.preload[module] = function()
    error('this Neovim has no ui2', 0)
  end
  t.cleanup(function()
    package.preload[module] = nil
    package.loaded[module] = kept
  end)

  -- The config turns it on again, as it does when Neovim starts.
  package.loaded['config.messages'] = nil
  local notified = t.notified()
  require('config.messages')

  t.eq('what Neovim says', { warning .. 'this Neovim has no ui2' }, notified)
end)

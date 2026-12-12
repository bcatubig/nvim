-- Messages and the command line are drawn by ui2, which comes with Neovim.
-- A message that is too long for the command line no longer stops for a key
-- ("Press ENTER"): it is cut short and marked `[+N]`, and `g<` shows all of
-- it in a pager.
--
-- ui2 is experimental, and its module has a private name that a later Neovim
-- may change. Where it cannot be turned on, Neovim shows messages the way it
-- did before, and a warning says so.
local ok, why_not = pcall(function()
  require('vim._core.ui2').enable({})
end)
if not ok then
  local message = 'ui2 could not be turned on, so messages are shown the old way:\n'
  vim.notify(message .. tostring(why_not), vim.log.levels.WARN)
end

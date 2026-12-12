-- :Quiz finds the gaps in my editing. It gives short editing tasks, counts the
-- keystrokes of each against a known short solution, and ends with a report.
--
--   :Quiz               ask for the full quiz or the short one
--   :Quiz short         one task per skill
--   :Quiz missed        the tasks whose latest result is still open
--   :Quiz {technique}   the tasks of one technique; <Tab> lists them
--   :Quiz report        the report of the latest run, again
--   :Quiz check         replay every solution, to see that the tasks are sound.
--                       From a shell: nvim --headless +'Quiz check' +qa
--
-- A full or short quiz that is stopped, or cut off by closing Neovim, is kept:
-- the next :Quiz offers to carry on with it.
--
-- The code is in lua/quiz/ and is only loaded when the command runs.
vim.api.nvim_create_user_command('Quiz', function(cmd)
  require('quiz').start(cmd.args)
end, {
  nargs = '?',
  desc = 'Editing quiz: find the gaps in my Neovim knowledge',
  complete = function(lead)
    return require('quiz').complete(lead)
  end,
})

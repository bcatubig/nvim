-- Git
local map = vim.keymap.set

local diff = require('mini.diff')
diff.setup({
  view = {
    style = 'sign',
    -- A thin bar for added and changed lines, an arrow where lines were removed.
    signs = { add = '▎', change = '▎', delete = '\u{f0da}' },
  },
  -- ]h and [h wrap around the ends of the file.
  options = { wrap_goto = true },
})
local git = require('mini.git')
git.setup({})

map('n', '<leader>go', diff.toggle_overlay, { desc = 'Toggle diff overlay' })
map({ 'n', 'x' }, '<leader>gs', git.show_at_cursor, { desc = 'Show git history at cursor' })
map('n', '<leader>gh', require('mini.extra').pickers.git_hunks, { desc = 'Find git hunks' })

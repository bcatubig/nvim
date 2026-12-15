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

map('n', '<leader>go', diff.toggle_overlay, { desc = 'Toggle diff overlay' })

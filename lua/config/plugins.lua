vim.api.nvim_create_autocmd('PackChanged', {
  group = vim.api.nvim_create_augroup('config.pack', { clear = true }),
  callback = function(ev)
    if ev.data.spec.name == 'nvim-treesitter' and ev.data.kind == 'update' then
      if not ev.data.active then
        vim.cmd.packadd('nvim-treesitter')
      end
      vim.cmd('TSUpdate')
    end
  end,
})

vim.pack.add({
  { src = 'https://github.com/nvim-mini/mini.nvim' },
  { src = 'https://github.com/neovim/nvim-lspconfig' },
  { src = 'https://github.com/nvim-treesitter/nvim-treesitter' },
  { src = 'https://github.com/olimorris/onedarkpro.nvim' },
})

require('onedarkpro').setup({})
vim.cmd.colorscheme('onedark')

require('mini.basics').setup({
  mappings = {
    windows = true,
  },
})

require('nvim-treesitter').install({
  'bash',
  'python',
  'toml',
  'terraform',
  'json',
  'yaml',
  'go',
  'gomod',
  'gosum',
  'gowork',
})
-- mini.nvim is a bundle of independent modules; only the ones set up here load.
local pick = require('mini.pick')
pick.setup()

local map = vim.keymap.set
map('n', '<leader>ff', pick.builtin.files, { desc = 'Find files' })
map('n', '<leader>fg', pick.builtin.grep_live, { desc = 'Live grep' })
map('n', '<leader>fb', pick.builtin.buffers, { desc = 'Find buffers' })
map('n', '<leader>fh', pick.builtin.help, { desc = 'Find help' })

require('mini.ai').setup({})
require('mini.operators').setup({})
require('mini.surround').setup({})
require('mini.clue').setup({
  triggers = {
    { mode = { 'n', 'x' }, keys = '<Leader>' },
  },
})
require('mini.bracketed').setup({})
require('mini.files').setup({})
require('mini.completion').setup({})
require('mini.icons').setup({})
require('mini.statusline').setup({})
require('mini.pairs').setup({})
require('mini.move').setup({})
require('mini.snippets').setup({})
-- Show git hunks as signs in the gutter. The default, with line numbers on,
-- is to colour the line numbers instead.
require('mini.diff').setup({
  view = { style = 'sign' },
})
require('mini.git').setup({})
require('mini.splitjoin').setup({})
require('mini.extra').setup({})
require('mini.notify').setup({})

local indentscope = require('mini.indentscope')
indentscope.setup({
  symbol = '│',
  draw = { delay = 0, animation = indentscope.gen_animation.none() },
})

require('mini.trailspace').setup({})

-- Delete a buffer without closing the window it is shown in.
local bufremove = require('mini.bufremove')
bufremove.setup({})
map('n', '<leader>bd', bufremove.delete, { desc = 'Delete buffer' })

local hipatterns = require('mini.hipatterns')
hipatterns.setup({
  highlighters = {
    -- Highlight these words when they stand alone, e.g. in comments.
    fixme = { pattern = '%f[%w]()FIXME()%f[%W]', group = 'MiniHipatternsFixme' },
    hack = { pattern = '%f[%w]()HACK()%f[%W]', group = 'MiniHipatternsHack' },
    todo = { pattern = '%f[%w]()TODO()%f[%W]', group = 'MiniHipatternsTodo' },
    note = { pattern = '%f[%w]()NOTE()%f[%W]', group = 'MiniHipatternsNote' },
    -- Show #rrggbb colour codes in their own colour.
    hex_color = hipatterns.gen_highlighter.hex_color(),
  },
})

local map_multistep = require('mini.keymap').map_multistep
map_multistep('i', '<Tab>', { 'minisnippets_next', 'pmenu_next' })
map_multistep('i', '<S-Tab>', { 'minisnippets_prev', 'pmenu_prev' })
map_multistep('i', '<CR>', { 'pmenu_accept', 'minipairs_cr' })
map_multistep('i', '<BS>', { 'minipairs_bs' })

local map = vim.keymap.set

-- Plugins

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
  { src = 'https://github.com/nvim-lualine/lualine.nvim' },
  { src = 'https://github.com/nvim-treesitter/nvim-treesitter' },
  { src = 'https://github.com/olimorris/onedarkpro.nvim' },
  { src = 'https://github.com/stevearc/oil.nvim' },
})

-- Colorscheme

require('onedarkpro').setup({})
vim.cmd.colorscheme('onedark')

-- Treesitter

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

-- Editing

require('mini.basics').setup({
  mappings = {
    windows = true,
  },
})
require('mini.ai').setup({})
require('mini.operators').setup({})
require('mini.surround').setup({})
require('mini.pairs').setup({})
require('mini.move').setup({})
require('mini.splitjoin').setup({})
require('mini.bracketed').setup({})

-- Completion

require('mini.completion').setup({})
require('mini.snippets').setup({})

local map_multistep = require('mini.keymap').map_multistep
map_multistep('i', '<Tab>', { 'minisnippets_next', 'pmenu_next' })
map_multistep('i', '<S-Tab>', { 'minisnippets_prev', 'pmenu_prev' })
map_multistep('i', '<CR>', { 'pmenu_accept', 'minipairs_cr' })
map_multistep('i', '<BS>', { 'minipairs_bs' })

-- UI

local icons = require('mini.icons')
icons.setup({})
-- lualine looks up its icons through nvim-web-devicons.
icons.mock_nvim_web_devicons()
require('lualine').setup({})
require('mini.notify').setup({})
require('mini.trailspace').setup({})

local indentscope = require('mini.indentscope')
indentscope.setup({
  symbol = '│',
  draw = { delay = 0, animation = indentscope.gen_animation.none() },
})

local hipatterns = require('mini.hipatterns')
hipatterns.setup({
  highlighters = {
    fixme = { pattern = '%f[%w]()FIXME()%f[%W]', group = 'MiniHipatternsFixme' },
    hack = { pattern = '%f[%w]()HACK()%f[%W]', group = 'MiniHipatternsHack' },
    todo = { pattern = '%f[%w]()TODO()%f[%W]', group = 'MiniHipatternsTodo' },
    note = { pattern = '%f[%w]()NOTE()%f[%W]', group = 'MiniHipatternsNote' },
    hex_color = hipatterns.gen_highlighter.hex_color(),
  },
})

-- Find

local pick = require('mini.pick')
pick.setup()
local extra = require('mini.extra')
extra.setup({})

map('n', '<leader>ff', pick.builtin.files, { desc = 'Find files' })
map('n', '<leader>fg', pick.builtin.grep_live, { desc = 'Live grep' })
map('n', '<leader>fb', pick.builtin.buffers, { desc = 'Find buffers' })
map('n', '<leader>fh', pick.builtin.help, { desc = 'Find help' })
map('n', '<leader>f.', pick.builtin.resume, { desc = 'Resume last picker' })
map('n', '<leader>fr', function()
  extra.pickers.oldfiles({ current_dir = true })
end, { desc = 'Find recent files' })
map('n', '<leader>fd', extra.pickers.diagnostic, { desc = 'Find diagnostics' })
map('n', '<leader>fs', function()
  extra.pickers.lsp({ scope = 'document_symbol' })
end, { desc = 'Find symbols in buffer' })
map('n', '<leader>ft', extra.pickers.hipatterns, { desc = 'Find TODO/FIXME notes' })

-- Files

local oil = require('oil')
oil.setup({
  view_options = { show_hidden = true },
  keymaps = {
    -- Leave these to window navigation.
    ['<C-h>'] = false,
    ['<C-l>'] = false,
    -- Closes the floating explorer only.
    ['<Esc>'] = {
      callback = function()
        if vim.w.is_oil_win then
          oil.close()
        end
      end,
      desc = 'Close the floating explorer',
      mode = 'n',
    },
  },
})
map('n', '-', oil.open_float, { desc = 'Open file explorer' })

-- Git

local diff = require('mini.diff')
diff.setup({
  view = { style = 'sign' },
})
local git = require('mini.git')
git.setup({})

map('n', '<leader>go', diff.toggle_overlay, { desc = 'Toggle diff overlay' })
map({ 'n', 'x' }, '<leader>gs', git.show_at_cursor, { desc = 'Show git history at cursor' })
map('n', '<leader>gh', extra.pickers.git_hunks, { desc = 'Find git hunks' })

-- Buffers

local bufremove = require('mini.bufremove')
bufremove.setup({})
map('n', '<leader>bd', bufremove.delete, { desc = 'Delete buffer' })

-- Key hints

local clue = require('mini.clue')
clue.setup({
  triggers = {
    { mode = { 'n', 'x' }, keys = '<Leader>' },
    { mode = { 'n', 'x' }, keys = 'g' },
    { mode = { 'n', 'x' }, keys = 'z' },
    { mode = 'n', keys = '[' },
    { mode = 'n', keys = ']' },
    { mode = 'n', keys = '<C-w>' },
    { mode = { 'n', 'x' }, keys = "'" },
    { mode = { 'n', 'x' }, keys = '`' },
    { mode = { 'n', 'x' }, keys = '"' },
    { mode = { 'i', 'c' }, keys = '<C-r>' },
    { mode = 'i', keys = '<C-x>' },
  },
  clues = {
    { mode = 'n', keys = '<Leader>b', desc = '+Buffer' },
    { mode = 'n', keys = '<Leader>c', desc = '+Code' },
    { mode = 'n', keys = '<Leader>f', desc = '+Find' },
    { mode = { 'n', 'x' }, keys = '<Leader>g', desc = '+Git' },
    clue.gen_clues.square_brackets(),
    clue.gen_clues.builtin_completion(),
    clue.gen_clues.g(),
    clue.gen_clues.marks(),
    clue.gen_clues.registers(),
    clue.gen_clues.windows(),
    clue.gen_clues.z(),
  },
  window = {
    delay = 300,
    config = { width = 'auto' },
  },
})

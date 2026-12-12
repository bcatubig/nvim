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

    -- Telescope's compiled sorter is built where it was put. Neovim waits for
    -- the build, so that Telescope can load the sorter in the same session.
    local changed = ev.data.kind == 'install' or ev.data.kind == 'update'
    local buildable = changed and vim.fn.executable('make') == 1
    if ev.data.spec.name == 'telescope-fzf-native.nvim' and buildable then
      local build = vim.system({ 'make' }, { cwd = ev.data.path, text = true }):wait()
      if build.code ~= 0 then
        local message = 'Building telescope-fzf-native.nvim failed:\n'
        vim.notify(message .. build.stderr, vim.log.levels.ERROR)
      end
    end
  end,
})

vim.pack.add({
  { src = 'https://github.com/nvim-mini/mini.nvim' },
  { src = 'https://github.com/neovim/nvim-lspconfig' },
  { src = 'https://github.com/mason-org/mason.nvim' },
  { src = 'https://github.com/mason-org/mason-lspconfig.nvim' },
  { src = 'https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim' },
  { src = 'https://github.com/nvim-lualine/lualine.nvim' },
  { src = 'https://github.com/nvim-treesitter/nvim-treesitter' },
  { src = 'https://github.com/olimorris/onedarkpro.nvim' },
  { src = 'https://github.com/stevearc/oil.nvim' },
  -- Telescope and todo-comments need plenary.
  { src = 'https://github.com/nvim-lua/plenary.nvim' },
  { src = 'https://github.com/nvim-telescope/telescope.nvim' },
  { src = 'https://github.com/nvim-telescope/telescope-ui-select.nvim' },
  { src = 'https://github.com/folke/todo-comments.nvim' },
})

-- A compiled sorter for Telescope, which keeps large projects responsive. It
-- is built with `make` (see the handler above), so it is added only where
-- there is one. Elsewhere Telescope sorts with its own sorter.
if vim.fn.executable('make') == 1 then
  vim.pack.add({ { src = 'https://github.com/nvim-telescope/telescope-fzf-native.nvim' } })
end

-- Colorscheme

local theme = 'onedark'
local theme_helpers = require('onedarkpro.helpers')
local palette = theme_helpers.get_preloaded_colors(theme)

-- A color of the theme mixed into its background: a share of 0 is all
-- background, 1 all color.
local function tint(color, share)
  return theme_helpers.blend(palette.bg, palette[color], share)
end

require('onedarkpro').setup({
  styles = { comments = 'italic', virtual_text = 'italic' },
  options = { cursorline = true },
  colors = {
    -- Backgrounds for the parts of a merge conflict: faint for the lines of
    -- a part, stronger for its marker line.
    conflict_current = tint('green', 0.12),
    conflict_current_marker = tint('green', 0.3),
    conflict_incoming = tint('blue', 0.12),
    conflict_incoming_marker = tint('blue', 0.3),
    conflict_ancestor = tint('gray', 0.2),
    conflict_ancestor_marker = tint('gray', 0.45),
  },
  -- '${name}' is a color from the theme's palette.
  highlights = {
    -- Floats sit on the editor background and are outlined by their border.
    NormalFloat = { bg = '${bg}' },
    FloatBorder = { fg = '${gray}', bg = '${bg}' },
    FloatTitle = { fg = '${blue}', bg = '${bg}', bold = true },
    Pmenu = { bg = '${bg}' },
    PmenuSel = { bg = '${selection}' },
    PmenuBorder = { link = 'FloatBorder' },

    -- Picker
    MiniPickPrompt = { fg = '${fg}', bg = '${bg}', bold = true },
    MiniPickPromptPrefix = { fg = '${blue}', bg = '${bg}' },
    MiniPickPromptCaret = { fg = '${blue}', bg = '${bg}' },
    MiniPickMatchCurrent = { bg = '${selection}' },
    MiniPickMatchMarked = { link = 'DiffAdd' },
    MiniPickMatchRanges = { fg = '${yellow}', bold = true },

    -- Telescope: its windows look like the other floats, and the selected
    -- row like the one in the completion menu.
    TelescopeNormal = { link = 'NormalFloat' },
    TelescopeBorder = { link = 'FloatBorder' },
    TelescopeTitle = { link = 'FloatTitle' },
    TelescopeSelection = { link = 'PmenuSel' },
    -- The mark on the selected row is part of that row, as Telescope has it.
    -- The theme colors the mark alone, which leaves a gap in the row.
    TelescopeSelectionCaret = { link = 'TelescopeSelection' },
    TelescopeMatching = { fg = '${yellow}', bold = true },
    TelescopePromptPrefix = { fg = '${blue}' },

    -- Key hints
    MiniClueSeparator = { link = 'FloatBorder' },

    -- Tabline: the current buffer is raised to the editor background.
    MiniTablineFill = { bg = '${bg_statusline}' },
    MiniTablineCurrent = { fg = '${fg}', bg = '${bg}', bold = true },
    MiniTablineVisible = { fg = '${fg}', bg = '${bg_statusline}' },
    MiniTablineHidden = { fg = '${comment}', bg = '${bg_statusline}' },
    MiniTablineModifiedCurrent = { fg = '${yellow}', bg = '${bg}', bold = true },
    MiniTablineModifiedVisible = { fg = '${yellow}', bg = '${bg_statusline}' },
    MiniTablineModifiedHidden = { fg = '${git_change}', bg = '${bg_statusline}' },
    MiniTablineTabpagesection = { fg = '${bg}', bg = '${blue}', bold = true },

    -- Start screen
    MiniStarterHeader = { fg = '${blue}' },
    MiniStarterSection = { fg = '${purple}', bold = true },
    MiniStarterItemBullet = { fg = '${gray}' },
    MiniStarterCurrent = { fg = '${fg}', bold = true },
    MiniStarterFooter = { fg = '${comment}', italic = true },

    -- Git blame: as dim as a comment, with the commit hash picked out.
    GitBlame = { fg = '${comment}', italic = true },
    GitBlameHash = { fg = '${yellow}' },
    GitBlameDate = { fg = '${comment}' },

    -- Merge conflicts: current is green, incoming blue, the ancestor gray.
    GitConflictCurrent = { bg = '${conflict_current}' },
    GitConflictCurrentMarker = { bg = '${conflict_current_marker}' },
    GitConflictIncoming = { bg = '${conflict_incoming}' },
    GitConflictIncomingMarker = { bg = '${conflict_incoming_marker}' },
    GitConflictAncestor = { bg = '${conflict_ancestor}' },
    GitConflictAncestorMarker = { bg = '${conflict_ancestor_marker}' },
    GitConflictLabel = { fg = '${comment}', italic = true },
  },
})
vim.cmd.colorscheme(theme)

-- Tools

-- Mason installs language servers and other tools into Neovim's data
-- directory, the same way on every system, and puts them first on Neovim's
-- PATH. `:Mason` lists them.
require('mason').setup()
-- Turns on every language server Mason has installed, including one that
-- finishes installing while Neovim is running. A server that is only
-- installed on the system is not started.
require('mason-lspconfig').setup()

-- A condition for an entry of the install list that needs another tool to
-- install: the entry is skipped where that tool is not on PATH.
---@param tool string
---@return fun(): boolean
local function when_on_path(tool)
  return function()
    return vim.fn.executable(tool) == 1
  end
end

-- The install list: what Mason keeps installed. A language server goes by its
-- nvim-lspconfig name. Whatever is missing is installed when Neovim starts.
-- Nothing is updated until `:MasonToolsUpdate` is run.
--
-- The system still has to provide:
-- - Node 24 or newer, with npm, for the Ansible language server;
-- - Go, to build gopls;
-- - a C compiler, to build the treesitter parsers;
-- - git, curl, tar, gzip and unzip, to fetch and unpack the plugins, the
--   tools on this list and the parsers.
require('mason-tool-installer').setup({
  ensure_installed = {
    'lua_ls',
    'stylua',
    'terraformls',
    { 'gopls', condition = when_on_path('go') },
    { 'ansiblels', condition = when_on_path('npm') },
    -- Builds the treesitter parsers.
    'tree-sitter-cli',
  },
})

-- Treesitter

local parsers = {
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
  -- For the trial in plugin/template_host.lua: languages that templates
  -- generate and that nothing else here needs.
  'properties',
  'xml',
  'ini',
  -- Jinja takes both: `jinja` reads a template, and gets most of its
  -- highlighting rules from `jinja_inline`.
  'jinja',
  'jinja_inline',
}

-- Parsers are kept in the `site` folder of Neovim's data directory. On a new
-- machine that folder did not exist when Neovim started: installing the
-- plugins created it. Neovim searches only the runtime folders it found when
-- it last read 'runtimepath', so parsers built in that first session would
-- not be used until the next one. Setting the option makes it look again.
local site = vim.fs.joinpath(vim.fn.stdpath('data'), 'site')
if not vim.list_contains(vim.api.nvim_list_runtime_paths(), site) then
  vim.o.runtimepath = vim.o.runtimepath
end

-- Builds the parsers above that are missing, in the background.
local function install_parsers()
  require('nvim-treesitter').install(parsers)
end

-- The parsers are built with the `tree-sitter` from Mason's install list: a
-- copy that the system provides can be too old, as Debian's is. On a new
-- machine Mason is still installing it when Neovim starts. Asking for the
-- parsers then would fetch the source of each one and fail to build it, so
-- they are asked for when the installer has finished.
if require('mason-registry').is_installed('tree-sitter-cli') then
  install_parsers()
else
  vim.api.nvim_create_autocmd('User', {
    group = vim.api.nvim_create_augroup('config.parsers', { clear = true }),
    pattern = 'MasonToolsUpdateCompleted',
    once = true,
    desc = 'Build the treesitter parsers once Mason has installed what builds them',
    callback = install_parsers,
  })
end

-- Editing

require('mini.basics').setup({
  mappings = {
    windows = true,
  },
})
-- Extra textobjects, used after `a` or `i`: B buffer, D diagnostic, I indent,
-- L line, N number.
local gen_ai_spec = require('mini.extra').gen_ai_spec
require('mini.ai').setup({
  custom_textobjects = {
    B = gen_ai_spec.buffer(),
    D = gen_ai_spec.diagnostic(),
    I = gen_ai_spec.indent(),
    L = gen_ai_spec.line(),
    N = gen_ai_spec.number(),
  },
})
-- `gr` is the replace operator here, so this removes Neovim's own `gr*` LSP
-- keys (grn, gra, grr...). Those actions are under <leader>c in keymaps.lua.
require('mini.operators').setup({})
require('mini.surround').setup({})
-- Brackets and quotes are closed on the command line too.
require('mini.pairs').setup({ modes = { command = true } })
require('mini.move').setup({})
require('mini.splitjoin').setup({})
require('mini.bracketed').setup({})

-- Completion

local completion = require('mini.completion')
completion.setup({})
-- Tells every language server what the completion menu supports.
vim.lsp.config('*', { capabilities = completion.get_lsp_capabilities() })

local snippets = require('mini.snippets')
snippets.setup({
  snippets = {
    -- Snippets for every filetype, then the ones for the buffer's language:
    -- snippets/<language>.json or snippets/<language>/*.json.
    snippets.gen_loader.from_file(vim.fn.stdpath('config') .. '/snippets/global.json'),
    snippets.gen_loader.from_lang(),
  },
})
-- Lists matching snippets in the completion menu.
snippets.start_lsp_server()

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
-- An icon before each kind (function, variable...) in the completion menu.
icons.tweak_lsp_kind()
require('mini.notify').setup({
  -- The statusline already shows language server progress.
  lsp_progress = { enable = false },
  -- Opaque, like the other floats.
  window = { winblend = 0 },
})
map('n', '<leader>n', require('mini.notify').show_history, { desc = 'Notification history' })

local trailspace = require('mini.trailspace')
trailspace.setup({})
map('n', '<leader>cw', trailspace.trim, { desc = 'Trim trailing whitespace' })
-- Command line: completion as you type, typo correction, and a preview of the
-- lines a range covers.
require('mini.cmdline').setup({})

local indentscope = require('mini.indentscope')
indentscope.setup({
  symbol = '│',
  draw = { delay = 0, animation = indentscope.gen_animation.none() },
  -- On a line that opens a block (a function header), show the block's scope.
  options = { try_as_border = true },
})

local hipatterns = require('mini.hipatterns')
hipatterns.setup({
  highlighters = {
    hex_color = hipatterns.gen_highlighter.hex_color(),
  },
})

-- Notes: TODO:, FIXME:, HACK:, NOTE: and the like in comments, with no signs
-- in the gutter.
require('todo-comments').setup({ signs = false })

-- A file's notes are looked for when its window is new, scrolls, or the text
-- or its syntax tree changes. A file opened in a window that showed another
-- one does none of those: the tree is already there, built for the folds
-- before todo-comments starts to listen. So it is told to look.
vim.api.nvim_create_autocmd('BufWinEnter', {
  group = vim.api.nvim_create_augroup('config.notes', { clear = true }),
  callback = function()
    -- Its setup waits until startup has finished.
    if require('todo-comments.config').loaded then
      require('todo-comments.highlight').update()
    end
  end,
})

-- Statusline

local sev = vim.diagnostic.severity
-- The gutter icons from options.lua, reused for the diagnostic counts.
local diagnostic_icons = vim.diagnostic.config().signs.text

require('lualine').setup({
  options = {
    component_separators = '',
    -- Rounded section ends, to match the float borders.
    section_separators = { left = '\u{e0b4}', right = '\u{e0b6}' },
  },
  sections = {
    lualine_a = { 'mode' },
    lualine_b = {
      { 'branch', icon = '\u{e725}' }, -- git branch
      {
        'diff',
        -- The counts mini.diff already keeps for the gutter signs.
        source = function()
          local summary = vim.b.minidiff_summary
          return summary
            and { added = summary.add, modified = summary.change, removed = summary.delete }
        end,
      },
    },
    lualine_c = {
      -- Path relative to the working directory; a padlock marks read-only files.
      { 'filename', path = 1, symbols = { modified = '●', readonly = '\u{f023}' } },
    },
    lualine_x = {
      {
        'diagnostics',
        symbols = {
          error = diagnostic_icons[sev.ERROR] .. ' ',
          warn = diagnostic_icons[sev.WARN] .. ' ',
          info = diagnostic_icons[sev.INFO] .. ' ',
          hint = diagnostic_icons[sev.HINT] .. ' ',
        },
      },
      -- The snippet source runs as a language server in every buffer.
      { 'lsp_status', symbols = { done = '' }, ignore_lsp = { 'mini.snippets' } },
      -- Encoding and line endings are shown only when they are unusual.
      {
        'encoding',
        cond = function()
          return vim.bo.fileencoding ~= '' and vim.bo.fileencoding ~= 'utf-8'
        end,
      },
      {
        'fileformat',
        cond = function()
          return vim.bo.fileformat ~= 'unix'
        end,
      },
      'filetype',
    },
    lualine_y = { 'progress' },
    lualine_z = { 'location' },
  },
  extensions = {
    'oil',
    'quickfix',
    -- The start screen and pickers show the mode only.
    {
      filetypes = { 'ministarter', 'minipick', 'TelescopePrompt' },
      sections = { lualine_a = { 'mode' } },
    },
  },
})

-- Tabline

local tabline = require('mini.tabline')
tabline.setup({
  -- A dot marks buffers with unsaved changes.
  format = function(buf_id, label)
    local suffix = vim.bo[buf_id].modified and '● ' or ''
    return tabline.default_format(buf_id, label) .. suffix
  end,
})

-- Start screen

local starter = require('mini.starter')
starter.setup({
  -- Typing enough of an item's name to single it out runs it straight away:
  -- a number for a recent file, the first letter for an action.
  evaluate_single = true,
  header = table.concat({
    '███╗   ██╗███████╗ ██████╗ ██╗   ██╗██╗███╗   ███╗',
    '████╗  ██║██╔════╝██╔═══██╗██║   ██║██║████╗ ████║',
    '██╔██╗ ██║█████╗  ██║   ██║██║   ██║██║██╔████╔██║',
    '██║╚██╗██║██╔══╝  ██║   ██║╚██╗ ██╔╝██║██║╚██╔╝██║',
    '██║ ╚████║███████╗╚██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║',
    '╚═╝  ╚═══╝╚══════╝ ╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝',
  }, '\n'),
  items = {
    -- Recent files under the working directory, each followed by its folder.
    starter.sections.recent_files(5, true, function(path)
      local dir = vim.fn.fnamemodify(path, ':~:.:h')
      return dir == '.' and '' or ('  ' .. dir)
    end),
    { name = 'Find files', action = 'Telescope find_files', section = 'Actions' },
    { name = 'Grep', action = 'Telescope live_grep', section = 'Actions' },
    { name = 'Explorer', action = 'Oil --float', section = 'Actions' },
    { name = 'New file', action = 'enew', section = 'Actions' },
    { name = 'Quit', action = 'qall', section = 'Actions' },
  },
  footer = 'Neovim v' .. tostring(vim.version()),
  content_hooks = {
    starter.gen_hook.adding_bullet('▏ '),
    -- Recent files are picked by number, so a file name never shares its first
    -- letter with an action and blocks that action's single key.
    starter.gen_hook.indexing('all', { 'Actions' }),
    starter.gen_hook.aligning('center', 'center'),
  },
})

-- Find

local pick = require('mini.pick')
pick.setup({
  window = {
    -- Centered on the screen.
    config = function()
      local height = math.floor(0.618 * vim.o.lines)
      local width = math.floor(0.618 * vim.o.columns)
      return {
        anchor = 'NW',
        height = height,
        width = width,
        row = math.floor(0.5 * (vim.o.lines - height)),
        col = math.floor(0.5 * (vim.o.columns - width)),
      }
    end,
    prompt_prefix = '\u{f002} ', -- magnifying glass
  },
})
local extra = require('mini.extra')
extra.setup({})

-- One list for switching files, like the "smart" picker of snacks.nvim: the
-- other open buffers (latest first), then recent files of this project, then
-- every file in it. Each file is listed once.
local function pick_smart()
  if vim.fn.executable('rg') == 0 then
    return pick.builtin.files()
  end

  local cwd = vim.fs.normalize(vim.fn.getcwd()) .. '/'
  local current = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
  local items, seen = {}, {}
  local function add(path)
    path = vim.fs.normalize(path)
    -- The current file is not promoted: it keeps its place among all files.
    if path == current then
      return
    end
    -- Inside the project a path is shown relative to it, as `rg` prints it.
    local item = vim.startswith(path, cwd) and path:sub(#cwd + 1) or vim.fn.fnamemodify(path, ':~')
    if not seen[item] then
      seen[item] = true
      items[#items + 1] = item
    end
  end

  local buffers = vim.fn.getbufinfo({ buflisted = 1 })
  table.sort(buffers, function(a, b)
    return a.lastused > b.lastused
  end)
  for _, buf in ipairs(buffers) do
    if buf.name ~= '' and vim.bo[buf.bufnr].buftype == '' then
      add(buf.name)
    end
  end
  for _, path in ipairs(vim.v.oldfiles) do
    path = vim.fs.normalize(path)
    -- Git's own files (HEAD, COMMIT_EDITMSG) are not worth listing.
    local in_project = vim.startswith(path, cwd) and not path:find('/.git/', 1, true)
    if in_project and vim.fn.filereadable(path) == 1 then
      add(path)
    end
  end

  pick.builtin.cli({
    command = { 'rg', '--files', '--color=never' },
    -- The files of the project follow the buffers and recent files.
    postprocess = function(files)
      for _, file in ipairs(files) do
        if file ~= '' and not seen[file] then
          items[#items + 1] = file
        end
      end
      return items
    end,
  }, {
    source = {
      name = 'Files (smart)',
      show = function(buf_id, shown, query)
        pick.default_show(buf_id, shown, query, { show_icons = true })
      end,
    },
  })
end

map('n', '<leader><leader>', pick_smart, { desc = 'Find files (smart)' })
map('n', '<leader>/', function()
  extra.pickers.buf_lines({ scope = 'current' })
end, { desc = 'Search lines in buffer' })
map('n', '<leader>ff', pick.builtin.files, { desc = 'Find files' })
map('n', '<leader>fg', pick.builtin.grep_live, { desc = 'Live grep' })
map('n', '<leader>fb', pick.builtin.buffers, { desc = 'Find buffers' })
map('n', '<leader>fh', pick.builtin.help, { desc = 'Find help' })
map('n', '<leader>f.', pick.builtin.resume, { desc = 'Resume last picker' })
map('n', '<leader>fr', function()
  extra.pickers.oldfiles({ current_dir = true })
end, { desc = 'Find recent files' })
map('n', '<leader>fw', function()
  pick.builtin.grep({ pattern = vim.fn.expand('<cword>') })
end, { desc = 'Grep word under cursor' })
map('n', '<leader>fk', extra.pickers.keymaps, { desc = 'Find keymaps' })
map('n', '<leader>fd', extra.pickers.diagnostic, { desc = 'Find diagnostics' })
map('n', '<leader>fs', function()
  extra.pickers.lsp({ scope = 'document_symbol' })
end, { desc = 'Find symbols in buffer' })
map('n', '<leader>fS', function()
  -- The language server searches as you type.
  extra.pickers.lsp({ scope = 'workspace_symbol_live' })
end, { desc = 'Find symbols in workspace' })
map('n', '<leader>fR', function()
  extra.pickers.lsp({ scope = 'references' })
end, { desc = 'Find references' })

-- Search

-- A menu that asks to choose one thing, such as the code actions, opens as a
-- small Telescope dropdown. Setting up mini.pick claims these menus too, so
-- this comes after it.
require('telescope').setup({
  extensions = { ['ui-select'] = { require('telescope.themes').get_dropdown() } },
})
require('telescope').load_extension('ui-select')

-- Telescope lists: results on the left, a preview on the right, the prompt at
-- the bottom.
local telescope = require('telescope.builtin')
map('n', '<leader>sf', telescope.find_files, { desc = 'Search files' })
map('n', '<leader>sg', telescope.live_grep, { desc = 'Search by grep' })
map('n', '<leader>st', '<Cmd>TodoTelescope<CR>', { desc = 'Search notes' })

-- The lists are sorted by the compiled sorter where it was added and built.
-- Where it was not, loading it fails, and Telescope keeps its own sorter.
pcall(require('telescope').load_extension, 'fzf')

-- Files

local misc = require('mini.misc')
misc.setup({})
-- Reopening a file puts the cursor back where it was.
misc.setup_restore_cursor()
-- The working directory follows the git repository of the current file.
misc.setup_auto_root({ '.git' })

local oil = require('oil')
oil.setup({
  view_options = { show_hidden = true },
  float = { max_width = 0.7, max_height = 0.7 },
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

-- Buffers

local bufremove = require('mini.bufremove')
bufremove.setup({})
map('n', '<leader>bd', bufremove.delete, { desc = 'Delete buffer' })
map('n', '<leader>bD', function()
  bufremove.delete(0, true)
end, { desc = 'Delete buffer, discarding changes' })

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
    { mode = 'n', keys = '\\' }, -- option toggles from mini.basics
    { mode = { 'n', 'x' }, keys = 's' }, -- mini.surround
  },
  clues = {
    { mode = 'n', keys = '<Leader>b', desc = '+Buffer' },
    { mode = { 'n', 'x' }, keys = '<Leader>c', desc = '+Code' },
    { mode = 'n', keys = '<Leader>f', desc = '+Find' },
    { mode = { 'n', 'x' }, keys = '<Leader>g', desc = '+Git' },
    { mode = 'n', keys = '<Leader>s', desc = '+Search' },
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

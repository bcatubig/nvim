local map = vim.keymap.set

-- The address of a plugin on GitHub, from its `owner/name`.
---@param repo string
---@return string
local function gh(repo)
  return 'https://github.com/' .. repo
end

-- ============================================================
-- Build hooks
-- ============================================================
do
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
end

-- ============================================================
-- Libraries
-- ============================================================
do
  -- Used by more than one section below: mini.nvim by most of them,
  -- plenary by Telescope and todo-comments.
  vim.pack.add({
    gh('nvim-mini/mini.nvim'),
    gh('nvim-lua/plenary.nvim'),
  })
end

-- ============================================================
-- Colorscheme
-- ============================================================
do
  vim.pack.add({ gh('olimorris/onedarkpro.nvim') })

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

      -- Git blame: as dim as a comment.
      GitBlame = { fg = '${comment}', italic = true },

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
end

-- ============================================================
-- Tools
-- ============================================================
do
  vim.pack.add({
    gh('neovim/nvim-lspconfig'),
    gh('b0o/SchemaStore.nvim'),
    gh('mason-org/mason.nvim'),
    gh('mason-org/mason-lspconfig.nvim'),
    gh('WhoIsSethDaniel/mason-tool-installer.nvim'),
  })

  -- Mason installs language servers and other tools into Neovim's data
  -- directory, the same way on every system, and puts them first on Neovim's
  -- PATH. `:Mason` lists them.
  require('mason').setup()
  -- Enable Mason servers as they finish installing. Older installations may
  -- still have ts_ls or the tsgo preview. Only TypeScript 7's tsc should attach.
  require('mason-lspconfig').setup({
    automatic_enable = { exclude = { 'ts_ls', 'tsgo', 'tflint' } },
  })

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
  -- - Node 24 or newer, with npm, for Ansible, YAML, web development and Prettier;
  -- - Go, to build gopls;
  -- - a C compiler, to build the treesitter parsers;
  -- - `python3`, with its virtual environment module, for ty and yamllint;
  -- - git, curl, tar, gzip and unzip, to fetch and unpack the plugins, the
  --   tools on this list and the parsers.
  require('mason-tool-installer').setup({
    ensure_installed = {
      'lua_ls',
      'stylua',
      'terraformls',
      -- TFLint runs once per module from config.terraform, never as an LSP.
      'tflint',
      'ruff',
      'clangd',
      { 'gopls', condition = when_on_path('go') },
      { 'ansiblels', condition = when_on_path('npm') },
      { 'yamlls', condition = when_on_path('npm') },
      -- GitHub's own server for workflows and actions: after/lsp/gh_actions_ls.lua.
      { 'gh_actions_ls', condition = when_on_path('npm') },
      { 'html', condition = when_on_path('npm') },
      { 'cssls', condition = when_on_path('npm') },
      -- Offers Emmet expansions in the completion menu, as VS Code does.
      { 'emmet_language_server', condition = when_on_path('npm') },
      { 'tsc', condition = when_on_path('npm') },
      { 'tailwindcss', condition = when_on_path('npm') },
      { 'eslint', condition = when_on_path('npm') },
      -- Two Mason packages map to stylelint_lsp. Only this one provides
      -- the executable used by nvim-lspconfig.
      { 'stylelint-language-server', condition = when_on_path('npm') },
      { 'ty', condition = when_on_path('python3') },
      { 'yamllint', condition = when_on_path('python3') },
      -- Checks the workflows of a repository when one of them or an action
      -- is saved, and their scripts with ShellCheck: lua/config/actionlint.lua.
      'actionlint',
      'shellcheck',
      -- Builds the treesitter parsers.
      'tree-sitter-cli',
      -- Formatters: see "Formatting" below.
      'clang-format',
      'shfmt',
      'taplo',
      { 'prettier', condition = when_on_path('npm') },
    },
  })
end

-- ============================================================
-- Formatting
-- ============================================================
do
  vim.pack.add({ gh('stevearc/conform.nvim') })

  -- conform formats a buffer when it is saved and on <leader>cf, which is
  -- mapped in keymaps.lua. A filetype that is listed here is formatted by the
  -- program named for it. Any other filetype is formatted by its language
  -- server, where it has one that formats: Lua, Python and Go have.
  --
  -- Mason installs clang-format, prettier, shfmt and taplo. A project with
  -- its own prettier in node_modules gets that one. `terraform` is the system's, so
  -- that a file is formatted by the version its project is run with. Where a
  -- program is missing, conform says so once and the file is saved as it is.
  require('conform').setup({
    formatters_by_ft = {
      -- A missing formatter must not let clangd reformat with its own defaults.
      c = { 'clang-format', lsp_format = 'never' },
      cpp = { 'clang-format', lsp_format = 'never' },
      -- Ansible files too: their filetype is `yaml.ansible`.
      yaml = { 'prettier', lsp_format = 'never' },
      markdown = { 'prettier' },
      json = { 'prettier' },
      jsonc = { 'prettier' },
      html = { 'prettier' },
      css = { 'prettier' },
      scss = { 'prettier' },
      less = { 'prettier' },
      javascript = { 'prettier' },
      javascriptreact = { 'prettier' },
      typescript = { 'prettier' },
      typescriptreact = { 'prettier' },
      sh = { 'shfmt' },
      bash = { 'shfmt' },
      toml = { 'taplo' },
      terraform = { 'terraform_fmt' },
      ['terraform-vars'] = { 'terraform_fmt' },
      hcl = function(buf)
        local path = vim.api.nvim_buf_get_name(buf)
        local kind = require('config.terraform.project').kind(path)
        if
          kind == 'test'
          or kind == 'mock'
          or kind == 'backend'
          or path:match('%.pkr%.hcl$')
          or path:match('%.pkrvars%.hcl$')
        then
          return { 'terraform_fmt' }
        end
        return {}
      end,
    },
    formatters = {
      ['clang-format'] = {
        prepend_args = function(_, ctx)
          -- Let clang-format resolve project styles, including inherited ones.
          if vim.bo[ctx.buf].filetype == 'cpp' then
            return { '--fallback-style=none' }
          end
          if vim.fs.root(ctx.filename, { '.clang-format', '_clang-format' }) then
            return {}
          end
          local style = vim.fs.joinpath(vim.fn.stdpath('config'), 'lua/config/c/clang-format.yaml')
          return { '--style=file:' .. style }
        end,
      },
      terraform_fmt = {
        cwd = function(_, ctx)
          local project = require('config.terraform.project')
          if project.kind(ctx.filename) then
            return project.root(ctx.filename)
          end
        end,
      },
      -- No filetype above names this one: <leader>cf runs it in an Ansible
      -- buffer (after/ftplugin/ansible.lua). conform's own definition has the
      -- linter work on a copy of the buffer beside the file and takes the
      -- exit statuses it ends with after a fix; this changes the rest.
      ['ansible-lint'] = {
        -- The linter that the language server has run: the one of the
        -- project's virtual environment where that has one, otherwise the
        -- one on PATH (after/lsp/ansiblels.lua).
        command = function(_, ctx)
          local ansible = require('config.ansible')
          local bin = ansible.venv_bin(vim.fs.root(ctx.buf, ansible.root_markers))
          return ansible.program_path(bin, 'ansible-lint') or 'ansible-lint'
        end,
        -- The linter never fetches collections or schemas from the network.
        -- It takes the copy for a file of the copy's name, which the
        -- project's ignore file does not list, so it is told to skip the
        -- rules that file exempts the buffer's file from.
        args = function(self, ctx)
          local args = { '--fix', '--offline' }
          local file = vim.api.nvim_buf_get_name(ctx.buf)
          local skip = require('config.ansible').ignored_rules(self.cwd(self, ctx), file)
          if #skip > 0 then
            table.insert(args, '--skip-list=' .. table.concat(skip, ','))
          end
          table.insert(args, '$FILENAME')
          return args
        end,
        -- Where the language server has the file linted: in its project, and
        -- a file in no project in its own folder.
        cwd = function(_, ctx)
          return vim.fs.root(ctx.buf, require('config.ansible').root_markers) or ctx.dirname
        end,
      },
      prettier = {
        -- Prettier cannot infer a parser from this extensionless YAML file.
        -- Keep --stdin-filepath so project overrides still apply.
        prepend_args = function(_, ctx)
          return vim.fs.basename(ctx.filename) == '.ansible-lint' and { '--parser', 'yaml' } or {}
        end,
      },
    },
    default_format_opts = { lsp_format = 'fallback', timeout_ms = 2000 },
    -- Saving formats, unless `\f` has turned that off: see keymaps.lua.
    format_on_save = function(buf)
      if
        not vim.g.disable_autoformat
        and not vim.b[buf].disable_autoformat
        and not require('config.terraform.project').downloaded(buf)
      then
        return {}
      end
    end,
  })
end

-- ============================================================
-- Treesitter
-- ============================================================
do
  vim.pack.add({ gh('nvim-treesitter/nvim-treesitter') })

  local parsers = {
    'bash',
    'cpp', -- Neovim already ships C.
    'make',
    'cmake',
    'python',
    'toml',
    'terraform',
    'hcl',
    'json',
    'html',
    'css',
    'scss',
    'javascript',
    'typescript',
    'tsx',
    'jsdoc',
    'yaml',
    'go',
    'gomod',
    'gosum',
    'gowork',
    -- Go templates: see "Filetypes" in options.lua.
    'gotmpl',
    -- For lua/config/template_host.lua: languages that templates generate and
    -- that nothing else here needs.
    'properties',
    'xml',
    'ini',
    -- Jinja takes both: `jinja` reads a template, and gets most of its
    -- highlighting rules from `jinja_inline`.
    'jinja',
    'jinja_inline',
    -- The expressions of GitHub Actions: see below.
    'ghactions',
    'gh_actions_expressions',
  }

  -- nvim-treesitter does not know the two parsers for the expressions in a
  -- workflow or an action, so it is told where they are, each time it reads
  -- its list. queries/yaml/injections.scm says where each is used. Both were
  -- tested at these revisions with Neovim 0.13.0, and both are built for
  -- ABI 15. Their highlighting rules come with them.
  --
  -- `ghactions` reads what is written between "${{" and "}}". The revision
  -- has the parser and the rules of its release v0.2.5. It reads a condition
  -- that is written without "${{ }}" as plain text, which is why there is a
  -- second parser.
  --
  -- `gh_actions_expressions` reads such a condition: `if: success()`. The
  -- revision is its release v0.5.1. It does not read a name of one letter
  -- (`steps.x`), a property after a call (`fromJSON(…).include`), an index
  -- that is worked out (`matrix[github.job]`) or a negative number, and
  -- leaves those parts of a condition without a highlight. Inside "${{ }}"
  -- it fails on more than that, so it is used for nothing else.
  vim.api.nvim_create_autocmd('User', {
    group = vim.api.nvim_create_augroup('config.expression_parsers', { clear = true }),
    pattern = 'TSUpdate',
    desc = 'Tell nvim-treesitter where the parsers for GitHub Actions expressions are',
    callback = function()
      local known = require('nvim-treesitter.parsers')
      known.ghactions = {
        install_info = {
          url = gh('rmuir/tree-sitter-ghactions'),
          revision = '7a9cf6e0b4276fda6b28ee5c0261fad2bc25e5c8',
          queries = 'queries',
        },
      }
      known.gh_actions_expressions = {
        install_info = {
          url = gh('Hdoc1509/tree-sitter-gh-actions-expressions'),
          revision = '823a5876dcf3a1f5aa8cf9df2ac69eea6e8d7068',
          queries = 'queries',
        },
      }
    end,
  })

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
end

-- ============================================================
-- Editing
-- ============================================================
do
  require('mini.basics').setup({
    mappings = {
      windows = true,
      move_with_alt = true,
      -- * and # mark the word in place. n and N reveal matches inside folds.
      search = true,
    },
  })
  -- Extra textobjects, used after `a` or `i`: B buffer, D diagnostic, I indent,
  -- L line, N number.
  local extra = require('mini.extra')
  extra.setup({})
  local gen_ai_spec = extra.gen_ai_spec
  require('mini.ai').setup({
    custom_textobjects = {
      B = gen_ai_spec.buffer(),
      D = gen_ai_spec.diagnostic(),
      I = gen_ai_spec.indent(),
      L = gen_ai_spec.line(),
      N = gen_ai_spec.number(),
    },
  })
  -- Leave ga available to inspect the character under the cursor.
  require('mini.align').setup({
    mappings = { start = '<leader>a', start_with_preview = '<leader>A' },
  })
  -- `gr` is the replace operator here, so this removes Neovim's own `gr*` LSP
  -- keys (grn, gra, grr...). Those actions are under <leader>c in keymaps.lua.
  require('mini.operators').setup({})
  require('mini.surround').setup({ respect_selection_type = true, n_lines = 100 })
  -- Brackets and quotes are closed on the command line too.
  require('mini.pairs').setup({ modes = { command = true } })
  vim.pack.add({ gh('windwp/nvim-ts-autotag') })
  local tags = { enable_close = true, enable_rename = true, enable_close_on_slash = true }
  require('nvim-ts-autotag').setup({
    opts = { enable_close = false, enable_rename = false },
    per_filetype = { html = tags, javascriptreact = tags, typescriptreact = tags },
  })
  require('mini.move').setup({})
  require('mini.splitjoin').setup({})
  require('mini.bracketed').setup({})
end

-- ============================================================
-- Completion
-- ============================================================
do
  local completion = require('mini.completion')
  completion.setup({
    lsp_completion = {
      -- Snippets are listed below everything else that matches, so that
      -- properties, methods and the like come first. The order holds only
      -- while 'completeopt' has no `fuzzy`: see config.options.
      process_items = function(items, base)
        return completion.default_process_items(items, base, { kind_priority = { Snippet = 99 } })
      end,
    },
  })
  -- Tells every language server what the completion menu supports.
  vim.lsp.config('*', { capabilities = completion.get_lsp_capabilities() })

  -- Read the collection by its language manifest. Keeping it off the runtime
  -- path prevents the local snippet loader from also loading it by filename.
  vim.pack.add({ gh('rafamadriz/friendly-snippets') }, { load = require('config.snippets').setup })

  local map_multistep = require('mini.keymap').map_multistep
  map_multistep('i', '<Tab>', { 'minisnippets_next', 'pmenu_next' })
  map_multistep('i', '<S-Tab>', { 'minisnippets_prev', 'pmenu_prev' })
  map_multistep('i', '<CR>', { 'pmenu_accept', 'minipairs_cr' })
  map_multistep('i', '<BS>', { 'minipairs_bs' })
end

-- ============================================================
-- UI
-- ============================================================
do
  vim.pack.add({
    gh('folke/todo-comments.nvim'),
    gh('j-hui/fidget.nvim'),
    gh('lukas-reineke/indent-blankline.nvim'),
  })

  local icons = require('mini.icons')
  icons.setup({})
  -- lualine and Telescope look up their icons through nvim-web-devicons.
  icons.mock_nvim_web_devicons()
  -- An icon before each kind (function, variable...) in the completion menu.
  icons.tweak_lsp_kind()
  require('mini.cursorword').setup({ delay = 150 })
  -- Floating prompts for vim.ui.input(), including rename.
  require('mini.input').setup({})
  require('mini.notify').setup({
    -- fidget shows language server progress: see below.
    lsp_progress = { enable = false },
    -- Opaque, like the other floats.
    window = { winblend = 0 },
  })
  map('n', '<leader>n', require('mini.notify').show_history, { desc = 'Notification history' })

  -- What the language servers are busy with is listed at the bottom right, in
  -- dim text with no box around it. It is kept quiet: no new task is listed
  -- while you type, nor one that had ended before it could be listed, and no
  -- more than three of a server at a time.
  require('fidget').setup({
    progress = {
      suppress_on_insert = true,
      ignore_done_already = true,
      display = { render_limit = 3 },
    },
  })

  local trailspace = require('mini.trailspace')
  trailspace.setup({})
  map('n', '<leader>cw', trailspace.trim, { desc = 'Trim trailing whitespace' })
  -- Command line: completion as you type, typo correction, and a preview of the
  -- lines a range covers.
  require('mini.cmdline').setup({})

  -- A thin line down each level of indent. The line of the block that the
  -- cursor is in stands out.
  require('ibl').setup({})

  local hipatterns = require('mini.hipatterns')
  hipatterns.setup({
    highlighters = {
      hex_color = hipatterns.gen_highlighter.hex_color({
        -- HTML and stylesheet servers draw their own inline swatches.
        filter = function(buf)
          return not vim.list_contains({ 'html', 'css', 'scss', 'less' }, vim.bo[buf].filetype)
        end,
      }),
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
    desc = 'Look for the notes of a file when a window shows it',
    callback = function()
      -- Its setup waits until startup has finished.
      if require('todo-comments.config').loaded then
        require('todo-comments.highlight').update()
      end
    end,
  })
end

-- ============================================================
-- Statusline
-- ============================================================
do
  vim.pack.add({ gh('nvim-lualine/lualine.nvim') })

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
        -- The names of the buffer's language servers, with no mark for one
        -- that is busy: fidget shows that. The snippet source is left out: it
        -- runs as a language server in every buffer.
        {
          'lsp_status',
          symbols = { spinner = { '' }, done = '' },
          ignore_lsp = { 'mini.snippets' },
        },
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
        -- Shown only while `\f` has turned formatting on save off.
        {
          function()
            return 'noautoformat'
          end,
          cond = function()
            return vim.g.disable_autoformat == true
          end,
        },
        'filetype',
      },
      lualine_y = { 'progress' },
      lualine_z = { 'location' },
    },
    extensions = {
      'oil',
      'nvim-tree',
      'quickfix',
      -- The start screen and the prompt of a Telescope list show the mode only.
      {
        filetypes = { 'ministarter', 'TelescopePrompt' },
        sections = { lualine_a = { 'mode' } },
      },
    },
  })
end

-- ============================================================
-- Tabline
-- ============================================================
do
  local tabline = require('mini.tabline')
  tabline.setup({
    -- A dot marks buffers with unsaved changes.
    format = function(buf_id, label)
      local suffix = vim.bo[buf_id].modified and '● ' or ''
      return tabline.default_format(buf_id, label) .. suffix
    end,
  })
end

-- ============================================================
-- Sessions and start screen
-- ============================================================
do
  -- Keep snapshots in Neovim's state directory. Only save and restore on
  -- request, and never pick up a Session.vim supplied by a checkout.
  local sessions = require('mini.sessions')
  sessions.setup({
    directory = vim.fn.stdpath('state') .. '/sessions',
    file = '',
    autowrite = false,
  })
  local function project_session()
    -- Distinguish checkouts with the same folder name in the session list.
    local cwd = vim.fn.getcwd()
    return vim.fs.basename(cwd) .. '-' .. vim.fn.sha256(cwd):sub(1, 8) .. '.vim'
  end
  map('n', '<leader>Sw', function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.b[vim.api.nvim_win_get_buf(win)].terraform_private then
        return vim.notify('Close Terraform secrets before saving a session', vim.log.levels.WARN)
      end
    end
    sessions.write(project_session())
  end, { desc = 'Save project session' })
  map('n', '<leader>Sr', function()
    local name = project_session()
    if vim.fn.filereadable(sessions.config.directory .. '/' .. name) == 0 then
      return vim.notify('No saved session for this project. Save one with <leader>Sw.')
    end
    sessions.read(name)
  end, { desc = 'Restore project session' })
  map('n', '<leader>Ss', sessions.select, { desc = 'Select session' })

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
      { name = 'Restore session', action = sessions.select, section = 'Actions' },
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
end

-- ============================================================
-- Search
-- ============================================================
do
  vim.pack.add({
    gh('nvim-telescope/telescope.nvim'),
    gh('nvim-telescope/telescope-ui-select.nvim'),
  })

  -- A compiled sorter for Telescope, which keeps large projects responsive. It
  -- is built with `make` (see Build hooks), so it is added only where there is
  -- one. Elsewhere Telescope sorts with its own sorter.
  if vim.fn.executable('make') == 1 then
    vim.pack.add({ gh('nvim-telescope/telescope-fzf-native.nvim') })
  end

  -- A menu that asks to choose one thing, such as the code actions, opens as a
  -- small Telescope dropdown.
  --
  -- The file list and the greps take in hidden files, such as those of
  -- `.github`. What git keeps for itself in `.git` is left out of every list,
  -- and so is what `.gitignore` names, as before.
  require('telescope').setup({
    defaults = { file_ignore_patterns = { '^%.git/', '/%.git/' } },
    pickers = {
      find_files = { hidden = true },
      live_grep = { hidden = true },
      grep_string = { hidden = true },
    },
    extensions = { ['ui-select'] = { require('telescope.themes').get_dropdown() } },
  })
  require('telescope').load_extension('ui-select')

  -- Telescope lists: results on the left, a preview on the right, the prompt at
  -- the bottom.
  local builtin = require('telescope.builtin')
  map('n', '<leader>sf', builtin.find_files, { desc = 'Search files' })
  map('n', '<leader>sg', builtin.live_grep, { desc = 'Search by grep' })
  map('n', '<leader><leader>', builtin.buffers, { desc = 'Search open buffers' })
  map('n', '<leader>/', function()
    -- A small list under its prompt, with no preview, that the file shows through.
    local dropdown = require('telescope.themes').get_dropdown({ winblend = 10, previewer = false })
    builtin.current_buffer_fuzzy_find(dropdown)
  end, { desc = 'Search lines in buffer' })
  map({ 'n', 'x' }, '<leader>sw', builtin.grep_string, { desc = 'Search word or selection' })
  map('n', '<leader>sh', builtin.help_tags, { desc = 'Search help' })
  map('n', '<leader>sk', builtin.keymaps, { desc = 'Search keymaps' })
  local snippets = require('config.snippets')
  map('n', '<leader>si', snippets.pick, { desc = 'Search snippets' })
  map('i', '<C-g>s', snippets.pick, { desc = 'Search snippets' })
  map('n', '<leader>sc', builtin.commands, { desc = 'Search commands' })
  map('n', '<leader>sd', builtin.diagnostics, { desc = 'Search diagnostics' })
  map('n', '<leader>sr', builtin.resume, { desc = 'Resume last search' })
  map('n', '<leader>s.', builtin.oldfiles, { desc = 'Search recent files' })
  -- Like the session list, this uses Telescope through vim.ui.select().
  -- Rank files in this project by both frequency and recency of visits.
  local visits = require('mini.visits')
  visits.setup({ store = { path = vim.fn.stdpath('state') .. '/mini-visits-index' } })
  map('n', '<leader>sv', visits.select_path, { desc = 'Search visited files in project' })
  map('n', '<leader>ss', builtin.builtin, { desc = 'Search Telescope lists' })
  map('n', '<leader>s/', function()
    builtin.live_grep({ grep_open_files = true, prompt_title = 'Live Grep in Open Files' })
  end, { desc = 'Search by grep in open files' })
  map('n', '<leader>sn', function()
    builtin.find_files({ cwd = vim.fn.stdpath('config'), follow = true })
  end, { desc = 'Search Neovim config files' })
  map('n', '<leader>st', '<Cmd>TodoTelescope<CR>', { desc = 'Search notes' })

  -- The lists are sorted by the compiled sorter where it was added and built.
  -- Where it was not, loading it fails, and Telescope keeps its own sorter.
  pcall(require('telescope').load_extension, 'fzf')
end

-- ============================================================
-- Files
-- ============================================================
do
  vim.pack.add({ gh('stevearc/oil.nvim') })

  local misc = require('mini.misc')
  misc.setup({})
  -- Reopening a file puts the cursor back where it was.
  misc.setup_restore_cursor()
  -- The working directory follows the git repository of the current file.
  misc.setup_auto_root({ '.git' })
  map('n', '<leader>bz', misc.zoom, { desc = 'Toggle buffer zoom' })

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

  -- A tree of the project in a window at the left, for an overview that stays
  -- open beside the files. Hidden files are listed and what `.gitignore`
  -- names is not, as in the Telescope file list.
  vim.pack.add({ gh('nvim-tree/nvim-tree.lua') })
  require('nvim-tree').setup({
    -- A directory that is opened as a buffer stays with oil.
    hijack_netrw = false,
    hijack_directories = { enable = false },
    -- The tree is of the working directory, which follows the git repository
    -- of the current file (see above), and it has that file selected.
    sync_root_with_cwd = true,
    update_focused_file = { enable = true },
    -- What git keeps for itself is left out.
    filters = { custom = { '^\\.git$' } },
  })
  map('n', '<leader>e', '<Cmd>NvimTreeToggle<CR>', { desc = 'Toggle file tree' })
end

-- ============================================================
-- Buffers
-- ============================================================
do
  local bufremove = require('mini.bufremove')
  bufremove.setup({})
  map('n', '<leader>bd', bufremove.delete, { desc = 'Delete buffer' })
  map('n', '<leader>bD', function()
    bufremove.delete(0, true)
  end, { desc = 'Delete buffer, discarding changes' })
end

-- ============================================================
-- Key hints
-- ============================================================
do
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
      { mode = { 'n', 'x' }, keys = '<Leader>g', desc = '+Git' },
      { mode = 'n', keys = '<Leader>gc', desc = '+Conflict' },
      { mode = { 'n', 'x' }, keys = '<Leader>s', desc = '+Search' },
      { mode = 'n', keys = '<Leader>S', desc = '+Session' },
      clue.gen_clues.square_brackets(),
      clue.gen_clues.builtin_completion(),
      clue.gen_clues.g(),
      clue.gen_clues.marks(),
      clue.gen_clues.registers(),
      clue.gen_clues.windows({ submode_resize = true }),
      clue.gen_clues.z(),
    },
    window = {
      delay = 300,
      config = { width = 'auto' },
    },
  })
end

-- Options
local o = vim.opt

o.foldlevelstart = 99
o.swapfile = false

-- Indent is 2 spaces everywhere. A built-in filetype plugin that sets its own
-- (Python, Go) and a project's editorconfig override this.
o.shiftwidth = 2
o.expandtab = true

-- The diagnostic message for the cursor's line appears this many milliseconds
-- after the cursor stops. Neovim's default is four seconds.
o.updatetime = 250

-- No Python provider: nothing here uses `:python3` or a Python remote plugin.
-- Left on, the first Python file waits while Neovim looks for an interpreter
-- that has `pynvim`.
vim.g.loaded_python3_provider = 0

-- Two sign slots, so a git sign and a diagnostic icon can share a line.
-- Set here, before mini.basics loads: it only sets options not already set.
o.signcolumn = 'yes:2'

-- Appearance

-- One border style for every floating window and for the completion menu.
-- Plugins that open floats (key hints, oil, LSP hover) follow it. Telescope
-- draws a border of its own, which is rounded too.
o.winborder = 'rounded'
o.pumborder = 'rounded'
o.pumheight = 12
-- The menu is no wider than this, so the documentation of the chosen entry has
-- room beside it. A language server that lists a long type for every entry (ty
-- does) otherwise stretches the menu to the edge of the screen, which leaves
-- the documentation a sliver. A longer row is cut short and ends in `>`.
o.pummaxwidth = 50
-- A row of the menu reads as one does in VS Code: the kind, which is shown as
-- an icon alone (see config.plugins), then the name, then the detail.
o.completeitemalign = 'kind,abbr,menu'
-- The completion menu lists what starts with the typed text and keeps the
-- order mini.completion gives it, snippets last. With `fuzzy` here, Neovim
-- sorts the menu again by its own score, which puts short snippet names first.
-- Set here, before mini.completion loads: it only sets this if it is unset.
o.completeopt = 'menuone,noselect'

-- One statusline for the whole screen. Splits are divided by a thin line.
o.laststatus = 3

-- A closed fold shows its first line, highlighted as code, with no filler.
o.foldtext = ''
o.fillchars = { eob = ' ', fold = ' ', diff = '╱' }

-- Diagnostics. The icons are Nerd Font glyphs.
local sev = vim.diagnostic.severity
local icons = {
  [sev.ERROR] = '\u{f057}', -- circle with a cross
  [sev.WARN] = '\u{f071}', -- warning triangle
  [sev.INFO] = '\u{f05a}', -- info circle
  [sev.HINT] = '\u{f0eb}', -- lightbulb
}
local icon_hl = {
  [sev.ERROR] = 'DiagnosticError',
  [sev.WARN] = 'DiagnosticWarn',
  [sev.INFO] = 'DiagnosticInfo',
  [sev.HINT] = 'DiagnosticHint',
}

vim.diagnostic.config({
  severity_sort = true, -- the worst severity wins when a line has several
  signs = { text = icons },
  -- The message is shown at the end of the line, only for the cursor's line.
  virtual_text = { current_line = true, prefix = '●', spacing = 2, source = 'if_many' },
  -- The float (<C-w>d) lists each diagnostic behind its severity icon.
  float = {
    header = '',
    source = 'if_many',
    prefix = function(diagnostic)
      return icons[diagnostic.severity] .. ' ', icon_hl[diagnostic.severity]
    end,
  },
})

-- Filetypes

-- Terraform. Neovim reads a `.tf` file to tell Terraform from TinyFugue, and
-- takes an empty one, or one of `//` comments only, for TinyFugue. This makes
-- every `.tf` file Terraform (`:help filetype-overrule`).
vim.g.filetype_tf = 'terraform'

-- Go templates. Neovim knows none of these endings as one: it takes `.tmpl`
-- for a template of no particular kind, which gets no highlighting.
vim.filetype.add({
  extension = { tmpl = 'gotmpl', gotmpl = 'gotmpl', gohtml = 'gotmpl' },
})

-- Ansible. A YAML file is Ansible when a directory above it holds ansible.cfg.
-- Its filetype is then `yaml.ansible`, which Neovim treats as YAML and which
-- the Ansible language server attaches to. Ansible's templates are Jinja
-- files, and Neovim knows only the `.jinja` ending as one.
vim.filetype.add({
  pattern = {
    ['.*%.ya?ml'] = function(path)
      return vim.fs.root(path, 'ansible.cfg') and 'yaml.ansible' or nil
    end,
  },
  extension = { j2 = 'jinja', jinja2 = 'jinja' },
})

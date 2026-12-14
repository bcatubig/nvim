-- Options
local o = vim.opt

o.foldlevelstart = 99
o.swapfile = false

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
-- The completion menu matches fuzzily: `fbr` finds `foo_bar`.
-- Set here, before mini.completion loads: it only sets this if it is unset.
o.completeopt = 'menuone,noselect,fuzzy'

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

-- Go templates. Neovim knows none of these endings as one: it takes `.tmpl`
-- for a template of no particular kind, which gets no highlighting. gopls is
-- told of the same endings in lsp/gopls.lua.
vim.filetype.add({
  extension = { tmpl = 'gotmpl', gotmpl = 'gotmpl', gohtml = 'gotmpl' },
})

-- Neovim 0.13 defaults ambiguous headers to C. Older releases default to
-- C++, so handle plain headers there without forcing all .h files to C.
vim.filetype.add({
  pattern = {
    ['.*%.h'] = function(_, buf)
      for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, 200, false)) do
        if
          line:match('^%s*namespace%f[^%w_]')
          or line:match('^%s*inline%s+namespace%f[^%w_]')
          or line:match('^%s*enum%s+class%f[^%w_]')
          or line:match('^%s*enum%s+struct%f[^%w_]')
          or line:match('^%s*class%f[^%w_]')
          or line:match('^%s*template%f[^%w_]')
          or line:match('^%s*using%f[^%w_]')
        then
          return 'cpp'
        end
        if line:match('^%s*@[%a]+') then
          return -- Leave Objective-C declarations to the native detector.
        end
      end
      if vim.fn.has('nvim-0.13') == 0 then
        return 'c'
      end
    end,
  },
})

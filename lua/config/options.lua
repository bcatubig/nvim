-- Options
local o = vim.opt

o.foldlevelstart = 99
o.swapfile = false

-- Two sign slots, so a git sign and a diagnostic icon can share a line.
-- Set here, before mini.basics loads: it only sets options not already set.
o.signcolumn = 'yes:2'

-- Diagnostic signs in the gutter. The icons are Nerd Font glyphs.
local sev = vim.diagnostic.severity
vim.diagnostic.config({
  severity_sort = true, -- the worst severity wins when a line has several
  signs = {
    text = {
      [sev.ERROR] = '\u{f057}', -- circle with a cross
      [sev.WARN] = '\u{f071}', -- warning triangle
      [sev.INFO] = '\u{f05a}', -- info circle
      [sev.HINT] = '\u{f0eb}', -- lightbulb
    },
  },
})

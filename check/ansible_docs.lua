local t = ...

local ansible = require('config.ansible')

-- Documentation as the Ansible language server writes it, each piece with the
-- Markdown it is shown as. The first ones are taken from what the server
-- sends for ansible.builtin.copy and ansible.builtin.get_url.
local pieces = {
  {
    [[As of Ansible 1\.8\, the mode may be specified as a symbolic mode \(for example\, ]]
      .. [[<code>u\+rwx</code> or <code>u\=rw\,g\=r\,o\=r</code>\)\.]],
    'As of Ansible 1.8, the mode may be specified as a symbolic mode (for example, '
      .. '`u+rwx` or `u=rw,g=r,o=r`).',
  },
  {
    [[If <code><strong>mode</strong></code> is not specified and the destination file ]]
      .. [[<b>does not</b> exist\, see also <code><strong>directory\_mode</strong></code>\.]],
    'If **`mode`** is not specified and the destination file '
      .. '**does not** exist, see also **`directory_mode`**.',
  },
  {
    [[For Windows targets\, use the ansible\.windows\.win\_copy module <em>instead</em>\.]],
    'For Windows targets, use the ansible.windows.win_copy module *instead*.',
  },
  -- Brackets, asterisks and the like keep their backslash: without it they
  -- would be read as markup.
  {
    [[URL in the form \(http\|https\)\://host\.domain\[\:port\]/path\, not on \*BSD\.]],
    [[URL in the form (http\|https)://host.domain\[:port\]/path, not on \*BSD.]],
  },
  { [[\_\_init\_\_ and \$HOME and \<hostname\>]], [[\_\_init\_\_ and \$HOME and \<hostname>]] },
  -- Code that holds backticks or a backslash.
  {
    [[<code>\`date\`</code> and <code>a\`b</code> and <code>C\:\\Temp\\\.ssh</code>]],
    [[`` `date` `` and ``a`b`` and `C:\Temp\.ssh`]],
  },
  -- What the server writes as Markdown is kept: the type of an option, its
  -- choices and its default value, whatever is in them.
  {
    '`list(str)`\n\nThe paths\\.\n\n*Default*:\n ```javascript\nC:\\.ssh <b>\n```\n\n'
      .. '*Choices*: [`a\\.b`,`<c>`]',
    '`list(str)`\n\nThe paths.\n\n*Default*:\n ```javascript\nC:\\.ssh <b>\n```\n\n'
      .. '*Choices*: [`a\\.b`,`<c>`]',
  },
  { [[one<hr>two\, where 1 < 2]], 'one\n\n---\n\ntwo, where 1 < 2' },
}

-- What is on the screen, as one line of text for each of its lines.
local function screen()
  vim.cmd.redraw()
  local lines = {}
  for row = 1, vim.o.lines do
    local cells = {}
    for col = 1, vim.o.columns do
      cells[col] = vim.fn.screenstring(row, col)
    end
    lines[row] = table.concat(cells)
  end
  return table.concat(lines, '\n')
end

t.check("The Ansible language server's documentation is rewritten as plain Markdown", function()
  for _, piece in ipairs(pieces) do
    t.eq('the Markdown for ' .. piece[1], piece[2], ansible.markdown(piece[1]))
  end
end)

-- The server sends a completion back as it got it when asked for more about
-- it, so its documentation is rewritten once more.
t.check('Documentation that was rewritten is the same when rewritten again', function()
  for _, piece in ipairs(pieces) do
    t.eq('the Markdown for ' .. piece[2], piece[2], ansible.markdown(piece[2]))
  end
end)

t.check('A window that shows documentation hides the backslashes that are left', function()
  local text = ansible.markdown([[Set in the \[defaults\] section\, for \*BSD too\.]])
  local _, win = vim.lsp.util.open_floating_preview({ text }, 'markdown')
  t.cleanup(function()
    pcall(vim.api.nvim_win_close, win, true)
  end)
  local what = 'whether the screen shows the text without backslashes'
  t.eq(what, true, function()
    return screen():find('Set in the [defaults] section, for *BSD too.', 1, true) ~= nil
  end)
end)

local t = ...

-- The file tree at the side, and oil, which keeps the directories that are
-- opened as buffers.

t.files({
  ['tree/plover.txt'] = 'A file for the tree to list.\n',
  -- A directory with a file, a hidden directory and a directory as git keeps
  -- one for itself. No check opens a file of it: that would make it the
  -- working directory.
  ['tree/repo/waldo.txt'] = 'A file in a directory.\n',
  ['tree/repo/.hidden/quux.txt'] = 'A file in a hidden directory.\n',
  ['tree/repo/.git/blorb'] = 'A file that git keeps for itself.\n',
})

-- The window of the tree. Nil when the tree is closed.
local function tree_window()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'NvimTree' then
      return win
    end
  end
end

-- The name on each row of the tree, from the top. Nil when the tree is closed.
local function listed()
  local win = tree_window()
  if not win then
    return nil
  end
  local rows = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
  return vim.tbl_map(function(row)
    return row:match('%S+$')
  end, rows)
end

-- The names that the tree lists in `repo`, which is the directory above
-- `plover.txt`. Empty while that directory is closed.
local function listed_in_repo()
  local names = listed() or {}
  -- Counted from 0, as Vim counts.
  local repo, plover = vim.fn.index(names, 'repo'), vim.fn.index(names, 'plover.txt')
  return vim.list_slice(names, repo + 2, plover)
end

t.check('<leader>e opens a tree at the current file, and closes it', function()
  -- The tree is of the working directory, which an earlier check may have
  -- left somewhere else.
  local cwd = vim.fn.getcwd()
  vim.fn.chdir(t.path(''))
  t.open('tree/plover.txt')
  t.cleanup(function()
    require('nvim-tree.api').tree.close()
    vim.fn.chdir(cwd)
  end)
  t.keys('<leader>e')
  t.eq('the row the cursor is on', 'plover.txt', function()
    return vim.api.nvim_get_current_line():match('%S+$')
  end)

  -- Up to the directory, which <CR> opens.
  t.keys('k<CR>')
  -- The hidden directory is listed, and what git keeps for itself is not.
  t.eq('what the tree lists in the directory', { '.hidden', 'waldo.txt' }, listed_in_repo)

  t.keys('<leader>e')
  t.eq('what the tree lists once it is closed', nil, listed)
end)

t.check('A directory that is opened as a buffer is still shown by oil', function()
  vim.cmd.edit(vim.fn.fnameescape(t.path('tree')))
  t.eq('the filetype', 'oil', function()
    return vim.bo.filetype
  end)
  -- Oil reads the directory after it has opened its buffer. A file that is
  -- opened before the rows are there gets what oil had still to do.
  t.eq('what oil lists', { '../', 'repo/', 'plover.txt' }, function()
    return vim.tbl_map(function(row)
      return row:match('%S+$')
    end, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  end)
  t.eq('whether a tree opened', false, tree_window() ~= nil)
end)

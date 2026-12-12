local t = ...

t.files({
  ['find/xyzzy.txt'] = 'A file for the file list to find.\n',
})

-- The rows of the Telescope list that is open, as they are shown: a mark on
-- the selected row, then for a file its icon and its path. Nil when no list
-- is open.
local function rows()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'TelescopeResults' then
      -- The list is padded with empty lines above its rows.
      return vim.tbl_filter(function(line)
        return line ~= ''
      end, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end
  end
end

-- Types keys as a person would, mappings included. A key that opens a list
-- can be followed by what to type into it.
local function type_keys(keys)
  -- Closes a list that the keys left open.
  t.cleanup(function()
    vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'mx', false)
  end)
  vim.api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

t.check('The keys that open a list are mapped', function()
  for _, key in ipairs({ '<leader>sf', '<leader>sg' }) do
    t.eq('whether ' .. key .. ' is mapped', false, vim.fn.maparg(key, 'n') == '')
  end
end)

t.check('The file list finds a file by part of its name', function()
  type_keys('<leader>sfxyzzy')
  t.eq('the files that are left', { 'find/xyzzy.txt' }, function()
    return vim.tbl_map(function(row)
      return row:match('%S+$')
    end, rows() or {})
  end)
end)

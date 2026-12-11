-- Run by lazygit when it was opened from Neovim (see lazygit.yml):
--   nvim -l lazygit-edit.lua <file> [line]
-- Asks the Neovim that lazygit runs in ($NVIM) to edit the file. Lazygit names
-- files relative to its own working directory, so the path is made absolute
-- here, where that directory is known.
local path = vim.fn.fnamemodify(arg[1], ':p')
local server = vim.fn.sockconnect('pipe', vim.env.NVIM, { rpc = true })
local call = "require('config.git').edit_from_lazygit(...)"
vim.rpcrequest(server, 'nvim_exec_lua', call, { path, tonumber(arg[2]) })

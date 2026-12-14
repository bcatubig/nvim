-- GitHub Actions: workflows and the metadata of actions
local M = {}

-- What the metadata of every action has, whether the action is composite,
-- JavaScript or a container: a top-level `runs` that says what the action is
-- run with.
local signature = [[
(stream (document (block_node (block_mapping (block_mapping_pair
  key: (_) @_runs
  value: (block_node (block_mapping (block_mapping_pair key: (_) @_using)))
  (#eq? @_runs "runs")
  (#eq? @_using "using"))))))
]]

-- Whether the text of a buffer is the metadata of an action, and nil where
-- that cannot be told: the text is not YAML as it stands, or the YAML parser
-- is not installed yet.
---@param buf integer
---@return boolean?
local function is_action_text(buf)
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  local ok, parser = pcall(vim.treesitter.get_string_parser, text, 'yaml')
  if not ok then
    return nil
  end
  local root = parser:parse()[1]:root()
  if root:has_error() then
    return nil
  end
  return vim.treesitter.query.parse('yaml', signature):iter_matches(root, text)() ~= nil
end

-- The filetype of a file that GitHub Actions reads, and nil for any other.
---@param path string an absolute path; the file need not exist
---@param buf? integer the buffer that holds the file's text
---@return 'yaml.ghworkflow'|'yaml.ghaction'|nil
function M.filetype(path, buf)
  -- A workflow is a file directly in .github/workflows, whatever its name.
  if path:find('/%.github/workflows/[^/]+%.ya?ml$') then
    return 'yaml.ghworkflow'
  end
  -- The metadata of an action is named action.yml or action.yaml.
  if not path:find('/action%.ya?ml$') then
    return nil
  end
  -- GitHub looks for it at the top of a repository and below .github/actions,
  -- and there the name is enough: a new, empty file is one too.
  local dir = vim.fs.dirname(path)
  if path:find('/%.github/actions/') or vim.uv.fs_stat(vim.fs.joinpath(dir, '.git')) then
    return 'yaml.ghaction'
  end
  -- Anywhere else the name is used for other things too, so the text decides.
  if buf and is_action_text(buf) then
    return 'yaml.ghaction'
  end
end

vim.filetype.add({
  -- Neovim treats both filetypes as YAML (parser, indentation, comments,
  -- folds), and GitHub's language server attaches to them without attaching
  -- to other YAML: after/lsp/gh_actions_ls.lua. The priority puts these rules
  -- before the one for Ansible files (lua/config/ansible.lua), so a workflow
  -- or an action below ansible.cfg is not taken for Ansible.
  pattern = {
    ['.*/%.github/workflows/[^/]+%.ya?ml'] = { M.filetype, { priority = 10 } },
    ['.*/action%.ya?ml'] = { M.filetype, { priority = 10 } },
  },
})

return M

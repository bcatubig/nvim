-- GitHub Actions: workflows and the metadata of actions
local M = {}

-- The filetype of a file that GitHub Actions reads, and nil for any other.
---@param path string an absolute path; the file need not exist
---@return 'yaml.ghworkflow'|'yaml.ghaction'|nil
function M.filetype(path)
  -- A workflow is a file directly in .github/workflows, whatever its name.
  if path:find('/%.github/workflows/[^/]+$') then
    return 'yaml.ghworkflow'
  end
  -- The metadata of an action is named action.yml or action.yaml. GitHub
  -- looks for it at the top of a repository and below .github/actions, and
  -- there the name is enough: a new, empty file is one too.
  local dir = vim.fs.dirname(path)
  if path:find('/%.github/actions/') or vim.uv.fs_stat(vim.fs.joinpath(dir, '.git')) then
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

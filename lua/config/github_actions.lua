-- GitHub Actions: workflows and the metadata of actions
--
-- What a file is, is its filetype: `vim.bo[buf].filetype` is one of
-- `M.filetypes` for a workflow or an action, and nothing else needs asking.
-- A file gets it when it is opened, and gets or loses it when it is saved or
-- renamed, unless a filetype was chosen for it by hand.
local M = {}

-- The filetypes of a workflow and of the metadata of an action. Neovim
-- treats both as YAML (parser, indentation, comments, folds), and GitHub's
-- language server attaches to them without attaching to other YAML:
-- after/lsp/gh_actions_ls.lua.
M.filetypes = { 'yaml.ghworkflow', 'yaml.ghaction' }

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

-- What the text of a buffer says it is: the metadata of an action, or false,
-- or nil where that cannot be told: the text is not YAML as it stands, or the
-- YAML parser is not installed yet. The buffer's own parser reads the text, so
-- what it has read is there when this is asked again, and for highlighting.
---@param buf integer
---@return 'yaml.ghaction'|false|nil
local function by_text(buf)
  local parser = vim.treesitter.get_parser(buf, 'yaml', { error = false })
  local root = parser and parser:parse()[1]:root()
  if not root or root:has_error() then
    return nil
  end
  local found = vim.treesitter.query.parse('yaml', signature):iter_matches(root, buf)()
  return found ~= nil and 'yaml.ghaction'
end

-- What a file is: one of the two filetypes above, false for a file that is
-- neither, and nil where its text has to say and cannot.
---@param path string an absolute path; the file need not exist
---@param buf? integer the buffer that holds the file's text
---@return 'yaml.ghworkflow'|'yaml.ghaction'|false|nil
local function kind(path, buf)
  -- A workflow is a file directly in .github/workflows, whatever its name.
  if path:find('/%.github/workflows/[^/]+%.ya?ml$') then
    return 'yaml.ghworkflow'
  end
  -- The metadata of an action is named action.yml or action.yaml.
  if not path:find('/action%.ya?ml$') then
    return false
  end
  -- GitHub looks for it at the top of a repository and below .github/actions,
  -- and there the name is enough: a new, empty file is one too.
  local dir = vim.fs.dirname(path)
  if path:find('/%.github/actions/') or vim.uv.fs_stat(vim.fs.joinpath(dir, '.git')) then
    return 'yaml.ghaction'
  end
  -- Anywhere else the name is used for other things too, so the text decides,
  -- and without a buffer there is no text to ask.
  return buf and by_text(buf)
end

-- The filetype that a file is opened with if GitHub Actions reads it, and nil
-- for any other: text that cannot say what it is makes no action.
---@param path string
---@param buf? integer
---@return 'yaml.ghworkflow'|'yaml.ghaction'|nil
function M.filetype(path, buf)
  return kind(path, buf) or nil
end

-- The repository that a workflow or an action belongs to, and nil for a file
-- outside one: the nearest directory above the file that holds .git, which a
-- linked worktree has too.
---@param buf integer
---@return string?
function M.root(buf)
  return vim.fs.root(buf, '.git')
end

vim.filetype.add({
  -- The priority puts these rules before the one for Ansible files
  -- (lua/config/ansible.lua), so a workflow or an action below ansible.cfg is
  -- not taken for Ansible.
  pattern = {
    ['.*/%.github/workflows/[^/]+%.ya?ml'] = { M.filetype, { priority = 10 } },
    ['.*/action%.ya?ml'] = { M.filetype, { priority = 10 } },
  },
})

-- The filetype of a buffer if it is one of the two above, and false if not.
---@param buf integer
---@return 'yaml.ghworkflow'|'yaml.ghaction'|false
local function ours(buf)
  local filetype = vim.bo[buf].filetype
  return vim.list_contains(M.filetypes, filetype) and filetype
end

-- Gives a buffer the filetype that its name and its text now call for, where
-- it becomes a workflow or an action or stops being one. Other files are left
-- as they are, and so is one whose text cannot say what it is: an action that
-- is saved with a mistake in it is still an action.
---@param ev vim.api.keyset.create_autocmd.callback_args
local function decide_again(ev)
  local is = kind(vim.api.nvim_buf_get_name(ev.buf), ev.buf)
  if vim.b[ev.buf].filetype_chosen or is == nil or is == ours(ev.buf) then
    return
  end
  -- A file that is no longer a workflow or an action is what Neovim and the
  -- rules for Ansible make of it. Where they know no filetype for its name
  -- (`ci.yml.off`), its text is still YAML.
  vim.bo[ev.buf].filetype = is or vim.filetype.match({ buf = ev.buf }) or 'yaml'
end

-- Lets a treesitter query ask whether it is looking at a workflow or at the
-- metadata of an action, with `(#github-actions-buffer?)`.
-- queries/yaml/injections.scm uses it to highlight expressions, which other
-- YAML does not have. A block of YAML in a file of another kind is not one.
--
-- init.lua loads this file, and so does plugin/github_actions.lua, for Neovim
-- started without init.lua.
vim.treesitter.query.add_predicate('github-actions-buffer?', function(_, _, source)
  return type(source) == 'number' and vim.list_contains(M.filetypes, vim.bo[source].filetype)
end, { force = true })

local group = vim.api.nvim_create_augroup('config.github_actions', { clear = true })

-- No pattern: a filetype of any name can be chosen for a workflow. For a file
-- that is neither a workflow nor an action, and is not made one, this looks
-- at the name and keeps nothing.
vim.api.nvim_create_autocmd('FileType', {
  group = group,
  desc = 'Note a filetype that was chosen by hand for or against a workflow or an action',
  callback = function(ev)
    -- A workflow or an action with another filetype, or another file with
    -- one of theirs, was given it by hand, with `:set filetype=` or in a
    -- modeline. The choice is kept until the file is opened again.
    local is = kind(vim.api.nvim_buf_get_name(ev.buf), ev.buf) or false
    vim.b[ev.buf].filetype_chosen = is ~= ours(ev.buf) or nil
  end,
})

vim.api.nvim_create_autocmd('FileType', {
  group = group,
  desc = 'Read the strings of a YAML buffer again when its filetype changes',
  callback = function(ev)
    if vim.treesitter.language.get_lang(ev.match) ~= 'yaml' then
      return
    end
    -- What is highlighted inside the strings of a YAML buffer depends on its
    -- filetype: expressions in a workflow or an action, Jinja in an Ansible
    -- file. Neovim decides that when it reads the text, and a new filetype
    -- does not make it read the text again. So it is told to, and a buffer
    -- that becomes a workflow gets its expressions, and one that stops being
    -- one loses them.
    local parser = vim.treesitter.get_parser(ev.buf, 'yaml', { error = false })
    if parser then
      parser:invalidate(true)
    end
  end,
})

-- No pattern: a buffer can be given any name. The name says at once that a
-- file is neither a workflow nor an action, and text is read only where the
-- name leaves that open.
vim.api.nvim_create_autocmd({ 'BufWritePost', 'BufFilePost' }, {
  group = group,
  desc = 'Decide again whether a saved or renamed file is a workflow or an action',
  callback = decide_again,
})

return M

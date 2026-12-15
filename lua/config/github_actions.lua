-- GitHub Actions: workflows and the metadata of actions
--
-- What a file is, is its filetype: `vim.bo[buf].filetype` is one of
-- `M.filetypes` for a workflow or an action, and nothing else needs asking.
-- A file gets it when it is opened, and again when it is saved or renamed,
-- unless another filetype was chosen for it by hand.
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
  -- Anywhere else the name is used for other things too, so the text decides,
  -- and without a buffer there is no text to ask.
  if not buf then
    return nil
  end
  local is_action = is_action_text(buf)
  -- Text that decides nothing leaves the buffer what it was: an action that
  -- is saved with a mistake in it is still an action.
  if is_action == nil then
    is_action = vim.bo[buf].filetype == 'yaml.ghaction'
  end
  return is_action and 'yaml.ghaction' or nil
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

-- Gives a buffer the filetype it would be opened with now, where it is one of
-- the two above or stops being one. Other YAML is left as it is.
---@param ev vim.api.keyset.create_autocmd.callback_args
local function decide_again(ev)
  if vim.b[ev.buf].filetype_chosen then
    return
  end
  local now = vim.bo[ev.buf].filetype
  -- Everything that gives a file its filetype is asked, so a file that is no
  -- longer a workflow or an action is plain YAML or Ansible again.
  local detected = vim.filetype.match({ buf = ev.buf })
  local ours = vim.list_contains(M.filetypes, now) or vim.list_contains(M.filetypes, detected)
  if ours and detected and detected ~= now then
    vim.bo[ev.buf].filetype = detected
  end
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

vim.api.nvim_create_autocmd('FileType', {
  group = group,
  desc = 'Note a filetype that was chosen by hand for a workflow, an action or other YAML',
  callback = function(ev)
    -- A filetype other than the one the file would be opened with was chosen
    -- by hand, with `:set filetype=` or in a modeline, and is kept until the
    -- file is opened again.
    local now = vim.bo[ev.buf].filetype
    local yaml = vim.api.nvim_buf_get_name(ev.buf):find('%.ya?ml$') ~= nil
    vim.b[ev.buf].filetype_chosen = (yaml or vim.list_contains(M.filetypes, now))
      and vim.filetype.match({ buf = ev.buf }) ~= now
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

vim.api.nvim_create_autocmd('BufWritePost', {
  group = group,
  -- The files whose text decides what they are.
  pattern = { 'action.yml', 'action.yaml' },
  desc = 'Decide again whether a saved action.yml is the metadata of an action',
  callback = decide_again,
})

vim.api.nvim_create_autocmd('BufFilePost', {
  group = group,
  desc = 'Decide again whether a renamed file is a workflow or an action',
  callback = decide_again,
})

return M

-- Ansible
local M = {}

-- Folders whose YAML is never Ansible, whatever is above them.
local not_ansible = {
  -- Third-party code inside a project: installed collections, Ansible's
  -- cache, and the virtual environment, where pip installs collections of
  -- its own. Nothing below these folders is the project's own.
  '/collections/ansible_collections/',
  '/%.ansible/',
  '/%.venv/',
  -- GitHub's workflows and settings. In a repository that keeps ansible.cfg
  -- at its top they are below it, and they are not Ansible for that.
  '/%.github/',
}

-- Folders that hold Ansible YAML wherever they are. In a role only these
-- five do: `files` and `templates` hold what the role copies to its hosts.
local conventional = {
  '/playbooks/',
  '/group_vars/',
  '/host_vars/',
  '/roles/[^/]+/tasks/',
  '/roles/[^/]+/handlers/',
  '/roles/[^/]+/defaults/',
  '/roles/[^/]+/vars/',
  '/roles/[^/]+/meta/',
}

-- Whether a path contains one of these folders, given as Lua patterns.
local function within(path, folders)
  for _, folder in ipairs(folders) do
    if path:find(folder) then
      return true
    end
  end
  return false
end

-- Whether a YAML file is Ansible: a playbook, a role file, an inventory, vars.
-- It is when a directory above it holds ansible.cfg, or when it is in one of
-- the conventional folders. Third-party code is never Ansible, so that the
-- project's lint rules are not applied to it, and neither is what GitHub
-- reads.
---@param path string an absolute path; the file need not exist
---@return boolean
function M.is_ansible_file(path)
  if within(path, not_ansible) then
    return false
  end
  return vim.fs.root(path, 'ansible.cfg') ~= nil or within(path, conventional)
end

-- What marks the root of the project an Ansible file belongs to: it is the
-- nearest directory above the file that holds ansible.cfg; without one, the
-- nearest that holds the lint configuration; without that, the git
-- repository. The language server is started there (after/lsp/ansiblels.lua)
-- and the linter is run there ("Formatting" in plugins.lua).
M.root_markers = { 'ansible.cfg', '.ansible-lint', '.git' }

-- The `bin` folder of a project's virtual environment: of the nearest `.venv`
-- that holds Ansible, in the project's root or in a directory above it.
-- `.venv` is the name `uv` gives the environment it makes.
---@param root? string
---@return string?
function M.venv_bin(root)
  -- vim.fs.root gives the folder that the marker's last part is in.
  local bin = root and vim.fs.root(root, '.venv/bin/ansible')
  return bin and vim.fn.executable(vim.fs.joinpath(bin, 'ansible')) == 1 and bin or nil
end

-- The path of a program for a project: the project's own where its virtual
-- environment has one, otherwise the one on Neovim's PATH.
---@param bin? string the `bin` folder of the project's virtual environment
---@param program string
---@return string?
function M.program_path(bin, program)
  local own = bin and vim.fs.joinpath(bin, program)
  if own and vim.fn.executable(own) == 1 then
    return own
  end
  local found = vim.fn.exepath(program)
  return found ~= '' and found or nil
end

-- What Neovim's Markdown highlighting shows in place of an HTML tag. A link
-- is left as its text.
local markup = { b = '**', strong = '**', em = '*', i = '*', hr = '\n\n---\n\n', a = '' }

-- Punctuation that is not markup wherever it is in a line, so that it reads
-- the same without its backslash. What is not listed keeps the backslash:
-- brackets would be read as a link and lose themselves, `*` would start
-- emphasis. queries/markdown_inline/highlights.scm hides those backslashes.
local plain = '[.,\'"():;?/=+#>!%%@^{}-]'

-- A code span of Markdown for the text between <code> and </code>. In a code
-- span a backslash is itself, so every escape goes. The name of an option is
-- bold as well, which is how the server tells it from a value.
---@param inner string
---@return string
local function code_span(inner)
  local bold = inner:find('<strong>', 1, true) and '**' or ''
  local text = inner:gsub('<[^>]*>', ''):gsub('\\(%p)', '%1')
  -- The span is fenced by more backticks than its text has in a row, and
  -- kept apart from a backtick at either end of the text by a space.
  local fence = '`'
  for run in text:gmatch('`+') do
    if #run >= #fence then
      fence = run .. '`'
    end
  end
  local pad = (text:find('^`') or text:find('`$')) and ' ' or ''
  return bold .. fence .. pad .. text .. pad .. fence .. bold
end

-- The Ansible language server's documentation as Markdown that Neovim can
-- show. The server marks code, option names and emphasis with HTML tags and
-- puts a backslash before every punctuation mark. That is Markdown too, but
-- Neovim's highlighting knows neither, and shows the tags and backslashes as
-- they are: `<code>u\+rwx</code>` for `u+rwx`.
--
-- Text that is already as this leaves it is left alone, so it does no harm
-- to convert the same text twice: the server sends a completion back as it
-- got it when asked for more about it.
---@param text string
---@return string
function M.markdown(text)
  local out = {}
  local at = 1
  while true do
    local found = text:find('[\\<`]', at)
    out[#out + 1] = text:sub(at, (found or 0) - 1)
    if not found then
      break
    end
    local next_two = text:sub(found, found + 1)
    local to ---@type integer? where what is found ends

    if next_two == '\\_' then
      -- Underscores inside a word are not emphasis: `win\_copy`.
      to = found + 1
      while text:sub(to + 1, to + 2) == '\\_' do
        to = to + 2
      end
      local in_word = text:find('^%w', found - 1) and text:find('^%w', to + 1)
      out[#out + 1] = in_word and ('_'):rep((to - found + 1) / 2) or text:sub(found, to)
    elseif next_two:sub(1, 1) == '\\' then
      to = found + 1
      local escaped = next_two:sub(2)
      out[#out + 1] = escaped:find(plain) and escaped or next_two
    elseif next_two:sub(1, 1) == '`' then
      -- Code that the server wrote as Markdown: a type, a choice, a default
      -- value. It ends at the next run of as many backticks, and is kept.
      local fence = text:match('^`+', found)
      local from
      to = found + #fence - 1
      repeat
        from, to = text:find('`+', to + 1)
      until not from or to - from + 1 == #fence
      to = to or #text
      out[#out + 1] = text:sub(found, to)
    else
      local inner, tag
      _, to, inner = text:find('^<code>(.-)</code>', found)
      if inner then
        out[#out + 1] = code_span(inner)
      else
        _, to, tag = text:find('^</?(%a+)[^>]*>', found)
        -- A `<` that starts no tag the server writes is text.
        to = markup[tag] and to or found
        out[#out + 1] = markup[tag] or '<'
      end
    end
    at = to + 1
  end
  return table.concat(out)
end

-- The documentation in a language server's answer to a request: each piece
-- is a table with the text and what the text is written in.
---@param method string
---@param result table
---@return table[]
local function documentation(method, result)
  if method == 'textDocument/hover' then
    return { result.contents }
  elseif method == 'completionItem/resolve' then
    return { result.documentation }
  elseif method == 'textDocument/completion' then
    local found = {}
    for _, item in ipairs(result.items or result) do
      found[#found + 1] = item.documentation
    end
    return found
  end
  return {}
end

-- Has the documentation that the Ansible language server sends converted as
-- it arrives, so that everything that shows it shows the converted text:
-- hover, and the window beside the completion menu.
---@param rpc vim.lsp.rpc.PublicClient the connection to the server
---@return vim.lsp.rpc.PublicClient
function M.convert_documentation(rpc)
  local request = rpc.request
  rpc.request = function(method, params, callback, ...)
    return request(method, params, function(err, result, ...)
      for _, doc in ipairs(type(result) == 'table' and documentation(method, result) or {}) do
        if type(doc) == 'table' and doc.kind == 'markdown' and type(doc.value) == 'string' then
          doc.value = M.markdown(doc.value)
        end
      end
      return callback(err, result, ...)
    end, ...)
  end
  return rpc
end

vim.filetype.add({
  -- An Ansible file gets the filetype `yaml.ansible`. Neovim treats that as
  -- YAML (parser, indentation, comments, folds), and Ansible tooling attaches
  -- to it without attaching to other YAML. A file that is not Ansible is left
  -- to Neovim's own rules.
  pattern = {
    ['.*%.ya?ml'] = function(path)
      return M.is_ansible_file(path) and 'yaml.ansible' or nil
    end,
  },
  -- ansible-lint's configuration is YAML, with no extension to say so.
  filename = { ['.ansible-lint'] = 'yaml' },
  -- Ansible's templates are Jinja files. Neovim knows only the `.jinja`
  -- ending, and takes a `.j2` file for a config file or a shell script when
  -- its first lines look like one.
  extension = { j2 = 'jinja', jinja2 = 'jinja' },
})

-- Lets a treesitter query ask whether it is looking at an Ansible buffer,
-- with `(#ansible-buffer?)`. queries/yaml/injections.scm uses it to highlight
-- the Jinja in strings, which other YAML does not have.
vim.treesitter.query.add_predicate('ansible-buffer?', function(_, _, source)
  return type(source) == 'number' and vim.bo[source].filetype == 'yaml.ansible'
end, { force = true })

-- Whether each YAML buffer was an Ansible buffer when its filetype was last
-- set.
local was_ansible = {} ---@type table<integer, boolean>

-- A buffer's parser asks that question when it reads the text, and not again
-- until the text changes. So a buffer that becomes an Ansible buffer after
-- it was read, for example with `:set filetype=yaml.ansible` in a playbook
-- that was not recognised, has its parser read it afresh, and so has one
-- that stops being an Ansible buffer.
vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('config.ansible.jinja', { clear = true }),
  pattern = 'yaml*',
  desc = 'Look for Jinja again in a buffer that becomes Ansible or stops being Ansible',
  callback = function(ev)
    local is_ansible = vim.bo[ev.buf].filetype == 'yaml.ansible'
    local was = was_ansible[ev.buf]
    was_ansible[ev.buf] = is_ansible
    -- A buffer that gets its first filetype has not been read yet, and one
    -- that gets the same filetype again has been read with the right answer.
    if was == nil or was == is_ansible then
      return
    end
    local parser = vim.treesitter.get_parser(ev.buf, nil, { error = false })
    if parser then
      parser:invalidate(true)
    end
  end,
})

return M

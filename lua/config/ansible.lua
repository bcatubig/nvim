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

-- The root of the project an Ansible file belongs to: the nearest directory
-- above it that holds ansible.cfg; without one, the nearest that holds the
-- lint configuration; without that, the git repository. Programs that work
-- on the file are run there.
---@param file integer|string a buffer or a path
---@return string? root nil when the file is in no project
function M.root(file)
  return vim.fs.root(file, { 'ansible.cfg', '.ansible-lint', '.git' })
end

-- Whether a program of a virtual environment can be started. Its first line
-- names the environment's Python by the path the environment was made at, so
-- in a project that was moved or renamed since, that Python is not there.
---@param program string an absolute path
---@return boolean
local function can_start(program)
  if vim.fn.executable(program) == 0 then
    return false
  end
  local file = io.open(program)
  local first = file and file:read('l') or ''
  if file then
    file:close()
  end
  local python = first:match('^#!%s*(%S+)')
  return python == nil or vim.fn.executable(python) == 1
end

-- The `bin` folder of a project's virtual environment: of the first `.venv`
-- that holds an Ansible that can be started, in the project's root or in a
-- directory above it. `.venv` is the name `uv` gives the environment it makes.
---@param root? string
---@return string?
local function venv_bin(root)
  local dir = root
  while dir do
    local bin = vim.fs.joinpath(dir, '.venv', 'bin')
    if can_start(vim.fs.joinpath(bin, 'ansible')) then
      return bin
    end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end
end

-- The ansible.cfg that a project's programs are told to read, by its path in
-- ANSIBLE_CONFIG: the project's own, the one in its root. A project that has
-- none gets nil, and Ansible then looks where it looks by itself.
--
-- Neovim's own environment names one when Neovim was started from a shell
-- that does, for example a shell in which direnv has loaded the settings of
-- a project. That one is kept where it is a file of this project, which has
-- then chosen it. Anywhere else it is another project's, and this project's
-- files are not to be linted or fixed by it.
---@param root? string
---@return string?
local function config_file(root)
  local inherited = vim.env.ANSIBLE_CONFIG
  -- Symbolic links are followed on both sides: a shell and Neovim can name
  -- the same folder by different paths.
  local named = inherited and vim.uv.fs_realpath(inherited)
  local real_root = root and vim.uv.fs_realpath(root)
  if named and real_root and vim.startswith(named, real_root .. '/') then
    return inherited
  end
  local own = root and vim.fs.joinpath(root, 'ansible.cfg')
  return own and vim.uv.fs_stat(own) and own or nil
end

-- A project, as the programs that work on its files need it: the language
-- server, the linter.
---@class config.ansible.Project
---@field root? string where they are run; nil for a file that is in no project
---@field bin? string the `bin` folder of the project's virtual environment
---@field env table<string, string> the environment variables they get in place of Neovim's own

-- The project that has this root. Its virtual environment comes first on
-- PATH, so that `ansible`, `ansible-lint` and `python3` are the project's own
-- however Neovim was started. A project without one gets Neovim's PATH.
---@param root? string
---@return config.ansible.Project
function M.project(root)
  local bin = venv_bin(root)
  return {
    root = root,
    bin = bin,
    env = { PATH = bin and bin .. ':' .. vim.env.PATH, ANSIBLE_CONFIG = config_file(root) },
  }
end

-- The path of a program for a project: the project's own where its virtual
-- environment has one, otherwise the one on Neovim's PATH.
---@param project config.ansible.Project
---@param program string
---@return string?
function M.program_path(project, program)
  local own = project.bin and vim.fs.joinpath(project.bin, program)
  if own and vim.fn.executable(own) == 1 then
    return own
  end
  local found = vim.fn.exepath(program)
  return found ~= '' and found or nil
end

-- Starts a program in a project's environment: calls `start` with the
-- variables to give the program, and returns what `start` returns.
--
-- `vim.system` and `vim.lsp.rpc.start` both lay the variables they are given
-- over Neovim's own environment. A variable can be replaced that way, and it
-- cannot be left out. So the ansible.cfg that Neovim's environment names is
-- taken out of it for the moment it takes to start the program, which then
-- has the project's or none.
---@generic T
---@param project config.ansible.Project
---@param start fun(env: table<string, string>): T
---@return T
function M.start(project, start)
  local inherited = vim.env.ANSIBLE_CONFIG
  vim.env.ANSIBLE_CONFIG = nil
  local ok, result = pcall(start, project.env)
  vim.env.ANSIBLE_CONFIG = inherited
  if not ok then
    error(result, 0)
  end
  return result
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

-- Has a buffer show its file as the linter left it. Neovim reads a file
-- again by itself only with 'autoread', and asks otherwise: here the answer
-- is known. It keeps the text the buffer had for undo only up to the number
-- of lines 'undoreload' says, and this reload is one to be undone whatever
-- the file's size.
---@param buf integer
local function reload(buf)
  local reload_autocmd = vim.api.nvim_create_autocmd('FileChangedShell', {
    buffer = buf,
    callback = function()
      vim.v.fcs_choice = 'reload'
    end,
  })
  local kept = vim.o.undoreload
  vim.o.undoreload = -1
  local ok, err = pcall(vim.cmd.checktime, buf)
  vim.o.undoreload = kept
  vim.api.nvim_del_autocmd(reload_autocmd)
  if not ok then
    error(err, 0)
  end
end

-- The linter reads and rewrites the original file. A second save in between
-- would be overwritten, and it would clear 'modified' before show_fixed().
-- Guard the destination even if the original buffer is wiped and reopened.
local fixing = {} ---@type table<string, true>
local function file_key(path)
  return vim.uv.fs_realpath(path) or path
end

vim.api.nvim_create_autocmd({ 'BufWritePre', 'FileWritePre', 'FileAppendPre' }, {
  group = vim.api.nvim_create_augroup('config.ansible.fix', { clear = true }),
  desc = 'Protect edits while ansible-lint rewrites a file',
  callback = function(ev)
    if next(fixing) and fixing[file_key(ev.match)] then
      error('ansible-lint is still fixing this file. Wait for it to finish, then save again.', 0)
    end
  end,
})

-- Says what came of the linter's run on a buffer's file, and has the buffer
-- show the file.
---@param buf integer
---@param result vim.SystemCompleted
local function show_fixed(buf, result)
  -- With `--fix` the linter ends with 8 when it fixed the file and has
  -- nothing left to say, and with 2 when it leaves findings, which it then
  -- lists. It also ends with 2 when it is given an option it does not know,
  -- as an old one is with `--fix`, and then lists nothing.
  local findings = result.code == 2 and vim.trim(result.stdout) ~= ''
  if not (result.code == 0 or result.code == 8 or findings) then
    -- The linter's last word on what went wrong, without the colours it
    -- writes some of its errors in.
    local why = vim.trim(result.stderr):match('[^\n]*$'):gsub('\27%[[%d;]*m', '')
    local message = 'ansible-lint failed with exit status %d: %s'
    vim.notify(message:format(result.code, why), vim.log.levels.ERROR)
  end
  -- A buffer that was closed while the linter ran has nothing to show.
  if not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  -- What was typed while the linter ran is not in the file it fixed, and is
  -- not thrown away to show that file.
  if vim.bo[buf].modified then
    local message = 'ansible-lint has fixed the file, but the buffer was changed meanwhile and '
      .. 'still shows its own text. :edit! shows the fixed file, :write! keeps the buffer.'
    return vim.notify(message, vim.log.levels.WARN)
  end
  reload(buf)
end

-- Has ansible-lint fix the file of the buffer that is shown.
function M.fix()
  local buf = vim.api.nvim_get_current_buf()
  -- Given no file, the linter takes the whole project for what to fix.
  local file = vim.api.nvim_buf_get_name(buf)
  if file == '' or vim.bo[buf].buftype ~= '' then
    return vim.notify('This buffer has no file for ansible-lint to fix', vim.log.levels.WARN)
  end
  local key = file_key(file)
  if fixing[key] then
    return vim.notify('ansible-lint is still fixing this file')
  end
  local project = M.project(M.root(buf))
  local linter = M.program_path(project, 'ansible-lint')
  if not linter then
    local message = "ansible-lint is not installed: not in the project's .venv and not on PATH"
    return vim.notify(message, vim.log.levels.WARN)
  end
  -- Save exactly what the user typed. Running Prettier here would make a
  -- second undo step before the linter's changes.
  local disabled = vim.b[buf].disable_autoformat
  vim.b[buf].disable_autoformat = true
  local saved, err = pcall(vim.cmd, 'silent update')
  vim.b[buf].disable_autoformat = disabled
  if not saved then
    return vim.notify(err, vim.log.levels.ERROR)
  end
  key = file_key(file)
  fixing[key] = true
  local started, why_not = pcall(M.start, project, function(env)
    -- The linter is run by its path. Run by its name, one that cannot be
    -- started is passed over for the next one on PATH, which is not the
    -- project's and would fix the file by other rules. A file in no project
    -- is fixed in its own folder, which is where the language server has it
    -- linted.
    return vim.system(
      { linter, '--fix', '--offline', file },
      { cwd = project.root or vim.fs.dirname(file), env = env, text = true },
      vim.schedule_wrap(function(result)
        fixing[key] = nil
        show_fixed(buf, result)
      end)
    )
  end)
  if not started then
    fixing[key] = nil
    local message = 'ansible-lint could not be started (%s): %s'
    vim.notify(message:format(linter, why_not), vim.log.levels.ERROR)
  end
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

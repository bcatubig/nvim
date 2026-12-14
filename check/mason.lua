local t = ...

t.files({
  ['yaml/basic.yaml'] = 'key: value\n',
  ['.github/workflows/ci.yml'] = '---\n',
  ['go/go.mod'] = 'module example.test/check\n\ngo 1.21\n',
  ['go/main.go'] = 'package main\n\nfunc main() {}\n',
  ['lua/stylua.toml'] = 'indent_type = "Spaces"\nindent_width = 2\n',
  ['lua/tidy.lua'] = 'local answer = 42\n\nreturn answer\n',
  ['terraform/main.tf'] = 'locals {\n  name = "check"\n}\n',
  ['python/ruff.toml'] = 'line-length = 88\n',
  ['python/tidy.py'] = 'answer = 42\n',
  ['ansible/ansible.cfg'] = '[defaults]\nroles_path = roles\n',
  ['ansible/requirements.yml'] = '---\ncollections:\n  - name: ansible.posix\n',
  ['python_types/pyproject.toml'] = '[project]\nname = "check"\nversion = "0"\n',
  ['python_types/typed.py'] = 'answer: int = 42\n',
})

-- A language server is started by the name of its program. Mason links the
-- programs it has installed here, and Neovim looks here first.
local mason_bin = vim.fs.normalize(vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin'))

local servers = {
  { 'The Lua language server', 'lua_ls', 'lua-language-server', 'lua/tidy.lua' },
  { 'The Lua formatter', 'stylua', 'stylua', 'lua/tidy.lua' },
  { 'The Terraform language server', 'terraformls', 'terraform-ls', 'terraform/main.tf' },
  { 'The Python linter and formatter', 'ruff', 'ruff', 'python/tidy.py' },
  -- Mason builds this one with `go`, and it is started only after asking `go`
  -- where its module cache is.
  { 'The Go language server', 'gopls', 'gopls', 'go/main.go', needs = 'go' },
  -- Mason installs these three with `npm`.
  {
    'The YAML language server',
    'yamlls',
    'yaml-language-server',
    'yaml/basic.yaml',
    needs = 'npm',
  },
  {
    "GitHub's language server",
    'gh_actions_ls',
    'gh-actions-language-server',
    '.github/workflows/ci.yml',
    needs = 'npm',
  },
  {
    'The Ansible language server',
    'ansiblels',
    'ansible-language-server',
    'ansible/requirements.yml',
    needs = 'npm',
  },
  -- Mason installs this one from PyPI, with `python3`.
  { 'The Python type checker', 'ty', 'ty', 'python_types/typed.py', needs = 'python3' },
}

for _, server in ipairs(servers) do
  local what, name, program, file = unpack(server)

  t.needs(program, server.needs)
  t.check(what .. ' is the copy that Mason installed', function()
    t.attached(t.open(file), name)
    local found = vim.fs.normalize(vim.fn.exepath(program))
    t.eq('the ' .. program .. ' that Neovim runs', vim.fs.joinpath(mason_bin, program), found)
  end)
end

t.needs()

t.check('The YAML linter is the copy that Mason installed', function()
  t.need('python3')
  t.need('yamllint')
  t.eq('the yamllint on PATH', vim.fs.joinpath(mason_bin, 'yamllint'), vim.fn.exepath('yamllint'))
end)

-- actionlint finds ShellCheck by its name on PATH, as Neovim does.
for _, program in ipairs({ 'actionlint', 'shellcheck' }) do
  t.check(
    'The ' .. program .. ' of the workflow checks is the copy that Mason installed',
    function()
      t.need(program)
      t.eq(
        'the ' .. program .. ' on PATH',
        vim.fs.joinpath(mason_bin, program),
        vim.fn.exepath(program)
      )
    end
  )
end

t.check("Mason's window has the rounded border of the other floats", function()
  vim.cmd('Mason')
  local win = t.wait("Mason's window to open", function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'mason' then
        return win
      end
    end
  end)
  local border = vim.api.nvim_win_get_config(win).border
  vim.api.nvim_win_close(win, true)

  t.eq('the border', { '╭', '─', '╮', '│', '╯', '─', '╰', '│' }, border)
end)

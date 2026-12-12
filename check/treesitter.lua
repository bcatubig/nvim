local t = ...

t.files({
  ['lua/tidy.lua'] = 'local answer = 42\n\nreturn answer\n',
  ['yaml/highlight.yaml'] = 'name: check\n',
})

t.check('The tool that builds parsers is the copy that Mason installed', function()
  -- Mason links the programs it has installed here, and Neovim looks here
  -- first.
  local mason_bin = vim.fs.normalize(vim.fs.joinpath(vim.fn.stdpath('data'), 'mason', 'bin'))
  -- On a new machine Mason is still installing the tool when the checks begin.
  t.eq('the tree-sitter that Neovim runs', vim.fs.joinpath(mason_bin, 'tree-sitter'), function()
    return vim.fs.normalize(vim.fn.exepath('tree-sitter'))
  end)
end)

-- The Lua parser comes with Neovim, so this needs nothing to be built.
t.check('A Lua file is highlighted by its treesitter parser', function()
  t.parsers('lua')
  local buf = t.open('lua/tidy.lua')
  t.eq('whether the keyword `local` is highlighted', true, #t.highlights(buf, 'local', 'lua') > 0)
end)

-- The YAML parser is one that the config builds, with the tool from Mason.
t.check('A YAML file is highlighted by its treesitter parser', function()
  t.parsers('yaml')
  local buf = t.open('yaml/highlight.yaml')
  t.eq('whether the key `name` is highlighted', true, #t.highlights(buf, 'name', 'yaml') > 0)
end)

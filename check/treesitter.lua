local t = ...

t.files({
  ['lua/tidy.lua'] = 'local answer = 42\n\nreturn answer\n',
  ['yaml/highlight.yaml'] = 'name: check\n',
})

-- Whether Neovim has what it needs to highlight a language: a parser, and the
-- rules that say which part of the text gets which highlight.
local function can_highlight(lang)
  local function found(file)
    return #vim.api.nvim_get_runtime_file(file:format(lang), false) > 0
  end
  return found('parser/%s.*') and found('queries/%s/highlights.scm')
end

-- Opens a file once its language can be highlighted. The config builds
-- missing parsers in the background, and on a new machine only after Mason
-- has installed the tool that builds them. A file that is opened before its
-- parser is there is not highlighted by it until it is opened again.
local function open_highlighted(lang, path)
  t.wait(('the %s parser to be built'):format(lang), function()
    return can_highlight(lang)
  end)
  return t.open(path)
end

-- Whether the text at a position has a highlight that comes from the parser
-- of `lang`. The position counts lines and columns from 0.
local function highlighted(buf, lang, row, col)
  -- Neovim highlights the lines that are on screen, and here there is no
  -- screen.
  local parser = vim.treesitter.get_parser(buf, nil, { error = false })
  if parser then
    parser:parse(true)
  end
  for _, capture in ipairs(vim.treesitter.get_captures_at_pos(buf, row, col)) do
    if capture.lang == lang then
      return true
    end
  end
  return false
end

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
  local buf = open_highlighted('lua', 'lua/tidy.lua')
  t.eq('whether the keyword `local` is highlighted', true, highlighted(buf, 'lua', 0, 0))
end)

-- The YAML parser is one that the config builds, with the tool from Mason.
t.check('A YAML file is highlighted by its treesitter parser', function()
  local buf = open_highlighted('yaml', 'yaml/highlight.yaml')
  t.eq('whether the key `name` is highlighted', true, highlighted(buf, 'yaml', 0, 0))
end)

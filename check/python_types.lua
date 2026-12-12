local t = ...

-- A Python project in python_types/, one folder below the top.
t.files({
  ['python_types/pyproject.toml'] = '[project]\nname = "check"\nversion = "0"\n',
  ['python_types/typed.py'] = 'answer: int = 42\n',
  ['python_types/mistyped.py'] = 'answer: int = 42\ncount: int = "three"\n',
  ['python_types/hints.py'] = [[
def area(width: int, height: int) -> int:
    return width * height


total = area(3, 4)
]],
})

-- A second project, beside the first one, with a stand-in for its virtual
-- environment that has one package in it, and a file that puts what the
-- package returns into a variable of another type. ty takes `.venv` for a
-- virtual environment only if its pyvenv.cfg names a `home`, whatever that
-- is.
t.files({
  ['python_venv/pyproject.toml'] = '[project]\nname = "check"\nversion = "0"\n',
  ['python_venv/.venv/pyvenv.cfg'] = 'home = /usr/bin\n',
  ['python_venv/.venv/lib/python3.12/site-packages/thirdparty.py'] = 'def answer() -> int:\n    return 42\n',
  ['python_venv/third_party.py'] = 'import thirdparty\n\nname: str = thirdparty.answer()\n',
})

-- Skips a check where ty is not installed. Mason installs it with `python3`,
-- and a copy that is only on the system is not started.
local function need_ty()
  t.need('ty')
  t.need('python3')
end

-- The lines of a buffer on which ty reports an error. Other language servers
-- report on a Python file too.
local function type_errors(buf)
  return vim
    .iter(vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR }))
    :filter(function(diagnostic)
      return diagnostic.source == 'ty'
    end)
    :map(function(diagnostic)
      return diagnostic.lnum + 1
    end)
    :totable()
end

-- The text of the inlay hints that are shown in a buffer. Neovim adds them to
-- the lines it draws, so the screen is drawn first.
local function hints_shown(buf)
  vim.cmd.redraw()
  local shown = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do
      if chunk[2] == 'LspInlayHint' then
        shown[#shown + 1] = chunk[1]
      end
    end
  end
  return shown
end

-- Types the key that turns inlay hints on and off, and returns what Neovim
-- says in answer.
local function press_hint_key()
  return vim.api.nvim_exec2([[call feedkeys('\t', 'mx')]], { output = true }).output
end

t.check('A Python file gets the Python type checker', function()
  need_ty()
  t.attached(t.open('python_types/typed.py'), 'ty')
end)

t.check('A type error in an open Python file is reported', function()
  need_ty()
  local buf = t.open('python_types/mistyped.py')
  t.eq('the lines with a type error', { 2 }, function()
    return type_errors(buf)
  end)
end)

t.check("The type checker knows the packages in the project's virtual environment", function()
  need_ty()
  -- ty takes an environment that is active in the shell before the `.venv`
  -- of the project. The checks may be run from such a shell, so the type
  -- checker of this project is started here, with no environment active.
  t.set(vim.env, 'VIRTUAL_ENV', nil)
  t.set(vim.env, 'CONDA_PREFIX', nil)
  local buf = t.open('python_venv/third_party.py')
  -- Line 1 imports the package. Without the package, that line is the error.
  t.eq('the lines with a type error', { 3 }, function()
    return type_errors(buf)
  end)
end)

t.check('The inlay hint key shows the hints of every buffer and hides them again', function()
  need_ty()
  local buf = t.open('python_types/hints.py')
  t.attached(buf, 'ty')
  t.cleanup(function()
    vim.lsp.inlay_hint.enable(false)
  end)
  t.eq('the hints before the key is typed', {}, hints_shown(buf))

  -- Typed in another file: the key is for the whole session.
  t.open('python_types/typed.py')
  t.eq('what the key says', '  inlayhint', press_hint_key())
  t.open('python_types/hints.py')
  t.wait('inlay hints to be shown', function()
    return #hints_shown(buf) > 0
  end)

  t.eq('what the key says the second time', 'noinlayhint', press_hint_key())
  t.eq('the hints after the key is typed again', {}, function()
    return hints_shown(buf)
  end)
end)

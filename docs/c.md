# Editing C

## Getting started

Install a C compiler and system headers. On macOS, the Xcode Command Line
Tools provide both. On Linux, install your distribution's development
toolchain and C library headers. Mason's clangd packages cover macOS on
Apple silicon and Intel, and Linux on x86-64 with glibc.

Open a saved source file, even outside a project. Mason installs clangd
automatically and Neovim enables it when ready. Use `:Mason` to check
progress and `:MasonToolsUpdate` to update managed tools. If completion is
missing, check `:set filetype?`, `:echo exepath('clangd')` and
`:checkhealth vim.lsp` for the detected language, Mason executable and
attached client.

The examples and snippets target C17. Standalone files use the compiler's
default dialect and extensions. Projects can choose a different standard.

## Navigation and editing

| Keys | Action |
| --- | --- |
| `K` | Show hover information about a symbol |
| `Ctrl-S` in insert mode | Request help with call arguments |
| `gd`, `Space c t`, `Space c i` | Jump to a definition, type definition or implementation |
| `Space c R`, `Space c r` | List references or rename a symbol |
| `gO`, `gW` | List document symbols or search workspace symbols |
| `Space c a` | Choose a code action |
| `\t` | Show or hide inlay hints such as argument names |

For a declaration, use `:lua vim.lsp.buf.declaration()` where supported.
Allow time for clangd to index a project before searching across files.

## Source files and headers

Open a `.c` file or a new or ambiguous `.h` file for C editing. A conditional
`extern "C"` wrapper still counts as C. Neovim checks the first 200 lines of a
`.h` file for C++ declarations such as a namespace, class or template. If the
guess is wrong, use `:setlocal filetype=cpp` or `:setlocal filetype=c`. This
changes editing behaviour and leaves the project's compiler command alone.

The `.cpp`, `.cc`, `.cxx`, `.hpp`, `.hh` and `.hxx` extensions select C++.
Both languages get Tree-sitter highlighting and folds. Neovim ships the C
parser and the config installs the C++ parser. C++ keeps its own indentation,
snippets and compiler settings.

## Make and CMake

Tree-sitter highlights and folds Makefiles, `.mk` files, `CMakeLists.txt` and
`.cmake` modules. CMake uses Tree-sitter indentation with two spaces per level.
A project's `.editorconfig` can change that width.

Make uses Neovim's native indentation, which inserts a literal tab for a
recipe. If your project sets `indent_style = space` for every file, give
Makefiles and `.mk` files an `indent_style = tab` exception.

Run Make, CMake, tests and programs in your terminal. Editing and saving a
build file leaves the build alone.

## Formatting

Conform runs Mason’s standalone `clang-format` on save. Toggle that behaviour
with `\f`. Press `Space c f` to format the buffer without writing it, even
when automatic formatting is off.

The nearest `.clang-format` or `_clang-format` controls C and C++ formatting.
With neither file, C uses [the fallback style](../lua/config/c/clang-format.yaml)
and C++ stays unchanged. The C style uses four spaces and a 100-column limit.
Function braces start on a new line, control braces stay attached, pointer
stars sit by the name, and include order stays intact.

If Conform reports an unavailable formatter, saving still works. Check
`:echo exepath('clang-format')` and reinstall it with `:MasonInstall clang-format`
if missing.

## Indenting C

While you type, native C indentation uses four spaces per level and expands
tabs. Case labels line up with the switch, their statements indent one level,
and cleanup labels start in the first column. Use `=` to reindent a selection.
Set `indent_style`, `indent_size` or `tab_width` in a project's `.editorconfig`
to override the typing defaults. Formatting on save has its own style settings.

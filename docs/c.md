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

## Memory and resource snippets

| Prefixes | Expansion |
| --- | --- |
| `malloc`, `calloc`, `realloc` | An allocation expression without a trailing semicolon |
| `mallocc`, `callocc`, `reallocc` | An allocation with a `NULL` check and an editable failure action |
| `openfd`, `closefd`, `fopenc` | Open or close a descriptor, or open a stream, and check for failure |
| `getopt` | Parse short options with a loop and a switch |
| `perror`, `errcheck`, `nullcheck` | Report an error or check a return value |
| `cleanup` | A cleanup label, release action and return statement |

Validate the count before allocating. It must be positive and the byte count
must fit in `size_t`. Use `reallocc` to keep the original pointer on failure.
It stores the result in a temporary pointer and assigns it back on success.

Add the required headers and adapt each failure action to your function.
Initialise resources before any jump to cleanup and release only what you
own. Pair descriptors with `close`, streams with `fclose` and allocations
with `free`. The descriptor and option snippets use POSIX APIs.

## Make and CMake

Tree-sitter highlights and folds Makefiles, `.mk` files, `CMakeLists.txt` and
`.cmake` modules. CMake uses Tree-sitter indentation with two spaces per level.
A project's `.editorconfig` can change that width.

Make uses Neovim's native indentation, which inserts a literal tab for a
recipe. If your project sets `indent_style = space` for every file, give
Makefiles and `.mk` files an `indent_style = tab` exception.

Run Make, CMake, tests and programs in your terminal. Editing and saving a
build file leaves the build alone.

# C development in Neovim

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

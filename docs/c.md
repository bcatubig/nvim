# C development in Neovim

## Make and CMake

Tree-sitter highlights and folds Makefiles, `.mk` files, `CMakeLists.txt` and
`.cmake` modules. CMake uses Tree-sitter indentation with two spaces per level.
A project's `.editorconfig` can change that width.

Make uses Neovim's native indentation, which inserts a literal tab for a
recipe. If your project sets `indent_style = space` for every file, give
Makefiles and `.mk` files an `indent_style = tab` exception.

Run Make, CMake, tests and programs in your terminal. Editing and saving a
build file leaves the build alone.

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
| `Space c h` | Switch between a source and its header |
| `\t` | Show or hide inlay hints such as argument names |

For a declaration, use `:lua vim.lsp.buf.declaration()` where supported.
Allow time for clangd to index a project before searching across files.

Use `Space c h` while clangd is attached to a C or C++ buffer. It can
find a matching file in a separate directory. If clangd can't identify a
counterpart, Neovim displays a message and leaves the current file open.

### Header insertion

In the completion menu, a `•` before a symbol means accepting it will also
add an include. Use `Ctrl-Space` to request completion, `Ctrl-N` and `Ctrl-P`
to browse, `Ctrl-Y` to accept and `Ctrl-E` to cancel. Stay in insert mode
while the edit is applied. Cancelling restores your text.

clangd uses Include What You Use by default. To keep completion from adding
headers in a project, put this in its `.clangd` file.

```yaml
Completion:
  HeaderInsertion: Never
```

## Source files and headers

Open a `.c` file or a new or ambiguous `.h` file for C editing. A conditional
`extern "C"` wrapper still counts as C. Neovim checks the first 200 lines of a
`.h` file for C++ declarations such as namespaces (including inline
namespaces), classes, templates, `using` aliases and scoped enums
(`enum class` or `enum struct`). Objective-C interfaces keep Neovim's
native detection. If the guess is wrong, use `:setlocal filetype=cpp` or
`:setlocal filetype=c`. This changes editing behaviour and leaves the
project's compiler command alone.

The `.C`, `.cpp`, `.cc`, `.cxx`, `.hpp`, `.hh` and `.hxx` extensions select C++.
Both languages get Tree-sitter highlighting and folds. Neovim ships the C
parser and the config installs the C++ parser. C++ keeps its own indentation,
snippets and compiler settings.

## Matching the build

For a small project, put one argument per line in `compile_flags.txt` at its
root. For example, `-Iinclude`, `-DDEBUG` and `-std=c23` on separate lines
apply to every source. Use a compilation database for per-file settings and
working directories.

clangd looks up the directory tree for `compile_commands.json`, including in
a conventional `build/` subdirectory. An existing database works regardless
of how the project generated it. Prepare one in a terminal.

- For Make, use a tool such as Bear to capture a full build with
  `bear -- make -B`. This runs Make and may rebuild every target.
- For CMake, use the Ninja or Makefiles generator with
  `cmake -S . -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON`.

For multiple builds, select the directory containing the intended database
in the project's `.clangd`. A relative path starts at the directory holding
that configuration. This selects `out/debug/compile_commands.json`.

```yaml
CompileFlags:
  CompilationDatabase: out/debug
```

Save the source and run `:!clangd --check=%:p:S` in Neovim. Look for
`Loaded compilation database from`, then `Compile command from CDB`.
Check the working directory in brackets, the language standard, defines
and include paths. A `Generic fallback command` means clangd couldn't use
a project command. Check the selected path, look for `Failed to load`
errors and verify that the database contains the intended source. clangd
doesn't search arbitrary build directories. Regenerate stale settings
in the terminal and restart clangd with `:lsp restart clangd`.

For a missing system header, first verify the compiler and SDK or development
headers are installed. For project headers, check relative include paths
against the command's working directory and prepare generated files in the
terminal. Neovim doesn't run a build or create a database or symlink.

## Diagnostics while editing

The extra compiler warnings, clang-tidy checks and strict include defaults
apply only to `.c` sources. Headers and C++ files retain clangd's own
behaviour. On macOS, clangd matches paths case-insensitively, so Neovim
uses a separate clangd client for uppercase `.C` files in a mixed project.
For C defaults, Neovim gives clangd a temporary copy of your user config.
The original stays in place. Restart clangd after changing policy files.

Neovim uses the automatically installed YAML parser to read conditional
rules in your clangd configuration. Before that parser is ready, or when
several rules for one setting have overlapping path exceptions, Neovim
may leave the setting to clangd across a broader set of files.

### Compiler warnings

Without compilation settings, Neovim adds `-Wall`, `-Wextra`, `-Wshadow`,
`-Wformat=2`, `-Wstrict-prototypes`, `-Wmissing-prototypes` and `-Wundef`.
An existing compilation database, `compile_flags.txt` or a `CompileFlags`
section in clangd configuration replaces that fallback. The standalone
`clangd --check` command above shows the base command before editor defaults.

To inspect the exact command used in the editor, open the LSP log with
`:lua vim.cmd.tabnew(vim.fn.fnameescape(vim.lsp.log.get_filename()))`.
Search for the latest `ASTWorker building file` entry for your source.
It includes the working directory and flags, including standalone warnings.

### clang-tidy

clangd runs selected checks in C sources and keeps its default strict filter
for fast checks. The installed version determines which checks run.

| Check | What it looks for |
| --- | --- |
| `bugprone-macro-parentheses` | Unprotected macro arguments or expressions |
| `bugprone-sizeof-expression` | Suspicious sizes in allocations and other expressions |
| `bugprone-suspicious-memset-usage` | Mistaken byte values or lengths |
| `cert-msc30-c` | Reliance on the weak randomness of `rand()` |
| `portability-simd-intrinsics` | Architecture-specific SIMD calls with portable alternatives |
| `readability-redundant-control-flow` | Unneeded jumps or returns |

A project `.clang-tidy` or `ClangTidy` section in an ancestor `.clangd` or
your clangd user config takes over check selection. Saving runs no separate
linter.

### Include diagnostics

clangd flags unused headers and declarations that come through another
header instead of a direct include. Press `Space c a` on a finding to
review the proposed removal or addition. Saving applies neither fix.

Use `// IWYU pragma: keep` on an intentional include. In an umbrella
header, use `// IWYU pragma: export` on the include that provides a public
declaration. To disable either warning in a project, set `UnusedIncludes`
or `MissingIncludes` to `None` under `Diagnostics` in `.clangd`.

## Analyzing a source

Save a `.c` file and run `:CAnalyze` for a deeper check with Clang Static
Analyzer. It follows paths through the code to find problems such as null
dereferences and leaks. You can keep editing while it runs. Use `:copen`
to see the results and `:cfirst`, `:cnext` or `:cprevious` to jump to them.
A clean run clears earlier findings. A failed run reports an error and
includes any available compiler diagnostics in quickfix.

Install the system `clang` with analyzer support on PATH, such as Apple
Clang from the Command Line Tools or the Linux distribution's Clang package.
Check `:echo exepath('clang')` and ensure Mason's clangd is available.
If analysis fails, inspect the compile command above and check that the
system Clang supports the requested dialect, target and headers.

Analysis uses the working directory and compilation inputs reported by
clangd, including include paths, defines, language standard and common
target flags. It never replays build commands, loads compiler plugins or
writes build outputs. If an unsupported compiler switch could affect
analysis, check the flag named in the error. The system Clang and clangd
may differ on compiler-specific extensions. Analysis never runs on save.

Both commands report a missing explicitly selected database. Check the
`CompilationDatabase` directory relative to its `.clangd` file. When clangd
falls back to standalone settings, Neovim uses the YAML parser and system
`grep` to check which conditional database selections apply.

Keep any `@response` files available relative to the compile command's
working directory. A missing file can change the language or hide code
behind a macro. Both commands report missing files, including those in
a command clangd borrows for a new source. If Neovim cannot verify that
command, regenerate the compilation database with the new source included.

Each clangd inspection and Clang analysis has a two-minute timeout.
Project analysis records a timeout as a failure and continues with the
remaining entries. For slow builds, increase the limit in milliseconds
with `:let g:c_analysis_timeout_ms = 300000` before rerunning.

For a universal build, select a build for each architecture in turn or
provide separate compilation entries. Analysis rejects a command with
multiple `-arch` flags because clangd can drop them all.

### Analyzing the selected build

Run `:CAnalyzeProject` from a saved C buffer. Both commands use the same
system Clang and clangd. Save the sources you want checked first. Project
analysis needs a valid `compile_commands.json` because `compile_flags.txt`
doesn't list the sources. Select a database as described above if clangd
can't find it or reports the wrong build.

The command checks each compilation entry in that database, even where
a nested directory has a different build. A source compiled for several
targets is checked with each target's settings. Neovim gives clangd one
entry at a time in a temporary directory outside the project. Analysis
skips C++ inputs, including `.c` files compiled as C++. A missing generated
C++ source is skipped when its language is clear from the command or suffix.
An explicit `-x c` takes precedence over a C++ suffix. Progress notifications
identify the current source.

Partial results mean some sources failed. Quickfix keeps the findings and
available compiler errors. If all sources fail, inspect the first error
in the notification and check the database paths and compiler options
before rerunning.

## C snippets

Use `Space s i` or `Ctrl-G s` in insert mode to search and preview snippets.
Press Enter to insert one, or type its prefix and press `Ctrl-J` in insert mode.
Move between fields with `Ctrl-L` and `Ctrl-H`. These C snippets take precedence
over matching friendly-snippets entries. Other snippets stay available.

- `main` takes command-line arguments. Replace the two unused-argument casts
  with your code. Use `mainn` for `int main(void)`.
- `static_assert` inserts a C17 `_Static_assert` with an editable condition
  and message.
- `guard` turns `net-io.h` into `NET_IO_H`. A leading digit or punctuation
  gets a `HEADER_` prefix. Type an optional project prefix in the first field
  and edit the derived name in the second. The test, definition and closing
  comment stay linked. The original `#once` snippet is also available.
- `externc` wraps declarations for a C API that C++ code will call. Put it
  inside the include guard, around the declarations that need C linkage.

### Memory and resources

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

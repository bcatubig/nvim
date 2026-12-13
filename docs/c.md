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

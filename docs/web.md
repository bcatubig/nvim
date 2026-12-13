# Editing web files

In an HTML file, type `ul>li.item*3` in Insert mode. The completion menu
offers the Emmet expansion as you type, as VS Code does. Press `Tab` to
select it and `Enter` to accept it. Emmet expands the abbreviation into a
list with three items. Press `Tab` to move through the editable fields.

| Keys | Action |
| --- | --- |
| `Tab`, then `Enter` in the completion menu | Expand an Emmet abbreviation such as `ul>li.item*3` or `df` |
| `Ctrl-g s` in Insert mode | Search snippets for the language under the cursor |
| `Tab` and `Shift-Tab` | Move between snippet fields |
| `ix` and `ax` | Select inside or around an element or brace block, for example `yix` |
| `Space c f` | Format with Prettier |
| `\f` | Toggle formatting on save |
| `Space c a` | Show code actions, including available lint fixes |

## Tools and project settings

Use Node.js 24 or newer with npm. On first launch, allow time for Mason and
Tree-sitter to install the tools and parsers. Reopen files loaded before
their parsers finished installing.

- JavaScript, JSX, TypeScript and TSX use TypeScript 7's native language
  server (`tsc --lsp`). A compatible project compiler takes precedence.
  Projects on older versions use Mason's native compiler for editing.
  Add `// @ts-check` to a JavaScript file or enable `checkJs` in your project
  for type diagnostics.
- The project's Prettier takes precedence. ESLint and Stylelint activate for
  configured projects. Saving formats without applying lint fixes.
- Tailwind support looks for a Tailwind config or a declared dependency.
  Inline swatches use the colors reported by the language servers.
- HTML, JSX and TSX automatically close tags and rename matching tags.
  Web templates such as `index.html.j2` retain their Jinja filetype.
  They use the embedded parsers for highlighting and editing. Format-on-save,
  Emmet and automatic tag edits stay off for these templates.
- Less uses Neovim's syntax highlighting, CSS language tooling, Emmet and
  Prettier. The Tree-sitter block selections require a supported parser.

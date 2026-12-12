# Editing web files

Open a saved HTML file and press `Space w p` to preview it in your default
browser. Save the HTML, a script, or a stylesheet in the same site to reload
the page. Press `Space w s` when you're done.

| Keys | Action |
| --- | --- |
| `Ctrl-g e` in Insert mode | Expand an Emmet abbreviation such as `ul>li.item*3` or `df` |
| `Ctrl-g s` in Insert mode | Search snippets for the language under the cursor |
| `Tab` and `Shift-Tab` | Move between snippet fields |
| `ix` and `ax` | Select inside or around an element or brace block, for example `yix` |
| `Space c f` | Format with Prettier |
| `\f` | Toggle formatting on save |
| `Space c a` | Show code actions, including available lint fixes |
| `Space r r` | Run the saved script in a terminal split |
| `Space d b` | Toggle a breakpoint |
| `Space d c` | Choose a debug target or continue execution |
| `Space d q` | Stop debugging |

## Preview and debug a site

`:WebPreview` searches upward for the nearest `index.html` within the repository.
It falls back to the current file's directory. Use `:WebPreview ./public` to
select the document root yourself. The server opens the current HTML page
under that root, or its index when invoked from a script or stylesheet.

One preview runs at a time on a free loopback port. Choose a directory
containing public assets. Other local applications can read served files.
`:WebPreviewRestart` reopens the same page. `:WebPreviewStop` and quitting
Neovim both stop the server.

Set a breakpoint in a script and choose **Debug web preview in Chrome**.
For a framework project, start its development server separately and choose
**Launch Chrome at URL**. Both targets use a separate Chrome profile.

## Tools and project settings

Use Node.js 24 or newer with npm. On first launch, allow time for Mason
and Tree-sitter to install the tools and parsers. Neovim installs Emmet,
tsx and mrmime under its own data directory. Reopen files that were loaded
before their parsers finished installing.

- JavaScript runs with Node. TypeScript runs with project-local tsx when
  available, otherwise with Neovim's copy. JSX and TSX execution requires
  a project-local tsx and a script that can run outside the browser.
- JavaScript, JSX, TypeScript and TSX use TypeScript 7's native language
  server (`tsc --lsp`). A compatible project compiler takes precedence.
  Projects on older versions use Mason's native compiler for editing.
  Add `// @ts-check` to a JavaScript file or enable `checkJs` in your project
  for type diagnostics. Running a script with tsx skips type checking.
- The project's Prettier takes precedence. ESLint and Stylelint activate for
  configured projects. Saving formats without applying lint fixes.
- Tailwind support looks for a Tailwind config or a declared dependency.
  Inline swatches use the colors reported by the language servers.
- HTML, JSX and TSX automatically close tags and rename matching tags.
  Web templates such as `index.html.j2` retain their Jinja filetype.
  They use the embedded parsers for highlighting and editing. Format-on-save,
  automatic tag edits and preview stay off for these templates.
- Less uses Neovim's syntax highlighting, CSS language tooling, Emmet and
  Prettier. The Tree-sitter block selections require a supported parser.

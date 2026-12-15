# Editing YAML

Open a `.yaml` or `.yml` file. `yaml-language-server` completes keys and
values as you type, shows documentation with `K` and marks mistakes while you
edit. Saving formats the file with Prettier and, in a project that has
yamllint rules, checks it with yamllint.

Mason installs `yaml-language-server`, yamllint and Prettier. Install Node.js
24 or newer with npm for the language server and Prettier, and `python3` with
its virtual environment module for yamllint. Use `:Mason` to check
installation progress. Neovim enables the language server when its install
is ready. Until then, and wherever a tool can't be installed, the file opens,
edits and saves as usual without it.

## Which files this covers

This guide covers every YAML file that isn't one of these.

- Ansible files have the filetype `yaml.ansible`, with the Ansible language
  server and ansible-lint in place of the tools here. A YAML file is Ansible
  when a directory above it holds `ansible.cfg`, or when it is in
  `playbooks/`, `group_vars/`, `host_vars/` or one of a role's `tasks/`,
  `handlers/`, `defaults/`, `vars/` and `meta/` folders.
- GitHub Actions workflows and action metadata have their own language
  server and checks. See [Editing GitHub Actions](github-actions.md).

Use `:set filetype?` to see what a file was taken for. Ordinary YAML says
`yaml`.

One language server runs for each Git repository and serves all its YAML
files. Files outside a repository share one.

## Schemas

A schema tells the language server which keys and values a file may have.
It decides the completion, the documentation and most of the diagnostics.
The server looks for one in this order and uses the first it finds.

1. A declaration in the file. Put it in a comment, usually on the first
   line. The address is a URL or a path relative to the file.

   ```yaml
   # yaml-language-server: $schema=https://json.schemastore.org/kustomization.json
   ```

2. A mapping in this config. Add `schemas` beside `schemaStore` in
   `after/lsp/yamlls.lua`, with the schema's address on the left and the
   files it applies to on the right. A relative address starts at the
   repository.

   ```lua
   schemas = { ['./schemas/app.json'] = 'config/*.yaml' },
   ```

3. The SchemaStore catalog, which matches well-known file names such as
   `docker-compose.yml`, `.gitlab-ci.yml`, `.pre-commit-config.yaml` and
   Helm's `Chart.yaml`.

A file that matches nothing has no schema. It still gets syntax checking,
and completion offers nothing.

The catalog leaves out the GitHub Action schema, because it would claim
every file named `action.yml`. An `action.yml` that isn't an action therefore
has no schema unless you give it one in either of the first two ways.

### Without a network

The catalog's list of file names comes with the SchemaStore.nvim plugin and
needs no network. The schemas themselves do. The language server fetches a
schema when a file that uses it is opened.

When a schema can't be fetched, a diagnostic at the top of the file says
`Unable to load schema from` and the address. Syntax errors are still
reported. Completion, documentation and the schema's own diagnostics return
once the schema can be loaded. Restart the server with
`:lsp restart yamlls` to have it try again. Editing, formatting and saving
never wait for a schema.

## Formatting and linting

Saving formats the file with Prettier. A project's own Prettier in
`node_modules` takes precedence over Mason's, and the project's Prettier
settings apply. Press `Space c f` to format without saving. Use `\f` to
toggle formatting on save. If Prettier is missing or fails, for example on
a syntax error, the file is saved as it is. The language server's own
formatter is off.

Saving also runs yamllint, but only in a project that configures it. Neovim
looks for `.yamllint`, `.yamllint.yaml` or `.yamllint.yml` in the file's
directory and each directory above it, up to the top of the Git repository,
and runs yamllint from the directory of the first one it finds. Ignore
patterns in that file apply. A configuration in your home directory or in
`YAMLLINT_CONFIG_FILE` doesn't count: without a project file nothing runs
and nothing is reported.

yamllint findings carry the name `yamllint` and their rule, such as
`truthy`. They describe the file as it was last saved. A fix shows after
the next save. Rapid saves share one run. Linting stays on while formatting
on save is off. Ansible files are never checked with yamllint.

## Keys

| Keys | Action |
| --- | --- |
| `K` | Show the schema's documentation for a key or value |
| `Ctrl-Space` in Insert mode | Request completion |
| `gd` on an alias such as `*defaults` | Jump to its anchor |
| `gO` | List the keys of the file |
| `Ctrl-w d` | Show the diagnostics of the line |
| `]d`, `[d` | Jump to the next or previous diagnostic |
| `Space s d` | List diagnostics across files |
| `Space c f` | Format with Prettier |
| `\f` | Toggle formatting on save |
| `Space s i`, or `Ctrl-g s` in Insert mode | Search snippets |
| `Tab` and `Shift-Tab` | Move between snippet fields |

## Snippets

Ordinary YAML has the snippet collection's Kubernetes and Docker Compose
snippets, such as `k-deployment` and `docker-compose`, beside the global
ones. Type a prefix and pick it from the completion menu, or search by
description with `Space s i`. Ansible files, workflows and actions don't get
these.

## What isn't supported

- Kubernetes manifests have no fixed file name, so the catalog doesn't match
  them. Declare a schema in the file or add a mapping.
- Helm templates below `templates/` are opened as ordinary YAML. The
  template syntax isn't understood, and Prettier rewrites `{{ .Value }}` as
  `{ { .Value } }` when it formats. Turn formatting on save off with `\f`
  before saving one.
- There are no dedicated tools for Kubernetes, Helm, Compose or GitLab CI
  beyond the schema that the catalog gives a file.
- yamllint runs on save only, never while typing, and never without a
  project configuration.
- There is no per-project file for schema mappings. They live in this
  config.

## Troubleshooting

- No completion or documentation. Check `:set filetype?`, then
  `:checkhealth vim.lsp` for an attached `yamlls` and
  `:echo exepath('yaml-language-server')` for the Mason executable. Without
  npm, Mason skips the server.
- The server is attached and completion is still empty. The file has no
  schema. Declare one or add a mapping.
- `Unable to load schema` at the top of the file. The schema's address
  can't be reached. See [Without a network](#without-a-network).
- The wrong schema applies. A declaration in the file overrides everything
  else.
- No yamllint findings. Check that the project has one of the three
  configuration files at or above the file and inside the repository, and
  that `:echo exepath('yamllint')` finds the program. Without `python3`,
  Mason skips it. A message that starts with `yamllint:` says why a run
  failed, for example a configuration that yamllint couldn't read.
- A file below `ansible.cfg` gets Ansible tooling. That is intended. Use
  `:set filetype=yaml` for a single file that isn't Ansible. The choice
  lasts until the file is opened again.

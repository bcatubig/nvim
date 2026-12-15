# Editing GitHub Actions

Open a workflow in `.github/workflows/` or an `action.yml`. GitHub's own
language server completes keys, values and the contexts inside `${{ }}`,
shows documentation with `K` and marks mistakes while you edit. Saving
formats the file with Prettier and has actionlint check every workflow of
the repository, so a change to an action or a reusable workflow shows up in
the workflows that use it.

Mason installs GitHub's language server, actionlint, ShellCheck, yamllint
and Prettier. Install Node.js 24 or newer with npm for the language server
and Prettier, and `python3` with its virtual environment module for
yamllint. actionlint and ShellCheck need nothing else. The two parsers that
colour expressions are built with a C compiler on first launch. Use `:Mason`
to check installation progress. Nothing here signs in to GitHub or asks for
a token.

A missing tool never stops a file from opening or saving. Neovim enables the
language server when its install is ready, and the checks on save use
actionlint and ShellCheck from the first save after they are installed.

## Which files are workflows and actions

| File | Taken for | Filetype |
| --- | --- | --- |
| A `.yml` or `.yaml` file directly in `.github/workflows/` | A workflow, reusable ones included | `yaml.ghworkflow` |
| `action.yml` or `action.yaml` at the top of a repository or below `.github/actions/` | Action metadata | `yaml.ghaction` |
| `action.yml` or `action.yaml` anywhere else, with a top-level `runs:` that has `using:` below it | Action metadata | `yaml.ghaction` |

In the first two places the name is enough, so a new, empty file is
recognised before its first save. Anywhere else the text decides. Neovim
looks at it when the file is opened, saved or renamed, and not while you
type. A new `tools/build/action.yml` therefore becomes an action when you
first save it with `runs:` and `using:` in it. Text that isn't valid YAML
at that moment decides nothing, and the file stays what it was.

Saving and renaming work in both directions. A buffer that is saved or
renamed into one of these places becomes a workflow or an action. One that
is renamed out of them stops being one: a workflow renamed to `ci.yml.off`
is ordinary YAML again, without GitHub's language server and without its
actionlint findings.

Both filetypes are YAML to Neovim, with the same highlighting, folds,
comments and indentation. Files in a subfolder of `.github/workflows/` are
ordinary YAML, as GitHub doesn't run them. See [Editing YAML](yaml.md) for
those.

These rules come before the ones for Ansible. A workflow or an action below
`ansible.cfg` is a workflow or an action, and every other file there stays
Ansible. A playbook or task file that is named `action.yml` and sits at the
top of a repository is taken for an action. Give it its filetype by hand.

To overrule the detection for one file, use `:set filetype=yaml.ghworkflow`,
`:set filetype=yaml.ghaction`, `:set filetype=yaml.ansible` or
`:set filetype=yaml`. The choice outlasts saving and renaming, and ends when
the file is opened again with `:edit`. Only a choice for or against a
workflow or an action is kept in this way. A file that is neither, whatever
filetype you gave it, becomes one when it is saved or renamed into one of
the places above.

## Language server

GitHub's language server attaches to workflows and action metadata. One
server runs for each repository, and a linked worktree counts as a
repository of its own. It gives completion, documentation and diagnostics
for the workflow and action syntax and for expressions. With inlay hints on
(`\t`), a `cron` schedule is followed by what it means, such as
`Runs at 03:00, only on Monday`.

The server runs without a GitHub account and is told nothing about the
repository. So it knows nothing that it would have to ask GitHub for, and
doesn't read the repository's other files. See
[Known limits](#known-limits).

## Checks on save

Saving a workflow or an action starts one actionlint run for the whole
repository. The findings go to the workflows they are in, whether those are
open or not. Use `Space s d` to see them across files. A run that finds
nothing clears what the run before it found.

- A repository is the nearest directory above the file with `.git` in it.
  The run needs at least one workflow below `.github/workflows/`. Without
  one, or outside a repository, nothing runs.
- Files saved together or shortly after one another share one run.
- actionlint reads the repository's `.github/actionlint.yaml`.
- Findings carry the name `actionlint` and its rule, such as `action`,
  `workflow-call`, `expression` or `shellcheck`. What actionlint itself
  finds is shown as an error. What ShellCheck finds keeps ShellCheck's
  level.
- actionlint passes the scripts of workflow steps to ShellCheck. For a
  script written as a block (`run: |`), a finding is on the line and column
  of the script it is about. For a script on the line of `run:`, a folded
  block (`run: >`) or a block with an indentation indicator (`run: |2`), it
  is on the `run` key, and the message gives the place within the script.
- If a run fails, a message says `actionlint (<repository>) failed` with
  the reason, and the earlier findings stay. A missing actionlint is silent.

yamllint also runs on save, in a project that configures it, as described
in [Editing YAML](yaml.md#formatting-and-linting). Prettier formats on
save, `Space c f` formats without saving and `\f` toggles formatting on
save. All the checks stay on while formatting on save is off.

## Expressions and scripts

Expressions are coloured wherever they are written inside `${{ }}`: in
plain and quoted values, in blocks over several lines and inside scripts.
The condition of a job or a step written without the braces, such as
`if: github.ref == 'refs/heads/main'`, is coloured too. The text around an
expression keeps its YAML or shell colours. Other YAML, Ansible files and
YAML blocks in Markdown are untouched.

Scripts in `run:` are highlighted as Bash.

Two Tree-sitter grammars read the expressions. Neither is on
nvim-treesitter's own list, so this config names the source and pins the
revision it was tested with, on Neovim 0.13.0.

| Parser | Reads | Source | Tested revision |
| --- | --- | --- | --- |
| `ghactions` | Everything inside `${{ }}` | `rmuir/tree-sitter-ghactions` | `7a9cf6e0b4276fda6b28ee5c0261fad2bc25e5c8` (parser and queries of release v0.2.5) |
| `gh_actions_expressions` | An `if:` condition without braces | `Hdoc1509/tree-sitter-gh-actions-expressions` | `823a5876dcf3a1f5aa8cf9df2ac69eea6e8d7068` (release v0.5.1) |

The grammars bring rules of their own for the text inside three functions,
and each colours only where the parser for that text is installed. The JSON
in `fromJSON('…')` is coloured as JSON, whose parser this config installs.
The patterns in `hashFiles('…')` in a condition without braces and the
first argument of `format('…')` inside `${{ }}` would need the `gitignore`
and `nim_format_string` parsers, which it doesn't install.

## Snippets

Type a prefix and pick the snippet from the completion menu, or search by
description with `Space s i`, or `Ctrl-g s` in Insert mode. `Tab` and
`Shift-Tab` move between the fields. The snippets give structure only. They
name no action and no version.

| In | Prefixes |
| --- | --- |
| Workflows | `workflow`, `job`, `jobcall`, `step`, `stepenv`, `matrix`, `onpr`, `ondispatch`, `onschedule`, `oncall`, `concurrency`, `permissions` |
| Actions | `composite`, `javascript`, `docker`, `input`, `output`, `step`, `stepenv` |
| Both | `uses`, `expression` |

`step` is a job step in a workflow and a composite step with `shell:` in an
action. `stepenv` passes an expression to a script through an environment
variable instead of writing it into the script. `jobcall` calls a reusable
workflow and `oncall` makes a workflow reusable.

Workflows and actions leave out the collection's Kubernetes and Compose
snippets. The global snippets stay, and a script has the shell snippets.

## Keys

| Keys | Action |
| --- | --- |
| `K` | Show documentation for a key, value or context |
| `Ctrl-Space` in Insert mode | Request completion |
| `\t` | Show or hide inlay hints, such as the meaning of a `cron` schedule |
| `Ctrl-w d` | Show the diagnostics of the line |
| `]d`, `[d` | Jump to the next or previous diagnostic |
| `Space s d` | List diagnostics across files, unopened workflows included |
| `Space c f` | Format with Prettier |
| `\f` | Toggle formatting on save |
| `Space s i`, or `Ctrl-g s` in Insert mode | Search snippets |
| `Space s g`, `Space s f` | Search the repository for where an action or workflow is used, or find it by name |

## Known limits

Inputs and callers:

- The inputs of an action or a reusable workflow are not completed while
  you type under `with:`, and a wrong one is not marked until you save.
  For a local action or reusable workflow, the language server would have
  to read its file, and it is given no information about the repository.
  For an action from GitHub it would need a GitHub account. actionlint
  checks them at save: for local actions and reusable workflows from their
  files, and for the widely used actions whose inputs it knows, such as
  `actions/checkout`.
- A workflow with unsaved changes is skipped when a run ends, without a
  message, and keeps the findings it had. It is checked at its next save.
  If you undo the changes instead of saving, the old findings stay until
  the next save in the repository.
- The language server and actionlint can report one mistake twice, once
  each. Neither is hidden.
- What is wrong with an action shows in the workflows that use it, at
  `uses:` or `with:`, and never in the action file. An action that no
  workflow of the repository uses gets no findings from actionlint.
- In action metadata the language server checks the structure. It doesn't
  report a reference to an input that the action doesn't declare.
- A change to `.github/actionlint.yaml` takes effect at the next save of a
  workflow or an action.

Scripts:

- Scripts are highlighted as Bash whatever their `shell:` is, so a Python
  or PowerShell script is coloured as if it were Bash.
- ShellCheck sees only the scripts of workflow steps that run in `bash` or
  `sh`. Scripts in the steps of a composite action are not checked.
- A project's `.shellcheckrc` isn't read, because actionlint runs
  ShellCheck without it.
- Python steps (`shell: python`) are linted only when `pyflakes` is already
  on PATH. Mason doesn't install it.
- In a script that contains `${{ }}`, Bash still reads the braces in its
  own way, and words after `}}` can get colours they wouldn't otherwise
  have. The expression itself is coloured correctly.

Expressions:

- The two parsers name their colours differently. In this config's colour
  scheme a context such as `github` or `inputs` is blue inside `${{ }}` and
  yellow in a condition without braces. Properties, functions, operators,
  strings and numbers look the same in both.
- A condition without braces is coloured only as the unquoted value of
  the `if` of a job or of a step. A quoted condition (`if: "success()"`),
  one in a block (`if: |`) and the `pre-if` and `post-if` of an action stay
  strings. So does a key named `if` anywhere else, such as an input under
  `with:`.
- In a condition without braces some parts stay uncoloured: a name of one
  letter (`steps.x`), a property after a call (`fromJSON(…).include`), a
  computed index (`matrix[github.job]`) and a negative number. Inside
  `${{ }}` all of these are coloured.

Recognition:

- An `action.yml` outside the two conventional places is recognised only
  when `runs:` and `using:` are written as a block. `runs: { using: … }`
  and quoted keys aren't. It also needs the YAML parser, so on a new
  machine such a file is ordinary YAML until that parser is built.
- The language server goes by the file's name, not its filetype. A file
  set to `yaml.ghaction` by hand that isn't named `action.yml` or
  `action.yaml` is checked as a workflow.
- A workflow kept outside `.github/workflows/` and set to
  `yaml.ghworkflow` by hand gets the language server. actionlint doesn't
  check it. Workflows of other forges, such as those in
  `.forgejo/workflows/`, are ordinary YAML.

Not part of this config: running workflows, anything that needs a GitHub
account, jumping from `uses:` to an action with `gd`, and snippets for
specific actions.

## Troubleshooting

- The file isn't taken for a workflow or an action. Check
  `:set filetype?` against the table above. An `action.yml` outside the
  conventional places needs `runs:` with `using:` and a save.
- No completion or documentation. Check `:checkhealth vim.lsp` for an
  attached `gh_actions_ls` and `:echo exepath('gh-actions-language-server')`
  for the Mason executable. Without npm, Mason skips the server.
- No actionlint findings after a save. The file must be inside a Git
  repository that has a workflow below `.github/workflows/`. Check
  `:echo exepath('actionlint')`, and `Space n` for a message that the run
  failed. A workflow that had unsaved changes when the run ended is checked
  at its next save.
- No ShellCheck findings. Check `:echo exepath('shellcheck')`, the step's
  shell, and that the script is in a workflow rather than a composite
  action.
- Expressions have no colours in a file that was open during the first
  launch. The parsers were still being built. Open the file again with
  `:edit`.
- Expressions have no colours after a restart, and the rest of the file is
  coloured. A parser is half installed, which neither a restart nor
  `:TSUpdate` repairs. Run `:TSInstall! ghactions gh_actions_expressions`.
- The same mistake is listed twice. The language server and actionlint
  both found it.

# Editing Terraform

Open a new or existing `.tf` file. Use `K` on a name to see hover information
from `terraform-ls` and `gd` on a reference to jump to its definition.

Mason installs `terraform-ls`, TFLint and Prettier. Install Node.js 24 or
newer with npm for Prettier. Put HashiCorp's `terraform` on PATH for HCL
formatting and provider schemas, optionally through your project version
manager. Use `:Mason` to check installation progress.

## Formatting and linting

Save a source, variables, test or mock file to format it and run TFLint for
its module. Rapid saves share one lint run. Use `Space s d` to see diagnostics
across files. A clean run clears the module's findings.

Nested examples have their own working directories. TFLint uses the nearest
`.tflint.hcl` from the module up to the Git root. Saving works the same before
and after initialization. Run initialization, validation, scans, lint plugin
installation and fixes separately in your terminal.

Press `Space c f` to format the current buffer without saving. Use `\f` to toggle
formatting on save. Linting stays on. Conform runs `terraform fmt` in the module
directory for Terraform HCL and uses Prettier for JSON. Neither formatting
shortcut nor save reformats downloaded modules, the dependency lock file,
TFLint settings or unrelated HCL such as Terragrunt configuration.

If a syntax error prevents provider completions from loading in a module with
a lock file, correct it and save. Neovim retries `terraform providers` on save
until it succeeds, then asks the language server to refresh the schemas.

The usual `\c`, `\i`, `\l`, `\r` and `\s` keys toggle the cursor line, ignore case,
list characters, relative numbers and spelling. Use `\t` to toggle inlay hints.

## Navigation and editing

| Keys | Action |
| --- | --- |
| `Space s f`, `Space s g` | Find files by path or grep the project with Telescope |
| `gO`, `gW` | List symbols in the current file or search workspace symbols |
| `K`, `gd`, `Space c R` | Show hover information, go to a definition or list references |
| `ix`, `ax` | Select inside or around the nearest block |
| `iR`, `aR` | Select inside or around the top-level declaration |
| `iA`, `aA` | Select an attribute value or the whole assignment |
| `[x`, `]x` | Jump to the previous or next block |
| `[X`, `]X` | Jump to the previous or next top-level declaration |

For example, use `ciA` to change a value, `dax` to delete a nested block and
`yaR` to copy the enclosing resource. The text objects and block motions
work on HCL syntax. Symbol lists and hover depend on language server support.

## Editing tests and mocks

Open `.tftest.hcl` and `.tfmock.hcl` files to edit them with HCL highlighting
and `terraform fmt`. Their JSON equivalents use JSON highlighting and
Prettier. Saving either format schedules TFLint for the module. Files directly
inside `tests/` belong to the parent module.

Use `Space s f` to find a test file by name or `Space s g` to search for a
run block such as `run "example"`. Run tests from a terminal or CI.
Opening, editing and saving these files never starts a test.

## Sensitive files

Variable files and backend configuration retain undo while open, with
persistent undo disabled. Recognized state files, backups and saved plans
open read-only and unlisted. Neovim hides binary plan contents and skips
visit tracking for state and plan buffers. Close those windows before saving
a project session. These precautions do not clear existing history, registers or
external logs.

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
and after initialization.

Press `Space c f` to format the current buffer without saving. Use `\f` to toggle
formatting on save. Linting stays on. Conform runs `terraform fmt` in the module
directory for Terraform HCL and uses Prettier for JSON. Neither formatting
shortcut nor save reformats downloaded modules, the dependency lock file,
TFLint settings or unrelated HCL such as Terragrunt configuration.

If a syntax error prevents provider completions from loading in a module with
a lock file, correct it and save. Neovim retries `terraform providers` on save
until it succeeds, then asks the language server to refresh the schemas.

## Navigation and editing

| Keys | Action |
| --- | --- |
| `ix`, `ax` | Select inside or around the nearest block |
| `iR`, `aR` | Select inside or around the top-level declaration |
| `iA`, `aA` | Select an attribute value or the whole assignment |

For example, use `ciA` to change a value, `dax` to delete a nested block and
`yaR` to copy the enclosing resource. The text objects work on HCL syntax.

## Editing tests and mocks

Open `.tftest.hcl` and `.tfmock.hcl` files to edit them with HCL highlighting
and `terraform fmt`. Their JSON equivalents use JSON highlighting and
Prettier. Saving either format schedules TFLint for the module. Files directly
inside `tests/` belong to the parent module.

Use `Space s f` to find a test file by name or `Space s g` to search for a
run block such as `run "example"`.

## Sensitive files

Variable files and backend configuration retain undo while open, with
persistent undo disabled. Recognized state files, backups and saved plans
open read-only and unlisted. Neovim hides binary plan contents and skips
visit tracking for state and plan buffers. Close those windows before saving
a project session. These precautions do not clear existing history, registers or
external logs.

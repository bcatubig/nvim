# Editing Terraform

Open a `.tf` file, including an empty one. Press `\a` to browse the module,
`\M` to find another module in the checkout, and `Space c d` on a resource to
read its documentation. Use `K` for the language server's hover information.

Mason installs `terraform-ls`, TFLint, Trivy and Prettier. Install Node.js 24
or newer with npm for Prettier. Put HashiCorp's `terraform` on PATH for HCL
formatting and provider schemas, optionally through your project version
manager. Use `:Mason` to check installation progress.

## Checks and setup

Saving formats the buffer and schedules linting. Validation also runs on save
when a module has a `.terraform/` directory or initialization succeeded in
this session. A checked-in lock file alone doesn't trigger validation.
Use `Space s d` to see diagnostics across files.

Commands run in the current file's module. Nested examples have their own
working directories. TFLint looks for the closest `.tflint.hcl` up to the
Git root. Trivy uses the same search for `trivy.yaml` and `.trivyignore`.

| Keys | Command | Action |
| --- | --- | --- |
| `\i` | `:TerraformInit` | Initialize with `-backend=false`, refresh schemas and validate |
| `\I` | `:TerraformInitBackend` | Initialize with the configured backend |
| `\r` | `:TerraformReload` | Ask the language server to reload provider schemas |
| `\l` | `:TerraformLint` | Run TFLint |
| `\L` | `:TerraformLintInit` | Install the project's TFLint plugins |
| `\F` | `:TerraformLintFix` | Apply supported TFLint fixes to saved files |
| `\v` | `:TerraformValidate` | Validate the saved module |
| `\s` | `:TerraformScan` | Run Trivy's Terraform checks |
| `\c` | `:TerraformCheck` | Lint, validate and scan without running tests |

Both initialization commands can download modules and providers and update
`.terraform.lock.hcl`. They run only on request. Review fixes in your Git diff.

The usual `\f` and `\t` toggles still control automatic formatting and inlay
hints. In Terraform buffers, use `\uc`, `\ui`, `\ul`, `\ur` and `\us` to toggle
cursor line, ignore case, list characters, relative numbers and spelling.

## Navigation and editing

| Keys | Action |
| --- | --- |
| `\a`, `\R`, `\V`, `\o`, `\m` | Find declarations, resources and data sources, variables, outputs or module calls |
| `\T`, `\M` | Find test files and run blocks, or browse module roots |
| `Space c d`, `Space c D` | Read documentation in Neovim or open it in the browser |
| `ix`, `ax` | Select inside or around the nearest block |
| `iR`, `aR` | Select inside or around the top-level declaration |
| `iA`, `aA` | Select an attribute value or the whole assignment |
| `[x`, `]x` | Jump to the previous or next block |
| `[X`, `]X` | Jump to the previous or next top-level declaration |

For example, use `ciA` to change a value, `dax` to delete a nested block and
`yaR` to copy the enclosing resource. Picker results include unsaved changes.
Documentation requests use public Registry identifiers or language reference
paths and are cached in memory. Provider lookups read HCL and JSON declarations
and prefer the lock file version. For private providers, the shortcut opens
the language reference instead.

## Editing tests and mocks

Open `.tftest.hcl` and `.tfmock.hcl` files to edit them with HCL highlighting
and `terraform fmt`. Their JSON equivalents use JSON highlighting and
Prettier. Saving either format schedules TFLint for the module. Files directly
inside `tests/` belong to the parent module.

Use `\T` to jump to a test file or run block. Run tests from a terminal or CI.
Opening, editing and saving these files never starts a test.

## Sensitive files

Variable files and backend configuration retain undo while open, with
persistent undo disabled. Recognized state files, backups and saved plans
open read-only and unlisted. Close those windows before saving a project
session. These precautions do not clear existing history, registers or
external logs.

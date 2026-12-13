# Editing Terraform

Open a `.tf` file, including an empty one. Press `\a` to browse the module,
`\M` to find another module in the checkout, and `Space c d` on a resource to
read its documentation. Use `K` for the language server's hover information.

Mason installs `terraform-ls`, TFLint and Trivy. Supply HashiCorp's `terraform`
on PATH, optionally through your project version manager. Use `:Mason` to check
installation progress.

## Checks and setup

Saving formats the buffer and schedules linting. Validation also runs on save
when a module has a `.terraform/` directory or initialization succeeded in
this session. A checked-in lock file alone doesn't trigger validation.
Use `Space s d` to see diagnostics across files.

Commands run in the current file's module. A test in `tests/` belongs to the
parent module. Nested examples have their own working directories. TFLint
looks for the closest `.tflint.hcl` up to the Git root. Trivy uses the same
search for `trivy.yaml` and `.trivyignore`.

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

## Tests

**Terraform tests can create real infrastructure.** Read the file before
running it. The nearest test shortcut runs the entire containing file.
A run without a `command` defaults to apply. Neovim asks for confirmation
unless it identifies only explicit plans or can verify provider mocking.
Ambiguous JSON, including duplicate keys, requires confirmation. A plan can
still read data from providers.

Selecting `tests/` in the summary runs its files together, excluding tests
in the module root. The module shortcut includes both locations. Rerunning
either scope checks the saved files again before passing their paths to
Terraform.

| Keys | Action |
| --- | --- |
| `Space t t`, `Space t f` | Run the containing test file |
| `Space t p` | Run the module's tests |
| `Space t l` | Recheck and rerun the previous scope |
| `Space t s`, `Space t o` | Toggle the summary or inspect output |
| `Space t x` | Request interruption and allow Terraform to clean up |

Keep Neovim open until cleanup finishes. Check the output for resources that
Terraform could not remove. Use the terminal or CI for deployment and state
operations.

## Sensitive files

Variable files and backend configuration retain undo while open, with
persistent undo disabled. Recognized state files, backups and saved plans
open read-only and unlisted. Close those windows before saving a project
session. These precautions do not clear existing history, registers or
external logs.

# Working with Git

Neovim shows what changed in the file you are editing, who last changed a
line, and the parts of a merge conflict. Everything else happens in lazygit,
which opens in a floating window: staging, committing, branches, the history
of a line and the view of a commit.

| Keys | Action |
| --- | --- |
| `Space g g` | Open lazygit for the repository of the current file |
| `Space g s` | Open lazygit on the history of the current line, or of the selected lines |
| `Space g b` | Show who last changed the current line. Press it again to open that commit in lazygit |
| `Space g o` | Toggle an overlay that shows the text Git has for changed lines |
| `]h` and `[h` | Jump to the next or previous changed hunk |
| `]x` and `[x` | Jump to the next or previous conflict marker |
| `Space g c c` | Resolve the conflict under the cursor: keep the current part |
| `Space g c i` | Keep the incoming part |
| `Space g c b` | Keep both, current first |
| `Space g c a` | Keep the ancestor part, which the `diff3` and `zdiff3` conflict styles write |

The conflict keys are mapped in every buffer. Away from a conflict they say
"No conflict under the cursor".

## lazygit

Install lazygit 0.68.0 or newer and put it on PATH. Neovim starts it with
`--override-config-file`, `--filter` with `--line-range`, and `--blame`, which
first shipped in that release. An older lazygit rejects them and the floating
window closes at once. Check yours with `lazygit --version`.

- Quit lazygit to close the window. Editing a file from lazygit opens it in
  the Neovim that lazygit runs in.
- `lazygit.yml` of this config applies on top of your own lazygit config, and
  only when lazygit is opened from Neovim.
- Line history and the commit of a line use the line numbers of the buffer,
  and lazygit reads the file on disk. Save first: with unsaved edits the
  lines can be off.

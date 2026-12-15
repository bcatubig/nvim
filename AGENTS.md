## Startup check

Run this after every change. It exits 0 when the config loads without an error, and 1 when it raises one:

```sh
nvim --headless -c 'lua vim.cmd(vim.v.errmsg == "" and "qall!" or "cquit")'
```

Neovim loads the config at `$XDG_CONFIG_HOME/nvim`. To check a worktree, name its directory `nvim` and prefix the command with `XDG_CONFIG_HOME=<the worktree's parent directory>`.

## Agent skills

### Issue tracker

Track specs and tickets in GitHub Issues for `bcatubig/nvim`. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the five default triage labels. See `docs/agents/triage-labels.md`.

### Domain docs

Use a single-context layout with `GLOSSARY.md` and `docs/adr/`. See `docs/agents/domain.md`.

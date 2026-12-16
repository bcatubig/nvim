A personal Neovim 0.13 config. `init.lua` loads the modules in `lua/config/`, and the comments in the code are its only documentation.

Changes go through pull requests against `main`.

## Startup check

Run this after every change. It exits 0 when the config loads without an error, and 1 when it raises one:

```sh
nvim --headless -c 'lua vim.cmd(vim.v.errmsg == "" and "qall!" or "cquit")'
```

Neovim loads the config at `$XDG_CONFIG_HOME/nvim`. To check a worktree, name its directory `nvim` and prefix the command with `XDG_CONFIG_HOME=<the worktree's parent directory>`.

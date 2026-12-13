# GitHub Issues

Publish specs and tickets as issues in `bcatubig/nvim`. Use `gh` with
`-R bcatubig/nvim` because the remote uses the `gh_personal` SSH alias.

## Working with issues

- Create an issue with `gh issue create -R bcatubig/nvim --title "..." --body-file -`.
  Pass the Markdown body on standard input.
- Fetch a ticket with `gh issue view <n> -R bcatubig/nvim --json number,title,body,labels,comments,state`.
- List open issues with `gh issue list -R bcatubig/nvim --state open`.
  Add `--label` to filter by triage role.
- Add `--parent <parent>` when creating a child, or link it later with
  `gh issue edit <parent> -R bcatubig/nvim --add-sub-issue <child>`.
- Record dependencies with `gh issue edit <child> -R bcatubig/nvim --add-blocked-by <blocker>`.
- Apply or remove labels with `gh issue edit <n> -R bcatubig/nvim`
  and `--add-label` or `--remove-label`. Use `triage-labels.md`.
- Comment with `gh issue comment <n> -R bcatubig/nvim --body "..."`.
- Close with `gh issue close <n> -R bcatubig/nvim --comment "..."`.

**PRs as a request surface: no.**

## Wayfinder

Keep Notes, Decisions-so-far and Fog in one `wayfinder:map` issue.
Link each ticket as a child and label it `wayfinder:research`,
`wayfinder:prototype`, `wayfinder:grilling` or `wayfinder:task`.

If hierarchy or dependencies are unavailable, list children in the map
and record `Part of #<parent>` or `Blocked by: #<blocker>` in the child.

Choose the first open, unassigned child in map order whose blockers are
all closed. Claim it with `gh issue edit <n> -R bcatubig/nvim --add-assignee @me`
before starting work. Comment with the answer, close the ticket and add
a summary and link to Decisions-so-far.

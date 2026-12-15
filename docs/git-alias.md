# Git Aliases and Helpers

This document lists git-related shell helpers from this profile. Git aliases are in `config/git/gitconfig`.

## Shell Helpers (Git-Related)

### General Git

```bash
cdg   # cd to current git/worktree repository root
pgt   # prune tags (local and remote)
pgb   # prune branches (local and remote)
```

### Worktree Helpers

```bash
wtl       # list worktrees
wtm       # jump to main worktree
wtc       # create worktree (prompt to create branch if missing)
wtd       # remove worktree (interactive if no path)
wtgo      # FZF worktree selector
wtp       # prune stale worktree entries
wt-help   # show worktree doc
```

### FZF Helpers

```bash
fzco   # checkout branch via FZF
fzssh  # select an SSH host from ~/.ssh/config, ~/.ssh/config.d/* and ~/.ssh/known_hosts, and connect
fzproc # inspect process (ps + lsof)
fzport # inspect listening ports and the owning process (lsof); also fzpt
fzpk   # kill selected processes (TAB to select several)
```

## Help

Use `git-help` to print this document in the terminal.

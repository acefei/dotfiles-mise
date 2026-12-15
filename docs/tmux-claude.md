# tmux Session Workflow

Persistent tmux sessions with a standard layout. All helpers live in `shell/_tmux`.

## Commands

| Command            | What it does                                              |
| ------------------ | --------------------------------------------------------- |
| `txnew [project]`  | Create a new session (project defaults to `basename $PWD`)|
| `txopen`           | fzf-select a `tx-*` session to attach                     |
| `txclose`          | fzf-select a `tx-*` session to kill                       |

## Standard layout

One session per project, one window per kind of work. Windows and panes count from 1 (`base-index 1`).

```
tx-myproj
├── 1 dev      3 panes: [1] left, [2] top right, [3] bottom right
├── 2 test     2 panes, side by side
└── 3 infra    1 pane
```

## Resume after reboot

`tmux-resurrect` + `tmux-continuum` auto-save/restore sessions:

```bash
tmux            # continuum auto-restores the last snapshot
tmux ls         # confirm tx-* sessions are back
tmux attach -t tx-myproj
```

**Manual save/restore (if you need it)**

- Save now: `Prefix + Ctrl-s`
- Restore: `Prefix + Ctrl-r`

**Caveats**

- `claude -c` picks the most recent session in the pane's cwd. If you
  had multiple Claude conversations in the same directory, use
  `claude -r` interactively to choose.
- In-flight tool calls / pending state aren't preserved — you resume
  from the last saved message.
- First boot after install: run `mise run setup-dotfiles` once so tpm and
  the plugins land in `~/.tmux/plugins/`.

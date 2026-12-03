# Herdr: the workspace for parallel agents

[Herdr](https://herdr.dev) is a terminal workspace that shows many coding agents side by side and
tells you which one waits for you. The Herdr step of `mise run setup-agents` runs after the Claude Code and Pi steps. It copies
`config/herdr/config.toml` to `~/.config/herdr/` once, checks it with `herdr config check`, and installs the
Herdr integration for Pi (a Pi extension). Herdr shows every agent's state (working, idle or blocked) on its own.
The Claude Code integration is not installed: it only adds a SessionStart hook that reports the session, so a Claude
pane can be reopened in its own conversation after a restart. Add it with `herdr integration install claude`, and
remove it with `herdr integration uninstall claude`. Herdr rewrites its config (after the first-run screen it adds `onboarding = false`), so the
file is a copy, not a link, and the step never overwrites it. To take new defaults from the repo, delete
`~/.config/herdr/config.toml` and run `mise run setup-agents` again. A machine that still has the old link gets it replaced by a
copy of the current content, and the repo file is restored. You start Herdr yourself with `herdr`.

| Key | Value | Why |
| --- | --- | --- |
| `theme.name` | `tokyo-night` | Dark theme |
| `update.version_check` | `false` | mise installs and updates Herdr; `herdr update` would fight it |
| `ui.agent_panel_sort` | `priority` | Agents that wait for you come first in the sidebar |
| `ui.status_indicators` | `symbols` | A distinct symbol per agent state |
| `session.resume_agents_on_restore` | `true` | Reopen Pi panes (and Claude Code panes, if its integration is installed) in their own conversation after a restart |
| `experimental.pane_history` | `false` | Pane history on disk can hold secrets |

For one task per branch, `herdr worktree create --cwd <repo> --branch <name>` makes a git worktree and a
workspace for it, so your main checkout stays untouched; `herdr worktree remove` cleans up. `herdr --help`
and `herdr --default-config` list every command and key.

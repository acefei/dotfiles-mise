# Herdr: the workspace for parallel agents

[Herdr](https://herdr.dev) is a terminal workspace that shows many coding agents side by side and
tells you which one waits for you. The Herdr step of `mise run setup-agents` runs after the Claude Code and Pi steps. It copies
`config/herdr/config.toml` to `~/.config/herdr/` once, checks it with `herdr config check`, and installs the
Herdr integrations for Pi and Claude Code (a Pi extension and a Claude hook, so both report working,
idle or blocked). Herdr rewrites its config (after the first-run screen it adds `onboarding = false`), so the
file is a copy, not a link, and the step never overwrites it. To take new defaults from the repo, delete
`~/.config/herdr/config.toml` and run `mise run setup-agents` again. A machine that still has the old link gets it replaced by a
copy of the current content, and the repo file is restored. You start Herdr yourself with `herdr`.

| Key | Value | Why |
| --- | --- | --- |
| `theme.name` | `tokyo-night` | Dark theme |
| `update.version_check` | `false` | mise installs and updates Herdr; `herdr update` would fight it |
| `ui.agent_panel_sort` | `priority` | Agents that wait for you come first in the sidebar |
| `ui.status_indicators` | `symbols` | A distinct symbol per agent state |
| `session.resume_agents_on_restore` | `true` | Reopen Pi and Claude Code panes in their own conversation after a restart |
| `experimental.pane_history` | `false` | Pane history on disk can hold secrets |

For one task per branch, `herdr worktree create --cwd <repo> --branch <name>` makes a git worktree and a
workspace for it, so your main checkout stays untouched; `herdr worktree remove` cleans up. `herdr --help`
and `herdr --default-config` list every command and key.

## Conductor: a space for chatting with Herdr

Herdr has no startup-layout setting, so the Herdr step of `setup-agents` links a small local plugin, `config/herdr/plugins/conductor/`
(`herdr plugin link`). Herdr runs the startup hook of a plugin once at every server start, after it restores the
session. Unless a tab named `conductor` already exists, the hook opens the space `home` on your home folder with one
tab, `conductor`: next to your other spaces, or next to the first space that Herdr opens itself when the TUI starts a
session without a saved one. The tab runs Pi in `~/.config/herdr/plugins/config/dotfiles.conductor/`. There, `AGENTS.md` links to
`config/herdr/plugins/conductor/conductor.md`: the role of the conductor. Pi drives Herdr with the official Herdr skill,
which the skills step of `setup-agents` installs for Pi and Claude Code (see [skills.md](skills.md)). If the skill is
missing, the hook says so in its log.

Chat with the conductor to set up one space per code repo, for example "open a space for ~/code/myrepo and start Pi
there". It runs the `herdr` commands that the skill describes. A session that has the conductor gets nothing from the
hook, so a restart never makes a second one. If you close the conductor, the next server start opens it again.

Pi asks for no approval before a tool call, so the conductor can create and close spaces and start agents without
asking you. Its role tells it to ask before it closes anything.

The skill and the role are not Pi flags on purpose. After a restart, Herdr resumes Pi with `pi --session <id>`, and
a `--skill` or `--append-system-prompt` flag does not survive that (tested: the next request had neither). The skill
is a user-level skill and the role is the `AGENTS.md` of the folder Pi runs in, and Pi resumes a session in its own
folder, so it finds both again. Only a Pi that runs in that folder or below it reads that `AGENTS.md`: Pi loads the
context files of its agent folder, its working folder and the parents of that, and the Pis that the conductor starts in
your repos do not. The cost is one entry in the skill list of every Pi and Claude Code session; the skill says it applies
only when you mention Herdr.

Pi gets the NVIDIA key from its environment, from `~/.pi/agent/auth.json`, or from the secrets store. For the
store, the hook reads only `NVIDIA_API_KEY`, so the other secrets stay out of the conductor. The spaces that the conductor
opens are separate shells; its role tells it to start Pi there with `secrets exec -- pi`, which gives that Pi the whole secrets
store (not tested with a real model).

| To | Do |
| --- | --- |
| Use it after `mise run setup-agents` while Herdr runs | Stop the server and start it again (`herdr server stop`, then `herdr`; this ends what runs in your spaces). Quitting and reopening the TUI is not enough: it reattaches to the running server, and the hook runs only at a server start |
| Change the role | Edit `config/herdr/plugins/conductor/conductor.md`. Pi reads it each time it starts |
| Turn it off or on | `herdr plugin disable dotfiles.conductor` or `herdr plugin enable dotfiles.conductor`, while Herdr runs. It applies from the next start |
| Move this repo | Run `mise run setup-agents` again: it links the plugin from the new folder |
| See why it did not run | `herdr plugin log list --plugin dotfiles.conductor` |

# Claude Code

## Custom settings

Start Claude Code with `ccc` to load the [secrets store](secrets.md) into the native agent's environment.
The launcher checks these two files:

| File | Role |
| --- | --- |
| `~/.claude/settings.json` | Normal Claude settings; seeded once by `mise run setup-agents` |
| `~/.claude/settings.local.json` | Optional machine-local overrides, passed using `--settings` |

When **both** files exist, `ccc` prepends `--settings "$HOME/.claude/settings.local.json"` to the
arguments passed to `claude`. If either is missing, it adds nothing. It does not create or overwrite either
file, and calling `claude` directly does not use this wrapper behavior.

To select the custom file explicitly without relying on the two-file check:

```bash
secrets exec -- claude --settings "$HOME/.claude/settings.local.json"
```

## Status line

`utility/claude-statusline` is linked to `~/.local/bin/claude-statusline` by `mise run setup-dotfiles`, and the
`settings.json` seed points `statusLine` at it. Claude Code runs it after each assistant message and shows up to
three lines under the prompt:

```
[Opus · high] ~/repo (branch) wt:worktree · session-name
ctx ▓▓▓▓░░░░░░ 42% · 5h 23% resets 3h · $1.23 · +156 −23
skills(8): xs-tickets×3, grilling, simplify, systematic-debugging,
           xenrt, dev-koji-flow, workflow-authoring, secrets-cli
```

| Line | Shows |
| --- | --- |
| 1 | Model and effort, folder, git branch, linked worktree, session name |
| 2 | Context use (yellow from 70%, red from 90%), 5-hour limit with its reset, estimated cost, lines changed |
| 3 | Skills Claude invoked in this session |

The skills list is the lowest priority and is left out when there are none. Names are shown in full, exactly as
invoked but without the plugin prefix (`xs-core:xenrt` shows as `xenrt`), and are never cut. They are listed most
recently used first, repeats as `×N`. Skills with the same name from different plugins look alike. The list wraps onto extra lines that fit the terminal width (`COLUMNS` minus 4), indented under the
first name, up to `MAX_SKILL_ROWS` lines (4). If the longest name does not fit beside the `skills(N):` prefix, the
prefix gets its own line and the names are indented by 2. Only names beyond the line limit are shown as `+K`, oldest
first, and `skills(N)` always counts every distinct skill. A single name wider than the terminal is cut by Claude Code
itself.

Things to know:

- Skills are read from the session transcript (`transcript_path`), because the status line input has no skills field.
  Only skills Claude invokes through its Skill tool are counted; a skill you type as `/name` may not appear.
- Branch and skill lookups are cached in `$TMPDIR` as `claude-sl-<session>.*`, so a refresh stays fast in a long session.
- It needs `jq` and `git`. It always exits 0, because Claude Code blanks the status line on a non-zero exit.
- `settings.json` is seeded once, so an existing file keeps what it has. To turn the status line on there, add
  `"statusLine": {"type": "command", "command": "~/.local/bin/claude-statusline"}`. To turn it off, delete that key.

## Plugins

Claude Code and Copilot CLI install the same [marketplace plugins](skills.md).
Run `claude plugin list` to see your installed plugins. `claude` comes from
`config/mise/tools.toml`; when mise installs it without its postinstall, the task runs the
postinstall once. `settings.json` and `~/.claude/CLAUDE.md` are seeded once; `CLAUDE.md` is a copy of the shared
[`agents/AGENTS.md`](agent-commands.md#shared-instructions-agentsmd), and an existing one is kept. The seed sets no model, so Claude Code picks its default; pin one in
`~/.claude/settings.json` if you want.

The seed turns on plugin auto-update for the `agent-accelerator` marketplace (`autoUpdate: true` in
`extraKnownMarketplaces`). It also sets `env.FORCE_AUTOUPDATE_PLUGINS` to `"1"`: a mise-installed `claude` cannot
update itself, so its updater is off (`claude doctor`: `Auto-updates: disabled (config)`), and without that variable
Claude Code skips the plugin pass too. An existing `settings.json` is kept, so add both keys there by hand.

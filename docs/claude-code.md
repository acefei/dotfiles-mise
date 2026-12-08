# Claude Code

## Custom settings

Start Claude Code with `ccc` to load the [secrets store](secrets.md) into the native agent's environment.
The launcher checks these two files:

| File | Role |
| --- | --- |
| `~/.claude/settings.json` | Normal Claude settings; seeded once by `mise run setup-agents` |
| `~/.claude/settings-custom.json` | Optional machine-local overrides, passed using `--settings` |

When **both** files exist, `ccc` prepends `--settings "$HOME/.claude/settings-custom.json"` to the
arguments passed to `claude`. If either is missing, it adds nothing. It does not create or overwrite either
file, and calling `claude` directly does not use this wrapper behavior.

To select the custom file explicitly without relying on the two-file check:

```bash
secrets exec -- claude --settings "$HOME/.claude/settings-custom.json"
```

## Plugins

Claude Code and Copilot CLI install the same [marketplace plugins](skills.md) and keep them
[auto-updated](skills.md#auto-update).
Run `claude plugin list` to see your installed plugins. `claude` comes from
`config/mise/tools.toml`; when mise installs it without its postinstall, the task runs the
postinstall once. Claude Code rewrites `settings.json`, so it is seeded once, and so is `CLAUDE.md`: a file you
already have is kept as it is. The seed sets no model, so Claude Code picks its default; pin one in
`~/.claude/settings.json` if you want.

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

## Plugins (from `acefei/agent-accelerator`)

| Plugin | For | Context |
| --- | --- | --- |
| `mattpocock-skills` | Idea → spec → tickets → implementation, with grilling up front | ~1.2k tok |
| `accelerator-core` | Speak replies aloud; safe remote work over SSH | ~190 tok |
| `accelerator-loops` | Long jobs that run to a checkable finish line | ~150 tok |
| `caveman` | Terse answers: filler cut, code, commands and errors kept exact (third party, `JuliusBrussee/caveman`, pinned to `v5.0.0`) | ~2.0k tok |
| `gh-skills` | `gh` and `gh-skill` skills from `cli/cli` | ~90 tok |

Context cost is paid in **every** session. Run `claude plugin details <plugin>` for the current
figure before you add a plugin. Plugins go to Claude Code only. `claude` comes from
`config/mise/tools.toml`; when mise installs it without its postinstall, the task runs the
postinstall once. Claude Code rewrites `settings.json`, so it is seeded once, and so is `CLAUDE.md`: a file you
already have is kept as it is. The seed sets no model, so Claude Code picks its default; pin one in
`~/.claude/settings.json` if you want.

`caveman` replaces the own `simple-english` skill. It is not from `acefei/agent-accelerator`: `CLAUDE_MARKETPLACES` in
`lib/agents/claude.sh` registers its marketplace at the tag `v5.0.0`, so a new release changes nothing until you move the
tag. Its four hooks (session start, subagent start, every prompt, session end) run Node scripts on your machine. I read
them: the hooks contain no network code. They write state and history files in the Claude folder (`.caveman-*`) and read
your session transcripts there to compute stats. Its separate CLI has telemetry, which this repo does not install.

The cost is real: 23 skills and 3 agents add about 2.0k tokens to every session (`claude plugin details caveman@caveman`),
about 1.8k more than `simple-english` did, and the session-start hook adds the caveman rules on top. It cuts output tokens;
whether that pays for the input tokens depends on how much you write, and the published savings are disputed. Set
`CAVEMAN_DEFAULT_MODE=manual` in the `env` of `~/.claude/settings.json` to switch it on only with `/caveman`.

A machine that already has `simple-english` keeps it, and keeps `"outputStyle": "simple-english:simple-english"` in
`~/.claude/settings.json`. Remove both by hand: `claude plugin uninstall simple-english@agent-accelerator`.

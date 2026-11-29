# Claude Code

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
postinstall once. Claude Code rewrites `settings.json`, so it is seeded once. A `CLAUDE.md` you
already have keeps its text and gets one `@import` line for the repo file.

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

## Code Mode

The seed `settings.json` sets `CLAUDE_CODE_EXPERIMENTAL_CODE_MODE` to `1`, so Claude Code starts sessions in
[Code Mode](https://code.claude.com/docs/en/code-mode): Claude writes JavaScript that makes several tool calls in one step, and
only the result enters the conversation. Each call inside the script still goes through your deny rules and hooks.

It is experimental and may change in any release. It needs Claude Code 2.1.323 or newer and works only in an interactive terminal
session on a Claude subscription or the Anthropic API: not with `-p`, the Agent SDK, Bedrock, Vertex or a gateway. Claude Code
ignores the variable in a project's settings, and asks you to confirm before your first Code Mode session. To turn it off, set it to
`0` in `~/.claude/settings.json`.

The seed is copied once, so a machine that already has `~/.claude/settings.json` keeps its own file: add the variable there by hand.

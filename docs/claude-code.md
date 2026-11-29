# Claude Code

## Plugins (from `acefei/agent-accelerator`)

| Plugin | For | Context |
| --- | --- | --- |
| `mattpocock-skills` | Idea → spec → tickets → implementation, with grilling up front | ~1.2k tok |
| `accelerator-core` | Speak replies aloud; safe remote work over SSH | ~190 tok |
| `accelerator-loops` | Long jobs that run to a checkable finish line | ~150 tok |
| `simple-english` | ASD-STE100 writing skill + `simple-english` output style | ~150 tok |
| `gh-skills` | `gh` and `gh-skill` skills from `cli/cli` | ~90 tok |

Context cost is paid in **every** session. Run `claude plugin details <plugin>` for the current
figure before you add a plugin. Plugins go to Claude Code only. `claude` comes from
`config/mise/tools.toml`; when mise installs it without its postinstall, the task runs the
postinstall once. Claude Code rewrites `settings.json`, so it is seeded once. A `CLAUDE.md` you
already have keeps its text and gets one `@import` line for the repo file.

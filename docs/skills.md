# Marketplace plugins and standalone skills

`mise run setup-agents` uses two lists. Changing either list affects future installs; removing an entry
does not uninstall an existing skill or plugin.

| What to install | Where to edit | Entry format |
| --- | --- | --- |
| Marketplace plugins for both Claude Code and Copilot CLI | `MARKETPLACE_PLUGINS` in `lib/agents/plugins.sh` | `<marketplace-name> <owner/repo> <plugin> ...` |
| Standalone skills via the pinned `skills` CLI | `SKILL_SETS` in `lib/agents/skills.sh` | `<agents,comma-separated> <repo or GitHub tree URL> <skill> ...`; `*` selects all skills at that source |

Use the marketplace name from its manifest, not the repository basename. For example,
`acefei/agent-accelerator` declares `agent-accelerator`, so each CLI installs `accelerator-core@agent-accelerator`
and `accelerator-dev@agent-accelerator`. It is the only marketplace.
Setup refreshes known catalogs and skips already installed plugins, including disabled ones.

From [Matt Pocock's skills](https://github.com/mattpocock/skills), only `grill-with-docs` and the two skills it
calls, `grilling` and `domain-modeling`, are installed, unpinned, from the default branch. The entry names `claude-code,pi`,
so it installs globally into `~/.agents/skills`, linked into `~/.claude/skills`. Copilot and Pi read
`~/.agents/skills` too, so all three agents share one copy. Herdr is shared the same way.

[Anthropic's `skill-creator`](https://github.com/anthropics/skills/tree/main/skills/skill-creator) is installed for
Claude Code, Pi and Trae, unpinned, from the default branch. Claude Code and Pi share the copy in `~/.agents/skills`;
Trae gets its own copy in `~/.trae/skills`. It creates, evaluates and tunes skills; its description-tuning loop runs
`claude -p`, so that part needs Claude Code.

Pi installs Accelerator's core and dev skills directly from the default branch, not from a marketplace.
Only skill files and their supporting files are installed, not plugin commands or hooks. Pi discovers them
through `~/.pi/agent/skills/dotfiles-mise`; they stay outside `~/.agents/skills` so Copilot does not load a
second copy alongside its plugins. Pi's native packages are unchanged.

## Duplicate audit

Setup reports duplicate skill names in different folders for Claude Code (`~/.claude/skills` and enabled
plugins) and Pi (shared skills, the managed Pi-only skills and Pi packages). Symlinks to the same folder do not count twice.
Duplicates warn locally and fail in CI. The audit does not disable plugins or remove files.

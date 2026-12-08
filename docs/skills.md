# Marketplace plugins and standalone skills

`mise run setup-agents` uses two lists. Changing either list affects future installs; removing an entry
does not uninstall an existing skill or plugin.

| What to install | Where to edit | Entry format |
| --- | --- | --- |
| Marketplace plugins for both Claude Code and Copilot CLI | `MARKETPLACE_PLUGINS` in `lib/agents/plugins.sh` | `<marketplace-name> <owner/repo> <plugin> ...` |
| Standalone skills via the pinned `skills` CLI | `SKILL_SETS` in `lib/agents/skills.sh` | `<agents,comma-separated> <owner/repo>@<commit> <skill> ...` |

Use the marketplace name from its manifest, not the repository basename. For example, `mattpocock/skills`
declares `mattpocock`, so each CLI installs `mattpocock-skills@mattpocock`. The other two marketplaces are
`acefei/agent-accelerator` (core, loops and dev) and `microsoft/TokenEconomizer` (`tokeneconomizer`).
Setup refreshes known catalogs and skips already installed plugins, including disabled ones.
TokenEconomizer needs Python 3.10+; follow its [quick start](https://github.com/microsoft/TokenEconomizer#quick-start)
to check status and refresh its tool catalog inside your agent.

Herdr is the only standalone default, pinned to its release for Claude Code and Pi. Pi keeps its native
packages; setup does not copy the marketplace plugins into Pi's skill directory.

## Duplicate audit

Setup reports duplicate skill names in different folders for Claude Code (`~/.claude/skills` and enabled
plugins) and Pi (`~/.agents/skills` and Pi packages). Symlinks to the same folder do not count twice.
Duplicates warn locally and fail in CI. The audit does not disable plugins or remove files.

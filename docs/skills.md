# Marketplace plugins and standalone skills

`mise run setup-agents` uses two lists. Changing either list affects future installs; removing an entry
does not uninstall an existing skill or plugin.

| What to install | Where to edit | Entry format |
| --- | --- | --- |
| Marketplace plugins for both Claude Code and Copilot CLI | `MARKETPLACE_PLUGINS` in `lib/agents/plugins.sh` | `<marketplace-name> <owner/repo> <plugin> ...` |
| Standalone skills via the pinned `skills` CLI | `SKILL_SETS` in `lib/agents/skills.sh` | `<agents,comma-separated> <pinned repo or GitHub tree URL> <skill> ...`; `*` selects all skills at that source |

Use the marketplace name from its manifest, not the repository basename. For example, `mattpocock/skills`
declares `mattpocock`, so each CLI installs `mattpocock-skills@mattpocock`. The other two marketplaces are
`acefei/agent-accelerator` (core, loops and dev) and `microsoft/TokenEconomizer` (`tokeneconomizer`).
Setup refreshes known catalogs and skips already installed plugins, including disabled ones.
TokenEconomizer needs Python 3.10+; follow its [quick start](https://github.com/microsoft/TokenEconomizer#quick-start)
to check status and refresh its tool catalog inside your agent.

Pi installs Matt's engineering and productivity skills and Accelerator's core and dev skills directly
from pinned Git revisions, not from a marketplace. Only skill files and their supporting files are
installed, not plugin commands or hooks. Pi discovers them through `~/.pi/agent/skills/dotfiles-mise`;
they stay outside `~/.agents/skills` so Copilot does not load a second copy alongside its plugins.
Herdr stays shared between Claude Code and Pi. Pi's native packages are unchanged.

## Duplicate audit

Setup reports duplicate skill names in different folders for Claude Code (`~/.claude/skills` and enabled
plugins) and Pi (shared skills, the managed Pi-only skills and Pi packages). Symlinks to the same folder do not count twice.
Duplicates warn locally and fail in CI. The audit does not disable plugins or remove files.

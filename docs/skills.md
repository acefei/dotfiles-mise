# Marketplace plugins and standalone skills

Claude reads its plugin list from user settings. `mise run setup-agents` installs Copilot plugins and
standalone skills; removing an entry does not uninstall an existing skill or plugin.

| What to install | Where to edit | Entry format |
| --- | --- | --- |
| Claude Code plugins | `agents/claude/settings.json` | `"<plugin>@<marketplace>": true` under `enabledPlugins` |
| Copilot CLI plugins | `MARKETPLACE_PLUGINS` in `lib/agents/plugins.sh` | `<marketplace-name> <owner/repo> <plugin> ...` |
| Standalone skills via the pinned `skills` CLI | `SKILL_SETS` in `lib/agents/skills.sh` | `<agents,comma-separated> <pinned repo or GitHub tree URL> <skill> ...`; `*` selects all skills at that source |

Use the marketplace name from its manifest, not the repository basename. For example, `mattpocock/skills`
declares `mattpocock`, so each CLI installs `mattpocock-skills@mattpocock`. The other two marketplaces are
`acefei/agent-accelerator` (core and dev) and `microsoft/TokenEconomizer` (`tokeneconomizer`).
Claude fetches the declared marketplaces and enabled plugins after a session starts. For Copilot, setup
refreshes known catalogs and skips already installed plugins, including disabled ones.
TokenEconomizer needs Python 3.10+; follow its [quick start](https://github.com/microsoft/TokenEconomizer#quick-start)
to check status and refresh its tool catalog inside your agent.

## Auto-update

The [Claude preset](../agents/claude/settings.json) and [Copilot preset](../agents/copilot/settings.json)
set `autoUpdate: true` on each listed marketplace in `extraKnownMarketplaces`. When adding a marketplace
to `MARKETPLACE_PLUGINS`, add its source and update preference to both presets. Setup copies a preset only
if the user's settings file is missing. To opt in on an existing profile, copy the relevant marketplace
entries into your settings and, for Claude, add the desired `enabledPlugins` entries and the `env` value below.

- **Claude Code:** up to ten minutes after your first message; run `/reload-plugins` to apply, or restart.
  The preset sets `"FORCE_AUTOUPDATE_PLUGINS": "1"` in `env` so plugins still update when Claude's own updater is off.
- **Copilot CLI:** at session start. It honors the flag only in user or managed settings, not a repository's, and
  `"autoUpdate": false` or `COPILOT_AUTO_UPDATE=false` switches the whole pass off.
- **Opting out:** set a marketplace's `autoUpdate` to `false` in your settings. While
  `FORCE_AUTOUPDATE_PLUGINS` is set, Claude's `DISABLE_AUTOUPDATER` does not stop the pass.
- **New version required:** a plugin whose manifest `version` did not change stays on its cached copy, so bump
  `version` in the plugin when you publish.
- **Removed plugins:** Claude cannot load a plugin that its publisher dropped from the catalog. Remove its
  `enabledPlugins` entry from your settings; for a CLI install, use `claude plugin uninstall <plugin>@<marketplace>`.
- **Pi:** no marketplace, so the pinned revisions in `SKILL_SETS` stay fixed until you bump them.

Pi installs Matt's engineering and productivity skills and Accelerator's core and dev skills directly
from pinned Git revisions, not from a marketplace. Only skill files and their supporting files are
installed, not plugin commands or hooks. Pi discovers them through `~/.pi/agent/skills/dotfiles-mise`;
they stay outside `~/.agents/skills` so Copilot does not load a second copy alongside its plugins.
Herdr stays shared between Claude Code and Pi. Pi's native packages are unchanged.

## Duplicate audit

Setup reports duplicate skill names in different folders for Claude Code (`~/.claude/skills` and enabled
plugins reported by `claude plugin list`) and Pi (shared skills, the managed Pi-only skills and Pi packages).
The audit does not see Claude plugins present only in its startup cache. Symlinks to the same folder do not count twice.
Duplicates warn locally and fail in CI. The audit does not disable plugins or remove files.

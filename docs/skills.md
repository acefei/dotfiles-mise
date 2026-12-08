# Marketplace plugins and standalone skills

`mise run setup-agents` uses two lists. Changing either list affects future installs; removing an entry
does not uninstall an existing skill or plugin.

| What to install | Where to edit | Entry format |
| --- | --- | --- |
| Marketplace plugins for both Claude Code and Copilot CLI | `MARKETPLACE_PLUGINS` in `lib/agents/plugins.sh` | `<marketplace-name> <owner/repo> <plugin> ...` |
| Standalone skills via the pinned `skills` CLI | `SKILL_SETS` in `lib/agents/skills.sh` | `<agents,comma-separated> <pinned repo or GitHub tree URL> <skill> ...`; `*` selects all skills at that source |

Use the marketplace name from its manifest, not the repository basename. For example, `mattpocock/skills`
declares `mattpocock`, so each CLI installs `mattpocock-skills@mattpocock`. The other two marketplaces are
`acefei/agent-accelerator` (core and dev) and `microsoft/TokenEconomizer` (`tokeneconomizer`).
Setup refreshes known catalogs and skips already installed plugins, including disabled ones.
TokenEconomizer needs Python 3.10+; follow its [quick start](https://github.com/microsoft/TokenEconomizer#quick-start)
to check status and refresh its tool catalog inside your agent.

## Auto-update

Setup turns on auto-update for every marketplace in `MARKETPLACE_PLUGINS`: it sets `autoUpdate: true` on the
marketplace's `extraKnownMarketplaces` entry in `~/.claude/settings.json` and `~/.copilot/settings.json`, keeping
your other keys. Each agent then refreshes the marketplace and updates its installed plugins in the background;
no timer is involved.

- **Claude Code:** up to ten minutes after your first message; run `/reload-plugins` to apply, or restart. Claude skips
  the pass while its own auto-updater is off, which is how a global npm install ends up after a failed self-update
  (`claude doctor` shows `Auto-updates: disabled (config)`), so setup also sets `FORCE_AUTOUPDATE_PLUGINS=1` in the
  `env` of `~/.claude/settings.json`.
- **Copilot CLI:** at session start. It honors the flag only in user or managed settings, not a repository's, and
  `"autoUpdate": false` or `COPILOT_AUTO_UPDATE=false` switches the whole pass off.
- **Opting out:** setup leaves a value that is already set, so set a marketplace's `autoUpdate` to `false`. While
  `FORCE_AUTOUPDATE_PLUGINS` is set, Claude's `DISABLE_AUTOUPDATER` does not stop the pass.
- **New version required:** a plugin whose manifest `version` did not change stays on its cached copy, so bump
  `version` in the plugin when you publish.
- **Removed plugins:** when a publisher drops a plugin from its catalog, the refresh leaves your install on disk but
  Claude Code stops loading it (`claude plugin list` shows "not found in marketplace"). Remove it with
  `claude plugin uninstall <plugin>@<marketplace>`; setup never does.
- **Pi:** no marketplace, so the pinned revisions in `SKILL_SETS` stay fixed until you bump them.
- **Invalid settings:** a file that is empty or not plain JSON (for example with comments) is reported and left untouched.

Pi installs Matt's engineering and productivity skills and Accelerator's core and dev skills directly
from pinned Git revisions, not from a marketplace. Only skill files and their supporting files are
installed, not plugin commands or hooks. Pi discovers them through `~/.pi/agent/skills/dotfiles-mise`;
they stay outside `~/.agents/skills` so Copilot does not load a second copy alongside its plugins.
Herdr stays shared between Claude Code and Pi. Pi's native packages are unchanged.

## Duplicate audit

Setup reports duplicate skill names in different folders for Claude Code (`~/.claude/skills` and enabled
plugins) and Pi (shared skills, the managed Pi-only skills and Pi packages). Symlinks to the same folder do not count twice.
Duplicates warn locally and fail in CI. The audit does not disable plugins or remove files.

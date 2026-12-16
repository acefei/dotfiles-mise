# Copilot CLI

The GitHub Copilot CLI is the `copilot` command (`npm:@github/copilot` in `config/mise/tools.toml`), started
as native `cpc` (see [agent-commands.md](agent-commands.md)). It is not the Copilot extension of VS Code. The
Copilot step of `mise run setup-agents` creates `~/.copilot` (or `$COPILOT_HOME`) and copies
`agents/copilot/settings.json` to `settings.json` there once. A `settings.json` you already have is kept. It also copies
the shared [`agents/AGENTS.md`](agent-commands.md#shared-instructions-agentsmd) to `copilot-instructions.md` once.

| Key | Seed | Meaning |
| --- | --- | --- |
| `defaultPermissionMode` | `allow-all` | New interactive sessions start in YOLO mode: everything is approved without asking. For `copilot -p`, set permissions explicitly; prefer `--allow-tool` for only the commands the task needs |
| `model` | `fusion` | Copilot Fusion (stored as the model `auto`): Copilot routes each request to a model |
| `fusionTier` | `max` | The tier Fusion uses: `standard`, `high` or `max`. Your organization may override it |

Change a value with `copilot config <key> <value>`, for example `copilot config fusionTier standard`; it edits
`settings.json` and keeps your other keys. Whether a tier is available depends on your plan and organization.

The CLI help describes the tiers but gives no prices, so this repo does not claim that one of them saves money.
The seed uses `max` on purpose. The documented control for spending is the session limit: `/limits set
max-ai-credits <credits>` inside a session.

Copilot reads skills from `~/.agents/skills` and `~/.copilot/skills`, so the standalone skills of
[skills.md](skills.md) work without a separate step. It does not read `~/.claude/settings.json`.
Setup registers the shared marketplaces and installs their plugins with Copilot's own CLI.
Run `copilot plugin list` to inspect them.

The seed turns on plugin auto-update for the `agent-accelerator` marketplace (`autoUpdate: true` in
`extraKnownMarketplaces`): each new session updates its plugins, so new skills appear without
`copilot plugin update`. An existing `settings.json` is kept, so add the key there by hand.

Copilot writes `config.json` itself; this repo never touches it. A token in the environment takes precedence over a
stored login: `COPILOT_GITHUB_TOKEN`, then `GH_TOKEN`, then `GITHUB_TOKEN` (`copilot help environment`). A
`GITHUB_TOKEN` that `cpc` takes from the secrets store is used only when neither higher-priority variable is set.

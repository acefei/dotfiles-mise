# Agent commands: `ccc`, `cpc`, `pic`

Three commands start the coding agents natively on Linux or macOS, with your secrets in their environment.

| Command | Runs |
| --- | --- |
| `ccc` | `claude` (Claude Code) |
| `cpc` | `copilot` (GitHub Copilot CLI) |
| `pic` | `pi` |

The launchers live in [`utility/`](../utility/), which `setup-dotfiles` links into `~/.local/bin`.
Each delegates to `secrets exec -- <agent>`:

```bash
ccc    # secrets exec -- claude, with custom settings when present
cpc    # secrets exec -- copilot
pic    # secrets exec -- pi
```

- `ccc` adds `--settings "$HOME/.claude/settings-custom.json"` only when both that file and
  `$HOME/.claude/settings.json` exist. See [Claude custom settings](claude-code.md#custom-settings).
  `cpc` and `pic` do not read these Claude settings.
- `secrets exec --` decrypts the sops store into the environment of the agent, and nowhere else: not your
  shell, not other commands (see [secrets.md](secrets.md)).
- `"$@"` hands every argument over unchanged, so `ccc -p "list my hosts"` sends one prompt. Without the quotes
  the prompt would split at each space.
- There is no fallback. Without a store, `secrets exec` stops with `no store at ... run 'secrets init'`; run
  `mise run setup-secrets` (or `secrets init`) once. To start an agent without secrets, call `claude`, `copilot`
  or `pi` itself.
- Every secret in the store reaches the agent and everything it starts: tools, hooks, MCP servers. Keep only
  what agents may use in that store.
- Run `type -a ccc` if a different `ccc` answers: an older one earlier on your `PATH` wins.

## Setup and checks

From this checkout, run `mise install`, `mise run setup-dotfiles` and `mise run setup-agents`.
These install the tools, link the launchers and seed the agent configs; `setup-agents` also depends on
`setup-secrets`. Complete each agent's own login or provider setup as needed.

Run checks on the machine where you intend to use the agents, not on a remote host:

```bash
type -a ccc cpc pic secrets
ccc --version
cpc --version
pic --version
```

Version output checks startup, not access to a service. For an end-to-end check, ask the agent to execute a
read-only command against the live service and inspect its actual tool output. An exit code of zero alone
does not prove it ran the command: it may have reported that permission was denied. In non-interactive
mode, allow the exact read-only command rather than granting unrestricted tool access.

## Agent config is copied once

Every agent step follows one rule: if no file of that name exists, copy the seed from this repo; if one
exists, leave it alone. That covers the settings of Claude Code, Copilot CLI and Pi, `CLAUDE.md`, the Pi lint
files and the Herdr config. To take a newer seed, delete your file and run `mise run setup-agents` again.
Plugins and packages are still installed on every run: they add to the agent, they do not overwrite a file.

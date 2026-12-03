# Agent commands: `ccc`, `cpc`, `pic`

Three commands start the coding agents on your machine, with your secrets in their environment:

| Command | Runs |
| --- | --- |
| `ccc` | `claude` (Claude Code) |
| `cpc` | `copilot` (GitHub Copilot CLI) |
| `pic` | `pi` |

Each is a script of three lines in `utility/`, which `setup-dotfiles` links into `~/.local/bin`:

```bash
#!/usr/bin/env bash
exec secrets exec -- claude "$@"
```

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

## Agent config is copied once

Every agent step follows one rule: if no file of that name exists, copy the seed from this repo; if one
exists, leave it alone. That covers the settings of Claude Code, Copilot CLI and Pi, `CLAUDE.md`, the Pi lint
files and the Herdr config. To take a newer seed, delete your file and run `mise run setup-agents` again.
Plugins and packages are still installed on every run: they add to the agent, they do not overwrite a file.

## Moving from the container launchers

Earlier versions ran each agent in Docker, and `mise run setup-system` installed Docker with `sudo`. Both are
gone from `main`. The old launcher, its image recipe and its tests stay on the branch `agent-docker`
(`git show agent-docker:agents/container/README.md`).

Nothing is deleted for you. After the move you can remove what only the launcher used:
`~/.config/agent-launcher/`, `~/.local/share/agent-home/`, and the images (`docker image rm` for each of
`docker images 'local/coding-agents'`).

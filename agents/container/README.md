# Container launchers

Run `pic` (Pi), `cpc` (GitHub Copilot CLI) or `ccc` (Claude Code) from a project directory as
your regular user. The first launch builds the shared Docker image; later launches reuse it
until the recipe changes. Arguments go straight to the CLI. Inside Herdr the launcher marks the
host Docker client with the agent kind; no Herdr socket is mounted.

The launcher is the entry point for everything an agent needs from the host: its config, your
ssh-agent, common tool config such as `gh`, and your secrets as environment variables. It starts without
warnings or errors on a machine that has none of those.

## Install

Install Docker first: on Linux `mise run setup-system` (uses `sudo`, shows what it will run and
asks first); on macOS Docker Desktop or OrbStack. `mise run setup-dotfiles` links `pic`, `cpc`
and `ccc` into `~/.local/bin` (all symlinks to `agent-launcher`, which resolves its own
location) and seeds the config files below once. Run `type -a ccc` to check that no older `ccc`
comes first.

The image uses a digest-pinned Node LTS base. Pi is installed with `--ignore-scripts`, as its
[upstream instructions](https://github.com/badlogic/pi-mono/tree/main/packages/coding-agent)
recommend; that skips npm lifecycle scripts for Pi and its dependencies only.

## What the container gets

The project directory is writable at `/workspace`. Run the agent from a project directory: the
launcher refuses your home directory, or a directory that contains it, because the agent would
see everything in it.

| Host | In the container | For |
|------|------------------|-----|
| `~/.local/share/agent-home/<agent>` | `/home/agent` (mode `0700`; holds the agent's logins) | each agent |
| `~/.claude`, `~/.pi`, `~/.copilot` | same name under `/home/agent`, and at the same host path (so absolute paths that tools write into the config, such as hook scripts, resolve), read-write | `ccc`, `pic`, `cpc` |
| `~/.agents` (shared skills) | `/home/agent/.agents`, read-write | all |
| `~/.ssh/known_hosts` | `/home/agent/.ssh/known_hosts`, read-only | all |
| your ssh-agent socket | forwarded (below) | all |

Writable config means an edit on either side is live on the other. It also means code in the
container can change those files, and some run on the host later (for example hooks in
`~/.claude/settings.json`). Mount only what you accept an agent writing to. A mount is added
only when the host path exists. Mount points are created inside the agent home as you, so
nothing there is owned by root.

SSH keys are never mounted. The launcher forwards your ssh-agent, so the agent can use the keys
without reading them: on Linux the socket in `$SSH_AUTH_SOCK`, on macOS Docker Desktop's agent
socket (its user is given group 0 to reach that root-owned socket). With no agent running,
nothing is forwarded.

On macOS, `gh` and the native CLIs keep logins in the Keychain, which a container cannot read.
Pass a token as a secret (below) or sign in once from inside the container.

## Mounting more: `mounts.conf`

`~/.config/agent-launcher/mounts.conf` adds mounts for every agent, and `mounts.<agent>.conf`
(`mounts.claude.conf`, `mounts.pi.conf`, `mounts.copilot.conf`) for one. One mount per line:

```
host-path[:container-path][:ro]
```

| Entry | Result |
|-------|--------|
| `$HOME/.kube` | read-write, at `/home/agent/.kube` (a path outside your home keeps its path) |
| `$HOME/.cache/pip:ro` | read-only |
| `$HOME/.aws:/opt/aws` | read-write at a path you choose |
| `$HOME/.config/gh` | a path that does not exist is skipped silently, so one list fits every machine |

`~`, `$HOME` and `${HOME}` expand; blank lines and `#` comments (also after an entry) are
ignored. Paths must be absolute and must not contain a comma. A file that is not a regular file
you own is ignored. A malformed entry (relative path, comma, bad target) is reported on stderr; a path that does not exist is skipped silently.
`mise run setup-dotfiles` seeds `mounts.conf` once, with the `~/.config/gh` entry.

## Secrets

Every secret in your sops store (`utility/secrets`, see [docs/secrets.md](../../docs/secrets.md))
reaches the agent as an environment variable. The store and its age key stay on the host: the
launcher runs `docker run` under `secrets exec`, which decrypts the store into its environment,
and passes each secret with `-e NAME`, a name without a value, so no value appears on a command
line or in `ps`. With no store, or without `secrets`, `sops` and `jq` on `PATH`, the agent starts
without secrets and nothing is printed; a store that cannot be decrypted gives one warning.

Every agent gets every secret, and code in the container can read them, as can `docker inspect`
on the running container. Keep only what agents may use in the store you run them with.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub, so it runs
offline and builds nothing. After building the image, `pic --version`, `cpc --version` and
`ccc --version` exercise the installed binaries without sending a prompt.

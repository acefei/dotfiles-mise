# Container launchers

Run `pic` (Pi), `cpc` (GitHub Copilot CLI) or `ccc` (Claude Code) from a project directory as
your regular user. The first launch builds the shared Docker image; later launches reuse it
until the recipe changes. Arguments go straight to the CLI. Inside Herdr the launcher marks the
host Docker client with the agent kind; no Herdr socket is mounted.

The launcher is the entry point for everything an agent needs from the host: its config,
your ssh-agent, common tool config such as `gh`, and secrets from your sops store. It starts
without warnings or errors on a machine that has none of those.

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
| `~/.claude`, `~/.pi`, `~/.copilot` | same name under `/home/agent`, read-write | `ccc`, `pic`, `cpc` |
| `~/.agents` (shared skills) | `/home/agent/.agents`, read-write | all |
| `~/.ssh/known_hosts` | `/home/agent/.ssh/known_hosts`, read-only | all |
| `utility/secrets` (this repo) | `/usr/local/bin/secrets`, read-only; the image has `sops` and `jq` | all |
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
[?]host-path[:container-path][:ro]
```

| Entry | Result |
|-------|--------|
| `$HOME/.kube` | read-write, at `/home/agent/.kube` (a path outside your home keeps its path) |
| `$HOME/.cache/pip:ro` | read-only |
| `$HOME/.aws:/opt/aws` | read-write at a path you choose |
| `?$HOME/.config/gh` | optional: no warning when the path is missing |

`~`, `$HOME` and `${HOME}` expand; blank lines and `#` comments (also after an entry) are
ignored. Paths must be absolute and must not contain a comma. A file that is not a regular file
you own is ignored. Anything skipped, other than a missing optional path, is reported on stderr.
`mise run setup-dotfiles` seeds `mounts.conf` once, with the optional `~/.config/gh` entry.

## Secrets: `secrets.conf`

Secrets stay on the host. `secrets.conf` (all agents) and `secrets.<agent>.conf` list names, one
per line. The launcher reads those names from your sops store with `utility/secrets`
(`secrets export --file ... --on-missing keep`) and passes them to `docker run` **by name**, so a
value never appears on a command line, and the agent sees them as environment variables. A name
that is not in the store, no store, or no `secrets`, `sops` or `jq` on your `PATH` (for example a non-login shell without mise's shims): nothing is passed, silently. A store
that exists but cannot be read gives one warning and the agent starts without secrets.

```
GITHUB_TOKEN
```

`mise run setup-dotfiles` seeds `secrets.conf` with `GITHUB_TOKEN` and `secrets.pi.conf` with
`NVIDIA_API_KEY`. Add secrets with `secrets set NAME`; see [docs/secrets.md](../../docs/secrets.md).
A value is visible to `docker inspect` on the container while it runs. The launcher shows the
`secrets` command's output only when it fails, so a tool installer's first-run progress (mise
installing `sops`) does not reach your terminal.

The `secrets` command is also inside the container, but it can only read a store it can reach.
The seeded `mounts.conf` mounts `~/.config/mise` (the sops store **and the age key**) read-only so
`secrets get` works there, as in the old `ccc`. That lets anything in the container decrypt your
whole store: read-only stops rewriting the key, not reading it. Delete that line to keep the key
on the host; the names in `secrets.conf` are still passed in as environment variables.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker and `secrets` with stubs, so it runs
offline and builds nothing. After building the image, `pic --version`, `cpc --version` and
`ccc --version` exercise the installed binaries without sending a prompt.

# Container launchers

Run `pic` (Pi), `cpc` (GitHub Copilot CLI), or `ccc` (Claude Code) from a
project directory as your regular user. The first launch builds the shared Docker
image; subsequent launches reuse it until the recipe changes. Arguments go
directly to the selected CLI. The launcher handles setup itself.

## Install

Docker must be installed first. On Linux, `mise run setup-system` installs it
(it uses `sudo`, shows what the Docker install script will run and asks first); on macOS install Docker Desktop or OrbStack.

`mise run setup-dotfiles` links every script in `utility/` into `~/.local/bin`,
including `pic`, `cpc` and `ccc`. Each is a symlink to `agent-launcher`, which
resolves its own location, so nothing else needs installing or adding to `PATH`.
Run `type -a ccc` to check that no older `ccc` comes first.

The image uses a digest-pinned Node LTS base. Pi is installed with
`--ignore-scripts` as recommended by its [upstream installation instructions](https://github.com/badlogic/pi-mono/tree/main/packages/coding-agent);
this skips npm lifecycle scripts for Pi and its dependencies, not for the other CLIs.

The current directory is writable at `/workspace`. Each CLI gets its own
persistent Docker home volume, `coding-agent-<uid>-<cli>`. Sign in with the
CLI's own provider flow; the launcher does not import host logins or settings.
Deleting a volume clears that CLI's saved login and session data.

The three names are symlinks to one script. Inside Herdr, it marks the host
Docker client with the selected agent kind; no Herdr socket is mounted.

## Default mounts

Every launcher bind-mounts these host paths into the container
**when they exist**, skipping silently if absent:

| Host path | Mounted at | Present for |
|-----------|------------|-------------|
| `~/.ssh` | `/home/agent/.ssh` | All agents |
| `~/.agents` | `/home/agent/.agents` | All agents (shared skills dir) |
| `~/.claude` | `/home/agent/.claude` | `ccc` only |
| `~/.pi` | `/home/agent/.pi` | `pic` only |
| `~/.config/gh` | `/home/agent/.config/gh` | `cpc` only |

The workspace (`$PWD`) is always mounted at `/workspace`.

## Adding more mounts

Cloud CLI configs (kubeconfig, Azure, AWS, Docker credentials, caches) — add
one path per line to `~/.config/agent-launcher/mounts.conf`:

```
# Same path inside the container
$HOME/.kube
$HOME/.azure

# Custom target, optionally readonly
$HOME/.aws:/home/agent/.aws
$HOME/.cache/pip:/host-cache/pip:ro
```

Blank lines and lines starting with `#` are ignored. The file must be a regular
file you own. Paths that do not exist on the host are skipped.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub and runs
offline. The GitHub Actions workflow runs it on every PR that changes the bundle.

After building the image locally, `pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.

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

## Default mounts (all readonly)

Every launcher bind-mounts these host paths into the container
**when they exist**. All are **readonly by default** — the container agent
cannot write back to your host files. Session tokens, auth updates, and skill
state go to the agent's own persistent home volume (`/home/agent`) inside the
container, not back to the host.

| Host path | Mounted at | Present for | Reason |
|-----------|------------|-------------|--------|
| `~/.ssh` | `/home/agent/.ssh` | All agents | Private keys for git over SSH |
| `~/.agents` | `/home/agent/.agents` | All agents | Shared skills folder (readonly) |
| `~/.claude` | `/home/agent/.claude` | `ccc` only | Settings, CLAUDE.md |
| `~/.pi` | `/home/agent/.pi` | `pic` only | Settings, models.json |
| `~/.config/gh` | `/home/agent/.config/gh` | `cpc` only | GitHub CLI auth config |

> **Why readonly?** If agent config dirs were writable, the container agent would
> write its session/token files back onto your host every run. That corrupts the
> host's login state and mixes container data with host data. Readonly means the
> agent reads your existing settings but keeps its own runtime state isolated.

## Adding more mounts

Cloud CLI configs (kubeconfig, Azure, AWS, Docker credentials, caches) — add
one path per line to `~/.config/agent-launcher/mounts.conf`. All mounts are
readonly by default. Append `:rw` for the small number of cases where the agent
must write back to the host (e.g. an agent that manages your kubeconfig).

```
# Readonly defaults — cloud credentials and configs the agent only reads
$HOME/.kube
$HOME/.azure
$HOME/.aws:/home/agent/.aws

# Writable — only when you know the agent needs to write to the host
$HOME/.docker/config.json:rw
```

| Syntax | Default | Notes |
|--------|---------|-------|
| `/host/path` | readonly | Mounted at the same absolute path |
| `/host/path:/container/path` | readonly | Custom container target |
| `/host/path:/container/path:ro` | readonly | Explicit readonly |
| `/host/path:/container/path:rw` | writable | **Only use when needed** |

Blank lines and lines starting with `#` are ignored. The file must be a regular
file you own. Paths that do not exist on the host are skipped.

## Where agent state actually lives

The container's writable filesystem:

| Data | Location | Why this works |
|------|----------|---------------|
| Session tokens, auth state | Container home volume `/home/agent` | Each agent has its own persistent volume; deleting it is a clean reset |
| Skill memory (SQLite, etc.) | Container home volume `/home/agent` | Memory skills like Recall/Lore write to `/home/agent/.agents/...`, not to your host |
| Workspace | Bind mount `/workspace` | The project files you're editing — the only thing writable from host to container (other than `:rw` mounts) |

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub and runs
offline. The GitHub Actions workflow runs it on every PR that changes the bundle.

After building the image locally, `pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.

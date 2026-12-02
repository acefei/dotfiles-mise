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

The current directory is writable at `/workspace`.

The three names are symlinks to one script. Inside Herdr, it marks the host
Docker client with the selected agent kind; no Herdr socket is mounted.

## Mounts — writable by default

Everything is writable by design. The container sees and uses the **exact same
files** as your host. Edits on either side appear immediately on the other.

### Agent home

Each agent's container home is **bound to a real directory under `$HOME`**:

```
~/.local/share/agent-home/claude/   ← ccc's /home/agent
~/.local/share/agent-home/pi/       ← pic's /home/agent
~/.local/share/agent-home/copilot/  ← cpc's /home/agent
```

- Auto-created on first launch — nothing to set up
- A regular directory you can `ls`, `cp -r`, `tar`, delete freely
- Survives `docker system prune` — it's not a Docker volume
- Delete it to wipe that agent's session/token state

### Default host config mounts (all writable)

| Host path | Mounted at | Present for |
|-----------|------------|-------------|
| `~/.ssh` | `/home/agent/.ssh` | All agents |
| `~/.agents` | `/home/agent/.agents` | All agents (shared skills) |
| `~/.claude` | `/home/agent/.claude` | `ccc` only |
| `~/.pi` | `/home/agent/.pi` | `pic` only |
| `~/.config/gh` | `/home/agent/.config/gh` | `cpc` only |

Because these are writable binds:
- **Skill edits on the host** → container sees them next command
- **Container `auth login`** → updates your host's token
- **Container writes skill data (SQLite, etc.)** → visible on the host
- No separate "container state" vs "host state" — it's all one state

## Mounting more paths

Cloud CLI configs, Docker credentials, caches — add one line per path to
`~/.config/agent-launcher/mounts.conf`. Default writable; append `:ro` for
readonly.

```
# Simple — mount at same path, writable
$HOME/.kube
$HOME/.azure
$HOME/.docker/config.json

# Custom target
$HOME/.aws:/home/agent/.aws

# Readonly when the agent truly shouldn't write back
$HOME/.cache/pip:ro
```

| Syntax | Default |
|--------|---------|
| `path` | writable, same path |
| `path:target` | writable, custom target |
| `path:ro` | readonly, same path |
| `path:target:ro` | readonly, custom target |

Blank lines and `#` comments are ignored. Paths that don't exist on the host
are silently skipped.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub and runs
offline. The GitHub Actions workflow runs it on every PR that changes the bundle.

After building the image locally, `pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.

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

## Mounts

Everything is writable by design. The container works on the same files as your
host, so an edit on either side is visible to the other immediately.

### Agent home

Each agent's container home is a real directory under `$HOME`, created on first
launch:

```
~/.local/share/agent-home/claude/    <- ccc's /home/agent
~/.local/share/agent-home/pi/        <- pic's /home/agent
~/.local/share/agent-home/copilot/   <- cpc's /home/agent
```

It is a normal directory, so you can list, copy or delete it, and it survives
`docker system prune`. Deleting it clears that CLI's saved login and session data.

### Host config, mounted read-write

| Host path | Mounted at | Used by |
|-----------|------------|---------|
| `~/.ssh` | `/home/agent/.ssh` | all agents |
| `~/.agents` | `/home/agent/.agents` | all agents (shared skills) |
| `~/.claude` | `/home/agent/.claude` | `ccc` |
| `~/.pi` | `/home/agent/.pi` | `pic` |
| `~/.config/gh` | `/home/agent/.config/gh` | `cpc` |

Because these are writable binds, a skill edited on the host is live in the
container at the next command, and what the agent writes (tokens, session state,
skill data) lands back on the host. There is one state, not a container copy.

A mount is added only when the host path exists; missing ones are skipped
silently.

### Mounting more paths

Add one path per line to `~/.config/agent-launcher/mounts.conf`. Entries are
writable unless you append `:ro`.

```
# Cloud and container credentials
$HOME/.kube
$HOME/.azure
$HOME/.aws:/home/agent/.aws
$HOME/.docker/config.json

# Read-only caches
$HOME/.cache/pip:ro
```

| Syntax | Result |
|--------|--------|
| `path` | writable, mounted at the same path |
| `path:target` | writable, mounted at `target` |
| `path:ro` | read-only, same path |
| `path:target:ro` | read-only, mounted at `target` |

Blank lines and lines starting with `#` are ignored, and a leading `~` is
expanded. The file must be a regular file you own; paths that do not exist are
skipped.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub, so it runs
offline and builds nothing. The launcher workflow runs it on pull requests that
change the bundle. After building the image locally, `pic --version`,
`cpc --version` and `ccc --version` exercise the installed binaries without
sending a prompt.

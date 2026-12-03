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

The container works on the same files as your host, so an edit on either side is
visible to the other immediately. Only the paths below are shared, and your SSH keys
are not among them.

Run the agent from a project directory. The launcher refuses to start in your home
directory, or in a directory that contains it, because the agent would then see
everything in it, including the credentials that are deliberately not mounted.

### Agent home

Each agent's container home is a real directory under `$HOME`, created on first
launch with mode `0700` because it holds that CLI's login:

```
~/.local/share/agent-home/claude/    <- ccc's /home/agent
~/.local/share/agent-home/pi/        <- pic's /home/agent
~/.local/share/agent-home/copilot/   <- cpc's /home/agent
```

It is a normal directory, so you can list, copy or delete it, and a plain
`docker system prune` leaves it alone. Deleting it clears that CLI's saved login and
session data. The launcher creates the mount points inside it as you, so nothing in it
is owned by root.

### Host config, mounted read-write

| Host path | Mounted at | Used by |
|-----------|------------|---------|
| `~/.agents` | `/home/agent/.agents` | all agents (shared skills) |
| `~/.claude` | `/home/agent/.claude` | `ccc` |
| `~/.pi` | `/home/agent/.pi` | `pic` |
| `~/.copilot` | `/home/agent/.copilot` | `cpc` |

Because these are writable binds, a skill edited on the host is live in the
container at the next command, and what the agent writes (tokens, session state,
skill data) lands back on the host. There is one state, not a container copy.

That also means code running in the container can change these files, and some of
them run on the host later (for example hooks in `~/.claude/settings.json`), and
a login such as `~/.config/gh` is a token. Mount only what you accept an agent writing to.
A mount is added only when the host path exists.

On macOS, `gh` and the native CLIs keep their logins in the Keychain, which a container cannot
read, so a login made on the Mac is not visible inside the container. Sign in once from inside
(`/login` in `cpc`); on Linux the container has no Keychain, so Copilot CLI then stores the
login in the mounted `~/.copilot`, which means it lives in a file on the host.

### SSH

`~/.ssh` is never mounted, so a private key cannot be read or copied by the agent.
Instead the launcher forwards your running ssh-agent, and the agent can use your keys
(`git` over SSH, `ssh`) without seeing them:

- Linux: the socket in `$SSH_AUTH_SOCK` is mounted at `/run/ssh-agent.sock`.
- macOS: the Docker Desktop agent socket `/run/host-services/ssh-auth.sock` is mounted. It is owned by root
  inside Docker's VM, so the container user also gets group 0 to connect to it. It still runs as you.

With no agent running, nothing is forwarded; start one and add a key (`ssh-add`).
If `~/.ssh/known_hosts` exists it is mounted read-only so known hosts are not asked
about again.

### Mounting more paths

`mise run setup-dotfiles` creates `~/.config/agent-launcher/mounts.conf` once, with the
`~/.config/gh` entry, and never overwrites it. Add one path per line to that file. Entries are
writable unless you add `:ro`.

```
# GitHub CLI login, so every agent can clone and push code
$HOME/.config/gh

# Cloud and container credentials
$HOME/.kube
$HOME/.azure
$HOME/.aws:/opt/aws
$HOME/.docker/config.json

# Read-only caches
$HOME/.cache/pip:ro
```

| Syntax | Result |
|--------|--------|
| `path` | writable, at the same place under `/home/agent` (`$HOME/.kube` becomes `/home/agent/.kube`); a path outside your home keeps its own path |
| `path:target` | writable, mounted at `target` |
| `path:ro` | read-only, same place as above |
| `path:target:ro` | read-only, mounted at `target` |

Blank lines and lines starting with `#` are ignored. A leading `~`, `$HOME` and
`${HOME}` are expanded. Paths must be absolute and must not contain a comma. The file
must be a regular file you own. An entry that is skipped (path not found, relative
path, comma, bad target) is reported on stderr each time you launch.

To give a credential to one CLI only, put it in `mounts.<agent>.conf` next to it
(`mounts.claude.conf`, `mounts.pi.conf`, `mounts.copilot.conf`). It has the same
syntax and is read after `mounts.conf`, for that agent only.

## Tests

`bash agents/container/test-launchers.sh` replaces Docker with a stub, so it runs
offline and builds nothing. The launcher workflow runs it on pull requests that
change the bundle. After building the image locally, `pic --version`,
`cpc --version` and `ccc --version` exercise the installed binaries without
sending a prompt.

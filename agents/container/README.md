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

## Default mounts and mounts.conf

Every launcher automatically bind-mounts these host paths into the container
**when they exist**, skipping silently if absent:

| Host path | Mounted at | Purpose |
|-----------|------------|---------|
| `~/.ssh` | `~/.ssh` | SSH keys for git over SSH |
| `~/.config/agent-launcher` | same path | The mounts.conf and per-agent hooks |

The workspace (`$PWD`) is always mounted at `/workspace` and each agent has its
own persistent Docker home volume at `/home/agent`.

To mount additional directories — cloud CLI configs, kubeconfig, Docker
credentials, caches — add one path per line to
`~/.config/agent-launcher/mounts.conf` (or `$AGENT_LAUNCHER_HOOKS/mounts.conf`):

```
# mount at the same path inside the container
~/.kube
~/.azure

# custom target, optionally readonly
~/.aws:/home/agent/.aws
~/.cache/pip:/host-cache/pip:ro
```

Blank lines and lines starting with `#` are ignored. The file must be a regular
file you own. Paths that do not exist on the host are skipped.

## Extending a launcher

For per-agent overrides or flags that mounts.conf cannot express, put a bash
file at `~/.config/agent-launcher/<agent>.bash` (`claude`, `copilot` or
`pi`; set `AGENT_LAUNCHER_HOOKS` to use another directory). The launcher sources it
just before `docker run`, after the default mounts and mounts.conf have been added.
A hook may:

- append to the `flags` array, for example `flags+=(--mount "type=bind,source=$HOME/.config/x,target=/x,readonly")`;
- change `home_volume` to give the agent a separate home volume;
- run host-side commands. `HERDR_AGENT` is not set yet, so they are not mistaken for the agent.

A hook that exits non-zero stops the launch. It runs as you with no sandbox, so only
install hooks you trust. Do not exec `docker` from a hook: the launcher does that.

The launcher workflow runs `bash agents/container/test-launchers.sh` on pull
requests that change the bundle. You can also run it locally. After building,
`pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.

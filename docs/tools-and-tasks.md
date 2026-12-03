# Tools and setup tasks

The tools come from `config/mise/tools.toml`. The tasks come from `mise.toml` and `.mise/tasks/`. Those files are the
source of truth; this page says what each entry is for. When you add or remove an entry, change this page too.
To see the live state, run `mise ls` (tools) and `mise tasks` (tasks).

## Tools

`install.sh` links `config/mise/tools.toml` to `~/.config/mise/config.toml`, so every tool is on your PATH in any
directory, and `mise install` installs them. Every version is `latest`, except `node` (`lts`) and `rust` (`stable`).
Three kinds of entry are in use: a name from mise's registry (most of them), `github:` (a release binary of a GitHub
repo) and `npm:` (a global npm package, which needs `node`).

### Shell and search

| Tool | For |
| --- | --- |
| `bat` | `cat` with syntax highlighting |
| `direnv` | Load an environment per directory |
| `fd` | Fast `find` |
| `fzf` | Fuzzy finder; `setup-shell` writes its bash completion |
| `jq` | JSON processor; the `secrets` script and the Pi model tests use it, and so does the Stop hook of the `speak-aloud` plugin |
| `just` | Command runner |
| `ripgrep` | Fast recursive `grep` |
| `usage` | Needed by the mise completions |
| `yq` | YAML, JSON and TOML processor |

### Git and GitHub

| Tool | For |
| --- | --- |
| `delta` | Syntax-highlighting pager for `git diff` |
| `gh` | GitHub CLI; `setup-shell` writes its bash completion |
| `github:extrawurst/gitui` | Terminal UI for git |
| `lazygit` | Terminal UI for git |

### Languages and runtimes

| Tool | For |
| --- | --- |
| `go` | Go toolchain |
| `node` | Node.js (`lts`); the `npm:` entries need it |
| `ruff` | Python linter and formatter; `pi-lens` uses the one on the PATH (see [Lint config for pi-lens](pi.md#lint-config-for-pi-lens)) |
| `rust` | Rust toolchain (`stable`) |
| `uv` | Python package and script runner |

### Secrets

| Tool | For |
| --- | --- |
| `age` | The encryption key of the secrets store |
| `sops` | The encrypted file format of the secrets store |

Both are used by `utility/secrets`; see [secrets.md](secrets.md).

### AI agents and infrastructure

| Tool | For |
| --- | --- |
| `npm:@anthropic-ai/claude-code` | Claude Code; see [claude-code.md](claude-code.md) |
| `npm:@earendil-works/pi-coding-agent` | Pi; see [pi.md](pi.md) |
| `herdr` | Terminal workspace for parallel agents; see [herdr.md](herdr.md) |
| `terraform` | Infrastructure as code |

### Environment

The `[env]` table of the same file sets two variables:

| Variable | Value | Why |
| --- | --- | --- |
| `PATH` | `~/.local/bin` first | `setup-shell` and `setup-dotfiles` put their files there |
| `EDITOR` | `vi` | Default editor |

## Setup tasks

`install.sh` installs mise and runs `mise run bootstrap` (`install.sh --update` pulls the repo first). `bootstrap`
runs the tasks below in parallel, except that a task waits for the tasks it depends on:

```
bootstrap
├── setup-shell
├── setup-dotfiles
└── setup-agents ── setup-secrets ── setup-dotfiles
```

Run one task with `mise run <name>`. Each task is safe to run again. Inside a task, `$MISE_PROJECT_ROOT` is this repo.

`setup-shell`, `setup-dotfiles` and `setup-agents` work in steps. A step is a function in `lib/`, and the task runs the
steps one after another. A failed step does not stop the next one; the task reports the failed steps at the end and
exits 1.

| Task | Steps and what they do | Depends on |
| --- | --- | --- |
| `bootstrap` | Runs the three tasks of the tree above. It is defined in `mise.toml`; the others are scripts in `.mise/tasks/` | `setup-shell`, `setup-dotfiles`, `setup-agents` |
| `setup-shell` | Steps in `lib/shell.sh`. `setup_bash` builds bash 5+ into `~/.local` only when neither the bash on the PATH nor `~/.local/bin/bash` is version 5 or newer (macOS), and adds one `source` line for `shell/profile` to `~/.bash_profile` and `~/.bashrc`. `setup_completions` builds `bash-completion` into `~/.local` when it is missing, downloads the git completion and `git-prompt.sh` for your git version, and writes the completions of `fzf`, `mise` and `gh` | None |
| `setup-dotfiles` | Steps in `lib/dotfiles.sh`. `setup_utility` links every script of `utility/` into `~/.local/bin`. `setup_agent_launcher` copies the files of `config/agent-launcher/` to `~/.config/agent-launcher/` once and keeps any that exist: `mounts.conf` (extra mounts, with an optional `~/.config/gh` entry) and `secrets.conf` / `secrets.pi.conf` (names of secrets from your sops store that the container launchers pass to the agents as environment variables). `setup_git` links `~/.gitignore_global` and adds an `[include]` of the repo `gitconfig` to `~/.gitconfig` once (see [config-strategy.md](config-strategy.md)). `setup_tmux` links `~/.tmux.conf` and installs the `tpm` plugins. `setup_vim` links `~/.vimrc` and installs the plugins | None |
| `setup-secrets` | Stores `NVIDIA_API_KEY` in the secrets store. In CI it does nothing, because the key stays in the environment; without a terminal, or when the key is already stored, it skips (see [the NVIDIA API key](pi.md#nvidia-api-key)) | `setup-dotfiles` |
| `setup-agents` | Steps in `lib/agents/`: VSCode, Claude Code, Pi, Herdr and skills, then it reports each step that failed (see the README). The Herdr step copies the Herdr config once, checks it, installs the Herdr integrations for Pi and Claude Code (see [herdr.md](herdr.md)). The skills step ends with the duplicate-skill audit, which removes the copies it can prove redundant (see [skills.md](skills.md)) | `setup-secrets` |
| `setup-system` | Step in `lib/system.sh`. `setup_docker` installs Docker Engine on Linux with Docker's `get.docker.com` script (apt, dnf and others; installs `docker-ce` from Docker's own repo). It downloads the script to a file, shows its `--dry-run` output, asks, then runs it with `sudo`; it never pipes it into `sh`. It is the only task that uses `sudo`, so it is not in `bootstrap`: run it by hand. It skips when `docker info` already works, and does nothing in CI or without a terminal. On macOS it only tells you to install Docker Desktop or OrbStack | none |

To add a tool or a task, see [how-to.md](how-to.md).

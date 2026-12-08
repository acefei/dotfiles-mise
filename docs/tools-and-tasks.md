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
| `setup-dotfiles` | Steps in `lib/dotfiles.sh`. `setup_utility` links every script of `utility/` into `~/.local/bin`, among them the agent commands `ccc`, `cpc` and `pic` (see [agent-commands.md](agent-commands.md)). `setup_git` links `~/.gitignore_global` and adds an `[include]` of the repo `gitconfig` to `~/.gitconfig` once (see [config-strategy.md](config-strategy.md)). `setup_tmux` links `~/.tmux.conf` and installs the `tpm` plugins. `setup_vim` links `~/.vimrc` and installs the plugins | None |
| `setup-secrets` | Stores `NVIDIA_API_KEY` in the secrets store. In CI it does nothing, because the key stays in the environment; without a terminal, or when the key is already stored, it skips (see [the NVIDIA API key](pi.md#nvidia-api-key)) | `setup-dotfiles` |
| `setup-agents` | Steps in `lib/agents/`: VSCode, Claude Code, Copilot CLI, Pi, Herdr and skills, then it reports each step that failed (see the README). The Herdr step copies the Herdr config once, checks it, installs the Herdr integration for Pi (see [herdr.md](herdr.md)). The skills step ends with the duplicate-skill audit, which removes the copies it can prove redundant (see [skills.md](skills.md)) | `setup-secrets` |

To add a tool or a task, see [how-to.md](how-to.md).

## Optional daily repo sync

`mise run setup-repo-sync` schedules a 09:00 local-time check of `~/dotfiles-mise` and
`~/XSEng/agent-accelerator`. It uses a macOS LaunchAgent or a Linux systemd user timer, not root.
It fetches `origin/main` and fast-forwards only a clean `main`. Local edits, untracked files,
an in-progress Git operation, a different branch, or unpublished commits cause a skip.
It never invokes `git rs`, bootstrap, or a plugin installer. Rerun the setup task to deploy changes
to the scheduler or its installed script.

| | Inspect | Turn off |
|---|---|---|
| macOS | `launchctl print gui/$(id -u)/io.github.acefei.sync-agent-repos`; log: `~/Library/Logs/sync-agent-repos.log` | `launchctl bootout gui/$(id -u)/io.github.acefei.sync-agent-repos`, then remove `~/Library/LaunchAgents/io.github.acefei.sync-agent-repos.plist` |
| Linux | `systemctl --user list-timers sync-agent-repos.timer`; log: `journalctl --user -u sync-agent-repos.service` | `systemctl --user disable --now sync-agent-repos.timer` |

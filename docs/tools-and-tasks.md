# Tools and setup tasks

The tools come from `config/mise/tools.toml`. The tasks come from `mise.toml` and `.mise/tasks/`. Those files are the
source of truth. Read the comments there for what each entry is for.
To see the live state, run `mise ls` (tools) and `mise tasks` (tasks).

## Tools

`install.sh` links `config/mise/tools.toml` to `~/.config/mise/config.toml`, so every tool is on your PATH in any
directory, and `mise install` installs them. Every version is `latest`, except `node` (`lts`) and `rust` (`stable`).
Three kinds of entry are in use. To add a tool, add one line under `[tools]` and run `mise install`:

```toml
ripgrep = "latest"                    # a name from mise's registry (most of them)
"github:owner/repo" = "latest"        # a release binary of a GitHub repo
"npm:some-cli" = "latest"             # a global npm package, which needs node
```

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
| `setup-dotfiles` | Steps in `lib/dotfiles.sh`. `setup_utility` links every script of `utility/` into `~/.local/bin`, among them the agent commands `ccc`, `cpc` and `pic` (see [agent-commands.md](agent-commands.md)). `setup_git` links `~/.gitignore_global` and adds an `[include]` of the repo `gitconfig` to `~/.gitconfig` once (see [config-strategy.md](config-strategy.md)). `setup_tmux` links `~/.tmux.conf` and installs the `tpm` plugins. `setup_vim` links `~/.vimrc` and installs the plugins. `setup_sync_schedule` loads the daily `sync-src` job, except in CI (see [Daily repo sync](#daily-repo-sync)) | None |
| `setup-secrets` | Stores `NVIDIA_API_KEY` in the secrets store. In CI it does nothing, because the key stays in the environment; without a terminal, or when the key is already stored, it skips (see [the NVIDIA API key](pi.md#nvidia-api-key)) | `setup-dotfiles` |
| `setup-agents` | Steps in `lib/agents/`: VSCode, Claude Code, Copilot CLI, Pi, Herdr and skills, then it reports each step that failed (see the README). The Herdr step copies the Herdr config once, checks it, installs the Herdr integration for Pi (see [herdr.md](herdr.md)). The skills step ends with the duplicate-skill audit, which reports duplicates and removes nothing (see [skills.md](skills.md)) | `setup-secrets` |

To add a task, write an executable script `.mise/tasks/setup-foo` (no extension), add `"setup-foo"` to the
`depends` list of `bootstrap` in `mise.toml`, and add a row above. Make it safe to re-run:

```bash
#!/usr/bin/env bash
#MISE description="Install foo config"
set -euo pipefail

install -m 644 "$MISE_PROJECT_ROOT/config/foo/foo.conf" "$HOME/.foo.conf"
```

## Daily repo sync

`sync-src` (in `utility/`) fast-forwards the default branch of every clone under `~/src/<owner>/<repo>`. It
tries plain git with credential helpers off first; if git cannot read or sync the repo, it falls back to
`gh repo sync`, which brings its own GitHub login. A repo neither git nor gh can read is skipped. It updates a
checked-out branch through the worktree that has it, stashing uncommitted changes before the fast-forward and
restoring them afterwards; a branch with commits not on origin is skipped. It exits 1 when syncing fails or a
stash restore conflicts, in which case the stash is kept. Failed repos are appended with timestamps to
`~/.local/state/sync-src/failures.log` (override with `SYNC_SRC_FAIL_LOG`). Run it by hand as
`secrets exec -- sync-src`.

`config/mise/tools.toml` declares the schedule, daily at 09:00, and `setup_sync_schedule` applies it with
`mise bootstrap`. The job runs `secrets exec -- sync-src`, because without the environment's `GITHUB_TOKEN`, gh
uses its keyring account, which may not see the private repos.

| | Inspect | Turn off |
| --- | --- | --- |
| macOS | `mise bootstrap macos launchd-agents status`; log: `~/Library/Logs/sync-src.log` | `launchctl bootout gui/$(id -u)/dev.mise.sync-src`, then remove `~/Library/LaunchAgents/dev.mise.sync-src.plist` |
| Linux | `systemctl --user list-timers dev.mise.sync-src-daily.timer`; log: `journalctl --user -u dev.mise.sync-src` | `systemctl --user disable --now dev.mise.sync-src-daily.timer` |

`setup-dotfiles` loads the job again. To stop it for good, delete its sections from `config/mise/tools.toml` first.

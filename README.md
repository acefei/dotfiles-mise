# dotfiles

[![Installation on Various OS](https://github.com/acefei/dotfiles-mise/actions/workflows/test-install.yml/badge.svg?branch=main)](https://github.com/acefei/dotfiles-mise/actions/workflows/test-install.yml)

Personal development environment for Linux and macOS, managed by [mise](https://mise.jdx.dev). Rootless - nothing requires sudo.

## Quick start

```bash
# Full bootstrap (interactive, prompts for NVIDIA API key)
curl -fsSL https://raw.githubusercontent.com/acefei/dotfiles-mise/main/install.sh | sh

# GitHub Actions / CI: pre-set NVIDIA_API_KEY env var
export NVIDIA_API_KEY=<your key>
curl -fsSL https://raw.githubusercontent.com/acefei/dotfiles-mise/main/install.sh | sh
```

## Project layout

```
dotfiles/
├── mise.toml                    # The bootstrap task
├── install.sh                   # Fresh-machine bootstrap entry point
├── lib/
│   ├── utils.sh                 # Shared bash helpers (run_steps, link_config, copy_once, …)
│   ├── shell.sh                 # Steps of setup-shell: bash 5+, completions
│   ├── dotfiles.sh              # Steps of setup-dotfiles: utility, git, tmux, vim
│   └── agents/                  # One file per agent step of setup-agents
├── shell/
│   ├── profile                  # Interactive shell setup, sourced from ~/.bash_profile; sources every shell/_*
│   └── _aliases, _functions, _fzf, _git, _prompt, _ssh, _tmux, _worktree
├── config/
│   ├── mise/tools.toml          # Tools + env, linked to ~/.config/mise/config.toml
│   ├── git/                     # gitconfig, gitignore_global
│   ├── herdr/                   # config.toml
│   ├── tmux/                    # tmux.conf, tpm_installer
│   └── vim/                     # vimrc, plug_installer
├── agents/
│   ├── AGENTS.md                # Personal instructions for Claude Code, Copilot CLI and Pi
│   ├── claude/                  # settings.json, CLAUDE.md
│   ├── copilot/                 # settings.json
│   ├── pi/                      # settings.json, models.json, pi-fff.json, lint/ (ruff, shellcheck, editorconfig)
│   └── vscode/                  # settings.json, keybindings.json, extensions.txt
├── utility/                     # Scripts symlinked to ~/.local/bin
├── tests/                       # Tests for the helper scripts (uv run tests/<file>)
├── docs/                        # Details: tools and tasks, agents, config strategy, secrets, git, tmux
└── .mise/tasks/                 # One executable script per setup-* task
```

Two mise files, on purpose: `config/mise/tools.toml` is your **global** config
(tools available in every directory), `mise.toml` holds this repo's **tasks**.

## Secrets

Tokens live in one sops-encrypted JSON file, with age as the key: `secrets init`, `secrets set NAME`,
`secrets exec -- <command>` ([docs/secrets.md](docs/secrets.md)). `ccc`, `cpc` and `pic` start Claude Code,
Copilot CLI and Pi this way ([docs/agent-commands.md](docs/agent-commands.md)).

## Philosophy

**Tools** are anything `mise` can install and version-manage. **Tasks** are idempotent scripts that wire config files, generate completions, or do one-time setup steps that a package manager can't handle.

- Prefer a tool entry when: something has versioned releases and you want `mise install` / `mise upgrade` to manage it.
- Prefer a task when: setup is stateful (symlinking, building from source, writing config files) or needs OS-aware logic.
- Keep tasks idempotent — re-running `mise run bootstrap` on an existing machine should be safe.

A config file is **linked**, **included**, **copied once** or **adopted**, depending on who writes it, not on how
often you change it. Examples, the include lines and the helper functions: [docs/config-strategy.md](docs/config-strategy.md).

## How to

- **Add a tool**: one line in `config/mise/tools.toml`, then `mise install`.
- **Add a task**: an executable `.mise/tasks/setup-foo` and its name in the `depends` list of `mise.toml`.
- **Run tasks**: `mise tasks` lists them, `mise run setup-dotfiles` runs one, `mise run bootstrap` runs all.

Every tool and every setup task, with examples of adding one: [docs/tools-and-tasks.md](docs/tools-and-tasks.md).
The shell helpers: `git-help` and `wt-help` print [docs/git-alias.md](docs/git-alias.md) and
[docs/git-worktree.md](docs/git-worktree.md); the tmux ones are in [docs/tmux-claude.md](docs/tmux-claude.md).

## AI agent settings

`mise run setup-agents` is the one task for every agent. It runs these steps in order and
reports each step that failed:

| Step | Source | What it does |
| --- | --- | --- |
| VSCode | `lib/agents/vscode.sh`, `agents/vscode/` | Seeds settings and keybindings once, installs the extensions |
| Claude Code | `lib/agents/claude.sh`, `agents/claude/` | Seeds settings and `CLAUDE.md` once, imports `agents/AGENTS.md`, installs the shared marketplace plugins |
| Copilot CLI | `lib/agents/copilot.sh`, `agents/copilot/` | Seeds settings once (YOLO, Copilot Fusion), links `agents/AGENTS.md`, installs the same marketplace plugins |
| Pi | `lib/agents/pi.sh`, `agents/pi/` | Seeds settings, `models.json` and the lint files once, links `agents/AGENTS.md`, installs the extensions, tests the models |
| Herdr | `lib/agents/herdr.sh`, `config/herdr/` | Seeds the config once, checks it, connects Herdr to Pi |
| Skills | `lib/agents/skills.sh` | Installs standalone skills for the agents each entry names, then reports duplicates |

Every agent config is copied once ([docs/config-strategy.md](docs/config-strategy.md)), except the shared
[`agents/AGENTS.md`](agents/AGENTS.md), which is linked or imported. A tool that is not installed is skipped, except
in CI (`CI=true`), where a missing Claude Code, Copilot CLI, Pi or Herdr fails the task. The task depends on
`setup-secrets`, which asks for the NVIDIA key (see [docs/pi.md](docs/pi.md)).

Details for each agent:

| Doc | Covers |
| --- | --- |
| [docs/agent-commands.md](docs/agent-commands.md) | Native `ccc`, `cpc` and `pic`, secrets and setup checks |
| [docs/claude-code.md](docs/claude-code.md) | Marketplace setup, the settings seed, the status line, `CLAUDE.md` and machine-local custom settings |
| [docs/copilot-cli.md](docs/copilot-cli.md) | The settings seed: YOLO, Copilot Fusion and its tier |
| [docs/pi.md](docs/pi.md) | The NVIDIA models and key, the model tests, the extension list, extra models (`models.json`), lint config |
| [docs/skills.md](docs/skills.md) | Marketplace plugins, standalone skills and the duplicate-skill audit |
| [docs/herdr.md](docs/herdr.md) | The Herdr workspace config and integrations |

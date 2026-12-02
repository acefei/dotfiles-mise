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
├── mise.toml                    # Tools, env vars, and simple tasks
├── install.sh                   # Fresh-machine bootstrap entry point
├── lib/
│   ├── utils.sh                 # Shared bash helpers (is_mac, download, run_steps, …)
│   ├── shell.sh                 # Steps of setup-shell: bash 5+, completions
│   ├── dotfiles.sh              # Steps of setup-dotfiles: utility, git, tmux, vim
│   ├── system.sh                # Step of setup-system (sudo, by hand): Docker via get.docker.com
│   └── agents/                  # One file per agent step of setup-agents
├── shell/
│   ├── profile                  # Interactive shell setup, sourced from ~/.bash_profile
│   ├── dynamic_source_all       # Sources every shell/_* file at login
│   ├── _aliases
│   ├── _functions
│   ├── _fzf
│   ├── _git
│   ├── _prompt
│   └── _worktree
├── config/
│   ├── mise/tools.toml          # Tools + env, linked to ~/.config/mise/config.toml
│   ├── git/                     # gitconfig, gitignore_global
│   ├── herdr/                   # config.toml
│   ├── tmux/                    # tmux.conf
│   └── vim/                     # vimrc, plug_installer
├── agents/
│   ├── claude/                  # settings.json, CLAUDE.md
│   ├── pi/                      # settings.json, models.json, pi-fff.json, lint/ (ruff, shellcheck, editorconfig)
│   └── vscode/                  # settings.json, keybindings.json, extensions.txt
├── utility/                     # Scripts symlinked to ~/.local/bin
├── templates/                   # Cloud-init and Docker starter files
├── docs/                        # Details: tools and tasks, agents, how-to, config strategy, secrets, git, fzf
└── .mise/tasks/                 # One executable script per setup-* task
```

Two mise files, on purpose: `config/mise/tools.toml` is your **global** config
(tools available in every directory), `mise.toml` holds this repo's **tasks**.

## Secrets

Tokens live in one sops-encrypted JSON file, with age as the key. The store is
safe to commit; the key is not, and lives outside every repo.

```bash
secrets init                  # create the key; it makes you confirm the backup
secrets set GITHUB_TOKEN      # prompts, input hidden
secrets exec -- claude        # only that process sees the values
```

`secrets exec` reads the store directly, so nothing is injected into your shell just by entering a
directory. Export, import and the full reference: [docs/secrets.md](docs/secrets.md).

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

Examples and the re-run rule: [docs/how-to.md](docs/how-to.md). Every tool and every setup task, with what it
does and what it depends on: [docs/tools-and-tasks.md](docs/tools-and-tasks.md).

## AI agent settings

`mise run setup-agents` is the one task for every agent. It runs these steps in order and
reports each step that failed:

| Step | Source | What it does |
| --- | --- | --- |
| VSCode | `lib/agents/vscode.sh`, `agents/vscode/` | Seeds settings and keybindings once, installs the extensions |
| Claude Code | `lib/agents/claude.sh`, `agents/claude/` | Seeds settings, links `CLAUDE.md`, registers the marketplace, installs the plugins |
| Pi | `lib/agents/pi.sh`, `agents/pi/` | Seeds settings and `models.json`, links the lint files, installs the extensions, tests the models |
| Herdr | `lib/agents/herdr.sh`, `config/herdr/` | Seeds the config once, checks it, connects Herdr to Claude Code and Pi |
| Skills | `lib/agents/skills.sh` | Installs standalone skills for the agents each entry names, then removes the duplicates it can prove redundant and reports the rest |

A tool that is not installed is skipped with a message, except in CI (`CI=true`), where a missing
Claude Code, Pi or Herdr fails the task. Change what gets installed by editing the
lists at the top of the matching file: `CLAUDE_MARKETPLACES` and `CLAUDE_PLUGINS`, `PI_PACKAGES`,
`SKILL_SETS`. The task depends on `setup-secrets`, which asks for the NVIDIA key (see [docs/pi.md](docs/pi.md)).

Details for each agent:

| Doc | Covers |
| --- | --- |
| [docs/claude-code.md](docs/claude-code.md) | The plugins and their context cost, the settings seed, `CLAUDE.md` |
| [docs/pi.md](docs/pi.md) | The NVIDIA models and key, the model tests, the extension list, extra models (`models.json`), lint config |
| [docs/skills.md](docs/skills.md) | Standalone skills and the duplicate-skill audit |
| [docs/herdr.md](docs/herdr.md) | The Herdr workspace config and integrations |

## Development

```bash
mise run bootstrap          # Full setup
mise run setup-agents       # VSCode, Claude Code, Pi, Herdr, skills
```

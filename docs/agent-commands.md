# Agent commands: `ccc`, `cpc`, `pic`

Three commands start the coding agents natively on Linux or macOS, with your secrets in their environment.

| Command | Runs |
| --- | --- |
| `ccc` | `claude` (Claude Code) |
| `cpc` | `copilot` (GitHub Copilot CLI) |
| `pic` | `pi` |

The launchers live in [`utility/`](../utility/), which `setup-dotfiles` links into `~/.local/bin`.
Each delegates to `secrets exec -- <agent>`:

```bash
ccc    # secrets exec -- claude, with custom settings when present
cpc    # secrets exec -- copilot
pic    # secrets exec -- pi
```

- `ccc` adds `--settings "$HOME/.claude/settings.local.json"` only when both that file and
  `$HOME/.claude/settings.json` exist. See [Claude custom settings](claude-code.md#custom-settings).
  `cpc` and `pic` do not read these Claude settings.
- `secrets exec --` decrypts the sops store into the environment of the agent, and nowhere else: not your
  shell, not other commands (see [secrets.md](secrets.md)).
- `"$@"` hands every argument over unchanged, so `ccc -p "list my hosts"` sends one prompt. Without the quotes
  the prompt would split at each space.
- There is no fallback. Without a store, `secrets exec` stops with `no store at ... run 'secrets init'`; run
  `mise run setup-secrets` (or `secrets init`) once. To start an agent without secrets, call `claude`, `copilot`
  or `pi` itself.
- Every secret in the store reaches the agent and everything it starts: tools, hooks, MCP servers. Keep only
  what agents may use in that store.
- Run `type -a ccc` if a different `ccc` answers: an older one earlier on your `PATH` wins.
- Before it starts Claude Code, `ccc` runs `claude-trust-worktree`, which answers the "trust this folder" dialog for
  a git worktree under a trusted root: only `~/.herdr/worktrees` (where `herdr worktree create` puts worktrees), or
  the colon-separated `CLAUDE_TRUST_ROOTS`. Claude Code asks once per git project root, and a trusted parent folder does not cover a
  worktree or a clone, so a worktree per branch would mean one answer per branch. The tool writes
  `hasTrustDialogAccepted` for the launch folder and its git root only when they sit strictly inside a root
  (never the root itself, never past a symlink or `..`), and drops the entries of worktrees that are gone, so
  `~/.claude.json` keeps one entry per worktree that exists. Anything else still gets the dialog. You decide what
  the roots are: trusting a folder lets its `.claude/settings.json` and `.mcp.json` load. It needs `uv`; without it,
  or on an error, Claude Code just asks. Preview with `claude-trust-worktree --dry-run [PATH]`; test with
  `uv run tests/test_claude_trust_worktree.py`.

## Setup and checks

From this checkout, run `mise install`, `mise run setup-dotfiles` and `mise run setup-agents`.
These install the tools, link the launchers and seed the agent configs; `setup-agents` also depends on
`setup-secrets`. Complete each agent's own login or provider setup as needed.

Run checks on the machine where you intend to use the agents, not on a remote host:

```bash
type -a ccc cpc pic secrets
ccc --version
cpc --version
pic --version
```

Version output checks startup, not access to a service. For an end-to-end check, ask the agent to execute a
read-only command against the live service and inspect its actual tool output. An exit code of zero alone
does not prove it ran the command: it may have reported that permission was denied. In non-interactive
mode, allow the exact read-only command rather than granting unrestricted tool access.

## Agent config is copied once

Every agent step follows one rule, except for the [shared instructions](#shared-instructions-agentsmd): if no file
of that name exists, copy the seed from this repo; if one
exists, leave it alone. That covers the settings of Claude Code, Copilot CLI and Pi, `CLAUDE.md`, the Pi lint
files and the Herdr config. To take a newer seed, delete your file and run `mise run setup-agents` again.
Plugins and packages are still installed on every run: they add to the agent, they do not overwrite a file.

## Shared instructions (AGENTS.md)

[`agents/AGENTS.md`](../agents/AGENTS.md) holds your personal instructions for every project: what an agent can do
without asking, what needs your yes first (every remote write, commits, destructive git), what it must never do, and
how to work. Only you write it, so it is not copied: an edit in the repo is live in the next session of every agent.

| Agent | Loads it from | How `setup-agents` wires it |
| --- | --- | --- |
| Claude Code | `~/.claude/CLAUDE.md` | Appends `@<repo>/agents/AGENTS.md` once (`ensure_line`); Claude Code reads an `AGENTS.md` only as project instructions, and only when the project has no `CLAUDE.md` |
| Copilot CLI | `~/.copilot/copilot-instructions.md` (`$COPILOT_HOME` when set) | Symlink (`link_config`) |
| Pi | `~/.pi/agent/AGENTS.md` | Symlink (`link_config`) |

Copilot CLI does not read `~/AGENTS.md` or `~/.copilot/AGENTS.md`; `copilot instruction list` shows what it loads.
An existing file at a symlink path is moved to `<file>.backup` once. These are instructions, not enforcement: Copilot
starts in YOLO mode (see [copilot-cli.md](copilot-cli.md)), so to block a command outright use a deny rule such as
`--deny-tool='shell(git push)'`.

# Link, include, or copy

How a config file is installed depends on **who writes it**, not on how often you
change it.

| Who writes it | How it is installed | Examples |
|---|---|---|
| Only you | **Symlink** — edit it in the repo and the change is live at once; `git status` here is the whole drift report | `tmux.conf`, `vimrc`, `gitignore_global`, `utility/*`, `mise/tools.toml` |
| You **and** a tool | **Include** — one line in a machine-local file pulls in the repo file, so the tool writes locally and the repo stays clean | `~/.gitconfig`, `~/.bash_profile`, `~/.bashrc` |
| Mostly the tool | **Copy once, never clobber** — the repo file is a seed, drift is expected | Claude `settings.json`, VSCode `settings.json` / `keybindings.json`, Pi `settings.json` |
| You already have your own | **Adopt** — keep what is there and attach the repo's beside it | existing `~/.claude/CLAUDE.md`, `~/.pi/agent/AGENTS.md` |

Never symlink a file a tool rewrites. `git config --global` in particular writes
*through* a symlink, so a linked `~/.gitconfig` would put machine-local values in
this repo.

An include is a single appended line in that format's own directive, so whatever
else you keep in the file survives and a re-run never adds it twice:

```gitconfig
[include]                                    # ~/.gitconfig
	path = ~/dotfiles-mise/config/git/gitconfig
```
```bash
source ~/dotfiles-mise/shell/profile         # ~/.bash_profile, ~/.bashrc
```

Because the include goes last, this repo's settings win — put machine-specific
overrides *after* it if you need the opposite.

Adoption is what the last row means: an existing `~/.claude/CLAUDE.md` gets an
`@import` of the repo file appended. Whatever was there is kept. Anything replaced is moved to `<file>.backup` exactly
once — a second run never overwrites the first backup.

`lib/utils.sh` holds one helper per strategy: `link_config`, `ensure_line`,
`copy_once`, and `backup_once` beneath them.

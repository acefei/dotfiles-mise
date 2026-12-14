# Link, include, or copy

How a config file is installed depends on **who writes it**, not on how often you
change it.

| Who writes it | How it is installed | Examples |
|---|---|---|
| Only you | **Symlink** — edit it in the repo and the change is live at once; `git status` here is the whole drift report | `tmux.conf`, `vimrc`, `gitignore_global`, `utility/*`, `mise/tools.toml`, `agents/AGENTS.md` for Copilot CLI and Pi |
| You **and** a tool | **Include** — one line in a machine-local file pulls in the repo file, so the tool writes locally and the repo stays clean | `~/.gitconfig`, `~/.bash_profile`, `~/.bashrc`, `~/.claude/CLAUDE.md` (an `@` import of `agents/AGENTS.md`) |
| Mostly the tool | **Copy once, never clobber** — the repo file is a seed, drift is expected | Every agent config: Claude `settings.json` and `CLAUDE.md`, Copilot and Pi `settings.json`, the Pi lint files, the Herdr config, VSCode `settings.json` / `keybindings.json` |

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

The [shared Git config](../config/git/gitconfig) uses `Fei` and the GitHub
no-reply address for `@acefei` by default. To use a different identity in one
repository, set `user.name` and `user.email` there with `git config --local`.

Copy once is the rule for every agent config except `agents/AGENTS.md`: when a file of that name exists, even a symlink or an older copy, the
step keeps it and copies nothing. To take a newer seed, delete your file and run the step again. A symlink that
replaces a file moves it to `<file>.backup` exactly once — a second run never overwrites the first backup.

`lib/utils.sh` holds one helper per strategy: `link_config`, `ensure_line`,
`copy_once`, and `backup_once` beneath them.

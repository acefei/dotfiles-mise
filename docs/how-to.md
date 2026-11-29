# How to

## Adding a tool

Add one line to `config/mise/tools.toml` under `[tools]`, then `mise install`:

```toml
[tools]
ripgrep = "latest"                    # built-in (mise registry)
"github:owner/repo" = "latest"        # any GitHub release binary
"npm:some-cli" = "latest"             # global npm package
```

Add the tool to the list in [tools-and-tasks.md](tools-and-tasks.md) too.

## Adding a task

Write an executable script at `.mise/tasks/setup-foo` (no extension) and add
`"setup-foo"` to the `depends` list in `mise.toml`:

```bash
#!/usr/bin/env bash
#MISE description="Install foo config"
set -euo pipefail

install -m 644 "$MISE_PROJECT_ROOT/config/foo/foo.conf" "$HOME/.foo.conf"
```

`$MISE_PROJECT_ROOT` is this repo. Make it safe to re-run — `mise run bootstrap`
runs every task, and you should be able to run it any time.

Add the task to the table in [tools-and-tasks.md](tools-and-tasks.md) too.

## Running tasks

```bash
mise tasks                  # what's available
mise run setup-git          # just one
mise run bootstrap          # all of them, in parallel
```

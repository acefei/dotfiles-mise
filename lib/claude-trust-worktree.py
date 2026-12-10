#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Pre-answer Claude Code's "trust this folder" dialog for git worktrees under a few designated roots.

Claude Code asks once per git project root, and a trusted parent folder does not cover a git worktree or clone,
so a worktree per branch would mean one answer per branch. This records that answer for the project folders that
sit under a designated root (a folder you decided to trust), and drops the entries of folders that are gone, so
~/.claude.json holds one entry per worktree that exists.

Roots: $CLAUDE_TRUST_ROOTS (colon-separated), else only ~/.herdr/worktrees, where `herdr worktree create` puts them.
Only a folder strictly inside a root is trusted, never the root itself or anything a symlink or `..` leads out of it.

usage: claude-trust-worktree [--dry-run] [PATH]    PATH defaults to the current directory
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

DEFAULT_ROOTS = ("~/.herdr/worktrees",)
TRUST_KEY = "hasTrustDialogAccepted"


def roots(environ=os.environ):
    raw = environ.get("CLAUDE_TRUST_ROOTS")
    entries = raw.split(":") if raw else DEFAULT_ROOTS
    return tuple(Path(e).expanduser().resolve() for e in entries if e)


def strictly_inside(path, root_list):
    return any(path != root and path.is_relative_to(root) for root in root_list)


def git_toplevel(cwd):
    result = subprocess.run(["git", "-C", str(cwd), "rev-parse", "--show-toplevel"],
                            capture_output=True, text=True, check=False)
    return Path(result.stdout.strip()).resolve() if result.returncode == 0 and result.stdout.strip() else None


def trust_targets(cwd, root_list):
    """The folders Claude may key the trust answer on: the launch folder and its git root, if under a root."""
    candidates = {cwd.resolve()}
    top = git_toplevel(cwd)
    if top is not None:
        candidates.add(top)
    return sorted(p for p in candidates if strictly_inside(p, root_list))


def plan(config, targets, root_list):
    """Return (new config, trusted paths, pruned paths). The input config is not modified."""
    projects = config.get("projects", {})
    gone = [k for k in projects if strictly_inside(Path(k), root_list) and not Path(k).exists()]
    kept = {k: v for k, v in projects.items() if k not in gone}
    trusted = [str(t) for t in targets if not kept.get(str(t), {}).get(TRUST_KEY)]
    updated = {**kept, **{p: {**kept.get(p, {}), TRUST_KEY: True} for p in trusted}}
    return {**config, "projects": updated}, trusted, gone


def write_atomically(path, config):
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(config, handle, indent=2, ensure_ascii=False)
            handle.write("\n")
        os.chmod(tmp, path.stat().st_mode & 0o777)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def run(argv, environ=os.environ):
    args = [a for a in argv if a != "--dry-run"]
    dry_run = len(args) != len(argv)
    cwd = Path(args[0] if args else os.getcwd())
    config_path = Path(environ.get("CLAUDE_JSON", "~/.claude.json")).expanduser()
    if not config_path.is_file():
        return 0
    try:
        config = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as err:
        print(f"claude-trust-worktree: cannot read {config_path}: {err}", file=sys.stderr)
        return 1

    root_list = roots(environ)
    new_config, trusted, gone = plan(config, trust_targets(cwd, root_list), root_list)
    if not trusted and not gone:
        return 0
    prefix = "would " if dry_run else ""
    for path in trusted:
        print(f"claude-trust-worktree: {prefix}trust {path}", file=sys.stderr)
    for path in gone:
        print(f"claude-trust-worktree: {prefix}drop the entry of missing {path}", file=sys.stderr)
    if not dry_run:
        write_atomically(config_path, new_config)
    return 0


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))

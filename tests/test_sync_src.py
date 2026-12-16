#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Tests for utility/sync-src. Run: uv run tests/test_sync_src.py"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "utility" / "sync-src"

# Stands in for gh: logs the directory and arguments of each call, and answers
# `repo view` with the default branch unless FAKE_GH_FAIL is set.
FAKE_GH = """#!/bin/sh
printf '%s|%s\\n' "$PWD" "$*" >> "$FAKE_GH_LOG"
if [ "$1 $2" = "repo view" ]; then
    [ -z "${FAKE_GH_FAIL:-}" ] || exit 1
    echo main
fi
"""


class SyncSrc(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.root = self.base / "src"
        fake_bin = self.base / "bin"
        fake_bin.mkdir()
        (fake_bin / "gh").write_text(FAKE_GH)
        (fake_bin / "gh").chmod(0o755)
        self.gh_log = self.base / "gh.log"
        self.env = {
            **os.environ,
            "PATH": f"{fake_bin}{os.pathsep}{os.environ['PATH']}",
            "FAKE_GH_LOG": str(self.gh_log),
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
        }

    def git(self, *args, cwd):
        return subprocess.run(
            ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
            cwd=cwd, env=self.env, check=True, capture_output=True, text=True,
        ).stdout.strip()

    def origin(self, branch):
        bare = self.base / f"origin-{branch}.git"
        if not bare.exists():
            seed = self.base / f"seed-{branch}"
            self.git("init", "-q", "-b", branch, str(seed), cwd=self.base)
            (seed / "a.txt").write_text("one\n")
            self.git("add", "a.txt", cwd=seed)
            self.git("commit", "-q", "-m", "one", cwd=seed)
            self.git("commit", "-q", "--allow-empty", "-m", "two", cwd=seed)
            self.git("clone", "-q", "--bare", str(seed), str(bare), cwd=self.base)
        return bare

    def clone(self, name, branch="main", behind=True):
        dest = self.root / name
        self.git("clone", "-q", str(self.origin(branch)), str(dest), cwd=self.base)
        if behind:
            self.git("reset", "-q", "--hard", "HEAD~1", cwd=dest)
        return dest

    def ref(self, repo, branch="main"):
        return self.git("rev-parse", f"refs/heads/{branch}", cwd=repo)

    def tip(self, branch="main"):
        return self.git("--git-dir", str(self.origin(branch)), "rev-parse", branch, cwd=self.base)

    def run_sync(self, **env):
        proc = subprocess.run([str(SCRIPT), str(self.root)], env={**self.env, **env},
                              capture_output=True, text=True)
        return proc.returncode, proc.stdout

    def gh_calls(self):
        return self.gh_log.read_text().splitlines() if self.gh_log.exists() else []


class GitPath(SyncSrc):
    def test_fast_forwards_the_default_branch_wherever_it_is_checked_out(self):
        on_main = self.clone("acefei/on-main")
        on_feature = self.clone("acefei/on-feature", behind=False)
        self.git("switch", "-qc", "feat", cwd=on_feature)
        self.git("update-ref", "refs/heads/main", "main~1", cwd=on_feature)
        linked = self.clone("acefei/linked", behind=False)
        self.git("switch", "-qc", "feat", cwd=linked)
        self.git("update-ref", "refs/heads/main", "main~1", cwd=linked)
        main_wt = linked / ".git-worktree" / "main"
        self.git("worktree", "add", "-q", str(main_wt), "main", cwd=linked)
        on_master = self.clone("acefei/on-master", branch="master")

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        for repo in (on_main, on_feature, linked):
            self.assertEqual(self.ref(repo), self.tip(), repo)
        self.assertEqual(self.ref(on_master, "master"), self.tip("master"))
        # The update went through the worktree that has main, so it is not left stale.
        self.assertEqual(self.git("status", "--porcelain", cwd=main_wt), "")
        self.assertIn("acefei/linked: main ", out)
        self.assertEqual(self.gh_calls(), [])

    def test_leaves_dirty_and_diverged_branches_alone(self):
        dirty = self.clone("acefei/dirty")
        (dirty / "a.txt").write_text("edited\n")
        diverged = self.clone("acefei/diverged")
        self.git("commit", "-q", "--allow-empty", "-m", "local", cwd=diverged)
        before = {repo: self.ref(repo) for repo in (dirty, diverged)}

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertEqual({repo: self.ref(repo) for repo in before}, before)
        self.assertEqual((dirty / "a.txt").read_text(), "edited\n")
        self.assertIn(f"acefei/dirty: skip, local changes in {dirty}", out)
        self.assertIn("acefei/diverged: skip, main has commits not on origin", out)


class GhPath(SyncSrc):
    def test_csg_owner_syncs_with_gh_from_the_worktree_holding_the_branch(self):
        # The origin is readable without credentials, so only the owner sends it to gh.
        repo = self.clone("csg-xenserver/tool", behind=False)
        self.git("switch", "-qc", "feat", cwd=repo)
        main_wt = repo / ".git-worktree" / "main"
        self.git("worktree", "add", "-q", str(main_wt), "main", cwd=repo)

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertEqual(self.gh_calls(), [
            f"{repo}|repo view --json defaultBranchRef --jq .defaultBranchRef.name",
            f"{main_wt}|repo sync --branch main",
        ])
        self.assertIn("csg-xenserver/tool: main up to date", out)

    def test_unreadable_origin_falls_back_to_gh_and_fails_when_gh_cannot_read_it(self):
        repo = self.clone("acefei/gone")
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)

        code, out = self.run_sync(FAKE_GH_FAIL="1")

        self.assertEqual(code, 1, out)
        self.assertIn("acefei/gone: gh cannot read the repo; check gh auth status", out)
        self.assertEqual(len(self.gh_calls()), 1)


if __name__ == "__main__":
    unittest.main()

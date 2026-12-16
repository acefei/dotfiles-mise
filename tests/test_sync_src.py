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

# Stands in for gh: logs the directory and arguments of each call, answers `repo view`
# with the default branch unless FAKE_GH_FAIL is set, and simulates `repo sync`.
FAKE_GH = """#!/bin/sh
printf '%s|%s\\n' "$PWD" "$*" >> "$FAKE_GH_LOG"
case "$1 $2" in
"repo view")
    [ -z "${FAKE_GH_FAIL:-}" ] || exit 1
    if [ -n "${FAKE_GH_VIEW+x}" ]; then printf '%s\\n' "$FAKE_GH_VIEW"; else echo main; fi
    ;;
"repo sync")
    if [ -n "${FAKE_GH_SYNC_FAIL:-}" ]; then
        printf '%s\\n' "$FAKE_GH_SYNC_FAIL" >&2
        exit 1
    fi
    if [ -n "${FAKE_GH_TARGET:-}" ]; then
        git -C "$PWD" merge -q --ff-only "$FAKE_GH_TARGET" || exit 1
    fi
    ;;
esac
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
        self.fail_log = self.base / ".local" / "state" / "sync-src" / "failures.log"
        self.env = {
            **os.environ,
            "HOME": str(self.base),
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

    def test_stashes_and_restores_dirty_branch_then_skips_diverged(self):
        dirty = self.clone("acefei/dirty")
        (dirty / "a.txt").write_text("edited\n")
        (dirty / "new.txt").write_text("untracked\n")
        diverged = self.clone("acefei/diverged")
        self.git("commit", "-q", "--allow-empty", "-m", "local", cwd=diverged)
        before_diverged = self.ref(diverged)

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertEqual(self.ref(dirty), self.tip())
        self.assertEqual((dirty / "a.txt").read_text(), "edited\n")
        self.assertEqual((dirty / "new.txt").read_text(), "untracked\n")
        self.assertIn("acefei/dirty: main ", out)
        self.assertIn("(git)", out)
        self.assertEqual(self.ref(diverged), before_diverged)
        self.assertIn("acefei/diverged: skip, main has commits not on origin", out)

    def test_keeps_staged_changes_staged_after_sync(self):
        repo = self.clone("acefei/staged")
        (repo / "a.txt").write_text("staged\n")
        self.git("add", "a.txt", cwd=repo)

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertEqual(self.ref(repo), self.tip())
        self.assertEqual(self.git("diff", "--cached", "--name-only", cwd=repo), "a.txt")

    def test_keeps_stash_when_restore_conflicts(self):
        repo = self.clone("acefei/conflict")
        seed = self.base / "seed-main"
        (seed / "a.txt").write_text("remote\n")
        self.git("commit", "-q", "-am", "three", cwd=seed)
        self.git("push", "-q", str(self.origin("main")), "main", cwd=seed)
        (repo / "a.txt").write_text("local\n")

        code, out = self.run_sync()

        self.assertEqual(code, 1, out)
        self.assertIn("acefei/conflict: stash restore failed; changes kept in the stash", out)
        self.assertNotEqual(self.git("stash", "list", cwd=repo), "")


class GhPath(SyncSrc):
    def test_private_origin_syncs_with_gh_from_the_worktree_holding_the_branch(self):
        repo = self.clone("private-org/tool", behind=False)
        self.git("switch", "-qc", "feat", cwd=repo)
        main_wt = repo / ".git-worktree" / "main"
        self.git("worktree", "add", "-q", str(main_wt), "main", cwd=repo)
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertEqual(self.gh_calls(), [
            f"{repo}|repo view --json defaultBranchRef --jq .defaultBranchRef.name",
            f"{main_wt}|repo sync --branch main",
        ])
        self.assertIn("private-org/tool: main up to date", out)

    def test_unreadable_origin_falls_back_to_gh_and_updates_with_it(self):
        repo = self.clone("acefei/private")
        tip = self.tip()
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)

        code, out = self.run_sync(FAKE_GH_TARGET=tip)

        self.assertEqual(code, 0, out)
        self.assertEqual(self.ref(repo), tip)
        self.assertEqual(self.git("status", "--porcelain", cwd=repo), "")
        self.assertIn("acefei/private: main ", out)
        self.assertIn("(gh)", out)
        self.assertEqual(self.gh_calls(), [
            f"{repo}|repo view --json defaultBranchRef --jq .defaultBranchRef.name",
            f"{repo}|repo sync --branch main",
        ])

    def test_gh_repo_with_local_changes_stashes_and_restores(self):
        repo = self.clone("private-org/dirty")
        tip = self.tip()
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)
        (repo / "a.txt").write_text("edited\n")

        code, out = self.run_sync(FAKE_GH_TARGET=tip)

        self.assertEqual(code, 0, out)
        self.assertEqual(self.ref(repo), tip)
        self.assertEqual((repo / "a.txt").read_text(), "edited\n")
        self.assertIn("private-org/dirty: main ", out)
        self.assertIn("(gh)", out)
        self.assertEqual(self.gh_calls(), [
            f"{repo}|repo view --json defaultBranchRef --jq .defaultBranchRef.name",
            f"{repo}|repo sync --branch main",
        ])

    def test_gh_diverged_keeps_local_changes(self):
        repo = self.clone("private-org/diverged", behind=False)
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)
        (repo / "a.txt").write_text("edited\n")

        code, out = self.run_sync(
            FAKE_GH_SYNC_FAIL="can't sync because there are diverging changes; use `--force`")

        self.assertEqual(code, 0, out)
        self.assertEqual((repo / "a.txt").read_text(), "edited\n")
        self.assertIn("private-org/diverged: skip, main has commits not on origin", out)
        self.assertEqual(len(self.gh_calls()), 2)

    def test_gh_sync_errors_are_mapped(self):
        repo = self.clone("private-org/errors", behind=False)
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)
        cases = (
            ("refusing to sync due to uncommitted/untracked local changes", 0,
             f"private-org/errors: skip, local changes in {repo}"),
            ("can't sync because there are diverging changes; use `--force`", 0,
             "private-org/errors: skip, main has commits not on origin"),
            ("HTTP 500: server error\nretry later", 1,
             "private-org/errors: gh repo sync failed: HTTP 500: server error"),
        )
        for message, want_code, want_out in cases:
            with self.subTest(message=message):
                self.gh_log.unlink(missing_ok=True)
                code, out = self.run_sync(FAKE_GH_SYNC_FAIL=message)
                self.assertEqual(code, want_code, out)
                self.assertIn(want_out, out)
                self.assertEqual(len(self.gh_calls()), 2)

    def test_empty_default_branch_from_gh_fails(self):
        repo = self.clone("private-org/empty", behind=False)
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)

        code, out = self.run_sync(FAKE_GH_VIEW="")

        self.assertEqual(code, 1, out)
        self.assertIn("private-org/empty: gh returned no default branch", out)
        self.assertEqual(len(self.gh_calls()), 1)

    def test_failures_are_appended_to_home_log(self):
        repo = self.clone("private-org/broken", behind=False)
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)
        self.fail_log.parent.mkdir(parents=True)
        self.fail_log.write_text("previous entry\n")

        code, out = self.run_sync(FAKE_GH_SYNC_FAIL="HTTP 500: server error\nretry later")

        self.assertEqual(code, 1, out)
        lines = self.fail_log.read_text().splitlines()
        self.assertEqual(lines[0], "previous entry")
        self.assertRegex(
            lines[1],
            r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} private-org/broken: gh repo sync failed: HTTP 500: server error$",
        )

    def test_successful_sync_does_not_create_failure_log(self):
        self.clone("acefei/ok")

        code, out = self.run_sync()

        self.assertEqual(code, 0, out)
        self.assertFalse(self.fail_log.exists())

    def test_unreadable_origin_skips_when_gh_cannot_read_it(self):
        repo = self.clone("acefei/gone")
        self.git("remote", "set-url", "origin", str(self.base / "missing.git"), cwd=repo)

        code, out = self.run_sync(FAKE_GH_FAIL="1")

        self.assertEqual(code, 0, out)
        self.assertIn("acefei/gone: skip, neither git nor gh can read the repo", out)
        self.assertEqual(len(self.gh_calls()), 1)


if __name__ == "__main__":
    unittest.main()

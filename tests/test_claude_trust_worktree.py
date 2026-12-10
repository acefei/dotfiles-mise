#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Tests for lib/claude-trust-worktree.py. Run: uv run tests/test_claude_trust_worktree.py"""
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

# Loading the script must not leave a __pycache__ in lib/.
sys.dont_write_bytecode = True
SCRIPT = Path(__file__).resolve().parent.parent / "lib" / "claude-trust-worktree.py"
LOADER = importlib.machinery.SourceFileLoader("claude_trust_worktree", str(SCRIPT))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
tool = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(tool)

GIT = ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid"]


def git(*args, cwd):
    subprocess.run([*GIT, *args], cwd=cwd, check=True, capture_output=True)


class Sandbox(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.base = Path(self._tmp.name).resolve()
        self.root = self.base / "worktrees"
        self.root.mkdir()
        self.outside = self.base / "elsewhere"
        self.outside.mkdir()
        self.config_path = self.base / "claude.json"
        self.env = {"CLAUDE_TRUST_ROOTS": str(self.root), "CLAUDE_JSON": str(self.config_path)}

    def make_worktree(self, parent, name):
        repo = self.base / f"repo-{name}"
        repo.mkdir()
        git("init", "-q", cwd=repo)
        git("commit", "-q", "--allow-empty", "-m", "x", cwd=repo)
        wt = parent / name
        git("worktree", "add", "-q", "--detach", str(wt), "HEAD", cwd=repo)
        return wt.resolve()

    def write_config(self, config):
        self.config_path.write_text(json.dumps(config), encoding="utf-8")

    def read_config(self):
        return json.loads(self.config_path.read_text(encoding="utf-8"))

    def run_tool(self, *argv):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = tool.run(list(argv), environ=self.env)
        return code, err.getvalue()


class RootRules(Sandbox):
    def test_default_roots_and_override(self):
        self.assertEqual(tool.roots({"CLAUDE_TRUST_ROOTS": f"{self.root}:{self.outside}"}),
                         (self.root, self.outside))
        defaults = tool.roots({})
        self.assertEqual(defaults, tuple(Path(p).expanduser().resolve() for p in tool.DEFAULT_ROOTS))

    def test_default_root_is_only_the_herdr_worktree_folder(self):
        self.assertEqual(tool.roots({}), ((Path.home() / ".herdr" / "worktrees").resolve(),))

    def test_other_worktree_folders_are_not_trusted_by_default(self):
        for elsewhere in ("AIP/worktrees/xenrt-1", "XSEng/xenrt", ".herdr/other/x"):
            self.assertFalse(tool.strictly_inside((Path.home() / elsewhere).resolve(), tool.roots({})), elsewhere)
        self.assertTrue(tool.strictly_inside((Path.home() / ".herdr/worktrees/repo/worktree-a-1f2e").resolve(),
                                             tool.roots({})))

    def test_root_itself_is_not_trusted(self):
        self.assertFalse(tool.strictly_inside(self.root, (self.root,)))

    def test_child_is_inside(self):
        self.assertTrue(tool.strictly_inside(self.root / "a", (self.root,)))

    def test_sibling_with_same_prefix_is_outside(self):
        self.assertFalse(tool.strictly_inside(Path(f"{self.root}-evil") / "a", (self.root,)))

    def test_dotdot_escape_is_outside_after_resolve(self):
        escaped = (self.root / ".." / "elsewhere").resolve()
        self.assertFalse(tool.strictly_inside(escaped, (self.root,)))

    def test_symlink_escape_is_outside(self):
        link = self.root / "sneaky"
        link.symlink_to(self.outside)
        self.assertEqual(tool.trust_targets(link, (self.root,)), [])


class Targets(Sandbox):
    def test_worktree_under_root_is_a_target(self):
        wt = self.make_worktree(self.root, "a")
        self.assertEqual(tool.trust_targets(wt, (self.root,)), [wt])

    def test_subfolder_gives_cwd_and_git_root(self):
        wt = self.make_worktree(self.root, "a")
        sub = wt / "pkg"
        sub.mkdir()
        self.assertEqual(tool.trust_targets(sub, (self.root,)), sorted([wt, sub.resolve()]))

    def test_worktree_outside_root_is_not_a_target(self):
        wt = self.make_worktree(self.outside, "b")
        self.assertEqual(tool.trust_targets(wt, (self.root,)), [])


class Plan(Sandbox):
    def test_adds_entry_and_keeps_other_keys(self):
        wt = self.root / "a"
        config = {"theme": "dark", "projects": {"/other": {"allowedTools": ["x"]}}}
        new, trusted, gone = tool.plan(config, [wt], (self.root,))
        self.assertEqual(trusted, [str(wt)])
        self.assertEqual(gone, [])
        self.assertEqual(new["projects"][str(wt)], {tool.TRUST_KEY: True})
        self.assertEqual(new["projects"]["/other"], {"allowedTools": ["x"]})
        self.assertEqual(new["theme"], "dark")

    def test_does_not_modify_its_input(self):
        wt = self.root / "a"
        config = {"projects": {}}
        tool.plan(config, [wt], (self.root,))
        self.assertEqual(config, {"projects": {}})

    def test_already_trusted_is_a_no_op(self):
        wt = self.root / "a"
        wt.mkdir()
        config = {"projects": {str(wt): {tool.TRUST_KEY: True, "lastCost": 1}}}
        new, trusted, gone = tool.plan(config, [wt], (self.root,))
        self.assertEqual((trusted, gone), ([], []))
        self.assertEqual(new, config)

    def test_existing_entry_keeps_its_fields_when_trusted(self):
        wt = self.root / "a"
        wt.mkdir()
        config = {"projects": {str(wt): {tool.TRUST_KEY: False, "lastCost": 1}}}
        new, trusted, _ = tool.plan(config, [wt], (self.root,))
        self.assertEqual(trusted, [str(wt)])
        self.assertEqual(new["projects"][str(wt)], {tool.TRUST_KEY: True, "lastCost": 1})

    def test_prunes_missing_entries_only_under_roots(self):
        gone_path = str(self.root / "deleted")
        outside_gone = str(self.outside / "deleted")
        config = {"projects": {gone_path: {}, outside_gone: {}}}
        new, _, gone = tool.plan(config, [], (self.root,))
        self.assertEqual(gone, [gone_path])
        self.assertNotIn(gone_path, new["projects"])
        self.assertIn(outside_gone, new["projects"])

    def test_missing_projects_key(self):
        wt = self.root / "a"
        new, trusted, _ = tool.plan({}, [wt], (self.root,))
        self.assertEqual(trusted, [str(wt)])
        self.assertTrue(new["projects"][str(wt)][tool.TRUST_KEY])


class EndToEnd(Sandbox):
    def test_trusts_a_worktree_then_prunes_it_after_removal(self):
        self.write_config({"theme": "dark", "projects": {}})
        wt = self.make_worktree(self.root, "a")
        code, err = self.run_tool(str(wt))
        self.assertEqual(code, 0)
        self.assertIn(f"trust {wt}", err)
        self.assertTrue(self.read_config()["projects"][str(wt)][tool.TRUST_KEY])
        self.assertEqual(self.read_config()["theme"], "dark")

        code, err = self.run_tool(str(wt))
        self.assertEqual((code, err), (0, ""))

        subprocess.run(["rm", "-rf", str(wt)], check=True)
        other = self.make_worktree(self.root, "b")
        self.run_tool(str(other))
        projects = self.read_config()["projects"]
        self.assertNotIn(str(wt), projects)
        self.assertIn(str(other), projects)

    def test_dry_run_writes_nothing(self):
        self.write_config({"projects": {}})
        before = self.config_path.read_text(encoding="utf-8")
        wt = self.make_worktree(self.root, "a")
        code, err = self.run_tool("--dry-run", str(wt))
        self.assertEqual(code, 0)
        self.assertIn("would trust", err)
        self.assertEqual(self.config_path.read_text(encoding="utf-8"), before)

    def test_outside_roots_changes_nothing(self):
        self.write_config({"projects": {}})
        before = self.config_path.read_text(encoding="utf-8")
        wt = self.make_worktree(self.outside, "a")
        self.assertEqual(self.run_tool(str(wt)), (0, ""))
        self.assertEqual(self.config_path.read_text(encoding="utf-8"), before)

    def test_missing_config_is_not_created(self):
        wt = self.make_worktree(self.root, "a")
        self.assertEqual(self.run_tool(str(wt)), (0, ""))
        self.assertFalse(self.config_path.exists())

    def test_invalid_json_is_left_alone(self):
        self.config_path.write_text("{not json", encoding="utf-8")
        wt = self.make_worktree(self.root, "a")
        code, err = self.run_tool(str(wt))
        self.assertEqual(code, 1)
        self.assertIn("cannot read", err)
        self.assertEqual(self.config_path.read_text(encoding="utf-8"), "{not json")

    def test_file_mode_is_preserved(self):
        self.write_config({"projects": {}})
        os.chmod(self.config_path, 0o600)
        wt = self.make_worktree(self.root, "a")
        self.run_tool(str(wt))
        self.assertEqual(self.config_path.stat().st_mode & 0o777, 0o600)
        leftovers = [p.name for p in self.base.iterdir() if p.name.startswith(".claude.json")]
        self.assertEqual(leftovers, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)

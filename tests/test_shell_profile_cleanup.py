#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Tests for the setup-shell profile migration. Run: uv run tests/test_shell_profile_cleanup.py"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class SetupShell(unittest.TestCase):
    def test_removes_legacy_lines_and_preserves_rc_symlink(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            home = base / "home"
            home.mkdir()
            bin_dir = base / "bin"
            bin_dir.mkdir()
            fake_bash = bin_dir / "bash"
            fake_bash.write_text("#!/bin/sh\necho 5\n", encoding="utf-8")
            fake_bash.chmod(0o755)

            profile = home / ".bash_profile"
            profile.write_text(
                'export EDITOR="vi"\n'
                'export DOTFILES="/Users/old/dotfiles-mise"\n'
                'source /Users/old/dotfiles-mise/shell/dynamic_source_all\n'
                'export DOTFILES="/tmp/custom-dotfiles"\n'
                'source /tmp/dynamic_source_all\n',
                encoding="utf-8",
            )
            bashrc = home / ".bashrc"
            bashrc.symlink_to(profile)
            env = {
                **os.environ,
                "HOME": str(home),
                "MISE_PROJECT_ROOT": str(ROOT),
                "PATH": f"{bin_dir}:/usr/bin:/bin",
            }
            script = (
                f'source "{ROOT}/lib/utils.sh"; '
                f'source "{ROOT}/lib/shell.sh"; '
                'setup_bash; setup_bash'
            )
            subprocess.run(["/bin/bash", "-c", script], env=env, check=True, capture_output=True)

            contents = profile.read_text(encoding="utf-8")
            self.assertIn('export EDITOR="vi"', contents)
            self.assertIn('export DOTFILES="/tmp/custom-dotfiles"', contents)
            self.assertIn("source /tmp/dynamic_source_all", contents)
            self.assertNotIn("/Users/old/dotfiles-mise", contents)
            self.assertEqual(contents.count(f"source {ROOT}/shell/profile"), 1)
            self.assertTrue(bashrc.is_symlink())


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Exercise the release plan with real tags and independently selected plugin versions."""

import json
from pathlib import Path
import subprocess
import tempfile
import unittest


class ReleaseVersionControls(unittest.TestCase):
    def setUp(self):
        checkout = tempfile.TemporaryDirectory()
        self.addCleanup(checkout.cleanup)
        self.root = Path(checkout.name)
        self.git("init", "-q")
        self.git("commit", "--allow-empty", "-qm", "Initial release")
        self.git("tag", "v0.0.1")
        (self.root / "addon").mkdir()
        self.plugin = self.root / "addon/plugin.cfg"
        self.git("commit", "--allow-empty", "-qm", "Next source")

    def git(self, *args):
        subprocess.run(
            ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
             "-c", "commit.gpgsign=false", *args], cwd=self.root, check=True,
            capture_output=True, text=True,
        )

    def plan(self, version):
        self.plugin.write_text(f'[plugin]\nversion="{version}"\n')
        return subprocess.run(
            ["akros", "release", "plan", "--tag-prefix", "v", "--baseline", "0.0.0",
             "--bump", "patch", "--version-file", "addon/plugin.cfg", "--resume", "true"],
            cwd=self.root, capture_output=True, text=True,
        )

    def expect_tag(self, version, tag):
        output = self.plan(version)
        self.assertEqual(output.returncode, 0, output.stderr)
        self.assertEqual(json.loads(output.stdout)["tag"], tag)

    def test_new_patch_release(self):
        self.expect_tag("0.0.2", "v0.0.2")

    def test_resume_same_head_release(self):
        self.git("tag", "v0.0.2")
        self.expect_tag("0.0.2", "v0.0.2")

    def test_wrong_existing_tag_identity_fails(self):
        self.git("tag", "v0.0.2", "HEAD^")
        output = self.plan("0.0.2")
        self.assertNotEqual(output.returncode, 0)
        self.assertIn("Addon plugin version 0.0.2 must match planned release 0.0.3", output.stderr)

    def test_wrong_new_version_fails(self):
        output = self.plan("9.9.9")
        self.assertNotEqual(output.returncode, 0)
        self.assertIn("Addon plugin version 9.9.9 must match planned release 0.0.2", output.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)

#!/usr/bin/env python3
"""Negative controls for release archive validation."""

import hashlib
import pathlib
import stat
import subprocess
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "package.files"
SOURCES = {
    name: (ROOT / "addon" / name).read_bytes()
    for name in MANIFEST.read_text().splitlines() if name
}


class PackageControls(unittest.TestCase):
    def verify(self, members: dict[str, bytes | tuple[bytes, int]]) -> int:
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            archive = root / "@aviorstudio_gd-gesture.zip"
            with zipfile.ZipFile(archive, "w") as output:
                for name, value in sorted(members.items()):
                    data, mode = value if isinstance(value, tuple) else (value, stat.S_IFREG | 0o644)
                    info = zipfile.ZipInfo(name)
                    info.external_attr = mode << 16
                    output.writestr(info, data)
            digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            (root / "checksums.txt").write_text(f"{digest}  {archive.name}\n")
            return subprocess.run(
                ["akros", "package", "--verify-addon", archive, "--script-uids", "false"],
                cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            ).returncode

    def test_restored_complete_archive_passes(self) -> None:
        self.assertEqual(self.verify(dict(SOURCES)), 0)

    def test_missing_and_unexpected_members_fail(self) -> None:
        self.assertNotEqual(self.verify({"plugin.cfg": b"x"}), 0)
        members = dict(SOURCES)
        members["tests/not-for-release.gd"] = b"x"
        self.assertNotEqual(self.verify(members), 0)

    def test_traversal_and_symlink_fail(self) -> None:
        self.assertNotEqual(self.verify({"../plugin.cfg": b"x"}), 0)
        self.assertNotEqual(self.verify({"plugin.cfg": (b"target", stat.S_IFLNK | 0o777)}), 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)

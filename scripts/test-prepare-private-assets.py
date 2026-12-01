#!/usr/bin/env python3
"""Tests for scripts/prepare-private-assets.py."""
import importlib.util
import subprocess
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("prepare_private_assets", Path(__file__).with_name("prepare-private-assets.py"))
prepare = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(prepare)

ART = Path("apps/macos/Projects/App/Resources/Art/a.json")


class PreparePrivateAssetsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name).resolve()  # macOS /var is a link; the script refuses linked paths.
        self.module = self.root / "private-assets"
        (self.module / ART.parent).mkdir(parents=True)
        self.git("init", "-q")
        (self.module / "CONTRIBUTING.md").write_text("guide\n")
        self.commit("v1")
        prepare.ROOT, prepare.MODULE = self.root, self.module

    def tearDown(self):
        self.temp.cleanup()

    def git(self, *args):
        subprocess.run(["git", "-C", str(self.module), "-c", "user.name=t", "-c", "user.email=t@t", *args], check=True)

    def commit(self, content):
        (self.module / ART).write_text(content)
        self.git("add", "-A")
        self.git("commit", "-qm", content)

    def target(self):
        return self.root / ART

    def test_copies_a_missing_file(self):
        prepare.main()
        self.assertEqual(self.target().read_text(), "v1")

    def test_updates_a_copy_of_an_earlier_pinned_version(self):
        prepare.main()
        self.commit("v2")
        prepare.main()
        self.assertEqual(self.target().read_text(), "v2")

    def test_keeps_a_copy_that_was_never_pinned(self):
        self.target().parent.mkdir(parents=True)
        self.target().write_text("fresh export")
        with self.assertRaisesRegex(ValueError, "conflicting local file"):
            prepare.main()
        self.assertEqual(self.target().read_text(), "fresh export")

    def test_ignores_local_edits_to_the_asset_repositorys_own_guide(self):
        (self.module / "CONTRIBUTING.md").write_text("draft\n")
        prepare.main()
        self.assertEqual(self.target().read_text(), "v1")

    def test_refuses_local_edits_to_artwork(self):
        (self.module / ART).write_text("edited")
        with self.assertRaisesRegex(ValueError, "local changes"):
            prepare.main()


if __name__ == "__main__":
    unittest.main()

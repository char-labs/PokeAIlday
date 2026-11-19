#!/usr/bin/env python3
"""Tests for scripts/ui-check.py test selection."""
import importlib.util
import subprocess
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("ui_check", Path(__file__).with_name("ui-check.py"))
ui_check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ui_check)

PRESENTATION = "apps/macos/Projects/Domains/Pet/Presentation"


class SelectSuitesTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        tests = self.root / PRESENTATION / "Tests"
        tests.mkdir(parents=True)
        (self.root / PRESENTATION / "Sources").mkdir()
        (self.root / PRESENTATION / "Sources/HGSSMenuButtonLabel.swift").write_text(
            "struct HGSSMenuButtonLabel: View {}\nprivate enum Inset {}\n")
        (tests / "MenuTests.swift").write_text("let label = HGSSMenuButtonLabel(title: \"a\")\n")
        (tests / "OtherTests.swift").write_text("let other = HGSSShopView()\n")

    def tearDown(self):
        self.temp.cleanup()

    def test_presentation_source_selects_referencing_suites(self):
        selected = ui_check.select_suites([f"{PRESENTATION}/Sources/HGSSMenuButtonLabel.swift"], self.root)
        self.assertEqual(selected, {"PetPresentation": [
            "PetPresentationTests/HGSSVisualAuditTests", "PetPresentationTests/MenuTests"]})

    def test_changed_test_file_selects_its_suite(self):
        selected = ui_check.select_suites([f"{PRESENTATION}/Tests/OtherTests.swift"], self.root)
        self.assertEqual(selected, {"PetPresentation": ["PetPresentationTests/OtherTests"]})

    def test_platform_sources_select_whole_scheme(self):
        selected = ui_check.select_suites([
            "apps/macos/Projects/Platform/DesktopPetWindow/Sources/FloatingPetPanel.swift",
            "apps/macos/Projects/Platform/TokenUsageTracking/Sources/AgentActivityReader.swift"], self.root)
        self.assertEqual(selected, {"DesktopPetWindow": [], "TokenUsageTracking": []})

    def test_non_ui_changes_select_nothing(self):
        selected = ui_check.select_suites(["docs/x.md", "services/api/src/main/kotlin/A.kt",
                                           f"{PRESENTATION}/Resources/x.json"], self.root)
        self.assertEqual(selected, {})

    def test_deleted_source_still_selects_the_audit_suite(self):
        selected = ui_check.select_suites([f"{PRESENTATION}/Sources/Removed.swift"], self.root)
        self.assertEqual(selected, {"PetPresentation": ["PetPresentationTests/HGSSVisualAuditTests"]})


class ChangedFilesTests(unittest.TestCase):
    def test_falls_back_without_upstream(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            run = lambda *args: subprocess.run(["git", "-C", name, *args], check=True, capture_output=True)
            run("init", "-q")
            run("-c", "user.email=a@b", "-c", "user.name=a", "commit", "-q", "--allow-empty", "-m", "base")
            (root / "new.swift").write_text("x")
            self.assertEqual(ui_check.changed_files(root), ["new.swift"])


if __name__ == "__main__":
    unittest.main()

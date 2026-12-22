#!/usr/bin/env python3
"""Tests for scripts/release-preflight.py checks that read files."""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("release_preflight", Path(__file__).with_name("release-preflight.py"))
preflight = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(preflight)

NOTE = "메뉴 간격을 맞췄어요."
NEWS = "관장들이 한층\\n강해졌다고 합니다."


def news_table(version: str, line: str) -> str:
    """The Lounge TV table as AppVersionNotice writes it, one version entry."""
    return (f'    static var newsByVersion: [String: [String]] {{\n        [\n            "{version}": [\n'
            f'                L10n.t("{line}"),\n            ],\n        ]\n    }}\n')


class PreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.write(preflight.PROJECT, '"CURRENT_PROJECT_VERSION": "19", "MARKETING_VERSION": "0.1.17",\n'
                                      '"POKEAILDAY_UPDATES_ENABLED": "YES",\n')
        self.write(preflight.NOTICE, news_table("0.1.17", NEWS)
                   + f'case "0.1.17":\n    [\n        L10n.t("{NOTE}"),\n    ]\ncase "0.1.16":\n')
        self.write(preflight.ENGLISH, json.dumps({NOTE: "Menu spacing is even.",
                                                  NEWS.replace("\\n", "\n"): "Gym Leaders are said\nto be tougher."},
                                                 ensure_ascii=False))
        self.write("private-assets/art/a.png", "new")
        self.write("art/a.png", "new")

    def tearDown(self):
        self.temp.cleanup()

    def write(self, relative: str, text: str) -> None:
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def test_passes_on_consistent_tree(self):
        self.assertEqual(preflight.stale_assets(self.root, ["art/a.png"]), [])
        self.assertFalse(preflight.updates_disabled(self.root))
        self.assertEqual(preflight.version_notice_missing(self.root), [])
        self.assertEqual(preflight.version_news_missing(self.root), [])

    def test_flags_stale_asset_copy(self):
        self.write("art/a.png", "old")
        self.assertEqual(preflight.stale_assets(self.root, ["art/a.png"]), ["art/a.png"])

    def test_ignores_asset_repository_guide_and_templates(self):
        self.write("private-assets/CONTRIBUTING.md", "assets guide")
        self.write("CONTRIBUTING.md", "main guide")
        files = ["art/a.png", "CONTRIBUTING.md", ".github/CODEOWNERS"]
        self.assertEqual(preflight.stale_assets(self.root, files), [])

    def test_flags_missing_asset_copy(self):
        (self.root / "art/a.png").unlink()
        self.assertEqual(preflight.stale_assets(self.root, ["art/a.png"]), ["art/a.png"])

    def test_flags_updates_disabled(self):
        self.write(preflight.PROJECT, '"MARKETING_VERSION": "0.1.17",\n"POKEAILDAY_UPDATES_ENABLED": "NO",\n')
        self.assertTrue(preflight.updates_disabled(self.root))

    def test_flags_missing_version_notes(self):
        self.write(preflight.PROJECT, '"MARKETING_VERSION": "0.1.18",\n"POKEAILDAY_UPDATES_ENABLED": "YES",\n')
        problems = preflight.version_notice_missing(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("0.1.18", problems[0])

    def test_flags_untranslated_note(self):
        self.write(preflight.ENGLISH, "{}")
        problems = preflight.version_notice_missing(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn(NOTE, problems[0])

    def test_flags_missing_lounge_tv_news(self):
        self.write(preflight.NOTICE, news_table("0.1.16", NEWS) + f'case "0.1.17":\n    [\n        L10n.t("{NOTE}"),\n    ]\n')
        problems = preflight.version_news_missing(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn('"0.1.17"', problems[0])

    def test_flags_untranslated_lounge_tv_news(self):
        self.write(preflight.ENGLISH, json.dumps({NOTE: "Menu spacing is even."}))
        problems = preflight.version_news_missing(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("English", problems[0])

    def test_flags_numbers_in_lounge_tv_news(self):
        line = "관장 8명이\\n강해졌다고 합니다."
        self.write(preflight.NOTICE, news_table("0.1.17", line))
        self.write(preflight.ENGLISH, json.dumps({line.replace("\\n", "\n"): "All Gym Leaders\ngot tougher."}, ensure_ascii=False))
        problems = preflight.version_news_missing(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("number", problems[0])

    def test_flags_stale_web_version_note(self):
        # 2026-12-20: 0.4.0 and 0.4.1 shipped while the landing page still said v0.3.17.
        note = 'downloadAvailableNote: "v{} · macOS 14",\n'
        self.write("apps/web/src/app/messages.ts", note.format("0.1.17") + note.format("0.1.16"))
        self.assertEqual(preflight.web_version_stale(self.root),
                         ["apps/web/src/app/messages.ts: downloadAvailableNote says v0.1.16, not v0.1.17"])

    def test_flags_feed_notes_the_app_rejects(self):
        # 2026-12-20: 0.4.0's English notes were 502 characters and every app refused the whole feed.
        self.write(preflight.FEED, json.dumps({"notes": {"ko": "가" * 500, "en": "a" * 501}}))
        problems = preflight.feed_notes_too_long(self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn("en", problems[0])

    def test_flags_missing_github_client_id(self):
        home = self.root / "home"
        owner = "home/Library/Application Support/PokeAIlday-release/analytics.xcconfig"
        self.assertEqual(len(preflight.github_client_id_missing(self.root, home)), 1)
        # local-save-key.swift rewrites this file on every DMG build, so an ID here never reaches the app.
        self.write("build/owner-build.xcconfig", "POKEAILDAY_GITHUB_APP_CLIENT_ID = Iv1.abc\n")
        self.assertEqual(len(preflight.github_client_id_missing(self.root, home)), 1)
        self.write(owner, "POKEAILDAY_GITHUB_APP_CLIENT_ID = Iv1.abc\n")
        self.assertEqual(preflight.github_client_id_missing(self.root, home), [])
        # build-dmg.sh reads the owner file only without a local build/analytics.xcconfig.
        self.write("build/analytics.xcconfig", "POKEAILDAY_MIXPANEL_TOKEN_RELEASE = t\n")
        self.assertEqual(len(preflight.github_client_id_missing(self.root, home)), 1)
        self.write("build/analytics.xcconfig", "POKEAILDAY_GITHUB_APP_CLIENT_ID = Iv1.abc\n")
        self.assertEqual(preflight.github_client_id_missing(self.root, home), [])

    def test_notary_profile(self):
        ok = lambda *a, **k: subprocess.CompletedProcess(a, 0, "", "")
        missing = lambda *a, **k: subprocess.CompletedProcess(
            a, 69, "", "Error: No Keychain password item found for profile: pokeailday\n")
        self.assertEqual(preflight.notary_profile_missing("pokeailday", run=ok), [])
        problems = preflight.notary_profile_missing("pokeailday", run=missing)
        self.assertEqual(len(problems), 1)
        self.assertIn("No Keychain password item found", problems[0])


if __name__ == "__main__":
    unittest.main()

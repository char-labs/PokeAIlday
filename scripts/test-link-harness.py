#!/usr/bin/env python3
"""Tests for scripts/link-harness.py."""
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

try:
    import tomllib  # Python 3.11+; the system python3 (3.9) skips the TOML parse check.
except ImportError:
    tomllib = None

SPEC = importlib.util.spec_from_file_location("link_harness", Path(__file__).with_name("link-harness.py"))
link_harness = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(link_harness)

AGENT = """---
name: ui-qa
description: Reviews rendered PNGs.
tools: Read, Glob, Grep
model: sonnet
---
Look at the "PNGs" and report P0/P1.
Path C:\\tmp stays literal.
"""


def snapshot(root: Path) -> dict[str, str]:
    result = {}
    for path in sorted(root.rglob("*")):
        key = str(path.relative_to(root))
        result[key] = f"-> {os.readlink(path)}" if path.is_symlink() else (path.read_text() if path.is_file() else "dir")
    return result


class LinkHarnessTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name)
        self.vault, self.root = base / "vault", base / "repo"
        (self.vault / "skills/a").mkdir(parents=True)
        (self.vault / "skills/a/SKILL.md").write_text("---\nname: a\ndescription: A.\n---\nbody\n")
        (self.vault / "agents").mkdir()
        (self.vault / "agents/ui-qa.md").write_text(AGENT)
        (self.vault / "rules").mkdir()
        (self.vault / "rules/r.md").write_text("---\npaths:\n  - \"x/**\"\n---\nrule\n")
        self.root.mkdir()

    def tearDown(self):
        self.temp.cleanup()

    def test_links_skills_for_both_tools(self):
        link_harness.install(self.root, self.vault)
        for parent in (".claude/skills", ".agents/skills"):
            link = self.root / parent / "a"
            self.assertTrue(link.is_symlink())
            self.assertEqual(Path(os.readlink(link)), self.vault / "skills/a")

    def test_links_and_converts_agents(self):
        link_harness.install(self.root, self.vault)
        self.assertEqual(Path(os.readlink(self.root / ".claude/agents/ui-qa.md")), self.vault / "agents/ui-qa.md")
        if tomllib is None:
            self.skipTest("tomllib needs Python 3.11+")
        agent = tomllib.loads((self.root / ".codex/agents/ui-qa.toml").read_text())
        self.assertEqual(agent["name"], "ui-qa")
        self.assertEqual(agent["description"], "Reviews rendered PNGs.")
        self.assertEqual(agent["developer_instructions"],
                         'Look at the "PNGs" and report P0/P1.\nPath C:\\tmp stays literal.\n')
        self.assertEqual(agent["model_reasoning_effort"], "medium")
        self.assertNotIn("model", agent)

    def test_copies_rules_for_claude_and_links_for_codex(self):
        link_harness.install(self.root, self.vault)
        copied = self.root / ".claude/rules/r.md"
        self.assertFalse(copied.is_symlink())
        self.assertEqual(copied.read_text(), (self.vault / "rules/r.md").read_text())
        self.assertEqual(Path(os.readlink(self.root / ".agents/rules")), self.vault / "rules")
        (self.vault / "rules/r.md").unlink()
        link_harness.install(self.root, self.vault)
        self.assertFalse(copied.exists())

    def test_links_references_for_agents(self):
        (self.vault / "references").mkdir()
        (self.vault / "references/heartgold.md").write_text("sources\n")
        link_harness.install(self.root, self.vault)
        self.assertEqual(Path(os.readlink(self.root / ".agents/references")), self.vault / "references")

    def test_is_idempotent(self):
        link_harness.install(self.root, self.vault)
        first = snapshot(self.root)
        link_harness.install(self.root, self.vault)
        self.assertEqual(snapshot(self.root), first)

    def test_keeps_existing_entry_with_same_name(self):
        other = Path(self.temp.name) / "shared-a"
        other.mkdir()
        (self.root / ".claude/skills").mkdir(parents=True)
        (self.root / ".claude/skills/a").symlink_to(other)
        log = link_harness.install(self.root, self.vault)
        self.assertEqual(Path(os.readlink(self.root / ".claude/skills/a")), other)
        self.assertTrue(any(line.startswith("Kept") and "a" in line for line in log))

    def test_removes_stale_vault_links_only(self):
        skills = self.root / ".claude/skills"
        skills.mkdir(parents=True)
        (skills / "old").symlink_to(self.vault / "skills/old")
        (skills / "elsewhere").symlink_to(Path(self.temp.name) / "missing-shared")
        link_harness.install(self.root, self.vault)
        self.assertFalse((skills / "old").is_symlink())
        self.assertTrue((skills / "elsewhere").is_symlink())

    def test_replaces_dead_link_left_by_an_old_vault_location(self):
        skills = self.root / ".claude/skills"
        skills.mkdir(parents=True)
        (skills / "a").symlink_to(Path(self.temp.name) / "old-vault/skills/a")
        link_harness.install(self.root, self.vault)
        self.assertEqual(Path(os.readlink(skills / "a")), self.vault / "skills/a")

    def test_finds_harness_in_a_vault_registered_with_obsidian(self):
        vault_root = Path(self.temp.name) / "Synced Vault"
        (vault_root / "PokeAIlday").mkdir(parents=True)
        registry = Path(self.temp.name) / "obsidian.json"
        registry.write_text('{"vaults": {"x": {"path": "/nowhere"}, "y": {"path": "%s"}}}' % vault_root)
        found = link_harness.resolve_vault(default=Path(self.temp.name) / "absent", registry=registry)
        self.assertEqual(found, vault_root / "PokeAIlday")

    def test_missing_vault_is_a_noop(self):
        os.environ[link_harness.VAULT_ENV] = str(Path(self.temp.name) / "absent")
        try:
            self.assertEqual(link_harness.main(root=self.root), 0)
        finally:
            del os.environ[link_harness.VAULT_ENV]
        self.assertEqual(list(self.root.iterdir()), [])


if __name__ == "__main__":
    unittest.main()

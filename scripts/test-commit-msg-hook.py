#!/usr/bin/env python3
"""Tests for .githooks/commit-msg: AI attribution lines are removed, everything else stays."""
import subprocess
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / ".githooks/commit-msg"


def run_hook(message: str) -> str:
    with tempfile.NamedTemporaryFile("w+", suffix=".txt", delete=False) as handle:
        handle.write(message)
    path = Path(handle.name)
    try:
        subprocess.run(["sh", str(HOOK), str(path)], check=True)
        return path.read_text()
    finally:
        path.unlink()


class CommitMsgHookTests(unittest.TestCase):
    def test_removes_claude_attribution_and_trailing_blank_lines(self):
        message = (
            "feat: add thing\n\nBody mentions Claude Code by name.\n\n"
            "🤖 Generated with [Claude Code](https://claude.com/claude-code)\n\n"
            "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>\n"
        )
        self.assertEqual(run_hook(message), "feat: add thing\n\nBody mentions Claude Code by name.\n")

    def test_keeps_body_lines_that_only_mention_the_phrase(self):
        message = 'chore: hook\n\nIt drops "Generated with Claude" lines and keeps others.\n'
        self.assertEqual(run_hook(message), message)

    def test_keeps_human_co_authors(self):
        message = "fix: thing\n\nCo-authored-by: Alice <alice@example.com>\n"
        self.assertEqual(run_hook(message), message)


if __name__ == "__main__":
    unittest.main()

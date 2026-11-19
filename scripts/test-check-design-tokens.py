#!/usr/bin/env python3
"""Tests for scripts/check-design-tokens.py."""
import importlib.util
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("check_design_tokens", Path(__file__).with_name("check-design-tokens.py"))
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)

SWIFT = """enum HGSS {
    static func ds(_ pixels: CGFloat) -> CGFloat { pixels * 2 }
    enum Metrics {
        static let inset = ds(2)
    }
    static let ink = Color(red: 0.2, green: 0.2, blue: 0.2)
}

extension HGSS {
    enum Fit {
        static let gentle: CGFloat = 0.8
    }
}

private struct Other: EnvironmentKey {
    static let defaultValue = Bundle.main
}
"""


class CheckDesignTokensTests(unittest.TestCase):
    def test_collects_only_tokens_declared_inside_hgss(self):
        self.assertEqual(check.tokens(SWIFT), ["ds", "inset", "ink", "gentle"])

    def test_reports_tokens_the_document_does_not_name(self):
        document = "| `HGSS.ds(n)` | ... |\n| `Metrics.inset` | 4pt |\n| gentle | 0.8 |\n"
        self.assertEqual(check.missing(SWIFT, document), ["ink", "gentle"])


if __name__ == "__main__":
    unittest.main()

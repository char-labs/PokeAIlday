#!/usr/bin/env python3
"""Offline checks on the exported box artwork (run after export-hgss-box-artwork.py)."""
import unittest
from pathlib import Path
from PIL import Image

ART = Path(__file__).resolve().parents[1] / 'apps/macos/Projects/App/Resources/HGSSBoxArtwork'


class KoreanTypeIconTests(unittest.TestCase):
    def test_lettering_is_centred_with_room_on_both_sides(self):
        for path in sorted(ART.glob('pc-type-*-ko.png')):
            image = Image.open(path).convert('RGBA')
            # The lettering is the brightest colour on the fill (its shadow is darker).
            colours = {image.getpixel((x, y)) for y in range(3, 13) for x in range(32)}
            ink = max(colours, key=lambda c: sum(c[:3]))
            columns = [x for x in range(32) for y in range(3, 13) if image.getpixel((x, y)) == ink]
            left, right = min(columns), 31 - max(columns)
            # Three 9 px Galmuri9 syllables are 29 px on the 32 px original badge, so the right side
            # (where the drop shadow sits) may keep only 1 px.
            with self.subTest(path.name):
                self.assertGreaterEqual(left, 2)
                self.assertGreaterEqual(right, 1)
                self.assertLessEqual(abs(left - right), 1)


class TypeIconCoverageTests(unittest.TestCase):
    def test_every_move_type_has_a_badge(self):
        # Curse is TYPE_MYSTERY ("unknown"); its row showed no badge (user report 2026-12-03).
        import re
        catalog = (ART.parents[2] / 'Domains/Pet/Domain/Sources/LocalMoveCatalog.swift').read_text(encoding='utf-8')
        types = set(re.findall(r'"type":"([a-z]+)"', catalog))
        self.assertIn('unknown', types)
        for name in sorted(types):
            for suffix in ('', '-ko'):
                with self.subTest(name + suffix):
                    self.assertTrue((ART / f'pc-type-{name}{suffix}.png').exists())


if __name__ == '__main__':
    unittest.main()

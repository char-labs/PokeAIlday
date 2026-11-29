#!/usr/bin/env python3
"""Every item icon the app draws is an original HGSS item_icon export (run after the exporters)."""
import hashlib
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / 'apps/macos/Projects/App/Resources'
BROWSER = ROOT / 'apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSItemBrowser.swift'


class ItemIconTests(unittest.TestCase):
    def test_every_item_sprite_is_a_recorded_hgss_export(self):
        names = re.findall(r'\.\w+: "([a-z-]+)"', BROWSER.read_text().split('var hgssSpriteName')[1].split('return')[0])
        self.assertIn('fire-stone', names)
        recorded = {}
        for manifest in [RESOURCES / 'ItemSprites/HGSSRevivalItemSprites.json']:
            for resource in json.loads(manifest.read_text())['resources'].values():
                recorded[resource['image']] = resource['sha256']
        for name in names:
            if name == 'master-ball':  # exported with its capture animation by export-hgss-master-ball.py
                continue
            image = RESOURCES / 'ItemSprites' / f'item-{name}.png'
            with self.subTest(name):
                self.assertIn(image.name, recorded)
                self.assertEqual(hashlib.sha256(image.read_bytes()).hexdigest(), recorded[image.name])
        self.assertFalse((RESOURCES / 'EvolutionStoneIcons').exists(), 'app-drawn stones would shadow the originals')


if __name__ == '__main__':
    unittest.main()

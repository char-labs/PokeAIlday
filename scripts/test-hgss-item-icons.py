#!/usr/bin/env python3
"""Every item icon the app draws is an original HGSS item_icon export (run after the exporters)."""
import hashlib
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / 'apps/macos/Projects/App/Resources'


class ItemIconTests(unittest.TestCase):
    def test_every_item_sprite_is_a_recorded_hgss_export(self):
        # The bag names icons `item-<heldID>` (HGSSItemBrowser.hgssSpriteName), so check every icon file.
        images = sorted((RESOURCES / 'ItemSprites').glob('item-*.png'))
        self.assertIn('item-fire-stone.png', [image.name for image in images])
        recorded = {}
        for manifest in ['HGSSRevivalItemSprites.json', 'HGSSAdditionalItemSprites.json']:
            path = RESOURCES / 'ItemSprites' / manifest
            if not path.exists():
                continue
            for resource in json.loads(path.read_text())['resources'].values():
                recorded[Path(resource['image']).name] = resource['sha256']
        for image in images:
            if image.name == 'item-master-ball.png':  # exported with its capture animation by export-hgss-master-ball.py
                continue
            with self.subTest(image.name):
                self.assertIn(image.name, recorded)
                self.assertEqual(hashlib.sha256(image.read_bytes()).hexdigest(), recorded[image.name])
        self.assertFalse((RESOURCES / 'EvolutionStoneIcons').exists(), 'app-drawn stones would shadow the originals')


if __name__ == '__main__':
    unittest.main()

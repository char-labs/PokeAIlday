#!/usr/bin/env python3
"""Small offline regressions for the entry exporter (run after exporting assets)."""
import json
import runpy
import struct
import subprocess
import tempfile
import unittest
from PIL import Image
from pathlib import Path

EXPORT = runpy.run_path(str(Path(__file__).with_name('export-hgss-pokemon-entry.py')))
POSES = EXPORT['pose_frames']


class EntryExportTests(unittest.TestCase):
    def test_first_draw_consumes_delay_and_subsequent_transition_is_visible(self):
        script = [[1, 1, -3, 0], [0, 1, 2, 0], [-1, 0, 0, 0]] + [[-1, 0, 0, 0]] * 7
        self.assertEqual(POSES(script), [[1, -3], [0, 2], [0, 2]])

    def test_original_loop_counter_repeats_then_proceeds(self):
        script = [[1, 1, 0, 0], [0, 1, 0, 0], [-2, 2, 0, 0], [-1, 0, 0, 0]] + [[-1, 0, 0, 0]] * 6
        self.assertEqual(POSES(script), [[1, 0], [0, 0], [0, 0], [1, 0], [1, 0], [0, 0], [0, 0]])

    def test_exhausted_script_and_empty_script_terminate(self):
        self.assertEqual(POSES([[-1, 0, 0, 0]] * 10), [])
        self.assertEqual(len(POSES([[0, 0, 0, 0]] * 10)), 9)

    def test_unbounded_pose_loop_is_rejected(self):
        with self.assertRaises(ValueError):
            POSES([[1, 255, 0, 0], [-2, 255, 0, 0]] + [[-1, 0, 0, 0]] * 8)

    def test_interpreter_delay_and_end_restore_affine(self):
        # SetVar(0, 128), SetSpriteAttribute(scaleX, var0), WaitFrame, End.
        words = [4, 0, 128, 13, 12, 0, 1, 0]
        with tempfile.NamedTemporaryFile() as script:
            script.write(struct.pack('<' + 'I' * len(words), *words)); script.flush()
            tracks = json.loads(subprocess.check_output([str(EXPORT['CACHE'] / 'runner'), script.name, '2']))
        self.assertEqual([f[4] for f in tracks], [256, 256, 128, 256])
        self.assertEqual(tracks[-1][:6], [0, 0, 0, 0, 256, 256])

    def test_all_normal_base_poses_match_existing_art_with_correct_palette(self):
        resources = EXPORT['OUT'].parent
        data = json.loads((EXPORT['OUT'] / 'HGSSPokemonEntry.json').read_text())
        for dex in range(1, 252):
            for side in ['front', 'back']:
                name = data['records'][str(dex)][side]['sheets']['male']
                original = Image.open(resources / f'BattleSprites/hgss-{side}-{dex:03d}.png').convert('RGBA')
                sheet = Image.open(EXPORT['OUT'] / f'{name}.png').convert('RGBA').crop((0, 0, 80, 80))
                def visible(image):
                    return [pixel if pixel[3] else (0, 0, 0, 0) for pixel in image.get_flattened_data()]
                self.assertEqual(visible(original), visible(sheet), (dex, side))

    def test_mewtwo_source_data_and_complete_species_coverage(self):
        data = json.loads((EXPORT['OUT'] / 'HGSSPokemonEntry.json').read_text())
        self.assertEqual(set(data['records']), {str(n) for n in range(1, 252)})
        front = data['records']['150']['front']
        self.assertEqual(front['animation'], 15)
        self.assertEqual(front['poses'][:10], [[1, 0]] * 10)
        self.assertEqual(front['poses'][10:], [[0, 0]] * 12)
        self.assertEqual(len(front['motion']), 39)


if __name__ == '__main__': unittest.main()

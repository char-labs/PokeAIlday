#!/usr/bin/env python3
"""install-johto-assets.py copies only new files and merges list JSON without touching existing entries."""
import hashlib
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('install', Path(__file__).with_name('install-johto-assets.py'))
install = importlib.util.module_from_spec(spec)
spec.loader.exec_module(install)


def snapshot(root):
    return {p.relative_to(root): p.read_bytes() for p in root.rglob('*') if p.is_file()}


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.staged = Path(self.tmp.name) / 'staged'
        self.target = Path(self.tmp.name) / 'target'
        self.staged.mkdir()
        self.target.mkdir()

    def write(self, root, name, content):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content if isinstance(content, bytes) else json.dumps(content, indent=2).encode() + b'\n')

    def test_copies_only_new_files(self):
        self.write(self.target, 'A/a.png', b'old')
        self.write(self.staged, 'A/a.png', b'old')
        self.write(self.staged, 'A/b.png', b'new')
        changed = install.install(self.staged, self.target)
        self.assertEqual(changed, [self.target / 'A/b.png'])
        self.assertEqual((self.target / 'A/b.png').read_bytes(), b'new')

    def test_existing_picture_is_kept(self):
        self.write(self.target, 'A/a.png', b'old')
        self.write(self.staged, 'A/a.png', b'different bytes')
        self.assertEqual(install.install(self.staged, self.target), [])
        self.assertEqual((self.target / 'A/a.png').read_bytes(), b'old')

    def test_manifest_merge_keeps_old_entries_and_adds_new(self):
        old = {'n': 1, 'files': [{'file': '1.png', 'sha256': 'old1'}], 'records': {'1': {'x': 1}}}
        new = {'n': 1, 'files': [{'file': '1.png', 'sha256': 'old1'}, {'file': '152.png', 'sha256': 'new'}],
               'records': {'1': {'x': 1}, '152': {'x': 2}}, 'images': [{'image': 'i', 'sha256': 's'}]}
        self.write(self.target, 'M.json', old)
        self.write(self.staged, 'M.json', new)
        self.assertEqual(install.install(self.staged, self.target), [self.target / 'M.json'])
        merged = json.loads((self.target / 'M.json').read_text())
        self.assertEqual(merged['files'], new['files'])
        self.assertEqual(merged['files'][0]['sha256'], 'old1')
        self.assertEqual(list(merged['records']), ['1', '152'])
        self.assertTrue((self.target / 'M.json').read_text().startswith('{\n  "n"'))

    def test_kept_picture_keeps_its_recorded_hash(self):
        self.write(self.target, 'D/a.png', b'kept')
        old = hashlib.sha256(b'kept').hexdigest()
        self.write(self.target, 'D/M.json', {'images': [{'image': 'a.png', 'imageSHA256': old}]})
        self.write(self.staged, 'D/M.json', {'images': [{'image': 'a.png', 'imageSHA256': 'b' * 64}]})
        self.assertEqual(install.install(self.staged, self.target), [])
        self.assertEqual(json.loads((self.target / 'D/M.json').read_text())['images'][0]['imageSHA256'], old)

    def test_other_hash_difference_raises_and_changes_nothing(self):
        self.write(self.target, 'D/a.png', b'kept')
        self.write(self.target, 'D/M.json', {'sources': [{'path': 'x', 'sha256': 'a' * 64}], 'files': []})
        self.write(self.staged, 'D/M.json', {'sources': [{'path': 'x', 'sha256': 'b' * 64}], 'files': []})
        self.write(self.staged, 'D/new.png', b'new')
        before = snapshot(self.target)
        with self.assertRaises(ValueError):
            install.install(self.staged, self.target)
        self.assertEqual(snapshot(self.target), before)

    def test_missing_key_raises_value_error(self):
        self.write(self.target, 'D/M.json', {'images': [{'image': 'a.png'}]})
        self.write(self.staged, 'D/M.json', {'images': [{'name': 'a.png'}]})
        with self.assertRaises(ValueError):
            install.install(self.staged, self.target)

    def skipped_fixture(self, staged_sources):
        rel = 'ItemSprites/HGSSRevivalItemSprites.json'
        self.write(self.target, rel, {'resources': {}})
        self.write(self.target, 'ItemSprites/HGSSAdditionalItemSprites.json', {'resources': {'kings-rock': {
            'sources': ['s/265.NCGR'], 'image': 'apps/x/ItemSprites/item-kings-rock.png', 'sha256': 'a' * 64}}})
        self.write(self.staged, rel, {'resources': {
            'kings-rock': {'sources': [{'path': staged_sources, 'sha256': 'c' * 64}], 'image': 'item-kings-rock.png',
                           'sha256': 'b' * 64},
            'metal-coat': {'sources': [], 'image': 'item-metal-coat.png', 'sha256': 'd' * 64}}})
        return rel

    def test_skipped_entry_matching_owner_is_dropped(self):
        rel = self.skipped_fixture('s/265.NCGR')
        install.install(self.staged, self.target)
        self.assertEqual(list(json.loads((self.target / rel).read_text())['resources']), ['metal-coat'])

    def test_skipped_entry_not_matching_owner_raises(self):
        rel = self.skipped_fixture('s/other.NCGR')
        before = snapshot(self.target)
        with self.assertRaises(ValueError):
            install.install(self.staged, self.target)
        self.assertEqual(snapshot(self.target), before)

    def test_conflicting_manifest_changes_nothing(self):
        self.write(self.target, 'M.json', {'files': [{'file': '1.png', 'size': 1}]})
        self.write(self.staged, 'M.json', {'files': [{'file': '1.png', 'size': 2}]})
        self.write(self.staged, 'A/new.png', b'new')
        before = snapshot(self.target)
        with self.assertRaises(ValueError):
            install.install(self.staged, self.target)
        self.assertEqual(snapshot(self.target), before)

    def test_second_run_changes_nothing(self):
        self.write(self.target, 'M.json', {'files': [{'file': '1.png'}]})
        self.write(self.staged, 'M.json', {'files': [{'file': '1.png'}, {'file': '2.png'}]})
        self.write(self.staged, 'A/b.png', b'new')
        self.assertEqual(len(install.install(self.staged, self.target)), 2)
        before = snapshot(self.target)
        self.assertEqual(install.install(self.staged, self.target), [])
        self.assertEqual(snapshot(self.target), before)


if __name__ == '__main__':
    unittest.main()

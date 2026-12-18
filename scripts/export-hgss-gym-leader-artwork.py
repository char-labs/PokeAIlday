#!/usr/bin/env python3
"""Export the HGSS Gym Leader battle start graphics at original DS pixel size.

- Front pictures: NARC a/0/5/8, five files per trainer class (NCGR, NCLR, NCER, NANR, NCBR; sub_02070D3C in
  src/pokemon.c). Sequence 1 is the intro the leader plays after arriving; sequences may carry per-frame offsets
  (NANR element type 2).
- Cut-in (overlay 115, ov115_0225F220): NARC a/1/0/9. Per-leader mugshot = palette, tiles, cells, anim at
  0x3F + 4 * leader (Falkner 0 … Clair 7, Brock 8 … Blue 15). Banner = tiles, palette, screen at 0x14 + 3 * slot;
  each Kanto leader uses the banner of the Johto leader in the same slot. VS emblem = 0x3B..0x3E.
- Party gauge (src/battle/party_gauge.c): NARC a/0/0/8 palette 110, char 340, cells 341, anim 342.

- Link battle opponents (spec 2026-11-28-local-network-battle): the protagonists' front pictures, trainer classes 0
  (PKMN TRAINER Ethan) and 1 (Lyra), members 0..4 and 5..9, stored as leaders `link-trainer-male` / `-female`.
- Gauge trainers (spec 2026-12-04-local-trainer-battles): each class in `local-trainers-v1.json`, members class × 5,
  stored as leaders `trainer-<id>`.
- Trainer encounter transitions (`ov119_0225F37C` by day, `ov119_0225F020` at night, from NARC 0x6D = a/1/0/9 opened by
  `ov01_021EFB38`): palette 0 with tiles, cells, anim 4, 6, 5 (day ball) and 7, 9, 8 (night ball and its halves).

`--verify` checks offline that every manifest PNG matches its recorded SHA-256 and that the link and gauge trainers exist.

- Johto stage 5 (docs/plans/2026-12-18-johto-stage5-opponents.md Task 3): the eight Johto leaders keyed by their app
  badge ids, with their own cut-in mugshot (0x3F + 4 * leader) and banner slot. The cut-in order is Falkner, Bugsy,
  Whitney, Morty, Jasmine, Chuck, Pryce, Clair (checked by eye 2026-12-18), not the gym order.

This game's fifth and eighth leaders are Koga and Giovanni; HGSS has no cut-in mugshot for them, so the app crops
their front picture instead (product decision 2026-11-23). Their banners are those of Janine's and Blue's slots.
"""
import hashlib
import json
import runpy
import struct
import sys
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
HELPER = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
PARTY = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-party-artwork.py')))
ROOT = Path(__file__).resolve().parents[1]
PIN = HELPER['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSGymLeaderArtwork'
# gymId: (trainer class, Kanto slot, has HGSS mugshot)
LEADERS = {
    'boulder': (98, 0, True), 'cascade': (103, 1, True), 'thunder': (104, 2, True), 'rainbow': (105, 3, True),
    'soul': (89, 4, False), 'marsh': (107, 5, True), 'volcano': (108, 6, True), 'earth': (124, 7, False),
    'green': (110, 7, True), 'red': (109, None, False),
}
# Johto gymId: (trainer class, HGSS leader index for the mugshot and banner)
JOHTO_LEADERS = {
    'zephyr': (66, 0), 'hive': (67, 1), 'plain': (70, 2), 'fog': (72, 3),
    'storm': (75, 5), 'mineral': (74, 4), 'glacier': (73, 6), 'rising': (76, 7),
}
LINK_TRAINERS = {'link-trainer-male': 0, 'link-trainer-female': 1}
# Johto stage 5 bosses (`JohtoBoss` ids): Elite Four 87/89/112/88, Champion 86, Rival 23. Front pictures only.
JOHTO_BOSSES = {'will': 87, 'koga': 89, 'bruno': 112, 'karen': 88, 'lance': 86, 'silver': 23}
GAUGE_TRAINERS = {f'trainer-{c["id"]}': c['trainerClass'] for c in json.loads(
    (ROOT / 'apps/macos/Projects/Domains/Pet/Domain/Resources/local-trainers-v1.json').read_text())['classes']}


def fetch(path, name):
    cache = CACHE / name
    if not cache.exists():
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/{path}', timeout=60).read())
    raw = cache.read_bytes()
    return raw, HELPER['archive'](raw)


def sequences(data):
    """NANR with cell-index (type 0) or cell-index + translation (type 2) elements."""
    payload = HELPER['sections'](data, b'RNAN')[b'KNBA']
    count, _, sequence_offset, frame_offset, value_offset = struct.unpack_from('<HHIII', payload)
    result = []
    for number in range(count):
        frames, loop_start, animation_type, play_mode, relative = struct.unpack_from('<HHIII', payload, sequence_offset + number * 16)
        element = animation_type & 0xFFFF
        assert element in (0, 2), f'unsupported NANR element type {element}'
        values = []
        for frame in range(frames):
            value, duration, _ = struct.unpack_from('<IHH', payload, frame_offset + relative + frame * 8)
            cell = struct.unpack_from('<H', payload, value_offset + value)[0]
            dx, dy = struct.unpack_from('<hh', payload, value_offset + value + 4) if element == 2 else (0, 0)
            values.append(dict(cell=cell, duration=duration, x=dx, y=dy))
        result.append(dict(playMode=play_mode, loopStart=loop_start, frames=values))
    return result


def sprite(archive, palette, tiles, cell_file, anim_file, prefix, files):
    pixels = HELPER['character'](archive[tiles])
    banks = HELPER['palette'](archive[palette])
    mapping, objects = HELPER['cells'](archive[cell_file])
    cells = []
    for index, oams in enumerate(objects):
        image, x, y = HELPER['render_cell'](oams, mapping, pixels, banks)
        name = f'{prefix}-{index}'
        HELPER['save_png_if_changed'](image, OUT / f'{name}.png')
        files.append(name)
        cells.append(dict(image=name, originX=x, originY=y, width=image.width, height=image.height))
    return dict(cells=cells, sequences=sequences(archive[anim_file]) if anim_file is not None else [])


def synthesized_mugshot(gym, front_cell, files):
    """App-made stand-in (2026-11-23): the head and shoulders of the front picture at 2x in the 96x64 mugshot box."""
    image = Image.open(OUT / f'{front_cell["image"]}.png').convert('RGBA')
    left, top, right, bottom = image.getbbox()
    head = [x for y in range(top, top + 8) for x in range(left, right) if image.getpixel((x, y))[3]]
    centre = sum(head) // len(head)
    crop = image.crop((centre - 24, top - 2, centre + 24, top + 30)).resize((96, 64), Image.NEAREST)
    name = f'gym-mugshot-{gym}-0'
    HELPER['save_png_if_changed'](crop, OUT / f'{name}.png')
    files.append(name)
    return dict(cells=[dict(image=name, originX=-48, originY=-32, width=96, height=64)], sequences=[], synthesized=True)


def banner(archive, slot, files):
    base = 0x14 + 3 * slot
    char = HELPER['character'](archive[base])
    banks = HELPER['palette'](archive[base + 1])
    image = PARTY['raster'](char, banks, PARTY['tilemap'](archive[base + 2]))
    box = image.getbbox()
    band = image.crop((0, box[1], image.width, box[3]))
    name = f'gym-banner-{slot}'
    HELPER['save_png_if_changed'](band, OUT / f'{name}.png')
    files.append(name)
    return dict(image=name, top=box[1], width=band.width, height=band.height)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    front_raw, front = fetch('files/a/0/5/8', 'trainer-front-058.narc')
    cut_raw, cut = fetch('files/a/1/0/9', 'encount-109.narc')
    gauge_raw, gauge = fetch('files/a/0/0/8', 'battle-obj-008.narc')
    files = []
    leaders = {}
    for gym, (trainer_class, slot, has_mugshot) in LEADERS.items():
        base = trainer_class * 5
        entry = dict(trainerClass=trainer_class, resourceIDs=list(range(base, base + 5)), bannerSlot=slot,
                     front=sprite(front, base + 1, base, base + 2, base + 3, f'gym-front-{gym}', files))
        if has_mugshot:
            m = 0x3F + 4 * (8 + slot)
            entry['mugshot'] = sprite(cut, m, m + 1, m + 2, m + 3, f'gym-mugshot-{gym}', files)
            entry['mugshotResourceIDs'] = list(range(m, m + 4))
        elif slot is not None:
            entry['mugshot'] = synthesized_mugshot(gym, entry['front']['cells'][0], files)
        leaders[gym] = entry
    for gym, (trainer_class, slot) in JOHTO_LEADERS.items():
        base = trainer_class * 5
        m = 0x3F + 4 * slot
        leaders[gym] = dict(trainerClass=trainer_class, resourceIDs=list(range(base, base + 5)), bannerSlot=slot,
                            front=sprite(front, base + 1, base, base + 2, base + 3, f'gym-front-{gym}', files),
                            mugshot=sprite(cut, m, m + 1, m + 2, m + 3, f'gym-mugshot-{gym}', files),
                            mugshotResourceIDs=list(range(m, m + 4)))
    for name, trainer_class in (LINK_TRAINERS | GAUGE_TRAINERS | JOHTO_BOSSES).items():
        base = trainer_class * 5
        leaders[name] = dict(trainerClass=trainer_class, resourceIDs=list(range(base, base + 5)), bannerSlot=None,
                             front=sprite(front, base + 1, base, base + 2, base + 3, name, files))
    banners = [banner(cut, slot, files) for slot in range(8)]
    vs = sprite(cut, 0x3B, 0x3C, 0x3D, 0x3E, 'gym-vs', files)
    text_palette = HELPER['palette'](cut[0x10])
    party_gauge = sprite(gauge, 110, 340, 341, 342, 'party-gauge', files)
    red_transition = sprite(cut, 1, 10, 12, 11, 'red-transition', files)
    trainer_day = sprite(cut, 0, 4, 6, 5, 'trainer-transition-day', files)
    trainer_night = sprite(cut, 0, 7, 9, 8, 'trainer-transition-night', files)
    manifest = dict(redTransition=red_transition, trainerDayTransition=trainer_day, trainerNightTransition=trainer_night,
        sourceCommit=PIN, sources={
        'files/a/0/5/8': hashlib.sha256(front_raw).hexdigest(), 'files/a/1/0/9': hashlib.sha256(cut_raw).hexdigest(),
        'files/a/0/0/8': hashlib.sha256(gauge_raw).hexdigest()},
        leaders=leaders, banners=banners, vs=vs, partyGauge=party_gauge,
        nameTextColors=text_palette[0][1:3],  # RGB555 fill and shadow of palette 0x10
        files={name: hashlib.sha256((OUT / f'{name}.png').read_bytes()).hexdigest() for name in files})
    (OUT / 'gym-leader-artwork-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'Exported {len(files)} gym leader images')


def verify():
    manifest = json.loads((OUT / 'gym-leader-artwork-manifest.json').read_text())
    missing = [name for name in LINK_TRAINERS | GAUGE_TRAINERS | JOHTO_LEADERS | JOHTO_BOSSES if name not in manifest['leaders']]
    changed = [name for name, digest in manifest['files'].items()
               if not (OUT / f'{name}.png').exists() or hashlib.sha256((OUT / f'{name}.png').read_bytes()).hexdigest() != digest]
    assert manifest['sourceCommit'] == PIN, manifest['sourceCommit']
    assert 'trainerDayTransition' in manifest and 'trainerNightTransition' in manifest
    assert not missing and not changed, f'missing {missing}, changed {changed}'
    print(f'Verified {len(manifest["files"])} gym leader images')


if __name__ == '__main__':
    verify() if '--verify' in sys.argv else main()

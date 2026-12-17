#!/usr/bin/env python3
"""Export Kanto HGSS pose scripts, original sheets and finite entry motion tracks.

Run with `uv run --with pillow python scripts/export-hgss-pokemon-entry.py`.
The offline C adapter uses the matching Platinum interpreter, whose opcode table,
record selection and transform routines are cross-checked against HGSS
asm/unk_02016EDC.s and src/pokemon.c. No emulator/ROM is required.
"""
import concurrent.futures
import hashlib
import io
import json
import re
import runpy
import struct
import subprocess
from pathlib import Path
from urllib.request import urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
INTERPRETER_PIN = '62bdaacdca6c56a6a396f3e9911e2f922b79bba8'
CACHE = ROOT / 'build/hgss-pokemon-entry'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSPokemonEntry'
ARCHIVE = runpy.run_path(str(ROOT / 'scripts/export-hgss-sprite-effects.py'))['archive']


def fetch(path, platinum=False):
    repo, pin = ('pokeplatinum', INTERPRETER_PIN) if platinum else ('pokeheartgold', PIN)
    dest = CACHE / repo / path
    if not dest.exists():
        data = urlopen(f'https://raw.githubusercontent.com/pret/{repo}/{pin}/{path}', timeout=60).read()
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
    return dest.read_bytes()


def build_runner():
    def stripped(path):
        return re.sub(r'^#include .*$', '', fetch(path, True).decode(), flags=re.M)
    constants, value, values = [], -1, {}
    for line in fetch('generated/pokemon_anim_constants.txt', True).decode().splitlines():
        line = line.split('#')[0].strip()
        if not line: continue
        if '=' in line:
            name, expression = map(str.strip, line.split('='))
            value = int(expression) if expression.isdigit() else values[expression]
        else: name, value = line, value + 1
        constants.append(f'#define {name} {value}')
        values[name] = value
    (CACHE / 'entry-constants.h').write_text('\n'.join(constants))
    (CACHE / 'entry-types.h').write_text(stripped('include/pokemon_anim.h'))
    source = fetch('src/pokemon_anim.c', True).decode()
    table = fetch('include/data/scripts/pokemon_anim_cmd.h', True).decode()
    functions = re.findall(r'ScriptCommand\(\w+,\s*(\w+)\)', table)
    assert len(functions) == 34
    source = source.replace('#include "data/scripts/pokemon_anim_cmd.h"', ',\n'.join(functions))
    source = re.sub(r'^#include .*$', '', source, flags=re.M)
    (CACHE / 'entry-interpreter.c').write_text(source)
    subprocess.run(['cc', '-std=c11', '-I', str(CACHE), str(ROOT / 'scripts/hgss-entry-runner.c'), '-o', str(CACHE / 'runner')], check=True)


def pose_frames(script):
    """StartAnim, then RunAnimInternal before each draw (including its first draw)."""
    result, loops, index = [], [0] * 10, 0
    pose, delay, x, unused = script[0]
    if pose == -1: return result
    assert pose in (0, 1)
    for _ in range(4096):
        if delay == 0:
            index += 1
            for _ in range(256):
                if index >= 10: return result
                next_pose, duration, next_x, unused = script[index]
                if next_pose >= -1: break
                loops[index] += 1
                if duration == 0 or loops[index] == duration:
                    loops[index] = 0
                    index += 1
                else: index = -2 - next_pose
                assert index >= 0
            else: raise ValueError('Unbounded pose loop')
            if next_pose == -1: return result
            assert next_pose in (0, 1)
            pose, delay, x = next_pose, duration, next_x
        else: delay -= 1
        result.append([pose, x])
    raise ValueError('Pose duration exceeds safety bound')


def save_transparent(image, path):
    assert image.mode == 'P'
    transparent = image.convert('RGBA')
    pixels, indices = list(transparent.get_flattened_data()), list(image.get_flattened_data())
    transparent.putdata([(r, g, b, 0 if index == 0 else 255) for (r, g, b, a), index in zip(pixels, indices)])
    transparent.save(path)


def export_species(dex, records):
    record = records[dex * 89:(dex + 1) * 89]
    entry = {}
    for side, offset in [('front', 0), ('back', 43)]:
        cry_delay, animation, delay = record[offset:offset + 3]
        script = [list(struct.unpack_from('<bBbb', record, offset + 3 + n * 4)) for n in range(10)]
        poses = pose_frames(script)
        path = CACHE / f'motion-{animation}.bin'
        tracks = json.loads(subprocess.check_output([str(CACHE / 'runner'), str(path), str(delay)]))
        assert tracks[-1][:6] == [0, 0, 0, 0, 256, 256]
        sheets = {}
        hashes = {}
        for gender in ['male', 'female']:
            source_path = f'files/poketool/pokegra/pokegra/{dex:04d}/{gender}/{side}.png'
            raw = fetch(source_path)
            if not raw: continue
            image = Image.open(io.BytesIO(raw))
            # Female placeholders represent absent gender differences.
            if image.size != (160, 80):
                assert gender == 'female', (source_path, image.size)
                continue
            if side == 'back':
                # make_pokegra.py stores the shiny palette in back PNGs. Normal
                # front AND back characters use the palette from the front PNG.
                palette_path = source_path.replace('/back.png', '/front.png')
                palette_raw = fetch(palette_path)
                if not palette_raw:
                    palette_path = palette_path.replace(f'/{gender}/', f"/{'female' if gender == 'male' else 'male'}/")
                    palette_raw = fetch(palette_path)
                image.putpalette(Image.open(io.BytesIO(palette_raw)).getpalette())
                hashes[palette_path] = hashlib.sha256(palette_raw).hexdigest()
            name = f'{dex:03d}-{side}-{gender}'
            save_transparent(image, OUT / f'{name}.png')
            # The same characters with the shiny palette, which make_pokegra.py stores in the back PNG.
            shiny_path = source_path.replace(f'/{side}.png', '/back.png')
            shiny_raw = fetch(shiny_path)
            assert Image.open(io.BytesIO(shiny_raw)).size == (160, 80), shiny_path
            shiny = image.copy()
            shiny.putpalette(Image.open(io.BytesIO(shiny_raw)).getpalette())
            save_transparent(shiny, OUT / f'{name}-shiny.png')
            hashes[shiny_path] = hashlib.sha256(shiny_raw).hexdigest()
            sheets[gender] = name
            hashes[source_path] = hashlib.sha256(raw).hexdigest()
        if 'male' not in sheets: sheets['male'] = sheets['female']
        assert 'male' in sheets
        entry[side] = dict(animation=animation, delay=delay, cryDelay=cry_delay, script=script,
                           poses=poses, motion=tracks, sheets=sheets, sourceHashes=hashes)
    return str(dex), entry


def main():
    CACHE.mkdir(parents=True, exist_ok=True); OUT.mkdir(parents=True, exist_ok=True)
    build_runner()
    record_data = fetch('files/a/1/8/0')
    records = ARCHIVE(record_data)[0]
    assert len(records) == 494 * 89
    motion_data = fetch('files/a/0/9/0')
    motions = ARCHIVE(motion_data)
    assert len(motions) == 143
    for index, motion in enumerate(motions): (CACHE / f'motion-{index}.bin').write_bytes(motion)
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        entries = dict(pool.map(lambda dex: export_species(dex, records), range(1, 252)))
    result = dict(version=1, sourceCommit=PIN, interpreterCommit=INTERPRETER_PIN,
                  sources={p: hashlib.sha256(d).hexdigest() for p, d in [('files/a/1/8/0', record_data), ('files/a/0/9/0', motion_data)]}, records=entries)
    (OUT / 'HGSSPokemonEntry.json').write_text(json.dumps(result, separators=(',', ':'), sort_keys=True) + '\n')
    print(f'Exported {len(entries)} species, front/back, finite original pose and motion tracks')


if __name__ == '__main__': main()

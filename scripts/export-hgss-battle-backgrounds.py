#!/usr/bin/env python3
"""Rasterize original HGSS NARC7 text BG tilemaps without replacing their artwork."""
import hashlib
import argparse
import json
import re
import runpy
import struct
from pathlib import Path
from urllib.request import urlopen
from PIL import Image
from hgss_move_script import decode

ROOT = Path(__file__).resolve().parents[1]
helper = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
archive, sections, character, palette = [helper[k] for k in ('archive', 'sections', 'character', 'palette')]
PIN = helper['PIN']
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBattleBackgrounds'


def screen(data):
    p = sections(data, b'RCSN')[b'NRCS']
    width, height, color, kind, length = struct.unpack_from('<HHHHI', p)
    assert kind == 0 and color == 0, (color, kind)
    assert length == width * height // 32 and 12 + length <= len(p)
    return width, height, struct.unpack_from('<' + 'H' * (length // 2), p, 12)


def raster(char, banks, scr):
    width, height, entries = scr
    assert char['depth'] == 4
    image = Image.new('RGBA', (width, height))
    pixels = image.load()
    for ty in range(height // 8):
        for tx in range(width // 8):
            # Text backgrounds store 32x32-tile screen blocks, not a linear 64-tile row.
            block = (ty // 32) * (width // 256) + tx // 32
            entry = entries[block * 1024 + (ty % 32) * 32 + tx % 32]
            tile = entry & 1023
            assert tile * 32 + 32 <= len(char['data'])
            # Loader copies just one palette (32 bytes) into hardware bank9.
            # BG maps may use bank9 while the original NCLR bank is numbered0.
            colors = next(iter(banks.values()))
            for y in range(8):
                for x in range(8):
                    sx, sy = (7-x if entry & 1024 else x), (7-y if entry & 2048 else y)
                    byte = char['data'][tile*32 + sy*4 + sx//2]
                    index = (byte >> (4*(sx%2))) & 15
                    # Filler entries outside the artwork select bank0, which the loader never
                    # fills; the reference capture shows them black.
                    c = colors[index] if entry >> 12 == 9 else 0
                    pixels[tx*8+x, ty*8+y] = tuple(round(((c >> shift) & 31)*255/31) for shift in (0,5,10)) + (255 if index else 0,)
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true')
    if parser.parse_args().self_test:
        image = raster(dict(depth=4, data=bytes([0x11]) * 32),
                       {0: [0, 31] + [0] * 14, 9: [0, 31 << 5] + [0] * 14}, (8, 8, [0x9000]))
        assert image.getpixel((0, 0)) == (255, 0, 0, 255)
        print('First stored palette / hardware bank9 self-test PASS')
        return
    CACHE.mkdir(parents=True, exist_ok=True); OUT.mkdir(parents=True, exist_ok=True)
    path = CACHE / 'background-7.narc'
    if not path.exists(): path.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/0/7').read())
    data = path.read_bytes(); members = archive(data)
    assembly = CACHE / 'overlay_07.s'
    if not assembly.exists(): assembly.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/asm/overlay_07.s').read())
    source = assembly.read_text()
    table = source.split('ov07_02234F48: ;')[1].split('\nov07_022353E4:')[0]
    raw = bytes(int(v,16) for line in table.splitlines() if '.byte' in line for v in re.findall(r'0x([0-9A-Fa-f]{2})', line))
    values = struct.unpack('<'+'I'*(len(raw)//4),raw)
    groups = [values[i:i+5] for i in range(0,len(values),5)]
    scripts = archive((CACHE / 'move-scripts.narc').read_bytes())
    moves, used = {}, set()
    for move, script in enumerate(scripts):
        ids = sorted({c['arguments'][0] for c in decode(script)['commands'] if c['opcode'] in (16,18,21)})
        if ids: moves[str(move)] = ids; used.update(ids)
    resources, diagnostics = {}, {}
    for group in sorted(used):
        charid, palid, *screens = groups[group]
        char, banks = character(members[charid]), palette(members[palid])
        variants = []
        for kind, scrid in enumerate(screens):
            image = raster(char,banks,screen(members[scrid])); name=f'bg-{group}-{kind}'
            image.save(OUT/f'{name}.png')
            variants.append(dict(image=name,width=image.width,height=image.height,screenID=scrid))
        resources[str(group)] = dict(characterID=charid,paletteID=palid,variants=variants)
    result=dict(version=1,sourceCommit=PIN,sourceSHA256=hashlib.sha256(data).hexdigest(),archiveCount=len(members),resources=resources,moves=moves,diagnostics=diagnostics,
                paletteLoad=dict(sourceColorOffset=0,colorCount=16,destinationBank=9))
    (OUT/'HGSSMoveBackgrounds.json').write_text(json.dumps(result,ensure_ascii=False,separators=(',',':'))+'\n')
    print(f'Exported {len(resources)} background groups / {sum(len(r["variants"]) for r in resources.values())} original tilemaps for {len(moves)} scripts')

if __name__ == '__main__': main()

#!/usr/bin/env python3
"""Export original NARC9 palette controllers and indexed NARC7 background rasters."""
import hashlib
import json
import re
import runpy
import struct
from pathlib import Path
from urllib.request import urlopen
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SPRITES = runpy.run_path(str(Path(__file__).with_name('export-hgss-sprite-effects.py')))
BGS = runpy.run_path(str(Path(__file__).with_name('export-hgss-battle-backgrounds.py')))
CACHE = ROOT / 'build/hgss-original-animations'
OUT = ROOT / 'apps/macos/Projects/App/Resources/HGSSBattleBackgrounds'
PIN = SPRITES['PIN']
# overlay07 E9D4's background-group dispatch.
CONTROLLERS = {0:0,1:0,3:0,4:2,5:0,19:4,53:6,52:8,22:10,58:12,28:14,29:16,17:18,14:20,2:22,11:24,57:26,7:28,44:30}


def indexed(char, scr):
    width,height,entries = scr
    image=Image.new('RGBA',(width,height)); pixels=image.load()
    for y in range(height):
        for x in range(width):
            tx,ty=x//8,y//8
            block=(ty//32)*(width//256)+tx//32
            entry=entries[block*1024+(ty%32)*32+tx%32]
            sx=7-x%8 if entry&1024 else x%8
            sy=7-y%8 if entry&2048 else y%8
            byte=char['data'][(entry&1023)*32+sy*4+sx//2]
            index=byte>>(4*(sx%2))&15
            # Filler entries select bank0, which the loader never fills: mark them 255 (black).
            if index and entry>>12!=9: index=255
            pixels[x,y]=(index,index,index,255 if index else 0)
    return image


def main():
    OUT.mkdir(parents=True,exist_ok=True); CACHE.mkdir(parents=True,exist_ok=True)
    path=CACHE/'palette-9.narc'
    if not path.exists():path.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/0/9').read())
    data=path.read_bytes(); palettes=SPRITES['archive'](data)
    graphics=SPRITES['archive']((CACHE/'background-7.narc').read_bytes())
    assembly=CACHE/'overlay_07.s'
    if not assembly.exists():assembly.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/asm/overlay_07.s').read())
    source=assembly.read_text()
    table=source.split('ov07_02234F48: ;')[1].split('\nov07_022353E4:')[0]
    raw=bytes(int(v,16) for line in table.splitlines() if '.byte' in line for v in re.findall(r'0x([0-9A-Fa-f]{2})',line))
    words=struct.unpack('<'+'I'*(len(raw)//4),raw)
    groups=[words[i:i+5] for i in range(0,len(words),5)]
    cycles={}
    for group,controller in CONTROLLERS.items():
        control=palettes[controller]
        sequence=list(control[:control.index(255)])
        duration_words=struct.unpack_from('<128H',control,128)
        durations=list(duration_words[:duration_words.index(0xff98)])
        assert len(sequence)==len(durations) and all(d>0 for d in durations)
        banks=SPRITES['palette'](palettes[controller+1])
        colors=[list(banks[i]) for i in sorted(banks)]
        assert all(index<len(colors) for index in sequence)
        charid,palid,*maps=groups[group]
        char=SPRITES['character'](graphics[charid]); assert char['depth']==4
        names=[]
        for variant,mapid in enumerate(maps):
            name=f'bg-indices-{group}-{variant}'
            indexed(char,BGS['screen'](graphics[mapid])).save(OUT/f'{name}.png');names.append(name)
        cycles[str(group)]=dict(controllerID=controller,paletteID=controller+1,sequence=sequence,durations=durations,palettes=colors,indexImages=names)
    result=dict(version=1,sourceCommit=PIN,sourceSHA256=hashlib.sha256(data).hexdigest(),archiveCount=len(palettes),cycles=cycles)
    (OUT/'HGSSBackgroundPaletteCycles.json').write_text(json.dumps(result,separators=(',',':'))+'\n')
    print(f'Exported {len(cycles)} source palette controllers and {len(cycles)*3} index rasters')

if __name__=='__main__':main()

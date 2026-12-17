#!/usr/bin/env python3
"""Draw each desktop pet's first frame in shiny colours: `PokemonSprites/<dex>-shiny.png`.

The pet sheets (`PokemonSprites/<dex>.png`) are Pokémon Black/White animated sprites, some retouched. PokeAPI/sprites
keeps those animations in normal and shiny colours with the same frames, so normal → shiny comes from pixels at the
same place. The app draws only the sheet's first frame, so only that frame is exported:

- recolour: every colour of the pet frame is one normal colour (the same DS colour, converted to 8 bits within 3)
  with one shiny colour, or the pet frame is that animation frame pixel for pixel; it is repainted.
- original: the pet frame has colours the original lacks (retouched art). The shiny animation frame that matches
  the pet frame best is used as is, on the pet frame's rectangle grown to fit it (user decision 2026-12-03).


Run with `uv run --with pillow --with numpy python scripts/export-shiny-pet-colors.py`.
"""
import hashlib
import io
import json
from pathlib import Path
from urllib.request import urlopen

import numpy as np
from PIL import Image, ImageSequence

ROOT = Path(__file__).resolve().parents[1]
PIN = '1b3b7c0a538dd2226ae08d0d2f8955125075bbd4'
SOURCE = 'sprites/pokemon/versions/generation-v/black-white/animated'
CACHE = ROOT / 'build/bw-animated'
SPRITES = ROOT / 'apps/macos/Projects/App/Resources/PokemonSprites'
TOLERANCE = 3
PAD, SHIFT = 12, 10


def fetch(path):
    dest = CACHE / path
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(urlopen(f'https://raw.githubusercontent.com/PokeAPI/sprites/{PIN}/{SOURCE}/{path}', timeout=60).read())
    return dest.read_bytes()


def frames(raw):
    return [frame.convert('RGBA') for frame in ImageSequence.Iterator(Image.open(io.BytesIO(raw)))]


def close(a, b):
    return max(abs(x - y) for x, y in zip(a, b)) <= TOLERANCE


def first_frame(dex):
    """The pet's first frame (what `PokemonSpriteLoader` crops), its rectangle on the animation canvas."""
    data = json.loads((SPRITES / f'{dex}.json').read_text())
    entry = (data['textures'][0]['frames'] if 'textures' in data else data['frames'])[0]
    f, offset = entry['frame'], entry.get('spriteSourceSize', {'x': 0, 'y': 0})
    assert not entry.get('rotated'), dex
    sheet = Image.open(SPRITES / f'{dex}.png').convert('RGBA')
    return sheet.crop((f['x'], f['y'], f['x'] + f['w'], f['y'] + f['h'])), (offset['x'], offset['y'])


def alpha(image):
    return np.asarray(image)[:, :, 3] > 0


def species(dex):
    normal_raw, shiny_raw = fetch(f'{dex}.gif'), fetch(f'shiny/{dex}.gif')
    normal, shiny = frames(normal_raw), frames(shiny_raw)
    # Normal → shiny from frame pairs of the same shape only: some shiny animations run a few frames off (Venomoth)
    # or are a different animation altogether (Scyther).
    recolour = {}
    for a, b in zip(normal, shiny):
        if a.size != b.size or not np.array_equal(alpha(a), alpha(b)): continue
        pa, pb = np.asarray(a).reshape(-1, 4), np.asarray(b).reshape(-1, 4)
        for p, q in {(tuple(p[:3]), tuple(q[:3])) for p, q in zip(pa.tolist(), pb.tolist()) if p[3]}:
            recolour.setdefault(p, set()).add(q)

    pet, (x, y) = first_frame(dex)
    width, height = pet.size
    colours = {p[:3] for p in pet.get_flattened_data() if p[3]}
    near = {c: [n for n in recolour if close(c, n)] for c in colours}
    if all(len(n) == 1 and len(recolour[n[0]]) == 1 for n in near.values()):
        table = {c: next(iter(recolour[n[0]])) for c, n in near.items()}
        out = pet.copy()
        out.putdata([table[p[:3]] + (p[3],) if p[3] else p for p in pet.get_flattened_data()])
        method, extra = 'recolour', {}
    else:
        # The shiny frame and position whose shape is closest to the pet frame, on a padded canvas.
        size = (normal[0].size[0] + 2 * PAD, normal[0].size[1] + 2 * PAD)
        target = Image.new('RGBA', size)
        target.paste(pet, (x + PAD, y + PAD))
        mask = alpha(target)
        best = None
        for k, frame in enumerate(shiny):
            for dx in range(-SHIFT, SHIFT + 1):
                for dy in range(-SHIFT, SHIFT + 1):
                    candidate = Image.new('RGBA', size)
                    candidate.paste(frame, (PAD + dx, PAD + dy))
                    miss = int(np.count_nonzero(alpha(candidate) != mask))
                    if best is None or miss < best[0]: best = (miss, k, dx, dy, candidate)
        miss, k, dx, dy, candidate = best
        # The pet rectangle, grown to the shiny frame's own pixels where the pose reaches past it.
        left, top, right, bottom = candidate.getbbox()
        out = candidate.crop((min(x + PAD, left), min(y + PAD, top), max(x + PAD + width, right), max(y + PAD + height, bottom)))
        method, extra = 'original', dict(animationFrame=k, shift=[dx, dy], shapeMismatch=miss)
    out.save(SPRITES / f'{dex}-shiny.png', optimize=True)
    return str(dex), dict(method=method, **extra, sources={
        f'{SOURCE}/{dex}.gif': hashlib.sha256(normal_raw).hexdigest(),
        f'{SOURCE}/shiny/{dex}.gif': hashlib.sha256(shiny_raw).hexdigest(),
        f'PokemonSprites/{dex}.png': hashlib.sha256((SPRITES / f'{dex}.png').read_bytes()).hexdigest()},
        image=hashlib.sha256((SPRITES / f'{dex}-shiny.png').read_bytes()).hexdigest())


def main():
    result = dict(version=1, sourceRepository='https://github.com/PokeAPI/sprites', sourceCommit=PIN,
                  species=dict(species(dex) for dex in range(1, 252)))
    (SPRITES / 'PokemonShinySprites.json').write_text(json.dumps(result, indent=1, sort_keys=True) + '\n')
    methods = [s['method'] for s in result['species'].values()]
    print(f"{methods.count('recolour')} recoloured, {methods.count('original')} original shiny frames")


if __name__ == '__main__': main()

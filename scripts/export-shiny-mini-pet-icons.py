#!/usr/bin/env python3
"""Shiny mini pet icons: `PokemonMenuIcons/menu-<dex>-shiny.png`, the HGSS menu icon in shiny colours.

HGSS has no shiny icons (`Boxmon_GetIconNaix` and `GetMonIconPaletteEx` read only species, form and egg), and the
icons share three palettes, so their colours do not match the battle pictures part for part. The colours are chosen
by hand per species in `scripts/shiny-mini-pet-icon-colours.json` (icon colour → shiny colour), from the part's
colour in the HGSS shiny battle picture (`HGSSPokemonEntry/<dex>-front-*-shiny.png`). Colours not listed stay; the
icon's pixels and shape are unchanged (user decision 2026-12-03: colour the HGSS icon, not another picture).

Run with `python3 scripts/export-shiny-mini-pet-icons.py`.
"""
import hashlib
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ICONS = ROOT / 'apps/macos/Projects/App/Resources/PokemonMenuIcons'
TABLE = ROOT / 'scripts/shiny-mini-pet-icon-colours.json'


def rgb(text):
    return tuple(int(text[i:i + 2], 16) for i in (0, 2, 4))


def species(dex, colours):
    source = ICONS / f'menu-{dex}.png'
    icon = Image.open(source).convert('RGBA')
    pixels = list(icon.get_flattened_data())
    present = {p[:3] for p in pixels if p[3]}
    table = {rgb(a): rgb(b) for a, b in colours.items()}
    missing = set(table) - present
    assert not missing, f'{dex}: {missing} not in the icon'
    icon.putdata([table.get(p[:3], p[:3]) + (p[3],) if p[3] else p for p in pixels])
    out = ICONS / f'menu-{dex}-shiny.png'
    icon.save(out, optimize=True)
    return str(dex), dict(source=hashlib.sha256(source.read_bytes()).hexdigest(),
                          image=hashlib.sha256(out.read_bytes()).hexdigest())


def main():
    table = json.loads(TABLE.read_text())['species']
    result = dict(version=1, colours='scripts/shiny-mini-pet-icon-colours.json',
                  species=dict(species(dex, table[str(dex)]) for dex in range(1, 152)))
    (ICONS / 'PokemonShinyMenuIcons.json').write_text(json.dumps(result, indent=1, sort_keys=True) + '\n')
    print(f"{len(result['species'])} shiny mini pet icons")


if __name__ == '__main__': main()

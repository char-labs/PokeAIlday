#!/usr/bin/env python3
"""Reproduce party card backgrounds from pinned HGSS tile maps."""
import hashlib
import json
from pathlib import Path
import struct
import urllib.request
from importlib.util import spec_from_file_location, module_from_spec
from PIL import Image, ImageFilter

REVISION = "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd"
OUT = Path(__file__).resolve().parents[1] / "apps/macos/Projects/App/Resources/PartyUI"
OUT.mkdir(parents=True, exist_ok=True)
files, sources = {}, {}
for index, suffix in [(2, "NCGR"), (8, "NCLR"), (15, "NCGR"), (16, "NCLR"), (17, "NSCR"), (22, "NSCR")]:
    path = f"files/graphic/plist_gra/plist_gra_{index:08d}.{suffix}"
    url = f"https://raw.githubusercontent.com/pret/pokeheartgold/{REVISION}/{path}"
    files[index] = urllib.request.urlopen(url).read()
    sources[path] = hashlib.sha256(files[index]).hexdigest()
palette = list(struct.unpack_from("<256H", files[16], 40))

def render(map_index, row, width, height, selected=False, compat=False):
    colors = palette.copy()
    if selected:
        colors[48:56] = palette[112:120]
    result = Image.new("RGBA", (width, height))
    for y in range(height):
        for x in range(width):
            entry = struct.unpack_from("<H", files[map_index], 36 + ((y // 8 + row) * 32 + x // 8) * 2)[0]
            # party_menu.c sub_0207A174(..., FALSE): TM/HM use fills tiles (6..14, 3) with 0x4B, keeping the palette.
            if compat and y // 8 == 3 and 6 <= x // 8 < 15:
                entry = (entry & 0xF000) | 0x4B
            xx, yy = x % 8, y % 8
            if entry & 1024: xx = 7 - xx
            if entry & 2048: yy = 7 - yy
            packed = files[15][48 + (entry & 1023) * 32 + yy * 4 + xx // 2]
            color = (packed >> (4 * (xx % 2))) & 15
            value = colors[(entry >> 12) * 16 + color]
            result.putpixel((x, y), ((value & 31) * 255 // 31, ((value >> 5) & 31) * 255 // 31,
                                     ((value >> 10) & 31) * 255 // 31, 255 if color else 0))
    return result

for name, row in [("lead", 0), ("member", 6), ("empty", 12)]:
    render(22, row, 128, 48).save(OUT / f"party-{name}.png")
    if name == "empty":
        continue
    for suffix, compat in [("", False), ("-compat", True)]:
        if compat:
            render(22, row, 128, 48, compat=True).save(OUT / f"party-{name}{suffix}.png")
        selected = render(22, row, 128, 48, True, compat)
        # Follow the actual card silhouette, including the curved lead edge.
        outline = Image.new("RGBA", selected.size, (255, 32, 24, 0))
        outline.putalpha(selected.getchannel("A").filter(ImageFilter.MaxFilter(5)))
        outline.alpha_composite(selected)
        outline.save(OUT / f"party-{name}{suffix}-selected.png")
render(17, 0, 256, 192).save(OUT / "party-background.png")
ball = Image.new("RGBA", (32, 32))
ball_palette = struct.unpack_from("<16H", files[8], 40)
for y in range(32):
    for x in range(32):
        tile = (y // 8) * 4 + x // 8
        packed = files[2][48 + tile * 32 + (y % 8) * 4 + (x % 8) // 2]
        color = (packed >> (4 * (x % 2))) & 15
        value = ball_palette[color]
        ball.putpixel((x, y), ((value & 31) * 255 // 31, ((value >> 5) & 31) * 255 // 31,
                               ((value >> 10) & 31) * 255 // 31, 255 if color else 0))
ball.save(OUT / "party-ball.png")
font_path = "files/graphic/font/font_00000005.bin"
font_bytes = urllib.request.urlopen(f"https://raw.githubusercontent.com/pret/pokeheartgold/{REVISION}/{font_path}").read()
sources[font_path] = hashlib.sha256(font_bytes).hexdigest()
spec = spec_from_file_location("hgss_icons", Path(__file__).with_name("import-hgss-menu-icons.py"))
icons = module_from_spec(spec)
spec.loader.exec_module(icons)
font = icons.decompress(font_bytes)[48:]
colors = [(0, 0, 0, 0)]
for index in [15, 14]:
    value = palette[index]
    colors.append(((value & 31) * 255 // 31, ((value >> 5) & 31) * 255 // 31, ((value >> 10) & 31) * 255 // 31, 255))
# message_printer.c: digits at n*32, slash at 0x140, Lv. at 0x160.
for name, offset, width in [(str(n), n * 32, 8) for n in range(10)] + [("slash", 0x140, 8), ("level", 0x160, 16)]:
    glyph = Image.new("RGBA", (width, 8))
    for y in range(8):
        for x in range(width):
            packed = font[offset + (x // 8) * 32 + y * 4 + (x % 8) // 2]
            glyph.putpixel((x, y), colors[(packed >> (4 * (x % 2))) & 15])
    glyph.save(OUT / f"party-number-{name}.png")
(OUT / "party-ui-manifest.json").write_text(json.dumps({"revision": REVISION, "sourceSHA256": sources,
    "derivation": "4bpp NCGR + NSCR maps; selected palette 48..55 <- 112..119, alpha silhouette expanded 2px red; TM/HM -compat panels fill tiles (6..14,3) with 0x4B; party ball first 32x32 cell of NCGR2 with NCLR8"}, indent=2) + "\n")

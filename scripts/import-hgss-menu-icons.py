#!/usr/bin/env python3
"""Import the pinned HGSS menu and pocket graphics; never download at app runtime."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import urllib.request
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "apps/macos/Projects/App/Resources/MenuUIIcons"
REVISION = "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd"
BASE = f"https://raw.githubusercontent.com/pret/pokeheartgold/{REVISION}/"


def decompress(data):
    if data[0] != 0x10:
        return data
    length = int.from_bytes(data[1:4], "little")
    result, cursor = bytearray(), 4
    while len(result) < length:
        flags = data[cursor]
        cursor += 1
        for bit in range(7, -1, -1):
            if len(result) >= length:
                break
            if flags & (1 << bit):
                value = (data[cursor] << 8) | data[cursor + 1]
                cursor += 2
                for _ in range((value >> 12) + 3):
                    result.append(result[-((value & 4095) + 1)])
            else:
                result.append(data[cursor])
                cursor += 1
    return bytes(result)


def archive(data):
    assert data[:4] == b"NARC"
    blocks, cursor = {}, 16
    for _ in range(struct.unpack_from("<H", data, 14)[0]):
        size = struct.unpack_from("<I", data, cursor + 4)[0]
        blocks[data[cursor:cursor + 4]] = data[cursor + 8:cursor + size]
        cursor += size
    table, body = blocks[b"BTAF"], blocks[b"GMIF"]
    return [decompress(body[start:end]) for start, end in
            (struct.unpack_from("<II", table, 4 + i * 8) for i in range(struct.unpack_from("<H", table)[0]))]


def palette(data):
    assert data[:4] == b"RLCN"
    return [((v & 31) * 255 // 31, ((v >> 5) & 31) * 255 // 31,
             ((v >> 10) & 31) * 255 // 31, 255) for v in struct.unpack_from("<16H", data, 40)]


def pixel(data, tile, x, y):
    return (data[tile * 32 + y * 4 + x // 2] >> (4 * (x % 2))) & 15


def button(data, colors):
    assert data[:4] == b"RGCN"
    data = data[48:48 + 640]
    image = Image.new("RGBA", (40, 32))
    # NCER cells combine one 32x32 object and one 8x32 object, at x=32.
    for tile in range(20):
        bx, by = ((tile % 4) * 8, (tile // 4) * 8) if tile < 16 else (32, (tile - 16) * 8)
        for y in range(8):
            for x in range(8):
                value = pixel(data, tile, x, y)
                if value:
                    image.putpixel((bx + x, by + y), colors[value])
    return image


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--download", action="store_true")
    args = parser.parse_args()
    if not args.download:
        manifest = json.loads((OUT / "manifest.json").read_text())
        for name, digest in manifest["sha256"].items():
            assert hashlib.sha256((OUT / name).read_bytes()).hexdigest() == digest, name
        print("Verified HGSS menu icons:", len(manifest["sha256"]))
        return
    sources = {}

    def fetch(path):
        data = urllib.request.urlopen(BASE + path).read()
        sources[path] = hashlib.sha256(data).hexdigest()
        return data

    menu = archive(fetch("files/a/0/1/4"))
    colors = palette(menu[15])
    # Start-menu buttons; ov27_0225CF94 maps 33 Trainer Card, 39 Options, 45 Chat and 48 Log (Union Room).
    images = {"pokemon": button(menu[21], colors), "bag": button(menu[27], colors),
              "account": button(menu[33], colors), "options": button(menu[39], colors),
              "trade": button(menu[45], colors), "storage": button(menu[48], colors)}
    pocket = fetch("files/graphic/bag/bag_graphics/bag_graphics_00016.NCGR")[48:]
    pocket_colors = palette(fetch("files/graphic/bag/bag_graphics/bag_graphics_00017.NCLR"))
    blank = images["pokemon"].copy()
    for x in range(5, 35):
        for y in range(32):
            blank.putpixel((x, y), images["pokemon"].getpixel((5, y)))
    for name, column in [("store", 0), ("battle", 24)]:
        image = blank.copy()
        glyph = Image.new("RGBA", (16, 16))
        for y in range(16):
            for x in range(16):
                tile = (y // 8) * 32 + column + x // 8
                value = pixel(pocket, tile, x % 8, y % 8)
                if value not in (0, 1):
                    glyph.putpixel((x, y), pocket_colors[value])
        glyph = glyph.crop(glyph.getbbox())
        glyph = glyph.resize((glyph.width * 2, glyph.height * 2), Image.Resampling.NEAREST)
        image.alpha_composite(glyph, ((40 - glyph.width) // 2, (32 - glyph.height) // 2))
        images[name] = image
    # Boulder Badge: Trainer Card badge object 8 (12 frames each), first frame, palette member 32 slot 0.
    card = archive(fetch("files/a/0/4/9"))
    chars = card[46][card[46].find(b"RAHC") + 32:]
    tint = palette(card[32])
    glyph = Image.new("RGBA", (32, 32))
    for tile in range(16):
        for y in range(8):
            for x in range(8):
                value = pixel(chars, 8 * 12 * 16 + tile, x, y)
                if value:
                    glyph.putpixel(((tile % 4) * 8 + x, (tile // 4) * 8 + y), tint[value])
    glyph = glyph.crop(glyph.getbbox())
    image = blank.copy()
    image.alpha_composite(glyph, ((40 - glyph.width) // 2, (32 - glyph.height) // 2))
    images["badges"] = image
    OUT.mkdir(parents=True, exist_ok=True)
    hashes = {}
    for name, image in images.items():
        path = OUT / f"hgss-menu-{name}.png"
        image.save(path)
        hashes[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
    (OUT / "manifest.json").write_text(json.dumps({"revision": REVISION, "sources": sources,
        "sha256": hashes}, indent=2) + "\n")
    print("Imported", len(images), "HGSS menu icons")


if __name__ == "__main__":
    main()

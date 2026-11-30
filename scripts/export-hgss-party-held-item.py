#!/usr/bin/env python3
"""Extract the original held-item tile using only the Python standard library."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
from urllib.request import urlopen
import zlib

REVISION = "8946577385ef0e3b1a29f2f56c03db20fd675cb0"
SOURCE = "files/graphic/plist_gra"
ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "apps/macos/Projects/App/Resources/PartyUI"
SOURCES = {
    "plist_gra_00000018.NANR": "e124537f5539606d44c2acac27dd64082aeb95f25729f955a9bce532eca8f209",
    "plist_gra_00000019.NCER": "cd6ca7c577e6b08570a6b77c34c328cdd570dc6ae0f5cbb83dcad560e4afe310",
    "plist_gra_00000020.NCGR": "c86908497ffe670459ca6cab1e16fb104a4f7e1560af10cacd0a9613fc1160d7",
    "plist_gra_00000021.NCLR": "d0f9b2a2f3f1e8e896023351af63edfe69fa0dd9d12d92177a6e7ab7ed69fca8",
}


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / "build/party-held-item-source")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    files = {}
    for name, expected in SOURCES.items():
        cached = args.cache / name
        if not cached.exists():
            url = f"https://raw.githubusercontent.com/pret/pokeheartgold/{REVISION}/{SOURCE}/{name}"
            cached.write_bytes(urlopen(url, timeout=30).read())
        data = cached.read_bytes()
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f"Source hash mismatch: {name}")
        files[name.rsplit(".", 1)[1]] = data

    # NCER cell 0: one square 8x8 OAM, (-8, 0), tile 0, palette bank 0.
    assert struct.unpack_from("<H", files["NCER"], 0x30)[0] == 1
    assert struct.unpack_from("<3H", files["NCER"], 0x60) == (0, 0x1F8, 0)
    # NANR sequence 0 is a single frame selecting cell 0 (no timing to reproduce).
    assert struct.unpack_from("<H", files["NANR"], 0x30)[0] == 1
    assert struct.unpack_from("<H", files["NANR"], 0x78)[0] == 0
    assert len(files["NCGR"][48:]) == 3 * 32
    palette = struct.unpack_from("<16H", files["NCLR"], 40)
    tile = files["NCGR"][48:80]
    rows = []
    for y in range(8):
        row = bytearray([0])  # PNG filter: None.
        for x in range(8):
            index = (tile[y * 4 + x // 2] >> (4 * (x % 2))) & 15
            value = palette[index]
            row.extend(((value & 31) * 255 // 31,
                        ((value >> 5) & 31) * 255 // 31,
                        ((value >> 10) & 31) * 255 // 31,
                        255 if index else 0))
        rows.append(row)
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">2I5B", 8, 8, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(b"".join(rows))) + chunk(b"IEND", b""))
    args.output.mkdir(parents=True, exist_ok=True)
    output = args.output / "party-held-item.png"
    output.write_bytes(png)
    manifest = {
        "repository": "https://github.com/pret/pokeheartgold",
        "revision": REVISION,
        "sourceSHA256": {f"{SOURCE}/{name}": digest for name, digest in SOURCES.items()},
        "resourceIDs": {"NANR": 18, "NCER": 19, "NCGR": 20, "NCLR": 21},
        "resourceTables": [48, 49, 51],
        "derivation": "Sequence 0, cell 0, tile 0, palette bank 0; 4bpp low nibble first; color index 0 transparent; RGB5 * 255 // 31 (existing PartyUI convention). No redraw or resize.",
        "cellOffset": [-8, 0],
        "size": [8, 8],
        "animation": "Single frame; mail (tile 1) and capsule (tile 2) excluded.",
        "script": "scripts/export-hgss-party-held-item.py",
        "imageSHA256": hashlib.sha256(png).hexdigest(),
    }
    (args.output / "party-held-item-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Exported {output} ({len(png)} bytes, 8x8 RGBA)")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Shrink PNGs in place without changing a single pixel.

Each file is re-encoded as an exact palette PNG when it has 256 colours or fewer, otherwise re-compressed
as it is. Colour chunks (sRGB, gAMA, cHRM, iCCP) are copied over byte for byte. A file is replaced only
when the result is smaller and decodes to the same RGBA pixels. Animated PNGs are left alone: Pillow
would re-encode their frames and timing. Needs Pillow.

    python3 scripts/optimize-pngs.py private-assets/apps/macos/Projects/App/Resources
"""
import io
import struct
import sys
from pathlib import Path
from typing import Optional

from PIL import Image

COLOUR_CHUNKS = {b"sRGB", b"gAMA", b"cHRM", b"iCCP"}
HEADER_END = 8 + 25  # signature and IHDR; colour chunks must come before PLTE and IDAT


def chunks(data: bytes):
    """(type, whole chunk bytes) in file order."""
    offset = 8
    while offset + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[offset:offset + 8])
        yield kind, data[offset:offset + 12 + length]
        offset += 12 + length


def exact_palette(rgba: Image.Image) -> Optional[Image.Image]:
    colours = rgba.getcolors(256)
    if colours is None:
        return None
    index = {colour: i for i, (_, colour) in enumerate(colours)}
    image = Image.new("P", rgba.size)
    image.putdata([index[pixel] for pixel in rgba.getdata()])
    image.putpalette([channel for _, colour in colours for channel in colour[:3]])
    alpha = bytes(colour[3] for _, colour in colours)
    if any(value < 255 for value in alpha):
        image.info["transparency"] = alpha
    return image


def optimized(data: bytes) -> Optional[bytes]:
    """Smaller bytes with identical pixels, or None to keep the file."""
    found = list(chunks(data))
    if any(kind == b"acTL" for kind, _ in found):
        return None
    colour = b"".join(chunk for kind, chunk in found if kind in COLOUR_CHUNKS)
    original = Image.open(io.BytesIO(data))
    rgba = original.convert("RGBA")
    best = None
    for image in (exact_palette(rgba), original):
        if image is None:
            continue
        output = io.BytesIO()
        image.save(output, "PNG", optimize=True, icc_profile=None, **({"transparency": image.info["transparency"]}
                                                                     if "transparency" in image.info else {}))
        encoded = output.getvalue()
        candidate = encoded[:HEADER_END] + colour + encoded[HEADER_END:]
        if len(candidate) < len(best or data) and Image.open(io.BytesIO(candidate)).convert("RGBA").tobytes() == rgba.tobytes():
            best = candidate
    return best


def main(directories) -> int:
    before = after = changed = 0
    for directory in directories:
        for path in sorted(Path(directory).rglob("*.png")):
            data = path.read_bytes()
            smaller = optimized(data)
            before += len(data)
            if smaller is not None:
                path.write_bytes(smaller)
                changed += 1
            after += len(smaller or data)
    print(f"optimize-pngs: {changed} files, {before / 1048576:.1f} MB -> {after / 1048576:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

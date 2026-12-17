#!/usr/bin/env python3
"""Import or verify pinned, unmodified HGSS battle sprites (stdlib only)."""

import argparse
import concurrent.futures
import hashlib
import json
import struct
import urllib.error
import urllib.request
import zlib
from pathlib import Path

REVISION = "1b3b7c0a538dd2226ae08d0d2f8955125075bbd4"
SOURCE = f"https://raw.githubusercontent.com/PokeAPI/sprites/{REVISION}/sprites/pokemon/versions/generation-iv/heartgold-soulsilver"
ROOT = Path(__file__).resolve().parent.parent
DESTINATION = ROOT / "apps/macos/Projects/App/Resources/BattleSprites"
MANIFEST = DESTINATION / "hgss-battle-sprites-manifest.json"
# The pinned PokeAPI Pichu picture is a different pose from the ROM, so #172 takes the ROM entry sheet's first frame instead.
ROM_SHEETS = {(172, "front"): "HGSSPokemonEntry/172-front-male.png", (172, "back"): "HGSSPokemonEntry/172-back-male.png"}

# Unown letters other than A (A is the plain 201); upstream file names are 201-<form>.png.
UNOWN_FORMS = [*"bcdefghijklmnopqrstuvwxyz", "exclamation", "question"]


def png_metadata(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("Not a PNG/APNG")
    cursor = 8
    canvas = None
    declared_frames = None
    frames = []
    delays = []
    saw_end = False
    while cursor < len(data):
        length = struct.unpack_from(">I", data, cursor)[0]
        kind = data[cursor + 4:cursor + 8]
        payload = data[cursor + 8:cursor + 8 + length]
        expected_crc = struct.unpack_from(">I", data, cursor + 8 + length)[0]
        if zlib.crc32(kind + payload) & 0xFFFFFFFF != expected_crc:
            raise ValueError("PNG CRC mismatch")
        if kind == b"IHDR":
            canvas = struct.unpack_from(">II", payload)
        elif kind == b"acTL":
            declared_frames = struct.unpack_from(">I", payload)[0]
        elif kind == b"fcTL":
            _, width, height, x, y, numerator, denominator, _, _ = struct.unpack(">IIIIIHHBB", payload)
            frames.append((width, height, x, y))
            delays.append(numerator / (denominator or 100))
        elif kind == b"IEND":
            saw_end = True
        cursor += 12 + length
    if not saw_end or canvas is None or cursor != len(data):
        raise ValueError("Incomplete PNG")
    width, height = canvas
    if not 0 < width <= 1024 or not 0 < height <= 1024:
        raise ValueError("Invalid canvas")
    if declared_frames is not None and declared_frames != len(frames):
        raise ValueError("APNG frame count mismatch")
    for frame_width, frame_height, x, y in frames:
        if frame_width <= 0 or frame_height <= 0 or x + frame_width > width or y + frame_height > height:
            raise ValueError("APNG frame outside original canvas")
    return {
        "width": width,
        "height": height,
        "frameCount": declared_frames or 1,
        "frameDurations": delays,
    }


def expected_assets():
    for dex in range(1, 252):
        yield dex, "front", ROM_SHEETS.get((dex, "front"), f"{dex}.png"), f"hgss-front-{dex:03d}.png"
        yield dex, "back", ROM_SHEETS.get((dex, "back"), f"back/{dex}.png"), f"hgss-back-{dex:03d}.png"
        # This pinned upstream actually stores APNGs, despite generic animation descriptions.
        yield dex, "animated-front", f"animated/{dex}.png", f"hgss-front-animated-{dex:03d}.png"
    for form in UNOWN_FORMS:
        yield 201, "front", f"201-{form}.png", f"hgss-front-201-{form}.png"
        yield 201, "back", f"back/201-{form}.png", f"hgss-back-201-{form}.png"
        yield 201, "animated-front", f"animated/201-{form}.png", f"hgss-front-animated-201-{form}.png"


def download(asset):
    dex, role, path, filename = asset
    try:
        if path in ROM_SHEETS.values():
            import io
            from PIL import Image
            buffer = io.BytesIO()
            Image.open(DESTINATION.parent / path).convert("RGBA").crop((0, 0, 80, 80)).save(buffer, "PNG")
            data = buffer.getvalue()
        else:
            with urllib.request.urlopen(f"{SOURCE}/{path}", timeout=30) as response:
                data = response.read()
    except urllib.error.HTTPError as error:
        if error.code == 404 and role == "animated-front":
            return {"missingAnimatedDex": dex}
        raise
    metadata = png_metadata(data)
    if role != "animated-front" and (metadata["width"], metadata["height"]) != (80, 80):
        raise ValueError(f"Unexpected static canvas: {filename}: {metadata}")
    (DESTINATION / filename).write_bytes(data)
    return {
        "dex": dex,
        "role": role,
        "file": filename,
        "sourcePath": path,
        "sha256": hashlib.sha256(data).hexdigest(),
        "bytes": len(data),
        **metadata,
    }


def import_assets():
    DESTINATION.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        results = list(pool.map(download, expected_assets()))
    files = sorted((result for result in results if "file" in result), key=lambda row: row["file"])
    manifest = {
        "formatVersion": 1,
        "repository": "https://github.com/PokeAPI/sprites",
        "revision": REVISION,
        "sourceRoot": SOURCE,
        "missingAnimatedDex": sorted(result["missingAnimatedDex"] for result in results if "missingAnimatedDex" in result),
        "animatedBackFiles": 0,
        "gifFiles": 0,
        "files": files,
    }
    MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n")


def verify():
    manifest = json.loads(MANIFEST.read_text())
    if manifest["formatVersion"] != 1 or manifest["revision"] != REVISION or manifest["sourceRoot"] != SOURCE:
        raise ValueError("Unexpected upstream revision")
    if manifest["animatedBackFiles"] != 0 or manifest["gifFiles"] != 0:
        raise ValueError("This pinned import does not contain GIF or animated back artwork")
    expected = {filename: (dex, role, path) for dex, role, path, filename in expected_assets()}
    actual = set()
    coverage = {"front": set(), "back": set(), "animated-front": set()}
    animated = 0
    for entry in manifest["files"]:
        filename = entry["file"]
        if filename in actual or filename not in expected:
            raise ValueError(f"Duplicate/unexpected asset: {filename}")
        dex, role, source_path = expected[filename]
        if (entry["dex"], entry["role"], entry["sourcePath"]) != (dex, role, source_path):
            raise ValueError(f"Incorrect source mapping: {filename}")
        data = (DESTINATION / filename).read_bytes()
        if entry["sha256"] != hashlib.sha256(data).hexdigest() or entry["bytes"] != len(data):
            raise ValueError(f"Checksum mismatch: {filename}")
        metadata = png_metadata(data)
        if any(entry[key] != value for key, value in metadata.items()):
            raise ValueError(f"Incorrect image/frame metadata: {filename}")
        if role != "animated-front" and (metadata["width"], metadata["height"]) != (80, 80):
            raise ValueError(f"Static canvas changed: {filename}")
        actual.add(filename)
        coverage[role].add(dex)
        animated += role == "animated-front" and metadata["frameCount"] > 1
    for role in ("front", "back"):
        if coverage[role] != set(range(1, 252)):
            raise ValueError(f"Incomplete {role} coverage")
    missing = set(range(1, 252)) - coverage["animated-front"]
    if missing != set(manifest["missingAnimatedDex"]):
        raise ValueError("Unrecorded animation coverage gap")
    if set(path.name for path in DESTINATION.iterdir() if path.is_file()) != actual | {MANIFEST.name}:
        raise ValueError("Untracked/missing sprite image")
    print(json.dumps({"revision": REVISION, "front": len(coverage["front"]), "back": len(coverage["back"]),
                      "animatedFrontFiles": len(coverage["animated-front"]), "multiFrameAPNG": animated,
                      "missingAnimatedDex": sorted(missing), "gifFiles": 0,
                      "originalBytes": sum(entry["bytes"] for entry in manifest["files"])}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--download", action="store_true", help="Download pinned originals and regenerate the manifest")
    args = parser.parse_args()
    if args.download:
        import_assets()
    verify()

#!/usr/bin/env python3
"""Collect pinned HGSS particle data for the native animation importer.

This does not convert SPA particle programs to Lottie or runnable game animations.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
from urllib.request import urlopen

COMMIT = "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd"
SOURCE = "files/a/0/2/9"


def members(data):
    if len(data) < 16 or data[:4] != b"NARC":
        raise ValueError("Not a NARC archive")
    declared, header, count = struct.unpack_from("<IHH", data, 8)
    if declared != len(data) or header != 16:
        raise ValueError("Invalid NARC envelope")
    position, allocation, image = header, None, None
    for _ in range(count):
        if position + 8 > len(data):
            raise ValueError("Truncated block")
        kind, size = struct.unpack_from("<4sI", data, position)
        if size < 8 or position + size > len(data):
            raise ValueError("Invalid block length")
        if kind == b"BTAF":
            entries = struct.unpack_from("<H", data, position + 8)[0]
            if size != 12 + entries * 8:
                raise ValueError("Invalid allocation table")
            allocation = [struct.unpack_from("<II", data, position + 12 + i * 8) for i in range(entries)]
        elif kind == b"GMIF":
            image = data[position + 8:position + size]
        position += size
    if position != len(data) or allocation is None or image is None:
        raise ValueError("Missing or trailing archive data")
    result = []
    for start, end in allocation:
        if not 0 <= start <= end <= len(image):
            raise ValueError("Invalid member range")
        payload = image[start:end]
        if len(payload) < 32 or payload[:4] != b" APS":
            raise ValueError("Expected SPA particle program")
        result.append(payload)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path("build/hgss-original-animations"))
    args = parser.parse_args()
    source_url = f"https://raw.githubusercontent.com/pret/pokeheartgold/{COMMIT}/{SOURCE}"
    with urlopen(source_url, timeout=60) as response:
        archive = response.read()
    payloads = members(archive)
    destination = args.output
    destination.mkdir(parents=True, exist_ok=True)
    (destination / "particles.narc").write_bytes(archive)
    metadata = []
    for index, payload in enumerate(payloads):
        filename = f"particle-{index:04}.spa"
        (destination / filename).write_bytes(payload)
        emitters, textures = struct.unpack_from("<HH", payload, 8)
        metadata.append(dict(index=index, file=filename, bytes=len(payload), emitters=emitters,
                             textures=textures, sha256=hashlib.sha256(payload).hexdigest()))
    manifest = dict(repository="https://github.com/pret/pokeheartgold", commit=COMMIT,
                    source=SOURCE, sourceURL=source_url, sha256=hashlib.sha256(archive).hexdigest(),
                    format="Nitro SPL/SPA", runtimeIntegrated=False, resources=metadata)
    (destination / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Validated {len(payloads)} SPA resources: {destination.resolve()}")


if __name__ == "__main__":
    main()

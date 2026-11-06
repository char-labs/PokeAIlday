#!/usr/bin/env python3
"""Import or verify eight pinned, unmodified canonical HGSS trainer PNGs."""

import argparse
import hashlib
import json
import runpy
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REVISION = "d98f9e5b35e23500bdffdd1237d5482bdee9be49"
REPOSITORY = "https://github.com/smogon/sprites"
SOURCE_DIRECTORY = "src/_uncategorized/canonical/trainers/gen4/heartgold-soulsilver"
DESTINATION = ROOT / "apps/macos/Projects/App/Resources/TrainerSprites"
MANIFEST = DESTINATION / "hgss-trainer-sprites-manifest.json"
# Reuse the existing stdlib PNG/APNG CRC, chunk and frame-bound validator.
png_metadata = runpy.run_path(str(ROOT / "scripts/import-hgss-battle-sprites.py"))["png_metadata"]
TRAINERS = {
    "boulder": ("Brock", "웅", 46, 52),
    "cascade": ("Misty", "이슬", 52, 74),
    "thunder": ("Lt._Surge", "마티스", 68, 80),
    "rainbow": ("Erika", "민화", 48, 78),
    "soul": ("Koga", "독수", 76, 68),
    "marsh": ("Sabrina", "초련", 54, 78),
    "volcano": ("Blaine", "강연", 36, 80),
    "earth": ("Giovanni", "비주기", 42, 80),
}


def source_path(name):
    return f"{SOURCE_DIRECTORY}/{name}.png"


def source_url(name):
    return f"https://raw.githubusercontent.com/smogon/sprites/{REVISION}/{source_path(name)}"


def download():
    # Stage all downloads in memory first: a failed request does not partially replace the pack.
    pending = []
    for gym_id, (name, display_name, width, height) in TRAINERS.items():
        with urllib.request.urlopen(source_url(name), timeout=30) as response:
            data = response.read()
        metadata = png_metadata(data)
        if (metadata["width"], metadata["height"], metadata["frameCount"]) != (width, height, 1):
            raise ValueError(f"Unexpected pinned trainer image: {name}: {metadata}")
        pending.append((f"{gym_id}.png", data, {
            "gymId": gym_id,
            "trainer": name,
            "displayName": display_name,
            "file": f"{gym_id}.png",
            "sourcePath": source_path(name),
            "sourceURL": source_url(name),
            "sha256": hashlib.sha256(data).hexdigest(),
            "bytes": len(data),
            **metadata,
        }))
    DESTINATION.mkdir(parents=True, exist_ok=True)
    for filename, data, _ in pending:
        (DESTINATION / filename).write_bytes(data)
    manifest = {
        "formatVersion": 1,
        "repository": REPOSITORY,
        "revision": REVISION,
        "sourceDirectory": SOURCE_DIRECTORY,
        "game": "Pokemon HeartGold and SoulSilver",
        "artwork": "Unmodified upstream canonical game sprites; transparent cropped canvases retained",
        "animation": "Static sprites only; VS, throw and result motion are authored in the app, not imported ROM animations",
        "files": [entry for _, _, entry in pending],
    }
    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")


def verify():
    manifest = json.loads(MANIFEST.read_text())
    if (manifest["formatVersion"], manifest["repository"], manifest["revision"], manifest["sourceDirectory"]) != (
        1, REPOSITORY, REVISION, SOURCE_DIRECTORY
    ):
        raise ValueError("Unexpected trainer source/revision")
    actual = set()
    total_bytes = 0
    for entry in manifest["files"]:
        gym_id = entry["gymId"]
        if gym_id in actual or gym_id not in TRAINERS:
            raise ValueError(f"Unexpected or duplicate gym: {gym_id}")
        name, display_name, width, height = TRAINERS[gym_id]
        if (entry["trainer"], entry["displayName"], entry["file"], entry["sourcePath"], entry["sourceURL"]) != (
            name, display_name, f"{gym_id}.png", source_path(name), source_url(name)
        ):
            raise ValueError(f"Incorrect trainer mapping: {gym_id}")
        data = (DESTINATION / entry["file"]).read_bytes()
        if entry["sha256"] != hashlib.sha256(data).hexdigest() or entry["bytes"] != len(data):
            raise ValueError(f"Trainer checksum mismatch: {gym_id}")
        metadata = png_metadata(data)
        if any(entry[key] != value for key, value in metadata.items()):
            raise ValueError(f"Incorrect trainer PNG metadata: {gym_id}")
        if (metadata["width"], metadata["height"], metadata["frameCount"]) != (width, height, 1):
            raise ValueError(f"Unexpected trainer canvas/frame count: {gym_id}")
        actual.add(gym_id)
        total_bytes += len(data)
    if actual != set(TRAINERS):
        raise ValueError("Incomplete eight-leader trainer coverage")
    expected_files = {f"{gym_id}.png" for gym_id in TRAINERS} | {MANIFEST.name}
    if {path.name for path in DESTINATION.iterdir()} != expected_files:
        raise ValueError("Unexpected or missing trainer asset")
    print(json.dumps({"revision": REVISION, "trainers": len(actual), "staticPNG": 8,
                      "animatedFiles": 0, "originalBytes": total_bytes}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--download", action="store_true", help="Explicitly import the pinned upstream originals")
    arguments = parser.parse_args()
    if arguments.download:
        download()
    verify()

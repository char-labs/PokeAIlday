"""Build the PokeAIlday disk image with a Finder background inside the signed app."""

import argparse
import os
from pathlib import Path
from stat import UF_HIDDEN
from subprocess import run

from dmgbuild import build_dmg
from ds_store import DSStore
from mac_alias import Alias


def package(app: Path, volume_name: str, output: Path) -> None:
    background = Path(app.name) / "Contents/Resources/InstallBackground.tiff"
    store_path = None

    def prepare_layout(mount_point, _options):
        nonlocal store_path
        store_path = Path(mount_point) / ".DS_Store"
        store_path.touch()
        os.chflags(store_path, UF_HIDDEN)

    def finish_layout(event):
        if event.get("type") != "operation::finished" or event.get("operation") != "dsstore::create":
            return
        image = store_path.parent / background
        # Resolve the background on the mounted image so Finder can find it after remounting.
        with DSStore.open(str(store_path), "r+") as store:
            view = store["."]["icvp"]
            view["backgroundType"] = 2
            view["backgroundImageAlias"] = Alias.for_file(str(image)).to_bytes()
            store["."]["icvp"] = view
            # No pBBk bookmark: Finder on macOS 26.2+ fails to resolve it on other Macs and shows a blank window.
        # Finder metadata must never modify the signed app bundle.
        run(["/usr/bin/codesign", "--verify", "--deep", "--strict", store_path.parent / app.name], check=True)

    build_dmg(str(output), volume_name, settings={
        "files": [str(app)],
        "symlinks": {"Applications": "/Applications"},
        "background": "#f4f1dd",
        # lzfse: about 4 MB smaller than zlib (UDZO). lzma (ULMO) saves 7 MB more, but the app's 7,400 small files made
        # copying it out take 43 s instead of 2 and the first Gatekeeper scan 87 s instead of 5 (2026-12-23).
        "format": "ULFO",
        # Finder includes the title bar in the window rectangle.
        "window_rect": ((120, 140), (640, 424)),
        "icon_size": 112,
        "text_size": 14,
        "icon_locations": {app.name: (154, 222), "Applications": (486, 222)},
        "create_hook": prepare_layout,
    }, callback=finish_layout)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("volume_name")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    package(args.app, args.volume_name, args.output)

#!/usr/bin/env python3
"""Verify signed macOS installer and update inputs in disposable directories."""

import argparse
import contextlib
import hashlib
import json
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as XML
from pathlib import Path

from release_analytics import verify as verify_release_analytics

SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
POKEAILDAY = "{https://pokeailday.app/xml-namespaces/app-update}"
ED25519 = """
import CryptoKit
import Foundation

let args = CommandLine.arguments
guard let key = Data(base64Encoded: args[1]), let sig = Data(base64Encoded: args[2]) else { exit(1) }
let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: key)
let bytes = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
guard verifier.isValidSignature(sig, for: bytes) else { exit(1) }
"""


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*arguments):
    return subprocess.run(arguments, check=True, capture_output=True, text=True)


@contextlib.contextmanager
def mount(image, path):
    path.mkdir()
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", path, image)
    try:
        yield path
    finally:
        run("hdiutil", "detach", path)


def bundle_info(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())


def verify_dmg(image, manifest):
    artifact = manifest["artifact"]
    with image.open("rb") as source:
        sha = hashlib.sha256()
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            sha.update(chunk)
    require(image.stat().st_size == artifact["bytes"], f"{image.name}: feed length mismatch")
    require(sha.hexdigest() == artifact["sha256"], f"{image.name}: feed SHA-256 mismatch")
    run("codesign", "--verify", "--strict", image)
    run("xcrun", "stapler", "validate", image)


def verify_bundle(app, manifest):
    run("codesign", "--verify", "--deep", "--strict", app)
    info = bundle_info(app)
    require(info["CFBundleIdentifier"] == "com.pokeailday.macos", "Unexpected bundle ID")
    require(int(info["CFBundleVersion"]) == manifest["build"], "Bundle build differs from feed")
    require(info["CFBundleShortVersionString"] == manifest["version"], "Bundle version differs from feed")
    require(info["SURequireSignedFeed"] is True and info["SUVerifyUpdateBeforeExtraction"] is True,
            "Sparkle signature policy disabled")
    return info


def verify_appcast(path, manifest, public_key, directory):
    data = path.read_bytes()
    signed_data, separator, trailer = data.rpartition(b"<!-- sparkle-signatures:")
    signature = re.search(rb"edSignature:\s*([A-Za-z0-9+/=]+)", trailer)
    length = re.search(rb"length:\s*(\d+)", trailer)
    require(separator and signature and length and int(length[1]) == len(signed_data), "Malformed appcast signature trailer")
    payload = directory / "signed-appcast.xml"
    payload.write_bytes(signed_data)
    run("swift", "-e", ED25519, public_key, signature[1].decode("ascii"), payload)
    items = [item for item in XML.fromstring(data).findall("./channel/item")
             if item.findtext(SPARKLE + "version") == str(manifest["build"])]
    require(len(items) == 1, "Candidate build must occur once in the appcast")
    item = items[0]
    enclosure = item.find("enclosure")
    artifact = manifest["artifact"]
    require(enclosure is not None and enclosure.get("url") == artifact["url"]
            and enclosure.get("length") == str(artifact["bytes"])
            and enclosure.get(SPARKLE + "edSignature") == artifact["edSignature"]
            and item.findtext(SPARKLE + "shortVersionString") == manifest["version"]
            and item.findtext(POKEAILDAY + "sha256") == artifact["sha256"],
            "Signed appcast metadata differs from latest.json")


def verify_pair(args):
    previous = json.loads(args.previous_manifest.read_text())
    candidate = json.loads(args.candidate_manifest.read_text())
    require(candidate["build"] > previous["build"], "Candidate build must be newer than the published build")
    verify_dmg(args.previous_dmg, previous)
    verify_dmg(args.candidate_dmg, candidate)
    with tempfile.TemporaryDirectory(prefix="pokeailday-release-pair-") as temporary:
        directory = Path(temporary)
        with mount(args.previous_dmg, directory / "previous") as old_volume, mount(
                args.candidate_dmg, directory / "candidate") as new_volume:
            old_app, new_app = (volume / "PokeAIlday.app" for volume in (old_volume, new_volume))
            old_info = verify_bundle(old_app, previous)
            new_info = verify_bundle(new_app, candidate)
            checked = subprocess.run([new_app / "Contents/MacOS/PokeAIlday", "--verify-battle-catalogs"],
                                     check=True, stdout=subprocess.PIPE, text=True, timeout=30)
            require(checked.stdout.strip() == "Battle catalogs verified", "Candidate did not verify its battle catalogs")
            verify_release_analytics(new_app)
            public_key = old_info["SUPublicEDKey"]
            require(new_info["SUPublicEDKey"] == public_key, "Sparkle signing key changed")
            for image, manifest in ((args.previous_dmg, previous), (args.candidate_dmg, candidate)):
                run("swift", "-e", ED25519, public_key, manifest["artifact"]["edSignature"], image)
            verify_appcast(args.candidate_appcast, candidate, public_key, directory)
            displayed = run("codesign", "-d", "-r-", old_app)
            requirement = re.search(r"^designated => (.+)$", displayed.stdout + displayed.stderr, re.MULTILINE)
            require(requirement, "Previous bundle has no designated requirement")
            run("codesign", "--verify", "--test-requirement", "=" + requirement[1], new_app)
            require((new_volume / "Applications").readlink() == Path("/Applications"), "Applications link is missing or wrong")
            if args.styled_dmg:
                require((new_app / "Contents/Resources/InstallBackground.tiff").is_file()
                        and (new_volume / ".DS_Store").is_file(),
                        "Candidate DMG is missing the Finder background or layout")
                require(b"pBBk" not in (new_volume / ".DS_Store").read_bytes(),
                        "Candidate DMG has a pBBk bookmark that hides the background on macOS 26.2+")
                require({item.name for item in new_volume.iterdir()} == {"PokeAIlday.app", "Applications", ".DS_Store"},
                        "Unexpected Finder items in the DMG")
                require((new_app / "Contents/Resources/Notices/LICENSE").is_file(), "Bundled license is missing")
            installed = directory / "Applications/PokeAIlday.app"
            installed.parent.mkdir()
            run("ditto", old_app, installed)
            verify_bundle(installed, previous)
            installed.rename(directory / "previous.app")
            run("ditto", new_app, installed)
            verify_bundle(installed, candidate)
    print(f"PASS: signed {previous['version']} ({previous['build']}) → {candidate['version']} ({candidate['build']}) artifacts and isolated Finder-style replacement")
    print("Complete the native Sparkle and saved-adventure checks in docs/operations/app-updates.md before publishing.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("previous_dmg", "previous_manifest", "candidate_dmg", "candidate_manifest", "candidate_appcast"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--styled-dmg", action="store_true", help="require the custom Finder installer layout")
    try:
        verify_pair(parser.parse_args())
    except (OSError, ValueError, KeyError, XML.ParseError, subprocess.CalledProcessError) as error:
        message = getattr(error, "stderr", None) or str(error)
        print(f"FAIL: {message.strip()}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

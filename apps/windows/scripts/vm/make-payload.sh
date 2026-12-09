#!/bin/sh
# Builds the second ISO for an unattended Windows 11 ARM test VM in UTM: answer file, first-logon setup,
# UTM guest tools and the pet (exe, sprites, soak and functional checks).
# Usage: make-payload.sh <utm-guest-tools.iso> <output folder> [pokeailday.exe]   (run `make windows-build` first;
# pass an x64 build as the third argument for an x64 VM)
set -eu
tools_iso=$1
out=$2
here=$(cd "$(dirname "$0")" && pwd)
windows=$(cd "$here/../.." && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mount=$stage/tools
mkdir -p "$mount" "$stage/payload/pet"
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$tools_iso" >/dev/null
cp "$mount"/utm-guest-tools-*.exe "$stage/payload/utm-guest-tools.exe"
hdiutil detach "$mount" >/dev/null
cp "$here/Autounattend.xml" "$here/setup.ps1" "$stage/payload/"
cp -R "$windows/dist/." "$stage/payload/pet/"
cp "$windows/scripts/functional-check.ps1" "$stage/payload/pet/"
[ $# -ge 3 ] && cp "$3" "$stage/payload/pet/pokeailday.exe"
mkdir -p "$out"
rm -f "$out/payload.iso"
hdiutil makehybrid -iso -joliet -default-volume-name PETSETUP -o "$out/payload.iso" "$stage/payload" >/dev/null
echo "$out/payload.iso"

"""Index the staged Windows artwork and fonts for the single-file download."""
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
dist = root / "dist"
files = set()
for path in dist.rglob("*"):
    if path.suffix not in {
        ".png", ".webp", ".ttf", ".txt", ".json", ".ico", ".bin", ".nsbmd", ".nsbtx", ".dat"
    }:
        continue
    if path.name.startswith(("classic-", ".")) or not path.is_file():
        continue
    files.add(path.relative_to(dist).as_posix())

for required in (
    "Fonts/Galmuri11.ttf",
    "Fonts/Galmuri11-Bold.ttf",
    "Fonts/Galmuri9.ttf",
    "Fonts/Galmuri-LICENSE.txt",
    "PokemonSprites/1.png",
    "PokemonSprites/1.json",
    "StarterBriefcaseArtwork/starter-case-invitation.webp",
    "HGSSNamingArtwork/naming-artwork-manifest.json",
    "HGSSPokemonEntry/HGSSPokemonEntry.json",
    "MenuUIIcons/hgss-menu-pokemon.png",
    "HGSSLoungeArtwork/scenes/lounge-1F.json",
    "app.ico",
):
    if required not in files:
        raise SystemExit(f"Missing Windows resource: {required}")

with (root / "target/bundle.rs").open("w", encoding="utf-8") as out:
    print('static FILES: &[(&str, &[u8])] = &[', file=out)
    for name in sorted(files):
        key = json.dumps(name, ensure_ascii=False)
        print(f'    ({key}, include_bytes!(concat!("../dist/", {key}))),', file=out)
    print('];', file=out)

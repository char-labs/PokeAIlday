#!/usr/bin/env python3
"""Export Lounge source assets. Requires ndspy 4.2.0 and Pillow."""
import argparse
import hashlib
import json
import re
import struct
import subprocess
from functools import lru_cache
from io import BytesIO
from pathlib import Path

from ndspy import color
from ndspy.narc import NARC
from ndspy.texture import NSBTX
from ndspy.soundArchive import SDAT
from PIL import Image

REV = "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd"
ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "private-assets/apps/macos/Projects/App/Resources/HGSSLoungeArtwork"
# map_headers.h: matrix, events and areaDataBank
ROOMS = [
    ("battle-tower", "MAP_BATTLE_TOWER", 232, 240, 56),
    ("pokemon-center", "MAP_FRONTIER_ACCESS_POKECENTER_1F", 73, 480, 26),
    ("poke-mart", "MAP_FRONTIER_ACCESS_POKEMART", 104, 482, 27),
    ("communication", "MAP_FRONTIER_ACCESS_POKECENTER_B1F", 77, 481, 26),
    # Pokéathlon Dome 1F, source of the Frontier lobby's shop booths. Its 2×1 matrix keeps the whole room model in
    # the first block (282); the second (283) carries no model of its own.
    ("pokeathlon-dome", "MAP_POKEATHLON_DOME_INTERIOR_1F", 154, 252, 37),
]
# overlay_01_sprite_data.s -> constants/mmodel.h
ACTORS = {"hero": 69, "heroine": 70, "nurse": 133, "link-reception": 134,
          "mart-clerk": 132, "frontier-male": 108, "frontier-female": 109, "bp-clerk": 110,
          "wifi-reception": 102, "hero-heal": 89, "heroine-heal": 90}
# Follower sprites behind the booth screen: the original's Johto starters and the Kanto starters drawn in their place.
SCREEN_STARTERS = ["chikorita", "cyndaquil", "totodile", "bulbasaur", "charmander", "squirtle"]
# The outdoor Battle Frontier; its matrix, events and area come from the map header.
PLAZA_HEADER = "MAP_BATTLE_FRONTIER"
LAND_MAGIC = 0x1234


def export_sound(source, write):
    """Preserve original sequences, banks, and wave archives by SDAT file ID."""
    path = "data/sound/gs_sound_data.sdat"
    data = (source / path).read_bytes()
    sdat = SDAT(data)
    fat, = struct.unpack_from("<I", data, 0x20)
    assert data[fat:fat + 4] == b"FAT "

    def save_file(resource, signature):
        file_id = resource.dataMergeOptimizationID
        offset, size = struct.unpack_from("<II", data, fat + 12 + 16 * file_id)
        blob = data[offset:offset + size]
        assert blob[:4] == signature.encode()
        name = f"sound/{file_id}.{signature.lower()}"
        write(name, blob, f"files/{path}#file{file_id}")
        return name

    sounds = {}
    names = set("SEQ_GS_BATTLETOWER2 SEQ_GS_POKESEN SEQ_GS_FS SEQ_ME_ASA SEQ_SE_DP_BOWA SEQ_SE_DP_SELECT SEQ_SE_DP_REGI SEQ_SE_DP_PC_ON SEQ_SE_DP_PC_LOGIN SEQ_SE_DP_PC_LOGOFF SEQ_SE_DP_KAIDAN2".split())
    for idx, (name, seq) in enumerate(sdat.sequences):
        if name not in names:
            continue
        bank = sdat.banks[seq.bankID][1]
        waves = [save_file(sdat.waveArchives[i][1], "SWAR") if i is not None else None
                 for i in bank.waveArchiveIDs]
        sounds[name] = dict(id=idx, sequence=save_file(seq, "SSEQ"), bankID=seq.bankID,
                            bank=save_file(bank, "SBNK"), waveArchiveIDs=bank.waveArchiveIDs,
                            waveArchives=waves, volume=seq.volume, player=seq.playerID)
    assert sounds.keys() == names
    return sounds


def frontier_stock(checkout):
    script = "files/fielddata/script/scr_seq/scr_seq_0076_D32.s"
    source = (checkout / script).read_text()
    items = {int(value): name for name, value in re.findall(
        r"^#define (ITEM_\w+)\s+(\d+)\s*$", (checkout / "include/constants/items.h").read_text(), re.M)}
    # Both counters converge on _0A24. GiveItem always grants one item.
    pattern = (r"SetVar VAR_SPECIAL_x8004, (\d+)\s+SetVar VAR_SPECIAL_x8005, (\d+)"
               r"\s+SetVar VAR_SPECIAL_x8006, (\d+)(?:\s+SetVar VAR_SPECIAL_x8001, (\d+))?")
    entries = []
    for item, space_check, price, move in re.findall(pattern, source):
        entry = dict(itemID=int(item), item=items[int(item)], bp=int(price),
                     spaceCheckQuantity=int(space_check), grantedQuantity=1)
        if move:
            entry["moveID"] = int(move)
        entries.append(entry)
    assert "GiveItem VAR_SPECIAL_x8004, 1," in source and len(entries) == 42
    return dict(source=script, originalGameReferenceOnly=True, offers=entries)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--output", type=Path, default=DEST)
    args = parser.parse_args()
    git = ["git", "-C", str(args.checkout)]
    if subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip() != REV:
        parser.error(f"expected pret/pokeheartgold at {REV}")
    subprocess.run([*git, "diff", "--quiet", "HEAD", "--", "files", "include/constants/items.h", "asm/overlay_01_021EABA8.s",
                    "asm/overlay_02_02248728.s", "src/data/map_headers.h", "asm/overlay_01_sprite_data.s",
                    "include/constants/mmodel.h"], check=True)
    source = args.checkout / "files"
    manifest = {"revision": REV, "rooms": {}, "actors": {}, "props": {}, "files": {}}

    @lru_cache(maxsize=None)
    def archive(path):
        return NARC((source / path).read_bytes()).files

    def write(name, data, origin):
        dest = args.output / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        manifest["files"][name] = {"source": origin, "sha256": hashlib.sha256(data).hexdigest()}

    def member(path, index, dest):
        write(dest, archive(path)[index], f"files/{path}#{index}")
        return dest

    def member_file(path, dest):
        write(dest, (source / path).read_bytes(), f"files/{path}")
        return dest

    def asm_bytes(path, start, end):
        block = (args.checkout / path).read_text().split("\n" + start + ":", 1)[1].split(end, 1)[0]
        data = bytearray()
        for line in block.splitlines():
            if line.strip().startswith(".byte "):
                data.extend(int(value, 16) for value in re.findall(r"0x[0-9A-Fa-f]{2}", line.split(";")[0]))
        return bytes(data)

    camera_path = "asm/overlay_01_021EABA8.s"
    cameras = asm_bytes(camera_path, "ov01_02206478", ".bss")
    assert len(cameras) == 17 * 36
    headers = (args.checkout / "src/data/map_headers.h").read_text()

    def map_header(header):
        return headers.split(f"[{header}] = {{", 1)[1].split("},", 1)[0]

    def map_info(header):
        """Camera preset and music of a map header; writes render/camera-<type>.bin."""
        text = map_header(header)
        camera = int(re.search(r"\.cameraType = (\d+)", text)[1])
        info = dict(cameraType=camera, dayMusic=re.search(r"\.dayMusicId = (\w+)", text)[1],
                    nightMusic=re.search(r"\.nightMusicId = (\w+)", text)[1], cameraPreset=f"render/camera-{camera}.bin")
        write(info["cameraPreset"], cameras[36*camera:36*(camera+1)], f"{camera_path}:ov01_02206478[{camera}]")
        return info

    def export_land(base, land_id):
        """Write a land block's terrain, placements, model and heights; returns (land, terrain offset)."""
        land = archive("a/0/6/5")[land_id]
        terrain, placement, model, heights, magic, extra = struct.unpack_from("<4I2H", land)
        # Outdoor blocks carry an extra section (ambient sound tiles) between the header and the terrain.
        start = 20 + extra
        assert magic == LAND_MAGIC and len(land) == start + terrain + placement + model + heights
        assert terrain == 2048 and placement % 48 == 0
        assert land[start + terrain + placement:][:4] == b"BMD0"
        offset = start
        for filename, size in [("terrain.bin", terrain), ("placements.bin", placement),
                               ("room.nsbmd", model), ("heights.bin", heights)]:
            write(f"{base}/{filename}", land[offset:offset + size], f"files/a/0/6/5#{land_id}@{offset}+{size}")
            offset += size
        return land, start

    spots = asm_bytes("asm/overlay_02_02248728.s", "ov02_02253D90", "ov02_02253DD8:")
    assert len(spots) == 6 * 12
    manifest["healing"] = dict(anchorProp=36, machineProp=37, ballProp=107,
        offsetsFx32=list(struct.iter_unpack("<3i", spots)), soundPerBall="SEQ_SE_DP_BOWA",
        jingle="SEQ_ME_ASA", countSource="PartyCountNotEgg",
        source="asm/overlay_02_02248728.s:PokecenterAnimRun")
    for room, header, matrix_id, event_id, area_id in ROOMS:
        base = f"rooms/{room}"
        matrix = next((source / "fielddata/mapmatrix/map_matrix").glob(f"*_{matrix_id:04}_*.bin"))
        matrix_data = matrix.read_bytes()
        assert matrix_data[:4] in (bytes([1, 1, 0, 0]), bytes([2, 1, 0, 0]))
        land_id, = struct.unpack_from("<H", matrix_data, 5 + matrix_data[4])
        land, start = export_land(base, land_id)
        assert start == 20
        terrain, placement = struct.unpack_from("<2I", land)
        prop_ids = sorted({struct.unpack_from("<I", land, 20 + terrain + offset)[0]
                           for offset in range(0, placement, 48)})
        prop_bank, tex, _, outdoor, light_kind = struct.unpack("<3H2B", archive("a/0/4/2")[area_id])
        assert outdoor == 0 and light_kind == 0
        events = next((source / "fielddata/eventdata/zone_event").glob(f"{event_id:03}_*.json"))
        write(f"{base}/events.json", events.read_bytes(), str(events.relative_to(args.checkout)))
        manifest["rooms"][room] = dict(map=header, matrix=matrix_id, land=land_id, area=area_id,
            events=event_id, props=prop_ids, roomTexture=member("a/0/4/4", tex, f"textures/room-{tex}.nsbtx"),
            propTexture=member("a/0/7/0", prop_bank, f"textures/props-{prop_bank}.nsbtx"))
        room_data = manifest["rooms"][room]
        room_data.update(map_info(header))
        room_data["lighting"] = "render/area01light.txt"
        room_data["propMaterialShapes"] = "render/bm_room_matshp.dat"
        # field_control.c checks the tile ahead for TILE_BEHAVIOR_PC (131) facing north.
        tiles = struct.unpack_from("<1024H", land, 20)
        room_data["pcTilesXZ"] = [[i % 32, i // 32] for i, tile in enumerate(tiles)
                                if tile & 0xff == 131]
        # PokecenterAnimRun spawns 0x6b at runtime, relative to prop 0x24.
        dynamic = [107] if room == "pokemon-center" else []
        room_data["dynamicProps"] = dynamic
        for idx in prop_ids + dynamic:
            if str(idx) in manifest["props"]:
                continue
            data = archive("a/1/4/8")[idx]
            name = data[0x38:0x48].rstrip(b"\0").decode("ascii")
            assert data.startswith(b"BMD0") and name.isidentifier()
            animations = []
            info = archive("a/1/0/8")[idx]
            if info[0]:
                for anim in struct.unpack_from("<4I", info, 8):
                    if anim != 0xffffffff:
                        animations.append(member("a/1/0/6", anim, f"animations/{anim}.bin"))
            manifest["props"][str(idx)] = dict(model=member("a/1/4/8", idx, f"props/{idx}-{name}.nsbmd"),
                                                animations=animations)

    for origin in ("data/area01light.txt", "fielddata/build_model/bm_room_matshp.dat"):
        write(f"render/{Path(origin).name}", (source / origin).read_bytes(), f"files/{origin}")
    # The exit arrow on a doormat: field effect resource 0x55 (ov01_02200858, loaded from a/1/0/3), the h_exit
    # model with its texture inside; ov01_02209354 nudges it along the exit direction on alternate 16-frame phases.
    manifest["exitArrow"] = dict(model=member("a/1/0/3", 0x55, "effects/85-h_exit.nsbmd"),
                                 source="asm/overlay_01_02200858.s:ov01_02200A08")
    # Field object shadows: renderer 0 (ov01_021FD41C) loads a/1/0/3 0x1F kage; every Lounge sprite's graphics
    # info picks shadow type 1 (ov01_02206D00), drawn by ov01_021FD7D4 with the time-of-day alpha and scale.
    manifest["shadow"] = dict(model=member("a/1/0/3", 0x1F, "effects/31-kage.nsbmd"),
                              source="asm/overlay_01_021FD41C.s:ov01_021FD7D4")
    manifest["sound"] = export_sound(source, write)
    manifest["bpCounters"] = frontier_stock(args.checkout)
    # Both exchange NPCs are in the center cell of the outdoor Frontier matrix.
    matrix = next((source / "fielddata/mapmatrix/map_matrix").glob("*_0230_*.bin")).read_bytes()
    assert matrix[:4] == bytes([3, 3, 0, 0])
    cells = struct.unpack_from("<9H", matrix, 5 + matrix[4])
    events = json.loads((source / "fielddata/eventdata/zone_event/243_D32.json").read_bytes())
    clerks = [obj for obj in events["objects"] if obj["scriptId"] in
              ("_EV_scr_seq_D32_022 + 1", "_EV_scr_seq_D32_024 + 1")]
    assert len(clerks) == 2 and all(obj["spriteId"] == "SPRITE_BFSW2" and
                                    obj["x"] // 32 == obj["z"] // 32 == 1 for obj in clerks)
    ref = "reference/bp-counter"
    land_id = cells[4]
    model_list, tex_id, _, outdoor, _ = struct.unpack("<3H2B", archive("a/0/4/2")[92])
    assert outdoor == 1
    block = archive("a/0/6/5")[land_id]
    _, prop_bytes, model_bytes, _ = struct.unpack_from("<4I", block)
    model_start = block.index(b"BMD0")
    placements = block[model_start - prop_bytes:model_start]
    prop_ids = sorted({struct.unpack_from("<I", placements, i)[0] for i in range(0, prop_bytes, 48)})
    write(f"{ref}/room.nsbmd", block[model_start:model_start + model_bytes],
          f"files/a/0/6/5#{land_id}@{model_start}+{model_bytes}")
    write(f"{ref}/placements.bin", placements, f"files/a/0/6/5#{land_id}@{model_start-prop_bytes}+{prop_bytes}")
    manifest["bpCounters"]["fieldReference"] = dict(matrix=230, land=land_id, events=243, clerks=clerks,
        roomTexture=member("a/0/4/4", tex_id, f"{ref}/terrain.nsbtx"),
        propTexture=member("a/0/7/0", model_list, f"{ref}/props.nsbtx"),
        models=[member("a/0/4/0", idx, f"{ref}/{idx}.nsbmd") for idx in prop_ids])

    # The whole outdoor Frontier: 3×3 blocks, row-major; block (bx, bz) covers tiles x 32bx…, z 32bz….
    text = map_header(PLAZA_HEADER)
    plaza_ids = (int(re.search(r"\.matrixId = NARC_map_matrix_map_matrix_(\d+)_", text)[1]),
                 int(re.search(r"\.eventsBank = NARC_zone_event_(\d+)_", text)[1]),
                 int(re.search(r"\.areaDataBank = (\d+)", text)[1]))
    assert plaza_ids == (230, 243, 92), "the BP counter reference above reads the same map"
    plaza = "plaza"
    events_file = source / "fielddata/eventdata/zone_event/243_D32.json"
    write(f"{plaza}/events.json", events_file.read_bytes(), str(events_file.relative_to(args.checkout)))
    blocks, plaza_props = [], {}
    for n, land_id in enumerate(cells):
        path = f"{plaza}/blocks/{n % 3}-{n // 3}"
        land, start = export_land(path, land_id)
        terrain, placement = struct.unpack_from("<2I", land)
        ids = sorted({struct.unpack_from("<I", land, start + terrain + offset)[0] for offset in range(0, placement, 48)})
        blocks.append(dict(x=n % 3, z=n // 3, land=land_id, path=path, props=ids))
        for idx in ids:
            if str(idx) not in plaza_props:
                data = archive("a/0/4/0")[idx]
                name = data[0x38:0x48].rstrip(b"\0").decode("ascii")
                assert data.startswith(b"BMD0") and name.isidentifier()
                plaza_props[str(idx)] = member("a/0/4/0", idx, f"{plaza}/props/{idx}-{name}.nsbmd")
    _, _, _, _, light_kind = struct.unpack("<3H2B", archive("a/0/4/2")[92])
    manifest["plaza"] = dict(map=PLAZA_HEADER, matrix=230, area=92, events=243, eventsFile=f"{plaza}/events.json",
        lightKind=light_kind, blocks=blocks, props=plaza_props,
        roomTexture=member("a/0/4/4", tex_id, f"textures/room-{tex_id}.nsbtx"),
        propTexture=member("a/0/7/0", model_list, f"textures/props-{model_list}.nsbtx"),
        **map_info(PLAZA_HEADER), lighting="render/area01light.txt")

    # Object sprites resolve like ACTORS: overlay_01_sprite_data.s SPRITE_* -> MMODEL_* -> constants/mmodel.h.
    sprite_table = (args.checkout / "asm/overlay_01_sprite_data.s").read_text()
    mmodels = (args.checkout / "include/constants/mmodel.h").read_text()

    def mmodel(sprite):
        name, = re.findall(rf"\.short {sprite}, (MMODEL_\w+),", sprite_table)
        return name, int(re.search(rf"^#define {name}\s+(\d+)\s*$", mmodels, re.M)[1])

    assert mmodel("SPRITE_BFSW2")[1] == ACTORS["bp-clerk"]
    # The booth screen's starters are walking-Pokémon (follower) frames; the converter swaps the Johto three for the
    # Kanto three (docs/specs/2026-11-30-lounge-frontier-mart-additions.md), so both sets ship as their textures.
    followers = {}
    for mon in SCREEN_STARTERS:
        name = f"MMODEL_FOLLOWER_MON_{mon.upper()}"
        idx = int(re.search(rf"^#define {name}\s+(\d+)\s*$", mmodels, re.M)[1])
        followers[mon] = member_file(f"data/mmodel/mmodel/mmodel_{idx:08}.NSBTX", f"screen/{idx}-{mon}.nsbtx")
    manifest["boothScreen"] = dict(followers=followers, source="include/constants/mmodel.h")
    actors, roles, sprites = dict(ACTORS), {idx: role for role, idx in ACTORS.items()}, {}
    for sprite in sorted({obj["spriteId"] for obj in events["objects"]}):
        name, idx = mmodel(sprite)
        sprites[sprite] = roles.setdefault(idx, name.removeprefix("MMODEL_").lower().replace("_", "-"))
        actors[sprites[sprite]] = idx
    manifest["plaza"]["sprites"] = sprites
    color.prepareLUTs()
    for role, idx in actors.items():
        path = Path(f"data/mmodel/mmodel/mmodel_{idx:08}.NSBTX")
        textures = NSBTX((source / path).read_bytes())
        assert len(textures.palettes) == 1
        frames = sorted(textures.textures, key=lambda item: int(item[0].split(".")[-1]))
        # ndspy 4.2 reads ColorTuples but its indexed texture renderer takes RGB555 words.
        palette = textures.palettes[0][1]
        palette.colors = [color.pack(*entry) for entry in palette.colors]
        images = [texture.renderAsImage(palette) for _, texture in frames]
        width, height = images[0].size
        assert all(im.size == (width, height) for im in images)
        sheet = Image.new("RGBA", (width * 4, height * ((len(images) + 3) // 4)))
        for n, im in enumerate(images):
            sheet.paste(im, (width * (n % 4), height * (n // 4)))
        png = BytesIO()
        sheet.save(png, format="PNG")
        dest = f"actors/{role}.png"
        write(dest, png.getvalue(), f"files/{path}")
        manifest["actors"][role] = dict(sheet=dest, member=idx, frameSize=[width, height],
                                        columns=4, frames=[name for name, _ in frames])
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()

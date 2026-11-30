#!/usr/bin/env python3
"""Convert the exported Lounge NSBMD/NSBTX rooms into flat meshes and PNG textures the app can draw.

Reads `HGSSLoungeArtwork/` written by export-hgss-lounge-artwork.py and writes `scenes/lounge-<room>.json`,
`scenes/lounge-*.png` textures and the actor sheets next to it. Requires ndspy 4.2.0 and Pillow.

Geometry follows the NITRO model format: MDL0 render commands (SBC) drive the matrix stack, each shape is a
GX display list, and map props are drawn at the land block origin plus their translation, without rotation
(src/field/map_prop_manager.c ov01_021F3A3C). Lighting is baked per vertex with the area light template.
"""
import argparse
import hashlib
import json
import math
import struct
from pathlib import Path

from ndspy import color
from ndspy.texture import NSBTX
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "private-assets/apps/macos/Projects/App/Resources/HGSSLoungeArtwork"
FX = 4096.0
# The land model is drawn at the centre of its 32×32-tile block (16 units per tile).
BLOCK_HALF = 256.0


def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def identity():
    return [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]


def transform(m, v):
    # Row vectors, as the NITRO matrix stack stores them.
    x, y, z = v
    return (x * m[0][0] + y * m[1][0] + z * m[2][0] + m[3][0],
            x * m[0][1] + y * m[1][1] + z * m[2][1] + m[3][1],
            x * m[0][2] + y * m[1][2] + z * m[2][2] + m[3][2])


def rotate(m, v):
    x, y, z = v
    return (x * m[0][0] + y * m[1][0] + z * m[2][0],
            x * m[0][1] + y * m[1][1] + z * m[2][1],
            x * m[0][2] + y * m[1][2] + z * m[2][2])


def s(value, bits):
    value &= (1 << bits) - 1
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def read_dict(data, base):
    """NITRO resource dictionary: returns [(name, entry bytes offset)]."""
    count = data[base + 1]
    entry_off = base + struct.unpack_from("<H", data, base + 6)[0]
    entry_size, names_off = struct.unpack_from("<HH", data, entry_off)
    names = entry_off + names_off
    return [(data[names + 16 * i:names + 16 * i + 16].rstrip(b"\0").decode("ascii"), entry_off + 4 + entry_size * i)
            for i in range(count)]


def rgb555(value):
    return [(value & 31) / 31, ((value >> 5) & 31) / 31, ((value >> 10) & 31) / 31]


class Light:
    """area01light.txt row: on, colour, direction; then material diffuse, ambient, specular, emission."""

    def __init__(self, text):
        block = [line for line in text.split("\n\n")[0].splitlines() if line.strip()]
        rows = [[int(v) for v in line.rstrip(",").split(",")] for line in block[1:]]
        self.lights = [(r[1:4], [v / FX for v in r[4:7]]) for r in rows[:4] if r[0]]
        self.diffuse, self.ambient, _specular, self.emission = rows[4:8]


class Model:
    def __init__(self, data):
        assert data[:4] == b"BMD0"
        mdl0 = struct.unpack_from("<I", data, 0x10)[0]
        assert data[mdl0:mdl0 + 4] == b"MDL0"
        ((_, entry),) = read_dict(data, mdl0 + 8)[:1]
        base = mdl0 + struct.unpack_from("<I", data, entry)[0]
        self.data, self.base = data, base
        _size, sbc, mats, shapes, _inv = struct.unpack_from("<5I", data, base)
        self.sbc = base + sbc
        self.up, self.down = [v / FX for v in struct.unpack_from("<2i", data, base + 0x1C)]
        self.nodes = [self._node(off) for _, off in read_dict(data, base + 0x40)]
        self.materials = self._materials(base + mats)
        self.shapes = []
        for _, entry in read_dict(data, base + shapes):
            piece = base + shapes + struct.unpack_from("<I", data, entry)[0]
            dl_off, dl_size = struct.unpack_from("<II", data, piece + 8)
            self.shapes.append(data[piece + dl_off:piece + dl_off + dl_size])

    def _node(self, entry):
        off = self.base + 0x40 + struct.unpack_from("<I", self.data, entry)[0]
        flags, m0 = struct.unpack_from("<Hh", self.data, off)
        off += 4
        m = identity()
        if not flags & 1:
            m[3][:3] = [v / FX for v in struct.unpack_from("<3i", self.data, off)]
            off += 12
        if not flags & 2:
            if flags & 8:
                a, b = [v / FX for v in struct.unpack_from("<2h", self.data, off)]
                off += 4
                # NNS pivot matrix: ±1 at the pivot, A B / C D in the remaining cells (row-major).
                pivot, neg = (flags >> 4) & 15, (flags >> 8) & 15
                rot = [[0.0] * 3 for _ in range(3)]
                row, col = pivot // 3, pivot % 3
                rot[row][col] = -1.0 if neg & 1 else 1.0
                cells = [(r, c) for r in range(3) for c in range(3) if r != row and c != col]
                for (r, c), v in zip(cells, (a, b, -b if neg & 2 else b, -a if neg & 4 else a)):
                    rot[r][c] = v
            else:
                rest = [v / FX for v in struct.unpack_from("<8h", self.data, off)]
                off += 16
                vals = [m0 / FX] + rest
                rot = [vals[0:3], vals[3:6], vals[6:9]]
            s3 = identity()
            for i in range(3):
                for j in range(3):
                    s3[i][j] = rot[i][j]
            m = mat_mul(s3, m)
        if not flags & 4:
            sx, sy, sz = [v / FX for v in struct.unpack_from("<3i", self.data, off)]
            sc = identity()
            sc[0][0], sc[1][1], sc[2][2] = sx, sy, sz
            m = mat_mul(sc, m)
        return m

    def _materials(self, base):
        tex_pair, pal_pair = struct.unpack_from("<HH", self.data, base)
        mats = []
        for _, entry in read_dict(self.data, base + 4):
            off = base + struct.unpack_from("<I", self.data, entry)[0]
            dif_amb, spe_emi, poly, _mask, teximage = struct.unpack_from("<5I", self.data, off + 4)
            width, height = struct.unpack_from("<HH", self.data, off + 0x1C)
            mats.append(dict(difAmb=dif_amb, speEmi=spe_emi, poly=poly, teximage=teximage,
                             width=width, height=height, texture=None, palette=None))
        for key, pairing in (("texture", tex_pair), ("palette", pal_pair)):
            for name, entry in read_dict(self.data, base + pairing):
                list_off, count = struct.unpack_from("<HB", self.data, entry)
                for i in range(count):
                    mats[self.data[base + list_off + i]][key] = name
        return mats

    def draw(self, emit):
        """Run the render commands; emit(material, shape, matrix_stack, current)."""
        d, pc = self.data, self.sbc
        stack = [identity() for _ in range(32)]
        cur, material = identity(), None
        lengths = {0: 0, 1: 0, 2: 2, 3: 1, 4: 1, 5: 1, 7: 1, 8: 1, 0xB: 0, 0xC: 2, 0xD: 2}
        while True:
            op = d[pc]
            cmd = op & 0x1F
            pc += 1
            if cmd == 1:
                return
            if cmd == 3:
                cur = [row[:] for row in stack[d[pc]]]
            elif cmd == 4:
                material = d[pc]
            elif cmd == 5:
                emit(material, d[pc], stack, cur)
            elif cmd == 6:
                obj, _parent, _ = d[pc:pc + 3]
                n = 3
                store = load = None
                if op & 0x20:
                    store = d[pc + n]; n += 1
                if op & 0x40:
                    load = d[pc + n]; n += 1
                if load is not None:
                    cur = [row[:] for row in stack[load]]
                cur = mat_mul(self.nodes[obj], cur)
                if store is not None:
                    stack[store] = [row[:] for row in cur]
                pc += n
                continue
            elif cmd == 9:
                store, count = d[pc], d[pc + 1]
                pc += 2 + 3 * count
                continue
            elif cmd == 0xB:
                k = self.up if op == 0x0B else self.down
                sc = identity()
                sc[0][0] = sc[1][1] = sc[2][2] = k
                cur = mat_mul(sc, cur)
            elif cmd not in lengths:
                raise ValueError(f"render command {op:#x}")
            pc += lengths.get(cmd, 0)


GX_PARAMS = {0x00: 0, 0x10: 1, 0x11: 0, 0x12: 1, 0x13: 1, 0x14: 1, 0x15: 0, 0x16: 16, 0x17: 12, 0x18: 16,
             0x19: 12, 0x1A: 9, 0x1B: 3, 0x1C: 3, 0x20: 1, 0x21: 1, 0x22: 1, 0x23: 2, 0x24: 1, 0x25: 1, 0x26: 1,
             0x27: 1, 0x28: 1, 0x29: 1, 0x2A: 1, 0x2B: 1, 0x30: 1, 0x31: 1, 0x32: 1, 0x33: 1, 0x34: 32,
             0x40: 1, 0x41: 0, 0x50: 1, 0x60: 1, 0x70: 3, 0x71: 2, 0x72: 1}


def run_display_list(dl, stack, cur, vertex_color, out):
    """Decode one GX display list into triangles of (position, texcoord, colour, normal)."""
    words = struct.unpack(f"<{len(dl) // 4}I", dl[:len(dl) // 4 * 4])
    i = 0
    pos = [0, 0, 0]
    tex = (0, 0)
    col = vertex_color
    normal = None
    prim, verts = 0, []
    m = cur

    def flush_vertex():
        verts.append((transform(m, [v / FX for v in pos]), tex, col, rotate(m, normal) if normal else None))
        n = len(verts)
        if prim == 0 and n == 3:
            out.append(verts[:]); verts.clear()
        elif prim == 1 and n == 4:
            out.append([verts[0], verts[1], verts[2]]); out.append([verts[0], verts[2], verts[3]]); verts.clear()
        elif prim == 2 and n >= 3:
            a, b, c = verts[-3:]
            out.append([a, b, c] if n % 2 else [b, a, c])
        elif prim == 3 and n >= 4 and n % 2 == 0:
            a, b, c, d_ = verts[-4:]
            out.append([a, b, d_]); out.append([a, d_, c])

    while i < len(words):
        ops = [(words[i] >> (8 * k)) & 0xFF for k in range(4)]
        i += 1
        for op in ops:
            if op == 0 and not GX_PARAMS[0]:
                continue
            count = GX_PARAMS.get(op)
            if count is None:
                raise ValueError(f"GX command {op:#x}")
            p = words[i:i + count]
            i += count
            if op == 0x14:
                m = [row[:] for row in stack[p[0] & 31]]
            elif op == 0x20:
                col = rgb555(p[0])
            elif op == 0x21:
                normal = tuple(s(p[0] >> (10 * k), 10) / 512 for k in range(3))
            elif op == 0x22:
                tex = (s(p[0], 16) / 16, s(p[0] >> 16, 16) / 16)
            elif op == 0x23:
                pos = [s(p[0], 16), s(p[0] >> 16, 16), s(p[1], 16)]; flush_vertex()
            elif op == 0x24:
                pos = [s(p[0] >> (10 * k), 10) << 6 for k in range(3)]; flush_vertex()
            elif op == 0x25:
                pos = [s(p[0], 16), s(p[0] >> 16, 16), pos[2]]; flush_vertex()
            elif op == 0x26:
                pos = [s(p[0], 16), pos[1], s(p[0] >> 16, 16)]; flush_vertex()
            elif op == 0x27:
                pos = [pos[0], s(p[0], 16), s(p[0] >> 16, 16)]; flush_vertex()
            elif op == 0x28:
                pos = [pos[k] + s(p[0] >> (10 * k), 10) for k in range(3)]; flush_vertex()
            elif op == 0x40:
                prim, verts = p[0] & 3, []


def lit_color(material, normal, light):
    """DS per-vertex lighting with the area light colours applied to the material colours."""
    dif = [c / 31 for c in light.diffuse]
    amb = [c / 31 for c in light.ambient]
    emi = [c / 31 for c in light.emission]
    rgb = emi[:]
    for k, (lcolor, direction) in enumerate(light.lights):
        if not material["poly"] & (1 << k):
            continue
        lc = [c / 31 for c in lcolor]
        n = normal or (0.0, 1.0, 0.0)
        length = math.sqrt(sum(v * v for v in n)) or 1
        dot = max(0.0, -sum(n[a] / length * direction[a] for a in range(3)))
        for a in range(3):
            rgb[a] += dif[a] * lc[a] * dot + amb[a] * lc[a]
    return [min(1.0, v) for v in rgb]


def convert_model(path, offset, scale, light, textures, texture_dir, texture_files):
    """[(material key, [triangle of (position, uv, colour)])] in room units, the props already placed."""
    model = Model(path.read_bytes())
    tris_by_material = {}

    def emit(mat_index, shape_index, stack, cur):
        material = model.materials[mat_index]
        lit = material["poly"] & 15
        base = rgb555(material["difAmb"]) if material["difAmb"] & 0x8000 else [1.0, 1.0, 1.0]
        out = []
        run_display_list(model.shapes[shape_index], stack, cur, base, out)
        tris_by_material.setdefault(mat_index, []).extend(
            [[(p, t, lit_color(material, n, light) if lit else c) for p, t, c, n in tri] for tri in out])

    model.draw(emit)
    groups = []
    for mat_index, tris in tris_by_material.items():
        key = material_key(path, model.materials[mat_index], textures, texture_dir, texture_files)
        info = materials_info[key]
        size = (info["width"] or 1, info["height"] or 1)
        groups.append((key, [[(tuple(p[a] * scale[a] + offset[a] for a in range(3)), (t[0] / size[0], t[1] / size[1]), c)
                               for p, t, c in tri] for tri in tris]))
    return groups


materials_info = {}


def material_key(path, material, textures, texture_dir, texture_files):
    teximage, poly = material["teximage"], material["poly"]
    name = None
    width = height = 0
    if material["texture"]:
        tex = textures["textures"][material["texture"]]
        pal = textures["palettes"].get(material["palette"]) if material["palette"] else None
        image = tex.renderAsImage(pal)
        digest = hashlib.sha256(image.tobytes()).hexdigest()[:12]
        name = f"lounge-{material['texture']}-{digest}.png"
        if name not in texture_files:
            image.save(texture_dir / name)
            texture_files.add(name)
        width, height = image.size
    key = f"{name}|{teximage & 0xF0000:x}|{(poly >> 16) & 31}|{(poly >> 6) & 3}"
    materials_info.setdefault(key, dict(texture=name, width=width, height=height,
        repeatS=bool(teximage & (1 << 16)), repeatT=bool(teximage & (1 << 17)),
        mirrorS=bool(teximage & (1 << 18)), mirrorT=bool(teximage & (1 << 19)),
        alpha=(poly >> 16) & 31, showsBack=bool(poly & (1 << 6)), showsFront=bool(poly & (1 << 7))))
    return key


def load_textures(path):
    color.prepareLUTs()
    btx = NSBTX(path.read_bytes())
    palettes = {}
    packed = [[color.pack(*entry) for entry in palette.colors] for _, palette in btx.palettes]
    for i, (name, palette) in enumerate(btx.palettes):
        # The GPU reads past a short palette into the next one, as palette RAM is contiguous.
        palette.colors = [c for following in packed[i:] for c in following][:256]
        palette.colors += [0] * (256 - len(palette.colors))
        palettes[name] = palette
    return dict(textures={name: tex for name, tex in btx.textures}, palettes=palettes)




# App-designed Lounge (docs/plans/2026-11-30-hgss-facility-field.md). Each room keeps its original tiles and is
# placed at a global tile offset; openings join two rooms through their touching walls.
# room: (global x, global z, kept columns, flood-fill seed)
ROOMS = {
    "battle-tower": (0, 2, 31, (15, 14)),
    "pokemon-center": (31, 0, 17, (8, 18)),
    "poke-mart": (48, 4, 14, (6, 9)),
    "communication": (0, 0, 17, (8, 7)),
}
FLOORS = {"1F": ["battle-tower", "pokemon-center", "poke-mart"], "B1F": ["communication"]}
# (room, wall column, first row, last row, floor column copied into the gap)
# The centre's west opening sits below its slope decoration (pc_slopea, rows 12–14).
OPENINGS = [("battle-tower", 30, 13, 15, 29), ("pokemon-center", 0, 15, 17, 1),
            ("pokemon-center", 16, 12, 13, 15), ("poke-mart", 0, 8, 9, 1)]
# Closed floor tiles: where the original staff stood behind the Tower counters (no staff there in the Lounge).
STAFF_TILES = {"battle-tower": {(11, 5), (15, 5), (19, 5)}}
# Props left out (room tiles): the lobby chair where the right booth stands.
DROPPED_PROPS = {"battle-tower": {(22, 11)}}
# Collision tiles opened again (room tiles): what the dropped chair blocked north of and behind the right booth.
# The floor rows 16–17 in front of the flattened south corners open too: they show now.
OPENED_TILES = {"battle-tower": {(22, 9), (22, 10), (22, 11)}
                | {(x, z) for x in [*range(1, 9), *range(22, 30)] for z in (16, 17)}}
# Flattened corners (first and last room column, room row): in those columns south of the row the room's black block
# loses its walls and its black top drops to the floor. The Tower lobby's south blocks stand 62 units high; from this
# camera their tops hid the floor rows in front of them. Flat, they still hide the elevator shafts below the floor.
FLATTENED = {"battle-tower": [(0, 8, 18), (22, 30, 18)]}
# Pokéathlon Dome 1F shop booths (D49R0101) set into the Frontier lobby on both sides of its emblem
# (docs/specs/2026-11-30-lounge-pokeathlon-booths.md): dome top-left tile -> 1F top-left tile, 6×3 tiles each
# (inside, clerk row, counter); the dome's back wall row stays out. The lobby floor stays under them; every booth
# tile is closed.
BOOTHS = [((8, 7), (8, 14)), ((33, 7), (17, 14))]
BOOTH_SIZE = (6, 3)
# Above the booth counter's top only the screen (p_room_movei*) stays, lowered to stand on it: hung at its dome
# height it hid three lobby rows behind the booth. The lobby tiles right behind the booth that it still covers close.
COUNTER_TOP = 14
# The screen's sprite layer (p_room_movei2, 64×64) holds follower frames drawn mirrored, faded and on a shadow:
# (Johto starter on it, Kanto starter drawn in its place, frame, frame origin in the texture, rows lower). Charmander
# is one row taller than Cyndaquil and sits one row lower to stay inside its quad's band.
SCREEN_SWAPS = [("cyndaquil", "charmander", "tsure_poke.14", (12, -15), 1),
                ("totodile", "squirtle", "tsure_poke.14", (26, 7), 0),
                ("chikorita", "bulbasaur", "tsure_poke.13", (-6, 30), 0)]
SCREEN_SHADOW = (165, 148, 140)
# How far the Kanto frames take the layer's fade: the full fade left Charmander's orange in the peach track.
SCREEN_FADE = 0.7
# Tile behaviours (constants/metatile_behavior.h): 0x65 is a doormat left by pressing south (WARP_ENTRANCE_SOUTH),
# 0x6A is the stair warp.
EXIT, STAIRS = 0x65, 0x6A
# Floors and ramps stay below this; wall tops start at 96.
WALL_TOP = 80


def tile_of(point):
    return int((point[0] + 256) // 16), int((point[2] + 256) // 16)


def centroid(tri):
    return tuple(sum(v[0][a] for v in tri) / 3 for a in range(3))


def terrain_tiles(terrain, gx=0, gz=0):
    """{(x, z): tile} of one 32×32 land block placed at a global tile offset."""
    return {(gx + i % 32, gz + i // 32): t for i, t in enumerate(struct.unpack("<1024H", terrain))}


def walkable_tiles(tiles, seed, blocked=frozenset()):
    """Interior tiles reachable from the seed, its stairs and its doormats; the outside has no collision bit, so
    walls bound the fill, and it stops on a doormat, which the player stands on but does not walk past."""
    seen, mats, todo = set(), set(), [seed]
    while todo:
        x, z = todo.pop()
        if (x, z) in seen or (x, z) not in tiles:
            continue
        value = tiles[(x, z)]
        if value & 0x8000:
            continue
        if value & 0xFF == EXIT:
            mats.add((x, z))
            continue
        if (x, z) in blocked:
            continue
        seen.add((x, z))
        todo += [(x + 1, z), (x - 1, z), (x, z + 1), (x, z - 1)]
    stairs = {t for t in seen if tiles[t] & 0xFF == STAIRS}
    return seen - stairs, stairs, mats


def land_groups(art, base, prop_models, room_tex, prop_tex, light, texture_dir, texture_files, dropped=frozenset()):
    """The land model of one block and its placed props, in block units (block centre at the origin), without the
    props standing on the `dropped` tiles."""
    model = convert_model(art / f"{base}/room.nsbmd", (0, 0, 0), (1, 1, 1), light, room_tex,
                          texture_dir, texture_files)
    groups, skipped = [], set()
    placements = (art / f"{base}/placements.bin").read_bytes()
    for off in range(0, len(placements), 48):
        model_id, *values = struct.unpack_from("<10i", placements, off)
        if (tile := tile_of((values[0] / FX, 0, values[2] / FX))) in dropped:
            skipped.add(tile)
            continue
        prop = art / prop_models[str(model_id)]
        groups += convert_model(prop, [v / FX for v in values[0:3]], [v / FX for v in values[6:9]], light, prop_tex,
                                texture_dir, texture_files)
    assert skipped == set(dropped), f"no prop on {set(dropped) - skipped}"
    return model, groups


def room_groups(art, manifest, room, light, texture_dir, texture_files):
    info = manifest["rooms"][room]
    props = {idx: prop["model"] for idx, prop in manifest["props"].items()}
    return land_groups(art, f"rooms/{room}", props, load_textures(art / info["roomTexture"]),
                       load_textures(art / info["propTexture"]), light, texture_dir, texture_files,
                       DROPPED_PROPS.get(room, frozenset()))


def affine(tri, index):
    """Coefficients of value = a·x + b·z + c over a triangle, for one vertex attribute."""
    (x0, _, z0), (x1, _, z1), (x2, _, z2) = (v[0] for v in tri)
    det = (x1 - x0) * (z2 - z0) - (x2 - x0) * (z1 - z0)
    rows = []
    for k in range(len(tri[0][index])):
        f0, f1, f2 = (v[index][k] for v in tri)
        a = ((f1 - f0) * (z2 - z0) - (f2 - f0) * (z1 - z0)) / det
        b = ((x1 - x0) * (f2 - f0) - (x2 - x0) * (f1 - f0)) / det
        rows.append((a, b, f0 - a * x0 - b * z0))
    return rows


def contains(tri, x, z):
    (ax, _, az), (bx, _, bz), (cx, _, cz) = (v[0] for v in tri)
    d1 = (x - bx) * (az - bz) - (ax - bx) * (z - bz)
    d2 = (x - cx) * (bz - cz) - (bx - cx) * (z - cz)
    d3 = (x - ax) * (cz - az) - (cx - ax) * (z - az)
    return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))


def clip(poly, keep):
    """Sutherland–Hodgman against one plane; keep(v) is the signed distance, kept where ≥ 0."""
    out = []
    for i, cur in enumerate(poly):
        prev = poly[i - 1]
        dc, dp = keep(cur), keep(prev)
        if (dc >= 0) != (dp >= 0):
            t = dp / (dp - dc)
            out.append(tuple(tuple(a + (b - a) * t for a, b in zip(pa, pb)) for pa, pb in zip(prev, cur)))
        if dc >= 0:
            out.append(cur)
    return out


def north_of(tri, z0):
    """The part of a triangle north of z0, fanned back into triangles."""
    poly = clip(list(tri), lambda v: z0 - v[0][2])
    tris = [[poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)]
    return [t for t in tris if area(t) > 1e-6]


def area(tri):
    (a, b, c) = (v[0] for v in tri)
    u, w = [b[i] - a[i] for i in range(3)], [c[i] - a[i] for i in range(3)]
    return sum(x * x for x in (u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]))


def surface_height(groups, x, z):
    """Height of the highest upward-facing surface under (x, z) below the wall tops: what the player stands on."""
    best = None
    for _, tris in groups:
        for tri in tris:
            (a, b, c) = (v[0] for v in tri)
            ny = (b[2] - a[2]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[2] - a[2])
            if abs(ny) < 1e-6 or not contains(tri, x, z):
                continue
            (hy,), = [(sum(r[0] * x + r[1] * z + r[2] for r in [row]),) for row in affine([(v[0], (v[0][1],)) for v in tri], 1)]
            if hy < WALL_TOP and (best is None or hy > best):
                best = hy
    return best


def bdhc_plates(data):
    """BDHC height plates of a land block: (x0, z0, x1, z1, normal, constant) in block units, centre at the origin.

    Layout as in pokeplatinum src/bdhc.c: counts of points (x, z), normals, constants, plates (two corner points,
    normal, constant), strips and access lists; strips only speed up the lookup, so they are skipped."""
    assert data[:4] == b"BDHC"
    points, normals, constants, plates, _strips, _lists = struct.unpack_from("<6H", data, 4)
    off = 16
    xz = [[v / FX for v in struct.unpack_from("<2i", data, off + 8 * i)] for i in range(points)]
    off += 8 * points
    nrm = [[v / FX for v in struct.unpack_from("<3i", data, off + 12 * i)] for i in range(normals)]
    off += 12 * normals
    cst = [v / FX for v in struct.unpack_from(f"<{constants}i", data, off)]
    off += 4 * constants
    out = []
    for i in range(plates):
        a, b, n, c = struct.unpack_from("<4H", data, off + 8 * i)
        out.append((*xz[a], *xz[b], nrm[n], cst[c]))
    return out


def plate_heights(plates, x, z):
    """Heights of every plate over (x, z): normal · (x, y, z) + constant = 0."""
    return {round(-(n[0] * x + n[2] * z + c) / n[1], 2) for x0, z0, x1, z1, n, c in plates
            if x0 <= x <= x1 and z0 <= z <= z1 and n[1]}


def shape_room(room, model, props):
    """Drop geometry outside the kept columns, cut the wall at each opening and floor it like its neighbour."""
    _, _, columns, _ = ROOMS[room]
    keep = lambda groups: [(key, [t for t in tris if 0 <= tile_of(centroid(t))[0] < columns]) for key, tris in groups]
    walls_and_floor, shaped = keep(model), keep(props)
    for first, last, row in FLATTENED.get(room, []):
        floor_y = min(v[0][1] for _, tris in walls_and_floor for t in tris for v in t if v[0][1] > -3)

        def flatten(key, t):
            xs = [v[0][0] for v in t]
            if (first and min(xs) < first * 16 - 256) or max(xs) > (last + 1) * 16 - 256 \
                    or min(v[0][2] for v in t) < row * 16 - 256:
                return [t]
            return [[((p[0], floor_y, p[2]), *rest) for p, *rest in t]] if str(key).startswith("None|") else []
        walls_and_floor = [(key, [piece for t in tris for piece in flatten(key, t)]) for key, tris in walls_and_floor]
    if room in FLATTENED:
        # Below the floor hang the elevator shafts (m_tower_05 down to -196). The tall blocks hid them; past the
        # flattened blocks their edges showed as thin lines between the floor's edge and the flat black. Cut at the floor.
        floor_y = min(v[0][1] for _, tris in walls_and_floor for t in tris for v in t if v[0][1] > -3)

        def above_floor(t):
            if min(v[0][1] for v in t) >= floor_y - 0.01:
                return [t]
            poly = clip(list(t), lambda v: v[0][1] - floor_y + 0.01)
            return [f for f in ([poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)) if area(f) > 1e-6]
        walls_and_floor, shaped = ([(key, [piece for t in tris for piece in above_floor(t)]) for key, tris in groups]
                                   for groups in (walls_and_floor, shaped))
    for _, col, first, last, _ in (o for o in OPENINGS if o[0] == room):
        # Wall faces sit on the opening column's edges and the wall top spans the tile beyond it. The wall
        # south of the opening goes too: from this camera its tall end face would hide the passage floor.
        x0, x1, z0 = col * 16 - 272, col * 16 - 224, first * 16 - 256
        for _, tris in walls_and_floor:
            walls = [t for t in tris if any(v[0][1] > 0.5 for v in t)
                     and min(v[0][0] for v in t) < x1 and max(v[0][0] for v in t) > x0
                     and max(v[0][2] for v in t) > z0]
            for t in walls:
                tris.remove(t)
                tris.extend(north_of(t, z0))
    shaped = walls_and_floor + shaped
    for _, col, first, last, source in (o for o in OPENINGS if o[0] == room):
        for z in range(first, last + 1):
            sx, sz = source * 16 - 248, z * 16 - 248
            # The lowest flat triangle under the source tile centre is its floor.
            found = [(key, tri) for key, tris in shaped for tri in tris
                     if all(abs(v[0][1] - tri[0][0][1]) < 0.01 for v in tri) and contains(tri, sx, sz)]
            assert found, f"no floor under {room} ({source}, {z})"
            key, tri = min(found, key=lambda item: item[1][0][0][1])
            uv, rgb, y = affine(tri, 1), affine(tri, 2), tri[0][0][1]
            dx = (col - source) * 16

            def vertex(x, zz):
                # Sample the source tile at the matching spot so the copy looks the same.
                at = lambda rows: tuple(a * (x - dx) + b * zz + c for a, b, c in rows)
                return ((x, y, zz), at(uv), at(rgb))

            x0, z0 = col * 16 - 256, z * 16 - 256
            a, b, c, d = vertex(x0, z0), vertex(x0 + 16, z0), vertex(x0 + 16, z0 + 16), vertex(x0, z0 + 16)
            # Keep the source triangle's winding so the copy faces the camera the same way.
            (ax, _, az), (bx, _, bz), (cx, _, cz) = (v[0] for v in tri)
            same = (bx - ax) * (cz - az) - (cx - ax) * (bz - az) > 0  # a→b→c below turns the same way
            quad = [[a, b, c], [a, c, d]] if same else [[a, c, b], [a, d, c]]
            next(tris for k, tris in shaped if k == key).extend(quad)
    return shaped


def booth_groups(groups, x0, z0):
    """The dome's groups cut to one booth box (dome tiles x0…, z0…, BOOTH_SIZE) in block units, without its
    floor and the potted palms beside it, which the box would halve: the faces on the box edges stay, so the
    booth stands on its own. Above the counter only the screen stays, lowered onto the counter top."""
    lo_x, hi_x = x0 * 16 - 256, (x0 + BOOTH_SIZE[0]) * 16 - 256
    lo_z, hi_z = z0 * 16 - 256, (z0 + BOOTH_SIZE[1]) * 16 - 256
    planes = [lambda v: v[0][0] - lo_x, lambda v: hi_x - v[0][0], lambda v: v[0][2] - lo_z, lambda v: hi_z - v[0][2]]
    inside = lambda p: lo_x <= p[0] <= hi_x and lo_z <= p[2] <= hi_z
    drop = min(v[0][1] for key, tris in groups if "movei" in str(key) for tri in tris for v in tri
               if inside(v[0])) - COUNTER_TOP
    out = []
    for key, tris in groups:
        kept = []
        screen = "movei" in str(key)
        for tri in tris if "plant" not in str(key) else []:
            if all(v[0][1] < 0.5 for v in tri) or not screen and max(v[0][1] for v in tri) > COUNTER_TOP + 0.5:
                continue
            poly = [((p[0], p[1] - drop, p[2]), uv, c) for p, uv, c in tri] if screen else list(tri)
            for keep in planes:
                poly = clip(poly, keep) if len(poly) >= 3 else poly
            kept += [t for t in ([poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)) if area(t) > 1e-6]
        out.append((key, kept))
    assert any(tris for _, tris in out), f"no dome geometry in the booth at ({x0}, {z0})"
    return out


def kanto_screen(art, manifest, key, texture_dir, texture_files):
    """The key of the booth screen's sprite layer redrawn with the Kanto starters (SCREEN_SWAPS): each Johto frame
    is checked against the layer, cleared over its shadow, and the Kanto frame is drawn in the same place with
    SCREEN_FADE of the per-channel fade the layer gives the Johto one (least squares, RGB555). The Johto layer is
    not shipped."""
    info = materials_info[key]
    image = Image.open(texture_dir / info["texture"]).convert("RGBA")
    layer, out = image.load(), image.copy()
    drawn = out.load()

    def frame(mon, name):
        btx = NSBTX((art / manifest["boothScreen"]["followers"][mon]).read_bytes())
        palette = dict(btx.palettes)["tsure_poke0"]  # tsure_poke1 is the shiny palette.
        palette.colors = [color.pack(*entry) for entry in palette.colors]
        return dict(btx.textures)[name].renderAsImage(palette).convert("RGBA").transpose(Image.FLIP_LEFT_RIGHT).load()

    def opaque(x, y):
        return 0 <= x < 64 and 0 <= y < 64 and layer[x, y][3] and layer[x, y][:3] != SCREEN_SHADOW

    for johto, kanto, name, (fx, fy), lower in SCREEN_SWAPS:
        old = frame(johto, name)
        cells = [(x, y) for x in range(32) for y in range(32) if old[x, y][3]]
        pairs = [(old[x, y][:3], layer[fx + x, fy + y][:3]) for x, y in cells if opaque(fx + x, fy + y)]
        assert len(pairs) >= 0.95 * len(cells), f"{johto} is not on the screen at ({fx}, {fy})"
        fit = []
        for ch in range(3):
            xs, ys = [a[ch] for a, _ in pairs], [b[ch] for _, b in pairs]
            mx, my = sum(xs) / len(xs), sum(ys) / len(ys)
            slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
            fit.append((slope, my - slope * mx))
        rows = sorted({fy + y for _, y in cells})
        for x, y in cells:
            if opaque(fx + x, fy + y):
                drawn[fx + x, fy + y] = (0, 0, 0, 0)
        # The shadow ellipse under the cleared frame: each row spans its outermost shadow texels.
        for y in rows:
            xs = [x for x in range(fx, fx + 32) if 0 <= x < 64 and layer[x, y][3] and layer[x, y][:3] == SCREEN_SHADOW]
            for x in range(min(xs), max(xs) + 1) if xs else []:
                if layer[x, y][3] and not drawn[x, y][3]:
                    drawn[x, y] = SCREEN_SHADOW + (255,)
        new = frame(kanto, name)
        for x in range(32):
            for y in range(32):
                if new[x, y][3]:
                    assert 0 <= fx + x < 64 and 0 <= fy + y + lower < 64, f"{kanto} leaves the screen layer"
                    rgb = (max(0, min(31, round((new[x, y][ch] + SCREEN_FADE * (a * new[x, y][ch] + b - new[x, y][ch])) * 31 / 255))) for ch, (a, b) in enumerate(fit))
                    drawn[fx + x, fy + y + lower] = tuple(int(c * 255 / 31 + 0.5) for c in rgb) + (255,)
    name = f"lounge-p_room_movei2-kanto-{hashlib.sha256(out.tobytes()).hexdigest()[:12]}.png"
    out.save(texture_dir / name)
    texture_files.add(name)
    (texture_dir / info["texture"]).unlink()
    texture_files.discard(info["texture"])
    materials_info[key.replace(info["texture"], name, 1)] = dict(info, texture=name)
    return key.replace(info["texture"], name, 1)


def append_meshes(meshes, materials, groups, shift):
    """Add groups as meshes; shift moves block units (block centre at the origin) to floor units."""
    for key, tris in groups:
        if not tris:
            continue
        materials.setdefault(key, len(materials))
        mesh = dict(material=materials[key], positions=[], uvs=[], colors=[])
        for tri in tris:
            for p, uv, c in tri:
                mesh["positions"] += [round(p[a] + shift[a], 4) for a in range(3)]
                mesh["uvs"] += [round(uv[0], 5), round(uv[1], 5)]
                mesh["colors"] += [round(v, 4) for v in c]
        meshes.append(mesh)


def grid(walk, stairs, heights, mats):
    """Rows of '.', 'S', 'M' and '#' and the ground height per tile (0 where nobody stands)."""
    width = max(x for x, _ in walk | stairs | mats) + 2
    height = max(z for _, z in walk | stairs | mats) + 2
    rows = ["".join("S" if (x, z) in stairs else "M" if (x, z) in mats else "." if (x, z) in walk else "#"
                    for x in range(width)) for z in range(height)]
    return rows, [[heights.get((x, z), 0) for x in range(width)] for z in range(height)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=ART)
    args = parser.parse_args()
    manifest = json.loads((args.art / "manifest.json").read_text())
    light = Light((args.art / "render/area01light.txt").read_text())
    scenes = args.art / "scenes"
    # The app bundle flattens resource folders, so every file name carries the lounge- prefix.
    scenes.mkdir(parents=True, exist_ok=True)
    for old in scenes.glob("lounge-*"):
        old.unlink()
    # Every actor sheet ships: the D32 bystanders are the Lounge's guests, BFSW2 the Tower lobby's BP clerks.
    for role, actor in manifest["actors"].items():
        (scenes / f"lounge-actor-{role}.png").write_bytes((args.art / actor["sheet"]).read_bytes())
    texture_files = set()
    layout = dict(source="scripts/convert-hgss-lounge-scenes.py", tileSize=16, floors={})
    for floor, rooms in FLOORS.items():
        meshes, materials = [], {}
        walk, stairs, mats, placed = set(), set(), set(), []
        heights = {}
        for room in rooms:
            gx, gz, _, seed = ROOMS[room]
            placed.append(dict(room=room, x=gx, z=gz))
            tiles = terrain_tiles((args.art / f"rooms/{room}/terrain.bin").read_bytes())
            inside, steps, exits = walkable_tiles(tiles, seed, STAFF_TILES.get(room, set()))
            assert exits == {t for t, value in tiles.items() if value & 0xFF == EXIT}
            opened = {(col, z) for r, col, first, last, _ in OPENINGS if r == room for z in range(first, last + 1)}
            opened |= OPENED_TILES.get(room, set())
            walk |= {(x + gx, z + gz) for x, z in inside | opened}
            stairs |= {(x + gx, z + gz) for x, z in steps}
            mats |= {(x + gx, z + gz) for x, z in exits}
            # Room units have the block centre at the origin; the floor's tile (x, z) starts at (16x, 16z).
            shift = (gx * 16 + 256, 0, gz * 16 + 256)
            model, props = room_groups(args.art, manifest, room, light, scenes, texture_files)
            shaped = shape_room(room, model, props)
            # The player stands on the BDHC plates, as in the original; the mesh lifts decals such as the Center's
            # Poké Ball emblem (+4 over its floor). The mesh only picks between overlapping plates (stair edges).
            plates = bdhc_plates((args.art / f"rooms/{room}/heights.bin").read_bytes())
            for x, z in inside | opened | steps | exits:
                # The room model comes first in shaped; props (statues, benches) are not ground.
                # The stair down is a prop over a hole in the room model, so it falls back to the props.
                y = surface_height(shaped[:len(model)], x * 16 - 248, z * 16 - 248)
                if y is None and (x, z) in steps:
                    y = surface_height(shaped, x * 16 - 248, z * 16 - 248)
                assert y is not None, f"no floor under {room} ({x}, {z})"
                ys = plate_heights(plates, x * 16 - 248, z * 16 - 248)
                heights[(x + gx, z + gz)] = round(min(ys, key=lambda h: abs(h - y)) if ys else y, 2) + 0.0  # + 0.0 drops BDHC's -0
            append_meshes(meshes, materials, shaped, shift)
        if floor == "1F":
            model, props = room_groups(args.art, manifest, "pokeathlon-dome", light, scenes, texture_files)
            screen, = {key for key, _ in model + props if "p_room_movei2" in str(key)}
            kanto = kanto_screen(args.art, manifest, screen, scenes, texture_files)
            dome = [(kanto if key == screen else key, tris) for key, tris in model + props]
            for (dx, dz), (bx, bz) in BOOTHS:
                groups = booth_groups(dome, dx, dz)
                append_meshes(meshes, materials, groups, (256 + 16 * (bx - dx), 0, 256 + 16 * (bz - dz)))
                walk -= {(bx + i, bz + j) for i in range(BOOTH_SIZE[0]) for j in range(BOOTH_SIZE[1])}
                xs = [v[0][0] for key, tris in groups if "movei" in str(key) for tri in tris for v in tri]
                walk -= {(bx + i, bz - 1) for i in range(BOOTH_SIZE[0]) if min(xs) <= (dx + i) * 16 - 248 <= max(xs)}
        # Ground height per tile in world units; the player's feet follow it.
        rows, ground = grid(walk, stairs, heights, mats)
        layout["floors"][floor] = dict(rooms=placed, rows=rows, heights=ground)
        write_scene(scenes, floor, meshes, materials)
    exit_arrow(args.art / manifest["exitArrow"]["model"], scenes)
    shadow(args.art / manifest["shadow"]["model"], scenes)
    (scenes / "lounge-layout.json").write_text(json.dumps(layout, indent=1) + "\n")


def exit_arrow(model, scenes):
    """The doormat arrow's 16×16 texture; the app draws h_exit's one quad (16×16, 2 above the ground) itself."""
    data = model.read_bytes()
    tex0 = struct.unpack_from("<I", data, 0x14)[0]
    block = data[tex0:tex0 + struct.unpack_from("<I", data, tex0 + 4)[0]]
    # The model carries its TEX0 block; ndspy reads it once wrapped as a one-block BTX0 file.
    btx = NSBTX(b"BTX0" + struct.pack("<HHIHHI", 0xFEFF, 1, 0x14 + len(block), 0x10, 1, 0x14) + block)
    ((_, texture),), ((_, palette),) = btx.textures, btx.palettes
    palette.colors = [color.pack(*entry) for entry in palette.colors]
    texture.renderAsImage(palette).save(scenes / "lounge-exit-arrow.png")


def shadow(model, scenes):
    """kage's 16×16 quad as the app draws it: the texture repeats and the quad's v runs 2.5625…18.5 north to south,
    so the image starts at texel row 2; the app sets the time-of-day alpha (ov01_02208EB4) itself."""
    data = model.read_bytes()
    tex0 = struct.unpack_from("<I", data, 0x14)[0]
    block = data[tex0:tex0 + struct.unpack_from("<I", data, tex0 + 4)[0]]
    btx = NSBTX(b"BTX0" + struct.pack("<HHIHHI", 0xFEFF, 1, 0x14 + len(block), 0x10, 1, 0x14) + block)
    ((_, texture),), ((_, palette),) = btx.textures, btx.palettes
    assert (texture.width, texture.height, texture.format) == (16, 16, 2)  # 2 bits a texel, colour 0 clear
    texels = [(byte >> shift) & 3 for byte in texture.data1 for shift in (0, 2, 4, 6)]
    image = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            index = texels[(y + 2) % 16 * 16 + x]
            r, g, b, _ = palette.colors[index]
            image.putpixel((x, y), (r * 255 // 31, g * 255 // 31, b * 255 // 31, 255 if index else 0))
    assert image.getbbox() == (1, 2, 15, 11)  # The 14×9 ellipse.
    image.save(scenes / "lounge-field-shadow.png")


def write_scene(scenes, floor, meshes, materials):
    scene = dict(floor=floor, materials=[dict(materials_info[k]) for k in sorted(materials, key=materials.get)],
                 meshes=meshes)
    (scenes / f"lounge-{floor}.json").write_text(json.dumps(scene, separators=(",", ":")) + "\n")
    print(floor, len(meshes), "meshes", sum(len(m["positions"]) // 9 for m in meshes), "triangles")


if __name__ == "__main__":
    main()

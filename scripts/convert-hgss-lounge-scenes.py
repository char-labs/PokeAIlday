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




# The Lounge is one room built from the HGSS Pokémon Center 2F link room's walls, floor and counters
# (docs/specs/2026-12-01-lounge-one-room.md). Room units have the block centre at the origin; room tile n spans
# edge(n)…edge(n + 1), and the scene puts room tile n at the Lounge's tile n.
ROOM = "communication"
# Props left out of the link room (room tiles): the third reception's gate (12, 5), the escalator corner and its
# plants (2…4, 7…9), the doorway plants (13, 10) and (15, 10), and the PC on the right counter's end (15, 5); a
# floor-standing PC stands beside the heal counter instead (side_rooms, spec D16). The two counter gates (4, 5),
# (8, 5) and the two back doors (5, 2), (9, 2) are their own scenes, posed by the app while the link escort plays.
DROPPED_PROPS = {(12, 5), (2, 7), (3, 7), (4, 8), (4, 9), (3, 9), (13, 10), (15, 10), (15, 5), (4, 5), (8, 5), (5, 2),
                 (9, 2)}
# Prop ids (a/1/0/8) of the counter gate (counter_pc04) and the back door (door_wi01).
GATE, DOOR = 41, 109
# The link counters slide this many tiles east to meet the heal counter (the room's right counter).
LINK = 3
# The back doorway strip, jambs and threshold included: 2 tiles from half a tile into the trade door section.
DOOR_STRIP = 32
# Floors and ramps stay below this; wall tops start at 96.
WALL_TOP = 80
# Where people walk, room tile (x, z) = LAYOUT_ROWS[z][x]: '.' floor, 'M' the entrance mat (south press leaves),
# '#' closed. Counters, staff, props and the front chairs are closed; the escort's way through the counter gates
# (x 8 and 12, z 2…5) is closed too, as only the escort walks it. Checked against the geometry in check_layout.
LAYOUT_ROWS = [
    "####################",
    "####################",
    "####################",
    "####.###############",  # TV x 2…3 on the back wall (user request 2026-12-03: one tile right)
    "#....###############",  # the boy (2, 4) watches the TV; behind the link and heal counters
    "###..###############",  # Frontier counter's north turn (1…2, 5); counters x 5…16, gates x 8 and 12; PC (17, 5), vending (18, 5)
    "###................#",  # Frontier counter x 2, z 5…9, clerks at x 1; the PC's and vending machine's fronts (17…18, 6)
    "###................#",
    "###..............###",  # Mart counter x 17, z 8…10, its north turn (18, 8), clerk at x 18
    "###..............###",
    "####.............###",  # statue x 2…3
    "#####.......#..M..##",  # front row: plant (12, 11), mat (15, 11)
    "####################",
]


def edge(n):
    return n * 16 - 256


def centre(n):
    return n * 16 - 248


def tile_of(point):
    return int((point[0] + 256) // 16), int((point[2] + 256) // 16)


def centroid(tri):
    return tuple(sum(v[0][a] for v in tri) / 3 for a in range(3))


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
                       DROPPED_PROPS if room == ROOM else frozenset())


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



def fan(poly):
    return [t for t in ([poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)) if area(t) > 1e-9]


def slab(groups, axis, lo, hi):
    """The groups cut to lo ≤ coordinate ≤ hi along axis (0 x, 2 z)."""
    out = []
    for key, tris in groups:
        kept = []
        for t in tris:
            poly = clip(list(t), lambda v: v[0][axis] - lo)
            poly = clip(poly, lambda v: hi - v[0][axis]) if len(poly) >= 3 else poly
            kept += fan(poly) if len(poly) >= 3 else []
        out.append((key, kept))
    return out


def shift(groups, dx=0, dz=0, dy=0):
    return [(k, [[((p[0] + dx, p[1] + dy, p[2] + dz), uv, c) for p, uv, c in t] for t in tris]) for k, tris in groups]


def mirror(groups):
    """Mirrored about x = 0, winding kept so the faces still face the camera."""
    return [(k, [[((-p[0], p[1], p[2]), uv, c) for p, uv, c in reversed(t)] for t in tris]) for k, tris in groups]


def turn(groups, east):
    """A quarter turn about the y axis: the model's north (−z) ends up facing east (+x) or west. A rotation keeps the
    winding."""
    sign = 1 if east else -1
    return [(k, [[((-sign * p[2], p[1], sign * p[0]), uv, c) for p, uv, c in t] for t in tris]) for k, tris in groups]


def centred(groups, x, z):
    """The groups moved so their footprint's centre is at (x, z)."""
    (ax, _, az), (bx, _, bz) = bbox(groups)
    return shift(groups, x - (ax + bx) / 2, z - (az + bz) / 2)


def bbox(groups):
    pts = [v[0] for _, tris in groups for t in tris for v in t]
    return [min(p[a] for p in pts) for a in range(3)], [max(p[a] for p in pts) for a in range(3)]


def select(groups, pred):
    """(the triangles pred keeps, the rest), each still grouped by material."""
    picked, rest = [], []
    for key, tris in groups:
        picked.append((key, [t for t in tris if pred(t)]))
        rest.append((key, [t for t in tris if not pred(t)]))
    return picked, rest


def insert(groups, axis, at, src_lo, src_hi, count):
    """The room opened at `at` along axis, the gap filled with `count` copies of the slab src_lo…src_hi."""
    width = src_hi - src_lo
    move = (lambda d: dict(dx=d)) if axis == 0 else (lambda d: dict(dz=d))
    copies = [g for i in range(count) for g in shift(slab(groups, axis, src_lo, src_hi), **move(at + i * width - src_lo))]
    return slab(groups, axis, -1e9, at) + shift(slab(groups, axis, at, 1e9), **move(count * width)) + copies


def top(t):
    return max(v[0][1] for v in t)


def build_room(art, manifest, light, scenes, texture_files):
    """The Lounge's groups in room units: the link room with its counters moved, and the props of the other rooms."""
    model, props = room_groups(art, manifest, ROOM, light, scenes, texture_files)
    tile = lambda t: tile_of(centroid(t))
    room = [(k, [t for t in tris if 0 <= tile(t)[0] < 17]) for k, tris in model]
    # The right counter (x 10…15, z 5…6) becomes the heal counter. Its glass partition (p_screen, x 10…11, z 2…4) is
    # dropped: it ran through machine_pc02 standing where the Pokémon Center stands it, and the Pokémon Center has no
    # partition there (user report 2026-12-03, "원래 이게 맞나?").
    heal, room = select(room, lambda t: 10 <= tile(t)[0] <= 15 and 5 <= tile(t)[1] <= 6 and top(t) > 0.5)
    _, room = select(room, lambda t: 10 <= tile(t)[0] <= 15 and 2 <= tile(t)[1] <= 4 and 0.5 < top(t) < 23)
    # The two link counters slide LINK tiles east, and the back wall's door section (x 4…9) with them; plain wall
    # (x 2…3) fills where it was.
    links_model, room = select(room, lambda t: 1 <= tile(t)[0] <= 10 and 2 <= tile(t)[1] <= 6 and -1.5 < top(t) < 20)
    links_props, props = select(props, lambda t: 1 <= tile(t)[0] <= 10 and tile(t)[1] <= 7)
    tall, room = select(room, lambda t: top(t) > 20)
    back, rest = slab(tall, 2, -1e9, edge(3)), slab(tall, 2, edge(3), 1e9)
    wall = slab(back, 0, -1e9, edge(4)) + slab(back, 0, edge(10) + LINK * 16, 1e9)
    wall += shift(slab(back, 0, edge(4), edge(10)), dx=LINK * 16)
    wall += shift(slab(back, 0, edge(2), edge(4)), dx=32) + shift(slab(back, 0, edge(2), edge(3)), dx=64)
    room = room + rest + wall + props + shift(links_model + links_props, dx=LINK * 16)
    # Three more plain columns (copies of column 13) before the right wall.
    room = insert(room, 0, edge(14), edge(13), edge(14), 3)
    # The battle doorway is the trade doorway's copy, 4 tiles east: the section cut at tile 10's edge took the right
    # doorway's jamb, and only the trade doorway had its sunken threshold, so the two doors' dark feet differed
    # (user report 2026-12-03). It is copied after the plain columns are inserted, which copy column 13 where the
    # strip ends.
    # Only the wall, door frame and floor are copied; the link counters' ends, which reach into the strip, stay.
    shell = lambda t: top(t) > 20 or top(t) < 0.5
    trade = edge(4) + LINK * 16 + 8
    battle = trade + 64
    near = lambda lo: slab(slab(room, 0, lo, lo + DOOR_STRIP), 2, -1e9, edge(3))
    copy, _ = select(near(trade), shell)
    _, kept = select(near(battle), shell)
    # Each material group stays one mesh, in its place.
    parts = [slab(room, 0, -1e9, battle), slab(room, 0, battle + DOOR_STRIP, 1e9),
             slab(slab(room, 0, battle, battle + DOOR_STRIP), 2, edge(3), 1e9), kept, shift(copy, dx=64)]
    room = [(groups[0][0], [t for _, tris in groups for t in tris]) for groups in zip(*parts)]
    # The original escalator's leftovers lie outside the walls; wall tops that reached past them are cut at the edge.
    room = [(k, [t for t in tris if 0 <= tile(t)[0] <= 19]) for k, tris in room]
    room = slab(slab(room, 0, edge(0), edge(20)), 2, edge(0), 1e9)
    # The floor emblem moves to the plaza's centre; row 11 goes, so the counters show from the entrance.
    emblem = [(k, tris) for k, tris in room if "pc_wifi_mark" in str(k)]
    room = [(k, [] if "pc_wifi_mark" in str(k) else tris) for k, tris in room]
    room = slab(room, 2, -1e9, edge(11)) + shift(slab(room, 2, edge(12), 1e9), dz=-16)
    # The heal counter ends at x 16: its last two tiles (the terminal, x 17…18) give way to the vending machine, which
    # then has the wall behind it as on the Celadon rooftop instead of standing in front of the counter (user report
    # 2026-12-03: it looked stacked on the counter).
    extra = slab(shift(heal, dx=LINK * 16), 0, -1e9, edge(17)) + shift(emblem, dx=24, dz=-16)
    return room + extra + side_rooms(art, manifest, light, scenes, texture_files)


# The Lounge nurse's tile; the heal machines keep their Pokémon Center places around her.
NURSE = (15, 4)


def heal_props(art, manifest):
    """machine_pc02 (the ball tray) and machine_pc03 (the monitor) where the Pokémon Center places them around its
    nurse (pcwoman1), moved with her to the Lounge nurse: {prop id: (x, y, z)} in room units. The monitor hangs 32
    above the floor there (user report 2026-12-03: on the floor it was buried in the tray and never showed)."""
    healing = manifest["healing"]
    room = art / "rooms/pokemon-center"
    nurse, = (o for o in json.loads((room / "events.json").read_text())["objects"] if o["id"].endswith("_pcwoman1"))
    origin = (nurse["x"] * 16 + 8 - 256, nurse["z"] * 16 + 8 - 256)
    placements = (room / "placements.bin").read_bytes()
    spots = {}
    for off in range(0, len(placements), 48):
        model_id, *values = struct.unpack_from("<10i", placements, off)
        if model_id in (healing["anchorProp"], healing["machineProp"]):
            assert values[3:6] == [0, 0, 0] and model_id not in spots
            x, y, z = (v / FX for v in values[0:3])
            spots[model_id] = (centre(NURSE[0]) + x - origin[0], y, centre(NURSE[1]) + z - origin[1])
    assert len(spots) == 2
    return spots


def side_rooms(art, manifest, light, scenes, texture_files):
    """The Frontier and Mart walls and the props from the other HGSS rooms, in room units."""
    tex = {room: load_textures(art / manifest["rooms"][room]["propTexture"])
           for room in ("communication", "poke-mart", "battle-tower", "pokemon-center", "pokeathlon-dome")}

    def prop(name, room, x, z, y=0):
        path, = (art / p["model"] for p in manifest["props"].values() if p["model"].endswith(f"-{name}.nsbmd"))
        return shift(convert_model(path, (0, 0, 0), (1, 1, 1), light, tex[room], scenes, texture_files), dx=x, dz=z, dy=y)

    # The Mart's side counter: a one-tile strip with a foot turning west at its south end (Mart room x 1…4, z 3…8),
    # its north 1.5 tiles cut; the cut faces north, away from the camera.
    mart, _ = room_groups(art, manifest, "poke-mart", light, scenes, texture_files)
    counter = [(k, [t for t in tris if 0.5 < top(t) < 16 and min(v[0][1] for v in t) > -0.5
                    and 1 <= tile_of(centroid(t))[0] <= 4 and 3 <= tile_of(centroid(t))[1] <= 8]) for k, tris in mart]
    counter = slab(counter, 2, -190, 1e9)
    (west, _, _), _ = bbox(counter)
    strip = -192 - west  # from the foot's west end to the strip's east edge

    def side_counter(groups, strip_x, south):
        (ax, _, _), (_, _, bz) = bbox(groups)
        return shift(groups, strip_x - ax, south - bz)

    heal = heal_props(art, manifest)

    # The TV on the top-left corner's back wall (spec D9), x 2…3 (spec D15).
    # Battle Frontier on the left wall, the Poké Mart on the right (the counter mirrored). Each counter turns to its
    # wall at the north end as at the south, so the clerks' side reads closed (user report 2026-12-03): the south
    # foot's arm is copied north (cut just off the strip's side face so the face is not copied with it). The Frontier
    # strip first grows a tile north (z 5) so its turn sits above the top clerk (1, 6).
    frontier = slab(side_counter(counter, edge(3) - strip, edge(10)), 0, edge(1), 1e9)
    frontier += shift(slab(slab(frontier, 0, edge(2), 1e9), 2, edge(7), edge(8)), dz=edge(5) - edge(7))
    frontier += shift(slab(slab(frontier, 2, edge(9), 1e9), 0, -1e9, edge(2) - 0.01), dz=edge(5) - edge(9))
    mart_counter = slab(slab(side_counter(mirror(counter), edge(17), edge(11)), 0, -1e9, edge(19)), 2, edge(8), 1e9)
    mart_counter += shift(slab(mart_counter, 0, edge(18) + 0.01, 1e9), dz=edge(8) - edge(10))

    return (prop("tv01", "battle-tower", edge(3), centre(3) + 2)
            # Battle Frontier on the left wall: the BP clerks at x 1 behind the counter, the Tower statue below.
            + frontier
            + prop("bf_object01", "battle-tower", edge(3), centre(11) - 2)
            # The PC beside the heal counter's end at (17, 5), a tile clear of the nurse (spec D16; on the counter at
            # (16, 5) it hid her side): the Frontier lobby's floor-standing pc05, its foot (2.15 up in the model) on the
            # floor's −2 and its back (6.55 behind the origin) on the tile's north edge.
            + prop("pc05", "battle-tower", centre(17), edge(5) + 6.55, y=-4.15)
            # The vending machine: dispenser01 (texture bender), the model the Celadon rooftop (T07R0106) lines against
            # its wall, taken with the Pokéathlon Dome's textures, at (18, 5) up to the east wall, its back (10 behind
            # the origin) on the tile's north edge. The Mart shelf (shelf_fs04) that stood at x 17…18 was cut by the
            # room's east edge (user report 2026-12-01).
            + prop("dispenser01", "pokeathlon-dome", centre(18), edge(5) + 10)
            # Poké Mart on the right wall.
            + mart_counter
            # The heal machines around the nurse as in the Pokémon Center; the doormat on her axis; a chair where the
            # old doorway was.
            + [g for (x, y, z), name in zip((heal[36], heal[37]), ("machine_pc02", "machine_pc03"))
               for g in prop(name, "pokemon-center", x, z, y=y)]
            + prop("d_mat01", "poke-mart", centre(15), centre(11))
            # The doormat turned to lie lengthwise before each side-wall clerk's stand tile, facing the counter
            # (spec 2026-12-06-lounge-intro-and-counter-mats): the BP clerks' (3, 6), (3, 8) and the Mart clerk's (16, 9).
            + [g for x, z, east in ((3, 6, False), (3, 8, False), (16, 9, True))
               for g in centred(turn(prop("d_mat01", "poke-mart", 0, 0), east), centre(x), centre(z))]
            + prop("chair_pc01", "communication", centre(8), centre(11)))


def texture_pattern(path):
    """A BTP0 file's one material: its frame count, [(frame, texture index)] keys and texture names."""
    data = path.read_bytes()
    assert data[:4] == b"BTP0" and data.count(b"M\x00PT") == 1
    anim = data.index(b"M\x00PT")
    frames, textures, palettes, names, _ = struct.unpack_from("<HBBHH", data, anim + 4)
    count = data[anim + 13]
    assert count == 1
    # The material dictionary: 8 header bytes, (count + 1) tree nodes, then the data section's 4-byte header.
    entry = anim + 12 + 8 + 4 * (count + 1) + 4
    keys, _, _, offset = struct.unpack_from("<4H", data, entry)
    pairs = [struct.unpack_from("<HBB", data, anim + offset + 4 * k) for k in range(keys)]
    assert all(texture == palette for _, texture, palette in pairs)
    texture_names = [data[anim + names + 16 * i:][:16].rstrip(b"\0").decode() for i in range(textures)]
    return frames, [[frame, texture] for frame, texture, _ in pairs], texture_names


def heal_machine(art, manifest, light, scenes, texture_files):
    """PokecenterAnimRun (asm/overlay_02_02248728.s, spec 2026-12-01-lounge-center-heal-animation): one ball per party
    Pokémon on machine_pc02's six spots, then the balls' pc_mb and machine_pc03's pc_moni texture patterns.
    Writes the ball's own scene, each pattern frame's texture and lounge-heal.json for the app."""
    healing = manifest["healing"]
    assert (healing["anchorProp"], healing["machineProp"], healing["ballProp"]) == (36, 37, 107)
    tex = load_textures(art / manifest["rooms"]["pokemon-center"]["propTexture"])
    ball = convert_model(art / manifest["props"]["107"]["model"], (0, 0, 0), (1, 1, 1), light, tex, scenes, texture_files)
    meshes, materials = [], {}
    append_meshes(meshes, materials, ball, (0, 0, 0))
    write_scene(scenes, "heal-ball", meshes, materials)
    patterns = {}
    for role, prop, frames in (("ball", "107", 68), ("monitor", "37", 73)):
        animation, = manifest["props"][prop]["animations"]
        count, keys, names = texture_pattern(art / animation)
        assert count == frames, (role, count)
        files = []
        for index, name in enumerate(names):
            image = tex["textures"][name].renderAsImage(tex["palettes"][f"{name}_pl"])
            files.append(f"lounge-heal-{role}-{index + 1}.png")
            image.save(scenes / files[-1])
        # The model's own material shows the pattern's first texture; the app swaps that material's image.
        first = next(materials_info[key]["texture"] for key in materials_info
                     if (materials_info[key]["texture"] or "").startswith(f"lounge-{names[0]}-"))
        patterns[role] = dict(frames=count, keys=keys, textures=files, material=first)
    # The ball blinks 1→2→3→4 every 4 frames; the monitor 1→2→3→2 every 4 frames from frame 1, back to 1 at 69.
    assert patterns["ball"]["keys"] == [[4 * k, k % 4] for k in range(17)]
    assert patterns["monitor"]["keys"] == [[0, 0]] + [[1 + 4 * k, (1, 2, 3, 2)[k % 4]] for k in range(17)] + [[69, 0]]
    # The balls sit on machine_pc02 where side_rooms stands it; the Lounge scene is the room shifted by 256.
    x, y, z = heal_props(art, manifest)[healing["anchorProp"]]
    return dict(source="asm/overlay_02_02248728.s:PokecenterAnimRun", anchor=[x + 256, y, z + 256],
                offsets=[[v / 4096 for v in spot] for spot in healing["offsetsFx32"]], **patterns)


def link_doors(art, manifest, light, scenes, texture_files):
    """The gate and door scenes (model origin at 0) and where each counter's pair stands, in Lounge units."""
    tex = load_textures(art / manifest["rooms"][ROOM]["propTexture"])
    model = lambda pid: convert_model(art / manifest["props"][str(pid)]["model"], (0, 0, 0), (1, 1, 1), light, tex,
                                      scenes, texture_files)
    placements = (art / f"rooms/{ROOM}/placements.bin").read_bytes()
    spots = {GATE: [], DOOR: []}
    for off in range(0, len(placements), 48):
        model_id, *values = struct.unpack_from("<10i", placements, off)
        if model_id in spots:
            x, y, z = (v / FX for v in values[0:3])
            spots[model_id].append([x + LINK * 16 + 256, y, z + 256])
    # West to east: the trade counter, the battle counter.
    gates, doors = sorted(spots[GATE]), sorted(spots[DOOR])
    assert len(gates) == len(doors) == 2, (gates, doors)
    return model(GATE), model(DOOR), {service: dict(gate=g, door=d)
                                       for service, g, d in zip(("trade", "battle"), gates, doors)}


def joint_track(path):
    """The one object's per-frame rotation matrix (3×3, row vectors) or x translation and x scale of a BCA0 joint
    animation (NNS G3D: JNT0 block, pivot-compressed rotations); only the shapes the two door animations use."""
    d = path.read_bytes()
    blk = struct.unpack_from("<I", d, 0x10)[0]
    assert d[blk:blk + 4] == b"JNT0"
    dic = blk + 8
    data = dic + struct.unpack_from("<H", d, dic + 6)[0]
    a = blk + struct.unpack_from("<I", d, data + 4)[0]
    frames, objects = struct.unpack_from("<HH", d, a + 4)
    assert objects == 1
    p = a + struct.unpack_from("<H", d, a + 20)[0]
    tag = struct.unpack_from("<H", d, p)[0]
    p += 4

    def track(fx16, read):
        nonlocal p
        info, offset = struct.unpack_from("<II", d, p)
        p += 8
        assert info >> 30 == 0, "one value a frame"
        return [read(a + offset, k) for k in range(frames)]

    out = dict(frames=frames)
    if not tag & 6:  # translation: x as a track, y and z constant
        assert not tag >> 3 & 1 and tag >> 4 & 1 and tag >> 5 & 1
        out["tx"] = track(0, lambda base, k: struct.unpack_from("<i", d, base + 4 * k)[0] / FX)
        p += 8
    if not tag & 0xC0:  # rotation as pivot-compressed matrices
        pivot_table = a + struct.unpack_from("<I", d, a + 12)[0]

        def matrix(base, k):
            index = struct.unpack_from("<H", d, base + 2 * k)[0] & 0x7FFF
            info, ca, cb = struct.unpack_from("<Hhh", d, pivot_table + 6 * index)
            row, col = divmod(info & 15, 3)
            m = [[0.0] * 3 for _ in range(3)]
            m[row][col] = -1.0 if info >> 4 & 1 else 1.0
            values = [ca / FX, cb / FX, (-1 if info >> 5 & 1 else 1) * cb / FX, (-1 if info >> 6 & 1 else 1) * ca / FX]
            cells = [(i, j) for i in range(3) if i != row for j in range(3) if j != col]
            for (i, j), v in zip(cells, values):
                m[i][j] = v
            return m
        out["rotation"] = track(0, matrix)
    if not tag & 0x600:  # scale: x as a track (value pairs), y and z constant
        assert not tag >> 11 & 1 and tag >> 12 & 1 and tag >> 13 & 1
        out["sx"] = track(0, lambda base, k: struct.unpack_from("<i", d, base + 8 * k)[0] / FX)
    return out


def check_door_animations(art, manifest):
    """The app poses the doors itself (LoungeEscort); this checks its numbers against the original animations:
    the gate turns 10° a frame about its origin to 90°, its far end swinging north (the staff side); the door slides
    1 a frame in x to 9 while its x scale falls 1 → 0.1. The close animations run the same frames backwards."""
    gate_open, gate_close = (joint_track(art / a) for a in manifest["props"][str(GATE)]["animations"])
    door_open, door_close = (joint_track(art / a) for a in manifest["props"][str(DOOR)]["animations"])
    for anim in (gate_open, gate_close, door_open, door_close):
        assert anim["frames"] == 10
    # A row vector (1, 0, 0) turns to (m00, m01, m02): north is −z.
    angles = [math.degrees(math.atan2(-m[0][2], m[0][0])) for m in gate_open["rotation"]]
    assert all(abs(angle - 10 * k) < 0.6 for k, angle in enumerate(angles)), angles
    assert all(abs(m[1][1] - 1) < 1e-3 for m in gate_open["rotation"])  # about the y axis only
    assert gate_close["rotation"] == gate_open["rotation"][::-1]
    assert door_open["tx"] == [float(k) for k in range(10)], door_open["tx"]
    assert [round(v, 2) for v in door_open["sx"]] == [round(1 - k / 10, 2) for k in range(10)], door_open["sx"]
    assert door_close["tx"] == door_open["tx"][::-1] and door_close["sx"] == door_open["sx"][::-1]


def check_layout(groups):
    """Every open tile has floor under its centre and nothing standing on it; every room tile under a counter top,
    prop or wall is closed. Returns the walk distances from the mat for the record."""
    blocked = []
    for z, row in enumerate(LAYOUT_ROWS):
        for x, cell in enumerate(row):
            if cell == "#":
                continue
            heights = [surface_height(groups, centre(x) + dx, centre(z) + dz) for dx in (-4, 4) for dz in (-4, 4)]
            if any(h is None or h > 1.5 for h in heights):
                blocked.append(((x, z), heights))
    assert not blocked, f"open tiles with something on them: {blocked}"


def walk_steps(start, goals):
    """Breadth-first steps from start to each goal over LAYOUT_ROWS' open tiles."""
    seen, todo, steps = {start: 0}, [start], {}
    while todo:
        x, z = todo.pop(0)
        for nx, nz in ((x + 1, z), (x - 1, z), (x, z + 1), (x, z - 1)):
            if (nx, nz) not in seen and 0 <= nz < len(LAYOUT_ROWS) and 0 <= nx < len(LAYOUT_ROWS[nz]) \
                    and LAYOUT_ROWS[nz][nx] == ".":
                seen[(nx, nz)] = seen[(x, z)] + 1
                todo.append((nx, nz))
    for name, goal in goals.items():
        assert goal in seen, f"{name} stand {goal} is not reachable from the mat"
        steps[name] = seen[goal]
    return steps


# The stands the app uses (LoungeSpot.all), to record each walk from the mat.
STANDS = {"nurse": (15, 6), "pc": (17, 6), "trade": (7, 6), "battle": (11, 6), "tv": (3, 4), "bpItems": (3, 6),
          "bpMachines": (3, 8), "shop": (16, 9), "drinks": (18, 6)}
MAT = (15, 11)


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
    # Every actor sheet ships: the D32 bystanders are the Lounge's guests, BFSW2 the BP clerks.
    for role, actor in manifest["actors"].items():
        (scenes / f"lounge-actor-{role}.png").write_bytes((args.art / actor["sheet"]).read_bytes())
    texture_files = set()
    check_door_animations(args.art, manifest)
    groups = build_room(args.art, manifest, light, scenes, texture_files)
    check_layout(groups)
    assert LAYOUT_ROWS[MAT[1]][MAT[0]] == "M"
    print("steps from the mat:", walk_steps(MAT, STANDS))
    meshes, materials = [], {}
    append_meshes(meshes, materials, groups, (256, 0, 256))
    write_scene(scenes, "1F", meshes, materials)
    gate, door, doors = link_doors(args.art, manifest, light, scenes, texture_files)
    for name, part in (("gate", gate), ("door", door)):
        meshes, materials = [], {}
        append_meshes(meshes, materials, part, (0, 0, 0))
        write_scene(scenes, name, meshes, materials)
    heal = heal_machine(args.art, manifest, light, scenes, texture_files)
    (scenes / "lounge-heal.json").write_text(json.dumps(heal, indent=1) + "\n")
    exit_arrow(args.art / manifest["exitArrow"]["model"], scenes)
    shadow(args.art / manifest["shadow"]["model"], scenes)
    # The link room's floor is one flat BDHC plate at 0, so every tile stands at 0.
    rows = list(LAYOUT_ROWS)
    layout = dict(source="scripts/convert-hgss-lounge-scenes.py", tileSize=16,
                  floors={"1F": dict(rows=rows, heights=[[0] * len(row) for row in rows])}, doors=doors)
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

"""Original geometric pixel artwork for the public source snapshot (MIT)."""
import json
import struct
import zlib


INK = (24, 39, 54, 255)
CREAM = (253, 241, 192, 255)
PALETTES = [
    ((53, 194, 162, 255), (39, 124, 132, 255)),
    ((245, 151, 88, 255), (184, 76, 95, 255)),
    ((104, 175, 246, 255), (72, 105, 189, 255)),
    ((227, 188, 91, 255), (156, 109, 73, 255)),
    ((174, 142, 234, 255), (100, 86, 160, 255)),
    ((217, 126, 167, 255), (148, 69, 112, 255)),
]


class Canvas:
    def __init__(self, width, height):
        self.width, self.height = width, height
        self.rows = [bytearray(width * 4) for _ in range(height)]

    def rect(self, x, y, width, height, color):
        pixel = bytes(color)
        for row in self.rows[y:y + height]:
            row[x * 4:(x + width) * 4] = pixel * width

    def ellipse(self, x, y, width, height, color):
        for row in range(height):
            for col in range(width):
                if ((2 * col + 1 - width) / width) ** 2 + ((2 * row + 1 - height) / height) ** 2 <= 1:
                    self.rect(x + col, y + row, 1, 1, color)

    def png(self, scale=1):
        def chunk(tag, body):
            return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

        rows = []
        for row in self.rows:
            scaled = b"".join(row[x:x + 4] * scale for x in range(0, len(row), 4))
            rows.extend([b"\0" + scaled] * scale)
        header = struct.pack(">IIBBBBB", self.width * scale, self.height * scale, 8, 6, 0, 0, 0)
        return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")


def pet(number, back=False):
    # Signal-shaped desktop companions with modular bodies, antennas and a screen.
    art = Canvas(32, 32)
    main, shade = PALETTES[(number - 1) % len(PALETTES)]
    offset = 1 + number % 5
    art.rect(8, 27, 5, 3, INK)
    art.rect(19, 27, 5, 3, INK)
    art.rect(5, 13, 22, 12, INK)
    art.rect(7, 10, 18, 18, INK)
    art.rect(8, 12, 16, 13, main)
    art.rect(9, 23, 14, 3, shade)
    art.rect(10 + offset, 6, 2, 5, INK)
    art.rect(9 + offset, 4, 4, 3, main)
    if number % 2 == 0:
        art.rect(20, 6, 2, 4, INK)
        art.rect(19, 4, 4, 2, main)
    art.rect(10, 15, 12, 7, shade if back else INK)
    if back:
        for x in (12, 15, 18):
            art.rect(x, 17, 1, 3, main)
    else:
        art.rect(12, 17, 2, 2 + number % 2, CREAM)
        art.rect(18, 17, 2, 2 + number % 2, CREAM)
    return art


def item(name, index):
    art = Canvas(24, 24)
    main, shade = PALETTES[index % len(PALETTES)]
    if name.endswith("-ball"):
        # Square capsule with a recessed charge indicator.
        art.rect(5, 5, 14, 14, INK)
        art.rect(7, 3, 10, 18, INK)
        art.rect(7, 6, 10, 12, shade)
        art.rect(8, 7, 8, 4, main)
        art.rect(10, 13, 4, 3, CREAM)
    else:
        art.rect(8, 3, 8, 5, INK)
        art.rect(6, 8, 12, 12, INK)
        art.rect(8, 9, 8, 9, main)
        art.rect(10, 11, 4, 5, shade)
        art.rect(11, 12, 2, 3, CREAM)
    return art


def panels(width, height, variant=0, paper=False):
    art = Canvas(width, height)
    main, shade = PALETTES[variant % len(PALETTES)]
    art.rect(0, 0, width, height, INK)
    art.rect(1, 1, width - 2, height - 2, shade)
    fill = (224, 236, 228, 255) if paper else (44, 71, 85, 255)
    art.rect(2, 2, width - 4, height - 4, fill)
    art.rect(3, 3, min(width - 6, 11), 2, main)
    return art


def write(root, path, data):
    target = root / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)


def generate(root):
    mac = "apps/macos/Projects/App/Resources/"
    web = "apps/web/public/sprites/"
    for number in range(1, 252):
        front = pet(number)
        write(root, f"{mac}PokemonSprites/{number}.png", front.png(2))
        frame = {"frames": [{"frame": {"x": 0, "y": 0, "w": 64, "h": 64}}]}
        write(root, f"{mac}PokemonSprites/{number}.json", json.dumps(frame).encode())
        write(root, f"{mac}PokemonMenuIcons/menu-{number}.png", front.png())
        write(root, f"{mac}BattleSprites/hgss-front-{number:03}.png", front.png(2))
        write(root, f"{mac}BattleSprites/hgss-back-{number:03}.png", pet(number, back=True).png(2))
    for number in (1, 4, 7, 25, 133, 143):
        write(root, f"{web}{number:03}.png", pet(number).png(2))

    items = ("antidote awakening burn-heal ether full-heal great-ball hyper-potion ice-heal max-ether "
             "max-potion paralyze-heal poke-ball potion pp-up revival-herb revive super-potion ultra-ball heart-scale "
             "fire-stone water-stone thunder-stone leaf-stone moon-stone "
             "hp-up protein iron calcium zinc carbos focus-sash focus-band choice-band choice-scarf scope-lens "
             "muscle-band bright-powder white-herb power-herb toxic-orb flame-orb leftovers life-orb choice-specs "
             "expert-belt quick-claw shell-bell wise-glasses mental-herb cheri-berry chesto-berry pecha-berry "
             "rawst-berry aspear-berry leppa-berry oran-berry lum-berry sitrus-berry exp-share "
             "metal-coat kings-rock dragon-scale up-grade sun-stone").split()
    for index, name in enumerate(items):
        art = item(name, index)
        write(root, f"{mac}ItemSprites/item-{name}.png", art.png())
        if name in {"full-heal", "great-ball", "poke-ball", "potion", "super-potion", "ultra-ball"}:
            write(root, f"{web}{name}.png", art.png())
        if name.endswith("-ball"):
            ball = {"poke-ball": "pokeBall", "great-ball": "greatBall", "ultra-ball": "ultraBall"}[name]
            for frame in range(10):
                cell = item(name, index)
                if frame % 3 == 1:
                    cell.rect(10, 13, 4, 3, PALETTES[index % len(PALETTES)][0])
                write(root, f"{mac}CaptureBalls/capture-{ball}-{frame:02}.png", cell.png())

    for index, name in enumerate(("boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth")):
        write(root, f"{mac}TrainerSprites/{name}.png", pet(index + 9).png(2))
        badge = Canvas(20, 20)
        badge.ellipse(2, 2, 16, 16, INK)
        badge.ellipse(4, 4, 12, 12, PALETTES[index % len(PALETTES)][0])
        badge.rect(8, 7, 4, 6, CREAM)
        write(root, f"{mac}MenuUIIcons/gym-badge-{name}.png", badge.png())
    for index, name in enumerate(("account", "bag", "battle", "pokemon", "store", "options", "storage", "trade", "badges")):
        tile = panels(40, 32, index)
        tile.rect(15, 10, 10, 12, PALETTES[index % len(PALETTES)][0])
        tile.rect(18, 13, 4, 6, INK)
        write(root, f"{mac}MenuUIIcons/hgss-menu-{name}.png", tile.png())

    party = {"background": (256, 192), "empty": (128, 48), "lead": (128, 48),
             "lead-selected": (128, 48), "member": (128, 48), "member-selected": (128, 48)}
    for name, (width, height) in party.items():
        write(root, f"{mac}PartyUI/party-{name}.png", panels(width, height, 2 if name.endswith("selected") else 0, paper=True).png())

    write(root, f"{mac}PartyUI/party-ball.png", item("poke-ball", 0).png())
    glyphs = (
        "111101101101111", "010110010010111", "111001111100111", "111001111001111",
        "101101111001001", "111100111001111", "111100111101111", "111001010010010",
        "111101111101111", "111101111001111",
    )
    for number, glyph in enumerate(glyphs):
        digit = Canvas(8, 8)
        for index, value in enumerate(glyph):
            if value == "1":
                digit.rect(2 + index % 3, 1 + index // 3, 1, 1, INK)
        write(root, f"{mac}PartyUI/party-number-{number}.png", digit.png())
    slash = Canvas(8, 8)
    for y in range(1, 6):
        slash.rect(6 - y, y, 1, 1, INK)
    write(root, f"{mac}PartyUI/party-number-slash.png", slash.png())
    level = Canvas(16, 8)
    level.rect(2, 1, 1, 5, INK)
    level.rect(2, 5, 4, 1, INK)
    level.rect(7, 3, 1, 2, INK)
    level.rect(9, 3, 1, 2, INK)
    level.rect(8, 5, 1, 1, INK)
    level.rect(12, 5, 1, 1, INK)
    write(root, f"{mac}PartyUI/party-number-level.png", level.png())

    notice = Canvas(12, 16)
    notice.rect(4, 1, 4, 9, CREAM)
    notice.rect(4, 12, 4, 3, CREAM)
    write(root, f"{mac}MenuUIIcons/hgss-field-exclamation.png", notice.png())

    field = Canvas(512, 256)
    for y in range(256):
        band = min(8, y // 18)
        field.rect(0, y, 512, 1, (24 + 3 * band, 57 + 5 * band, 83 + 2 * band, 255))
    for x, y in ((31, 50), (118, 29), (188, 57), (242, 43), (305, 33), (400, 51), (478, 25)):
        field.rect(x, y, 2, 2, CREAM)
    field.ellipse(10, 130, 112, 28, (49, 129, 127, 255))
    field.ellipse(143, 83, 102, 23, (60, 153, 138, 255))
    write(root, f"{mac}HGSSBattlefieldArtwork/battlefield-general-0.png", field.png())
    for side, width, height in (("player", 256, 32), ("opponent", 128, 64)):
        platform = Canvas(width, height)
        platform.ellipse(width // 4, height // 2, width // 2, 12, (62, 156, 139, 255))
        write(root, f"{mac}HGSSBattlefieldArtwork/platform-grass-{side}-0.png", platform.png())

    icon = panels(32, 32, 0)
    icon.rect(7, 9, 18, 14, INK)
    icon.rect(10, 13, 3, 5, PALETTES[0][0])
    icon.rect(19, 13, 3, 5, PALETTES[0][0])
    icon.rect(12, 25, 8, 2, CREAM)
    elements = []
    for kind, scale in ((b"icp5", 1), (b"ic07", 4), (b"ic08", 8), (b"ic09", 16), (b"ic10", 32)):
        png = icon.png(scale)
        elements.append(kind + struct.pack(">I", len(png) + 8) + png)
    body = b"".join(elements)
    for name in ("AppIcon", "AppIcon-Debug"):
        write(root, f"{mac}{name}.icns", b"icns" + struct.pack(">I", len(body) + 8) + body)
    write(root, "docs/design/assets/app-icon/pixel-pokeball-v1.png", icon.png(8))

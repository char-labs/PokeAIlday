#!/usr/bin/env python3
"""Writes apps/windows/target/icon/app.ico from the macOS AppIcon.icns for build.rs to embed.

Windows app icons are the object's own silhouette without a backplate, so the macOS rounded-square plate is cut
away: everything outside the ball's dark outline, flood-filled from the corner, becomes transparent. The ball is
then centred with a 1/15 margin and drawn at the sizes the shell asks for (16…48 for the taskbar, tray and
notification header at 100…300 %, 256 for Explorer). Needs macOS `sips` and Pillow.
"""
import collections
import pathlib
import subprocess
import sys
import tempfile

from PIL import Image

root = pathlib.Path(__file__).resolve().parents[3]
source = root / "private-assets/apps/macos/Projects/App/Resources/AppIcon.icns"
output = root / "apps/windows/target/icon/app.ico"
SIZES = [16, 20, 24, 32, 40, 48, 64, 256]

if not source.exists():
    sys.exit(f"skip: {source} is missing")
with tempfile.TemporaryDirectory() as folder:
    big = pathlib.Path(folder) / "big.png"
    subprocess.run(["sips", "-s", "format", "png", "-z", "1024", "1024", str(source), "--out", str(big)],
                   check=True, capture_output=True)
    image = Image.open(big).convert("RGBA")

width, height = image.size
pixels = image.load()


def outline(p):
    return p[3] > 0 and (p[0] + p[1] + p[2]) / 3 < 90


seen = bytearray(width * height)
queue = collections.deque([(0, 0)])
seen[0] = 1
while queue:
    x, y = queue.popleft()
    pixels[x, y] = (0, 0, 0, 0)
    for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
        if 0 <= nx < width and 0 <= ny < height and not seen[ny * width + nx]:
            seen[ny * width + nx] = 1
            if not outline(pixels[nx, ny]):
                queue.append((nx, ny))

ball = image.crop(image.getbbox())
side = max(ball.size)
pad = round(side / 15)
square = Image.new("RGBA", (side + 2 * pad, side + 2 * pad))
square.alpha_composite(ball, (pad + (side - ball.size[0]) // 2, pad + (side - ball.size[1]) // 2))
output.parent.mkdir(parents=True, exist_ok=True)
square.save(output, sizes=[(n, n) for n in SIZES])
print(output)

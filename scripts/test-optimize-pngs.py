#!/usr/bin/env python3
import importlib.util
import io
import unittest
from pathlib import Path

from PIL import Image

SPEC = importlib.util.spec_from_file_location("optimize_pngs", Path(__file__).with_name("optimize-pngs.py"))
optimize = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(optimize)


def png(image: Image.Image, **options) -> bytes:
    output = io.BytesIO()
    image.save(output, "PNG", **options)
    return output.getvalue()


def sprite() -> Image.Image:
    image = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    for x in range(64):
        for y in range(0, 64, 2):
            image.putpixel((x, y), (x * 4, 80, 160, 255 if x % 3 else 128))
    return image


class OptimizePngTests(unittest.TestCase):
    def test_keeps_every_pixel_and_alpha(self):
        original = png(sprite(), compress_level=0)
        smaller = optimize.optimized(original)
        self.assertLess(len(smaller), len(original))
        self.assertEqual(Image.open(io.BytesIO(smaller)).convert("RGBA").tobytes(), sprite().tobytes())

    def test_leaves_animated_png_alone(self):
        frames = [sprite(), sprite().rotate(90)]
        animated = png(frames[0], save_all=True, append_images=frames[1:], compress_level=0)
        self.assertIsNone(optimize.optimized(animated))

    def test_keeps_colour_chunks(self):
        original = png(sprite(), compress_level=0, icc_profile=b"profile")
        smaller = optimize.optimized(original)
        self.assertEqual(Image.open(io.BytesIO(smaller)).info.get("icc_profile"), b"profile")
        self.assertEqual([chunk for kind, chunk in optimize.chunks(smaller) if kind == b"iCCP"],
                         [chunk for kind, chunk in optimize.chunks(original) if kind == b"iCCP"])

    def test_keeps_an_already_small_file(self):
        self.assertIsNone(optimize.optimized(optimize.optimized(png(sprite(), compress_level=0))))


if __name__ == "__main__":
    unittest.main()

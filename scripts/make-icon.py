#!/usr/bin/env python3
"""Generate the original WaitPet app icon (macOS .icns) with Pillow + iconutil.

No external assets, no embedded scripts or fonts: a rounded-square gradient tile
with the same little whale mascot the app draws in its pet window.
"""
import os
import subprocess
import tempfile
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_PNG = os.path.join(ROOT, "Resources", "AppIcon.png")
OUT_ICNS = os.path.join(ROOT, "Resources", "AppIcon.icns")
S = 2048  # supersampled canvas; final master is 1024


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def main():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Soft shadow under the squircle.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle((150, 190, S - 150, S - 90), radius=470, fill=(24, 44, 96, 120))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(70)))

    # Gradient rounded-square tile.
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = tile.load()
    top, bottom = (150, 205, 248), (67, 100, 205)
    for y in range(S):
        c = lerp(top, bottom, min(1.0, max(0.0, y / (S - 1))))
        for x in range(S):
            px[x, y] = c + (255,)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((128, 128, S - 128, S - 128), radius=460, fill=255)
    img.paste(tile, (0, 0), mask)
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle((128, 128, S - 128, S - 128), radius=460, outline=(255, 255, 255, 90), width=10)

    # Whale: deep-blue rounded body, small tail fin and spout tuft.
    body = (48, 82, 178, 255)
    draw.rounded_rectangle((520, 700, 1560, 1420), radius=330, fill=body)
    draw.polygon([(560, 1080), (330, 900), (350, 1290)], fill=body)  # tail fin
    draw.ellipse((980, 560, 1120, 760), fill=body)  # spout tuft
    draw.ellipse((1060, 500, 1160, 690), fill=body)

    # Subtle belly sheen composited as a real translucent layer.
    sheen = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).ellipse((760, 1240, 1320, 1390), fill=(255, 255, 255, 34))
    img.alpha_composite(sheen)
    draw = ImageDraw.Draw(img)

    # Eyes and smile.
    for cx in (820, 1220):
        draw.ellipse((cx - 78, 900, cx + 78, 1056), fill=(255, 255, 255, 255))
        draw.ellipse((cx - 28, 948, cx + 28, 1004), fill=(30, 42, 86, 255))
    draw.arc((900, 1090, 1140, 1290), start=20, end=160, fill=(255, 255, 255, 255), width=20)

    # A few bubbles, restrained palette, no text.
    for (cx, cy, r, a) in [(1500, 620, 34, 150), (1600, 760, 20, 110), (1460, 500, 16, 90)]:
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(255, 255, 255, a), width=8)

    master = img.resize((1024, 1024), Image.LANCZOS)
    master.save(OUT_PNG)

    sizes = [16, 32, 64, 128, 256, 512, 1024]
    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.makedirs(iconset)
        for size in sizes:
            master.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}.png"))
            if size <= 512:
                master.resize((size * 2, size * 2), Image.LANCZOS).save(
                    os.path.join(iconset, f"icon_{size}x{size}@2x.png"))
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", OUT_ICNS], check=True)
    print("Wrote", OUT_PNG, "and", OUT_ICNS)


if __name__ == "__main__":
    main()

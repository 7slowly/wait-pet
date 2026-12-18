#!/usr/bin/env python3
"""Generate the WaitPet app icon (macOS .icns) from the whale-girl character sheet.

Source: Resources/whale-girl-source.png, cropped from sheets/01-chibi-character-sheet.png
in the "DeepSeek 鲸鱼娘 · 角色图集" gallery (https://iphsiibl.github.io/deepseek-whale-girl-gallery/),
CC BY-NC-SA 4.0. The icon keeps the character recognizable at 16px: blue hair,
white maid headdress, whale-fin ears, ahoge, apron whale and whale tail.
"""
import os
import subprocess
import tempfile
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Resources", "whale-girl-source.png")
OUT_PNG = os.path.join(ROOT, "Resources", "AppIcon.png")
OUT_ICNS = os.path.join(ROOT, "Resources", "AppIcon.icns")
S = 2048  # supersampled; final master is 1024


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def cutout(src):
    """Remove only the near-white background connected to the image edges.

    A plain color key would also erase the white maid headdress and apron,
    so flood fill from the borders instead.
    """
    from collections import deque
    src = src.convert("RGBA")
    w, h = src.size
    px = src.load()
    near = bytearray(w * h)
    for y in range(h):
        for x in range(w):
            r, g, b, _ = px[x, y]
            near[y * w + x] = 1 if (min(r, g, b) > 225 and max(r, g, b) - min(r, g, b) < 28) else 0
    queue = deque()
    for x in range(w):
        queue.append((x, 0)); queue.append((x, h - 1))
    for y in range(h):
        queue.append((0, y)); queue.append((w - 1, y))
    seen = bytearray(w * h)
    while queue:
        x, y = queue.popleft()
        k = y * w + x
        if seen[k] or not near[k]:
            continue
        seen[k] = 1
        px[x, y] = (px[x, y][0], px[x, y][1], px[x, y][2], 0)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h:
                nk = ny * w + nx
                if not seen[nk] and near[nk]:
                    queue.append((nx, ny))
    alpha = src.getchannel("A").filter(ImageFilter.GaussianBlur(0.8))
    src.putalpha(alpha)
    return src


def main():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Soft shadow under the squircle.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((150, 190, S - 150, S - 90), radius=470, fill=(6, 16, 40, 150))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(70)))

    # Deep-blue gradient tile (gallery theme colors #122a4f -> #0a1428).
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = tile.load()
    top, bottom = (36, 84, 150), (10, 20, 40)
    for y in range(S):
        c = lerp(top, bottom, min(1.0, max(0.0, y / (S - 1))))
        for x in range(S):
            px[x, y] = c + (255,)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((128, 128, S - 128, S - 128), radius=460, fill=255)
    img.paste(tile, (0, 0), mask)

    # Cyan halo behind the character for contrast against blue hair.
    halo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(halo)
    hd.ellipse((420, 300, S - 420, S - 300), fill=(95, 200, 255, 60))
    halo = halo.filter(ImageFilter.GaussianBlur(150))
    halo.putalpha(ImageChops.multiply(halo.getchannel("A"), mask))
    img.alpha_composite(halo)

    # Character, scaled to the squircle with a comfortable margin.
    char = cutout(Image.open(SOURCE))
    target_h = 1480
    target_w = int(char.width * target_h / char.height)
    char = char.resize((target_w, target_h), Image.LANCZOS)
    img.alpha_composite(char, ((S - target_w) // 2, (S - target_h) // 2 + 60))

    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle((128, 128, S - 128, S - 128), radius=460, outline=(180, 220, 255, 110), width=10)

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

# -*- coding: utf-8 -*-
"""生成 iOS App 图标（1024x1024，不透明，无 alpha）。"""
import argparse
import os

from PIL import Image, ImageDraw, ImageFilter

S = 1024
SS = 4
N = S * SS

BAR_COUNT = 10
HEIGHTS = [0.30, 0.52, 0.80, 0.62, 1.00, 0.86, 0.96, 0.58, 0.72, 0.42]

CYAN = (34, 211, 238)
VIOLET = (167, 139, 250)
DEEP_TOP = (8, 14, 38)
DEEP_BOT = (28, 22, 88)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (1, size))
    d = ImageDraw.Draw(img)
    for y in range(size):
        d.point((0, y), lerp(top, bottom, y / max(1, size - 1)))
    return img.resize((size, size), Image.BILINEAR)


def build():
    base = vertical_gradient(N, DEEP_TOP, DEEP_BOT).convert("RGB")

    glow = Image.new("RGB", (N, N), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    r1 = int(N * 0.62)
    gd.ellipse([int(-N * 0.18), int(-N * 0.22), int(-N * 0.18) + r1, int(-N * 0.22) + r1],
               fill=(10, 60, 78))
    r2 = int(N * 0.70)
    gd.ellipse([N - r2 + int(N * 0.10), N - r2 + int(N * 0.12), N + int(N * 0.10), N + int(N * 0.12)],
               fill=(40, 24, 78))
    base = Image.blend(base, Image.eval(glow, lambda v: min(255, int(v * 1.6))), 0.35)

    total_w = 0.78 * N
    gap = total_w / (BAR_COUNT + (BAR_COUNT - 1) * 0.30)
    bw = gap * 0.80
    gap = (total_w - bw * BAR_COUNT) / (BAR_COUNT - 1)
    x0 = (N - total_w) / 2.0
    max_h = 0.52 * N
    center_y = N / 2.0

    bars = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bars)
    for i in range(BAR_COUNT):
        h = max_h * HEIGHTS[i]
        left = x0 + i * (bw + gap)
        top = center_y - h / 2.0
        bd.rounded_rectangle([left, top, left + bw, top + h], radius=bw / 2.0, fill=(255, 255, 255, 255))

    halo_colored = Image.new("RGB", (N, N), (0, 0, 0))
    hc = ImageDraw.Draw(halo_colored)
    for i in range(BAR_COUNT):
        c = lerp(CYAN, VIOLET, i / (BAR_COUNT - 1))
        h = max_h * HEIGHTS[i]
        left = x0 + i * (bw + gap)
        top = center_y - h / 2.0
        hc.rounded_rectangle([left - bw, top - bw, left + bw * 2, center_y + h / 2.0 + bw],
                             radius=bw, fill=c)
    halo_colored = halo_colored.filter(ImageFilter.GaussianBlur(int(N * 0.030)))
    blurred_bar = bars.filter(ImageFilter.GaussianBlur(int(N * 0.022)))
    mask = blurred_bar.split()[3].point(lambda v: int(v * 0.55))
    base = Image.composite(halo_colored, base, mask)

    for i in range(BAR_COUNT):
        c = lerp(CYAN, VIOLET, i / (BAR_COUNT - 1))
        h = max_h * HEIGHTS[i]
        left = x0 + i * (bw + gap)
        top = center_y - h / 2.0
        bar_layer = Image.new("RGB", (N, N), (0, 0, 0))
        dstrip = ImageDraw.Draw(bar_layer)
        for yy in range(int(top), int(top + h) + 1):
            t = (yy - top) / max(1.0, h)
            ccol = lerp(tuple(min(255, int(v * 1.18)) for v in c), c, t)
            dstrip.line([(0, yy), (N, yy)], fill=ccol)
        bmask = Image.new("L", (N, N), 0)
        mb = ImageDraw.Draw(bmask)
        mb.rounded_rectangle([left, top, left + bw, top + h], radius=bw / 2.0, fill=255)
        base = Image.composite(bar_layer, base, bmask)

    grid = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    gdr = ImageDraw.Draw(grid)
    step = N // 16
    for k in range(1, 16):
        gdr.line([(0, k * step), (N, k * step)], fill=(255, 255, 255, 10), width=max(1, SS))
    base = Image.alpha_composite(base.convert("RGBA"), grid).convert("RGB")

    return base.resize((S, S), Image.LANCZOS)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default_out = os.path.join(os.path.dirname(here), "Assets.xcassets",
                               "AppIcon.appiconset", "Icon-1024.png")
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=default_out)
    args = ap.parse_args()

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    img = build()
    img.save(args.out, "PNG", optimize=True)
    print("icon written:", args.out, img.size)


if __name__ == "__main__":
    main()

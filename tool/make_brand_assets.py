"""Draws the WanoMaps mark (vector geometry, see lib/app/brand.dart) into the Android launcher icons
and splash images. Run from the repo root: python tool/make_brand_assets.py"""
import os
import numpy as np
from PIL import Image

GOLD = (217, 164, 65)
DARK = (26, 26, 26)
# mark geometry in its design units: x 100..490, y 145..440
X0, Y0, MW, MH = 100.0, 145.0, 390.0, 295.0


def mark_mask(size_px, box):
    """Anti-aliased mask (0..1) of the mark fitted into box=(x, y, w) of a size_px square."""
    ss = 4
    n = size_px * ss
    bx, by, bw = box
    k = bw / MW
    xs = (np.arange(n) + 0.5) / ss
    X, Y = np.meshgrid(xs, xs)
    X = (X - bx) / k + X0
    Y = (Y - by) / k + Y0

    def quad(x, x0, y0, cy, x2, y2):
        t = (x - x0) / (x2 - x0)
        return (1 - t) ** 2 * y0 + 2 * (1 - t) * t * cy + t ** 2 * y2

    top = quad(X, 113, 145, 239, 475, 145)
    e1 = ((X - 294) / 201) ** 2 + ((Y - 470) / 142) ** 2 <= 1
    bot = quad(X, 100, 435, 371, 490, 435)
    dome = e1 & (Y <= bot)
    e2 = ((X - 294) / 223) ** 2 + ((Y - 470) / 164) ** 2 <= 1
    gate = (X >= 113) & (X <= 475) & (Y >= top) & (Y <= 440) & ~((X > 187) & (X < 402) & (Y > 232)) & ~e2
    m = (dome | gate).astype(np.float32)
    return m.reshape(size_px, ss, size_px, ss).mean(axis=(1, 3))


def compose(size, mark_w, bg, fg, round_corners=False):
    m = mark_mask(size, ((size - mark_w) / 2, (size - mark_w * MH / MW) / 2 + mark_w * 0.02, mark_w))
    img = np.zeros((size, size, 4), np.float32)
    if bg is not None:
        img[..., :3] = bg
        img[..., 3] = 255
    for c in range(3):
        img[..., c] = img[..., c] * (1 - m) + fg[c] * m
    img[..., 3] = np.maximum(img[..., 3], m * 255)
    out = Image.fromarray(img.clip(0, 255).astype(np.uint8), 'RGBA')
    if round_corners and bg is not None:
        r = Image.new('L', (size * 4, size * 4), 0)
        from PIL import ImageDraw
        ImageDraw.Draw(r).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=size * 4 * 0.22, fill=255)
        out.putalpha(r.resize((size, size), Image.LANCZOS))
    return out


res = 'android/app/src/main/res'
dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
for d, f in dens.items():
    os.makedirs(f'{res}/mipmap-{d}', exist_ok=True)
    s = round(48 * f)
    compose(s, s * 0.62, DARK, GOLD, round_corners=True).save(f'{res}/mipmap-{d}/ic_launcher.png')
    a = round(108 * f)  # adaptive icon foreground: mark inside the 66 dp safe zone
    compose(a, a * 0.50, None, GOLD).save(f'{res}/mipmap-{d}/ic_launcher_foreground.png')
    # Android 12+ splash icon (shown in a 160 dp circle-masked area; keep the mark in the inner 2/3)
    p = round(288 * f)
    os.makedirs(f'{res}/drawable-{d}', exist_ok=True)
    compose(p, p * 0.42, None, GOLD).save(f'{res}/drawable-{d}/splash_mark.png')

os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/brand_dark"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
os.makedirs('assets/brand', exist_ok=True)
compose(1024, 1024 * 0.62, DARK, GOLD).save('assets/brand/icon_1024.png')
# watermark on printed maps: the gold mark alone, trimmed to its outline
wm = compose(320, 300, None, GOLD)
wm.crop(wm.getbbox()).save('assets/brand/mark_gold.png')
print('ok')

#!/usr/bin/env python3
"""Draws Stroll's app icon (light, dark and tinted versions) at 1024 x 1024: a winding dotted
walking path to a map pin, on a park-green background."""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
OUT = sys.argv[1] if len(sys.argv) > 1 else "App/Assets.xcassets/AppIcon.appiconset"


def gradient(top, bottom):
    img = Image.new("RGB", (S, S))
    d = ImageDraw.Draw(img)
    for y in range(S):
        t = y / (S - 1)
        d.line([(0, y), (S, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return img


def path_points():
    p0, p1, p2, p3 = (300, 790), (760, 800), (250, 470), (690, 470)
    pts = []
    for i in range(400):
        t = i / 399
        u = 1 - t
        x = u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def pin(d, cx, cy, r, fill, hole):
    top = cy - r * 2.6
    d.ellipse([cx - r, top - r, cx + r, top + r], fill=fill)
    d.polygon([(cx - r * 0.86, top + r * 0.5), (cx + r * 0.86, top + r * 0.5), (cx, cy)], fill=fill)
    hr = r * 0.42
    d.ellipse([cx - hr, top - hr, cx + hr, top + hr], fill=hole)


def artwork(ink, accent, bg_hole, glow=False):
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    pts = path_points()
    dist, last, dots = 0, pts[0], [pts[0]]
    for p in pts[1:]:
        dist += math.dist(p, last)
        last = p
        if dist >= 60:
            dots.append(p)
            dist = 0
    for x, y in dots[2:-1]:
        d.ellipse([x - 19, y - 19, x + 19, y + 19], fill=ink + (255,))
    sx, sy = pts[0]
    d.ellipse([sx - 46, sy - 46, sx + 46, sy + 46], fill=ink + (255,))
    d.ellipse([sx - 22, sy - 22, sx + 22, sy + 22], fill=bg_hole + (255,))
    ex, ey = pts[-1]
    pin(d, ex, ey + 10, 84, accent + (255,), bg_hole + (255,))
    if glow:
        g = layer.filter(ImageFilter.GaussianBlur(30))
        out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        out.alpha_composite(g)
        out.alpha_composite(layer)
        return out
    return layer


def make(name, top, bottom, ink, accent, hole, glow=False):
    bg = gradient(top, bottom).convert("RGBA")
    bg.alpha_composite(artwork(ink, accent, hole, glow))
    bg.convert("RGB").save(f"{OUT}/{name}.png")


make("icon-light", (40, 170, 120), (14, 104, 74), (255, 255, 255), (255, 186, 73), (22, 120, 86))
make("icon-dark", (30, 44, 38), (8, 14, 12), (226, 244, 236), (255, 186, 73), (16, 26, 22), glow=True)
make("icon-tinted", (24, 24, 24), (0, 0, 0), (235, 235, 235), (170, 170, 170), (12, 12, 12))
print("Icons written to", OUT)

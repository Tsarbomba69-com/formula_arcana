#!/usr/bin/env python3
"""Generates the prototype cursor sprites in assets/cursors/.

Each cursor is drawn from signed-distance shapes (anti-aliased fills, strokes
and glows) and written as a 128x128 RGBA PNG. Standard library only, so it
runs anywhere Python 3 does:

    python3 scripts/make_cursors.py                 # all cursors
    python3 scripts/make_cursors.py crystal staff   # just these
    python3 scripts/make_cursors.py --preview sheet.png   # plus a contact sheet

The PNGs are committed: the game never runs this. To use hand-made art
instead, overwrite a PNG (any square size) and, if its tip moved, update the
hotspot in CURSORS (src/features/cursor.odin). This script prints each
cursor's hotspot as a fraction of the image, the form CURSORS expects.
"""

import math
import os
import struct
import sys
import zlib

SIZE = 128
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "cursors")

# Palette, taken from the game's UI colours (gameplay_view.odin, main_menu.odin).
INK = (5, 12, 18)  # outlines: keeps every cursor readable on light and dark
NAVY = (10, 28, 38)
TEAL = (72, 214, 204)
TEAL_SOFT = (126, 226, 216)
TEAL_DIM = (24, 112, 118)
CYAN = (77, 216, 232)
ICE = (214, 252, 248)
WHITE = (255, 255, 255)
BRASS = (214, 168, 90)
BRASS_LT = (250, 222, 150)
BRASS_DK = (128, 88, 40)
STEEL = (186, 202, 210)
STEEL_DK = (84, 100, 112)
WOOD = (112, 72, 44)
WOOD_DK = (60, 36, 22)
LEATHER = (74, 42, 34)
AMBER = (232, 152, 92)


# ---------------------------------------------------------------- canvas


class Canvas:
    """Premultiplied RGBA floats in 0..1, composited with 'over'."""

    def __init__(self, w=SIZE, h=SIZE):
        self.w, self.h = w, h
        self.px = [[0.0, 0.0, 0.0, 0.0] for _ in range(w * h)]

    def paint(self, shape, color, alpha=1.0, mode="fill", width=0.0, glow=0.0, offset=(0, 0)):
        """Draws a shape.

        mode: fill   solid inside, 1px anti-aliased edge
              stroke a line of `width` centred on the edge
              glow   soft falloff of radius `glow` outside (inside is solid)
        color: an (r, g, b) tuple or a function (x, y) -> (r, g, b).
        """
        margin = width + glow * 4 + 2
        x0, y0, x1, y1 = shape.bbox
        ox, oy = offset
        xs = range(max(0, int(x0 - margin + ox)), min(self.w, int(x1 + margin + ox) + 1))
        ys = range(max(0, int(y0 - margin + oy)), min(self.h, int(y1 + margin + oy) + 1))
        for y in ys:
            for x in xs:
                px, py = x + 0.5 - ox, y + 0.5 - oy
                d = shape.d(px, py)
                if mode == "fill":
                    cov = 0.5 - d
                elif mode == "stroke":
                    cov = 0.5 - (abs(d) - width / 2)
                else:
                    cov = 1.0 if d <= 0 else math.exp(-d / glow) * 0.9
                if cov <= 0:
                    continue
                a = min(cov, 1.0) * alpha
                r, g, b = color(px, py) if callable(color) else color
                p = self.px[y * self.w + x]
                k = 1 - a
                p[0] = r / 255 * a + p[0] * k
                p[1] = g / 255 * a + p[1] * k
                p[2] = b / 255 * a + p[2] * k
                p[3] = a + p[3] * k

    def downscale(self, factor):
        """Box-filtered copy at 1/factor size (for the preview sheet)."""
        out = Canvas(self.w // factor, self.h // factor)
        n = factor * factor
        for y in range(out.h):
            for x in range(out.w):
                acc = [0.0] * 4
                for dy in range(factor):
                    for dx in range(factor):
                        p = self.px[(y * factor + dy) * self.w + x * factor + dx]
                        for i in range(4):
                            acc[i] += p[i]
                out.px[y * out.w + x] = [v / n for v in acc]
        return out

    def write_png(self, path):
        rows = []
        for y in range(self.h):
            row = bytearray([0])  # filter: none
            for x in range(self.w):
                r, g, b, a = self.px[y * self.w + x]
                if a > 0:
                    r, g, b = r / a, g / a, b / a  # PNG stores straight alpha
                row += bytes(max(0, min(255, round(v * 255))) for v in (r, g, b, a))
            rows.append(bytes(row))

        def chunk(tag, data):
            body = tag + data
            return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

        header = struct.pack(">IIBBBBB", self.w, self.h, 8, 6, 0, 0, 0)
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
        png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
        with open(path, "wb") as f:
            f.write(png)


# ---------------------------------------------------------------- shapes


class Shape:
    def __init__(self, d, bbox):
        self.d, self.bbox = d, bbox

    def grow(self, r):
        """The shape inflated by r pixels (r < 0 shrinks it)."""
        x0, y0, x1, y1 = self.bbox
        return Shape(lambda x, y: self.d(x, y) - r, (x0 - r, y0 - r, x1 + r, y1 + r))


def _bbox(points, pad=0.0):
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    return (min(xs) - pad, min(ys) - pad, max(xs) + pad, max(ys) + pad)


def circle(c, r):
    cx, cy = c
    return Shape(lambda x, y: math.hypot(x - cx, y - cy) - r, (cx - r, cy - r, cx + r, cy + r))


def ring(c, r, width):
    cx, cy = c
    half = width / 2
    return Shape(
        lambda x, y: abs(math.hypot(x - cx, y - cy) - r) - half,
        (cx - r - half, cy - r - half, cx + r + half, cy + r + half),
    )


def _segment_distance(x, y, a, b):
    ax, ay = a
    ex, ey = b[0] - ax, b[1] - ay
    wx, wy = x - ax, y - ay
    ee = ex * ex + ey * ey
    t = 0.0 if ee == 0 else max(0.0, min(1.0, (wx * ex + wy * ey) / ee))
    return math.hypot(wx - ex * t, wy - ey * t)


def capsule(a, b, r, r2=None):
    """A segment with round ends; with r2 it tapers from radius r at a to r2 at b."""
    if r2 is None:
        return Shape(lambda x, y: _segment_distance(x, y, a, b) - r, _bbox([a, b], r))
    ax, ay = a
    ex, ey = b[0] - ax, b[1] - ay
    ee = ex * ex + ey * ey

    def d(x, y):
        wx, wy = x - ax, y - ay
        t = max(0.0, min(1.0, (wx * ex + wy * ey) / ee))
        return math.hypot(wx - ex * t, wy - ey * t) - (r + (r2 - r) * t)

    return Shape(d, _bbox([a, b], max(r, r2)))


def polygon(points):
    """Exact signed distance to a simple polygon (Inigo Quilez's method)."""
    pts = list(points)

    def d(x, y):
        best = float("inf")
        sign = 1.0
        j = len(pts) - 1
        for i in range(len(pts)):
            vi, vj = pts[i], pts[j]
            ex, ey = vj[0] - vi[0], vj[1] - vi[1]
            wx, wy = x - vi[0], y - vi[1]
            ee = ex * ex + ey * ey
            t = max(0.0, min(1.0, (wx * ex + wy * ey) / ee))
            bx, by = wx - ex * t, wy - ey * t
            best = min(best, bx * bx + by * by)
            c1, c2, c3 = y >= vi[1], y < vj[1], ex * wy > ey * wx
            if (c1 and c2 and c3) or not (c1 or c2 or c3):
                sign = -sign
            j = i
        return sign * math.sqrt(best)

    return Shape(d, _bbox(pts))


def union(*shapes):
    boxes = [s.bbox for s in shapes]
    return Shape(
        lambda x, y: min(s.d(x, y) for s in shapes),
        (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)),
    )


def star(c, outer, inner, points=4, turn=0.0):
    cx, cy = c
    pts = []
    for i in range(points * 2):
        ang = turn + math.pi * i / points - math.pi / 2
        rad = outer if i % 2 == 0 else inner
        pts.append((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
    return polygon(pts)


def arc(c, r, start_deg, end_deg, width, steps=24):
    cx, cy = c
    pts = []
    for i in range(steps + 1):
        a = math.radians(start_deg + (end_deg - start_deg) * i / steps)
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    return union(*[capsule(pts[i], pts[i + 1], width / 2) for i in range(steps)])


# ---------------------------------------------------------------- helpers


class Frame:
    """Coordinates along an axis: u runs from `origin` toward `angle`, v across it."""

    def __init__(self, origin, angle_deg):
        a = math.radians(angle_deg)
        self.o = origin
        self.d = (math.cos(a), math.sin(a))
        self.n = (-math.sin(a), math.cos(a))

    def __call__(self, u, v=0.0):
        return (self.o[0] + u * self.d[0] + v * self.n[0], self.o[1] + u * self.d[1] + v * self.n[1])

    def uv(self, x, y):
        wx, wy = x - self.o[0], y - self.o[1]
        return (wx * self.d[0] + wy * self.d[1], wx * self.n[0] + wy * self.n[1])


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def along(frame, c0, c1, u0, u1):
    """Colour gradient along a frame's axis."""
    return lambda x, y: mix(c0, c1, (frame.uv(x, y)[0] - u0) / (u1 - u0))


def across(frame, c0, c1, v0, v1):
    """Colour gradient across a frame's axis."""
    return lambda x, y: mix(c0, c1, (frame.uv(x, y)[1] - v0) / (v1 - v0))


def vertical(c0, c1, y0, y1):
    return lambda x, y: mix(c0, c1, (y - y0) / (y1 - y0))


def base(cv, silhouette, glow_color=None, glow=6.0, glow_alpha=0.55, outline=2.2):
    """Drop shadow, optional coloured aura, and the dark outline every cursor gets."""
    cv.paint(silhouette, INK, alpha=0.5, mode="glow", glow=2.5, offset=(1.5, 2.5))
    if glow_color:
        cv.paint(silhouette, glow_color, alpha=glow_alpha, mode="glow", glow=glow)
    cv.paint(silhouette.grow(outline), INK)


def sparkle(cv, c, size, color=WHITE, glow_color=CYAN):
    cv.paint(circle(c, size * 0.3), glow_color, alpha=0.8, mode="glow", glow=size * 0.5)
    cv.paint(star(c, size, size * 0.22), color)


def classic_arrow(tip, scale):
    """The familiar pointer silhouette, tip first."""
    shape = [(0, 0), (0, 17), (4, 13.2), (6.8, 19.6), (9.6, 18.4), (6.9, 12.2), (12, 12)]
    return [(tip[0] + x * scale, tip[1] + y * scale) for x, y in shape]


# ---------------------------------------------------------------- cursors
# Each returns its hotspot (the click point) in canvas pixels.

TIP = (14.0, 12.0)


def draw_crystal(cv):
    f = Frame(TIP, 58)
    main = [f(0, 0), f(24, -12), f(72, -10), f(84, 0), f(72, 10), f(24, 12)]
    shard_a = [f(98, 18), f(62, 3), f(60, 12), f(80, 21)]
    shard_b = [f(92, -20), f(60, -4), f(64, -13), f(80, -19)]
    silhouette = union(polygon(main), polygon(shard_a), polygon(shard_b))
    base(cv, silhouette, TEAL, glow=7, glow_alpha=0.6)

    for shard in (shard_a, shard_b):
        cv.paint(polygon(shard), along(f, TEAL_DIM, (18, 70, 82), 60, 100))
    cv.paint(polygon([f(98, 18), f(62, 3), f(70, 12)]), TEAL, alpha=0.7)
    cv.paint(polygon([f(92, -20), f(60, -4), f(70, -12)]), TEAL_SOFT, alpha=0.6)
    cv.paint(polygon(main).grow(1.2), INK)  # separates the main shard from its cluster

    ridge = [f(0, 0), f(26, -2), f(72, -1.5), f(84, 0)]
    cv.paint(polygon([f(0, 0), f(24, -12), f(72, -10), f(84, 0)] + ridge[::-1][1:-1]), along(f, ICE, TEAL_SOFT, 0, 84))
    cv.paint(polygon([f(0, 0)] + ridge[1:] + [f(72, 10), f(24, 12)]), along(f, TEAL, (16, 96, 110), 0, 84))
    cv.paint(polygon([f(0, 0), f(24, -12), f(26, -2)]), (240, 255, 253))
    cv.paint(polygon([f(0, 0), f(26, -2), f(24, 12)]), (120, 232, 226))
    cv.paint(capsule(f(6, -3.5), f(62, -6.5), 1.1), WHITE, alpha=0.75)
    cv.paint(capsule(f(28, -2), f(70, -1.5), 0.55), WHITE, alpha=0.5)
    sparkle(cv, f(12, -17), 6)
    return TIP


def draw_staff(cv):
    f = Frame(TIP, 58)
    head = [f(0, 0), f(8, -6), f(22, -5.5), f(27, 0), f(22, 5.5), f(8, 6)]
    shaft = capsule(f(30, 0), f(124, 0), 3.8)
    collar = capsule(f(29, 0), f(35, 0), 5.2)
    claws = [
        capsule(f(31, -2), f(22, -9.5), 1.7, 1.3),
        capsule(f(22, -9.5), f(12, -8), 1.3, 0.9),
        capsule(f(31, 2), f(22, 9.5), 1.7, 1.3),
        capsule(f(22, 9.5), f(12, 8), 1.3, 0.9),
    ]
    silhouette = union(polygon(head), shaft, collar, *claws)
    base(cv, silhouette)
    cv.paint(polygon(head), TEAL, alpha=0.85, mode="glow", glow=8)

    cv.paint(shaft, across(f, (150, 104, 66), WOOD_DK, -3.8, 3.8))
    cv.paint(capsule(f(62, 0), f(88, 0), 4.3), across(f, (104, 62, 50), (44, 24, 20), -4.3, 4.3))
    for k in range(5):
        u = 64 + k * 5
        cv.paint(capsule(f(u, -4), f(u + 4, 4), 0.6), (34, 18, 14), alpha=0.8)
    for u0, u1, r in ((48, 51, 4.8), (98, 101, 4.6), (118, 125, 4.0)):
        cv.paint(capsule(f(u0, 0), f(u1, 0), r), across(f, BRASS_LT, BRASS_DK, -r, r))

    cv.paint(collar, across(f, BRASS_LT, BRASS_DK, -5.2, 5.2))
    for claw in claws:
        cv.paint(claw, across(f, BRASS_LT, BRASS, -9, 9))

    cv.paint(polygon(head), along(f, ICE, TEAL, 0, 27))
    cv.paint(polygon([f(0, 0), f(8, -6), f(22, -5.5), f(27, 0)]), WHITE, alpha=0.35)
    cv.paint(capsule(f(4, -2), f(18, -3.5), 0.8), WHITE, alpha=0.8)
    for u, v, s in ((10, -15, 1.4), (36, -12, 1.0), (4, 13, 1.1)):
        cv.paint(circle(f(u, v), s), TEAL_SOFT, mode="glow", glow=2.5)
    return TIP


def draw_apparatus(cv):
    tip = TIP
    arrow = classic_arrow(tip, 4.4)
    center = (tip[0] + 32, tip[1] + 62)
    rim = ring(center, 22, 5)
    silhouette = union(polygon(arrow), rim)
    base(cv, silhouette, TEAL, glow=5, glow_alpha=0.35)

    cv.paint(rim, vertical(BRASS_LT, BRASS_DK, center[1] - 26, center[1] + 26))
    for i in range(24):
        a = math.radians(i * 15)
        r0 = 20.0 if i % 3 == 0 else 21.2
        p0 = (center[0] + math.cos(a) * r0, center[1] + math.sin(a) * r0)
        p1 = (center[0] + math.cos(a) * 23.6, center[1] + math.sin(a) * 23.6)
        cv.paint(capsule(p0, p1, 0.5), BRASS_DK)
    cv.paint(ring(center, 15, 1.0), TEAL, alpha=0.8)
    cv.paint(ring(center, 15, 1.0), TEAL, alpha=0.35, mode="glow", glow=3)
    a = math.radians(-20)
    cv.paint(capsule((center[0] - math.cos(a) * 19, center[1] - math.sin(a) * 19),
                     (center[0] + math.cos(a) * 19, center[1] + math.sin(a) * 19), 1.4), BRASS)

    cv.paint(polygon(arrow).grow(1.0), INK)
    cv.paint(polygon(arrow), vertical((22, 52, 66), NAVY, tip[1], tip[1] + 86))
    cv.paint(polygon(arrow).grow(-1.2), vertical(BRASS_LT, BRASS_DK, tip[1], tip[1] + 86), mode="stroke", width=2.4)
    cv.paint(capsule((tip[0] + 5, tip[1] + 14), (tip[0] + 5, tip[1] + 52), 0.7), TEAL_SOFT, alpha=0.55)
    gem = (tip[0] + 15, tip[1] + 41)
    cv.paint(circle(gem, 4.6), INK)
    cv.paint(circle(gem, 3.6), TEAL, mode="glow", glow=4)
    cv.paint(circle(gem, 3.6), vertical(ICE, TEAL_DIM, gem[1] - 4, gem[1] + 4))
    cv.paint(circle((gem[0] - 1.2, gem[1] - 1.3), 1.1), WHITE, alpha=0.9)
    return tip


def draw_compass(cv):
    f = Frame(TIP, 50)
    hinge = f(86, 3)
    pencil = f(32, 30)
    grip_end = f(110, 3)
    arc_center = TIP
    radius = math.dist(TIP, pencil)
    start = math.degrees(math.atan2(pencil[1] - TIP[1], pencil[0] - TIP[0]))

    # The circle it is drawing, glowing behind it.
    trail = arc(arc_center, radius, start - 75, start, 2.6)
    cv.paint(trail, INK, alpha=0.6, mode="glow", glow=1.5)
    cv.paint(trail, TEAL, alpha=0.7, mode="glow", glow=4)
    cv.paint(trail, ICE)

    g = Frame(pencil, math.degrees(math.atan2(hinge[1] - pencil[1], hinge[0] - pencil[0])))
    needle = capsule(f(0, 0), f(12, 0), 0.7, 1.8)
    needle_leg = capsule(f(11, 0), hinge, 2.6, 5.4)
    pencil_leg = capsule(g(10), hinge, 3.0, 5.4)
    lead = capsule(g(0), g(10), 0.7, 3.0)
    knob = capsule(hinge, grip_end, 3.2, 4.0)
    head = circle(hinge, 9.5)
    silhouette = union(needle, needle_leg, pencil_leg, lead, knob, head)
    base(cv, silhouette)

    cv.paint(lead, (40, 44, 50))
    cv.paint(circle(g(0.6), 1.2), TEAL_SOFT, mode="glow", glow=3)
    cv.paint(pencil_leg, across(g, STEEL, STEEL_DK, -5, 5))
    cv.paint(capsule(g(12), g(19), 3.8), across(g, BRASS_LT, BRASS_DK, -4, 4))
    cv.paint(needle, STEEL)
    cv.paint(needle_leg, across(f, (226, 236, 240), STEEL_DK, -5, 5))
    cv.paint(capsule(f(16, -0.8), f(84, 0.6), 0.6), WHITE, alpha=0.6)
    cv.paint(knob, across(f, BRASS_LT, BRASS_DK, -3, 3))
    for k in range(4):
        u = 99 + k * 3
        cv.paint(capsule(f(u, 0), f(u + 0.8, 6), 0.45), BRASS_DK)
    cv.paint(head, vertical(BRASS_LT, BRASS_DK, hinge[1] - 9.5, hinge[1] + 9.5))
    cv.paint(circle(hinge, 5.2), INK)
    cv.paint(circle(hinge, 3.8), TEAL, mode="glow", glow=3)
    cv.paint(circle(hinge, 3.8), vertical(ICE, TEAL_DIM, hinge[1] - 4, hinge[1] + 4))
    return TIP


def draw_constellation(cv):
    tip = TIP
    arrow = classic_arrow(tip, 4.5)
    shape = polygon(arrow)
    cv.paint(shape, INK, alpha=0.45, mode="glow", glow=3, offset=(1.5, 2.5))
    cv.paint(shape, (6, 20, 32), alpha=0.82)
    cv.paint(shape, TEAL, alpha=0.4, mode="glow", glow=4)

    lines = [capsule(arrow[i], arrow[(i + 1) % len(arrow)], 0.7) for i in range(len(arrow))]
    lines.append(capsule(arrow[0], arrow[5], 0.5))
    for line in lines:
        cv.paint(line, INK, alpha=0.9, mode="glow", glow=1.2)
    for line in lines[:-1]:
        cv.paint(line, TEAL_SOFT, alpha=0.95)
    cv.paint(lines[-1], TEAL_SOFT, alpha=0.45)

    for i, p in enumerate(arrow[1:], start=1):
        size = 3.6 if i in (1, 3, 6) else 2.6
        sparkle(cv, p, size, ICE, TEAL)
    for p, s in (((tip[0] + 13, tip[1] + 30), 1.2), ((tip[0] + 9, tip[1] + 50), 1.0), ((tip[0] + 25, tip[1] + 64), 0.9)):
        cv.paint(circle(p, s), WHITE, alpha=0.8)
    cv.paint(circle(tip, 3), CYAN, mode="glow", glow=5)
    sparkle(cv, tip, 8, WHITE, CYAN)
    return tip


def draw_quill(cv):
    f = Frame(TIP, 58)

    def vane_upper(u):
        t = (u - 24) / 98
        return -(2 + 15 * math.sin(math.pi * min(1.0, t * 1.15)) ** 0.7)

    def vane_lower(u):
        t = (u - 30) / 92
        return 1.5 + 8 * math.sin(math.pi * min(1.0, max(0.0, t) * 1.1)) ** 1.1

    us = [24 + i * 2 for i in range(50)]
    vane = polygon([f(u, vane_upper(u)) for u in us] + [f(u, vane_lower(u)) for u in reversed(us)])
    nib = polygon([f(0, 0), f(13, -3.2), f(18, -2.8), f(18, 2.8), f(13, 3.2)])
    shaft = capsule(f(17, 0), f(122, 0), 1.9, 1.1)
    silhouette = union(vane, nib, shaft)
    base(cv, silhouette)

    def feather(x, y):
        u, v = f.uv(x, y)
        edge = abs(v) / 16
        return mix(mix((236, 246, 246), (150, 210, 214), edge * 1.6), TEAL_DIM, (u - 70) / 70)

    cv.paint(vane, feather)
    for k in range(17):
        u = 30 + k * 5.5
        cv.paint(capsule(f(u, -0.5), f(u + 9, vane_upper(u + 9) + 1), 0.45), (60, 110, 120), alpha=0.4)
        if u > 34:
            cv.paint(capsule(f(u, 0.5), f(u + 6, vane_lower(u + 6) - 0.8), 0.4), (60, 110, 120), alpha=0.35)
    for u in (52, 88):  # small splits in the vane
        cv.paint(capsule(f(u, -1), f(u + 10, vane_upper(u + 10) - 0.5), 0.7), INK, alpha=0.8)
    cv.paint(shaft, across(f, (250, 248, 236), (190, 184, 166), -2, 2))

    cv.paint(nib, across(f, BRASS_LT, BRASS_DK, -3.2, 3.2))
    cv.paint(capsule(f(2.5, 0), f(12, 0), 0.45), INK)
    cv.paint(circle(f(12.5, 0), 1.1), INK)
    cv.paint(circle(f(1, 0), 1.6), TEAL, mode="glow", glow=4)
    cv.paint(circle(f(1, 0), 1.0), ICE)
    for u, v, s in ((-3, 9, 1.2), (6, 12, 0.9), (-5, 3, 0.8)):
        cv.paint(circle(f(u, v), s), TEAL_SOFT, mode="glow", glow=2)
    return TIP


def draw_rune_arrow(cv):
    tip = TIP
    arrow = classic_arrow(tip, 4.4)
    shape = polygon(arrow)
    base(cv, shape, TEAL, glow=5, glow_alpha=0.5, outline=1.6)
    cv.paint(shape, vertical((16, 46, 60), (6, 16, 24), tip[1], tip[1] + 86))
    cv.paint(shape.grow(-1.4), vertical(TEAL_SOFT, TEAL, tip[1], tip[1] + 86), mode="stroke", width=2.6)
    cv.paint(shape.grow(-5), TEAL, alpha=0.25, mode="stroke", width=0.8)

    # An alchemical glyph: triangle, circle and bar.
    c = (tip[0] + 13, tip[1] + 38)
    tri = [(c[0], c[1] - 9), (c[0] + 8, c[1] + 5.5), (c[0] - 8, c[1] + 5.5)]
    glyph = union(*[capsule(tri[i], tri[(i + 1) % 3], 0.7) for i in range(3)], ring(c, 3.2, 1.3),
                  capsule((c[0] - 5, c[1] + 9.5), (c[0] + 5, c[1] + 9.5), 0.7))
    cv.paint(glyph, TEAL, alpha=0.6, mode="glow", glow=2.5)
    cv.paint(glyph, TEAL_SOFT)
    return tip


CURSORS = {
    "crystal": draw_crystal,
    "staff": draw_staff,
    "apparatus": draw_apparatus,
    "compass": draw_compass,
    "constellation": draw_constellation,
    "quill": draw_quill,
    "rune_arrow": draw_rune_arrow,
}


# ---------------------------------------------------------------- preview


def write_preview(path, canvases):
    """A contact sheet: each cursor at 32 and 64 px over the game's darkest
    panel, its teal fill and a light patch."""
    backgrounds = [(5, 12, 19), (14, 62, 68), (214, 228, 232)]
    col, band = 120, 76
    sheet = Canvas(col * len(canvases), band * len(backgrounds))
    for i, (_, cv) in enumerate(canvases):
        small, large = cv.downscale(4), cv.downscale(2)
        for row, bg in enumerate(backgrounds):
            x0, y0 = i * col, row * band
            sheet.paint(polygon([(x0, y0), (x0 + col, y0), (x0 + col, y0 + band), (x0, y0 + band)]), bg)
            _blit(sheet, small, x0 + 8, y0 + 8)
            _blit(sheet, large, x0 + 48, y0 + 6)
    sheet.write_png(path)


def _blit(dst, src, ox, oy):
    for y in range(src.h):
        ty = y + oy
        if ty < 0 or ty >= dst.h:
            continue
        for x in range(src.w):
            tx = x + ox
            if tx < 0 or tx >= dst.w:
                continue
            s = src.px[y * src.w + x]
            if s[3] <= 0:
                continue
            d = dst.px[ty * dst.w + tx]
            k = 1 - s[3]
            for c in range(4):
                d[c] = s[c] + d[c] * k


# ---------------------------------------------------------------- main


def main(argv):
    preview = None
    names = []
    i = 0
    while i < len(argv):
        if argv[i] == "--preview":
            preview = argv[i + 1]
            i += 2
            continue
        names.append(argv[i])
        i += 1
    unknown = [n for n in names if n not in CURSORS]
    if unknown:
        sys.exit(f"unknown cursor(s): {', '.join(unknown)}; known: {', '.join(CURSORS)}")
    os.makedirs(OUT_DIR, exist_ok=True)

    done = []
    for name in names or CURSORS:
        cv = Canvas()
        hx, hy = CURSORS[name](cv)
        path = os.path.join(OUT_DIR, f"{name}.png")
        cv.write_png(path)
        done.append((name, cv))
        print(f"{name:14} hotspot = {{{hx / SIZE:.3f}, {hy / SIZE:.3f}}}  -> {os.path.relpath(path)}")
    if preview:
        write_preview(preview, done)
        print(f"preview -> {preview}")


if __name__ == "__main__":
    main(sys.argv[1:])

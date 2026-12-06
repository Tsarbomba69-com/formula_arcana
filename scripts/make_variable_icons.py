#!/usr/bin/env python3
"""Generates the prototype variable-theme icons in assets/variables/.

A theme draws a puzzle's variables as icons instead of letters (see
src/features/variables.odin). Each theme has six different objects, one per
variable a puzzle can have, and each slot also has its own colour (1 red,
2 blue, 3 green, 4 violet, 5 amber, 6 teal) so two variables stay apart even
at the 13 px of a puzzle card. Every icon is a 128x128 RGBA PNG drawn from the
signed-distance shapes of make_cursors.py. Standard library only:

    python3 scripts/make_variable_icons.py                  # every theme
    python3 scripts/make_variable_icons.py keys moons       # just these
    python3 scripts/make_variable_icons.py --preview sheet.png

The PNGs are committed: the game never runs this. To use hand-made art
instead, overwrite a PNG (any square size) with the same name.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_cursors as mc  # noqa: E402  (the shared drawing toolkit)
from make_cursors import Canvas, Shape, capsule, circle, mix, polygon, ring, union  # noqa: E402

SIZE = 128
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "variables")

INK = mc.INK
WHITE = mc.WHITE
BLACK = (0, 0, 0)
OUTLINE = 4.0  # thick enough to read at 16 px

# One colour per slot, shared by every theme.
SLOTS = [
    (226, 72, 72),  # 1 red
    (72, 140, 238),  # 2 blue
    (84, 200, 104),  # 3 green
    (172, 104, 232),  # 4 violet
    (242, 178, 58),  # 5 amber
    (56, 208, 206),  # 6 teal
]

GLASS = (26, 52, 70)
PARCHMENT = (236, 214, 166)
PARCHMENT_DK = (176, 140, 92)
BONE = (238, 230, 206)
BONE_DK = (168, 154, 124)
STONE = (120, 128, 136)
GOLD = (232, 186, 82)
GOLD_DK = (150, 108, 40)
FLAME = (255, 196, 84)
FLAME_HOT = (255, 248, 200)
WOOD = mc.WOOD


def light(c, t=0.45):
    return mix(c, WHITE, t)


def dark(c, t=0.45):
    return mix(c, BLACK, t)


# ---------------------------------------------------------------- shapes


def ellipse(c, rx, ry):
    cx, cy = c
    k = min(rx, ry)
    return Shape(lambda x, y: (math.hypot((x - cx) / rx, (y - cy) / ry) - 1) * k, (cx - rx, cy - ry, cx + rx, cy + ry))


def box(x0, y0, x1, y1, r=0.0):
    cx, cy, hw, hh = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2

    def d(x, y):
        qx, qy = abs(x - cx) - (hw - r), abs(y - cy) - (hh - r)
        return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r

    return Shape(d, (x0, y0, x1, y1))


def intersect(a, b):
    ax0, ay0, ax1, ay1 = a.bbox
    bx0, by0, bx1, by1 = b.bbox
    return Shape(lambda x, y: max(a.d(x, y), b.d(x, y)), (max(ax0, bx0), max(ay0, by0), min(ax1, bx1), min(ay1, by1)))


def subtract(a, b):
    return Shape(lambda x, y: max(a.d(x, y), -b.d(x, y)), a.bbox)


def below(y0):
    return Shape(lambda x, y: y0 - y, (0, y0, SIZE, SIZE))


def heart(c, s):
    cx, cy = c
    return union(
        circle((cx - s * 0.5, cy - s * 0.25), s * 0.55),
        circle((cx + s * 0.5, cy - s * 0.25), s * 0.55),
        polygon([(cx - s * 1.02, cy - s * 0.05), (cx + s * 1.02, cy - s * 0.05), (cx, cy + s * 1.05)]),
    )


def regular(c, r, n, turn=0.0):
    cx, cy = c
    return polygon([(cx + math.cos(turn + 2 * math.pi * i / n) * r, cy + math.sin(turn + 2 * math.pi * i / n) * r) for i in range(n)])


def shifted(shape, dx, dy):
    x0, y0, x1, y1 = shape.bbox
    return Shape(lambda x, y: shape.d(x - dx, y - dy), (x0 + dx, y0 + dy, x1 + dx, y1 + dy))


# ---------------------------------------------------------------- depth
# The light comes from the top left, as on the cursors.


def inner_shadow(cv, shape, color=INK, alpha=0.4, depth=5.0):
    """A soft dark band inside the bottom-right edge."""
    for k, a in ((1.0, 0.45), (0.6, 0.35), (0.3, 0.3)):
        cv.paint(subtract(shape, shifted(shape, -depth * k, -depth * k * 1.2)), color, alpha=alpha * a)


def rim_light(cv, shape, color=WHITE, alpha=0.45, depth=3.0):
    """A thin bright band inside the top-left edge."""
    cv.paint(subtract(shape, shifted(shape, depth, depth * 1.2)), color, alpha=alpha)


def bevel(cv, shape, top, bottom, width=2.2):
    """A lit rim just inside the edge, bright above, dark below."""
    x0, y0, x1, y1 = shape.bbox
    cv.paint(shape.grow(-width / 2 - 0.8), mc.vertical(top, bottom, y0, y1), mode="stroke", width=width)


def specular(cv, c, r, alpha=0.95):
    cv.paint(circle(c, r * 1.6), WHITE, alpha=0.35, mode="glow", glow=r)
    cv.paint(circle(c, r), WHITE, alpha=alpha)


def glint(cv, c, size, color=WHITE, glow=None):
    """A four-point sparkle."""
    cv.paint(circle(c, size * 0.3), glow or color, alpha=0.7, mode="glow", glow=size * 0.5)
    cv.paint(mc.star(c, size, size * 0.22), color)


def speckle(cv, shape, color, count, seed, rmin=0.8, rmax=2.0, alpha=0.5):
    """Deterministic flecks inside a shape (grain, pits, bubbles)."""
    x0, y0, x1, y1 = shape.bbox
    state = seed * 2654435761 % 4294967296
    for _ in range(count * 3):
        if count <= 0:
            break
        state = (state * 1103515245 + 12345) % 2147483648
        x = x0 + (state % 10007) / 10007 * (x1 - x0)
        state = (state * 1103515245 + 12345) % 2147483648
        y = y0 + (state % 10009) / 10009 * (y1 - y0)
        state = (state * 1103515245 + 12345) % 2147483648
        r = rmin + (state % 997) / 997 * (rmax - rmin)
        if shape.d(x, y) < -r - 1:
            cv.paint(circle((x, y), r), color, alpha=alpha)
            count -= 1


def cylinder(x0, x1, col, hi=0.55, lo=0.5):
    """Round-surface shading across x: a highlight a third in, dark toward the
    right edge, a little reflected light at the very edge."""

    def f(x, y):
        t = (x - x0) / max(x1 - x0, 1)
        if t < 0.3:
            return mix(light(col, hi * 0.5), light(col, hi), t / 0.3)
        if t < 0.88:
            return mix(light(col, hi), dark(col, lo), (t - 0.3) / 0.58)
        return mix(dark(col, lo), dark(col, lo * 0.6), (t - 0.88) / 0.12)

    return f


def radial(c, r, col, hi=0.6, lo=0.5):
    """Sphere shading lit from the top left."""
    cx, cy = c
    return lambda x, y: mix(light(col, hi), dark(col, lo), math.hypot(x - (cx - r * 0.38), y - (cy - r * 0.4)) / (r * 1.55))


def outlined(cv, silhouette, glow=None, glow_size=7.0):
    """Shadow, optional aura and the thick dark outline every icon gets."""
    x0, _, x1, y1 = silhouette.bbox
    ground = ellipse(((x0 + x1) / 2 + 3, min(y1 + 2, SIZE - 5)), (x1 - x0) * 0.4, 3.5)
    cv.paint(ground, INK, alpha=0.45, mode="glow", glow=5.0)
    cv.paint(silhouette, INK, alpha=0.3, mode="glow", glow=6.0, offset=(4.0, 6.0))
    cv.paint(silhouette, INK, alpha=0.5, mode="glow", glow=3.0, offset=(2.0, 3.0))
    if glow:
        cv.paint(silhouette, glow, alpha=0.6, mode="glow", glow=glow_size)
    cv.paint(silhouette.grow(OUTLINE), INK)


def _blur(values, w, h, radius, passes=3):
    """Box blur, repeated: close to a gaussian."""
    for _ in range(passes):
        out = [0.0] * (w * h)
        for y in range(h):  # rows
            row = values[y * w:(y + 1) * w]
            acc = sum(row[0:radius + 1]) + row[0] * radius
            for x in range(w):
                out[y * w + x] = acc / (2 * radius + 1)
                acc += row[min(w - 1, x + radius + 1)] - row[max(0, x - radius)]
        values, out = out, [0.0] * (w * h)
        for x in range(w):  # columns
            col = values[x::w]
            acc = sum(col[0:radius + 1]) + col[0] * radius
            for y in range(h):
                out[y * w + x] = acc / (2 * radius + 1)
                acc += col[min(h - 1, y + radius + 1)] - col[max(0, y - radius)]
        values = out
    return values


LIGHT = (-0.5, -0.62, 0.6)  # top left, toward the viewer


def relight(cv, dome=26.0, bump=3.5, strength=1.15, sheen=0.4):
    """Lights the finished icon as a raised object.

    The height is a dome over the opaque silhouette (deepest in the middle)
    plus a little relief from the icon's own light and dark detail, so
    outlines and grooves read as recessed and highlights as raised. Diffuse
    light from LIGHT darkens the far slopes and lifts the near ones; a tight
    specular adds a sheen. Glows and shadows (not opaque) are left alone."""
    w, h, px = cv.w, cv.h, cv.px
    solid = [1.0 if p[3] > 0.85 else 0.0 for p in px]
    lum = [((0.3 * p[0] + 0.59 * p[1] + 0.11 * p[2]) / p[3]) if p[3] > 0.85 else 0.0 for p in px]
    body = _blur(solid, w, h, 9)
    relief = _blur(lum, w, h, 1, passes=1)
    height = [body[i] * dome + relief[i] * bump for i in range(w * h)]
    ln = math.sqrt(sum(c * c for c in LIGHT))
    lx, ly, lz = (c / ln for c in LIGHT)
    hx, hy, hz = lx, ly, lz + 1.0
    hn = math.sqrt(hx * hx + hy * hy + hz * hz)
    hx, hy, hz = hx / hn, hy / hn, hz / hn
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            i = y * w + x
            p = px[i]
            a = p[3]
            if a <= 0.85:
                continue
            weight = min(1.0, (a - 0.85) / 0.15)
            dx = (height[i + 1] - height[i - 1]) * 0.5
            dy = (height[i + w] - height[i - w]) * 0.5
            nl = math.sqrt(dx * dx + dy * dy + 1.0)
            nx, ny, nz = -dx / nl, -dy / nl, 1.0 / nl
            diffuse = nx * lx + ny * ly + nz * lz
            factor = 1.0 + (diffuse - lz) * strength * weight
            spec = max(0.0, nx * hx + ny * hy + nz * hz) ** 60 * sheen * weight
            for c in range(3):
                p[c] = min(a, max(0.0, p[c] * factor + spec * a))


def shine(cv, a, b, width=2.6, alpha=0.75):
    cv.paint(capsule(a, b, width), WHITE, alpha=alpha)


# ---------------------------------------------------------------- potions


def _bubbles(cv, shape, col, seed):
    speckle(cv, shape, light(col, 0.7), 5, seed, 1.2, 3.0, alpha=0.75)


def _potion(cv, body, neck, lip, cork, level, col, seed, label=None):
    outlined(cv, union(body, neck, lip, cork), glow=col, glow_size=5)
    # Glass: dark behind, the liquid's colour faintly through it.
    cv.paint(union(body, neck), lambda x, y: mix(mix(GLASS, col, 0.18), GLASS, (y - body.bbox[1]) / 120))
    liquid = intersect(body.grow(-2.5), below(level))
    x0, _, x1, y1 = body.bbox
    cv.paint(liquid, col, alpha=0.6, mode="glow", glow=4)
    cv.paint(liquid, lambda x, y: mix(cylinder(x0, x1, col, 0.35, 0.45)(x, y), dark(col, 0.55), (y - level) / max(y1 - level, 1) * 0.6))
    inner_shadow(cv, liquid, dark(col, 0.7), alpha=0.5, depth=4)
    # The surface: a lighter meniscus band.
    surface = intersect(liquid, Shape(lambda x, y: y - (level + 5), (0, level, SIZE, level + 5)))
    cv.paint(surface, light(col, 0.5), alpha=0.85)
    _bubbles(cv, intersect(liquid, below(level + 8)), col, seed)
    if label is not None:
        cv.paint(label.grow(1.4), INK)
        cv.paint(label, mc.vertical(light(PARCHMENT, 0.25), PARCHMENT_DK, label.bbox[1], label.bbox[3]))
        lx0, ly0, lx1, ly1 = label.bbox
        cv.paint(mc.star(((lx0 + lx1) / 2, (ly0 + ly1) / 2), 6, 2.2, points=4), dark(col, 0.3))
    # Glass rim light and shine.
    bevel(cv, union(body, neck), (220, 240, 246), mix(GLASS, WHITE, 0.15), width=1.6)
    # Lip of the neck.
    cv.paint(lip, mc.vertical((206, 230, 238), (96, 130, 146), lip.bbox[1], lip.bbox[3]))
    # Cork with grain and a lit top.
    cx0, cy0, cx1, cy1 = cork.bbox
    cv.paint(cork, cylinder(cx0, cx1, (176, 128, 84), 0.4, 0.45))
    for k in range(3):
        y = cy0 + (cy1 - cy0) * (0.3 + 0.22 * k)
        cv.paint(capsule((cx0 + 4, y), (cx1 - 5, y + 1), 0.7), (110, 72, 44), alpha=0.7)
    cv.paint(box(cx0 + 1, cy0, cx1 - 1, cy0 + 3, 1.5), (226, 186, 138), alpha=0.9)


def potion_round(cv, col):
    body, neck = circle((64, 82), 34), box(55, 30, 73, 56, 2)
    _potion(cv, body, neck, box(51, 26, 77, 33, 3), box(53, 10, 75, 28, 4), 76, col, 1)
    cv.paint(mc.arc((64, 82), 27, 200, 250, 4.0), WHITE, alpha=0.7)
    specular(cv, (48, 70), 3)
    glint(cv, (98, 40), 7, light(col, 0.7), col)


def potion_cone(cv, col):
    body = polygon([(56, 48), (72, 48), (104, 106), (24, 106)]).grow(3)
    neck = box(55, 30, 73, 52, 2)
    _potion(cv, body, neck, box(51, 26, 77, 33, 3), box(53, 10, 75, 28, 4), 82, col, 2)
    cv.paint(capsule((52, 58), (36, 96), 2.6), WHITE, alpha=0.6)
    specular(cv, (50, 64), 2.6)
    glint(cv, (100, 46), 7, light(col, 0.7), col)


def potion_vial(cv, col):
    body = box(47, 36, 81, 116, 17)
    neck = box(51, 30, 77, 40, 2)
    _potion(cv, body, neck, box(46, 26, 82, 32, 3), box(49, 8, 79, 28, 5), 60, col, 3)
    cv.paint(capsule((55, 46), (55, 102), 2.4), WHITE, alpha=0.6)
    specular(cv, (56, 50), 2.4)
    glint(cv, (96, 30), 7, light(col, 0.7), col)


def potion_square(cv, col):
    body = box(28, 50, 100, 114, 11)
    neck = box(54, 34, 74, 54, 2)
    label = box(42, 70, 86, 98, 3)
    _potion(cv, body, neck, box(50, 30, 78, 37, 3), box(51, 12, 77, 32, 4), 64, col, 4, label)
    cv.paint(capsule((36, 60), (36, 104), 2.4), WHITE, alpha=0.6)
    specular(cv, (38, 60), 2.4)


def potion_heart(cv, col):
    body = heart((64, 76), 30)
    neck = box(56, 28, 72, 52, 2)
    _potion(cv, body, neck, box(52, 24, 76, 31, 3), box(53, 8, 75, 26, 4), 72, col, 5)
    cv.paint(mc.arc((47, 67), 11, 190, 260, 3.4), WHITE, alpha=0.7)
    specular(cv, (44, 62), 2.6)
    glint(cv, (100, 34), 7, light(col, 0.7), col)


def potion_phial(cv, col):
    body = polygon([(64, 44), (98, 80), (64, 116), (30, 80)]).grow(3)
    neck = box(57, 32, 71, 50, 2)
    _potion(cv, body, neck, box(52, 28, 76, 35, 3), box(46, 8, 82, 30, 6), 84, col, 6)
    cv.paint(capsule((44, 76), (60, 58), 2.4), WHITE, alpha=0.65)
    specular(cv, (46, 74), 2.4)
    glint(cv, (24, 44), 7, light(col, 0.7), col)


# ---------------------------------------------------------------- crystals


def _facets(cv, faces, col):
    """faces: (polygon points, shade) with shade from -1 (dark) to 1 (light).
    Each face gets a soft gradient and an inner glow toward its centre."""
    for pts, shade in faces:
        c = light(col, shade * 0.75) if shade >= 0 else dark(col, -shade * 0.72)
        ys = [p[1] for p in pts]
        cv.paint(polygon(pts), mc.vertical(light(c, 0.12), dark(c, 0.12), min(ys), max(ys)))


def _edges(cv, segments, alpha=0.8):
    for a, b in segments:
        cv.paint(capsule(a, b, 0.9), WHITE, alpha=alpha)


def _core(cv, c, r, col):
    cv.paint(circle(c, r), light(col, 0.6), alpha=0.35, mode="glow", glow=r)


def crystal_prism(cv, col):
    pts = [(64, 8), (88, 32), (88, 104), (64, 120), (40, 104), (40, 32)]
    outlined(cv, polygon(pts), glow=col)
    _facets(cv, [
        ([(64, 8), (64, 40), (64, 120), (40, 104), (40, 32)], 0.45),
        ([(64, 8), (88, 32), (88, 104), (64, 120), (64, 40)], -0.25),
        ([(64, 8), (40, 32), (64, 40)], 0.9),
        ([(64, 8), (88, 32), (64, 40)], 0.25),
    ], col)
    _core(cv, (60, 72), 14, col)
    _edges(cv, [((64, 10), (64, 118)), ((42, 33), (64, 40)), ((64, 40), (86, 33))], 0.7)
    cv.paint(capsule((48, 46), (48, 96), 2.2), WHITE, alpha=0.55)
    inner_shadow(cv, polygon(pts), dark(col, 0.6), alpha=0.5)
    glint(cv, (62, 12), 8, WHITE, light(col, 0.3))
    glint(cv, (96, 86), 5, light(col, 0.7), col)


def crystal_cluster(cv, col):
    a = [(64, 6), (80, 26), (78, 112), (50, 112), (48, 26)]
    b = [(28, 34), (42, 46), (52, 112), (30, 112), (18, 50)]
    c = [(102, 40), (110, 56), (98, 112), (76, 112), (88, 50)]
    rock = ellipse((64, 114), 54, 10)
    outlined(cv, union(polygon(a), polygon(b), polygon(c), rock), glow=col)
    cv.paint(rock, mc.vertical((120, 112, 104), (60, 54, 50), 104, 124))
    speckle(cv, rock, (40, 36, 34), 10, 7, 0.8, 1.8, alpha=0.6)
    for pts in (b, c):
        cv.paint(polygon(pts).grow(1.2), INK)
        _facets(cv, [(pts, -0.3), ([pts[0], pts[1], pts[2], ((pts[2][0] + pts[3][0]) / 2, pts[2][1])], 0.25)], col)
        _edges(cv, [(pts[0], ((pts[2][0] + pts[3][0]) / 2, pts[2][1] - 4))], 0.5)
    cv.paint(polygon(a).grow(2.0), INK)
    _facets(cv, [([(64, 6), (64, 112), (50, 112), (48, 26)], 0.5), ([(64, 6), (80, 26), (78, 112), (64, 112)], -0.2)], col)
    _core(cv, (62, 72), 12, col)
    _edges(cv, [((64, 8), (64, 110))], 0.75)
    cv.paint(capsule((55, 32), (55, 96), 1.8), WHITE, alpha=0.55)
    glint(cv, (64, 10), 8, WHITE, light(col, 0.3))
    glint(cv, (26, 38), 5, light(col, 0.7), col)


def crystal_diamond(cv, col):
    pts = [(36, 30), (92, 30), (114, 52), (64, 116), (14, 52)]
    outlined(cv, polygon(pts), glow=col)
    _facets(cv, [
        ([(36, 30), (92, 30), (82, 52), (46, 52)], 0.85),
        ([(36, 30), (46, 52), (14, 52)], 0.45),
        ([(92, 30), (114, 52), (82, 52)], 0.05),
        ([(14, 52), (46, 52), (64, 116)], 0.25),
        ([(46, 52), (64, 52), (64, 116)], 0.0),
        ([(64, 52), (82, 52), (64, 116)], -0.25),
        ([(82, 52), (114, 52), (64, 116)], -0.5),
    ], col)
    _core(cv, (58, 66), 12, col)
    _edges(cv, [((16, 52), (112, 52)), ((46, 52), (64, 114)), ((82, 52), (64, 114)), ((36, 31), (46, 52)), ((92, 31), (82, 52))], 0.55)
    cv.paint(polygon([(42, 34), (60, 34), (54, 46), (44, 46)]), WHITE, alpha=0.5)
    glint(cv, (40, 30), 8, WHITE, light(col, 0.3))
    glint(cv, (100, 92), 5, light(col, 0.7), col)


def crystal_octahedron(cv, col):
    pts = [(64, 6), (108, 64), (64, 122), (20, 64)]
    outlined(cv, polygon(pts), glow=col)
    _facets(cv, [
        ([(64, 6), (20, 64), (56, 72)], 0.7),
        ([(64, 6), (56, 72), (108, 64)], 0.1),
        ([(20, 64), (56, 72), (64, 122)], -0.1),
        ([(56, 72), (108, 64), (64, 122)], -0.5),
    ], col)
    _core(cv, (56, 62), 14, col)
    _edges(cv, [((64, 8), (56, 72)), ((22, 64), (56, 72)), ((56, 72), (106, 64)), ((56, 72), (64, 120))], 0.6)
    cv.paint(polygon([(60, 18), (34, 58), (44, 60)]), WHITE, alpha=0.45)
    glint(cv, (64, 10), 8, WHITE, light(col, 0.3))
    glint(cv, (104, 100), 5, light(col, 0.7), col)


def crystal_round(cv, col):
    disc = circle((64, 64), 50)
    outlined(cv, disc, glow=col)
    cv.paint(disc, dark(col, 0.2))
    oct_pts = [(64 + math.cos(math.pi / 8 + i * math.pi / 4) * 28, 64 + math.sin(math.pi / 8 + i * math.pi / 4) * 28) for i in range(8)]
    rim_pts = [(64 + math.cos(math.pi / 8 + i * math.pi / 4) * 50, 64 + math.sin(math.pi / 8 + i * math.pi / 4) * 50) for i in range(8)]
    for i in range(8):
        a, b = rim_pts[i], rim_pts[(i + 1) % 8]
        shade = math.cos(math.pi / 8 + (i + 0.5) * math.pi / 4 + math.pi * 0.75)
        mid = (64 + math.cos(math.pi / 4 + i * math.pi / 4) * 50, 64 + math.sin(math.pi / 4 + i * math.pi / 4) * 50)
        _facets(cv, [([a, mid, oct_pts[i]], shade * 0.75), ([mid, b, oct_pts[(i + 1) % 8], oct_pts[i]], shade * 0.55)], col)
    cv.paint(polygon(oct_pts), radial((64, 64), 28, col, 0.55, 0.15))
    _edges(cv, [(oct_pts[i], oct_pts[(i + 1) % 8]) for i in range(8)], 0.45)
    _edges(cv, [(oct_pts[i], rim_pts[i]) for i in range(8)], 0.3)
    cv.paint(ellipse((52, 48), 12, 6), WHITE, alpha=0.55)
    glint(cv, (44, 40), 7, WHITE, light(col, 0.3))


def crystal_shard(cv, col):
    pts = [(86, 6), (104, 30), (66, 120), (36, 104), (52, 30)]
    outlined(cv, polygon(pts), glow=col)
    _facets(cv, [
        ([(86, 6), (52, 30), (36, 104), (70, 52)], 0.55),
        ([(86, 6), (104, 30), (66, 120), (70, 52)], -0.3),
        ([(70, 52), (66, 120), (36, 104)], 0.05),
    ], col)
    _core(cv, (66, 66), 12, col)
    _edges(cv, [((86, 8), (70, 52)), ((70, 52), (66, 118)), ((70, 52), (38, 104))], 0.6)
    cv.paint(capsule((62, 34), (48, 88), 1.8), WHITE, alpha=0.55)
    glint(cv, (86, 10), 8, WHITE, light(col, 0.3))
    glint(cv, (24, 30), 5, light(col, 0.7), col)


# ---------------------------------------------------------------- scrolls


def _parchment(cv, shape, seed):
    x0, y0, x1, y1 = shape.bbox
    cv.paint(shape, mc.vertical(light(PARCHMENT, 0.25), mix(PARCHMENT, PARCHMENT_DK, 0.3), y0, y1))
    speckle(cv, shape, PARCHMENT_DK, 14, seed, 0.6, 1.5, alpha=0.45)
    inner_shadow(cv, shape, PARCHMENT_DK, alpha=0.7, depth=4)
    rim_light(cv, shape, WHITE, alpha=0.4, depth=2)


def _roll(cv, shape, horizontal=True):
    """A rolled-up length of parchment, shaded round."""
    x0, y0, x1, y1 = shape.bbox
    if horizontal:
        cv.paint(shape, lambda x, y: cylinder(y0, y1, PARCHMENT, 0.35, 0.4)(y, x))
    else:
        cv.paint(shape, cylinder(x0, x1, PARCHMENT, 0.35, 0.4))


def _spiral_end(cv, c, r):
    cv.paint(circle(c, r).grow(1.2), INK)
    cv.paint(circle(c, r), radial(c, r, PARCHMENT, 0.3, 0.35))
    for k in (0.7, 0.42):
        cv.paint(ring(c, r * k, 1.3), PARCHMENT_DK, alpha=0.9)


def _lines(cv, x0, x1, ys, color=PARCHMENT_DK):
    for i, y in enumerate(ys):
        cv.paint(capsule((x0, y), (x1 - (i % 2) * 10, y), 1.3), color, alpha=0.85)


def _ribbon(cv, shape, col):
    x0, y0, x1, y1 = shape.bbox
    cv.paint(shape.grow(1.6), INK)
    cv.paint(shape, cylinder(x0, x1, col, 0.35, 0.4))


def scroll_rolled(cv, col):
    body = box(16, 44, 112, 84, 20)
    tails = [polygon([(58, 86), (66, 86), (60, 114), (52, 110)]), polygon([(62, 86), (70, 86), (80, 110), (72, 114)])]
    outlined(cv, union(body, *tails))
    _roll(cv, body)
    for y in (54, 64, 74):
        cv.paint(capsule((30, y), (100, y), 0.6), PARCHMENT_DK, alpha=0.4)
    _spiral_end(cv, (22, 64), 18)
    for t in tails:
        _ribbon(cv, t, dark(col, 0.1))
    _ribbon(cv, box(55, 40, 73, 88, 3), col)
    cv.paint(circle((64, 64), 5).grow(1.2), INK)
    cv.paint(circle((64, 64), 5), light(col, 0.3))
    specular(cv, (40, 52), 1.6, alpha=0.7)


def scroll_open(cv, col):
    sheet = box(28, 24, 100, 104)
    top, bottom = box(18, 12, 110, 30, 9), box(18, 98, 110, 116, 9)
    outlined(cv, union(sheet, top, bottom))
    _parchment(cv, sheet, 11)
    _lines(cv, 42, 88, [48, 58, 68, 78, 88])
    cv.paint(box(38, 38, 52, 52, 2), col)
    cv.paint(box(38, 38, 52, 52, 2), light(col, 0.5), mode="stroke", width=1.2)
    for roll in (top, bottom):
        cv.paint(roll.grow(1.2), INK)
        _roll(cv, roll)
        cy = (roll.bbox[1] + roll.bbox[3]) / 2
        for x in (16, 112):
            cv.paint(circle((x, cy), 7.5).grow(1.5), INK)
            cv.paint(circle((x, cy), 7.5), radial((x, cy), 7.5, col, 0.5, 0.4))
            specular(cv, (x - 2.5, cy - 2.5), 1.4, alpha=0.8)


def scroll_sealed(cv, col):
    f = mc.Frame((16, 100), -40)
    body = polygon([f(0, -16), f(110, -16), f(110, 16), f(0, 16)]).grow(4)
    outlined(cv, union(body, circle((72, 76), 22)))
    cv.paint(body, lambda x, y: cylinder(-20, 20, PARCHMENT, 0.35, 0.45)(f.uv(x, y)[1], 0))
    for v in (-8, 8):
        cv.paint(capsule(f(14, v), f(104, v), 0.6), PARCHMENT_DK, alpha=0.45)
    _spiral_end(cv, f(4, 0), 18)
    seal = mc.star((72, 76), 23, 18, points=12)
    cv.paint(seal.grow(2), INK)
    cv.paint(seal, radial((72, 76), 22, col, 0.35, 0.45))
    inner_shadow(cv, seal, dark(col, 0.6), alpha=0.6, depth=3)
    cv.paint(circle((72, 76), 13), dark(col, 0.25))
    cv.paint(ring((72, 76), 13, 1.6), light(col, 0.35))
    cv.paint(mc.star((72, 76), 8, 3, points=5), light(col, 0.45))
    specular(cv, (62, 66), 2.0, alpha=0.8)


def scroll_hanging(cv, col):
    sheet = box(36, 22, 92, 104)
    rod_top, rod_bottom = box(22, 14, 106, 24, 5), box(26, 100, 102, 112, 6)
    cord = mc.arc((64, 26), 22, 200, 340, 2.6)
    outlined(cv, union(sheet, rod_top, rod_bottom, cord))
    cv.paint(cord, dark(col, 0.2))
    _parchment(cv, sheet, 13)
    art = box(45, 34, 83, 88, 3)
    cv.paint(art.grow(1.2), dark(PARCHMENT_DK, 0.3))
    cv.paint(art, mc.vertical(light(col, 0.35), dark(col, 0.25), 34, 88))
    cv.paint(circle((70, 50), 8), light(col, 0.7))
    cv.paint(circle((70, 50), 9), light(col, 0.7), alpha=0.5, mode="glow", glow=4)
    cv.paint(intersect(polygon([(40, 92), (56, 60), (66, 74), (74, 64), (90, 92)]), art), dark(col, 0.45))
    cv.paint(intersect(polygon([(40, 92), (56, 60), (60, 66), (50, 92)]), art), dark(col, 0.25))
    for rod in (rod_top, rod_bottom):
        x0, y0, x1, y1 = rod.bbox
        cv.paint(rod, lambda x, y, y0=y0, y1=y1: cylinder(y0, y1, WOOD, 0.4, 0.45)(y, x))
        for x in (x0 + 2, x1 - 8):
            cap = box(x, y0 - 1, x + 6, y1 + 1, 2)
            cv.paint(cap.grow(1), INK)
            cv.paint(cap, mc.vertical(light(GOLD, 0.35), GOLD_DK, y0, y1))


def scroll_bundle(cv, col):
    a = mc.Frame((14, 92), -30)
    b = mc.Frame((14, 36), 30)
    sa = polygon([a(0, -11), a(108, -11), a(108, 11), a(0, 11)]).grow(3)
    sb = polygon([b(0, -11), b(108, -11), b(108, 11), b(0, 11)]).grow(3)
    outlined(cv, union(sa, sb))
    for fr, sh in ((b, sb), (a, sa)):
        cv.paint(sh.grow(1.6), INK)
        cv.paint(sh, lambda x, y, fr=fr: cylinder(-14, 14, PARCHMENT, 0.35, 0.45)(fr.uv(x, y)[1], 0))
        for end in (fr(2, 0), fr(106, 0)):
            _spiral_end(cv, end, 11)
    tie = box(54, 50, 74, 78, 5)
    _ribbon(cv, tie, col)
    knot = circle((64, 64), 7)
    cv.paint(knot.grow(1.4), INK)
    cv.paint(knot, radial((64, 64), 7, col, 0.5, 0.35))
    for t in (polygon([(60, 70), (66, 72), (56, 96), (50, 92)]), polygon([(66, 72), (72, 70), (80, 92), (74, 96)])):
        _ribbon(cv, t, dark(col, 0.1))


def scroll_curl(cv, col):
    sheet = box(20, 28, 92, 100)
    roll = box(84, 18, 112, 110, 14)
    outlined(cv, union(sheet, roll))
    _parchment(cv, sheet, 17)
    _lines(cv, 32, 78, [44, 54, 64, 74, 84])
    cv.paint(subtract(box(78, 28, 92, 100), shifted(box(78, 28, 92, 100), -6, 0)), PARCHMENT_DK, alpha=0.6)
    _roll(cv, roll, horizontal=False)
    _spiral_end(cv, (98, 24), 11)
    quill = capsule((30, 110), (70, 56), 4.2, 1.2)
    vane = polygon([(70, 56), (58, 70), (46, 90), (52, 80), (64, 62)]).grow(2)
    cv.paint(union(quill, vane).grow(2), INK)
    cv.paint(vane, mc.vertical(light(col, 0.4), dark(col, 0.2), 56, 92))
    cv.paint(quill, mc.vertical(light(col, 0.5), col, 56, 110))
    cv.paint(capsule((66, 60), (40, 96), 0.7), light(col, 0.7), alpha=0.8)


# ---------------------------------------------------------------- skulls


def _skull(cv, col, eyes=None, glow=None, bone=BONE):
    cranium = ellipse((64, 52), 42, 40)
    cheeks = ellipse((64, 74), 38, 16)
    jaw = box(42, 76, 86, 110, 12)
    silhouette = union(cranium, cheeks, jaw)
    outlined(cv, silhouette, glow=glow)
    cv.paint(silhouette, radial((64, 56), 46, bone, 0.4, 0.35))
    # Temples and the hollow under the cheekbones.
    for x in (24, 104):
        cv.paint(intersect(ellipse((x, 72), 10, 14), silhouette), dark(bone, 0.3), alpha=0.5)
    cv.paint(intersect(box(36, 84, 92, 92), silhouette), dark(bone, 0.35), alpha=0.5)
    inner_shadow(cv, silhouette, dark(bone, 0.55), alpha=0.6, depth=5)
    rim_light(cv, cranium, WHITE, alpha=0.4, depth=3)
    # Sockets: deep, with a lit lower rim.
    for x in (45, 83):
        sock = ellipse((x, 60), 12.5, 13)
        cv.paint(ellipse((x, 61.5), 13.5, 13.5), dark(bone, 0.45))
        cv.paint(sock, mc.vertical((4, 6, 10), (34, 30, 30), 47, 73))
        if eyes:
            cv.paint(circle((x, 62), 7), eyes, alpha=0.7, mode="glow", glow=6)
            cv.paint(circle((x, 62), 4.6), light(eyes, 0.3))
            cv.paint(circle((x - 1.5, 60.5), 1.4), WHITE)
    nose = polygon([(64, 72), (57, 86), (71, 86)])
    cv.paint(nose.grow(1.2), dark(bone, 0.4))
    cv.paint(nose, (14, 12, 14))
    # Teeth, each shaded, with gaps.
    for i, x in enumerate((48, 56, 64, 72, 80)):
        tooth = box(x - 3.6, 92, x + 3.6, 106, 1.8)
        cv.paint(tooth.grow(1.0), dark(bone, 0.6))
        cv.paint(tooth, cylinder(x - 3.6, x + 3.6, bone, 0.35, 0.3))
    cv.paint(capsule((44, 99), (84, 99), 0.8), dark(bone, 0.6), alpha=0.8)
    return silhouette


def skull_plain(cv, col):
    _skull(cv, col, eyes=col)


def skull_horned(cv, col):
    horns = []
    for side in (-1, 1):
        pts = [(64 + side * 34, 38), (64 + side * 58, 10), (64 + side * 50, 40), (64 + side * 40, 52)]
        horns.append(polygon(pts).grow(3))
    outlined(cv, union(*horns))
    for side, h in zip((-1, 1), horns):
        cv.paint(h, mc.vertical(light(col, 0.2), dark(col, 0.5), 8, 54))
        for k in range(4):
            t = 0.2 + 0.18 * k
            a = (64 + side * (34 + 24 * t), 38 - 28 * t)
            b = (64 + side * (40 + 18 * t), 52 - 34 * t + 6)
            cv.paint(capsule(a, b, 0.9), dark(col, 0.55), alpha=0.8)
        cv.paint(capsule((64 + side * 52, 20), (64 + side * 44, 36), 1.4), light(col, 0.45), alpha=0.8)
    _skull(cv, col)


def skull_crossbones(cv, col):
    bones = [capsule((16, 22), (112, 114), 7), capsule((112, 22), (16, 114), 7)]
    knob_pts = [(10, 26), (20, 14), (108, 14), (118, 26), (10, 110), (20, 122), (108, 122), (118, 110)]
    knobs = [circle(p, 8.5) for p in knob_pts]
    outlined(cv, union(*bones, *knobs))
    for shape in bones + knobs:
        cv.paint(shape, radial(((shape.bbox[0] + shape.bbox[2]) / 2, (shape.bbox[1] + shape.bbox[3]) / 2), 12, col, 0.5, 0.35))
    for b in bones:
        cv.paint(b.grow(-4), light(col, 0.45), alpha=0.6)
    s = 0.72
    cv2 = Canvas()
    _skull(cv2, col, eyes=light(col, 0.2))
    _blit_scaled(cv, cv2, s, (64 - 64 * s, 60 - 64 * s))


def skull_cracked(cv, col):
    _skull(cv, col)
    crack = union(capsule((58, 14), (66, 28), 1.9), capsule((66, 28), (57, 40), 1.9), capsule((57, 40), (63, 48), 1.6), capsule((66, 28), (76, 32), 1.2))
    cv.paint(shifted(crack, 1.2, 1.2), WHITE, alpha=0.45)
    cv.paint(crack, INK)
    cv.paint(circle((83, 62), 6), col, alpha=0.8, mode="glow", glow=7)
    cv.paint(circle((83, 62), 4.8), light(col, 0.4))
    cv.paint(circle((81.5, 60.5), 1.4), WHITE)


def skull_crowned(cv, col):
    crown = polygon([(28, 34), (28, 6), (44, 22), (64, 2), (84, 22), (100, 6), (100, 34)])
    _skull(cv, col)
    outlined(cv, crown)
    cv.paint(crown, mc.vertical(light(GOLD, 0.4), GOLD_DK, 2, 34))
    band = box(28, 26, 100, 34)
    cv.paint(band, mc.vertical(light(GOLD, 0.2), dark(GOLD, 0.3), 26, 34))
    bevel(cv, crown, light(GOLD, 0.6), GOLD_DK, width=1.4)
    for x, y in ((44, 30), (64, 30), (84, 30)):
        cv.paint(circle((x, y), 4.8).grow(1.0), INK)
        cv.paint(circle((x, y), 4.8), radial((x, y), 4.8, col, 0.5, 0.35))
        specular(cv, (x - 1.5, y - 1.5), 1.0)
    for x, y in ((28, 6), (64, 2), (100, 6)):
        cv.paint(circle((x, y + 2), 3.4).grow(1), INK)
        cv.paint(circle((x, y + 2), 3.4), light(GOLD, 0.5))


def skull_glowing(cv, col):
    _skull(cv, col, eyes=light(col, 0.3), glow=col, bone=mix(BONE, col, 0.18))
    for k, (x, y) in enumerate(((30, 24), (100, 30), (96, 104), (24, 96))):
        glint(cv, (x, y), 5 - k * 0.6, light(col, 0.6), col)


def _blit_scaled(dst, src, s, offset):
    ox, oy = offset
    for y in range(dst.h):
        sy = (y + 0.5 - oy) / s
        if sy < 0 or sy >= src.h:
            continue
        for x in range(dst.w):
            sx = (x + 0.5 - ox) / s
            if sx < 0 or sx >= src.w:
                continue
            p = src.px[int(sy) * src.w + int(sx)]
            if p[3] <= 0:
                continue
            d = dst.px[y * dst.w + x]
            k = 1 - p[3]
            for c in range(4):
                d[c] = p[c] + d[c] * k


# ---------------------------------------------------------------- orbs


def _sphere(cv, c, r, col, glow=True):
    disc = circle(c, r)
    outlined(cv, disc, glow=col if glow else None)
    cx, cy = c
    cv.paint(disc, radial(c, r, col, 0.55, 0.5))
    # Light gathering at the bottom (the glass focuses it), dark rim.
    cv.paint(intersect(disc, ellipse((cx + r * 0.15, cy + r * 0.62), r * 0.6, r * 0.3)), light(col, 0.5), alpha=0.45)
    cv.paint(ring(c, r - 1.8, 3.2), dark(col, 0.55), alpha=0.6)
    return disc


def _window(cv, c, r):
    cx, cy = c
    cv.paint(ellipse((cx - r * 0.36, cy - r * 0.42), r * 0.3, r * 0.18), WHITE, alpha=0.75)
    specular(cv, (cx - r * 0.5, cy - r * 0.48), r * 0.06 + 0.8)
    cv.paint(mc.arc(c, r * 0.82, 20, 70, r * 0.06 + 1), WHITE, alpha=0.35)


def orb_stand(cv, col):
    stand = union(polygon([(40, 110), (88, 110), (78, 90), (50, 90)]), box(32, 106, 96, 118, 3))
    claws = [capsule((50, 92), (40, 76), 3.4), capsule((78, 92), (88, 76), 3.4)]
    outlined(cv, union(stand, *claws))
    cv.paint(stand, cylinder(32, 96, GOLD, 0.4, 0.45))
    bevel(cv, box(32, 106, 96, 118, 3), light(GOLD, 0.6), GOLD_DK, 1.4)
    for x in (44, 56, 72, 84):
        cv.paint(circle((x, 112), 1.6), GOLD_DK)
    _sphere(cv, (64, 52), 40, col)
    for cl in claws:
        cv.paint(cl.grow(1), INK)
        cv.paint(cl, light(GOLD, 0.2))
    cv.paint(intersect(circle((64, 52), 30), ellipse((64, 52), 30, 10)), light(col, 0.5), alpha=0.35)
    _window(cv, (64, 52), 40)


def orb_ringed(cv, col):
    band = ellipse((64, 66), 60, 17)
    hole = ellipse((64, 66), 47, 9)
    ring_shape = subtract(band, hole)
    back = intersect(ring_shape, Shape(lambda x, y: 66 - y, (0, 0, SIZE, 66)))
    front = intersect(ring_shape, below(66))
    outlined(cv, union(circle((64, 64), 38), ring_shape))
    cv.paint(back, mc.vertical(dark(GOLD, 0.2), GOLD_DK, 50, 66))
    disc = _sphere(cv, (64, 64), 38, col, glow=False)
    for k, y in enumerate((50, 62, 76)):
        cv.paint(intersect(disc, ellipse((64, y), 40, 4 + k)), dark(col, 0.2), alpha=0.35)
    cv.paint(intersect(disc, Shape(lambda x, y: 66 - y + 0, (0, 66, SIZE, 74))), INK, alpha=0.25)
    cv.paint(front.grow(1.5), INK)
    cv.paint(front, mc.vertical(light(GOLD, 0.5), GOLD_DK, 66, 84))
    cv.paint(intersect(front, ellipse((64, 66), 54, 13)), dark(GOLD, 0.35), alpha=0.5)
    _window(cv, (64, 64), 38)
    glint(cv, (106, 30), 6, light(col, 0.7), col)


def orb_eye(cv, col):
    _sphere(cv, (64, 64), 50, col)
    lid = ellipse((64, 66), 31, 19)
    cv.paint(lid.grow(1), INK)
    cv.paint(lid, mc.vertical((250, 246, 236), (190, 184, 176), 47, 85))
    inner_shadow(cv, lid, (120, 110, 104), alpha=0.6, depth=3)
    cv.paint(circle((64, 66), 13), radial((64, 66), 13, dark(col, 0.1), 0.45, 0.45))
    for i in range(12):
        a = i * math.pi / 6
        cv.paint(capsule((64 + math.cos(a) * 5, 66 + math.sin(a) * 5), (64 + math.cos(a) * 11.5, 66 + math.sin(a) * 11.5), 0.6), dark(col, 0.4), alpha=0.7)
    cv.paint(ellipse((64, 66), 3.6, 10), INK)
    specular(cv, (58, 60), 2.6)
    _window(cv, (64, 64), 50)


def orb_swirl(cv, col):
    disc = _sphere(cv, (64, 64), 50, col)
    for turn, alpha, w in ((0.0, 0.85, 2.4), (math.pi, 0.5, 1.6)):
        pts = []
        for i in range(70):
            t = i / 69
            a = turn + t * math.pi * 3.0
            r = 4 + t * 38
            pts.append((64 + math.cos(a) * r, 64 + math.sin(a) * r))
        swirl = intersect(union(*[capsule(pts[i], pts[i + 1], w + 1.8 * i / 69) for i in range(69)]), disc)
        cv.paint(swirl, light(col, 0.55), alpha=alpha * 0.5, mode="glow", glow=3)
        cv.paint(swirl, light(col, 0.65), alpha=alpha)
    cv.paint(circle((64, 64), 6), WHITE, alpha=0.8, mode="glow", glow=6)
    _window(cv, (64, 64), 50)


def orb_starry(cv, col):
    disc = _sphere(cv, (64, 64), 50, dark(col, 0.4))
    cv.paint(intersect(ellipse((64, 70), 46, 14), disc), light(col, 0.1), alpha=0.35)
    speckle(cv, disc.grow(-6), light(col, 0.8), 18, 23, 0.5, 1.2, alpha=0.8)
    for (x, y), s in (((50, 52), 11), ((80, 72), 8), ((70, 40), 6), ((48, 84), 5), ((86, 50), 4.5)):
        glint(cv, (x, y), s, light(col, 0.8), col)
    _window(cv, (64, 64), 50)


def orb_banded(cv, col):
    _sphere(cv, (64, 70), 44, col)
    cross = union(box(59, 2, 69, 30, 2), box(50, 10, 78, 19, 2))
    outlined(cv, cross)
    cv.paint(cross, cylinder(50, 78, GOLD, 0.45, 0.45))
    bevel(cv, cross, light(GOLD, 0.6), GOLD_DK, 1.2)
    meridian = intersect(subtract(ellipse((64, 70), 13, 44).grow(3), ellipse((64, 70), 13, 44).grow(-3)), circle((64, 70), 45))
    equator = intersect(subtract(ellipse((64, 70), 44, 11).grow(3), ellipse((64, 70), 44, 11).grow(-3)), circle((64, 70), 45))
    for band in (meridian, equator):
        cv.paint(band.grow(1.2), INK)
        cv.paint(band, mc.vertical(light(GOLD, 0.45), GOLD_DK, 26, 114))
    for x, y in ((64, 59), (64, 81), (20, 70), (108, 70)):
        cv.paint(circle((x, y), 2.4), light(GOLD, 0.6))
    cv.paint(circle((64, 70), 5).grow(1), INK)
    cv.paint(circle((64, 70), 5), radial((64, 70), 5, (232, 72, 72), 0.5, 0.3))
    _window(cv, (64, 70), 44)


# ---------------------------------------------------------------- candles


def _flame(cv, c, s):
    cx, cy = c
    outer = union(circle((cx, cy + s * 0.25), s * 0.55), polygon([(cx - s * 0.5, cy + s * 0.1), (cx + s * 0.5, cy + s * 0.1), (cx, cy - s)]))
    cv.paint(circle((cx, cy), s * 0.9), FLAME, alpha=0.35, mode="glow", glow=s * 0.9)
    cv.paint(outer.grow(2), INK)
    cv.paint(outer, mc.vertical((255, 140, 60), FLAME, cy - s, cy + s * 0.8))
    mid = union(circle((cx, cy + s * 0.28), s * 0.4), polygon([(cx - s * 0.36, cy + s * 0.2), (cx + s * 0.36, cy + s * 0.2), (cx, cy - s * 0.65)]))
    cv.paint(mid, (255, 214, 120))
    inner = union(circle((cx, cy + s * 0.32), s * 0.24), polygon([(cx - s * 0.22, cy + s * 0.28), (cx + s * 0.22, cy + s * 0.28), (cx, cy - s * 0.3)]))
    cv.paint(inner, FLAME_HOT)
    cv.paint(ellipse((cx, cy + s * 0.45), s * 0.14, s * 0.2), (110, 150, 255), alpha=0.7)


def _wax(cv, shape, col, top=None, glow_from=None):
    x0, y0, x1, y1 = shape.bbox
    cv.paint(shape, cylinder(x0, x1, col, 0.45, 0.45))
    if glow_from is not None:
        # The flame lights the top of the wax.
        cv.paint(intersect(shape, ellipse(glow_from, (x1 - x0) * 0.7, 26)), (255, 214, 150), alpha=0.25)
    if top is not None:
        cx, w = (x0 + x1) / 2, (x1 - x0) / 2
        cv.paint(ellipse((cx, top), w, 4.5), light(col, 0.3))
        cv.paint(ellipse((cx, top + 0.8), w - 4, 2.6), dark(col, 0.1))
        cv.paint(capsule((cx - w + 3, top - 1.5), (cx - w * 0.2, top - 3), 0.8), WHITE, alpha=0.6)


def _wick(cv, x, top, h=8):
    cv.paint(capsule((x, top), (x, top - h), 1.6), (30, 22, 18))
    cv.paint(circle((x, top - h), 1.8), (255, 120, 60), alpha=0.9)


def candle_tall(cv, col):
    body = box(48, 40, 80, 118, 4)
    outlined(cv, body)
    _wax(cv, body, col, top=41, glow_from=(64, 40))
    drip = capsule((52, 40), (52, 58), 3.2)
    cv.paint(drip, light(col, 0.3))
    cv.paint(capsule((51, 44), (51, 56), 1), WHITE, alpha=0.55)
    _wick(cv, 64, 40)
    _flame(cv, (64, 22), 16)


def candle_pillar(cv, col):
    body = box(28, 62, 100, 118, 6)
    outlined(cv, body)
    _wax(cv, body, col, top=64, glow_from=(64, 62))
    for x, y0, y1 in ((38, 64, 82), (86, 64, 76)):
        cv.paint(capsule((x, y0), (x, y1), 3.6), light(col, 0.25))
        cv.paint(capsule((x - 1, y0 + 2), (x - 1, y1 - 1), 1), WHITE, alpha=0.5)
    cv.paint(box(28, 98, 100, 104), dark(col, 0.3), alpha=0.5)
    _wick(cv, 64, 64, 10)
    _flame(cv, (64, 40), 18)


def candle_trio(cv, col):
    bodies = [box(16, 66, 42, 118, 3), box(51, 44, 77, 118, 3), box(86, 76, 112, 118, 3)]
    outlined(cv, union(*bodies))
    for b in bodies:
        cv.paint(b.grow(1.5), INK)
        _wax(cv, b, col, top=b.bbox[1] + 1.5, glow_from=((b.bbox[0] + b.bbox[2]) / 2, b.bbox[1]))
    for (x, top), s in (((29, 66), 11), ((64, 44), 13), ((99, 76), 10)):
        _wick(cv, x, top, 6)
        _flame(cv, (x, top - 15), s)


def candle_holder(cv, col):
    dish = union(ellipse((56, 108), 46, 10), box(10, 100, 102, 108))
    handle = ring((108, 98), 12, 6)
    body = box(42, 52, 70, 104, 3)
    outlined(cv, union(dish, handle, body))
    cv.paint(handle, mc.vertical(light(GOLD, 0.3), GOLD_DK, 86, 110))
    cv.paint(dish, cylinder(10, 102, GOLD, 0.45, 0.45))
    cv.paint(ellipse((56, 101), 44, 6), light(GOLD, 0.3))
    cv.paint(ellipse((56, 102), 16, 3), GOLD_DK)
    bevel(cv, dish, light(GOLD, 0.6), GOLD_DK, 1.2)
    cv.paint(body.grow(1.5), INK)
    _wax(cv, body, col, top=53, glow_from=(56, 52))
    _wick(cv, 56, 52)
    _flame(cv, (56, 32), 15)


def candle_dripping(cv, col):
    drips = union(box(50, 36, 78, 118, 3), capsule((50, 40), (50, 76), 5), capsule((78, 40), (78, 64), 5), capsule((64, 40), (64, 58), 4))
    outlined(cv, drips)
    _wax(cv, drips, col, top=38, glow_from=(64, 36))
    for x, y1 in ((50, 76), (78, 64), (64, 58)):
        cv.paint(capsule((x - 1.6, 42), (x - 1.6, y1 - 2), 1.2), WHITE, alpha=0.5)
        cv.paint(circle((x, y1), 3.4), light(col, 0.15))
    puddle = ellipse((64, 118), 30, 5)
    cv.paint(puddle.grow(1.5), INK)
    cv.paint(puddle, light(col, 0.15))
    _wick(cv, 64, 36, 9)
    _flame(cv, (64, 16), 13)


def candle_tealight(cv, col):
    cup = union(box(14, 76, 114, 110, 8), ellipse((64, 76), 50, 10))
    outlined(cv, cup)
    cv.paint(cup, cylinder(14, 114, (196, 204, 212), 0.45, 0.5))
    for x in range(22, 112, 8):
        cv.paint(capsule((x, 84), (x, 106), 0.7), (110, 118, 126), alpha=0.6)
    cv.paint(ellipse((64, 76), 46, 8), (150, 158, 166))
    cv.paint(ellipse((64, 77), 42, 6.5), mc.vertical(light(col, 0.35), col, 71, 84))
    cv.paint(ellipse((64, 77), 18, 3), light(col, 0.6), alpha=0.6)
    _wick(cv, 64, 76, 12)
    _flame(cv, (64, 48), 20)


# ---------------------------------------------------------------- keys


def _shaft_and_bit(double=False):
    shaft = box(58, 50, 70, 116, 3)
    bit = union(box(70, 90, 90, 100, 1.5), box(70, 104, 86, 113, 1.5))
    parts = [shaft, bit, box(55, 52, 73, 60, 2)]
    if double:
        parts.append(union(box(38, 90, 58, 100, 1.5), box(42, 104, 58, 113, 1.5)))
    return union(*parts)


def _key(cv, col, bow, hole, double=False):
    silhouette = union(bow, _shaft_and_bit(double))
    outlined(cv, silhouette)
    cv.paint(silhouette, cylinder(silhouette.bbox[0], silhouette.bbox[2], col, 0.55, 0.45))
    cv.paint(_shaft_and_bit(double), cylinder(58, 70, col, 0.6, 0.5))
    bevel(cv, bow, light(col, 0.7), dark(col, 0.5), 1.8)
    # The collar between bow and shaft, and notches in the bit.
    cv.paint(box(55, 52, 73, 60, 2), mc.vertical(light(col, 0.5), dark(col, 0.4), 52, 60))
    for y in (64, 68):
        cv.paint(capsule((59, y), (69, y), 0.7), dark(col, 0.5), alpha=0.8)
    cv.paint(box(78, 90, 82, 100), dark(col, 0.55), alpha=0.7)
    inner_shadow(cv, silhouette, dark(col, 0.65), alpha=0.5, depth=3)
    if hole is not None:
        cv.paint(hole.grow(OUTLINE * 0.6), INK)
        _clear(cv, hole)
        cv.paint(subtract(hole.grow(2.2), hole), dark(col, 0.5), alpha=0.9)
    cv.paint(capsule((61, 62), (61, 110), 1.2), WHITE, alpha=0.55)
    specular(cv, (60, 64), 1.5, alpha=0.8)


def _clear(cv, shape):
    """Punches a transparent hole."""
    x0, y0, x1, y1 = shape.bbox
    for y in range(max(0, int(y0) - 1), min(cv.h, int(y1) + 2)):
        for x in range(max(0, int(x0) - 1), min(cv.w, int(x1) + 2)):
            cov = max(0.0, min(1.0, 0.5 - shape.d(x + 0.5, y + 0.5)))
            if cov > 0:
                p = cv.px[y * cv.w + x]
                for c in range(4):
                    p[c] *= 1 - cov


def key_round(cv, col):
    _key(cv, col, circle((64, 30), 25), circle((64, 30), 11))
    cv.paint(ring((64, 30), 18, 1.2), dark(col, 0.45), alpha=0.8)
    specular(cv, (52, 18), 2.0)


def key_heart(cv, col):
    _key(cv, col, heart((64, 30), 22), heart((64, 30), 10))
    specular(cv, (50, 20), 2.0)


def key_clover(cv, col):
    bow = union(circle((64, 14), 13), circle((48, 36), 13), circle((80, 36), 13), circle((64, 32), 10))
    _key(cv, col, bow, circle((64, 30), 5.5))
    for c in ((64, 14), (48, 36), (80, 36)):
        cv.paint(ring(c, 7, 1.0), dark(col, 0.45), alpha=0.8)
    specular(cv, (58, 8), 1.8)


def key_diamond(cv, col):
    bow = polygon([(64, 2), (92, 30), (64, 58), (36, 30)]).grow(2)
    _key(cv, col, bow, polygon([(64, 18), (76, 30), (64, 42), (52, 30)]))
    cv.paint(polygon([(64, 9), (85, 30), (64, 51), (43, 30)]), dark(col, 0.45), mode="stroke", width=1.0)
    specular(cv, (52, 20), 1.8)


def key_crown(cv, col):
    bow = union(polygon([(38, 46), (38, 10), (51, 26), (64, 6), (77, 26), (90, 10), (90, 46)]), box(36, 40, 92, 52, 3))
    _key(cv, col, bow, None, double=True)
    for x, y in ((38, 12), (64, 8), (90, 12)):
        cv.paint(circle((x, y), 3.6).grow(1), INK)
        cv.paint(circle((x, y), 3.6), light(col, 0.5))
    gem = circle((64, 32), 6)
    cv.paint(gem.grow(1.2), INK)
    cv.paint(gem, radial((64, 32), 6, (232, 72, 72), 0.5, 0.3))
    specular(cv, (62, 30), 1.3)


def key_gem(cv, col):
    _key(cv, col, circle((64, 30), 26), None)
    gem = regular((64, 30), 14, 6, math.pi / 6)
    cv.paint(gem.grow(2), INK)
    cv.paint(gem, radial((64, 30), 14, light(col, 0.1), 0.5, 0.35))
    inner = regular((64, 30), 7, 6, math.pi / 6)
    for i in range(6):
        a1 = math.pi / 6 + i * math.pi / 3
        a2 = a1 + math.pi / 3
        p1 = (64 + math.cos(a1) * 14, 30 + math.sin(a1) * 14)
        p2 = (64 + math.cos(a2) * 14, 30 + math.sin(a2) * 14)
        q1 = (64 + math.cos(a1) * 7, 30 + math.sin(a1) * 7)
        q2 = (64 + math.cos(a2) * 7, 30 + math.sin(a2) * 7)
        shade = math.cos(a1 + math.pi / 6 + math.pi * 0.75)
        c = light(col, shade * 0.5) if shade > 0 else dark(col, -shade * 0.4)
        cv.paint(polygon([p1, p2, q2, q1]), c)
    cv.paint(inner, light(col, 0.55))
    for i in range(10):
        a = i * math.pi / 5
        cv.paint(circle((64 + math.cos(a) * 21, 30 + math.sin(a) * 21), 1.5), light(col, 0.6))
    glint(cv, (58, 24), 4.5)


# ---------------------------------------------------------------- moons


def _moon_surface(cv, shape, col, seed):
    pale = light(col, 0.72)
    cv.paint(shape, lambda x, y: mix(pale, light(col, 0.22), math.hypot(x - 46, y - 44) / 92))
    # Maria: broad darker patches.
    for (x, y), (rx, ry) in (((70, 50), (18, 12)), ((52, 82), (14, 10)), ((82, 82), (10, 8))):
        cv.paint(intersect(ellipse((x, y), rx, ry), shape), light(col, 0.4), alpha=0.5)
    # Craters: a shadowed bowl with a lit far rim.
    for (x, y), r in (((50, 50), 8), ((78, 72), 10), ((60, 90), 6), ((84, 42), 5), ((36, 74), 4.5)):
        cv.paint(intersect(circle((x, y), r), shape), light(col, 0.2), alpha=0.8)
        cv.paint(intersect(subtract(circle((x, y), r), shifted(circle((x, y), r), 2, 2)), shape), dark(col, 0.25), alpha=0.6)
        cv.paint(intersect(subtract(circle((x, y), r), shifted(circle((x, y), r), -1.5, -1.5)), shape), WHITE, alpha=0.6)
    speckle(cv, shape, light(col, 0.3), 10, seed, 0.6, 1.4, alpha=0.6)
    inner_shadow(cv, shape, dark(col, 0.3), alpha=0.6, depth=6)
    rim_light(cv, shape, WHITE, alpha=0.45, depth=2.5)


def _night(cv, shape, col):
    cv.paint(shape, mc.vertical(dark(col, 0.6), dark(col, 0.78), shape.bbox[1], shape.bbox[3]))
    speckle(cv, shape, dark(col, 0.45), 6, 3, 2, 5, alpha=0.5)


def moon_full(cv, col):
    disc = circle((64, 64), 50)
    outlined(cv, disc, glow=col)
    _moon_surface(cv, disc, col, 31)


def moon_crescent(cv, col, mirror=False):
    off = -24 if not mirror else 24
    shape = subtract(circle((64, 64), 50), circle((64 + off, 56), 44))
    outlined(cv, shape, glow=col)
    _moon_surface(cv, shape, col, 37 if mirror else 41)
    glint(cv, (64 + off * 0.9, 56), 6, light(col, 0.7), col)


def moon_waxing(cv, col):
    moon_crescent(cv, col)


def moon_waning(cv, col):
    moon_crescent(cv, col, mirror=True)


def moon_half(cv, col):
    disc = circle((64, 64), 50)
    outlined(cv, disc, glow=col)
    _night(cv, disc, col)
    lit = intersect(disc, Shape(lambda x, y: 64 - x, (64, 0, SIZE, SIZE)))
    _moon_surface(cv, lit, col, 43)
    cv.paint(capsule((64, 18), (64, 110), 2.2), light(col, 0.5), alpha=0.35, mode="glow", glow=3)


def moon_gibbous(cv, col):
    disc = circle((64, 64), 50)
    outlined(cv, disc, glow=col)
    _night(cv, disc, col)
    lit = union(intersect(disc, Shape(lambda x, y: 64 - x, (64, 0, SIZE, SIZE))), intersect(disc, ellipse((64, 64), 26, 50)))
    _moon_surface(cv, lit, col, 47)


def moon_eclipse(cv, col):
    disc = circle((64, 64), 50)
    outlined(cv, disc, glow=col, glow_size=10)
    cv.paint(disc, radial((64, 64), 50, dark(col, 0.45), 0.2, 0.5))
    cv.paint(ring((64, 64), 47.5, 5), light(col, 0.55))
    cv.paint(ring((64, 64), 47.5, 7), light(col, 0.5), alpha=0.5, mode="glow", glow=4)
    inner = circle((64, 64), 44)
    for (x, y), r in (((50, 50), 8), ((78, 72), 10), ((60, 90), 6)):
        cv.paint(intersect(circle((x, y), r), inner), dark(col, 0.65), alpha=0.7)
        cv.paint(intersect(subtract(circle((x, y), r), shifted(circle((x, y), r), -1.5, -1.5)), inner), col, alpha=0.5)
    glint(cv, (98, 30), 6, light(col, 0.75), col)


# ---------------------------------------------------------------- runes


RUNE_STROKES = {
    # Elder Futhark, on a 0..1 square: fehu, uruz, thurisaz, ansuz, raidho, kenaz.
    "fehu": [((0.3, 0.05), (0.3, 0.95)), ((0.3, 0.45), (0.75, 0.15)), ((0.3, 0.7), (0.75, 0.4))],
    "uruz": [((0.28, 0.95), (0.28, 0.05)), ((0.28, 0.05), (0.72, 0.35)), ((0.72, 0.35), (0.72, 0.95))],
    "thurisaz": [((0.32, 0.05), (0.32, 0.95)), ((0.32, 0.25), (0.72, 0.5)), ((0.72, 0.5), (0.32, 0.75))],
    "ansuz": [((0.3, 0.05), (0.3, 0.95)), ((0.3, 0.1), (0.72, 0.38)), ((0.3, 0.38), (0.72, 0.66))],
    "raidho": [((0.3, 0.05), (0.3, 0.95)), ((0.3, 0.05), (0.7, 0.28)), ((0.7, 0.28), (0.3, 0.5)), ((0.3, 0.5), (0.72, 0.95))],
    "kenaz": [((0.68, 0.1), (0.3, 0.5)), ((0.3, 0.5), (0.68, 0.9))],
}


def _rune(cv, col, name, stone, seed):
    outlined(cv, stone)
    stone_col = mix(STONE, col, 0.12)
    cv.paint(stone, radial((64, 60), 60, stone_col, 0.3, 0.45))
    speckle(cv, stone, dark(stone_col, 0.35), 22, seed, 0.6, 1.8, alpha=0.6)
    speckle(cv, stone, light(stone_col, 0.35), 12, seed + 1, 0.5, 1.2, alpha=0.6)
    bevel(cv, stone, light(stone_col, 0.55), dark(stone_col, 0.5), 3.0)
    inner_shadow(cv, stone, dark(stone_col, 0.6), alpha=0.6, depth=5)
    # A hairline crack and a chip on the edge.
    x0, y0, x1, y1 = stone.bbox
    crack = union(capsule((x1 - 18, y0 + 14), (x1 - 26, y0 + 26), 0.8), capsule((x1 - 26, y0 + 26), (x1 - 22, y0 + 36), 0.7))
    cv.paint(crack, dark(stone_col, 0.6))
    cv.paint(shifted(crack, 1, 1), light(stone_col, 0.4), alpha=0.6)
    gx0, gy0, gx1, gy1 = 34, 26, 94, 102
    strokes = union(*[capsule((gx0 + a[0] * (gx1 - gx0), gy0 + a[1] * (gy1 - gy0)), (gx0 + b[0] * (gx1 - gx0), gy0 + b[1] * (gy1 - gy0)), 5) for a, b in RUNE_STROKES[name]])
    # Carved: a dark groove, lit on its lower edge, glowing from within.
    cv.paint(strokes, col, alpha=0.6, mode="glow", glow=7)
    cv.paint(strokes.grow(1.2), dark(stone_col, 0.7))
    cv.paint(shifted(strokes, 1.4, 1.6), light(stone_col, 0.45), alpha=0.8)
    cv.paint(strokes.grow(-0.6), mc.vertical(light(col, 0.55), col, gy0, gy1))
    cv.paint(strokes.grow(-3.0), light(col, 0.8), alpha=0.8)


def rune_fehu(cv, col):
    _rune(cv, col, "fehu", box(22, 10, 106, 118, 22), 51)


def rune_uruz(cv, col):
    _rune(cv, col, "uruz", ellipse((64, 64), 46, 56), 53)


def rune_thurisaz(cv, col):
    _rune(cv, col, "thurisaz", box(20, 14, 108, 114, 10), 57)


def rune_ansuz(cv, col):
    _rune(cv, col, "ansuz", polygon([(30, 12), (104, 20), (110, 108), (20, 114)]).grow(4), 59)


def rune_raidho(cv, col):
    _rune(cv, col, "raidho", regular((64, 64), 58, 6, math.pi / 2), 61)


def rune_kenaz(cv, col):
    _rune(cv, col, "kenaz", box(24, 8, 104, 120, 36), 67)


# ---------------------------------------------------------------- catalog

THEMES = {
    "potions": [potion_round, potion_cone, potion_vial, potion_square, potion_heart, potion_phial],
    "crystals": [crystal_prism, crystal_cluster, crystal_diamond, crystal_octahedron, crystal_round, crystal_shard],
    "scrolls": [scroll_rolled, scroll_open, scroll_sealed, scroll_hanging, scroll_bundle, scroll_curl],
    "skulls": [skull_plain, skull_horned, skull_crossbones, skull_cracked, skull_crowned, skull_glowing],
    "orbs": [orb_stand, orb_ringed, orb_eye, orb_swirl, orb_starry, orb_banded],
    "candles": [candle_tall, candle_pillar, candle_trio, candle_holder, candle_dripping, candle_tealight],
    "keys": [key_round, key_heart, key_clover, key_diamond, key_crown, key_gem],
    "moons": [moon_full, moon_waxing, moon_half, moon_gibbous, moon_waning, moon_eclipse],
    "runes": [rune_fehu, rune_uruz, rune_thurisaz, rune_ansuz, rune_raidho, rune_kenaz],
}


def write_preview(path, done):
    """A contact sheet: a row per theme, each icon at 16, 32 and 64 px over
    the game's dark panel and its teal tile fill."""
    col_w, row_h = 128, 76
    themes = sorted({name for name, _, _ in done}, key=list(THEMES).index)
    sheet = Canvas(col_w * 6, row_h * len(themes))
    for name, slot, cv in done:
        x0, y0 = slot * col_w, themes.index(name) * row_h
        sheet.paint(box(x0, y0, x0 + col_w, y0 + row_h), (8, 22, 32))
        sheet.paint(box(x0 + 2, y0 + 44, x0 + 42, y0 + 72, 3), (14, 62, 68))
        mc._blit(sheet, cv.downscale(2), x0 + 50, y0 + 6)
        mc._blit(sheet, cv.downscale(4), x0 + 6, y0 + 4)
        mc._blit(sheet, cv.downscale(8), x0 + 14, y0 + 50)
    sheet.write_png(path)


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
    unknown = [n for n in names if n not in THEMES]
    if unknown:
        sys.exit(f"unknown theme(s): {', '.join(unknown)}; known: {', '.join(THEMES)}")
    os.makedirs(OUT_DIR, exist_ok=True)

    done = []
    for name in names or THEMES:
        for slot, draw in enumerate(THEMES[name]):
            cv = Canvas()
            draw(cv, SLOTS[slot])
            relight(cv)
            path = os.path.join(OUT_DIR, f"{name}_{slot + 1}.png")
            cv.write_png(path)
            done.append((name, slot, cv))
        print(f"{name:9} -> {os.path.relpath(os.path.join(OUT_DIR, name))}_1..6.png")
    if preview:
        write_preview(preview, done)
        print(f"preview -> {preview}")


if __name__ == "__main__":
    main(sys.argv[1:])

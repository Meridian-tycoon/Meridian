"""The Roblox city streets in Blender: your shops, the kit that sits on the map's plain building boxes, and the landmarks.

    pip install bpy
    python3 roblox/tools/blender/export_units.py city     # writes Shared/BaseUnits/Mesh_<name>.lua

Game axes (y up), metres, front of a shop towards +z. The roof pieces ("cap", "crown", "gable") are 1 x 1 x 1 and stretched
over the box they sit on (Shared/CityLook.lua); the rest keeps its size. The material "Accent" is white: the game paints it
in the shop's own colour. No names, logos or signs with text.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
import build_base as K  # noqa: E402  (its helpers and colours)
from build_base import aircon, bx, cyl, g, lathe, pipe, poly  # noqa: E402

B.COL.update({
    "Accent": ("ffffff", 0.7, 0), "Wall": ("8d867b", 0.9, 0), "WallDk": ("5a5751", 0.9, 0), "Stone": ("a59d90", 0.9, 0), "Lit": ("ffe2a0", 0.4, 0),
    "Roof": ("3c444e", 0.9, 0), "RoofEdge": ("59636f", 0.8, 0), "Tile": ("5d4038", 0.9, 0), "TileDk": ("4a322c", 0.9, 0), "Plant": ("3f5a3a", 0.95, 0),
    "Iron": ("7a6450", 0.7, 0.1), "IronDk": ("5f4d3d", 0.7, 0.1), "Tower": ("b9bdc2", 0.7, 0), "TowerDk": ("8c9299", 0.7, 0), "Sky": ("7f9ab3", 0.25, 0.2), "SkyDk": ("5c7690", 0.3, 0.2),
})


def shop(floors):
    """A corner shop, 14 x 10 m, 1 to 3 floors: lit display windows, a striped awning, flats above, plant on the roof."""
    h = 4.4 * floors + .6
    w, d, f = 14, 10, 5.0
    bx("WallDk", w + .3, .35, d + .3, 0, 0, 0)
    bx("Wall", w, h, d, 0, 0, 0)
    # corner piers and the shop front
    for x in (-6.75, 6.75):
        bx("Stone", .7, h, .5, x, 0, f, hide=[(0, 0, -1)])
    bx("WallDk", 12.8, 3.1, .12, 0, .1, f, hide=[(0, 0, -1)])
    for x in (-4.1, 4.1):
        bx("Lit", 4.3, 2.0, .1, x, .75, f + .08, hide=[(0, 0, -1)])
        bx("Stone", 4.6, .5, .3, x, .2, f + .05, hide=[(0, 0, -1)])
        for q in (-1.05, 1.05):
            bx("WallDk", .09, 2.0, .1, x + q, .75, f + .12, hide=[(0, 0, -1)])
        for i, q in enumerate((-1.5, -.5, .5, 1.5)):  # goods in the window
            bx("Accent" if i % 2 else "Wood", .55, .45 + .2 * (i % 3), .08, x + q, .75, f + .1, hide=[(0, 0, -1)])
    bx("Lit", 1.5, 2.3, .1, 0, .2, f + .08, hide=[(0, 0, -1)])
    for x in (-.8, 0, .8):
        bx("WallDk", .1, 2.4, .14, x, .2, f + .12, hide=[(0, 0, -1)])
    bx("Stone", 2.6, .16, 1.0, 0, 0, f + .5)
    # sign board with two lamps, then the awning under it
    bx("Accent", 12.6, .95, .25, 0, 3.45, f + .12, hide=[(0, 0, -1)])
    bx("WallDk", 12.9, .12, .4, 0, 4.4, f + .15)
    for x in (-3.6, 0, 3.6):
        pipe("MetalDk", [(x, 4.5, f + .1), (x, 4.75, f + .6)], .04)
        bx("Lit", .5, .12, .22, x, 4.68, f + .7)
    n = 12
    for i in range(n):
        a, b = -6.3 + 12.6 * i / n, -6.3 + 12.6 * (i + 1) / n
        m = "Accent" if i % 2 else "White2"
        top, low = [(a, 3.42, f + .1), (b, 3.42, f + .1)], [(b, 2.75, f + 1.9), (a, 2.75, f + 1.9)]
        poly(m, [top + low, [(p[0], p[1] - .04, p[2]) for p in (top + low)][::-1], low[::-1] + [(a, 2.5, f + 1.9), (b, 2.5, f + 1.9)][::1]])
    # flats above
    for k in range(1, floors):
        y = 4.4 * k + 1.2
        for s, z in ((1, f), (-1, -f)):
            for x in (-4.4, 0, 4.4):
                win(x, y, z, 2.2, 1.9, s, k * 3 + x)
        for s in (-1, 1):
            for z in (-2.5, 2.5):
                win(s * 7, y, z, 1.8, 1.9, s, k + z, "x")
        bx("Stone", w + .3, .25, d + .3, 0, 4.4 * k + .15, 0)
        if k == 1:  # a balcony with plants
            bx("WallDk", 3.4, .16, 1.0, 0, y - .35, f + .5)
            K.rail("MetalDk", [(-1.65, y - .2, f + .1), (-1.65, y - .2, f + .95), (1.65, y - .2, f + .95), (1.65, y - .2, f + .1)], .03, .8, 1.1)
    # side and back doors, bins, a drain pipe
    bx("Door", 1.1, 2.2, .1, 3, .1, -f, hide=[(0, 0, 1)])
    for i in range(2):
        bx("OliveDk", .8, 1.1, .7, -3 + i, 0, -f - .5)
    pipe("MetalDk", [(-7.05, .1, 3.6), (-7.05, h, 3.6)], .07)
    # roof: coloured cornice, parapet, plant and a hatch
    bx("Accent", w + .6, .3, d + .6, 0, h - .1, 0)
    for s in (-1, 1):
        bx("Stone", w + .4, .55, .3, 0, h + .2, s * (d / 2))
        bx("Stone", .3, .55, d, s * (w / 2), h + .2, 0)
    bx("Roof", w - .2, .06, d - .2, 0, h + .2, 0)
    aircon(-3.6, h + .26, -1.8, 2.0, 1.0, 1.4)
    aircon(-.9, h + .26, -1.8, 1.6, .9, 1.3)
    bx("Wall", 2.4, 2.0, 2.4, 4.4, h + .2, -2.6)
    bx("Accent", 2.7, .16, 2.7, 4.4, h + 2.2, -2.6)
    bx("Door", .9, 1.7, .08, 4.4, h + .25, -1.38)
    # projecting sign on the corner: a plain coloured disc
    pipe("MetalDk", [(6.2, 5.3 if floors > 1 else 4.2, f), (6.2, 5.3 if floors > 1 else 4.2, f + 1.7)], .06)
    lathe("Accent", [(0, -.09), (.75, -.09), (.75, .09), (0, .09)], g(6.2, 4.5 if floors > 1 else 3.9 + .3, f + 1.25), "x", 18)


def win(x, y, z, w, h, s, seed, axis="z"):
    """Flat window with a sill; about half of them are lit."""
    m = "Lit" if int(abs(seed) * 7 + (s > 0)) % 5 < 3 else "Window"
    H = [(0, 0, -s)] if axis == "z" else [(-s, 0, 0)]
    p = lambda m, a, hh, t, da, dy: bx(m, a, hh, t, x + da, y + dy, z, hide=H) if axis == "z" else bx(m, t, hh, a, x, y + dy, z + da, hide=H)  # noqa: E731
    p("Stone", w + .3, h + .25, .16, 0, -.1)
    p(m, w, h, .24, 0, 0)
    p("WallDk", .1, h, .3, 0, 0)
    p("Stone", w + .5, .16, .6, 0, -.22)


# ----------------------------------------------------------------------------- the kit on the map's building boxes
def cap():
    """1 x 1 x 1 flat roof: the roof deck and a parapet, stretched over the box."""
    e = .5
    bx("Roof", 1, .25, 1, 0, 0, 0)
    for s in (-1, 1):
        bx("RoofEdge", 1.02, 1, .03, 0, 0, s * (e - .005))
        bx("RoofEdge", .03, 1, .96, s * (e - .005), 0, 0)


def gable():
    """1 x 1 x 1 house roof with the ridge along x and an overhang."""
    a, b = .53, .56
    for s in (-1, 1):
        t = [(-a, 1, 0), (a, 1, 0), (a, -.06, s * b), (-a, -.06, s * b)]
        poly("Tile", [t, [(p[0], p[1] - .07, p[2]) for p in t][::-1], [t[3], t[2], (a, -.13, s * b), (-a, -.13, s * b)]])
    poly("Wall", [[(-.5, 0, -.5), (-.5, 0, .5), (-.5, .93, 0)]])
    poly("Wall", [[(.5, 0, .5), (.5, 0, -.5), (.5, .93, 0)]])
    bx("TileDk", 1.07, .06, .06, 0, .97, 0)
    bx("Brick", .07, .55, .09, .25, .62, -.16)
    bx("Black", .05, .03, .06, .25, 1.17, -.16)


def crown():
    """1 x 1 x 1 top of a tower: parapet, a set-back plant floor with a lit band and fins."""
    bx("Roof", 1, .04, 1, 0, 0, 0)
    for s in (-1, 1):
        bx("RoofEdge", 1.01, .14, .02, 0, 0, s * .495)
        bx("RoofEdge", .02, .14, .97, s * .495, 0, 0)
    bx("RoofEdge", .74, .5, .7, 0, 0, 0)
    bx("Lit", .75, .05, .71, 0, .5, 0)
    bx("RoofEdge", .76, .1, .72, 0, .55, 0)
    for i in range(7):
        q = -.33 + i * .11
        for s in (-1, 1):
            bx("SkyDk", .015, .46, .02, q, .02, s * .355)
    bx("Roof", .36, .35, .34, -.1, .65, 0)


def plant():
    """Rooftop plant for bigger blocks, about 9 x 6 m: units, duct, stair head, vents."""
    aircon(-3, 0, -1.2, 2.6, 1.5, 2.0)
    aircon(-3, 0, 1.6, 2.6, 1.5, 2.0)
    bx("Metal", 3.4, .6, .6, .2, .5, -1.2)
    bx("Metal", .6, 1.1, .6, 1.8, 0, -1.2)
    bx("WallDk", 2.6, 2.6, 3.0, 3.4, 0, 1.0)
    bx("RoofEdge", 2.9, .16, 3.3, 3.4, 2.6, 1.0)
    bx("Door", .06, 2.0, .9, 2.08, .1, 1.4)
    for x in (-.4, .7):
        cyl("Metal", .3, .8, x, 0, 1.8, 10)
        cyl("MetalDk", .45, .16, x, .8, 1.8, 10, .2)


def tank():
    """Rooftop water tank on legs, 3.4 m across."""
    for a in (-1, 1):
        for b in (-1, 1):
            pipe("MetalDk", [(a * 1.1, 0, b * 1.1), (a * 1.1, 1.9, b * 1.1)], .1, 4)
    bx("MetalDk", 2.7, .15, 2.7, 0, 1.8, 0)
    lathe("Wood", [(1.5, 0), (1.5, 2.6), (1.62, 2.62), (0, 3.6)], g(0, 1.95, 0), "z", 14)
    for y in (2.5, 3.3, 4.1):
        lathe("MetalDk", [(1.51, 0), (1.53, 0), (1.53, .08), (1.51, .08)], g(0, y, 0), "z", 14)


def antenna():
    """Tower-top mast, 16 m, with a red lamp."""
    K.lattice(0, 0, 0, 11, .7, .25, 5, .06)
    pipe("White2", [(0, 11, 0), (0, 15.6, 0)], .12, 6)
    lathe("GlowRed", [(.3, 0), (.3, .3), (0, .5)], g(0, 15.6, 0), "z", 8)
    K.satdish(1.6, 0, 1.2, .9, .5)


# ------------------------------------------------------------------------------------------------- landmarks
def strut(m, a, b, r, n=4, r2=None):
    return B.tube(m, [(g(*a), r), (g(*b), r if r2 is None else r2)], n, closed_ends=False)


def eiffel():
    """330 m iron tower at its real size."""
    outer = [(0, 62), (14, 54), (28, 47), (42, 41), (57, 35.5), (72, 30), (86, 26), (100, 22.5), (115, 19.5)]
    width = lambda y: 25 - 14 * y / 115  # noqa: E731  (one leg)
    for sx in (-1, 1):
        for sz in (-1, 1):
            cs = []
            for y, o in outer:
                i = o - width(y)
                cs.append([(sx * p, y, sz * q) for p, q in ((o, o), (i, o), (i, i), (o, i))])
            for a, b in zip(cs, cs[1:]):
                for k in range(4):
                    strut("Iron", a[k], b[k], 1.25, 4)
                    strut("IronDk", a[k], b[(k + 1) % 4], .55, 3)
                    strut("IronDk", a[(k + 1) % 4], b[k], .55, 3)
                    strut("Iron", b[k], b[(k + 1) % 4], .6, 3)
            bx("Stone", 30, 4, 30, sx * 50, 0, sz * 50)
    n = 12
    for k in range(4):  # the four arches under the first floor
        a = k * math.pi / 2
        T = lambda u, y, o: (u * math.cos(a) - o * math.sin(a), y, u * math.sin(a) + o * math.cos(a))  # noqa: E731,B023
        P = [(37 * math.cos(math.pi * i / n), 14 + 36 * math.sin(math.pi * i / n)) for i in range(n + 1)]
        for r, m, t in ((1, "Iron", 1.0), (1.09, "Iron", .7)):
            for p, q in zip(P, P[1:]):
                strut(m, T(p[0] * r, 14 + (p[1] - 14) * r, 47 - p[1] * .22), T(q[0] * r, 14 + (q[1] - 14) * r, 47 - q[1] * .22), t, 4)
    for y, o, h in ((55, 37.5, 5), (113, 21, 4)):  # first and second floor
        bx("Iron", 2 * o, h, 2 * o, 0, y, 0)
        bx("IronDk", 2 * o + 2, .8, 2 * o + 2, 0, y + h, 0)
        bx("Lit", 2 * o + .3, 1.0, 2 * o + .3, 0, y + h * .45, 0)
        bx("IronDk", 1.3 * o, h, 1.3 * o, 0, y + h, 0)
    ys = [117 + 159 * (i / 11) ** .92 for i in range(12)]
    w = lambda y: 4.2 + 12.5 * (1 - (y - 117) / 159) ** 1.7  # noqa: E731
    for a, b in zip(ys, ys[1:]):
        A, C = [[(p * w(y), y, q * w(y)) for p, q in ((1, 1), (-1, 1), (-1, -1), (1, -1))] for y in (a, b)]
        for k in range(4):
            strut("Iron", A[k], C[k], 1.2, 4)
            strut("IronDk", A[k], C[(k + 1) % 4], .5, 3)
            strut("IronDk", A[(k + 1) % 4], C[k], .5, 3)
            strut("Iron", C[k], C[(k + 1) % 4], .5, 3)
    bx("Iron", 15, 5, 15, 0, 275, 0)
    bx("Lit", 15.3, 1.2, 15.3, 0, 277, 0)
    bx("IronDk", 17, .7, 17, 0, 280, 0)
    lathe("Iron", [(5, 0), (4.5, 8), (3, 13), (1.2, 16)], g(0, 280.5, 0), "z", 10)
    strut("IronDk", (0, 296, 0), (0, 328, 0), 1.1, 6, .3)
    lathe("GlowRed", [(.9, 0), (.9, 1.4), (0, 2.2)], g(0, 327.5, 0), "z", 8)


def cn():
    """553 m tower: tapering three-legged shaft, ring-shaped pod, sky pod and antenna."""
    lathe("Tower", [(7.2, 0), (6.2, 120), (5.4, 335)], g(0, 0, 0), "z", 12)
    for k in range(3):
        a = k * math.tau / 3
        c, s = math.cos(a), math.sin(a)
        prof = [(0, 31), (15, 26), (40, 21), (90, 16.5), (170, 12.5), (260, 9.5), (330, 7.5)]
        for (y0, r0), (y1, r1) in zip(prof, prof[1:]):
            t0, t1 = 2.6 - y0 * .003, 2.6 - y1 * .003
            f = lambda r, t, y: (r * c - t * s, y, r * s + t * c)  # noqa: E731,B023
            poly("Tower", [[f(3, -t0, y0), f(r0, -t0, y0), f(r1, -t1, y1), f(3, -t1, y1)], [f(3, t0, y0), f(3, t1, y1), f(r1, t1, y1), f(r0, t0, y0)],
                           [f(r0, -t0, y0), f(r0, t0, y0), f(r1, t1, y1), f(r1, -t1, y1)]])
        strut("TowerDk", (9.5 * math.cos(a + 1.05), 0, 9.5 * math.sin(a + 1.05)), (6.2 * math.cos(a + 1.05), 332, 6.2 * math.sin(a + 1.05)), 1.0, 4)
    lathe("White2", [(6, 330), (12, 333), (17.5, 335.5), (19, 338), (17.5, 340.5), (14, 341)], g(0, 0, 0), "z", 28)
    lathe("SkyDk", [(17.6, 341), (18.2, 345)], g(0, 0, 0), "z", 28)
    lathe("Lit", [(18.3, 345), (18.3, 346.4)], g(0, 0, 0), "z", 28)
    lathe("Tower", [(18.6, 346.4), (18.6, 347.2), (17, 347.4)], g(0, 0, 0), "z", 28)
    lathe("SkyDk", [(16.6, 347.2), (15.6, 351.5)], g(0, 0, 0), "z", 28)
    lathe("Tower", [(16, 351.5), (15.6, 353), (10, 355), (6, 362), (4.6, 368), (3.4, 446)], g(0, 0, 0), "z", 20)
    lathe("Lit", [(15.7, 351.4), (15.7, 352.2)], g(0, 0, 0), "z", 28)
    lathe("White2", [(3.4, 444), (6.2, 448), (6.2, 452), (3, 456), (2.4, 457)], g(0, 0, 0), "z", 16)
    lathe("SkyDk", [(6.3, 448.6), (6.3, 451)], g(0, 0, 0), "z", 16)
    y = 457
    for i, (h, r) in enumerate(((26, 2.3), (22, 1.8), (20, 1.3), (16, .9), (11, .5))):
        strut("Red" if i % 2 else "White2", (0, y, 0), (0, y + h, 0), r, 8, r * .85)
        y += h
    lathe("GlowRed", [(.9, 0), (.9, 1.5), (0, 2.4)], g(0, y, 0), "z", 8)
    bx("TowerDk", 46, 7, 40, 0, 0, 0)
    bx("Lit", 46.2, 1.2, 40.2, 0, 3, 0)


def burj():
    """828 m tower: three wings of rounded bays that step back one after the other, and a long spire."""
    n = 7
    for k in range(3):
        a = k * math.tau / 3 + math.pi / 6
        for j in range(n):  # j = 0 next to the core .. the outer, lowest bay
            r, w = 9 + j * 6.2, 7.4 - j * .35
            top = 610 - (j * 3 + k) * 27.5
            pts = [(r - 6.5, -w), (r, -w)] + [(r + w * .85 * math.cos(q), w * math.sin(q)) for q in (-1.0, -.35, .35, 1.0)] + [(r, w), (r - 6.5, w)]
            ring = lambda y, s=1.0: [((p * s) * math.cos(a) - (q * s) * math.sin(a), y, (p * s) * math.sin(a) + (q * s) * math.cos(a)) for p, q in pts]  # noqa: E731,B023
            lo, hi = ring(0), ring(top)
            m = "Sky" if (j + k) % 2 else "SkyDk"
            poly(m, [[lo[i], lo[i + 1], hi[i + 1], hi[i]] for i in range(len(pts) - 1)] + [hi])
            for y in (top - 3, top * .72, top * .4):  # plant floors as bands
                b0, b1 = ring(y, 1.012), ring(y + 4, 1.012)
                poly("Tower" if y < top - 4 else "Lit", [[b0[i], b0[i + 1], b1[i + 1], b1[i]] for i in range(len(pts) - 1)])
    lathe("Sky", [(9.5, 0), (9.5, 640), (7, 641)], g(0, 0, 0), "z", 12)
    lathe("SkyDk", [(6.4, 640), (6.2, 690), (4.6, 691)], g(0, 0, 0), "z", 12)
    lathe("Tower", [(4.2, 690), (3.8, 735), (2.6, 736), (2.0, 775), (1.2, 776), (.5, 826)], g(0, 0, 0), "z", 10)
    lathe("GlowRed", [(.9, 0), (.9, 1.5), (0, 2.4)], g(0, 826, 0), "z", 8)
    lathe("Stone", [(62, 0), (62, 3), (58, 5), (0, 5)], g(0, 0, 0), "z", 28)


CITY = {"shop1": lambda: shop(1), "shop2": lambda: shop(2), "shop3": lambda: shop(3), "cap": cap, "gable": gable, "crown": crown, "plant": plant, "tank": tank, "antenna": antenna,
        "eiffel": eiffel, "cn": cn, "burj": burj}
B.UNITS.update(CITY)

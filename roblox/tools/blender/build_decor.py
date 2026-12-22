"""The president's office decor (Shared/PresDecor.lua) in Blender: the 23 things a Leader can buy for the office.

    pip install bpy global-land-mask
    python3 roblox/tools/blender/export_units.py decor     # writes Shared/BaseUnits/Mesh_d_<item>.lua

Game axes (y up), metres, the front towards +z, the middle of the item's footprint (MoreData.PRES_ITEMS size) at 0, 0.
Paintings hang with their back at z = -0.06. The cloth of the two flag stands is drawn in the game (the player's country).
No names, logos or text.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
import bmesh  # noqa: E402
from build_base import bx, cyl, face, g, lathe, pipe  # noqa: E402
from build_rooms import leaf, leaf2  # noqa: E402  (and its colours)

B.COL.update({
    "Bronze": ("80603a", 0.45, 0.3), "BronzeLt": ("9a774a", 0.45, 0.3), "BronzeDk": ("5b4227", 0.5, 0.3), "Mahog": ("643021", 0.5, 0), "MahogLt": ("7b4030", 0.5, 0), "MahogDk": ("43201a", 0.6, 0),
    "PorceW": ("dfe0dc", 0.3, 0), "PorceB": ("27468f", 0.3, 0), "NavyLea": ("28406b", 0.6, 0), "NavyLeaLt": ("35507f", 0.6, 0), "NavyLeaDk": ("1b2c4c", 0.6, 0), "Granite": ("555b63", 0.7, 0), "GraniteDk": ("3e434a", 0.7, 0),
    "RugNavy": ("22396b", 1, 0), "RugNavyDk": ("182a52", 1, 0), "OldSea": ("5b8088", 0.5, 0), "OldLand": ("cbab6c", 0.6, 0), "Dial": ("e2d9bf", 0.6, 0), "Ink": ("1f1c1c", 0.7, 0), "MarbleDk": ("bab4a6", 0.6, 0), "Page": ("cfcabc", 0.9, 0),
    "Glass2": ("a9c0c4", 0.2, 0), "Bottle1": ("8a4a1a", 0.2, 0), "Bottle2": ("2f6a40", 0.2, 0), "Bottle3": ("7a2a2a", 0.2, 0), "Whisky": ("b9742a", 0.2, 0), "Bark": ("6f5136", 0.9, 0),
    "Dusk1": ("3d4f7c", 1, 0), "Dusk2": ("8b6a8e", 1, 0), "Dusk3": ("d58d6c", 1, 0), "Dusk4": ("eabf7c", 1, 0), "Hill1": ("6b6787", 1, 0), "Hill2": ("4f6257", 1, 0), "Hill3": ("37503a", 1, 0), "Hill4": ("263a2a", 1, 0), "River": ("d7a77a", 1, 0),
    "Dark1": ("2a211b", 1, 0), "Dark2": ("3c2e22", 1, 0), "Dark3": ("57422d", 1, 0), "Glim": ("c9924a", 1, 0), "Flame": ("f0d28a", 1, 0), "Coat": ("20252f", 1, 0), "Fruit1": ("9b3b2a", 1, 0), "Fruit2": ("b98a35", 1, 0), "Fruit3": ("5c6d34", 1, 0),
    "Abs1": ("c8503c", 1, 0), "Abs2": ("e0a63a", 1, 0), "Abs3": ("256a78", 1, 0), "Abs4": ("23262e", 1, 0), "Abs5": ("e4ddcd", 1, 0),
})


# ------------------------------------------------------------------------------------------------ helpers
def turned(m, prof, x=0.0, y=0.0, z=0.0, n=16):
    """A smooth open band turned round the upright axis, (radius, height) from bottom to top, seen from outside."""
    o = B.lathe(m, prof, g(x, y, z), "z", n)
    me = o.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if len(f.verts) > 4], context="FACES")  # open at both ends
    bm.to_mesh(me)
    bm.free()
    c = B.Vector(g(x, y, z))
    s = 0.0
    for p in me.polygons:
        v = o.matrix_world @ p.center - c
        s += (p.normal.x * v.x + p.normal.y * v.y) * p.area
    if s < 0:
        me.flip_normals()
    return o


def body(m, rings, n=10):
    """Rounded shape through rings (x, y, z, half width, half depth) from bottom to top."""
    return B.tube(m, [(g(a, b, c), d, w) for a, b, c, w, d in rings], n)


def ball(m, x, y, z, r, n=10, k=5, sy=1.0):
    return B.lathe(m, [(r * math.sin(math.pi * i / k), -r * sy * math.cos(math.pi * i / k)) for i in range(k + 1)], g(x, y, z), "z", n)


def flat(m, pts, z):
    """Picture shape: corners (x, y) counter-clockwise, facing +z."""
    a = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(pts, pts[1:] + pts[:1]))
    face(m, [(x, y, z) for x, y in (pts if a > 0 else pts[::-1])])


def oval(m, x, y, rx, ry, z, n=14, tilt=0.0):
    c, s = math.cos(tilt), math.sin(tilt)
    flat(m, [(x + rx * math.cos(a) * c - ry * math.sin(a) * s, y + rx * math.cos(a) * s + ry * math.sin(a) * c) for a in (i * math.tau / n for i in range(n))], z)


def frame(w, h, y0, b, mats=("GoldDk", "Gold", "GoldDk")):
    """Mitred picture frame w x h with its bottom at y0, b wide. Returns the picture's box x0, y0, x1, y1."""
    prof = [(0, -.06), (0, .035), (.35, .06), (.7, .03), (1, .012)]
    for (u0, d0), (u1, d1), m in zip(prof, prof[1:], (mats[2], mats[1], mats[0], mats[1])):
        def ring(u, d):
            k = u * b  # noqa: B023
            return [(-w / 2 + k, y0 + k, d), (w / 2 - k, y0 + k, d), (w / 2 - k, y0 + h - k, d), (-w / 2 + k, y0 + h - k, d)]
        p, q = ring(u0, d0), ring(u1, d1)
        for i in range(4):
            j = (i + 1) % 4
            face(m, [p[i], p[j], q[j], q[i]])
    if mats[1] == "Gold":  # carved corners
        for x in (-w / 2 + b / 2, w / 2 - b / 2):
            for y in (y0 + b / 2, y0 + h - b / 2):
                bx(mats[1], b * 1.12, b * 1.12, .05, x, y - b * .56, .04, hide=[(0, 0, -1)])
                flat(mats[0], [(x - b * .4, y), (x, y - b * .4), (x + b * .4, y), (x, y + b * .4)], .067)
                flat(mats[1], [(x - b * .2, y), (x, y - b * .2), (x + b * .2, y), (x, y + b * .2)], .069)
    return -w / 2 + b, y0 + b, w / 2 - b, y0 + h - b


def rect(m, x0, y0, x1, y1, z):
    flat(m, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], z)


def wood_feet(xs, zs, h=.1, m="MahogDk", r=.035):
    for x in xs:
        for z in zs:
            lathe(m, [(r * .6, 0), (r, h * .35), (r * .7, h * .7), (r * 1.2, h)], g(x, 0, z), "z", 6)


# ------------------------------------------------------------------------------------------------ plants
def plant_s():
    """Palm in a brass-banded pot, 1.35 m."""
    turned("Oxblood", [(.15, 0), (.17, .06), (.2, .3), (.215, .31), (.215, .36), (.19, .36), (.18, .32)], n=14)
    turned("Brass", [(.182, .09), (.187, .13)], n=14)
    face("Soil", [(.19 * math.cos(-a), .325, .19 * math.sin(-a)) for a in (i * math.tau / 14 for i in range(14))])
    for x, z, h in ((0, 0, .86), (.06, .04, .66), (-.05, .05, .58)):
        pipe("Bark", [(x * .5, .3, z * .5), (x, h, z)], .024)
    for x, z, h, n, R in ((0, 0, .86, 7, .34), (.06, .04, .66, 5, .27), (-.05, .05, .58, 5, .25)):
        for i in range(n):
            a = i * math.tau / n + h * 3
            c, s = math.cos(a), math.sin(a)
            r = R * (.85 + .15 * (i % 3) / 2)
            path = [(0, 0, .0), (.35, .2, .035), (.7, .2, .05), (1, .02, .012)]
            m = ("Leaf", "LeafLt", "LeafDk")[(i + n) % 3]
            for (k0, y0, w0), (k1, y1, w1) in zip(path, path[1:]):
                for side in (-1, 1):  # a frond folded along its middle
                    P = [(x + c * r * k0, h + y0, z + s * r * k0), (x + c * r * k1, h + y1, z + s * r * k1),
                         (x + c * r * k1 - s * side * w1, h + y1 - w1 * .7, z + s * r * k1 + c * side * w1), (x + c * r * k0 - s * side * w0, h + y0 - w0 * .7, z + s * r * k0 + c * side * w0)]
                    P = P if w0 else P[:3]
                    face(m, P)
                    face("LeafDk", [(q[0], q[1] - .004, q[2]) for q in P][::-1])


def plant_l():
    """Tall fig tree in a planter, 2.6 m."""
    bx("PlasterDk", .56, .46, .56, 0, .04, 0)
    bx("SteelDk", .5, .04, .5, 0, 0, 0)
    bx("Brass", .58, .04, .58, 0, .46, 0)
    bx("Soil", .48, .01, .48, 0, .496, 0)
    rnd = random.Random(5)
    trunk = [(0, .5, 0), (.03, .95, .02), (-.02, 1.4, -.02), (.02, 1.95, .02)]
    pipe("Bark", trunk, .034)
    tips = [(.02, 2.05, .02)]
    for a, y, r, u in ((.4, 1.2, .2, .36), (2.2, 1.35, .2, .4), (3.9, 1.45, .2, .36), (5.3, 1.1, .19, .34), (1.2, 1.7, .16, .34), (4.6, 1.75, .15, .34)):
        e = (r * math.cos(a), y + u, r * math.sin(a))
        pipe("Bark", [(0, y, 0), (e[0] * .6, y + u * .45, e[2] * .6), e], .016)
        tips.append(e)
    for i, (x, y, z) in enumerate(tips):
        for q in range(12):
            a, h = q * 2.4 + i, -.34 + q * .05
            r = .2 + rnd.random() * .08
            x0, z0 = x * (1 + min(0, h) * .8), z * (1 + min(0, h) * .8)
            r = min(r, .36 - max(0, x0 * math.cos(a) + z0 * math.sin(a)))
            leaf(x0, y + h, z0, a, r, .06 + rnd.random() * .1, .07, ("Leaf", "LeafDk", "LeafLt", "Leaf")[(q + i) % 4])


# ------------------------------------------------------------------------------------------------ rugs (they may lie on the state carpet)
def rugbase(w, d, m, fringe):
    bx(m, w, .036, d, 0, 0, 0)
    for s in (-1, 1):
        n = int(d / .08)
        for i in range(n):
            z = -d / 2 + (i + .5) * d / n
            face(fringe, [(s * (w / 2 - .06), .038, z + .025 * s), (s * w / 2, .038, z + .015 * s), (s * w / 2, .038, z - .015 * s), (s * (w / 2 - .06), .038, z - .025 * s)])


def lay(m, w, d, y, cut=0.0):
    a, b = w / 2, d / 2
    P = [(-a + cut, b), (a - cut, b), (a, b - cut), (a, -b + cut), (a - cut, -b), (-a + cut, -b), (-a, -b + cut), (-a, b - cut)] if cut else [(-a, b), (a, b), (a, -b), (-a, -b)]
    face(m, [(x, y, z) for x, z in P])


def rug_red():
    rugbase(3, 2, "CarpetDk", "Gold")
    for m, k, y, c in (("Gold", .16, .039, 0), ("Carpet", .2, .042, 0), ("Gold", .44, .045, 0), ("CarpetIn", .48, .048, 0), ("Gold", 1.1, .051, .22), ("CarpetDk", 1.16, .054, .2)):
        lay(m, 3 - k, 2 - k, y, c)
    for s in (-1, 1):  # flowers in the border
        for i in range(13):
            for q in (0, math.pi / 2):
                leaf2("Gold", -1.2 + i * .2, .045 + q * .001, s * .84, q, -.05, .05, .02, 1)
        for i in range(7):
            for q in (0, math.pi / 2):
                leaf2("Gold", s * 1.34, .045 + q * .001, -.6 + i * .2, q, -.05, .05, .02, 1)
        for t in (-1, 1):  # corner sprays
            for a, r in ((.3, .3), (.785, .4), (1.27, .3)):
                leaf2("Gold", s * 1.2, .051, t * .7, math.atan2(-t * math.sin(a), -s * math.cos(a)), .03, r, .045, 1)
    for i in range(8):
        a = i * math.tau / 8
        leaf2("Gold", 0, .057, 0, a, .05, .32 if i % 2 == 0 else .24, .05, 1)
        leaf2("CarpetIn", 0, .06, 0, a, .09, .26 if i % 2 == 0 else .19, .025, 1)
    for s in (-1, 1):
        leaf2("Gold", s * .55, .057, 0, 0, -.16, .16, .09, 1)


def rug_gold():
    rugbase(4, 2.6, "RugNavyDk", "Gold")
    for m, k, y in (("Gold", .16, .039), ("RugNavy", .22, .042), ("Gold", .56, .045), ("RugNavyDk", .61, .048)):
        lay(m, 4 - k, 2.6 - k, y)
    for s in (-1, 1):  # a Greek key border
        for i in range(18):
            x = -1.7 + i * .2
            for a, b, c, e in ((-.07, -.06, .14, .02), (-.07, -.04, .02, .08), (-.07, .04, .1, .02), (.01, -.01, .02, .05)):
                face("Gold", [(x + a, .045, s * 1.11 + b + e), (x + a + c, .045, s * 1.11 + b + e), (x + a + c, .045, s * 1.11 + b), (x + a, .045, s * 1.11 + b)])
        for i in range(10):
            z = -.9 + i * .2
            for a, b, c, e in ((-.06, -.07, .12, .02), (-.06, -.05, .02, .12), (.04, -.05, .02, .08), (-.01, .03, .07, .02)):
                face("Gold", [(s * 1.8 + a, .045, z + b + e), (s * 1.8 + a + c, .045, z + b + e), (s * 1.8 + a + c, .045, z + b), (s * 1.8 + a, .045, z + b)])
        for t in (-1, 1):
            for a, r in ((.25, .45), (.6, .62), (.97, .62), (1.32, .45)):
                leaf2("Gold", s * 1.62, .051, t * .92, math.atan2(-t * math.sin(a), -s * math.cos(a)), .04, r, .05, 1)

    def disc(m, r, y, n=32):
        face(m, [(r * math.cos(a), y, -r * math.sin(a)) for a in (i * math.tau / n for i in range(n))])
    for m, r, y in (("Gold", .9, .051), ("RugNavy", .85, .054), ("Gold", .6, .057), ("RugNavyDk", .57, .06)):
        disc(m, r, y)
    for i in range(24):  # laurel ring
        a = i * math.tau / 24
        leaf2("Gold", .725 * math.cos(a), .057, .725 * math.sin(a), a + math.pi / 2 + (.5 if i % 2 else -.5), -.09, .09, .03, 1)
    for i in range(16):  # star, with a light and a dark half on every point
        k = i // 2
        a, b = k * math.tau / 8, k * math.tau / 8 + (1 if i % 2 else -1) * math.pi / 8
        r = .5 if k % 2 == 0 else .32
        P = [(0, .064, 0), (r * math.cos(a), .064, r * math.sin(a)), (.15 * math.cos(b), .064, .15 * math.sin(b))]
        face("Gold" if i % 2 else "GoldDk", P[::-1] if i % 2 else P)


# ------------------------------------------------------------------------------------------------ paintings
def paint_land():
    """Rolling hills at dusk, 1.6 x 1.05 m."""
    x0, y0, x1, y1 = frame(1.6, 1.05, 1.3, .13)
    w, h = x1 - x0, y1 - y0
    ys = [.42, .56, .68, .82, 1]
    rect("Dusk4", x0, y0, x1, y0 + h * ys[0], .0)
    for m, a, b in (("Dusk4", 0, 1), ("Dusk3", 1, 2), ("Dusk2", 2, 3), ("Dusk1", 3, 4)):
        rect(m, x0, y0 + h * ys[a], x1, y0 + h * ys[b], .0)
    oval("Flame", x0 + w * .64, y0 + h * .5, .085, .085, .003, 16)
    for x, y, r in ((.2, .74, .16), (.36, .7, .12), (.8, .78, .15)):
        oval("Dusk3", x0 + w * x, y0 + h * y, r, .018, .003, 10)
    rnd = [(.0, 0), (.6, 1.3), (1.1, 2.9), (.3, 4.4)]
    for k, (m, base, amp) in enumerate((("Hill1", .5, .05), ("Hill2", .4, .07), ("Hill3", .27, .07), ("Hill4", .13, .05))):
        top = [(x0 + w * i / 14, y0 + h * (base + amp * math.sin(i * .55 + rnd[k][1]) + amp * .4 * math.sin(i * 1.3 + k))) for i in range(15)]
        for p, q in zip(top, top[1:]):
            flat(m, [(p[0], y0), (q[0], y0), q, p], .006 + k * .004)
    flat("River", [(x0 + w * .42, y0 + h * .3), (x0 + w * .46, y0 + h * .3), (x0 + w * .56, y0 + h * .17), (x0 + w * .46, y0 + h * .1), (x0 + w * .4, y0), (x0 + w * .22, y0), (x0 + w * .36, y0 + h * .11), (x0 + w * .47, y0 + h * .19)], .0205)
    for x, s in ((.08, 1.25), (.145, .95), (.83, 1.1), (.9, 1.4), (.955, 1.0)):  # poplars
        oval("Hill4", x0 + w * x, y0 + h * (.12 + .16 * s), .026 * s, .15 * s, .021, 10)


def paint_port():
    """A stern ancestor, 1.1 x 1.4 m."""
    x0, y0, x1, y1 = frame(1.1, 1.4, 1.15, .14)
    w, h = x1 - x0, y1 - y0
    X, Y = lambda k: x0 + w * k, lambda k: y0 + h * k
    rect("Dark2", x0, y0, x1, y1, 0)
    oval("Dark3", X(.5), Y(.66), w * .4, h * .3, .002, 18)
    flat("Drape", [(X(.8), Y(1)), (X(1), Y(1)), (X(1), Y(.25)), (X(.9), Y(.4)), (X(.86), Y(.7))], .004)
    flat("DrapeDk", [(X(.9), Y(1)), (X(1), Y(1)), (X(1), Y(.3)), (X(.94), Y(.55))], .006)
    flat("Coat", [(X(.06), Y(0)), (X(.94), Y(0)), (X(.88), Y(.32)), (X(.74), Y(.43)), (X(.26), Y(.43)), (X(.12), Y(.32))], .008)
    flat("Paper", [(X(.4), Y(.45)), (X(.6), Y(.45)), (X(.56), Y(.2)), (X(.5), Y(.12)), (X(.44), Y(.2))], .010)
    for s in (-1, 1):
        flat("Dark1", [(X(.5 + s * .12), Y(.46)), (X(.5 + s * .22), Y(.42)), (X(.5 + s * .13), Y(.2)), (X(.5), Y(.08)), (X(.5 + s * .07), Y(.2))], .012)
    flat("Tie", [(X(.44), Y(.41)), (X(.5), Y(.385)), (X(.56), Y(.41)), (X(.56), Y(.35)), (X(.5), Y(.375)), (X(.44), Y(.35))], .013)
    for i in range(3):
        oval("Gold", X(.5), Y(.06 + i * .055) - .02, .009, .009, .014, 6)
    rect("Skin", X(.43), Y(.42), X(.57), Y(.54), .009)
    oval("Skin", X(.5), Y(.635), w * .15, h * .135, .015, 18)
    oval("PlasterDk", X(.5), Y(.735), w * .155, h * .06, .017, 14)
    for s in (-1, 1):
        oval("PlasterDk", X(.5 + s * .15), Y(.65), w * .035, h * .075, .017, 10)
        rect("PlasterDk", X(.5 + s * .07) - .03, Y(.672), X(.5 + s * .07) + .03, Y(.68), .018)
        oval("Ink", X(.5 + s * .065), Y(.652), .013, .008, .018, 8)
        flat("PlasterDk", [(X(.5), Y(.59)), (X(.5 + s * .1), Y(.575)), (X(.5 + s * .08), Y(.562)), (X(.5), Y(.57))], .019)
    flat("Glim", [(X(.49), Y(.655)), (X(.52), Y(.6)), (X(.475), Y(.6))], .018)
    rect("OxbloodLt", X(.465), Y(.547), X(.535), Y(.553), .018)


def paint_abs():
    """Bold shapes on a big canvas, 2.0 x 1.25 m, in a slim dark frame."""
    x0, y0, x1, y1 = frame(2.0, 1.25, 1.2, .05, ("Abs4", "Abs4", "Ink"))
    w, h = x1 - x0, y1 - y0
    X, Y = lambda k: x0 + w * k, lambda k: y0 + h * k
    rect("Abs5", x0, y0, x1, y1, 0)
    flat("Abs3", [(X(0), Y(0)), (X(.46), Y(0)), (X(.3), Y(.62)), (X(0), Y(.78))], .003)
    oval("Abs1", X(.4), Y(.58), h * .33, h * .33, .006, 28)
    flat("Abs4", [(X(.55), Y(0)), (X(.68), Y(0)), (X(.86), Y(1)), (X(.76), Y(1))], .009)
    oval("Abs2", X(.77), Y(.3), h * .2, h * .2, .012, 24)
    oval("Abs5", X(.77), Y(.3), h * .11, h * .11, .015, 18)
    rect("Abs3", X(.86), Y(.55), X(1), Y(.83), .006)
    flat("Abs2", [(X(.08), Y(.86)), (X(.52), Y(.93)), (X(.52), Y(.97)), (X(.08), Y(.9))], .009)
    for i in range(4):
        rect("Abs4", X(.06 + i * .045), Y(.12), X(.08 + i * .045), Y(.42 - i * .05), .009)
    oval("Abs4", X(.4), Y(.58), h * .07, h * .07, .012, 16)


def paint_old():
    """Candlelit still life of an old master, 1.8 x 1.3 m, in a heavy frame."""
    x0, y0, x1, y1 = frame(1.8, 1.3, 1.15, .19)
    w, h = x1 - x0, y1 - y0
    X, Y = lambda k: x0 + w * k, lambda k: y0 + h * k
    rect("Dark1", x0, y0, x1, y1, 0)
    for m, r, z in (("Dark2", .4, .002), ("Dark3", .27, .004), ("Glim", .13, .006)):
        oval(m, X(.36), Y(.68), h * r, h * r, z, 20)
    flat("Dark3", [(X(0), Y(0)), (X(1), Y(0)), (X(1), Y(.24)), (X(0), Y(.27))], .008)
    flat("Oxblood", [(X(.5), Y(0)), (X(.98), Y(0)), (X(.93), Y(.25)), (X(.58), Y(.258))], .010)
    rect("Flame", X(.345), Y(.33), X(.375), Y(.58), .012)
    flat("Brass", [(X(.28), Y(.22)), (X(.44), Y(.22)), (X(.4), Y(.265)), (X(.385), Y(.33)), (X(.335), Y(.33)), (X(.32), Y(.265))], .014)
    flat("Flame", [(X(.36), Y(.58)), (X(.375), Y(.63)), (X(.36), Y(.72)), (X(.345), Y(.63))], .014)
    flat("Glim", [(X(.56), Y(.36)), (X(.9), Y(.36)), (X(.82), Y(.22)), (X(.79), Y(.17)), (X(.67), Y(.17)), (X(.64), Y(.22))], .020)
    for m, x, y, r in (("Fruit3", .8, .42, .066), ("Fruit1", .64, .42, .072), ("Fruit2", .72, .44, .076), ("Fruit1", .77, .52, .058), ("Fruit2", .66, .53, .055)):
        oval(m, X(x), Y(y), r, r, .012 + x * .008, 14)
        oval("Glim" if m != "Fruit2" else "Flame", X(x) - r * .4, Y(y) + r * .35, r * .22, r * .22, .0205, 8)
    flat("PlasterDk", [(X(.08), Y(.12)), (X(.27), Y(.08)), (X(.3), Y(.16)), (X(.12), Y(.2))], .012)  # an old book
    flat("Fruit1", [(X(.08), Y(.2)), (X(.12), Y(.26)), (X(.3), Y(.215)), (X(.3), Y(.16)), (X(.12), Y(.2))], .013)
    oval("Fruit2", X(.47), Y(.14), .06, .055, .016, 12)


# ------------------------------------------------------------------------------------------------ flags and sculpture
def flag_stand():
    """Brass pole on a turned base; the cloth comes from the game."""
    turned("Mahog", [(.27, 0), (.27, .04), (.2, .07), (.08, .1), (.05, .16)], n=14)
    turned("Brass", [(.275, .02), (.275, .035)], n=14)
    pipe("Brass", [(0, .12, 0), (0, 2.02, 0)], .022)
    lathe("Brass", [(.02, 0), (.045, .02), (.02, .05), (.04, .09), (0, .2)], g(0, 2.0, 0), "z", 8)
    pipe("Gold", [(.02, 1.95, .03), (.06, 1.7, .05), (.045, 1.4, .05)], .009)
    lathe("Gold", [(0, -.13), (.026, -.12), (.012, 0)], g(.045, 1.4, .05), "z", 6)


def flag_gold():
    """Tall gilded pole with a small eagle-wing finial on a marble base."""
    turned("Marble", [(.29, 0), (.29, .07), (.24, .09)], n=16)
    turned("Gold", [(.24, .09), (.2, .13), (.09, .16), (.06, .24), (.09, .27), (.04, .33)], n=16)
    pipe("Gold", [(0, .25, 0), (0, 2.5, 0)], .028)
    for y in (.9, 1.6):
        lathe("GoldDk", [(.03, 0), (.045, .02), (.03, .04)], g(0, y, 0), "z", 8)
    ball("Gold", 0, 2.55, 0, .06, 10, 5)
    for s in (-1, 1):
        for i in range(3):
            P = [(0, 2.6, 0), (s * (.05 + i * .035), 2.62 + i * .01, 0), (s * (.09 + i * .035), 2.84 - i * .05, 0), (s * .03, 2.72, 0)]
            for d in (1, -1):
                q = [(x, y, d * (.004 + .004 * i)) for x, y, _ in P]
                c2 = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(q, q[1:] + q[:1]))
                face("Gold" if i != 1 else "GoldDk", q if c2 * d > 0 else q[::-1])
    for s in (-1, 1):
        pipe("Gold", [(0, 2.44, .03), (s * .07, 2.15, .055), (s * .055, 1.8, .055)], .011)
        lathe("Gold", [(0, -.16), (.032, -.15), (.015, 0)], g(s * .055, 1.8, .055), "z", 6)


def bust():
    """A great predecessor in white marble on a plinth, 1.68 m."""
    bx("GraniteDk", .56, .1, .56, 0, 0, 0)
    bx("Granite", .44, .78, .44, 0, .1, 0)
    for d in ((0, .222), (0, -.222)):
        bx("GraniteDk", .32, .62, .006, d[0], .18, d[1], hide=[(0, 0, -1 if d[1] > 0 else 1)])
    for s in (-1, 1):
        bx("GraniteDk", .006, .62, .32, s * .222, .18, 0, hide=[(-s, 0, 0)])
    bx("Brass", .5, .03, .5, 0, .88, 0)
    bx("Granite", .54, .05, .54, 0, .91, 0)
    m = "Marble"
    turned(m, [(.11, .96), (.11, .985), (.06, 1.01), (.055, 1.05)], n=12)
    body(m, [(0, 1.04, 0, .1, .07), (0, 1.1, 0, .2, .11), (0, 1.2, 0, .235, .12), (0, 1.27, -.005, .19, .1), (0, 1.31, -.01, .085, .07), (0, 1.38, .0, .062, .062)], 14)
    head(m, "MarbleDk", 1.36, 0, 1.0)
    for s in (-1, 1):  # folds of a toga
        body("MarbleDk", [(s * .16, 1.09, .085, .012, .012), (s * .1, 1.17, .125, .016, .012), (s * .03, 1.27, .1, .012, .01)], 5)


def head(m, dk, y, z, k):
    """Sculpted head with hair, brow and beard; k = size, chin at y."""
    S = lambda w: w * k  # noqa: E731
    body(m, [(0, y, z + S(.03), S(.035), S(.05)), (0, y + S(.05), z + S(.015), S(.07), S(.088)), (0, y + S(.12), z + S(.005), S(.084), S(.1)), (0, y + S(.19), z, S(.086), S(.1)), (0, y + S(.25), z - S(.005), S(.068), S(.08)), (0, y + S(.28), z - S(.01), S(.03), S(.035))], 12)
    body(dk, [(0, y + S(.08), z - S(.055), S(.06), S(.05)), (0, y + S(.17), z - S(.03), S(.095), S(.085)), (0, y + S(.25), z - S(.015), S(.082), S(.088)), (0, y + S(.3), z - S(.015), S(.035), S(.045))], 12)
    bx(m, S(.026), S(.055), S(.035), 0, y + S(.095), z + S(.105), rx=.25)
    bx(dk, S(.11), S(.014), S(.02), 0, y + S(.155), z + S(.095))
    bx(dk, S(.05), S(.01), S(.012), 0, y + S(.068), z + S(.099))
    for s in (-1, 1):
        bx(m, S(.016), S(.045), S(.03), s * S(.088), y + S(.11), z)


def statue():
    """Bronze figure in a long coat, one arm raised, on a granite plinth, 2.2 m."""
    bx("GraniteDk", .88, .1, .88, 0, 0, 0)
    bx("Granite", .74, .38, .74, 0, .1, 0)
    bx("Brass", .4, .16, .01, 0, .22, .373, hide=[(0, 0, -1)])
    bx("GraniteDk", .82, .06, .82, 0, .48, 0)
    m, d, l = "Bronze", "BronzeDk", "BronzeLt"
    cyl(d, .3, .04, 0, .54, 0, 14)
    for s, z in ((-1, -.05), (1, .08)):  # a step forward
        body(m, [(s * .09, .6, z, .05, .055), (s * .09, .8, z * .8, .062, .07), (s * .085, 1.0, z * .5, .07, .08), (s * .07, 1.25, 0, .085, .09)], 8)
        body(d, [(s * .09, .575, z - .06, .045, .02), (s * .09, .6, z + .05, .05, .04), (s * .09, .58, z + .13, .035, .02)], 6)
    body(m, [(0, 1.14, 0, .165, .11), (0, 1.27, 0, .14, .095), (0, 1.42, .005, .17, .115), (0, 1.55, 0, .19, .11), (0, 1.62, -.005, .13, .08), (0, 1.68, 0, .055, .055), (0, 1.73, .005, .05, .05)], 12)
    for s in (-1, 1):  # coat tails that swing back
        body(m, [(s * .13, .78, -.13, .07, .03), (s * .12, 1.0, -.1, .085, .045), (s * .09, 1.22, -.05, .08, .06)], 7)
        flat(l, [(s * .02, 1.3), (s * .035, 1.6), (s * .1, 1.56), (s * .07, 1.42)], .119)
    body(d, [(0, 1.25, 0, .148, .105), (0, 1.29, 0, .148, .105)], 12)
    B.tube(m, [(g(-.17, 1.57, 0), .06), (g(-.25, 1.47, -.01), .062), (g(-.28, 1.36, -.01), .055), (g(-.24, 1.26, .05), .05), (g(-.19, 1.2, .1), .04)], 8, (0, 1, 0))
    ball(m, -.18, 1.19, .1, .045, 8, 4)
    B.tube(m, [(g(.17, 1.56, 0), .06), (g(.26, 1.6, .03), .062), (g(.32, 1.69, .07), .055), (g(.34, 1.8, .12), .048), (g(.34, 1.92, .17), .038)], 8, (0, 1, 0))
    ball(m, .335, 1.95, .18, .045, 8, 4)
    B.tube(l, [(g(.24, 1.97, .19), .026), (g(.43, 1.99, .2), .026)], 8)  # a rolled charter
    head(m, d, 1.72, .01, .92)


def eagle():
    """Golden eagle with raised wings on a dark plinth, 1.75 m."""
    turned("GraniteDk", [(.48, 0), (.48, .08), (.36, .11)], n=8)
    turned("Granite", [(.38, .1), (.34, .66)], n=8)
    turned("GraniteDk", [(.36, .66), (.42, .7), (.42, .76), (0, .76)], n=8)
    turned("Brass", [(.425, .715), (.425, .735)], n=8)
    G, D = "Gold", "GoldDk"
    ball(D, 0, .82, 0, .15, 10, 4, .7)  # rock
    for s in (-1, 1):
        pipe(D, [(s * .06, 1.02, .02), (s * .065, .9, .05)], .03)
        for a in (-.5, 0, .5):
            pipe(G, [(s * .065, .91, .05), (s * .065 + .07 * math.sin(a), .885, .05 + .09 * math.cos(a))], .013)
    body(G, [(0, .96, -.07, .05, .05), (0, 1.03, -.02, .11, .11), (0, 1.15, .03, .125, .125), (0, 1.28, .04, .095, .095), (0, 1.37, .045, .062, .065)], 10)
    for i in range(5):  # tail
        x = (i - 2) * .05
        o = [(x - .03, 1.02, -.08), (x + .03, 1.02, -.08), (x * 1.7 + .035, .8, -.27), (x * 1.7 - .035, .8, -.27)]
        face(D if i % 2 else G, o[::-1])
        face(D, [(a, b - .01, c + .006) for a, b, c in o])
    body(G, [(0, 1.35, .04, .055, .06), (0, 1.42, .06, .066, .075), (0, 1.48, .06, .055, .065), (0, 1.52, .05, .02, .03)], 10)
    body(D, [(0, 1.435, .125, .024, .02), (0, 1.43, .165, .02, .02), (0, 1.395, .185, .006, .008)], 6)
    for s in (-1, 1):
        ball("Ink", s * .05, 1.455, .1, .011, 6, 4)
        A = [(s * .09, 1.24, .02), (s * .25, 1.42, -.02), (s * .4, 1.66, -.06)]  # the arm of the wing
        pipe(G, A, .045)
        for i in range(11):  # flight feathers fan out from the arm
            t = i / 10
            k = 0 if t < .5 else 1
            u = t * 2 - k
            p = tuple(A[k][j] + (A[k + 1][j] - A[k][j]) * u for j in range(3))
            L, an = .3 + .2 * math.sin(math.pi * min(1, t * .8 + .1)), -1.45 + t * 1.55
            e = (min(.5, abs(p[0]) + L * math.cos(an)) * s, p[1] + L * math.sin(an), p[2] - .05 + .02 * (i % 2) + .003 * i)
            nx, ny = -(e[1] - p[1]), (e[0] - p[0])
            q = math.hypot(nx, ny)
            nx, ny = nx / q * .034, ny / q * .034
            p = (p[0], p[1], p[2] - .012 * (i % 2) + .003 * i)
            P = [(p[0] - nx, p[1] - ny, p[2]), (p[0] + (e[0] - p[0]) * .8 - nx, p[1] + (e[1] - p[1]) * .8 - ny, e[2]), e, (p[0] + (e[0] - p[0]) * .8 + nx, p[1] + (e[1] - p[1]) * .8 + ny, e[2]), (p[0] + nx, p[1] + ny, p[2])]
            face(G if i % 2 else D, P)
            face(D, [(a, b, c - .008) for a, b, c in P][::-1])
        for i in range(6):  # short feathers over them
            t = i / 5
            k = 0 if t < .5 else 1
            u = t * 2 - k
            p = tuple(A[k][j] + (A[k + 1][j] - A[k][j]) * u for j in range(3))
            face(G, [(p[0] - .045, p[1] + .01, p[2] + .035), (p[0] - .03, p[1] - .13, p[2] + .02), (p[0] + .03, p[1] - .13, p[2] + .02), (p[0] + .045, p[1] + .01, p[2] + .035)])


def globe():
    """Antique globe in a mahogany stand with a brass meridian, 1.25 m."""
    from global_land_mask import globe as GL
    for i in range(4):
        a = i * math.pi / 2 + math.pi / 4
        c, s = math.cos(a), math.sin(a)
        pipe("Mahog", [(.36 * c, .84, .36 * s), (.3 * c, .45, .3 * s), (.34 * c, .02, .34 * s)], .035)
        ball("Brass", .34 * c, .03, .34 * s, .03, 6, 4)
        pipe("MahogDk", [(.3 * c, .3, .3 * s), (0, .26, 0)], .02)
    lathe("Mahog", [(0, -.05), (.05, -.03), (.06, .02), (0, .05)], g(0, .27, 0), "z", 8)
    turned("Mahog", [(.39, .82), (.4, .84), (.39, .87)], n=24)
    for r0, r1, y, m in ((.325, .345, .872, "Brass"), (.345, .39, .87, "MahogLt")):
        for i in range(24):
            a, b = i * math.tau / 24, (i + 1) * math.tau / 24
            face(m, [(r1 * math.cos(b), y, r1 * math.sin(b)), (r1 * math.cos(a), y, r1 * math.sin(a)), (r0 * math.cos(a), y, r0 * math.sin(a)), (r0 * math.cos(b), y, r0 * math.sin(b))][::-1])
    R, cy, tilt = .305, .87, .41
    ball("OldSea", 0, cy, 0, R, 22, 12)

    def P(lon, lat, r):
        lo, la = math.radians(lon), math.radians(lat)
        x, y, z = r * math.cos(la) * math.sin(lo), r * math.sin(la), r * math.cos(la) * math.cos(lo)
        return (x * math.cos(tilt) - y * math.sin(tilt), cy + x * math.sin(tilt) + y * math.cos(tilt), z)
    st = 6
    for lat in range(-54, 81, st):
        for lon in range(-180, 180, st):
            if sum(bool(GL.is_land(lat + st * f, min(179.9, lon + st * e))) for f in (.25, .75) for e in (.25, .75)) >= 2:
                face("OldLand", [P(lon, lat, R + .005), P(lon + st, lat, R + .005), P(lon + st, lat + st, R + .005), P(lon, lat + st, R + .005)])
    n = 20
    ring = [P(90, -90 + 360 * i / n, .325) for i in range(n + 1)]
    pipe("Brass", ring, .012)
    for s in (-1, 1):
        ball("Brass", *P(0, s * 90, .33), .022, 8, 4)


def vase():
    """Blue and white vase on a carved stand, 1.42 m."""
    for x in (-.17, .17):
        for z in (-.17, .17):
            bx("MahogDk", .05, .48, .05, x, 0, z)
    bx("Mahog", .44, .05, .44, 0, .48, 0)
    bx("MahogLt", .36, .06, .36, 0, .42, 0)
    bx("Mahog", .32, .03, .32, 0, .12, 0)
    y = .53
    prof = [(.1, 0), (.105, .03), (.12, .06), (.16, .16), (.205, .3), (.225, .42), (.215, .52), (.17, .61), (.1, .67), (.075, .72), (.075, .8), (.1, .86), (.115, .88)]
    kinds = ["PorceB", "PorceW", "PorceB", "PorceW", "PorceW", "PorceW", "PorceB", "PorceW", "PorceB", "PorceW", "PorceW", "PorceB"]
    i = 0
    while i < len(kinds):
        j = i
        while j + 1 < len(kinds) and kinds[j + 1] == kinds[i]:
            j += 1
        turned(kinds[i], prof[i:j + 2], 0, y, 0, 18)
        i = j + 1
    face("Ink", [(.095 * math.cos(-a), y + .872, .095 * math.sin(-a)) for a in (k * math.tau / 12 for k in range(12))])

    def rad(h):
        for (r0, h0), (r1, h1) in zip(prof, prof[1:]):
            if h0 <= h <= h1:
                return r0 + (r1 - r0) * (h - h0) / (h1 - h0)

    def on(a, h, e=.005):
        r = rad(h) + e
        return (r * math.sin(a), y + h, r * math.cos(a))
    for k in range(6):  # peonies with leaves
        a = k * math.tau / 6
        for q in range(6):
            t = q * math.tau / 6 + .3
            u, v = math.cos(t), math.sin(t)
            f = lambda r, w: on(a + (u * r - v * w) / .22, .36 + v * r + u * w, .006)  # noqa: B023,E731
            face("PorceB", [f(.012, 0), f(.04, -.018), f(.066, 0), f(.04, .018)])
        for s in (-1, 1):
            b = a + math.pi / 6
            face("PorceB", [on(b, .26 if s < 0 else .36), on(b + .1, .31 if s < 0 else .41), on(b, .37 if s < 0 else .47), on(b - .1, .31 if s < 0 else .41)])
    for k in range(12):  # petals at the foot
        a = k * math.tau / 12
        face("PorceB", [on(a - .1, .165), on(a + .1, .165), on(a, .225)])


# ------------------------------------------------------------------------------------------------ furniture
def studs(pts, m="Brass", r=.014):
    for x, y, z in pts:
        lathe(m, [(r, 0), (0, r * .8)], g(x, y, z), "y", 5)


def roll(m, x0, x1, y, z, r, axis="x", n=12):
    """Rounded bolster along x or z."""
    a, b = ((x0, y, z), (x1, y, z)) if axis == "x" else ((z, y, x0), (z, y, x1))
    return B.tube(m, [(g(*a), r), (g(*b), r)], n)


def sofa():
    """Oxblood chesterfield, 2.2 x 0.95 m."""
    wood_feet((-.98, .98), (-.36, .38), .1)
    bx("OxbloodDk", 2.1, .06, .84, 0, .1, 0)
    bx("Oxblood", 1.9, .22, .8, 0, .14, .03, .06)
    for s in (-1, 1):
        bx("OxbloodLt", .85, .15, .66, s * .435, .34, .1, .06)
        bx("Oxblood", .2, .46, .86, s * .97, .13, .02, .06)
        roll("Oxblood", -.4, .46, .62, s * .99, .105, "z")
        lathe("OxbloodDk", [(.085, 0), (.05, .008), (0, .012)], g(s * .99, .62, .464), "y", 12)
        studs([(s * .99 + .085 * math.cos(a), .62 + .085 * math.sin(a), .462) for a in (i * math.tau / 10 for i in range(10))], r=.011)
        studs([(s * .9, .18 + i * .07, .452) for i in range(5)] + [(s * 1.04, .18 + i * .07, .452) for i in range(5)], r=.011)
    bx("Oxblood", 1.8, .5, .16, 0, .3, -.34, .06, rx=-.08)
    roll("Oxblood", -1.09, 1.09, .8, -.38, .095)
    for r in range(3):  # deep buttons
        for c in range(9 if r % 2 else 8):
            x = (c - (4 if r % 2 else 3.5)) * .21
            y = .52 + r * .09
            bx("OxbloodDk", .03, .03, .02, x, y, -.262 - (y - .55) * .08, rz=.785)
    studs([(-.84 + i * .105, .17, .432) for i in range(17)], r=.011)


def armchair():
    """Navy wingback chair, 0.86 m wide, 1.25 m tall."""
    for x in (-.32, .32):
        pipe("Mahog", [(x, .24, .3), (x * 1.08, .12, .37), (x, .0, .35)], .034)
        pipe("Mahog", [(x, .24, -.3), (x, .0, -.38)], .032)
    bx("NavyLea", .74, .18, .7, 0, .2, .02, .06)
    bx("NavyLeaLt", .54, .14, .6, 0, .36, .07, .06)
    bx("NavyLea", .62, .86, .16, 0, .38, -.3, .07, rx=-.14)
    for s in (-1, 1):
        bx("NavyLea", .13, .3, .62, s * .345, .34, .03, .06)
        roll("NavyLea", -.24, .36, .64, s * .355, .075, "z", 10)
        lathe("NavyLeaDk", [(.058, 0), (0, .01)], g(s * .355, .64, .364), "y", 10)
        P = [(s * .32, .66, -.28), (s * .36, .68, .06), (s * .37, .9, .1), (s * .355, 1.1, .02), (s * .3, 1.2, -.34)]  # wing
        for d, m in ((-.035, "NavyLeaLt"), (.035, "NavyLea")):
            q = [(x + s * d, y, z) for x, y, z in P]
            face(m, q if (d * s > 0) == (s > 0) and s * d < 0 or s * d > 0 and False else q[::-1])
        for a, b in zip(P, P[1:]):
            q = [(a[0] - .035, a[1], a[2]), (a[0] + .035, a[1], a[2]), (b[0] + .035, b[1], b[2]), (b[0] - .035, b[1], b[2])]
            face("NavyLea", q)
        studs([(s * .355, .25 + i * .06, .345) for i in range(6)], r=.011)
    for r in range(4):
        for c in range(3 if r % 2 else 2):
            y = .66 + r * .13
            bx("NavyLeaDk", .03, .03, .02, (c - (1 if r % 2 else .5)) * .18, y, -.3 + .085 - (y - .81) * .14, rz=.785)
    studs([(-.3 + i * .075, .23, .375) for i in range(9)], r=.011)


def coffee():
    """Glass top on gilt legs, 1.2 x 0.7 m."""
    for sx in (-1, 1):
        for sz in (-1, 1):
            pipe("Gold", [(sx * .52, .41, sz * .28), (sx * .56, .32, sz * .31), (sx * .47, .14, sz * .23), (sx * .54, .0, sz * .3)], .028)
        bx("Gold", .03, .03, .56, sx * .54, .4, 0)
        bx("Gold", 1.08, .03, .03, 0, .4, sx * .3)
    pipe("GoldDk", [(-.47, .15, -.23), (.47, .15, .23)], .016)
    pipe("GoldDk", [(-.47, .15, .23), (.47, .15, -.23)], .016)
    ball("Gold", 0, .17, 0, .05, 8, 4)
    bx("Glass2", 1.18, .025, .68, 0, .43, 0)
    bx("Oxblood", .3, .035, .22, -.3, .456, .03, ry=.2)
    bx("Page", .28, .008, .2, -.3, .491, .03, ry=.2)
    bx("BookB", .27, .03, .2, -.3, .499, .03, ry=-.1)
    turned("PorceW", [(.05, .456), (.13, .53), (.14, .53), (.06, .5)], .28, 0, 0, 12)
    for i in range(5):
        ball(("Fruit1", "Fruit2", "Fruit3")[i % 3], .28 + .055 * math.cos(i * 1.26), .54, .055 * math.sin(i * 1.26), .042, 7, 4)


def cornice(w, d, y, z, m="Mahog", e="MahogLt"):
    bx(e, w + .04, .04, d + .02, 0, y, z + .01, hide=[(0, 0, -1)])
    bx(m, w + .1, .05, d + .05, 0, y + .04, z + .025, hide=[(0, 0, -1)])


def bookcase():
    """Mahogany bookcase, 1.6 x 0.45 m, 2.42 m tall, the back at z = -0.225."""
    back = [(0, 0, -1)]
    bx("MahogDk", 1.5, .1, .38, 0, 0, -.02, hide=back)
    bx("Mahog", 1.54, .62, .4, 0, .08, -.02, hide=back)
    bx("MahogLt", 1.58, .04, .44, 0, .7, -.005, hide=back)
    for s in (-1, 1):
        bx("MahogDk", .64, .48, .01, s * .36, .15, .182, hide=back)
        bx("MahogLt", .5, .34, .02, s * .36, .22, .186, hide=back)
        lathe("Brass", [(.016, 0), (.02, .015), (0, .025)], g(s * .07, .42, .19), "y", 6)
        bx("Mahog", .07, 1.56, .34, s * .735, .74, -.05, hide=back)
        bx("MahogLt", .04, 1.4, .012, s * .735, .82, .122, hide=back)
    bx("MahogDk", 1.42, 1.56, .02, 0, .74, -.21, hide=back)
    bx("Mahog", 1.54, .08, .36, 0, 2.24, -.045, hide=back)
    cornice(1.5, .36, 2.31, -.045)
    rnd = random.Random(12)
    cols = ("BookR", "Oxblood", "BookG", "NavyLea", "BookB", "Mahog", "Leather", "BookR", "StoreGreen")
    for lv in range(4):
        y = .74 + lv * .375
        if lv:
            bx("Mahog", 1.42, .03, .3, 0, y - .03, -.05, hide=back)
        x, k = -.69, 0
        m = rnd.choice(cols)
        while x < .66:
            if lv in (1, 2) and abs(x - (.12 if lv == 1 else -.4)) < .03:  # a gap with something in it
                if lv == 1:
                    turned("PorceB", [(.04, 0), (.075, .08), (.035, .17), (.045, .2)], x + .11, y, -.02, 10)
                else:
                    ball("Brass", x + .11, y + .12, -.02, .075, 10, 5)
                    lathe("MahogDk", [(.06, 0), (.02, .05)], g(x + .11, y, -.02), "z", 8)
                x += .22
            if k % 5 == 0:
                m, h = rnd.choice(cols), .235 + rnd.random() * .07  # sets of the same binding
            k += 1
            w = .034 + rnd.random() * .02
            bx(m, w - .003, h, .22, x + w / 2, y, -.04, hide=back + [(0, -1, 0)])
            if k % 5 in (1, 2, 3):
                bx("Gold", w - .003, .014, .003, x + w / 2, y + h * .72, .071, hide=back + [(0, 1, 0), (0, -1, 0), (1, 0, 0), (-1, 0, 0)])
            x += w


def clock():
    """Grandfather clock, 0.56 x 0.42 m, 2.4 m tall, the back at z = -0.21."""
    back = [(0, 0, -1)]
    bx("MahogDk", .54, .09, .4, 0, 0, -.005, hide=back)
    bx("Mahog", .48, .42, .36, 0, .09, -.025, hide=back)
    bx("MahogLt", .34, .28, .015, 0, .16, .158, hide=back)
    bx("MahogLt", .5, .03, .38, 0, .5, -.015, hide=back)
    bx("Mahog", .36, 1.14, .28, 0, .53, -.065, hide=back)
    bx("Ink", .24, .98, .006, 0, .6, .077, hide=back)
    for s in (-1, 1):
        bx("MahogLt", .03, 1.02, .03, s * .135, .58, .085)
        pipe("Brass", [(s * .2, 1.72, .165), (s * .2, 2.12, .165)], .02)
        lathe("Brass", [(.028, 0), (.018, .03)], g(s * .2, 1.71, .165), "z", 8)
        lathe("Brass", [(.018, 0), (.028, .03)], g(s * .2, 2.1, .165), "z", 8)
    for y in (.58, 1.57):
        bx("MahogLt", .3, .03, .036, 0, y, .086)
    pipe("Brass", [(0, 1.56, .088), (0, .82, .088)], .008)
    B.lathe("Brass", [(.07, 0), (.06, .012), (0, .016)], g(0, .8, .086), "y", 14)
    for s, y in ((-1, 1.12), (1, 1.0)):
        cyl("Brass", .025, .2, s * .075, y, .095, 8)
        pipe("Brass", [(s * .075, 1.56, .095), (s * .075, y + .2, .095)], .004)
    bx("MahogLt", .46, .03, .36, 0, 1.67, -.025, hide=back)
    bx("Mahog", .46, .46, .34, 0, 1.7, -.035, hide=back)
    bx("MahogDk", .36, .4, .008, 0, 1.73, .137, hide=back)
    bx("Brass", .33, .35, .006, 0, 1.75, .142, hide=back)
    B.lathe("Dial", [(.15, 0), (.148, .004), (0, .004)], g(0, 1.92, .146), "y", 24)
    for i in range(12):
        a = i * math.tau / 12
        L = .03 if i % 3 == 0 else .018
        c, s = math.cos(a), math.sin(a)
        face("Ink", [(c * (.135 - L) + s * .005, 1.92 + s * (.135 - L) - c * .005, .1515), (c * .135 + s * .005, 1.92 + s * .135 - c * .005, .1515), (c * .135 - s * .005, 1.92 + s * .135 + c * .005, .1515), (c * (.135 - L) - s * .005, 1.92 + s * (.135 - L) + c * .005, .1515)])
    for a, L, w in ((math.pi / 2 - .9, .11, .006), (math.pi / 2 + 1.05, .075, .009)):  # ten past ten
        c, s = math.cos(a), math.sin(a)
        face("Ink", [(s * w, 1.92 - c * w, .153), (c * L, 1.92 + s * L, .153), (-s * w, 1.92 + c * w, .153), (-c * .02, 1.92 - s * .02, .153)])
    bx("MahogLt", .52, .035, .4, 0, 2.15, -.01, hide=back)
    for s in (-1, 1):  # broken swan-neck top
        pts = [(s * .25, 2.185), (s * .25, 2.22), (s * .16, 2.25), (s * .07, 2.34), (s * .035, 2.32), (s * .06, 2.185)]
        flat("Mahog", pts, .16)
        flat("Mahog", [(-x, y) for x, y in pts], -.16)  # its back, turned below
        for p, q in zip(pts[1:], pts[2:5]):
            f = [(p[0], p[1], .17), (q[0], q[1], .17), (q[0], q[1], -.2), (p[0], p[1], -.2)]
            face("MahogLt", f if s > 0 else f[::-1])
        ball("Brass", s * .052, 2.33, .165, .02, 8, 4)
    lathe("Brass", [(.03, 0), (.04, .03), (.012, .07), (.02, .1), (0, .18)], g(0, 2.185, .1), "z", 8)


def drinks():
    """Drinks cabinet, 1.3 x 0.5 m, with a mirror back, bottles and decanters; 1.5 m tall, the back at z = -0.25."""
    back = [(0, 0, -1)]
    wood_feet((-.58, .58), (-.2, .19), .1)
    bx("Mahog", 1.24, .76, .44, 0, .1, -.03, hide=back)
    bx("MahogLt", 1.3, .04, .5, 0, .86, 0, hide=back)
    bx("Brass", 1.31, .012, .505, 0, .852, 0, hide=back)
    for s in (-1, 1):
        bx("MahogDk", .56, .62, .01, s * .3, .17, .192, hide=back)
        for t in (-1, 1):  # diamond lattice doors
            for i in range(3):
                bx("Brass", .012, .3, .006, s * .3 + (i - 1) * .16, .33, .2, rz=t * .6, hide=back)
        for y in (.17, .75):
            bx("MahogLt", .565, .04, .024, s * .3, y, .196, hide=back)
        for t in (-1, 1):
            bx("MahogLt", .04, .62, .02, s * .3 + t * .26, .17, .195, hide=back)
        lathe("Brass", [(.016, 0), (.02, .015), (0, .025)], g(s * .04, .5, .21), "y", 6)
        bx("Mahog", .05, .56, .16, s * .6, .9, -.17, hide=back)
    bx("Glass2", 1.15, .5, .01, 0, .92, -.235, hide=back)
    bx("Mahog", 1.25, .05, .2, 0, 1.44, -.15, hide=back)
    bx("MahogLt", 1.29, .025, .22, 0, 1.49, -.14, hide=back)
    bx("Mahog", 1.15, .025, .14, 0, 1.17, -.17, hide=back)
    for i, m in enumerate(("Bottle1", "Bottle2", "Bottle3", "Bottle2", "Bottle1", "Bottle3", "Bottle2")):
        x, h = -.5 + i * .165, .9 if i % 2 == 0 else .9
        lathe(m, [(.036, 0), (.038, .15), (.014, .2), (.014, .25)], g(x, h, -.14), "z", 8)
        turned("Paper", [(.04, .05), (.04, .11)], x, h, -.14, 8)
        lathe("Gold", [(.016, 0), (.016, .02), (0, .02)], g(x, h + .24, -.14), "z", 6)
    for i in range(8):
        lathe("Crystal", [(.02, 0), (.006, .01), (.006, .06), (.03, .09), (.028, .14)], g(-.48 + i * .137, 1.195, -.16), "z", 6)
    turned("Brass", [(.17, .9), (.19, .925)], .28, 0, .08, 14)
    face("Gold", [(.28 + .17 * math.cos(-a), .906, .08 + .17 * math.sin(-a)) for a in (i * math.tau / 14 for i in range(14))])
    for x, z in ((.22, .05), (.33, .06)):  # decanters
        lathe("Whisky", [(.045, 0), (.05, .06), (.045, .08)], g(x, .908, z), "z", 8)
        lathe("Crystal", [(.046, .08), (.015, .13), (.02, .16)], g(x, .908, z), "z", 8)
        ball("Crystal", x, 1.09, z, .024, 6, 4)
    for x, z in ((.24, .17), (.33, .17)):
        lathe("Crystal", [(.024, 0), (.028, .07)], g(x, .908, z), "z", 6)
    lathe("Chrome", [(.07, 0), (.09, .15), (.1, .155), (.08, .13)], g(-.34, .9, .07), "z", 12)  # ice bucket
    lathe("Bottle2", [(.03, 0), (.032, .1), (.013, .15), (.013, .2)], g(-.33, .98, .07), "z", 8, rot=(.0, .25, 0))


def conf():
    """Conference table, 3.6 x 1.4 m over all with the chairs pushed in under it (the chairs reach 1.15 m out)."""
    n = 24

    def slab(m, w, d, y0, y1, e=3.2):
        P = []
        for i in range(n):
            a = i * math.tau / n
            c, s = math.cos(a), math.sin(a)
            P.append((w / 2 * math.copysign(abs(c) ** (2 / e), c), d / 2 * math.copysign(abs(s) ** (2 / e), s)))
        face(m, [(x, y1, z) for x, z in P][::-1])
        for p, q in zip(P, P[1:] + P[:1]):
            face(m, [(p[0], y0, p[1]), (p[0], y1, p[1]), (q[0], y1, q[1]), (q[0], y0, q[1])])
        face("MahogDk", [(x, y0, z) for x, z in P]) if y0 > .6 and m == "Mahog" else None
    slab("Mahog", 3.6, 1.4, .7, .76)
    slab("Brass", 3.4, 1.2, .75, .762)
    slab("MahogLt", 3.36, 1.16, .75, .765)
    for s in (-1, 1):
        bx("Mahog", .5, .6, .4, s * 1.0, .1, 0)
        bx("MahogDk", .7, .1, .7, s * 1.0, 0, 0)
        bx("Brass", .52, .03, .42, s * 1.0, .62, 0)
    bx("MahogDk", 1.5, .1, .1, 0, .25, 0)
    for i in range(4):
        x = -1.3 + i * .87
        for s in (-1, 1):
            bx("NavyLeaDk", .4, .006, .28, x, .765, s * .4, hide=[(0, -1, 0)])
            bx("Page", .2, .006, .27, x - .05, .77, s * .4, ry=.06 * s)
            bx("Gold", .012, .01, .16, x + .13, .771, s * .4)
            z = s * .9  # chair
            bx("NavyLea", .5, .1, .48, x, .4, z, .06)
            bx("NavyLea", .5, .56, .09, x, .5, s * 1.13, .06, rx=s * .1)
            bx("NavyLeaDk", .38, .4, .012, x, .58, s * 1.075, rx=s * .1)
            for t in (-1, 1):
                pipe("MahogDk", [(x + t * .2, .42, z - s * .18), (x + t * .21, 0, z - s * .2)], .024)
                pipe("MahogDk", [(x + t * .2, .42, z + s * .2), (x + t * .21, 0, z + s * .25)], .024)
                pipe("Mahog", [(x + t * .25, .7, s * 1.1), (x + t * .26, .66, z - s * .08), (x + t * .24, .44, z - s * .1)], .022)
    turned("PorceW", [(.05, .765), (.1, .82), (.07, .9), (.08, .92)], 0, 0, 0, 12)  # flowers in the middle
    for i in range(9):
        a, r = i * 2.4, .05 + .012 * i
        x, y, z = r * math.cos(a), 1.12 - .012 * i, r * math.sin(a)
        ball(("Paper", "BookR", "Paper")[i % 3], x, y, z, .034, 6, 4)
        if i % 2:
            leaf(x * .6, .95, z * .6, a, .15, .08, .035, "Leaf")
        else:
            pipe("LeafDk", [(0, .9, 0), (x, y, z)], .006)


def fountain():
    """Two-tier marble fountain, 1.5 m across, 1.75 m tall."""
    m = "Marble"
    turned(m, [(.75, 0), (.75, .06), (.69, .1), (.67, .28), (.72, .33), (.75, .36), (.75, .42), (.64, .42)], n=28)
    turned("MarbleDk", [(.63, .3), (.64, .42)], n=28).data.flip_normals()
    face("Water", [(.64 * math.cos(-a), .37, .64 * math.sin(-a)) for a in (i * math.tau / 28 for i in range(28))])
    for i in range(12):  # carved panels
        a = i * math.tau / 12
        bx("MarbleDk", .2, .13, .05, .684 * math.sin(a), .125, .684 * math.cos(a), ry=a, hide=[])
    turned(m, [(.2, .34), (.2, .42), (.12, .48), (.09, .6), (.13, .72), (.09, .8), (.1, .84)], n=14)
    turned(m, [(.1, .84), (.3, .92), (.4, 1.0), (.42, 1.05), (.36, 1.05), (.35, 1.02)], n=22)
    face("Water", [(.36 * math.cos(-a), 1.035, .36 * math.sin(-a)) for a in (i * math.tau / 22 for i in range(22))])
    turned(m, [(.09, 1.02), (.05, 1.12), (.06, 1.24), (.04, 1.3), (.13, 1.36), (.18, 1.42), (.19, 1.45), (.15, 1.45)], n=14)
    face("Water", [(.16 * math.cos(-a), 1.44, .16 * math.sin(-a)) for a in (i * math.tau / 14 for i in range(14))])
    lathe("Gold", [(.05, 0), (.02, .06), (.055, .12), (.03, .2), (0, .3)], g(0, 1.44, 0), "z", 8)

    def spill(a, r0, y0, r1, y1, w):
        P = [(r0 + (r1 - r0) * t, y0 + .04 * math.sin(math.pi * min(1, t * 1.6)) * (1 - t) + (y1 - y0) * t * t) for t in (0, .3, .55, .8, 1)]
        c, s = math.cos(a), math.sin(a)
        for (p, h), (q, k) in zip(P, P[1:]):
            f = [(p * c - s * w, h, p * s + c * w), (q * c - s * w, k, q * s + c * w), (q * c + s * w, k, q * s - c * w), (p * c + s * w, h, p * s - c * w)]
            face("Water", f)
            face("Water", [(x, y - .006, z) for x, y, z in f][::-1])
    for i in range(8):
        spill(i * math.tau / 8 + .2, .41, 1.05, .56, .37, .022)
    for i in range(6):
        spill(i * math.tau / 6, .18, 1.45, .28, 1.035, .014)


DECOR = {"d_" + f.__name__: f for f in (plant_s, plant_l, rug_red, rug_gold, paint_land, paint_port, paint_abs, paint_old, flag_stand, flag_gold, bust, statue, eagle, globe, vase, sofa, armchair, coffee, bookcase,
                                        clock, drinks, conf, fountain)}
B.UNITS.update(DECOR)

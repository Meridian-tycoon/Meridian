"""The planes and ships that travel over the Roblox globe, in Blender.

    pip install bpy
    python3 roblox/tools/blender/export_units.py globe     # writes Shared/BaseUnits/Mesh_g_*.lua

Game axes (y up), studs, nose and bow towards -z. They are a few pixels big when the whole planet is in view, so the outline
counts: broad swept wings, clear colours. The planet is dark, so the game shows them in Neon, which has no light and shade;
export_units.py bakes that into the face colours (SHADE). No names, logos or flags.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
import build_base  # noqa: E402,F401
from build_base import bx, face, g, lathe, pipe, poly  # noqa: E402

B.COL.update({
    "GBody": ("f2f5fa", 0.6, 0), "GWing": ("c3cddd", 0.6, 0), "GBlue": ("3f7bf0", 0.6, 0), "GGold": ("f0a62e", 0.6, 0), "GEng": ("5f6f8a", 0.6, 0), "GDark": ("27344a", 0.6, 0),
    "GCargo": ("dfe3e8", 0.6, 0), "GRed": ("e2503f", 0.6, 0), "GGreen": ("3fae72", 0.6, 0), "GTeal": ("35a3b5", 0.6, 0), "GNavy": ("2f5796", 0.6, 0), "GHullRed": ("a8392f", 0.6, 0),
    "GDeck": ("8593a8", 0.6, 0), "GWhite": ("f4f7fb", 0.6, 0), "GGlass": ("5b86b8", 0.6, 0), "GOrange": ("ef7f35", 0.6, 0), "GPool": ("58c8e8", 0.6, 0),
})


def panel(m, pts, out):
    """A lone flat face that looks towards out (game axes)."""
    u, v = [[pts[k][i] - pts[0][i] for i in range(3)] for k in (1, 2)]
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    face(m, pts if sum(a * b for a, b in zip(n, out)) > 0 else pts[::-1])


def slab(m, plan, t0, t1):
    """A wing: plan = corners (x, y, z) root front, tip front, tip back, root back; t0, t1 = thickness at root and tip."""
    a, b, c, d = plan
    up = [(a[0], a[1] + t0 / 2, a[2]), (b[0], b[1] + t1 / 2, b[2]), (c[0], c[1] + t1 / 2, c[2]), (d[0], d[1], d[2])]
    dn = [(a[0], a[1] - t0 / 2, a[2]), (b[0], b[1] - t1 / 2, b[2]), (c[0], c[1] - t1 / 2, c[2]), (d[0], d[1], d[2])]
    poly(m, [up, dn[::-1], [up[0], up[1], dn[1], dn[0]], [up[1], up[2], dn[2], dn[1]], [up[2], up[3], dn[2]], [up[3], up[0], dn[0]]])


def fin(m, pts, t):
    """An upright fin: pts = (y, z) round its outline, t = thickness."""
    l, r = [(-t / 2, y, z) for y, z in pts], [(t / 2, y, z) for y, z in pts]
    poly(m, [l, r[::-1]] + [[l[i], l[(i + 1) % len(l)], r[(i + 1) % len(l)], r[i]] for i in range(len(l))])


def tube(m, r, z0, z1, y=0, x=0, nose=.9, tail=1.7):
    """Fuselage from z0 (nose) to z1 (tail); the tail rises a little, like the real ones."""
    # lathe runs along the game's -z
    lathe(m, [(0, 0), (r * .22, .03), (r * .6, tail * .5), (r * .95, tail), (r, tail + .1), (r, z1 - z0 - nose), (r * .86, z1 - z0 - nose * .55), (r * .5, z1 - z0 - nose * .16), (0, z1 - z0)], g(x, y, z1), "y", 12)


def engine(x, y, z, r=.23, ln=.85, m="GEng"):
    lathe(m, [(0, 0), (r * .55, 0), (r, ln * .45), (r, ln)], g(x, y, z + ln / 2), "y", 8)
    lathe("GDark", [(r * .86, 0), (0, .02)], g(x, y, z - ln / 2 - .005), "y", 8)


def airliner(body="GBody", tail="GBlue", four=False, windows=True):
    k = .46 if four else .4
    tube(body, k, -3.4, 3.3)
    if windows:
        for s in (-1, 1):
            panel("GDark", [(s * (k + .006), .12, -2.2), (s * (k + .006), .12, 1.5), (s * (k * .97 + .006), .2, 1.5), (s * (k * .97 + .006), .2, -2.2)], (s, 0, 0))
    else:  # a freighter: the cargo door and a stripe
        for s in (-1, 1):
            panel(tail, [(s * (k + .006), -.08, -2.2), (s * (k + .006), -.08, 1.5), (s * (k + .006), .06, 1.5), (s * (k + .006), .06, -2.2)], (s, 0, 0))
    u = k - .4  # the freighter is wider
    panel("GDark", [(-.2, .25 + u * 1.2, -3.02), (.2, .25 + u * 1.2, -3.02), (.24, .38 + u * 1.2, -2.72), (-.24, .38 + u * 1.2, -2.72)], (0, 1, -1))  # cockpit
    for s in (-1, 1):
        slab("GWing", [(s * .3, -.14, -.75), (s * 3.6, .12, 1.15), (s * 3.6, .12, 1.55), (s * .3, -.14, .95)], .2, .06)
        slab(tail, [(s * 3.6, .12, 1.15), (s * 3.72, .55, 1.5), (s * 3.72, .55, 1.72), (s * 3.6, .12, 1.55)], .06, .04)  # winglet
        slab("GWing", [(s * .1, .16, 2.35), (s * 1.4, .24, 3.0), (s * 1.4, .24, 3.28), (s * .1, .16, 3.0)], .1, .04)
        engine(s * 1.3, -.36, -.35)
        if four:
            engine(s * 2.35, -.26, .25)
    fin(tail, [(.25, 1.9), (1.55, 2.95), (1.55, 3.4), (.2, 3.1)], .1)


def bizjet():
    tube("GBody", .3, -2.5, 2.3, tail=1.3)
    for s in (-1, 1):
        panel("GGold", [(s * .306, -.03, -1.5), (s * .306, -.03, 1), (s * .306, .04, 1), (s * .306, .04, -1.5)], (s, 0, 0))
        slab("GWing", [(s * .2, -.12, -.2), (s * 2.5, .1, 1.1), (s * 2.5, .1, 1.4), (s * .2, -.12, .9)], .14, .05)
        slab("GGold", [(s * 2.5, .1, 1.1), (s * 2.6, .5, 1.35), (s * 2.6, .5, 1.5), (s * 2.5, .1, 1.4)], .05, .04)
        engine(s * .46, .14, 1.25, .17, .75)
        slab("GWing", [(s * .02, 1.1, 1.95), (s * 1.0, 1.12, 2.4), (s * 1.0, 1.12, 2.62), (s * .02, 1.1, 2.5)], .08, .04)
    panel("GDark", [(-.15, .19, -2.2), (.15, .19, -2.2), (.18, .3, -1.95), (-.18, .3, -1.95)], (0, 1, -1))
    fin("GGold", [(.2, 1.2), (1.1, 1.95), (1.1, 2.5), (.12, 2.2)], .08)


def hull(m, w, y0, y1, z0, z1, flare=1.0, low=None):
    """A ship's hull with a pointed, raked bow at z0 and a square stern at z1. low = colour under the waterline band."""
    def ring(y, k, rake):
        h = w / 2 * k
        L = z1 - z0
        return [(0, y, z0 + rake), (h * .62, y, z0 + rake + L * .07), (h, y, z0 + rake + L * .2), (h, y, z1), (-h, y, z1), (-h, y, z0 + rake + L * .2), (-h * .62, y, z0 + rake + L * .07)]
    bands = [(low or m, ring(y0, .8, .55), ring(y0 + (y1 - y0) * .35, .94, .3)), (m, ring(y0 + (y1 - y0) * .35, .94, .3), ring(y1, flare, 0))]
    for c, a, b in bands:
        n = len(a)
        poly(c, [[a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]] for i in range(n)])
    top = ring(y1, flare, 0)
    panel("GDeck", top, (0, 1, 0))
    return top


def container():
    hull("GNavy", 1.35, -.35, .45, -3.7, 3.4, low="GHullRed")
    rnd = random.Random(5)
    cols = ("GRed", "GGold", "GGreen", "GTeal", "GOrange", "GWhite")
    for k in range(7):  # bays of containers, three across
        z = -2.35 + k * .62
        for i in (-1, 0, 1):
            h = rnd.choice((2, 3, 3)) if k else 2
            y = .45
            while h:
                n = min(h, rnd.choice((1, 2)))
                bx(rnd.choice(cols), .38, .2 * n - .015, .55, i * .4, y, z, hide=[(0, -1, 0)])
                y += .2 * n
                h -= n
    bx("GWhite", 1.25, 1.15, .42, 0, .45, 2.3, hide=[(0, -1, 0)])
    bx("GWhite", 1.6, .1, .34, 0, 1.45, 2.26)  # bridge wings
    bx("GGlass", 1.27, .12, .02, 0, 1.28, 2.08, hide=[(0, 0, 1)])
    bx("GOrange", .4, .55, .4, 0, .45, 2.92, hide=[(0, -1, 0)])  # funnel
    bx("GDark", .42, .14, .42, 0, .95, 2.92, hide=[(0, -1, 0)])
    pipe("GWhite", [(0, 1.6, 2.3), (0, 2.0, 2.3)], .04)


def tanker():
    hull("GDark", 1.4, -.35, .35, -3.8, 3.5, low="GHullRed")
    for z in (-2.3, -1.3, -.3, .7):
        for x in (-.33, .33):
            bx("GOrange", .5, .07, .75, x, .35, z, hide=[(0, -1, 0)])
    bx("GWhite", .12, .12, 4.6, 0, .4, -.6, hide=[(0, -1, 0)])  # pipes along the deck
    bx("GWhite", 1.2, .1, .12, 0, .46, -.8)
    for x in (-.4, .4):
        pipe("GGold", [(x, .4, -.8), (x, .95, -.8), (x * 1.3, 1.05, -1.25)], .045)
    bx("GWhite", 1.25, .8, .7, 0, .35, 2.4, hide=[(0, -1, 0)])
    bx("GWhite", 1.6, .12, .36, 0, 1.15, 2.2)
    bx("GGlass", 1.2, .12, .02, 0, 1.0, 2.04, hide=[(0, 0, 1)])
    bx("GRed", .4, .6, .42, 0, .35, 3.05, hide=[(0, -1, 0)])
    bx("GDark", .42, .14, .44, 0, .9, 3.05, hide=[(0, -1, 0)])


def cruise():
    hull("GWhite", 1.3, -.35, .45, -3.7, 3.4, low="GNavy")
    for k in range(4):  # decks step back towards the bow
        z0, z1, w = -2.2 + k * .42, 3.0 - k * .18, 1.2 - k * .07
        y = .45 + k * .24
        bx("GWhite", w, .23, z1 - z0, 0, y, (z0 + z1) / 2, hide=[(0, -1, 0)])
        for s in (-1, 1):
            bx("GGlass", .02, .09, z1 - z0 - .4, s * (w / 2 + .005), y + .08, (z0 + z1) / 2, hide=[(-s, 0, 0)])
        bx("GGlass", w - .2, .09, .02, 0, y + .08, z0 - .005, hide=[(0, 0, 1)])
    bx("GPool", .5, .03, .9, 0, 1.41, .3, hide=[(0, -1, 0)])
    bx("GBlue", .42, .5, .6, 0, 1.41, 1.75, rx=0, hide=[(0, -1, 0)])
    bx("GRed", .44, .12, .62, 0, 1.75, 1.75, hide=[(0, -1, 0)])
    for s in (-1, 1):
        for i in range(5):
            bx("GOrange", .1, .1, .36, s * .66, .52, -.9 + i * .75)  # lifeboats
    pipe("GWhite", [(0, 1.41, -.7), (0, 1.8, -.6)], .05)


GLOBE = {"g_air": airliner, "g_cargo": lambda: airliner("GCargo", "GGold", True, False), "g_jet": bizjet, "g_box": container, "g_tank": tanker, "g_cruise": cruise}
B.UNITS.update(GLOBE)

"""The walk-in rooms in Blender: HQ office furniture, warehouse vehicles and people, and the supermarket's checkout and trolley.

    pip install bpy
    python3 roblox/tools/blender/export_units.py rooms     # writes Shared/BaseUnits/Mesh_r_<name>.lua

Game axes (y up), metres (1 m = 3.5 studs in the rooms), the front of a piece towards +z; vehicles drive towards -z, like
the boxes of Shared/RoomLife.lua. Placed by Shared/RoomLook.lua. No names, logos or signs with text.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
import build_base as K  # noqa: E402  (its helpers and colours)
import build_city  # noqa: E402,F401  (its colours)
from build_base import bx, cyl, face, g, lathe, pipe, poly  # noqa: E402

B.COL.update({
    "Oak": ("a9794c", 0.7, 0), "Fl1": ("9c7f60", 0.7, 0), "Fl2": ("a68868", 0.7, 0), "Fl3": ("917558", 0.7, 0), "OakDk": ("93663e", 0.7, 0), "OakLt": ("b98a5a", 0.7, 0), "Walnut": ("5f4129", 0.6, 0), "WalnutDk": ("46301f", 0.6, 0),
    "Leather": ("2f343b", 0.6, 0), "LeatherLt": ("434a53", 0.6, 0), "Fabric": ("5b7387", 0.95, 0), "FabricDk": ("475c6d", 0.95, 0), "Cushion": ("d98e3f", 0.95, 0),
    "Chrome": ("b4bac0", 0.3, 0.6), "Plaster": ("e9e6df", 0.9, 0), "PlasterDk": ("cfcbc2", 0.9, 0), "Rug": ("33475a", 1, 0), "RugIn": ("50687d", 1, 0), "RugLine": ("c9a45c", 1, 0),
    "Leaf": ("3d7a3f", 0.8, 0), "LeafDk": ("2c5c31", 0.8, 0), "LeafLt": ("5a9a4f", 0.8, 0), "Pot": ("e2ddd3", 0.7, 0), "PotDk": ("b9b2a4", 0.7, 0), "Soil": ("4a372a", 1, 0),
    "Paper": ("f1efe9", 0.9, 0), "BookR": ("9c3a33", 0.8, 0), "BookB": ("2f5480", 0.8, 0), "BookG": ("3e6d4c", 0.8, 0), "BookY": ("c99a3a", 0.8, 0), "Water": ("8cc3dc", 0.2, 0),
    "Skin": ("d9a77e", 0.8, 0), "Hair": ("3a2a20", 0.9, 0), "Suit": ("2c3c5a", 0.8, 0), "SuitDk": ("222f47", 0.8, 0), "Tie": ("a8382e", 0.7, 0), "Shoe": ("23201f", 0.7, 0),
    "Vest": ("e8762b", 0.8, 0), "Reflect": ("e6e8c8", 0.5, 0), "Helmet": ("f2b632", 0.5, 0), "Pants": ("38424f", 0.9, 0), "Shirt": ("4a5a6c", 0.9, 0),
    "Fur": ("c4762f", 1, 0), "FurLt": ("ecd9bf", 1, 0), "Nose": ("221d1b", 0.6, 0), "Collar": ("b8312f", 0.7, 0),
    "Truck": ("f0b323", 0.5, 0), "TruckDk": ("c98f17", 0.5, 0), "Steel": ("707a84", 0.5, 0.3), "SteelDk": ("3c444d", 0.6, 0.2), "Jack": ("d9652a", 0.5, 0), "Cart": ("2f86b8", 0.5, 0),
    "StoreGreen": ("2f8f4e", 0.6, 0), "Counter": ("37424f", 0.7, 0), "Belt": ("22262b", 0.9, 0), "Screen": ("4aa3d8", 0.4, 0), "Far1": ("8ba6bd", 1, 0), "Far2": ("71899f", 1, 0),
    "Far3": ("59708a", 1, 0), "SkyHi": ("8fbbe0", 1, 0), "SkyLo": ("c3dcee", 1, 0), "Art1": ("d98e3f", 0.9, 0), "Art2": ("2f6d7a", 0.9, 0), "Art3": ("a8483c", 0.9, 0), "Lit": ("ffe2a0", 0.4, 0),
})


# ------------------------------------------------------------------------------------------------ the HQ's shell (16 x 12 m)
def floor():
    """Oak planks in three tones, laid along x."""
    rnd = random.Random(4)
    rows, w = 40, .3
    for r in range(rows):
        x, z = -8.0, -6 + r * w
        L = 1.0 + rnd.random() * 1.6
        while x < 8:
            e = min(8, x + L)
            face(rnd.choice(("Fl1", "Fl2", "Fl3", "Fl1")), [(x + .008, .012, z + w - .008), (e - .008, .012, z + w - .008), (e - .008, .012, z + .008), (x + .008, .012, z + .008)])
            x, L = e, 2.2 + rnd.random() * 1.2
    face("WalnutDk", [(-8, .006, 6), (8, .006, 6), (8, .006, -6), (-8, .006, -6)])


def ceiling():
    """Coffered ceiling with long light strips; y = 0 is the ceiling, everything hangs under it."""
    for z in (-5.7, 5.7):
        bx("Plaster", 16, .22, .6, 0, -.22, z, hide=[(0, 1, 0)])
    for x in (-7.7, 7.7):
        bx("Plaster", .6, .22, 10.8, x, -.22, 0, hide=[(0, 1, 0)])
    for x in (-2.55, 2.55):
        bx("Walnut", .16, .2, 10.8, x, -.2, 0, hide=[(0, 1, 0)])
    for z in (-1.8, 1.8):
        bx("Walnut", 14.8, .18, .16, 0, -.18, z, hide=[(0, 1, 0)])
    for x in (-5.0, 0, 5.0):
        for z in (-3.6, 0, 3.6):
            bx("PlasterDk", 3.0, .08, .3, x, -.08, z, hide=[(0, 1, 0)])
            bx("Lit", 2.8, .03, .18, x, -.105, z, hide=[(0, 1, 0)])


def windows():
    """Slim frames, sill and curtains over the row of windows (z = 0 is the wall's inner face, sill at 0.9 m, head at 2.7 m)."""
    bx("Walnut", 15.4, .07, .34, 0, .88, .14, hide=[(0, 0, -1)])
    bx("Walnut", 15.4, .1, .16, 0, 2.7, .06, hide=[(0, 0, -1)])
    for x in (-7.6, -5.2, -2.6, 0, 2.6, 5.2, 7.6):
        bx("SteelDk", .1, 1.8, .12, x, .9, .03, hide=[(0, 0, -1), (0, 1, 0), (0, -1, 0)])
    bx("SteelDk", 15.2, .04, .06, 0, 2.2, .0)
    for x in (-3.9, 3.9, -6.4, 6.4, -1.3, 1.3):  # low radiators under the sill
        bx("Plaster", 1.9, .55, .1, x, .15, .08, hide=[(0, 0, -1)])
        for i in range(6):
            bx("PlasterDk", .05, .45, .02, x - .75 + i * .3, .2, .14, hide=[(0, 0, -1), (0, 1, 0), (0, -1, 0)])
    for s in (-1, 1):  # curtains as a folded sheet
        n = 8
        a = [(s * (7.95 - i * .075), 0, .22 + (.09 if i % 2 else 0)) for i in range(n + 1)]
        for p, q in zip(a, a[1:]):
            c = [(p[0], .12, p[2]), (q[0], .12, q[2]), (q[0], 2.85, q[2]), (p[0], 2.85, p[2])]
            face("Fabric" if a.index(p) % 2 else "FabricDk", c if s < 0 else c[::-1])


def sky():
    """What you see through the windows: sky and three rows of a hazy skyline. z = 0 is just outside the glass."""
    face("SkyLo", [(-24, -6, -14), (24, -6, -14), (24, 4, -14), (-24, 4, -14)])
    face("SkyHi", [(-24, 4, -14), (24, 4, -14), (24, 14, -14), (-24, 14, -14)])
    rnd = random.Random(11)
    for row, (z, m, lo, hi) in enumerate(((-12, "Far1", 3, 7.5), (-9, "Far2", 1.6, 5), (-6, "Far3", .4, 3))):
        x = -20 + row
        while x < 20 - row:
            w = 1.2 + rnd.random() * 1.6
            h = lo + rnd.random() ** 1.6 * (hi - lo)
            bx(m, w, h + 6, 1, x + w / 2, -6, z, hide=[(0, 0, -1), (0, -1, 0)])
            if rnd.random() < .35:
                bx(m, w * .5, .7, .6, x + w / 2, h, z, hide=[(0, 0, -1), (0, -1, 0)])
            for k in range(int((h + .5) / .8)):  # window bands
                if rnd.random() < .8:
                    face("SkyLo" if row < 2 else "Far1", [(x + .15, h - .35 - k * .8, z + .52), (x + w - .15, h - .35 - k * .8, z + .52), (x + w - .15, h - .12 - k * .8, z + .52), (x + .15, h - .12 - k * .8, z + .52)])
            x += w + rnd.random() * 1.1


def slats():
    """Timber feature wall behind the company sign, 5 m wide."""
    bx("WalnutDk", 5.0, 3.0, .04, 0, .06, .02, hide=[(0, 0, -1)])
    n = 28
    for i in range(n):
        bx("Walnut", .1, 3.0, .06, -2.43 + i * 4.86 / (n - 1), .06, .06, hide=[(0, 0, -1), (0, 1, 0), (0, -1, 0)])


def art():
    """Three framed abstract prints side by side."""
    for i, (a, b, c) in enumerate((("Art1", "Art2", "Paper"), ("Art2", "Paper", "Art3"), ("Art3", "Art1", "Paper"))):
        x = (i - 1) * 1.05
        bx("WalnutDk", .86, 1.16, .05, x, 0, .025, hide=[(0, 0, -1)])
        z = .056
        def q(m, x0, y0, x1, y1, dz=0):
            face(m, [(x + x0, y0, z + dz), (x + x1, y0, z + dz), (x + x1, y1, z + dz), (x + x0, y1, z + dz)])  # noqa: B023
        q(c, -.37, .06, .37, 1.1)
        q(a, -.27, .16, .1 - i * .06, .62 + i * .1, .004)
        q(b, -.04 - i * .05, .45, .27, 1.0 - i * .12, .008)


# ------------------------------------------------------------------------------------------------ furniture
def rug(w, d):
    for i, (m, k) in enumerate((("Rug", 0), ("RugLine", .16), ("RugIn", .22))):
        y = .02 + i * .006
        face(m, [(-w / 2 + k, y, d / 2 - k), (w / 2 - k, y, d / 2 - k), (w / 2 - k, y, -d / 2 + k), (-w / 2 + k, y, -d / 2 + k)])


def desk():
    """Executive desk, 2.2 x 1.0 m; you sit at -z, visitors stand at +z."""
    bx("Walnut", 2.2, .06, 1.0, 0, .72, 0)
    bx("WalnutDk", 2.1, .05, .9, 0, .67, 0)
    for x in (-.88, .88):
        bx("Walnut", .4, .67, .84, x, 0, 0)
        for i in range(3):
            bx("WalnutDk", .34, .17, .02, x, .07 + i * .2, -.43, hide=[(0, 0, 1)])
            bx("Chrome", .12, .02, .03, x, .16 + i * .2, -.45)
    bx("WalnutDk", 1.4, .5, .04, 0, .17, .36)
    for i in range(7):
        bx("Walnut", .1, .5, .03, -.57 + i * .19, .17, .395, hide=[(0, 0, -1)])
    for x, ry in ((-.3, .18), (.38, -.18)):  # two monitors facing the chair
        bx("SteelDk", .3, .02, .2, x, .78, .16)
        bx("SteelDk", .04, .2, .04, x, .78, .2)
        bx("Black", .64, .38, .04, x, .93, .18, 0, ry)
        bx("Screen", .6, .33, .01, x - .024 * math.sin(ry), .955, .18 - .024 * math.cos(ry), 0, ry)
        bx("Steel", .16, .1, .02, x, 1.05, .215, 0, ry)
    bx("Black", .46, .02, .15, .02, .78, -.2)
    bx("Black", .07, .03, .11, .36, .78, -.2)
    bx("Paper", .22, .02, .3, -.72, .78, -.12, 0, .2)
    bx("BookB", .24, .035, .32, .82, .78, -.1, 0, -.15)
    bx("BookR", .22, .03, .3, .82, .815, -.1, 0, .1)
    cyl("Pot", .045, .1, -.48, .78, -.24, 8)
    cyl("Brass" if "Brass" in B.COL else "RugLine", .09, .02, .92, .78, .3, 10)  # lamp
    pipe("RugLine", [(.92, .8, .3), (.92, 1.12, .3), (.8, 1.22, .2)], .014)
    lathe("StoreGreen", [(.03, .1), (.11, 0), (.1, 0), (0, .06)], g(.77, 1.13, .17), "z", 10)


def chair():
    """Office armchair facing +z."""
    for i in range(5):
        a = i * math.tau / 5
        pipe("SteelDk", [(0, .1, 0), (.3 * math.cos(a), .06, .3 * math.sin(a))], .025)
        bx("Black", .06, .06, .06, .3 * math.cos(a), 0, .3 * math.sin(a))
    cyl("Chrome", .035, .32, 0, .1, 0, 6)
    bx("Leather", .56, .12, .54, 0, .42, 0, .06)
    bx("Leather", .54, .74, .1, 0, .56, -.27, .06, 0, -.14)
    bx("LeatherLt", .4, .2, .05, 0, 1.0, -.26, 0, 0, -.14)
    bx("LeatherLt", .44, .02, .42, 0, .54, .02)
    for s in (-1, 1):
        bx("SteelDk", .04, .24, .05, s * .31, .46, 0)
        bx("Leather", .08, .05, .34, s * .31, .7, 0)


def sofa():
    """Three-seat sofa, 2.3 m, facing +z."""
    for x in (-1.0, 1.0):
        for z in (-.3, .34):
            bx("WalnutDk", .06, .12, .06, x, 0, z)
    bx("FabricDk", 2.3, .2, .88, 0, .12, 0, .06)
    for i in range(3):
        bx("Fabric", .64, .16, .68, (i - 1) * .66, .32, .08, .07)
        bx("Fabric", .64, .44, .18, (i - 1) * .66, .44, -.26, .07, 0, -.16)
    bx("FabricDk", 2.3, .74, .16, 0, .12, -.4, .06)
    for s in (-1, 1):
        bx("FabricDk", .2, .52, .88, s * 1.08, .12, 0, .07)
    for x, r in ((-.78, .3), (.76, -.35)):
        bx("Cushion", .36, .34, .13, x, .47, -.04, .06, r, -.3)


def ctable():
    """Low coffee table with a book pile and a bowl."""
    bx("Walnut", 1.2, .05, .62, 0, .36, 0)
    bx("WalnutDk", 1.0, .03, .5, 0, .13, 0)
    for x in (-.54, .54):
        for z in (-.26, .26):
            bx("SteelDk", .04, .36, .04, x, 0, z)
    bx("BookG", .3, .03, .22, -.3, .41, .05, 0, .2)
    bx("Paper", .26, .025, .2, -.3, .44, .05, 0, -.1)
    lathe("Pot", [(.06, 0), (.15, .09), (.12, .08), (0, .03)], g(.25, .41, 0), "z", 10)


def meet():
    """Meeting table for six with chairs, 3.0 x 1.2 m along x."""
    bx("Oak", 3.0, .06, 1.2, 0, .71, 0, .02)
    bx("WalnutDk", 2.9, .03, 1.1, 0, .68, 0)
    for x in (-.95, .95):
        bx("SteelDk", .1, .66, .5, x, .03, 0)
        bx("SteelDk", .16, .04, .9, x, 0, 0)
    bx("Black", .5, .012, .16, 0, .77, 0)
    for x, z, r in ((-1.0, .3, .1), (0, .33, -.15), (1.0, -.3, 3.0), (-.9, -.32, 3.3)):
        bx("Paper", .21, .008, .3, x, .77, z, 0, r)
    for x, z in ((-.7, .36), (.3, .4), (.7, -.36)):
        cyl("Pot", .04, .09, x, .77, z, 8)
    bx("SteelDk", .34, .015, .24, 1.05, .77, .3)
    bx("Screen", .32, .2, .012, 1.05, .785, .42 - .24, 0, 0, -.25)
    for s in (-1, 1):
        for x in (-1.0, 0, 1.0):
            z = s * .85
            bx("LeatherLt", .46, .07, .44, x, .42, z)
            bx("LeatherLt", .44, .42, .05, x, .52, z + s * .23, 0, 0, s * .12)
            for a in (-.2, .2):
                for b in (-.19, .19):
                    bx("Chrome", .03, .42, .03, x + a, 0, z + b, hide=[(0, 1, 0)])


def shelf():
    """Bookcase, 2.0 x 2.3 m, back against a wall at z = 0."""
    bx("Walnut", 2.0, 2.3, .03, 0, 0, .015, hide=[(0, 0, -1)])
    for x in (-.98, 0, .98):
        bx("Walnut", .05, 2.3, .36, x, 0, .2)
    rnd = random.Random(3)
    for i in range(6):
        y = [0, .55, .98, 1.41, 1.84, 2.27][i]
        bx("Walnut", 2.0, .05 if i else .1, .37, 0, y, .2)
    for s in (-1, 1):
        bx("WalnutDk", .88, .42, .02, s * .49, .11, .385)
        bx("Chrome", .14, .02, .03, s * .2, .32, .4)
    for lv, y in enumerate((.6, 1.03, 1.46, 1.89)):
        for s in (0, 1):
            x0, k = -.93 + s * .98, (lv * 2 + s) % 5
            if k == 1:
                lathe("PotDk", [(.05, 0), (.1, .1), (.05, .22), (.04, .26)], g(x0 + .2, y, .22), "z", 8)
                bx("Art1", .3, .24, .03, x0 + .6, y, .14)
                continue
            if k == 3:
                lathe("Pot", [(.06, 0), (.08, .1), (.07, .1), (0, .08)], g(x0 + .66, y, .22), "z", 8)
                for q in range(5):
                    leaf(x0 + .66, y + .1, .22, q * 1.26, .16, .12, .05, "LeafLt")
            x = x0 + .02
            while x < x0 + (.45 if k == 3 else .8):
                w, h = .035 + rnd.random() * .035, .24 + rnd.random() * .08
                bx(rnd.choice(("BookR", "BookB", "BookG", "BookY", "Paper", "Leather")), w, h, .22, x + w / 2, y, .2, hide=[(0, 0, -1)])
                x += w + .004


def leaf(x, y, z, a, r, up, w, m):
    """One bent two-sided leaf from x, y, z outwards in direction a."""
    c, s = math.cos(a), math.sin(a)
    p = lambda k, h, q: (x + c * r * k - s * q, y + h, z + s * r * k + c * q)  # noqa: E731
    P = [p(0, 0, 0), p(.5, up, w), p(1, up * .75, 0), p(.5, up, -w)]
    for q in ([P[0], P[1], P[2]], [P[0], P[2], P[3]]):
        face(m, q)
        face(m, [(v[0], v[1] - .004, v[2]) for v in q][::-1])


def plantpot():
    """Tall potted plant, 1.6 m."""
    lathe("Pot", [(.17, 0), (.24, .42), (.21, .42), (.2, .38)], g(0, 0, 0), "z", 12)
    cyl("Soil", .2, .37, 0, 0, 0, 10)
    rnd = random.Random(7)
    for k in range(4):
        a = k * 1.7
        x, z, h = .1 * math.cos(a), .1 * math.sin(a), .75 + k * .17
        pipe("OakDk", [(x * .3, .36, z * .3), (x, h, z)], .018)
        for i in range(7):
            leaf(x, h - .04 * (i % 3), z, i * .9 + k, .34 + rnd.random() * .14, .16 + rnd.random() * .14, .075, ("Leaf", "LeafDk", "LeafLt")[(i + k) % 3])


def coffee():
    """Coffee corner: cabinet 1.8 m with a machine, cups and a small fridge; the back at z = 0."""
    bx("Walnut", 1.8, .84, .56, 0, .06, .29, hide=[(0, 0, -1)])
    bx("SteelDk", 1.7, .06, .5, 0, 0, .27)
    bx("Plaster", 1.86, .05, .62, 0, .9, .31)
    for x in (-.6, 0, .6):
        bx("WalnutDk", .56, .74, .02, x, .11, .575)
        bx("Chrome", .02, .2, .03, x + .2, .55, .59)
    bx("SteelDk", .44, .46, .4, -.45, .95, .28)
    bx("Black", .36, .2, .06, -.45, 1.02, .47)
    bx("Chrome", .4, .03, .2, -.45, .95, .5)
    bx("Chrome", .3, .05, .08, -.45, 1.24, .5)
    bx("Screen", .14, .06, .01, -.45, 1.31, .485)
    cyl("Pot", .04, .08, -.45, .98, .52, 8)
    for i in range(5):
        cyl("Pot", .04, .09, .1 + (i % 3) * .11, .95 + (i // 3) * .09, .25, 8)
    lathe("OakLt", [(.1, 0), (.17, .1), (.14, .09), (0, .04)], g(.65, .95, .32), "z", 10)
    for i in range(5):
        bx(("Art1", "LeafLt", "Art3")[i % 3], .08, .08, .08, .65 + .07 * math.cos(i * 1.3), 1.0, .32 + .07 * math.sin(i * 1.3), 0, i)
    bx("Oak", 1.8, .04, .24, 0, 1.7, .13)
    for i in range(6):
        cyl(("Pot", "Art2", "PotDk")[i % 3], .05, .14, -.7 + i * .28, 1.74, .13, 8)


def cooler():
    bx("Plaster", .36, .95, .36, 0, 0, 0)
    bx("SteelDk", .26, .22, .02, 0, .6, .185)
    for x in (-.06, .06):
        bx(("BookB" if x < 0 else "BookR"), .04, .05, .05, x, .74, .2)
    bx("Chrome", .26, .02, .1, 0, .58, .22)
    lathe("Water", [(.08, 0), (.16, .06), (.17, .36), (.1, .42), (0, .42)], g(0, .95, 0), "z", 12)


# ------------------------------------------------------------------------------------------------ people and the dog
def head(y, hat=None, z=0.0):
    lathe("Skin", [(.03, 0), (.1, .03), (.125, .13), (.115, .22), (.06, .29), (0, .3)], g(0, y, z), "z", 12)
    for s in (-1, 1):
        bx("Shoe", .022, .03, .01, s * .045, y + .15, z + .118)
    if hat == "helmet":
        lathe("Helmet", [(.155, 0), (.15, .06), (.1, .14), (0, .165)], g(0, y + .19, z), "z", 12)
        bx("Helmet", .22, .02, .12, 0, y + .185, z + .13)
    else:
        lathe("Hair", [(.128, 0), (.135, .07), (.1, .14), (0, .165)], g(0, y + .175, z - .012), "z", 12)
        bx("Hair", .22, .16, .08, 0, y + .06, z - .1)


def arm(m, s, pts, hand=True):
    pipe(m, [(s * p[0], p[1], p[2]) for p in pts], .062)
    if hand:
        x, y, z = pts[-1]
        bx("Skin", .07, .09, .07, s * x, y - .06, z)


def torso(m, y0, y1, w=.38, d=.22, z=0.0):
    B.box(m, (w, d, y1 - y0), g(0, (y0 + y1) / 2, z), bevel=.06)


def staff():
    """Office worker in a suit, 1.55 m, facing +z."""
    for s in (-1, 1):
        pipe("SuitDk", [(s * .09, .72, 0), (s * .09, .05, 0)], .08)
        bx("Shoe", .11, .07, .24, s * .09, 0, .04)
    torso("Suit", .66, 1.2)
    face("Paper", [(-.07, 1.17, .113), (0, .9, .113), (.07, 1.17, .113)])
    bx("Tie", .035, .2, .01, 0, .95, .118)
    arm("Suit", 1, [(.2, 1.12, 0), (.25, .9, .02), (.2, .82, .2)])
    arm("Suit", -1, [(.2, 1.12, 0), (.25, .9, .0), (.24, .7, .04)])
    bx("Leather", .2, .28, .02, .12, .78, .24, 0, 0, -.5)  # tablet
    cyl("Skin", .05, .08, 0, 1.18, 0, 8)
    head(1.24)


def crew(seated=False):
    """Warehouse worker in a hi-vis vest facing -z (RoomLife). The walking one has no legs: the game swings those itself."""
    f = -1
    torso("Shirt", .48, 1.06)
    B.box("Vest", (.41, .25, .42), g(0, .82, 0), bevel=.06)
    for y in (.7, .9):
        bx("Reflect", .425, .045, .265, 0, y, 0)
    if seated:
        for s in (-1, 1):
            arm("Shirt", s, [(.21, .98, 0), (.25, .78, f * .05), (.16, .76, f * .3)])
            pipe("Pants", [(s * .1, .5, 0), (s * .11, .5, f * .34), (s * .11, .16, f * .38)], .08)
            bx("Shoe", .1, .07, .22, s * .11, .08, f * .42)
    else:
        bx("Pants", .36, .06, .22, 0, .46, 0)
        for s in (-1, 1):
            arm("Shirt", s, [(.21, .98, 0), (.25, .76, 0), (.24, .56, f * .05)])
    cyl("Skin", .05, .08, 0, 1.04, 0, 8)
    before = set(B.bpy.data.objects)
    head(1.1, "helmet")
    for o in set(B.bpy.data.objects) - before:  # heads are made facing +z
        o.data.transform(B.Matrix.Rotation(math.pi, 4, "Z") @ o.matrix_world)
        o.matrix_world = B.Matrix.Identity(4)


def dog():
    """Shiba sitting pretty, facing +z."""
    B.tube("Fur", [(g(0, .34, .16), .13, .14), (g(0, .3, 0), .14, .15), (g(0, .2, -.2), .16, .17), (g(0, .16, -.3), .1, .12)], 8)
    lathe("FurLt", [(.0, 0), (.09, .04), (.1, .16), (0, .24)], g(0, .2, .2), "z", 8)
    for s in (-1, 1):
        pipe("Fur", [(s * .08, .32, .2), (s * .08, .04, .22)], .045)
        bx("FurLt", .08, .05, .12, s * .08, 0, .24)
        B.tube("Fur", [(g(s * .12, .2, -.2), .06, .1), (g(s * .14, .08, -.08), .055, .07), (g(s * .14, .04, .04), .04, .04)], 6)
        poly("Fur", [[(s * .05, .66, .24), (s * .13, .64, .22), (s * .1, .78, .22)], [(s * .05, .66, .2), (s * .13, .64, .19), (s * .1, .78, .22)],
                     [(s * .05, .66, .24), (s * .05, .66, .2), (s * .1, .78, .22)], [(s * .13, .64, .22), (s * .13, .64, .19), (s * .1, .78, .22)]])
        bx("Nose", .022, .026, .01, s * .05, .575, .355)
    B.tube("Fur", [(g(0, .4, .16), .09, .09), (g(0, .5, .2), .09, .09)], 8)
    bx("Collar", .2, .035, .2, 0, .41, .18)
    B.box("Fur", (.24, .22, .2), g(0, .57, .24), bevel=.07)
    B.box("FurLt", (.11, .13, .09), g(0, .525, .38), bevel=.03)
    bx("Nose", .045, .035, .03, 0, .545, .44)
    B.tube("Fur", [(g(0, .2, -.3), .05, .05), (g(0, .38, -.38), .06, .06), (g(0, .48, -.28), .05, .05), (g(0, .42, -.2), .02, .02)], 6)


# ------------------------------------------------------------------------------------------------ warehouse vehicles (forward = -z)
def wheel(x, z, r, w):
    lathe("Tyre", [(0, -w / 2), (r, -w / 2), (r, w / 2), (0, w / 2)], g(x, r, z), "x", 14)
    for s in (-1, 1):
        lathe("Steel", [(0, 0), (r * .5, 0), (r * .4, s * .02), (0, s * .02)][::s], g(x + s * w / 2, r, z), "x", 8)


def fork():
    """Counterbalance forklift, 1.15 x 2.1 m + forks, 2.4 m high."""
    for s in (-1, 1):
        wheel(s * .5, -.5, .3, .22)
        wheel(s * .47, .68, .23, .18)
    B.box("Truck", (1.0, 1.35, .42), g(0, .5, .1), bevel=.06)
    B.box("SteelDk", (1.04, .5, .62), g(0, .66, .86), bevel=.1)
    bx("Truck", .96, .1, .4, 0, .95, .84)
    bx("SteelDk", .9, .04, .7, 0, .71, -.25)
    B.box("Truck", (.9, .3, .34), g(0, .84, -.56), bevel=.05)
    for s in (-1, 1):
        bx("Black", .06, .06, .4, s * .52, .34, .1)
        bx("Lit", .12, .1, .04, s * .34, .84, -.73)
        pipe("SteelDk", [(s * .44, .9, -.6), (s * .42, 2.12, -.3), (s * .42, 2.12, .72), (s * .44, 1.0, .82)], .035)
    for i in range(6):
        bx("SteelDk", .86, .03, .06, 0, 2.12, -.24 + i * .19)
    bx("Leather", .5, .12, .46, 0, .86, .3, .06)
    bx("Leather", .48, .5, .1, 0, .96, .54, .06, 0, .1)
    pipe("SteelDk", [(0, .9, -.4), (0, 1.12, -.26)], .025)
    lathe("Black", [(.17, 0), (.17, .03), (.13, .03), (.13, 0)], g(0, 1.12, -.25), "z", 12)
    cyl("Vest", .06, .1, .3, 2.15, .6, 8)
    # mast, carriage, load guard, forks
    for s in (-1, 1):
        bx("SteelDk", .09, 2.35, .13, s * .36, .08, -.86)
        bx("Steel", .05, 2.2, .08, s * .27, .12, -.88)
        bx("Steel", .11, .045, 1.05, s * .24, .06, -1.5)
        bx("Steel", .11, .5, .05, s * .24, .06, -.99)
    for y in (.22, .5, 2.38):
        bx("SteelDk", .84, .08, .06, 0, y, -.92 if y < 1 else -.86)
    cyl("Chrome", .04, 1.5, 0, .3, -.86, 6)
    for i in range(4):
        bx("SteelDk", .03, .6, .03, -.33 + i * .22, .56, -.94)
    bx("SteelDk", .74, .03, .03, 0, 1.15, -.94)


def jack():
    """Electric pallet jack; the forks point to -z."""
    B.box("Jack", (.62, .5, .5), g(0, .42, .25), bevel=.06)
    B.box("SteelDk", (.54, .34, .18), g(0, .72, .22), bevel=.04)
    bx("Black", .62, .12, .52, 0, .06, .25)
    for s in (-1, 1):
        bx("Steel", .16, .06, 1.2, s * .19, .08, -.6)
        bx("Black", .08, .07, .14, s * .19, 0, -1.05)
    wheel(0, .32, .12, .18)
    pipe("SteelDk", [(0, .6, .5), (0, 1.12, .86)], .035)
    pipe("Black", [(-.17, 1.14, .84), (-.12, 1.2, .92), (.12, 1.2, .92), (.17, 1.14, .84)], .025)
    bx("Vest", .08, .05, .06, 0, 1.17, .9)
    bx("Lit", .12, .02, .06, .12, .81, .22)


def cart():
    """Electric tow cart with a canopy and a cargo bed at the back; forward = -z."""
    for s in (-1, 1):
        for z in (-.62, .62):
            wheel(s * .46, z, .21, .16)
    B.box("Cart", (1.02, 1.95, .18), g(0, .36, 0), bevel=.05)
    B.box("Cart", (.98, .3, .42), g(0, .6, -.82), bevel=.08)
    for s in (-1, 1):
        lathe("Lit", [(0, 0), (.06, 0), (.05, .02), (0, .02)], g(s * .33, .62, -.975), "y", 8)
        for z in (-.7, .16):
            pipe("SteelDk", [(s * .45, .45, z), (s * .45, 1.82, z + .04)], .025)
    B.box("Plaster", (1.08, 1.12, .07), g(0, 1.85, -.25), bevel=.03)
    bx("Cart", 1.1, .03, 1.14, 0, 1.82, -.25)
    bx("Leather", .84, .12, .42, 0, .56, -.06, .06)
    bx("Leather", .84, .42, .09, 0, .66, .16, .06, 0, .12)
    bx("SteelDk", .84, .12, .4, 0, .45, -.06)
    pipe("SteelDk", [(-.2, .78, -.62), (-.2, .92, -.48)], .02)
    lathe("Black", [(.14, 0), (.14, .03), (.105, .03), (.105, 0)], g(-.2, .92, -.47), "z", 10)
    bx("SteelDk", .96, .04, .74, 0, .45, .6)
    for s in (-1, 1):
        bx("Steel", .03, .16, .74, s * .47, .49, .6)
    bx("Steel", .96, .16, .03, 0, .49, .96)
    for x, z, w, h in ((-.22, .55, .4, .3), (.22, .72, .34, .22), (.2, .42, .3, .26)):
        bx("OakLt", w, h, w * .8, x, .49, z)
        bx("Paper", .06, h + .005, w * .81, x, .49, z)


# ------------------------------------------------------------------------------------------------ supermarket
def trolley():
    """Shopping trolley, handle towards -z."""
    for x in (-.2, .2):
        for z in (-.3, .32):
            lathe("Black", [(0, -.015), (.05, -.015), (.05, .015), (0, .015)], g(x, .05, z), "x", 8)
            bx("Steel", .03, .08, .04, x, .08, z)
        pipe("Chrome", [(x, .15, .36), (x, .15, -.32), (x * 1.2, .5, -.36), (x * 1.25, .95, -.45)], .014)
    bx("Chrome", .42, .015, .62, 0, .17, .02)
    # basket: a tapered cage of wires over thin sheets
    def ring(y, w, z0, z1):
        return [(-w, y, z0), (w, y, z0), (w, y, z1), (-w, y, z1)]
    lo, hi = ring(.48, .2, -.3, .3), ring(.86, .27, -.4, .42)
    for k in range(4):
        t = k / 3
        r = [tuple(a + (b - a) * t for a, b in zip(p, q)) for p, q in zip(lo, hi)]
        pipe("Chrome", r + [r[0]], .014 if k == 3 else .007)
    for i in range(4):
        a, b, c, d = lo[i], lo[(i + 1) % 4], hi[(i + 1) % 4], hi[i]
        n = 5 if i % 2 == 0 else 8
        for j in range(n + 1):
            m = lambda p, q: tuple(u + (v - u) * j / n for u, v in zip(p, q))  # noqa: E731,B023
            pipe("Chrome", [m(a, b), m(d, c)], .006)
    for j in range(5):
        x = -.16 + j * .08
        pipe("Chrome", [(x, .48, -.3), (x, .48, .3)], .006)
    pipe("Collar", [(-.27, .97, -.46), (.27, .97, -.46)], .022)
    bx("Collar", .3, .1, .02, 0, .72, .4)


def checkout():
    """Checkout lane, 0.75 x 1.9 m: belt at -z, till and scanner in the middle, packing end at +z."""
    B.box("Counter", (.62, 1.75, .72), g(0, .4, -.02), bevel=.03)
    bx("Black", .56, .06, 1.68, 0, 0, -.02)
    bx("StoreGreen", .645, .09, 1.77, 0, .66, -.02)
    bx("Chrome", .68, .04, 1.82, 0, .78, -.02)
    bx("Belt", .46, .02, .98, 0, .82, -.36)
    for z in (-.86, .14):
        pipe("Chrome", [(-.23, .83, z), (.23, .83, z)], .02)
    bx("Helmet", .03, .035, .32, .1, .84, -.5)
    bx("Black", .34, .012, .24, 0, .82, .3)
    bx("Collar", .22, .004, .03, 0, .833, .3)
    bx("SteelDk", .34, .24, .06, 0, .82, .47)
    bx("Screen", .26, .1, .01, 0, .92, .435)
    # till screen and card reader on poles
    pipe("SteelDk", [(-.26, .82, .2), (-.26, 1.1, .2)], .02)
    bx("Black", .04, .24, .34, -.26, 1.08, .2)
    bx("Screen", .01, .2, .3, -.283, 1.1, .2)
    pipe("SteelDk", [(.27, .82, .1), (.27, 1.02, .1)], .016)
    bx("Black", .09, .15, .05, .27, 1.0, .1, 0, 0, -.4)
    # goods on the belt, bags at the packing end
    for x, z, w, h, m in ((-.1, -.7, .1, .16, "BookR"), (.08, -.62, .14, .09, "BookY"), (-.06, -.34, .12, .2, "Water"), (.09, -.26, .1, .1, "LeafLt"), (-.12, -.1, .16, .07, "Paper")):
        bx(m, w, h, w * .8, x, .84, z, 0, x * 3)
    for x, m in ((-.15, "Paper"), (.15, "StoreGreen")):
        bx(m, .22, .27, .14, x, .82, .7)
        pipe(m, [(x - .05, 1.09, .7), (x - .04, 1.16, .7), (x + .04, 1.16, .7), (x + .05, 1.09, .7)], .008)


ROOMS = {"r_floor": floor, "r_ceil": ceiling, "r_win": windows, "r_sky": sky, "r_slats": slats, "r_art": art, "r_rug": lambda: rug(3.6, 2.8), "r_desk": desk, "r_chair": chair,
         "r_sofa": sofa, "r_ctable": ctable, "r_meet": meet, "r_shelf": shelf, "r_plant": plantpot, "r_coffee": coffee, "r_cooler": cooler, "r_staff": staff, "r_dog": dog,
         "r_crew": crew, "r_driver": lambda: crew(True), "r_fork": fork, "r_jack": jack, "r_cart": cart, "r_trolley": trolley, "r_check": checkout}
B.UNITS.update(ROOMS)

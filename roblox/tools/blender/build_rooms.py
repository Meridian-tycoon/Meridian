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
    # the president's office
    "WalnutLt": ("74502f", 0.6, 0), "Brass": ("c39a4a", 0.35, 0.3), "Gold": ("c9a045", 0.4, 0.2), "GoldDk": ("94712a", 0.4, 0.2), "PlasterHi": ("ece7db", 0.9, 0), "Marble": ("dcd7cb", 0.6, 0),
    "Crystal": ("d8e6ee", 0.15, 0), "Drape": ("8a2430", 0.95, 0), "DrapeDk": ("6b1a25", 0.95, 0), "Carpet": ("7d2029", 1, 0), "CarpetDk": ("571620", 1, 0), "CarpetIn": ("8c2832", 1, 0),
    "NavySeal": ("1f3358", 0.8, 0), "NavyDk": ("182844", 0.8, 0), "Oxblood": ("6d2b26", 0.55, 0), "OxbloodLt": ("7f3730", 0.55, 0), "OxbloodDk": ("4c1c19", 0.55, 0),
    # the bunker
    "BnkWall": ("5d6a76", 0.8, 0), "BnkWallLt": ("73818d", 0.8, 0), "BnkLow": ("414c57", 0.8, 0), "BnkDk": ("22292f", 0.9, 0), "BnkRib": ("4a5661", 0.6, 0.2), "Deck": ("3d464e", 0.8, 0),
    "DeckLt": ("46505a", 0.8, 0), "Copper": ("a8663c", 0.5, 0.3), "MapSea": ("10293b", 0.5, 0), "MapGrid": ("1f4c66", 0.6, 0), "MapLand": ("3fa9c9", 0.5, 0), "HoloSea": ("17566f", 0.4, 0), "HoloLand": ("63e0f2", 0.4, 0), "LedG": ("4fd07c", 0.5, 0),
    "Seat": ("2d343b", 0.8, 0), "SeatLt": ("3d464f", 0.8, 0), "BlastDoor": ("66727d", 0.5, 0.3), "BlastLt": ("7b8893", 0.5, 0.3), "IceLt": ("e3eef5", 0.9, 0), "IceDk": ("9fbacd", 0.9, 0),
    "OpsShirt": ("4b5a48", 0.9, 0), "OpsPants": ("343d35", 0.9, 0),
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


# ------------------------------------------------------------------------------------------------ the president's office (16 x 12 m, 3.2 m high)
def wallbox(side, m, w, h, d, u, y, off=0.0, hide_ends=False):
    """Box on a wall of a 2a x 2b room: u = metres along the wall, off = how far its back stands off the wall face."""
    a, b = SHELL
    f = (off + d / 2)
    if hide_ends and side in "we":  # the long strips meet in the corners
        w -= 2 * (off + d)
    ends = [(1, 0, 0), (-1, 0, 0)] if hide_ends else []
    if side in "ns":
        s = 1 if side == "n" else -1
        return bx(m, w, h, d, u, y, s * (f - b), hide=[(0, 0, -s)] + ends)
    s = 1 if side == "w" else -1
    return bx(m, d, h, w, s * (f - a), y, u, hide=[(-s, 0, 0)] + [(q[2], 0, q[0]) for q in ends])


SHELL = [8.0, 6.0]


def hoop(m, prof, at, axis="z", n=24):
    """A profile (radius, height) turned round an axis, open at both ends."""
    pt = {"z": lambda r, h, a: (at[0] + r * math.cos(a), at[1] + h, at[2] + r * math.sin(a)), "y": lambda r, h, a: (at[0] + r * math.cos(a), at[1] + r * math.sin(a), at[2] + h)}[axis]
    turn = 1 if axis == "z" else -1
    for (r0, h0), (r1, h1) in zip(prof, prof[1:]):
        for i in range(n):
            a, b = i * math.tau / n, (i + 1) * math.tau / n
            face(m, [pt(r0, h0, a), pt(r1, h1, a), pt(r1, h1, b), pt(r0, h0, b)][::turn])
    # profiles run outwards round the visible side: bottom to top on the outside of an upright hoop


def moulding(side, u, w, y, h, m, t=.05, d=.03):
    """Rectangular picture-frame moulding on a wall."""
    wallbox(side, m, w, t, d, u, y)
    wallbox(side, m, w, t, d, u, y + h - t)
    for s in (-1, 1):
        wallbox(side, m, t, h - 2 * t, d, u + s * (w - t) / 2, y + t)


def pres_shell():
    """Walnut wainscot with raised panels, plaster mouldings, wall lamps and the crown moulding."""
    SHELL[:] = [8.0, 6.0]
    runs = [("n", -8, 8), ("s", -8, -1.18), ("s", 1.18, 8), ("w", -6, 6), ("e", -6, 6)]
    for side, u0, u1 in runs:
        L, c = u1 - u0, (u0 + u1) / 2
        wallbox(side, "WalnutDk", L, .16, .07, c, 0, 0, True)
        wallbox(side, "Walnut", L, .84, .03, c, .16, 0, True)
        wallbox(side, "Walnut", L, .05, .08, c, 1.0, 0, True)
        wallbox(side, "Brass", L, .018, .055, c, .975, 0, True)
        n = round(L / 1.13)
        for i in range(n):
            u = u0 + (i + .5) * L / n
            w = L / n - .16
            wallbox(side, "WalnutDk", w, .64, .01, u, .25, .03)
            wallbox(side, "WalnutLt", w - .14, .5, .024, u, .32, .03)
    for side in "we":
        for u, w in ((-4.55, 1.9), (-1.6, 2.6), (1.6, 2.6), (4.55, 1.9)):
            moulding(side, u, w, 1.22, 1.5, "PlasterHi")
    for u in (-6.55, -3.0, 3.0, 6.55):
        moulding("s", u, 1.6 if abs(u) > 4 else 2.4, 1.22, 1.5, "PlasterHi")
    moulding("n", 0, 2.7, 1.16, 1.68, "PlasterHi")
    for side, us in (("w", (-3.25, 0, 3.25)), ("e", (-3.25, 0)), ("s", (-5.1, 5.1))):  # wall lamps
        for u in us:
            wallbox(side, "Brass", .1, .26, .03, u, 1.86)
            wallbox(side, "Brass", .05, .04, .12, u, 1.94)
            wallbox(side, "Lit", .13, .2, .13, u, 1.98, .05)
    for side, L in (("n", 16), ("s", 16), ("w", 12), ("e", 12)):  # crown
        for h, d, y, m in ((.12, .08, 2.84, "PlasterHi"), (.1, .18, 2.96, "Plaster"), (.02, .2, 3.055, "Brass"), (.13, .3, 3.075, "PlasterHi")):
            wallbox(side, m, L, h, d, 0, y, 0, True)


def pres_ceiling():
    """Coffered ceiling round a plaster rose; y = 0 is the ceiling, everything hangs under it."""
    top = [(0, 1, 0)]
    for z in (-3.9, -1.35, 1.87, 4.4):
        bx("PlasterHi", 15.4, .16, .26, 0, -.16, z, hide=top + [(1, 0, 0), (-1, 0, 0)])
        bx("Brass", 15.4, .012, .1, 0, -.172, z, hide=top + [(1, 0, 0), (-1, 0, 0)])
    for x in (-5.2, -1.9, 1.9, 5.2):
        bx("PlasterHi", .26, .15, 11.4, x, -.15, 0, hide=top + [(0, 0, 1), (0, 0, -1)])
    for x in (-6.55, -3.55, 0, 3.55, 6.55):
        for z in (-4.9, -2.62, .26, 3.13, 5.0):
            if x == 0 and z == .26:
                continue
            w, d = (1.5 if abs(x) != 0 else 2.4), (.8 if abs(z) > 4 else 1.4)
            bx("PlasterDk", w, .03, d, x, -.03, z, hide=top)
            if abs(z) != 5.0 and z != -4.9:
                lathe("Brass", [(0, -.05), (.16, -.05), (.16, 0)], g(x, -.03, z), "z", 10)
                lathe("Lit", [(0, -.012), (.11, -.012), (.11, 0)], g(x, -.08, z), "z", 8)
    lathe("PlasterDk", [(0, -.03), (1.35, -.03), (1.35, 0)], g(0, 0, .26), "z", 24)
    for r, h, m in ((1.3, .07, "PlasterHi"), (.95, .06, "Brass"), (.5, .09, "PlasterHi")):
        hoop(m, [(r - .09, -.02), (r - .09, -h), (r, -h), (r, -.02)], (0, 0, .26))
    for i in range(16):
        leaf2("PlasterHi", 0, -.045, .26, i * math.tau / 16, .52, .84, .09)


def leaf2(m, x, y, z, a, r0, r1, w, up=-1):
    """Flat diamond petal between two radii, seen from below (up = -1) or above."""
    c, s = math.cos(a), math.sin(a)
    P = [(x + c * r - s * q, y, z + s * r + c * q) for r, q in ((r0, 0), ((r0 + r1) / 2, w), (r1, 0), ((r0 + r1) / 2, -w))]
    face(m, P[::-1] if up < 0 else P)


def chandelier():
    """Two-tier brass chandelier; y = 0 is the ceiling."""
    pipe("Brass", [(0, 0, 0), (0, -.75, 0)], .02)
    lathe("Brass", [(0, -.06), (.05, -.05), (.12, 0)], g(0, 0, 0), "z", 10)
    lathe("Brass", [(0, -.24), (.05, -.2), (.09, -.12), (.05, -.05), (.03, 0)], g(0, -.66, 0), "z", 10)
    lathe("Brass", [(.07, -.04), (.09, 0), (.03, .05)], g(0, -.4, 0), "z", 10)
    for n, R, y in ((10, .62, -.6), (6, .34, -.34)):
        for i in range(n):
            a = i * math.tau / n + (.3 if n == 6 else 0)
            c, s = math.cos(a), math.sin(a)
            pipe("Brass", [(c * .05, y - .1, s * .05), (c * R * .55, y - .2, s * R * .55), (c * R, y - .04, s * R)], .014)
            lathe("Brass", [(.02, -.02), (.05, .0), (0, .005)], g(c * R, y - .03, s * R), "z", 6)
            bx("Paper", .026, .07, .026, c * R, y - .03, s * R)
            lathe("Lit", [(0, 0), (.028, .025), (0, .085)], g(c * R, y + .04, s * R), "z", 6)
            lathe("Crystal", [(0, -.09), (.018, -.03), (0, 0)], g(c * R, y - .05, s * R), "z", 4)
            lathe("Crystal", [(0, -.07), (.015, -.025), (0, 0)], g(c * R * .55, y - .21, s * R * .55), "z", 4)
    lathe("Crystal", [(0, -.12), (.035, -.05), (0, 0)], g(0, -.89, 0), "z", 6)


def column():
    """Fluted column, 3.16 m."""
    bx("Marble", .8, .14, .8, 0, 0, 0)
    bx("Brass", .74, .03, .74, 0, .14, 0)
    B.lathe("Marble", [(.36, 0), (.38, .04), (.36, .08), (.31, .1), (.33, .14), (.3, .17)], g(0, .17, 0), "z", 16)
    n = 16
    lo, hi = [], []
    for i in range(n * 2):
        a = i * math.pi / n
        r = .3 if i % 4 < 2 else .262
        lo.append((r * math.cos(a), .34, r * math.sin(a)))
        hi.append((r * .9 * math.cos(a), 2.72, r * .9 * math.sin(a)))
    k = len(lo)
    poly("Marble", [[lo[i], lo[(i + 1) % k], hi[(i + 1) % k], hi[i]] for i in range(k)])
    hoop("Brass", [(.28, 0), (.31, .02), (.28, .05)], (0, 2.7, 0), "z", 16)
    B.lathe("Marble", [(.27, 0), (.3, .12), (.37, .2)], g(0, 2.75, 0), "z", 16)
    for i in range(8):  # acanthus leaves
        a = i * math.tau / 8
        c, s = math.cos(a), math.sin(a)
        P = [(c * .29 - s * q, y, s * .29 + c * q) for q, y in ((-.08, 2.76), (.08, 2.76))] + [(c * .4 - s * .05, 2.94, s * .4 + c * .05), (c * .4 + s * .05, 2.94, s * .4 - c * .05)]
        face("Brass", P[::-1])
    for x in (-1, 1):
        for z in (-1, 1):
            lathe("Marble", [(0, -.05), (.07, -.05), (.07, .05), (0, .05)], g(x * .27, 2.96, z * .27), "x", 8)
    bx("Marble", .72, .08, .72, 0, 3.0, 0)
    bx("Brass", .78, .08, .78, 0, 3.08, 0)


def pres_window():
    """Tall window with a white frame, glazing bars, draped curtains and a pelmet; z = 0 is the wall face, x = 0 the middle."""
    y0, y1, w = 1.04, 2.84, 1.2
    back = [(0, 0, -1)]
    for s in (-1, 1):
        bx("PlasterHi", .12, y1 - y0, .1, s * (w + .06), y0, .03, hide=back)
        bx("PlasterHi", .05, y1 - y0, .08, s * .4, y0, -.06)
    bx("PlasterHi", .07, y1 - y0, .09, 0, y0, -.05)
    bx("PlasterHi", 2.4, .05, .08, 0, 2.3, -.05)
    bx("PlasterHi", 2.4, .05, .08, 0, 1.68, -.05)
    bx("PlasterHi", 2.8, .07, .24, 0, y0 - .07, .1, hide=back)
    bx("PlasterHi", 2.64, .1, .1, 0, y1, .03, hide=back)
    n = 12
    for s in (-1, 1):  # curtains: gathered at the tie-back, full at the top and the hem
        rows = []
        for y, wd in ((2.86, .62), (2.2, .52), (1.45, .26), (1.36, .24), (1.2, .3), (.14, .46)):
            rows.append([(s * (1.72 - wd * i / n), y, .16 + (.075 if i % 2 else 0) * (.6 + wd)) for i in range(n + 1)])
        for a, b in zip(rows[1:], rows):
            for i in range(n):
                q = [a[i], a[i + 1], b[i + 1], b[i]]
                face("Drape" if i % 2 else "DrapeDk", q if s < 0 else q[::-1])
        bx("Brass", .3, .07, .16, s * (1.72 - .125), 1.37, .18)
        lathe("Brass", [(.0, -.14), (.035, -.12), (.02, 0)], g(s * 1.5, 1.37, .27), "z", 6)
    # pelmet with swags
    bx("Walnut", 3.6, .1, .36, 0, 2.9, .19, hide=back)
    bx("Brass", 3.64, .025, .38, 0, 3.0, .2, hide=back)
    k = 5
    for i in range(k):
        x0, x1 = -1.74 + i * 3.48 / k, -1.74 + (i + 1) * 3.48 / k
        m = 6
        for j in range(m):
            u0, u1 = j / m, (j + 1) / m
            d = lambda u: 2.72 - .2 * math.sin(math.pi * u)  # noqa: E731
            f = lambda u: .3 + .07 * math.sin(math.pi * u)  # noqa: E731
            X = lambda u: x0 + (x1 - x0) * u  # noqa: E731,B023
            face("Drape", [(X(u0), d(u0), f(u0)), (X(u1), d(u1), f(u1)), (X(u1), 2.9, .33), (X(u0), 2.9, .33)])
            face("Brass", [(X(u0), d(u0) - .03, f(u0) + .004), (X(u1), d(u1) - .03, f(u1) + .004), (X(u1), d(u1), f(u1) + .004), (X(u0), d(u0), f(u0) + .004)])


def pres_door():
    """Double doors with raised panels in a carved surround; z = 0 is the wall face, 2.0 x 2.3 m."""
    back = [(0, 0, -1)]
    for s in (-1, 1):
        bx("Walnut", .985, 2.36, .06, s * .5, 0, .03, hide=back)
        for y, h in ((.14, .5), (.76, .78), (1.66, .48)):
            bx("WalnutDk", .74, h, .012, s * .5, y, .066, hide=back)
            bx("WalnutLt", .6, h - .14, .03, s * .5, y + .07, .075, hide=back)
        bx("Brass", .05, .3, .02, s * .08, .92, .07, hide=back)
        pipe("Brass", [(s * .08, 1.14, .08), (s * .08, 1.14, .14), (s * .2, 1.14, .14)], .016)
        bx("Walnut", .2, 2.36, .12, s * 1.1, 0, .06, hide=back)
        bx("WalnutLt", .1, 1.9, .02, s * 1.1, .28, .13, hide=back)
        bx("WalnutDk", .24, .18, .15, s * 1.1, 0, .075, hide=back)
        bx("Brass", .22, .03, .14, s * 1.1, 2.3, .07, hide=back)
    bx("Brass", .02, 2.34, .02, 0, 0, .07, hide=back)
    bx("Walnut", 2.5, .2, .14, 0, 2.36, .07, hide=back)
    bx("Brass", 2.56, .03, .18, 0, 2.56, .09, hide=back)
    poly("Walnut", [[(-1.28, 2.59, .16), (1.28, 2.59, .16), (0, 2.8, .16)], [(-1.28, 2.59, 0), (-1.28, 2.59, .16), (0, 2.8, .16), (0, 2.8, 0)], [(1.28, 2.59, .16), (1.28, 2.59, 0), (0, 2.8, 0), (0, 2.8, .16)], [(1.28, 2.59, 0), (-1.28, 2.59, 0), (0, 2.8, 0)], [(-1.28, 2.59, 0), (1.28, 2.59, 0), (1.28, 2.59, .16), (-1.28, 2.59, .16)]])


def parquet():
    """Oak parquet: one-metre squares that change direction, with a walnut border."""
    rnd = random.Random(9)
    face("WalnutDk", [(-8, .004, 6), (8, .004, 6), (8, .004, -6), (-8, .004, -6)])
    for i in range(15):
        for j in range(11):
            x0, z0 = -7.5 + i, -5.5 + j
            for k in range(3):
                a, b, e = k / 3 + .006, (k + 1) / 3 - .006, .008
                r = (x0 + a, x0 + b, z0 + e, z0 + 1 - e) if (i + j) % 2 else (x0 + e, x0 + 1 - e, z0 + a, z0 + b)
                face(rnd.choice(("Fl1", "Fl2", "Fl3")), [(r[0], .01, r[3]), (r[1], .01, r[3]), (r[1], .01, r[2]), (r[0], .01, r[2])])
    for s in (-1, 1):
        face("Walnut", [(-7.8, .01, s * 5.68 + .1), (7.8, .01, s * 5.68 + .1), (7.8, .01, s * 5.68 - .1), (-7.8, .01, s * 5.68 - .1)])
        face("Walnut", [(s * 7.68 - .1, .01, 5.5), (s * 7.68 + .1, .01, 5.5), (s * 7.68 + .1, .01, -5.5), (s * 7.68 - .1, .01, -5.5)])


def carpet():
    """State carpet, 3.4 x 8.9 m, with gold borders and corner leaves."""
    w, d = 3.4, 8.9
    for i, (m, k) in enumerate((("CarpetDk", 0), ("Gold", .1), ("Carpet", .14), ("Gold", .34), ("CarpetIn", .37))):
        y = .016 + i * .0035
        face(m, [(-w / 2 + k, y, d / 2 - k), (w / 2 - k, y, d / 2 - k), (w / 2 - k, y, -d / 2 + k), (-w / 2 + k, y, -d / 2 + k)])
    for s in (-1, 1):  # a chain of diamonds in the border
        for i in range(24):
            z = -d / 2 + .24 + (i + .5) * (d - .48) / 24
            leaf2("Gold", s * (w / 2 - .24), .031, z, 0, -.05, .05, .11, 1)
        for i in range(8):
            leaf2("Gold", -w / 2 + .34 + (i + .5) * (w - .68) / 8, .031, s * (d / 2 - .24), 0, -.11, .11, .05, 1)
    for x in (-1, 1):
        for z in (-1, 1):
            for a in (.35, .785, 1.22):
                leaf2("Gold", x * (w / 2 - .5), .034, z * (d / 2 - .5), math.atan2(-z * math.sin(a), -x * math.cos(a)), .05, .55 if a == .785 else .4, .06, 1)


def medal(wall=False):
    """Round medallion, radius 1: a gold compass star on navy with a laurel ring. Flat on the floor, or facing +z on a wall."""
    P = (lambda x, z, h: (x, -z, h)) if wall else (lambda x, z, h: (x, h, z))

    def disc(m, r, h, n=36, r0=0):
        for i in range(n):
            a, b = i * math.tau / n, (i + 1) * math.tau / n
            q = [P(r * math.cos(b), r * math.sin(b), h), P(r * math.cos(a), r * math.sin(a), h)]
            q += [P(r0 * math.cos(a), r0 * math.sin(a), h), P(r0 * math.cos(b), r0 * math.sin(b), h)] if r0 else [P(0, 0, h)]
            face(m, q)
    disc("Gold", 1, 0, r0=.9)
    disc("NavyDk", .9, .001, r0=.68)
    disc("Gold", .68, .002, r0=.645)
    disc("NavySeal", .645, .001)
    for i in range(20):  # laurel leaves, two rows
        a = i * math.tau / 20
        for dr, tw in ((.835, .5), (.745, -.5)):
            c, s = math.cos(a), math.sin(a)
            u = a + math.pi / 2 + tw
            cu, su = math.cos(u), math.sin(u)
            q = [P(c * dr + cu * k - su * v, s * dr + su * k + cu * v, .003) for k, v in ((-.075, 0), (0, .028), (.075, 0), (0, -.028))]
            face("Gold", q)
    for k in range(16):  # star: every point has a light and a dark half
        i = k // 2
        a = i * math.tau / 8 - math.pi / 2
        r = .56 if i % 2 == 0 else .33
        side = 1 if k % 2 else -1
        b = a + side * math.pi / 8
        tip, inn = P(r * math.cos(a), r * math.sin(a), .006), P(.17 * math.cos(b), .17 * math.sin(b), .006)
        q = [P(0, 0, .006), tip, inn]
        face(("Gold" if side > 0 else "GoldDk") if i % 2 == 0 else ("Paper" if side > 0 else "PlasterDk"), q if side < 0 else q[::-1])
    disc("Gold", .075, .009, 12)
    if wall:  # a carved rim
        hoop("Gold", [(1.06, 0), (1.05, .03), (1.0, .045), (.97, 0)], (0, 0, 0), "y", 36)


def pres_desk():
    """The president's desk, 2.86 x 1.36 m; you sit at -z, visitors stand at +z."""
    bx("Walnut", 2.8, .06, 1.3, 0, .74, 0)
    bx("Brass", 2.82, .012, 1.32, 0, .728, 0)
    bx("Walnut", 2.86, .03, 1.36, 0, .8, 0)
    bx("BookG", 1.5, .004, .8, 0, .83, -.1)
    bx("Brass", 1.54, .002, .84, 0, .83, -.1)
    for s in (-1, 1):
        bx("Walnut", .66, .64, 1.2, s * 1.03, .09, 0)
        bx("WalnutDk", .72, .09, 1.26, s * 1.03, 0, 0)
        for y, h in ((.14, .22), (.4, .28)):  # visitors' side
            bx("WalnutDk", .52, h, .012, s * 1.03, y, .606, hide=[(0, 0, -1)])
            bx("WalnutLt", .42, h - .09, .024, s * 1.03, y + .045, .612, hide=[(0, 0, -1)])
        for i in range(3):  # drawers
            bx("WalnutLt", .54, .17, .02, s * 1.03, .13 + i * .2, -.61, hide=[(0, 0, 1)])
            bx("Brass", .14, .02, .03, s * 1.03, .21 + i * .2, -.63)
        for z in (-.33, .33):  # ends
            bx("WalnutDk", .012, .5, .52, s * 1.366, .16, z, hide=[(-s, 0, 0)])
            bx("WalnutLt", .022, .38, .4, s * 1.37, .22, z, hide=[(-s, 0, 0)])
        for z in (-.6, .6):
            bx("Walnut", .08, .64, .08, s * 1.34, .09, z)
            bx("Walnut", .08, .64, .08, s * .72, .09, z)
    bx("WalnutDk", 1.4, .5, .04, 0, .22, .5)
    for i in range(3):
        bx("WalnutLt", .38, .36, .024, (i - 1) * .45, .29, .53, hide=[(0, 0, -1)])
    leafy = [(-.3, .47), (-.15, .47), (0, .47), (.15, .47), (.3, .47)]
    for x, y in leafy:
        lathe("Brass", [(0, 0), (.022, 0), (0, .014)], g(x, y + .2, .515), "y", 6)
    # laptop, papers, lamp, phone, globe, pens
    bx("SteelDk", .36, .016, .25, -.18, .836, -.2, 0, .08)
    bx("SteelDk", .36, .24, .012, -.17, .85, -.055, 0, .08, .25)
    bx("Screen", .33, .2, .004, -.169, .87, -.07, 0, .08, .25)
    bx("Paper", .22, .012, .3, .3, .836, -.26, 0, -.12)
    bx("Paper", .22, .006, .3, .33, .848, -.24, 0, .1)
    bx("Leather", .3, .02, .4, .82, .83, -.18, 0, .1)
    bx("Paper", .22, .008, .3, .82, .85, -.18, 0, .1)
    bx("Red", .2, .06, .22, 1.18, .83, -.2, 0, -.2)
    bx("Red", .24, .045, .06, 1.18, .905, -.26, 0, -.2)
    cyl("Brass", .1, .02, -1.12, .83, .1, 10)
    pipe("Brass", [(-1.12, .85, .1), (-1.12, 1.24, .1)], .014)
    B.lathe("StoreGreen", [(.05, .1), (.15, 0), (.14, 0), (.04, .09)], g(-1.12, 1.16, .1), "z", 14)
    lathe("Lit", [(0, -.05), (.035, -.02), (0, .03)], g(-1.12, 1.2, .1), "z", 6)
    cyl("Walnut", .09, .03, .86, .83, .28, 10)
    pipe("Brass", [(.86, .86, .28), (.86, .92, .28)], .014)
    B.lathe("Navy", [(0, -.14), (.07, -.121), (.121, -.07), (.14, 0), (.121, .07), (.07, .121), (0, .14)], g(.86, 1.07, .28), "z", 14)
    for a, e in ((.3, .4), (1.5, -.2), (2.6, .5), (4.0, -.3), (5.2, .3), (.9, 1.0)):  # land
        v = B.Vector(g(math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e)))
        B.lathe("LeafLt", [(.055, 0), (.04, .012), (0, .016)], tuple(B.Vector(g(.86, 1.07, .28)) + v * .131), "z", 6, tuple(v.to_track_quat("Z", "Y").to_euler()))
    pipe("Brass", [(.86 + .16 * math.cos(q * math.pi / 6 - math.pi / 2), 1.07 + .16 * math.sin(q * math.pi / 6 - math.pi / 2), .28) for q in range(7)], .009)
    bx("Walnut", .26, .03, .1, .25, .83, .22)
    for s in (-1, 1):
        pipe("Brass", [(.25 + s * .07, .86, .22), (.25 + s * .1, 1.0, .18)], .008)
    bx("Brass", .66, .04, .1, 0, .83, .52)


def pres_chair():
    """High-backed leather chair with button tufting, facing +z."""
    for i in range(5):
        a = i * math.tau / 5 + .3
        pipe("Walnut", [(0, .13, 0), (.34 * math.cos(a), .06, .34 * math.sin(a))], .03)
        bx("Black", .06, .05, .06, .34 * math.cos(a), 0, .34 * math.sin(a))
    cyl("Brass", .04, .3, 0, .13, 0, 6)
    bx("Oxblood", .68, .16, .64, 0, .42, .02, .07)
    bx("OxbloodLt", .54, .03, .5, 0, .565, .04)
    bx("Oxblood", .7, .98, .16, 0, .5, -.3, .08, 0, -.12)
    for s in (-1, 1):
        bx("Oxblood", .12, .5, .22, s * .33, .92, -.26, .06, 0, -.12)
        bx("Oxblood", .12, .1, .5, s * .37, .72, .0, .06)
        bx("Walnut", .07, .28, .09, s * .37, .46, .16)
    for r in range(4):
        for c in range(3 if r % 2 else 2):
            x, y = (c - (1 if r % 2 else .5)) * .19, .78 + r * .16
            z = -.3 + .083 - (y - 1.0) * .12 + .0
            bx("OxbloodDk", .03, .03, .02, x, y, z)
    bx("Brass", .72, .02, .17, 0, 1.47, -.37)


def flagstand():
    """Brass flag pole on a turned base with a cord and tassels."""
    lathe("Walnut", [(.38, 0), (.38, .05), (.3, .09), (.12, .12), (.08, .2), (0, .22)], g(0, 0, 0), "z", 14)
    hoop("Brass", [(.39, .035), (.39, .055), (.36, .062)], (0, 0, 0), "z", 14)
    pipe("Brass", [(0, .15, 0), (0, 2.72, 0)], .032)
    lathe("Brass", [(.03, 0), (.06, .02), (.03, .05), (.055, .1), (0, .26)], g(0, 2.7, 0), "z", 6)
    for s in (-1, 1):
        pipe("Gold", [(0, 2.68, .03), (s * .06, 2.4, .05), (s * .05, 2.02, .05)], .011)
        lathe("Gold", [(0, -.16), (.03, -.15), (.015, 0)], g(s * .05, 2.02, .05), "z", 6)


def pres_cabinet():
    """Credenza for the government tools, 3.5 x 0.64 m, back at z = 0: twelve felt trays on the top."""
    back = [(0, 0, -1)]
    bx("Walnut", 3.4, .74, .56, 0, .08, .29, hide=back)
    bx("WalnutDk", 3.3, .08, .5, 0, 0, .27, hide=back)
    bx("Walnut", 3.56, .05, .66, 0, .82, .33, hide=back)
    bx("Brass", 3.58, .014, .67, 0, .806, .335, hide=back)
    for i in range(6):
        x = (i - 2.5) * .56
        bx("WalnutDk", .5, .6, .012, x, .14, .576, hide=back)
        bx("WalnutLt", .4, .48, .024, x, .2, .582, hide=back)
        bx("Brass", .02, .14, .03, x + (.17 if i % 2 == 0 else -.17), .4, .6)
    for i in range(7):
        bx("Walnut", .05, .72, .05, (i - 3) * .56, .09, .58)
    for i in range(12):
        x = (i - 5.5) * .287
        bx("Brass", .25, .018, .34, x, .87, .34)
        bx("NavyDk", .22, .006, .31, x, .888, .34)


def pres_shop():
    """Glazed display cabinet of the office shop, 1.9 x 2.2 m, back at z = 0."""
    back = [(0, 0, -1)]
    bx("Walnut", 1.84, .72, .56, 0, .08, .28, hide=back)
    bx("WalnutDk", 1.9, .1, .6, 0, 0, .3, hide=back)
    bx("Brass", 1.88, .02, .59, 0, .8, .295, hide=back)
    for i in range(3):
        x = (i - 1) * .59
        bx("WalnutDk", .52, .56, .012, x, .16, .566, hide=back)
        bx("WalnutLt", .4, .44, .024, x, .22, .572, hide=back)
        bx("Brass", .1, .02, .03, x, .68, .59)
    bx("BookG", 1.76, 1.3, .02, 0, .82, .01, hide=back)
    for x in (-.89, 0, .89):
        bx("Walnut", .06, 1.3, .06, x, .82, .5)
    for s in (-1, 1):
        bx("Walnut", .04, 1.3, .46, s * .9, .82, .24)
    for y in (1.24, 1.68):
        bx("Walnut", 1.76, .03, .42, 0, y, .22)
    bx("Walnut", 1.92, .1, .6, 0, 2.1, .3, hide=back)
    bx("Brass", 1.96, .03, .62, 0, 2.2, .31, hide=back)
    for x in (-.45, .45):
        bx("Lit", .7, .02, .06, x, 2.085, .3)
    # what is for sale: vases, a bust, books, a clock, a small tree, a globe
    lathe("Pot", [(.05, 0), (.1, .12), (.05, .24), (.07, .3)], g(-.66, .82, .25), "z", 10)
    lathe("Navy", [(.05, 0), (.1, .12), (.04, .26), (.06, .3)], g(-.3, .82, .25), "z", 10)
    cyl("Walnut", .07, .04, .3, .82, .25, 8)
    B.lathe("Art2", [(0, -.11), (.08, -.08), (.11, 0), (.08, .08), (0, .11)], g(.3, .99, .25), "z", 10)
    bx("Walnut", .2, .28, .12, .66, .82, .25)
    lathe("Paper", [(0, 0), (.07, 0), (.07, .01), (0, .01)], g(.66, 1.0, .315), "y", 10)
    bx("Marble", .16, .07, .14, -.6, 1.27, .25)
    lathe("Marble", [(.09, 0), (.1, .08), (.04, .13), (.06, .2), (0, .3)], g(-.6, 1.34, .25), "z", 8)
    for i in range(6):
        bx(("BookR", "BookB", "BookG", "BookY")[i % 4], .05, .26 + .03 * (i % 3), .2, -.34 + i * .055, 1.27, .22)
    lathe("PotDk", [(.05, 0), (.07, .1), (0, .1)], g(.3, 1.27, .25), "z", 8)
    for q in range(7):
        leaf(.3, 1.36, .25, q * .9, .13, .14, .04, "LeafLt")
    lathe("Gold", [(.07, 0), (.03, .05), (.02, .12), (.08, .2), (.1, .3), (.08, .3), (0, .2)], g(.66, 1.27, .25), "z", 10)
    bx("Gold", .36, .28, .03, -.45, 1.71, .2, 0, 0, -.1)
    bx("Art3", .29, .21, .01, -.45, 1.745, .215, 0, 0, -.1)
    for i in range(3):
        cyl("Crystal", .035, .1, .3 + i * .1, 1.71, .28, 6)
    lathe("Art1", [(.06, 0), (.07, .16), (.025, .2), (.025, .3)], g(.68, 1.71, .24), "z", 8)


# ------------------------------------------------------------------------------------------------ the bunker (26 x 18 m, 4 m high)
def bunker_shell():
    """Steel deck, ribbed wall panels, pipes and the side walls' lights."""
    SHELL[:] = [13.0, 9.0]
    face("BnkDk", [(-13, .003, 9), (13, .003, 9), (13, .003, -9), (-13, .003, -9)])
    rnd = random.Random(5)
    for i in range(13):
        for j in range(9):
            x, z, e = -13 + i * 2, -9 + j * 2, .025
            face(rnd.choice(("Deck", "Deck", "DeckLt")), [(x + e, .008, z + 2 - e), (x + 2 - e, .008, z + 2 - e), (x + 2 - e, .008, z + e), (x + e, .008, z + e)])
            if (i * 7 + j * 3) % 11 == 0:  # grating
                for k in range(5):
                    face("BnkDk", [(x + .3, .011, z + .5 + k * .24), (x + 1.7, .011, z + .5 + k * .24), (x + 1.7, .011, z + .4 + k * .24), (x + .3, .011, z + .4 + k * .24)])
    runs = [("n", -13, -6.2), ("n", 6.2, 13), ("s", -13, -1.75), ("s", 1.75, 13), ("w", -9, 9), ("e", -9, 9)]
    for side, u0, u1 in runs:
        L, c = u1 - u0, (u0 + u1) / 2
        wallbox(side, "BnkDk", L, .22, .1, c, 0, 0, True)
        wallbox(side, "Hazard", L, .05, .012, c, 1.1, .05, True)
        wallbox(side, "BnkDk", L, .16, .14, c, 3.84, 0, True)
        n = max(1, round(L / 2))
        for i in range(n):
            u, w = u0 + (i + .5) * L / n, L / n
            wallbox(side, "BnkLow", w - .05, .82, .05, u, .24)
            wallbox(side, "BnkWall", w - .05, 1.5, .04, u, 1.2)
            wallbox(side, "BnkWallLt", w - .3, 1.18, .02, u, 1.36, .04)
            wallbox(side, "BnkLow", w - .05, .95, .03, u, 2.76)
            for sx in (-1, 1):
                wallbox(side, "SteelDk", .04, .04, .02, u + sx * (w / 2 - .1), 1.28, .04)
                wallbox(side, "SteelDk", .04, .04, .02, u + sx * (w / 2 - .1), 2.58, .04)
            if i % 2 == 0:  # vent
                for k in range(4):
                    wallbox(side, "BnkDk", .7, .04, .012, u, 2.9 + k * .1, .03)
    ribs = [("n", x) for x in (-12.6, -9.4, -6.35, 6.35, 9.4, 12.6)] + [("s", x) for x in (-12.6, -9.15, -3.2, 3.2, 9.15, 12.6)] + [(q, z) for q in "we" for z in (-7.3, -4.3, -1.3, 2.2, 7.6)]
    for side, u in ribs:
        wallbox(side, "BnkRib", .3, 4, .1, u, 0)
        wallbox(side, "BnkRib", .12, 4, .16, u, 0, .1)
        wallbox(side, "BnkRib", .3, 4, .05, u, 0, .22)
        wallbox(side, "SteelDk", .5, .3, .34, u, 0)
    for side, L, us in (("w", 18, 0), ("e", 18, 0)):  # pipes and a cable tray above the desks
        wallbox(side, "Copper", L, .1, .1, us, 3.32, .3, True)
        wallbox(side, "BnkWallLt", L, .14, .14, us, 3.52, .28, True)
        wallbox(side, "SteelDk", L, .05, .3, us, 3.14, .1, True)
    for side in "we":
        for u in (-5.8, -2.8, .2):
            wallbox(side, "Lit", 1.2, .05, .06, u, 2.72, .06)


def bunker_ceiling():
    """Beams, ducts and long lamps; y = 0 is the ceiling."""
    top, e1, e2 = [(0, 1, 0)], [(1, 0, 0), (-1, 0, 0)], [(0, 0, 1), (0, 0, -1)]
    for z in (-7.3, -2.5, 2.5, 7.6):
        bx("BnkRib", 26, .26, .16, 0, -.26, z, hide=top + e1)
        bx("BnkRib", 26, .05, .36, 0, -.3, z, hide=e1)
    for x in (-4, 4):
        bx("BnkRib", .14, .18, 18, x, -.18, 0, hide=top + e2)
    for x in (-11, 11):  # air ducts
        bx("BnkWallLt", .7, .42, 17.6, x, -.5, 0)
        for i in range(8):
            bx("BnkLow", .76, .48, .08, x, -.53, -7.7 + i * 2.2, hide=top)
        for z in (-5, 0, 5):
            bx("BnkDk", .4, .02, .6, x, -.52, z, hide=top)
    for k, m in enumerate(("Copper", "SteelDk", "Red")):
        pipe(m, [(-13, -.14, 8.2 + k * .2), (13, -.14, 8.2 + k * .2)], .05)
    for x in (-8, 0, 8):
        for z in (-5, 0, 5):
            bx("SteelDk", 3.1, .1, .46, x, -.22, z)
            bx("Lit", 2.9, .07, .3, x, -.29, z, hide=top)
            for s in (-1, 1):
                bx("SteelDk", .03, .14, .03, x + s * 1.2, -.13, z, hide=top)
                bx("SteelDk", 3.1, .04, .03, x, -.26, z + s * .22)


def war_table():
    """War table, 9.0 x 3.2 m: a lit map in the top, a control panel at every seat and the hologram projector."""
    def slab(m, w, d, c, y0, y1):
        P = [(-w + c, -d), (w - c, -d), (w, -d + c), (w, d - c), (w - c, d), (-w + c, d), (-w, d - c), (-w, -d + c)]
        k = len(P)
        poly(m, [[(x, y1, z) for x, z in P], [(x, y0, z) for x, z in P]] + [[(P[i][0], y0, P[i][1]), (P[(i + 1) % k][0], y0, P[(i + 1) % k][1]), (P[(i + 1) % k][0], y1, P[(i + 1) % k][1]), (P[i][0], y1, P[i][1])] for i in range(k)])
    slab("BnkDk", 3.9, 1.0, .4, 0, .12)
    slab("BnkRib", 3.7, .85, .4, .12, .7)
    slab("SteelDk", 4.5, 1.6, .5, .7, .86)
    slab("Hazard", 4.505, 1.605, .5, .76, .775)
    slab("BnkLow", 4.42, 1.52, .47, .86, .885)
    slab("MapSea", 3.55, .72, .2, .885, .9)
    for x in (-3, -2, 2, 3):  # map: grid, land and markers
        face("MapGrid", [(x - .008, .902, .7), (x + .008, .902, .7), (x + .008, .902, -.7), (x - .008, .902, -.7)])
    for z in (-.35, 0, .35):
        face("MapGrid", [(-3.5, .902, z + .008), (3.5, .902, z + .008), (3.5, .902, z - .008), (-3.5, .902, z - .008)])
    land(-3.3, 3.3, .6, .904, 5, True)
    for s in (-1, 1):
        for x in (-3.6, -1.8, 0, 1.8, 3.6):
            bx("BnkDk", .7, .03, .42, x, .885, s * 1.2)
            bx("Screen", .34, .012, .24, x - .14, .915, s * 1.2, hide=[(0, -1, 0)])
            for k in range(3):
                bx(("Hazard", "Red", "LedG")[k], .05, .02, .05, x + .13 + k * .07, .915, s * 1.24)
            bx("BnkWallLt", .2, .012, .1, x + .2, .915, s * 1.12)
    lathe("SteelDk", [(.5, 0), (.5, .06), (.34, .12), (.3, .12), (.26, .06), (0, .06)], g(0, .885, 0), "z", 16)
    B.lathe("Screen", [(.29, .1), (.24, .085)], g(0, .885, 0), "z", 16)


def hologram():
    """The globe over the war table, radius 0.42 m round its middle: sea, land and three orbits."""
    from global_land_mask import globe
    P = lambda la, lo, r: (r * math.cos(math.radians(la)) * math.sin(math.radians(lo)), r * math.sin(math.radians(la)), r * math.cos(math.radians(la)) * math.cos(math.radians(lo)))  # noqa: E731
    B.lathe("HoloSea", [(.4 * math.cos(math.radians(a)) if abs(a) < 90 else 0, .4 * math.sin(math.radians(a))) for a in range(-90, 91, 15)], (0, 0, 0), "z", 20)
    d = 8
    for la in range(-84, 84, d):
        st = d if abs(la + d / 2) < 60 else 2 * d
        for lo in range(-180, 180, st):
            if globe.is_land(la + d / 2, lo + st / 2):
                q = [(la + .7, lo + .7), (la + .7, lo + st - .7), (la + d - .7, lo + st - .7), (la + d - .7, lo + .7)]
                face("HoloLand", [P(a, b, .412) for a, b in q])
    for k in range(3):  # orbits with a satellite each
        tilt, n, r = .5 + k * 1.05, 24, .5 + k * .035
        pts = [(r * math.cos(i * math.tau / n), r * math.sin(i * math.tau / n) * math.sin(tilt), r * math.sin(i * math.tau / n) * math.cos(tilt)) for i in range(n + 1)]
        pipe("HoloLand", pts, .005)
        bx("Hazard", .035, .035, .035, pts[4 + k * 5][0], pts[4 + k * 5][1] - .017, pts[4 + k * 5][2])


def land(x0, x1, d, y, step, flat):
    """World map as bars of land, sampled every `step` degrees. flat = lying down (north at -z), else standing (facing +z)."""
    from global_land_mask import globe
    w = (x1 - x0) / 360
    k = d * 2 / 150  # 75 N .. 60 S
    lat = 80
    while lat > -58:
        run = None
        lon = -180.0
        while lon <= 180:
            on = lon < 180 and bool(globe.is_land(lat - step / 2, min(179.9, lon + step / 2)))
            if on and run is None:
                run = lon
            if not on and run is not None:
                a, b = x0 + (run + 180) * w, x0 + (lon + 180) * w
                v0, v1 = -d + (82 - lat) * k + .1 * step * k, -d + (82 - lat + step) * k - .1 * step * k
                m = "MapLand"
                if flat:
                    face(m, [(a, y, v1), (b, y, v1), (b, y, v0), (a, y, v0)])
                else:
                    face(m, [(a, 2.2 - v1, y), (b, 2.2 - v1, y), (b, 2.2 - v0, y), (a, 2.2 - v0, y)])
                run = None
            lon += step
        lat -= step


def mission_board():
    """Wall screen with the world map, 12.2 x 3.2 m from y = 0.6; z = 0 is the wall face."""
    back = [(0, 0, -1)]
    bx("BnkDk", 12.2, 3.2, .2, 0, .6, .1, hide=back)
    for y in (.6, 3.68):
        bx("SteelDk", 12.36, .14, .32, 0, y, .16, hide=back)
    for x in (-6.1, 6.1):
        bx("SteelDk", .16, 3.2, .32, x, .6, .16, hide=back)
    z = .206
    def q(m, x0, y0, x1, y1, dz=0.0):
        face(m, [(x0, y0, z + dz), (x1, y0, z + dz), (x1, y1, z + dz), (x0, y1, z + dz)])
    q("MapSea", -4.05, .82, 4.05, 3.6)
    for i in range(9):
        q("MapGrid", -4 + i - .006, .82, -4 + i + .006, 3.6, .002)
    for i in range(5):
        q("MapGrid", -4.05, 1.1 + i * .5, 4.05, 1.112 + i * .5, .002)
    land(-3.95, 3.95, 1.32, z + .004, 4, False)
    for x, y, m in ((-2.2, 2.62, "Hazard"), (.3, 2.75, "LedG"), (1.1, 2.4, "Red"), (2.9, 2.5, "Hazard"), (3.3, 1.45, "LedG"), (-1.0, 1.7, "LedG"), (.8, 1.6, "Red")):  # markers
        for a, b, w in ((.13, .105, m), (.045, 0, m)):
            n = 10
            for i in range(n):
                t0, t1 = i * math.tau / n, (i + 1) * math.tau / n
                P = [(x + a * math.cos(t0), y + a * math.sin(t0), z + .008), (x + a * math.cos(t1), y + a * math.sin(t1), z + .008)]
                P += [(x + b * math.cos(t1), y + b * math.sin(t1), z + .008), (x + b * math.cos(t0), y + b * math.sin(t0), z + .008)] if b else [(x, y, z + .008)]
                face(w, P)
    rnd = random.Random(2)
    for s in (-1, 1):  # side panels: charts and status bars
        c = s * 5.05
        for j, y in enumerate((2.72, 1.77, .82)):
            q("MapSea", c - .9, y, c + .9, y + .87)
            q("MapGrid", c - .82, y + .74, c - .2, y + .8, .002)
            if (j + (s > 0)) % 3 == 0:
                for i in range(12):
                    q("MapLand", c - .8 + i * .135, y + .08, c - .7 + i * .135, y + .16 + rnd.random() * .48, .002)
            elif (j + (s > 0)) % 3 == 1:
                p = y + .3
                for i in range(12):
                    n = min(y + .62, max(y + .12, p + (rnd.random() - .45) * .22))
                    x0 = c - .8 + i * .133
                    face("LedG", [(x0, p, z + .003), (x0 + .133, n, z + .003), (x0 + .133, n + .025, z + .003), (x0, p + .025, z + .003)])
                    p = n
            else:
                for i in range(4):
                    q("MapGrid", c - .8, y + .1 + i * .15, c + .8, y + .18 + i * .15, .002)
                    q(("LedG", "Hazard", "MapLand", "Red")[i], c - .8, y + .1 + i * .15, c - .8 + 1.6 * (.3 + rnd.random() * .6), y + .18 + i * .15, .004)


def bunker_chair():
    """Swivel seat of the war table, facing +z."""
    cyl("BnkDk", .28, .05, 0, 0, 0, 10)
    cyl("Steel", .04, .38, 0, .05, 0, 6)
    bx("Seat", .54, .1, .52, 0, .43, 0, .06)
    bx("SeatLt", .4, .02, .4, 0, .53, .01)
    bx("Seat", .52, .66, .1, 0, .54, -.26, .06, 0, -.12)
    bx("SeatLt", .38, .46, .03, 0, .62, -.21, 0, 0, -.12)
    bx("Hazard", .38, .02, .034, 0, 1.12, -.262, 0, 0, -.12)
    for s in (-1, 1):
        bx("SteelDk", .04, .2, .04, s * .29, .48, -.05)
        bx("Seat", .07, .04, .34, s * .29, .68, .02)


def workstation():
    """Operator's console, 1.5 m wide, the wall behind it at z = 0; the operator sits at +z looking at the wall."""
    back = [(0, 0, -1)]
    bx("BnkLow", 1.42, .7, .7, 0, .05, .4, hide=back)
    bx("BnkDk", 1.3, .06, .6, 0, 0, .36, hide=back)
    bx("SteelDk", 1.5, .05, .95, 0, .75, .5, hide=back)
    bx("Hazard", 1.5, .012, .01, 0, .77, .98)
    bx("BnkDk", 1.4, .22, .16, 0, .8, .12, 0, 0, .3)
    for i in range(14):
        bx(("LedG", "MapLand", "Hazard", "Red")[(i * 5) % 4 if i % 3 == 0 else 1], .045, .03, .015, -.6 + i * .092, .92, .205, 0, 0, .3)
    for s in (-1, 1):  # two screens
        r = s * .22
        c = -math.sin(r)
        bx("BnkDk", .68, .46, .05, s * .36, 1.08, .24, 0, -r)
        x0, z0 = s * .36 + c * .027, .24 + math.cos(r) * .027
        bx("Screen", .62, .4, .006, x0, 1.11, z0, 0, -r)
        for k in range(4):
            bx(("Paper", "LedG", "Paper", "Hazard")[k] if s > 0 else ("LedG", "Paper", "Hazard", "Paper")[k], .1 + .09 * ((k * 3 + (s > 0)) % 4), .03, .004, x0 + c * .005, 1.17 + k * .08, z0 + .006, 0, -r)
        bx("SteelDk", .06, .3, .06, s * .36, .8, .2)
    bx("Black", .5, .025, .17, 0, .8, .74)
    bx("BnkWallLt", .46, .008, .13, 0, .825, .74)
    bx("Black", .07, .03, .1, .4, .8, .74)
    cyl("Pot", .04, .1, -.55, .8, .66, 8)
    bx("Paper", .2, .008, .28, .6, .8, .62, 0, .2)
    for s in (-1, 1):
        bx("BnkRib", .06, .78, .8, s * .72, 0, .42)


def operator():
    """Seated operator with a headset, facing +z, hands on the keys; brings the chair."""
    cyl("BnkDk", .24, .05, 0, 0, 0, 8)
    cyl("Steel", .035, .36, 0, .05, 0, 6)
    bx("Seat", .48, .09, .46, 0, .41, 0, .06)
    bx("Seat", .46, .5, .08, 0, .56, -.25, .06, 0, -.1)
    torso("OpsShirt", .48, 1.04, .38, .22, -.04)
    bx("Black", .4, .05, .24, 0, .5, -.04)
    for s in (-1, 1):
        arm("OpsShirt", s, [(.2, .96, -.04), (.25, .76, .04), (.15, .8, .32)])
        pipe("OpsPants", [(s * .1, .52, 0), (s * .11, .52, .36), (s * .11, .14, .36)], .08)
        bx("Shoe", .1, .07, .24, s * .11, .06, .4)
        bx("Gold", .06, .012, .09, s * .15, 1.035, -.04)
    cyl("Skin", .05, .08, 0, 1.02, -.04, 8)
    head(1.08, None, -.04)
    pipe("Black", [(.145 * math.cos(q * math.pi / 6), 1.25 + .165 * math.sin(q * math.pi / 6), -.04) for q in range(7)], .014)
    for s in (-1, 1):
        bx("Black", .04, .09, .08, s * .14, 1.17, -.04)
    pipe("Black", [(.15, 1.18, 0), (.12, 1.12, .1), (.05, 1.12, .125)], .009)


def server_rack():
    """Server cabinet, 1.1 x 1.2 m and 2.2 m high, the door at +z (z = 0 is the back)."""
    back = [(0, 0, -1)]
    bx("BnkDk", 1.1, 2.2, 1.16, 0, 0, .58, hide=back)
    bx("SteelDk", 1.14, .07, 1.2, 0, 2.18, .6, hide=back)
    bx("SteelDk", 1.14, .1, 1.2, 0, 0, .6, hide=back)
    for s in (-1, 1):
        bx("BnkRib", .07, 2.08, .05, s * .52, .1, 1.18)
    rnd = random.Random(8)
    for i in range(11):
        y = .16 + i * .182
        bx("BnkLow" if i % 4 else "BnkWallLt", .94, .15, .03, 0, y, 1.17, hide=back)
        for k in range(3):
            face("BnkDk", [(-.42 + k * .17, y + .03, 1.187), (-.3 + k * .17, y + .03, 1.187), (-.3 + k * .17, y + .12, 1.187), (-.42 + k * .17, y + .12, 1.187)])
        for k in range(5):
            m = rnd.choice(("LedG", "LedG", "LedG", "MapLand", "Hazard"))
            x = .14 + k * .062
            face(m, [(x, y + .055, 1.188), (x + .034, y + .055, 1.188), (x + .034, y + .095, 1.188), (x, y + .095, 1.188)])
    for i, m in enumerate(("Red", "Navy", "Hazard")):  # cables up to the tray
        pipe(m, [(-.2 + i * .2, 2.2, .35), (-.2 + i * .2, 2.6, .3), (-.2 + i * .2, 3.1, .12)], .03)


def blast_door():
    """Blast door, 2.6 x 2.6 m, in a hazard-striped frame; z = 0 is the wall face."""
    back = [(0, 0, -1)]
    for s in (-1, 1):
        bx("BnkRib", .4, 2.62, .3, s * 1.5, 0, .15, hide=back)
        for i in range(7):
            y = .1 + i * .34
            c = [(s * 1.5 - .17, y, .304), (s * 1.5 + .17, y + .16, .304), (s * 1.5 + .17, y + .33, .304), (s * 1.5 - .17, y + .17, .304)]
            face("Hazard", c)
        for y in (.5, 1.9):
            bx("Steel", .34, .3, .16, s * 1.28, y, .3)
            lathe("SteelDk", [(0, 0), (.09, 0), (.09, .36), (0, .36)], g(s * 1.32, y - .03, .4), "z", 8)
    bx("BnkRib", 3.4, .38, .32, 0, 2.62, .16, hide=back)
    bx("SteelDk", 3.5, .06, .36, 0, 3.0, .18, hide=back)
    bx("BlastDoor", 2.6, 2.6, .2, 0, 0.03, .12, hide=back)
    for y in (.25, 1.0, 1.75):
        bx("BlastLt", 2.1, .6, .04, 0, y, .23, hide=back)
    for x in (-.8, .8):
        bx("BnkRib", .16, 2.5, .07, x, .05, .24, hide=back)
    for x in (-1.1, 1.1):
        for i in range(6):
            lathe("Steel", [(.04, 0), (.03, .02), (0, .025)], g(x, .3 + i * .4, .22), "y", 6)
    # wheel and locking bars
    lathe("SteelDk", [(.36, 0), (.36, .05), (0, .07)], g(0, 1.3, .27), "y", 14)
    n = 14
    pipe("Red", [(.36 * math.cos(i * math.tau / n), 1.3 + .36 * math.sin(i * math.tau / n), .42) for i in range(n + 1)], .03)
    for i in range(3):
        a = i * math.pi / 3 + .3
        pipe("Red", [(.36 * math.cos(a), 1.3 + .36 * math.sin(a), .42), (-.36 * math.cos(a), 1.3 - .36 * math.sin(a), .42)], .022)
    lathe("Steel", [(.08, 0), (.08, .18), (0, .2)], g(0, 1.3, .28), "y", 8)
    for s in (-1, 1):
        bx("Steel", .8, .1, .08, s * .78, 1.25, .3)
    bx("BnkDk", .26, .4, .08, 1.95, 1.1, .1)
    bx("LedG", .16, .1, .01, 1.95, 1.34, .145)
    for i in range(9):
        bx("BnkWallLt", .045, .035, .012, 1.95 + (i % 3 - 1) * .065, 1.16 + (i // 3) * .05, .145)


def snow_window():
    """Armoured window onto the ice, 4.4 x 1.9 m from y = 1.24; z = 0 is the wall face."""
    back = [(0, 0, -1)]
    y0, y1, w = 1.24, 3.14, 2.2
    def q(m, P, z):
        face(m, [(x, y, z) for x, y in P])
    q("SkyLo", [(-w, y0), (w, y0), (w, 2.45), (-w, 2.45)], .02)
    q("SkyHi", [(-w, 2.45), (w, 2.45), (w, y1), (-w, y1)], .02)
    rnd = random.Random(6)
    for z, m, m2, lo, hi, n in ((.03, "Far1", "IceLt", 2.0, 2.75, 7), (.04, "IceDk", "IceLt", 1.65, 2.2, 6)):  # mountains with a sunny side
        xs = [-w + 2 * w * i / n for i in range(n + 1)]
        for a, b in zip(xs, xs[1:]):
            t, x = lo + rnd.random() * (hi - lo), a + (b - a) * (.35 + rnd.random() * .3)
            q(m, [(a, y0), (b, y0), (b, lo - .15), (x, t), (a, lo - .15)], z)
            q(m2, [(a, lo - .15), (x + .05, lo - .1), (x, t)], z + .003)
    q("IceLt", [(-w, y0), (w, y0), (w, 1.55), (.6, 1.72), (-.9, 1.52), (-w, 1.68)], .05)
    for y in (y0 - .12, y1):
        bx("BnkRib", 2 * w + .34, .14, .3, 0, y, .15, hide=back)
    for x in (-w - .08, w + .08):
        bx("BnkRib", .18, y1 - y0, .3, x, y0, .15, hide=back)
    for x in (-w / 3, w / 3):
        bx("SteelDk", .1, y1 - y0, .2, x, y0, .1, hide=back)
    for i in range(9):
        for y in (y0 - .05, y1 + .07):
            bx("Steel", .05, .05, .03, -w + i * w / 4, y - .025, .305, hide=back)


def air_console():
    """Airfield control desk, 2.2 x 0.72 m, the wall behind it at z = 0."""
    back = [(0, 0, -1)]
    bx("BnkLow", 2.2, .8, .6, 0, .04, .32, hide=back)
    bx("SteelDk", 2.26, .06, .74, 0, .84, .38, hide=back)
    bx("BnkDk", 2.1, .04, .62, 0, .9, .4, 0, 0, .1)
    lathe("MapSea", [(.24, 0), (.24, .02), (0, .02)], g(-.6, .94, .4), "z", 16)
    hoop("LedG", [(.24, .024), (.215, .024)], (-.6, .94, .4), "z", 16)
    hoop("LedG", [(.125, .024), (.11, .024)], (-.6, .94, .4), "z", 12)
    face("LedG", [(-.6, .966, .4), (-.44, .966, .28), (-.5, .966, .22)])
    for i in range(12):
        bx(("Hazard", "LedG", "Red", "BnkWallLt")[i % 4], .06, .03, .06, .02 + (i % 6) * .11, .935, .28 + (i // 6) * .14)
    for s in (-1, 1):
        pipe("Black", [(.86 + s * .07, .92, .42), (.86 + s * .07, 1.06, .36)], .018)
        bx("Red", .06, .06, .06, .86 + s * .07, 1.04, .35)
    bx("BnkDk", 1.5, .86, .1, 0, 1.04, .05, hide=back)
    for s in (-1, 1):
        bx("BnkRib", .08, .86, .7, s * 1.09, 0, .38, hide=back)
    bx("Hazard", 2.2, .04, .01, 0, .72, .625)


def crate():
    """Supply crate, 1.4 m cube-ish (1.1 high)."""
    bx("Olive", 1.3, .98, 1.3, 0, .1, 0)
    for s in (-1, 1):
        bx("OliveDk", 1.4, .1, .12, 0, 0, s * .5)
        for y in (.12, .92):
            bx("OliveDk", 1.4, .12, .06, 0, y, s * .67)
            bx("OliveDk", .06, .12, 1.4, s * .67, y, 0)
        for x in (-1, 1):
            bx("SteelDk", .16, .98, .06, x * .62, .1, s * .68)
            bx("SteelDk", .06, .98, .16, s * .68, .1, x * .62)
        bx("Steel", .16, .14, .05, s * .3, .74, .69)
        pipe("SteelDk", [(-.16, .5, s * .67), (-.14, .44, s * .74), (.14, .44, s * .74), (.16, .5, s * .67)], .018)
    bx("OliveDk", 1.36, .05, 1.36, 0, 1.06, 0)
    bx("Paper", .34, .2, .01, -.25, .42, .655)


ROOMS = {"r_floor": floor, "r_ceil": ceiling, "r_win": windows, "r_sky": sky, "r_slats": slats, "r_art": art, "r_rug": lambda: rug(3.6, 2.8), "r_desk": desk, "r_chair": chair,
         "r_sofa": sofa, "r_ctable": ctable, "r_meet": meet, "r_shelf": shelf, "r_plant": plantpot, "r_coffee": coffee, "r_cooler": cooler, "r_staff": staff, "r_dog": dog,
         "r_crew": crew, "r_driver": lambda: crew(True), "r_fork": fork, "r_jack": jack, "r_cart": cart, "r_trolley": trolley, "r_check": checkout,
         "p_shell": pres_shell, "p_ceil": pres_ceiling, "p_chand": chandelier, "p_col": column, "p_win": pres_window, "p_door": pres_door, "p_floor": parquet, "p_carpet": carpet,
         "p_medal": medal, "p_seal": lambda: medal(True), "p_desk": pres_desk, "p_chair": pres_chair, "p_flag": flagstand, "p_cab": pres_cabinet, "p_shop": pres_shop,
         "b_shell": bunker_shell, "b_ceil": bunker_ceiling, "b_table": war_table, "b_holo": hologram, "b_board": mission_board, "b_chair": bunker_chair, "b_desk": workstation, "b_op": operator,
         "b_rack": server_rack, "b_door": blast_door, "b_win": snow_window, "b_air": air_console, "b_crate": crate}
B.UNITS.update(ROOMS)

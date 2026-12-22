"""The supermarket's goods and fixtures in Blender (Shared/SmLook.lua puts them in the walk-in store).

    pip install bpy
    python3 roblox/tools/blender/export_units.py store     # writes Shared/BaseUnits/Mesh_s_<good or fixture>.lua

The 34 goods are Mark's own goods models ("meridia models" folder: the same packs, shapes and colours) made ready for a
shelf: real sizes, cleaner shapes, labels, and light enough to fill a whole store. One mesh is a block of a good as it
stands on a shelf: a few packs next to each other, detailed in front, plain in the rows behind.

Game axes (y up), metres. A block stands on y = 0 with its front at z = 0 and goes back to z = -.37, x = 0 is its middle;
BLOCK has its width. Fixtures stand on the floor round 0, 0 and match SmLook.Fixture. No brand names, logos or text.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
from build_base import bx, face, g  # noqa: E402
from build_decor import turned  # noqa: E402

B.COL.update({
    "Tin": ("b3b9bf", 0.3, 0.6), "TinDk": ("8c939a", 0.3, 0.6), "LblCream": ("ddd3b4", 0.8, 0), "LblWhite": ("d6d6d0", 0.8, 0), "LblGold": ("d9a82e", 0.6, 0), "LblBlue": ("1c5fb0", 0.7, 0), "LblRed": ("c02a26", 0.7, 0),
    "Soda": ("c92a2a", 0.4, 0), "SodaDk": ("8f1c1f", 0.4, 0), "Aqua": ("8cc7e4", 0.2, 0), "AquaDk": ("5da9d2", 0.2, 0), "AquaCap": ("1e6fc4", 0.5, 0), "Orange": ("ee8a1d", 0.5, 0), "OrangeDk": ("cf6a10", 0.5, 0), "CapGreen": ("3b9a42", 0.5, 0),
    "WineGl": ("3b1a4c", 0.2, 0), "WineDk": ("28113a", 0.2, 0), "WineCap": ("8a2430", 0.5, 0),
    "CanOrange": ("e8791c", 0.6, 0), "CanBrown": ("8a4a30", 0.6, 0), "CanYellow": ("e8bf2b", 0.6, 0), "CanRed": ("b92a27", 0.6, 0), "CanDark": ("6d1f1d", 0.6, 0), "CanSoup": ("d63a30", 0.6, 0),
    "BeanDk": ("5a2a1a", 0.8, 0), "CornG": ("4f8a35", 0.8, 0), "MeatPk": ("e79a92", 0.8, 0), "SoupOr": ("f0a043", 0.8, 0), "PeaG": ("5f9a3c", 0.8, 0),
    "PastaBl": ("1a5aa8", 0.7, 0), "PastaBlDk": ("12427f", 0.7, 0), "Noodle": ("ead08a", 0.8, 0), "NoodleDk": ("c9a656", 0.8, 0),
    "Sack": ("d9d6cc", 0.9, 0), "SackDk": ("b9b5a8", 0.9, 0), "SackLt": ("e2dfd6", 0.9, 0), "Kraft": ("8a6148", 0.9, 0), "KraftDk": ("5d3f2e", 0.9, 0), "Bean": ("3a241b", 0.8, 0),
    "SaltBl": ("25479f", 0.7, 0), "SaltDk": ("1a3376", 0.7, 0), "Crisp": ("d8322c", 0.4, 0), "CrispDk": ("a3221f", 0.4, 0), "CrispY": ("f3c52c", 0.5, 0), "Chip": ("e5b45a", 0.8, 0),
    "Carton": ("a89c84", 1, 0), "CartonDk": ("857a65", 1, 0), "Egg": ("e6cfa8", 0.7, 0), "EggLt": ("ddd2bd", 0.7, 0), "Milk": ("d9dcdc", 0.6, 0), "MilkDk": ("b7bdc0", 0.6, 0), "MilkBl": ("2478cc", 0.6, 0),
    "Cheese": ("efbb30", 0.6, 0), "CheeseLt": ("f4cf62", 0.6, 0), "CheeseDk": ("cf9420", 0.6, 0), "Butter": ("ecd774", 0.6, 0), "Foil": ("e0aa3a", 0.4, 0.2), "FoilDk": ("b9842a", 0.4, 0.2),
    "Cup": ("d8d9d6", 0.6, 0), "YogPink": ("ea86ac", 0.6, 0), "YogLilac": ("bf88cc", 0.6, 0), "YogGreen": ("93c896", 0.6, 0), "YogYel": ("ecdc7c", 0.6, 0),
    "Foam": ("cfd2d1", 0.9, 0), "FoamDk": ("2b2f33", 0.9, 0), "Beef": ("a8231f", 0.6, 0), "BeefLt": ("c23a34", 0.6, 0), "Fat": ("e6cbc2", 0.7, 0), "Pork": ("e78ea6", 0.6, 0), "PorkLt": ("efb8c4", 0.6, 0), "Bone": ("ddd6c6", 0.7, 0),
    "Roast": ("d3934a", 0.5, 0), "RoastDk": ("b5752f", 0.5, 0), "Bun": ("d3943c", 0.7, 0), "Patty": ("55341d", 0.8, 0), "Salad": ("63b04f", 0.7, 0), "Crust": ("bd7d3a", 0.8, 0), "CrustDk": ("99602a", 0.8, 0), "Crumb": ("e4c188", 0.8, 0),
    "Apple": ("cf2f2b", 0.4, 0), "AppleG": ("7fb23c", 0.4, 0), "Citrus": ("f0881c", 0.6, 0), "Lemon": ("f0cd34", 0.6, 0), "Stem": ("5d4430", 0.9, 0), "Carrot": ("ee7f1a", 0.7, 0), "Cabbage": ("4f9c46", 0.8, 0), "CabbageLt": ("83bd62", 0.8, 0), "Tomato": ("cc2f25", 0.4, 0), "Aubergine": ("4a2168", 0.4, 0),
    "Deter": ("f0761a", 0.5, 0), "DeterDk": ("cb5a0c", 0.5, 0), "DeterCap": ("1a5cab", 0.5, 0), "Tissue": ("d8d8d4", 1, 0), "TissueDk": ("bcbdb9", 1, 0), "Tube": ("987c70", 1, 0), "Wrap": ("4c9ad0", 0.6, 0),
    "Soap": ("6fcbd6", 0.5, 0), "SoapLt": ("a5e0e5", 0.5, 0), "SheetW": ("d5d5cf", 0.9, 0), "SheetDk": ("b5b6b2", 0.9, 0), "Ream": ("1a6bc0", 0.7, 0),
    "Tee1": ("2483d6", 0.95, 0), "Tee2": ("1b5f9e", 0.95, 0), "Tee3": ("c9cdd0", 0.95, 0), "Cell": ("23262a", 0.5, 0), "CellTop": ("e9a51e", 0.4, 0.3), "Blister": ("2e3f55", 0.8, 0),
    # fixtures
    "Powder": ("cdd1d3", 0.6, 0), "PowderDk": ("a9afb4", 0.6, 0), "Plinth": ("2b3138", 0.7, 0), "Peg": ("c2c7ca", 0.8, 0), "PegDk": ("a3a9ae", 0.8, 0), "ShelfSt": ("b7bdc2", 0.5, 0.3), "Ticket": ("1f4fa0", 0.6, 0), "Tag": ("f0cf45", 0.7, 0), "TagW": ("d8d8d2", 0.7, 0),
    "CaseDk": ("3b444d", 0.6, 0), "CaseIn": ("cfdbe1", 0.6, 0), "CaseBl": ("2a8fc6", 0.5, 0), "Alu": ("a4adb5", 0.4, 0.5), "Frost": ("c4dbe6", 0.9, 0), "EndRed": ("b72a28", 0.6, 0), "EndRedLt": ("cf3b36", 0.6, 0), "EndDk": ("761917", 0.6, 0),
    "Slat": ("9a6a3e", 0.8, 0), "SlatDk": ("7c5230", 0.8, 0), "SlatLt": ("b58452", 0.8, 0), "CrateIn": ("5d3f27", 0.9, 0), "Moss": ("2e6b3a", 0.9, 0),
})
DEEP = .37


# ------------------------------------------------------------------------------------------------ helpers
def cap(m, x, y, z, r, n=8):
    """Flat round lid that looks up, on the same corners as turned(n)."""
    face(m, [(x + r * math.cos(a), y, z - r * math.sin(a)) for a in (i * math.tau / n for i in range(n))])


def disc(m, x, y, z, r, n=8):
    """Flat round face towards +z."""
    face(m, [(x + r * math.cos(a), y + r * math.sin(a), z) for a in (i * math.tau / n for i in range(n))])


def quad(m, w, h, x, y, z):
    """Upright label w x h towards +z, its bottom middle at x, y."""
    face(m, [(x - w / 2, y, z), (x + w / 2, y, z), (x + w / 2, y + h, z), (x - w / 2, y + h, z)])


def patch(m, x, z, r, y0, y1, n=8, k=1):
    """Label over the k corners each side of the front of an n-sided pack."""
    p = [(x + r * math.cos(a), z + r * math.sin(a)) for a in (math.pi / 2 + (i - k) * math.tau / n for i in range(2 * k + 1))]
    for (a, b), (c, d) in zip(p[1:], p):
        face(m, [(a, y0, b), (c, y0, d), (c, y1, d), (a, y1, b)])


def dome(m, x, y, z, r, h, n=6, k=2, rz=None):
    """Half ball r wide, h high; rz = its depth when it isn't round."""
    o = turned(m, [(r * math.cos(math.pi / 2 * i / k), h * math.sin(math.pi / 2 * i / k)) for i in range(k)] + [(0, h)], x, y, z, n)
    if rz:
        o.data.transform(B.Matrix.Translation(g(x, y, z)) @ B.Matrix.Diagonal((1, rz / r, 1, 1)) @ B.Matrix.Translation(-B.Vector(g(x, y, z))))
    return o


def ball(m, x, y, z, r, n=7, k=4, sq=1.0):
    return B.lathe(m, [(r * math.sin(math.pi * i / k), -r * sq * math.cos(math.pi * i / k)) for i in range(k + 1)], g(x, y, z), "z", n)


def pack(m, w, h, d, x, y, z, back=False, r=0.0):
    """Box with its front at z; no bottom and no back, a pack in a back row only has its top, front and outer side."""
    hide = [(0, -1, 0), (0, 0, -1)] + ([(s, 0, 0) for s in (-1, 1) if x * s < .08] if back else [])
    return bx(m, w, h, d, x, y, z - d / 2, 0, r, hide=hide if not r else [(0, -1, 0)])


def rows(w, d, n):
    """Middles x of n packs over a width, and how many rows fit in the depth."""
    s = w / n
    return [-w / 2 + s * (i + .5) for i in range(n)], [-d / 2 - d * j for j in range(max(1, int((DEEP + .01) / d)))]


def pillow(m, x, y, z, w, h, d, n=8, top=.55, low=.75):
    """Filled bag: wide in the middle, flatter at the top and bottom; z = its front."""
    c = z - d / 2
    B.tube(m, [(g(x, y, c), d * .5 * low, w * .5 * .9), (g(x, y + h * .22, c), d * .5, w * .5), (g(x, y + h * .7, c), d * .48, w * .5), (g(x, y + h, c), d * .5 * top * .3, w * .5 * .92)], n)


# ------------------------------------------------------------------------------------------------ bottles and cans
def bottle(glass, dark, capm, label, stripe, h, r=.041, neck=.35):
    """A row of bottles (his: body, sloping shoulder, neck, cap, label round the middle)."""
    xs, zs = rows(.36, .091, 4)
    b = h * (1 - neck)
    for j, z in enumerate(zs):
        for x in xs:
            if j == 0:
                turned(glass, [(r * .92, 0), (r, .012), (r, b * .3)], x, 0, z, 8)
                turned(label, [(r + .0015, b * .3), (r + .0015, b * .82)], x, 0, z, 8)
                patch(stripe, x, z, r + .0035, b * .42, b * .68)
                turned(glass, [(r, b * .82), (r, b), (r * .72, b + h * neck * .33), (.014, h * .84), (.014, h * .92)], x, 0, z, 8)
            else:
                turned(glass if j == 1 else dark, [(r, 0), (r, b), (.014, h * .84), (.014, h * .92)], x, 0, z, 6)
            turned(capm, [(.018, h * .91), (.017, h)], x, 0, z, 6)
            cap(capm, x, h, z, .017, 6)


def cans(col, pic, h=.115, r=.0425):
    """Tins two high (his: silver rims and a coloured label), a cream field with a picture of the food."""
    xs, zs = rows(.36, .09, 4)
    for j, z in enumerate(zs):
        for x in xs:
            for lv in ((0, 1) if j == 0 else (1,)):
                y = lv * h
                turned(col, [(r, y + .012 if j == 0 else 0), (r, y + h - .012)], x, 0, z, 8)
                if j == 0:
                    turned("TinDk", [(r * .96, y), (r * 1.03, y + .006), (r, y + .012)], x, 0, z, 8)
                    patch("LblCream", x, z, r + .002, y + .028, y + h - .028)
                    patch(pic, x, z, r + .0035, y + .04, y + h - .046)
                turned("Tin", [(r, y + h - .012), (r * 1.03, y + h - .006), (r * .93, y + h)], x, 0, z, 8)
                if lv:
                    cap("TinDk", x, y + h - .003, z, r * .97, 8)


def softdrinks():
    r, h = .034, .122
    xs, zs = rows(.36, .073, 5)
    for j, z in enumerate(zs):
        for x in xs:
            for lv in ((0, 1) if j == 0 else (1,)):
                y = lv * h
                turned("Soda" if j < 2 else "SodaDk", [(r, y + .012 if j == 0 else 0), (r, y + h * .86)], x, 0, z, 8)
                if j == 0:
                    turned("Tin", [(r * .78, y), (r, y + .012)], x, 0, z, 8)
                    patch("LblWhite", x, z, r + .002, y + .032, y + .058, k=2)
                    patch("LblGold", x, z, r + .002, y + .062, y + .072, k=2)
                turned("Tin", [(r, y + h * .86), (r * .8, y + h)], x, 0, z, 8)
                if lv:
                    cap("TinDk", x, y + h - .003, z, r * .8, 8)
                    if j < 2:
                        face("Tin", [(x - .008, y + h + .001, z + .012), (x + .008, y + h + .001, z + .012), (x + .008, y + h + .001, z - .008), (x - .008, y + h + .001, z - .008)])


# ------------------------------------------------------------------------------------------------ dry goods
def pasta():
    xs, _ = rows(.36, .37, 3)
    for x in xs:
        for j in range(4):
            z = -.092 * j
            pack("PastaBl" if j < 2 else "PastaBlDk", .114, .29, .075, x, 0, z, j > 0)
        quad("Noodle", .07, .15, x, .07, .002)
        for i in range(4):
            quad("NoodleDk", .004, .15, x - .026 + i * .017, .07, .0035)
        quad("LblCream", .09, .028, x, .236, .002)
        quad("LblRed", .114, .02, x, .02, .002)


def sacks(m, mdk, label, pic, h=.24, n=3, fold=None):
    """Paper or plastic bags with a label; fold = colour of a rolled top."""
    xs, _ = rows(.36, .37, n)
    w = .36 / n * .95
    for x in xs:
        for j in range(3):
            z = -.004 - .123 * j
            pillow(m if j == 0 else mdk, x, 0, z, w, h, .11, 8 if j == 0 else 6)
            if fold and j < 2:
                pack(fold, w * .8, .03, .03, x, h - .012, z - .04)
            elif j == 0:
                pack(m, w * .86, .022, .012, x, h - .006, z - .049)
        quad(label, w * .5, h * .4, x, h * .24, -.001)
        quad(pic, w * .3, h * .18, x, h * .32, .0005)


def salt():
    xs, zs = rows(.36, .09, 4)
    for j, z in enumerate(zs):
        for x in xs:
            for lv in ((0, 1) if j == 0 else (1,)):
                y = lv * .145
                turned("SaltBl" if j < 2 else "SaltDk", [(.041, y if j == 0 else 0), (.041, y + .132)], x, 0, z, 8)
                turned("LblWhite", [(.043, y + .13), (.043, y + .143)], x, 0, z, 8)
                if lv:
                    cap("LblWhite", x, y + .143, z, .043, 8)
                    if j < 2:
                        face("Tin", [(x - .012, y + .1445, z + .02), (x + .012, y + .1445, z + .02), (x + .012, y + .1445, z), (x - .012, y + .1445, z)])
                if j == 0:
                    patch("LblWhite", x, z, .043, y + .035, y + .1)
                    # his heap of salt
                    face("SaltBl", [(x - .02, y + .045, z + .0435), (x + .02, y + .045, z + .0435), (x, y + .08, z + .0435)])


def snacks():
    xs, _ = rows(.36, .37, 2)
    for x in xs:
        for j in range(4):
            z = -.004 - .09 * j
            m = "Crisp" if j < 2 else "CrispDk"
            c = z - .04
            n = 8 if j == 0 else 6
            B.tube(m, [(g(x, .012, c), .006, .078), (g(x, .06, c), .034, .083), (g(x, .16, c), .038, .083), (g(x, .235, c), .024, .08), (g(x, .262, c), .004, .078)], n)
            for y in ((0, .258) if j == 0 else (.258,)):  # the pressed ends
                bx("CrispY" if j == 0 else m, .16, .02, .008, x, y, c, hide=[(0, 0, -1)])
        quad("CrispY", .1, .075, x, .125, .001)
        disc("Chip", x, .092, .003, .034, 8)
        disc("CrispDk", x, .163, .0025, .02, 6)


def paper():
    for x in (-.115, .115):
        for i in range(6):
            pack("SheetW" if i % 2 else "SheetDk", .215, .046, .34, x, i * .048, -.01 - .004 * (i % 2))
            quad("Ream", .075, .046, x - .05, i * .048, -.006 - .004 * (i % 2))
        face("Ream", [(x - .0875, .2875, -.012), (x - .0125, .2875, -.012), (x - .0125, .2875, -.35), (x - .0875, .2875, -.35)])


def clothes():
    """Folded T-shirts with the collar in front."""
    mats = ("Tee1", "Tee2", "Tee1", "Tee3", "Tee1", "Tee2")
    for x in (-.15, .15):
        for i, m in enumerate(mats):
            y = i * .043
            o = pack(m, .27 - .006 * (i % 2), .038, .34, x + .004 * (i % 3 - 1), y, -.008 * (i % 2))
            del o
            quad("Tee2" if m != "Tee2" else "Tee1", .27, .004, x, y + .017, .001)
        y = .043 * 5 + .0385
        for r, m, dy in ((.05, "Tee3", .001), (.036, "Tee1", .002)):
            face(m, [(x + r * math.cos(a), y + dy, -.03 - r * .8 * math.sin(a)) for a in (k * math.pi / 5 for k in range(6))])


def batteries():
    """Cards of three cells (his: black with a gold top)."""
    xs, _ = rows(.36, .37, 3)
    for x in xs:
        for lv in range(2):
            y = lv * .148
            for j in range(3):
                bx("Blister" if j == 0 else "Cell", .108, .14, .012, x, y, -.03 - .11 * j, hide=[(0, 0, -1)] + ([(1, 0, 0), (-1, 0, 0)] if j else []))
            quad("LblGold", .108, .026, x, y + .114, -.022)
            for c in (-.032, 0, .032):
                turned("Cell", [(.013, y + .012), (.013, y + .072)], x + c, 0, -.012, 6)
                turned("CellTop", [(.0132, y + .072), (.0132, y + .094)], x + c, 0, -.012, 6)
                turned("Tin", [(.0132, y + .094), (.005, y + .096), (.005, y + .102)], x + c, 0, -.012, 6)


# ------------------------------------------------------------------------------------------------ dairy
def eggs():
    for j in range(3):
        z = -.004 - .123 * j
        for lv in range(3 if j == 0 else 1):
            y = lv * .066 if j == 0 else .132
            h = .05 if j == 0 else .182
            B.box("Carton" if lv % 2 == 0 else "CartonDk", (.335, .115, h), g(0, y + h / 2 - (.132 if j else 0), z - .0575), taper=(1.04, 1.08))
            if j == 0:
                quad("LblCream", .12, .026, -.07, y + .012, z + .0045)
                quad("LblGold", .05, .026, .06, y + .012, z + .0045)
        y = .132 + .05
        for i in range(12):
            dome("Egg" if (i * 5 + j) % 4 else "EggLt", -.1375 + (i % 6) * .055, y - .004, z - .031 - (i // 6) * .053, .022, .034, 6, 2)


def milk():
    xs, zs = rows(.36, .091, 4)
    for j, z in enumerate(zs):
        for x in xs:
            f = z + .04
            pack("Milk" if j < 2 else "MilkDk", .08, .2, .08, x, 0, f, j > 0)
            if j == 0:
                for s in (-1, 1):  # the blue band goes round the sides
                    face("MilkBl", [(x + s * .0405, .07, f - .08 * (s < 0)), (x + s * .0405, .07, f - .08 * (s > 0)), (x + s * .0405, .13, f - .08 * (s > 0)), (x + s * .0405, .13, f - .08 * (s < 0))])
                quad("MilkBl", .081, .06, x, .07, f + .001)
                disc("LblWhite", x, .1, f + .0025, .02, 8)
            # gable top, the ridge from side to side
            a, b, y0, y1 = x - .04, x + .04, .2, .243
            face("Milk", [(a, y0, f), (b, y0, f), (b, y1, z), (a, y1, z)])
            face("Milk", [(b, y0, f - .08), (a, y0, f - .08), (a, y1, z), (b, y1, z)])
            if j == 0:
                face("MilkDk", [(a, y0, f - .08), (a, y0, f), (a, y1, z)])
                face("MilkDk", [(b, y0, f), (b, y0, f - .08), (b, y1, z)])
            bx("Milk", .08, .018, .006, x, y1 - .002, z)
            if j < 3:
                o = turned("MilkBl", [(.014, 0), (.013, .014), (0, .014)], 0, 0, 0, 6)
                o.data.transform(B.Matrix.Translation(g(x, .222, f - .018)) @ B.Matrix.Rotation(math.radians(47), 4, "X"))


def cheese():
    """His wheel with a wedge cut out, and packed wedges next to it."""
    def wheel(x, y, z, r, h, a0, cut, m="Cheese"):
        n = 14
        a = [a0 + cut / 2 + (math.tau - cut) * i / n for i in range(n + 1)]
        p = [(x + r * math.cos(t), z - r * math.sin(t)) for t in a]
        for (px, pz), (qx, qz) in zip(p, p[1:]):
            face("CheeseDk", [(px, y, pz), (qx, y, qz), (qx, y + h, qz), (px, y + h, pz)])
        face(m, [(x, y + h, z)] + [(px, y + h, pz) for px, pz in p])
        if cut:
            face("CheeseLt", [(x, y, z), (p[0][0], y, p[0][1]), (p[0][0], y + h, p[0][1]), (x, y + h, z)])
            face("CheeseLt", [(p[-1][0], y, p[-1][1]), (x, y, z), (x, y + h, z), (p[-1][0], y + h, p[-1][1])])
            for t, k in ((.45, .35), (.72, .62)):  # holes in the cut
                px, pz = p[-1]
                c = (px + (x - px) * t, y + h * k, pz + (z - pz) * t)
                d = B.Vector((x - px, 0, z - pz)).normalized()
                nn = B.Vector((-d.z, 0, d.x)) * .001
                q = [B.Vector(c) + d * .012 * math.cos(w) + B.Vector((0, .012 * math.sin(w), 0)) + nn for w in (i * math.tau / 6 for i in range(6))]
                if (q[1] - q[0]).cross(q[2] - q[0]).dot(nn) < 0:
                    q = q[::-1]
                face("CheeseDk", [tuple(v) for v in q])
    wheel(-.09, 0, -.095, .09, .075, 0, 0)
    wheel(-.09, .077, -.095, .088, .075, -math.pi / 2, 1.0)
    wheel(-.09, .06, -.28, .09, .092, 0, 0)
    for j in range(2):
        for i, y in enumerate((0, .058, .116)):
            z = -.004 - .18 * j
            x = .095
            t = [(x - .078, z), (x + .078, z), (x, z - .165)]
            face("CheeseLt" if i % 2 == 0 else "Cheese", [(a, y + .054, b) for a, b in t])
            for (a, b), (c, d) in zip(t, t[1:] + t[:1]):
                face("Cheese" if b == d else "CheeseLt", [(a, y, b), (c, y, d), (c, y + .054, d), (a, y + .054, b)])
            if j == 0:
                quad("LblRed", .07, .03, x, y + .012, z + .0015)
                quad("LblCream", .05, .012, x, y + .021, z + .003)
                for px, py in ((-.058, .036), (.055, .018)):
                    disc("CheeseDk", x + px, y + py, z + .0015, .008, 6)


def butter():
    xs, _ = rows(.36, .37, 3)
    for x in xs:
        for j in range(3):
            for lv in range(4) if j == 0 else (3,):
                z, y = -.004 - .123 * j, lv * .057
                pack("Butter", .062, .054 if j == 0 else .225, .11, x + .026, y if j == 0 else 0, z, j > 0)
                pack("Foil" if lv % 2 == 0 else "FoilDk", .054, .056 if j == 0 else .227, .113, x - .03, y if j == 0 else 0, z + .002, j > 0)
                if j == 0:
                    quad("LblBlue", .03, .024, x - .03, y + .016, z + .0035)


def yoghurt():
    xs, zs = rows(.36, .09, 4)
    lids = ("YogPink", "YogLilac", "YogGreen", "YogYel")
    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            m = lids[(i + j) % 4]
            for lv in ((0, 1, 2) if j == 0 else (2,)):
                y = lv * .087
                turned("Cup", [(.031, y if j == 0 else 0), (.039, y + .08)], x, 0, z, 8)
                turned(m, [(.042, y + .079), (.042, y + .085)], x, 0, z, 8)
                if lv == 2:
                    cap(m, x, y + .085, z, .042, 8)
                if j == 0:
                    patch(m, x, z, .038, y + .022, y + .056)


# ------------------------------------------------------------------------------------------------ meat (seen from above in the chest)
def trays(fn, foam="Foam"):
    """Two by two trays, the lower ones only show their edge."""
    for x in (-.1, .1):
        for z in (-.092, -.277):
            for y in (0, .036):
                o = B.box(foam, (.18, .165, .034), g(x, y + .017, z), taper=(1.07, 1.07))
                o.data.transform(B.Matrix.Identity(4))
            face("FoamDk" if foam == "Foam" else "Foam", [(x - .082, .0715, z + .074), (x + .082, .0715, z + .074), (x + .082, .0715, z - .074), (x - .082, .0715, z - .074)])
            fn(x, .072, z)


def steak(x, y, z):
    pts = [(-.07, .02), (-.05, .052), (0, .058), (.045, .045), (.072, .012), (.06, -.03), (.02, -.05), (-.03, -.046), (-.066, -.02)]
    slab("Beef", "BeefLt", [(x + a, z + b) for a, b in pts], y, .022)
    for a, b, l, r in ((-.03, .02, .05, .5), (.02, .0, .06, .3), (.0, -.025, .045, .6)):
        strip("Fat", x + a, y + .0235, z + b, l, .006, r)


def slab(side, top, pts, y, h):
    """Low shape with a flat top; pts (x, z) counter-clockwise seen from above."""
    for (a, b), (c, d) in zip(pts, pts[1:] + pts[:1]):
        face(side, [(a, y, b), (c, y, d), (c, y + h, d), (a, y + h, b)])
    face(top, [(a, y + h, b) for a, b in pts])


def strip(m, x, y, z, l, w, r):  # noqa: E741
    c, s = math.cos(r), math.sin(r)
    face(m, [(x + a * c + b * s, y, z - a * s + b * c) for a, b in ((-l / 2, w / 2), (l / 2, w / 2), (l / 2, -w / 2), (-l / 2, -w / 2))])


def chop(x, y, z):
    pts = [(-.066, .0), (-.052, .042), (-.01, .055), (.034, .04), (.05, .006), (.034, -.03), (-.012, -.05), (-.05, -.036)]
    slab("PorkLt", "PorkLt", [(x + a, z + b) for a, b in pts], y, .02)
    slab("Pork", "Pork", [(x - .004 + a * .78, z + b * .78) for a, b in pts], y + .02, .005)
    bx("Bone", .042, .013, .015, x + .06, y + .003, z + .004)


def roast(x, y, z):
    dome("Roast", x - .012, y, z, .055, .058, 8, 3, .046)
    for s in (-1, 1):
        dome("RoastDk", x + .034, y, z + s * .028, .034, .034, 6, 2, .02)
        bx("Bone", .03, .011, .011, x + .07, y + .006, z + s * .03)


def burger(x, y, z):
    for s in (-1, 1):
        a, b = x + s * .04, z + s * .018
        turned("Bun", [(.035, 0), (.036, .012)], a, y, b, 8)
        turned("Patty", [(.038, .012), (.038, .022)], a, y, b, 8)
        turned("Cheese", [(.039, .022), (.039, .025)], a, y, b, 8)
        turned("Salad", [(.041, .025), (.037, .03)], a, y, b, 8)
        dome("Bun", a, y + .03, b, .036, .026, 8, 2)


# ------------------------------------------------------------------------------------------------ bread, fruit and vegetables
def bread():
    def loaf(x, y, z, k=1.0):
        B.tube("Crust", [(g(x, y + .05, z), .028, .026), (g(x, y + .052, z - .025), .052, .045), (g(x, y + .054, z - .13), .058, .05), (g(x, y + .052, z - .235), .052, .045), (g(x, y + .05, z - .26), .028, .026)], 8)
        for i in range(3):
            c, a = z - .07 - i * .06, .03
            w = .034
            face("Crumb", [(x - w, y + .1, c + a * .5 + .008), (x, y + .1062, c + .008), (x, y + .1062, c - .008), (x - w, y + .1, c + a * .5 - .008)])
            face("Crumb", [(x, y + .1062, c + .008), (x + w, y + .1, c - a * .5 + .008), (x + w, y + .1, c - a * .5 - .008), (x, y + .1062, c - .008)])
    for x in (-.121, 0, .121):
        loaf(x, 0, -.02)
    for x in (-.06, .062):
        loaf(x, .086, -.035)


def heap(fn, seed, nx, nz, r, h):
    """Loose goods heaped .34 x .29: a full bottom layer and some on top."""
    rnd = random.Random(seed)
    for lay in range(2):
        for i in range(nx - lay):
            for j in range(nz - lay):
                x = (-(nx - lay - 1) / 2 + i) * .34 / nx + rnd.uniform(-.006, .006)
                z = -.145 + (-(nz - lay - 1) / 2 + j) * .29 / nz + rnd.uniform(-.006, .006)
                fn(i, j, lay, x, r * .9 + lay * h + rnd.uniform(-.004, .004), z, rnd)


def fruit():
    cols = ("Apple", "Citrus", "Lemon", "Apple", "AppleG", "Citrus")

    def one(i, j, lay, x, y, z, rnd):
        m = cols[(i + 2 * j + 3 * lay) % 6]
        ball(m, x, y, z, .042, 7, 4, .9 if m.startswith("App") else 1)
        if m.startswith("App"):
            bx("Stem", .004, .016, .004, x, y + .034, z)
    heap(one, 5, 4, 3, .042, .055)


def veg():
    def carrot(x, y, z, a):
        c, s = math.cos(a), math.sin(a)
        B.tube("Carrot", [(g(x - .09 * c, y, z + .09 * s), .005), (g(x + .05 * c, y, z - .05 * s), .019), (g(x + .07 * c, y, z - .07 * s), .014)], 6)
        for k in (-.4, 0, .4):
            B.tube("CornG", [(g(x + .07 * c, y, z - .07 * s), .005), (g(x + .115 * math.cos(a + k), y + .012, z - .115 * math.sin(a + k)), .003)], 3)
    for i, (x, z, a) in enumerate(((-.1, -.05, .15), (-.09, -.095, -.1), (-.1, -.14, .1))):
        carrot(x, .02, z, a)
    carrot(-.09, .052, -.08, .3)
    for x, z in ((.095, -.075), (-.085, -.225)):  # cabbages
        turned("Cabbage", [(.03, 0), (.058, .025), (.066, .062), (.06, .086)], x, 0, z, 9)
        turned("CabbageLt", [(.05, .06), (.055, .078)], x, 0, z, 7)
        dome("CabbageLt", x, .078, z, .055, .04, 7, 2)
    for x, y, z in ((.02, .036, -.2), (.09, .036, -.19), (.055, .036, -.255), (.125, .036, -.25), (.07, .088, -.222), (.0, .036, -.035), (.01, .036, -.12)):
        ball("Tomato", x, y, z, .037, 7, 4, .88)
        for k in (0, 1):
            strip("CornG", x, y + .034, z, .028, .007, k * 1.57)
    B.tube("Aubergine", [(g(-.02, .1, -.13), .012), (g(.02, .1, -.14), .027), (g(.07, .098, -.15), .032), (g(.1, .098, -.155), .015)], 7)


# ------------------------------------------------------------------------------------------------ household
def detergent():
    xs, _ = rows(.36, .37, 2)
    for x in xs:
        for j in range(3):
            f = -.004 - .123 * j
            m = "Deter" if j < 2 else "DeterDk"
            if j == 0:
                bx(m, .13, .19, .085, x, 0, f - .0425, hide=[(0, 1, 0), (0, 0, -1)])
                quad("DeterCap", .088, .1, x, .045, f + .0015)
                disc("LblWhite", x, .102, f + .003, .029, 8)
                disc("AquaDk", x - .006, .098, f + .0045, .012, 6)
                quad("LblGold", .088, .013, x, .052, f + .003)
            else:
                bx(m, .13, .19, .085, x, 0, f - .0425, hide=[(0, 1, 0), (0, 0, -1), (-1 if x > 0 else 1, 0, 0)])
            # sloping shoulder up to the neck, and the handle on the left
            a, b, c, d = x - .065, x + .065, x + .01, x + .058
            y0, y1, k = .19, .222, f - .085
            face(m, [(a, y0, f), (b, y0, f), (d, y1, f - .022), (c, y1, f - .022)])
            face(m, [(b, y0, f), (b, y0, k), (d, y1, k + .02), (d, y1, f - .022)])
            face(m, [(a, y0, k), (a, y0, f), (c, y1, f - .022), (c, y1, k + .02)])
            face(m, [(c, y1, f - .022), (d, y1, f - .022), (d, y1, k + .02), (c, y1, k + .02)])
            if j == 0:
                B.tube(m, [(g(x - .05, .18, f - .042), .011), (g(x - .052, .235, f - .042), .011), (g(x + .012, .24, f - .042), .01)], 6)
            turned("DeterCap", [(.022, .222), (.022, .258), (.019, .264)], x + .034, 0, f - .042, 8)
            cap("DeterCap", x + .034, .264, f - .042, .019, 8)


def tpaper():
    """Packs of four rolls, their ends to the front."""
    r = .044
    for px in (-.09, .09):
        for lv in range(2):
            y0 = lv * .18
            for i in range(4):
                x, y = px + (i % 2 - .5) * .088, y0 + r + (i // 2) * .088
                o = turned("Tissue", [(r, 0), (r, .1)], 0, 0, 0, 10)
                o.data.transform(B.Matrix.Translation(g(x, y, -.104)) @ B.Matrix.Rotation(math.radians(-90), 4, "X") @ B.Matrix.Diagonal((1, 1, 1, 1)))
                disc("Tissue", x, y, -.004, r, 10)
                disc("TissueDk", x, y, -.0025, .023, 8)
                disc("Tube", x, y, -.001, .016, 6)
            quad("Wrap", .176, .02, px, y0 + .078, .002)
        pack("TissueDk", .172, .172, .24, px, .18, -.11)
        face("Wrap", [(px - .07, .356, -.13), (px + .07, .356, -.13), (px + .07, .356, -.33), (px - .07, .356, -.33)])


def soap():
    xs, _ = rows(.36, .37, 3)
    for x in xs:
        for j in range(3):
            for lv in range(5) if j == 0 else (4,):
                z, y = -.006 - .122 * j, lv * .046
                h = .042 if j == 0 else .226
                B.box("Soap" if lv % 2 == 0 else "SoapLt", (.108, .1, h), g(x, y + .042 - h / 2, z - .05), bevel=.012)
                if j == 0:
                    quad("LblWhite", .05, .03, x, y + .006, z + .0015)
                    disc("Wrap", x, y + .021, z + .003, .009, 6)


# ------------------------------------------------------------------------------------------------ fixtures (his supermarket set, sizes of SmLook.Fixture)
def tags(x, s, y, z0, z1, n, seed):
    """Price tickets on a shelf edge that looks to s along x."""
    rnd = random.Random(seed)
    for i in range(n):
        z = z0 + (z1 - z0) * (i + .5) / n + rnd.uniform(-.02, .02)
        a, b = z + s * .035, z - s * .035
        face("Tag" if rnd.random() < .3 else "TagW", [(x + s * .002, y, a), (x + s * .002, y, b), (x + s * .002, y + .032, b), (x + s * .002, y + .032, a)])


def boards(ys, d, w, xm, xe, seed, m="ShelfSt", edge="Ticket", first=True):
    for s in (-1, 1):
        for i, y in enumerate(ys):
            bx(m, w, .022, d, s * xm, y - .022, 0, hide=[(0, 0, 1), (0, 0, -1), (-s, 0, 0)])
            bx(edge, .014, .048, d, s * xe, y - .046, 0, hide=[(0, 0, 1), (0, 0, -1), (-s, 0, 0)])
            tags(s * xe + s * .007, s, y - .038, -d / 2 + .1, d / 2 - .1, 7, seed + i * 7 + s)


def shelf():
    d = 3.0
    bx("Plinth", .84, .1, d - .04, 0, 0, 0)
    bx("Peg", .05, 1.82, d - .08, 0, .1, 0, hide=[(0, 1, 0), (0, 0, 1), (0, 0, -1)])
    for s in (-1, 1):
        for i in range(8):  # seams of the back panel
            z = -1.31 + i * .3743
            face("PegDk", [(s * .0265, .12, z + s * .006), (s * .0265, .12, z - s * .006), (s * .0265, 1.92, z - s * .006), (s * .0265, 1.92, z + s * .006)])
        B.box("Powder", (.9, .05, 1.95), g(0, .975, s * (d / 2 - .025)), bevel=.012)
        bx("Ticket", .8, .16, .01, 0, 1.7, s * (d / 2 + .003), hide=[(0, 0, -s)])
        bx("PowderDk", .8, .02, .012, 0, .16, s * (d / 2 + .003), hide=[(0, 0, -s)])
    B.box("Powder", (.93, d + .03, .06), g(0, 1.96, 0), bevel=.014)
    boards((.12, .55, .98, 1.41), d - .1, .41, .235, .443, 3)
    for s in (-1, 1):
        bx("Lit", .02, .012, d - .16, s * .4, 1.918, 0, hide=[(0, 1, 0)])


def fridge():
    d, nd = 2.4, 3
    bx("CaseDk", .86, .15, d - .04, 0, 0, 0)
    B.box("Powder", (.9, d, .28), g(0, 2.09, 0), bevel=.02)
    for s in (-1, 1):
        B.box("Powder", (.9, .06, 1.96), g(0, .98, s * (d / 2 - .03)), bevel=.012)
        bx("CaseBl", .012, .05, d - .06, s * .452, 2.13, 0, hide=[(-s, 0, 0)])
        for i in range(3):  # air grille
            bx("PowderDk", .01, .014, d - .2, s * .432, .035 + i * .032, 0, hide=[(-s, 0, 0)])
        for k in range(nd + 1):
            z = -d / 2 + d / nd * k
            z = max(-d / 2 + .03, min(d / 2 - .03, z))
            bx("CaseDk", .045, 1.8, .05, s * .44, .15, z)
            if 0 < k < nd:
                bx("Lit", .012, 1.66, .016, s * .412, .22, z)
        for k in range(nd):
            z = -d / 2 + d / nd * (k + .5)
            for y in (.155, 1.915):
                bx("CaseDk", .03, .035, d / nd - .05, s * .44, y, z)
            bx("Alu", .022, .62, .022, s * .475, .75, z + d / nd / 2 - .1)
            for y in (.78, 1.33):
                bx("Alu", .03, .02, .02, s * .458, y, z + d / nd / 2 - .1)
    bx("CaseIn", .06, 1.8, d - .12, 0, .15, 0, hide=[(0, 1, 0), (0, 0, 1), (0, 0, -1)])
    boards((.2, .62, 1.04, 1.46), d - .12, .37, .225, .412, 5, edge="CaseBl")


def freezer():
    w, d = 1.1, 2.0
    bx("Plinth", w - .08, .06, d - .08, 0, 0, 0)
    B.box("Powder", (w, d, .4), g(0, .25, 0), bevel=.03)
    B.box("CaseBl", (w + .016, d + .016, .07), g(0, .355, 0), bevel=.02)
    for s in (-1, 1):
        bx("Powder", .06, .42, d, s * (w / 2 - .03), .45, 0, hide=[(0, 1, 0)])
        bx("Powder", w - .12, .42, .06, 0, .45, s * (d / 2 - .03), hide=[(0, 1, 0), (1, 0, 0), (-1, 0, 0)])
        bx("Alu", .075, .03, d + .02, s * (w / 2 - .028), .862, 0)
        bx("Alu", w - .13, .03, .075, 0, .862, s * (d / 2 - .028), hide=[(1, 0, 0), (-1, 0, 0)])
        bx("Lit", .01, .012, d - .2, s * (w / 2 - .064), .83, 0)
        bx("CaseDk", .34, .025, .03, 0, .892, s * .1)
        for i in range(4):
            bx("PowderDk", .3, .01, .008, .3, .1 + i * .028, s * (d / 2 + .003), hide=[(0, 0, -s)])
    face("Frost", [(-.49, .452, .94), (.49, .452, .94), (.49, .452, -.94), (-.49, .452, -.94)])
    bx("Frost", .97, .36, .04, 0, .45, 0)
    bx("Alu", w - .12, .026, .05, 0, .866, 0)


def endcap():
    w, d = .9, 1.0
    bx("Plinth", w - .06, .06, d - .06, 0, 0, 0)
    for i, (ww, y0, y1, zf, m) in enumerate(((w, .06, .5, .5, "EndRed"), (w - .1, .5, .92, .2, "EndRedLt"), (w - .2, .92, 1.34, -.1, "EndRed"))):
        dd = zf + .47
        bx(m, ww, y1 - y0, dd, 0, y0, zf - dd / 2, hide=[(0, 0, -1)])
        bx("ShelfSt", ww + .012, .03, .02, 0, y1 - .03, zf + .006, hide=[(0, 0, -1)])
        for k in range(3):
            quad("Tag" if k == 1 else "TagW", .07, .024, -.26 + k * .26, y1 - .027, zf + .018)
        if i == 0:
            for x in (-.3, 0, .3):  # pressed panels
                quad("EndDk", .24, .26, x, .13, zf + .002)
                quad("EndRedLt", .21, .23, x, .145, zf + .004)
    B.box("EndDk", (w, .05, 1.9), g(0, .95, -d / 2 + .025), bevel=.012)
    bx("ShelfSt", w - .06, .02, .06, 0, 1.87, -d / 2 + .075, hide=[(0, 0, -1)])


def produce():
    w = 1.6
    bx("Moss", w - .08, .07, w - .08, 0, 0, 0)
    bx("CrateIn", w - .05, .47, w - .05, 0, .07, 0, hide=[(0, 1, 0)])
    for s in (-1, 1):
        for i in range(8):
            t = -w / 2 + w / 16 + i * w / 8
            m = ("Slat", "SlatDk", "SlatLt", "Slat")[(i * 3 + (s > 0)) % 4]
            bx(m, w / 8 - .012, .46, .02, t, .075, s * (w / 2 - .014), hide=[(0, 0, -s), (0, 1, 0)])
            bx(m, .02, .46, w / 8 - .012, s * (w / 2 - .014), .075, t, hide=[(-s, 0, 0), (0, 1, 0)])
    B.box("SlatDk", (w + .04, w + .04, .05), g(0, .57, 0), bevel=.012)


def crate():
    """One tilted fruit crate .72 x .62."""
    bx("CrateIn", .7, .02, .6, 0, 0, 0, hide=[])
    for k, y in enumerate((.012, .075)):
        for s in (-1, 1):
            bx("SlatLt" if k else "Slat", .72, .052, .016, 0, y, s * .302)
            bx("Slat" if k else "SlatLt", .016, .052, .59, s * .352, y, 0)
    for x in (-.336, .336):
        for z in (-.286, .286):
            bx("SlatDk", .03, .125, .03, x, .005, z)


# width of one block of each good
BLOCK = {"clothes": .6, "paper": .46, "eggs": .36, "beef": .4, "pork": .4, "chicken": .4, "burgers": .4, "fruit": .34, "veg": .34}
GOODS = {
    "softdrinks": softdrinks, "water": lambda: bottle("Aqua", "AquaDk", "AquaCap", "LblWhite", "AquaCap", .27), "juice": lambda: bottle("Orange", "OrangeDk", "CapGreen", "LblWhite", "CapGreen", .25, .042, .32),
    "wine": lambda: bottle("WineGl", "WineDk", "WineCap", "LblCream", "WineCap", .31, .038, .42),
    "canned": lambda: cans("CanOrange", "PeaG"), "cbeans": lambda: cans("CanBrown", "BeanDk"), "ccorn": lambda: cans("CanYellow", "CornG"), "cmeat": lambda: cans("CanRed", "MeatPk"), "cbeef": lambda: cans("CanDark", "BeefLt"), "soup": lambda: cans("CanSoup", "SoupOr"),
    "pasta": pasta, "rice": lambda: sacks("Sack", "SackDk", "LblRed", "LblCream"), "flour": lambda: sacks("SackLt", "SackDk", "LblGold", "LblCream", .25, 3, "SackDk"), "sugar": lambda: sacks("Sack", "SackDk", "LblBlue", "LblWhite", .22, 3, "Sack"),
    "salt": salt, "coffee": lambda: sacks("Kraft", "KraftDk", "KraftDk", "LblCream", .24, 3, "Bean"), "snacks": snacks, "eggs": eggs, "milk": milk, "cheese": cheese, "butter": butter, "yoghurt": yoghurt,
    "beef": lambda: trays(steak), "pork": lambda: trays(chop), "chicken": lambda: trays(roast), "burgers": lambda: trays(burger, "FoamDk"), "bread": bread, "fruit": fruit, "veg": veg,
    "detergent": detergent, "tpaper": tpaper, "soap": soap, "paper": paper, "clothes": clothes, "batteries": batteries,
}
FIX = {"shelf": shelf, "fridge": fridge, "freezer": freezer, "endcap": endcap, "produce": produce, "crate": crate}
STORE = {"s_" + k: f for k, f in {**GOODS, **FIX}.items()}
B.UNITS.update(STORE)

#!/usr/bin/env python3
"""The seven military base buildings in Blender, on the same footprints as Shared/BaseModels.lua.

    python3 roblox/tools/blender/build_base.py OUTDIR [bar air sil rad pat dep lab]

Uses the shape helpers of build_units.py. Written in game axes: x right, y up, z towards the viewer (the doors face +z);
g() turns them into Blender axes. Content rules as in BaseModels.lua: plain paint, no insignia, the silo is a closed hatch.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_units as B  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

B.COL.update({
    "Olive": ("666a4e", 0.8, 0), "OliveDk": ("4b4f3a", 0.8, 0), "Concrete": ("a9a49b", 0.9, 0), "ConcreteDk": ("8a867e", 0.9, 0),
    "Metal": ("8f98a1", 0.5, 0.3), "MetalDk": ("59626b", 0.55, 0.3), "RoofGreen": ("424a3d", 0.7, 0), "RoofGrey": ("4e5863", 0.7, 0),
    "White2": ("d2d5d6", 0.7, 0), "Navy": ("26405f", 0.6, 0), "Tar": ("3d4045", 0.95, 0), "Pave": ("83868a", 0.95, 0), "PaveDk": ("6d7074", 0.95, 0),
    "Mark": ("cfd2d4", 0.9, 0), "Hazard": ("d79a1e", 0.7, 0), "Black": ("26292d", 0.8, 0), "Door": ("39424b", 0.6, 0), "Window": ("3f6078", 0.15, 0.1),
    "Sand": ("bfae7e", 0.95, 0), "SandDk": ("a89868", 0.95, 0), "Camo": ("55663e", 0.95, 0), "Wood": ("80694c", 0.9, 0), "Red": ("a8382e", 0.6, 0),
    "Tank": ("c9cdca", 0.55, 0), "TankGreen": ("74825f", 0.6, 0), "Tyre": ("24262a", 0.9, 0), "Dish": ("d3d7da", 0.6, 0), "DishArm": ("8f98a1", 0.5, 0),
    "Glow": ("ffe9b8", 0.4, 0), "GlowRed": ("ff4a3a", 0.4, 0), "Solar": ("1f3150", 0.2, 0.2),
})


def g(x, y, z):
    return (x, -z, y)


def bx(m, w, h, d, x, y, z, bevel=0.0, ry=0.0, rx=0.0, rz=0.0):
    """Box w x h x d with its bottom centre at x, y, z (game axes); ry turns it round the upright axis."""
    return B.box(m, (w, d, h), g(x, y + h / 2, z), (rx, -rz, ry), bevel)


def cyl(m, r, h, x, y, z, n=20, r2=None):
    r2 = r if r2 is None else r2
    return B.lathe(m, [(0, 0), (r, 0), (r2, h), (0, h)], g(x, y, z), "z", n)


def pipe(m, pts, r, n=8):
    return B.tube(m, [(g(*p), r) for p in pts], n)


def poly(m, faces):
    bm = bmesh.new()
    for f in faces:
        bm.faces.new([bm.verts.new(g(*v)) for v in f])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return B.add(bm, m)


def window(x, y, z, w, h, s=1, axis="z", frame="White2", mull=1):
    """Framed window on a wall whose outside faces s along the axis; x, y, z = middle of the sill on the wall face."""
    def b(m, a, hh, t, da, dy, out):
        if axis == "z":
            bx(m, a, hh, t, x + da, y + dy, z + s * out)
        else:
            bx(m, t, hh, a, x + s * out, y + dy, z + da)
    b("Window", w, h, .06, 0, 0, .02)
    b(frame, w + .24, .12, .22, 0, -.12, .06)
    b(frame, w + .16, .08, .12, 0, h, .05)
    for q in (-1, 1):
        b(frame, .08, h, .12, q * (w / 2 + .04), 0, .05)
    for i in range(mull):
        b(frame, .05, h, .09, w * ((i + 1) / (mull + 1) - .5), 0, .05)


def door(x, z, roof, w=1.6, s=1):
    f = z + s * .04
    bx("Door", w, 2.25, .1, x, .12, f)
    for q in (-1, 1):
        bx("White2", .1, 2.35, .16, x + q * (w / 2 + .05), .12, f)
    bx("White2", w + .2, .1, .16, x, 2.42, f)
    bx("Window", w * .5, .6, .13, x, 1.45, f)
    bx("Metal", .08, .1, .2, x + w * .36, 1.05, f)
    bx("Concrete", w + 1, .16, 1.3, x, 0, z + s * .65, .02)
    bx(roof, w + 1.2, .1, 1.35, x, 2.62, z + s * .66, 0, 0, s * .06)
    for q in (-1, 1):
        pipe("MetalDk", [(x + q * (w / 2 + .4), 2.62, z + s * 1.2), (x + q * (w / 2 + .4), 3.05, z + s * .04)], .025, 5)
    bx("Glow", .32, .14, .16, x, 2.74 + .06, z + s * .12)


def aircon(x, y, z, w=1.7, h=.9, d=1.2):
    bx("Metal", w, h, d, x, y + .08, z, .04)
    bx("MetalDk", w + .1, .08, d + .1, x, y, z)
    B.lathe("Black", [(0, 0), (.36, 0), (.36, .03), (0, .03)], g(x - w * .2, y + h + .08, z), "z", 16)
    for i in range(4):
        bx("MetalDk", w * .3, .05, .03, x + w * .3, y + .25 + i * .15, z + d / 2 + .01)


def gable(x, z, w, d, h, rise, wall, roof, windows=4, both=True):
    """Long hut with a ribbed gable roof, the ridge along x; the door is in the middle of the +z side."""
    bx("ConcreteDk", w + .16, .3, d + .16, x, 0, z)
    x0, x1, z0, z1 = x - w / 2, x + w / 2, z - d / 2, z + d / 2
    poly(wall, [[(x0, 0, z0), (x1, 0, z0), (x1, h, z0), (x0, h, z0)], [(x0, 0, z1), (x1, 0, z1), (x1, h, z1), (x0, h, z1)],
                [(x0, 0, z0), (x0, 0, z1), (x0, h, z1), (x0, h + rise, z), (x0, h, z0)], [(x1, 0, z0), (x1, 0, z1), (x1, h, z1), (x1, h + rise, z), (x1, h, z0)]])
    e, t = .35, .12
    sl = rise / (d / 2)
    for s in (-1, 1):
        a = [(x0 - e, h + rise + t, z), (x1 + e, h + rise + t, z), (x1 + e, h - e * sl + t, z + s * (d / 2 + e)), (x0 - e, h - e * sl + t, z + s * (d / 2 + e))]
        lo = [(p[0], p[1] - t, p[2]) for p in a]
        poly(roof, [a, lo] + [[a[i], a[(i + 1) % 4], lo[(i + 1) % 4], lo[i]] for i in range(4)])
        L, ang = math.hypot(d / 2 + e, (d / 2 + e) * sl), math.atan(sl)
        n = int(w / .8)
        for i in range(n + 1):  # standing seams
            bx(roof, .06, .07, L, x0 + i * w / n, h + rise / 2 - e * sl / 2 + t - .03 + .03, z + s * (d / 2 + e) / 2, 0, 0, s * ang)
        pipe("MetalDk", [(x0 - e, h - .1, z + s * (d / 2 + e)), (x1 + e, h - .1, z + s * (d / 2 + e))], .07, 6)
        for q in (x0 + .1, x1 - .1):
            pipe("MetalDk", [(q, h - .12, z + s * (d / 2 + e)), (q, h - .45, z + s * (d / 2 + .07)), (q, .1, z + s * (d / 2 + .07))], .045, 5)
    bx(roof, w + 2 * e, .12, .4, x, h + rise + .06, z)
    for s in ((-1, 1) if both else (1,)):
        for i in range(windows):
            wx = x0 + (i + .5) * w / windows
            if s > 0 and abs(wx - x) < 1.8:
                continue
            window(wx, 1.25, z + s * d / 2, 1.5, 1.15, s)
    for s in (-1, 1):
        window(x + s * w / 2, 1.3, z, 1.1, 1.1, s, "x")
        bx("MetalDk", .06, .5, .8, x + s * (w / 2 + .02), h + rise * .3, z)
    for q in (-.3, .3):
        cyl("Metal", .16, .5, x + q * w, h + rise * .55, z - d * .2, 12)
        cyl("MetalDk", .26, .1, x + q * w, h + rise * .55 + .5, z - d * .2, 12, .12)


def flat(x, z, w, d, h, wall, roof, floors=1, nx=4, trim="White2", back=True):
    """Flat-roofed block with a parapet, plinth and window rows."""
    bx("ConcreteDk", w + .2, .35, d + .2, x, 0, z)
    bx(wall, w, h, d, x, 0, z, .04)
    bx(roof, w - .3, .06, d - .3, x, h, z)
    for s in (-1, 1):
        bx(trim, w + .3, .45, .25, x, h - .05, z + s * d / 2)
        bx(trim, .25, .45, d - .25, x + s * w / 2, h - .05, z)
    fh = h / floors
    for f in range(floors):
        if f:
            bx(trim, w + .08, .12, d + .08, x, f * fh, z)
        for s in ((-1, 1) if back else (1,)):
            for i in range(nx):
                wx = x - w / 2 + (i + .5) * w / nx
                if f == 0 and s > 0 and abs(wx - x) < 1.7:
                    continue
                window(wx, f * fh + 1.1, z + s * d / 2, min(1.7, w / nx - .7), 1.3, s)
        for s in (-1, 1):
            n = max(1, int(d / 3.4))
            for i in range(n):
                window(x + s * w / 2, f * fh + 1.1, z - d / 2 + (i + .5) * d / n, 1.3, 1.3, s, "x")


def rail(m, pts, r=.03, h=1.0, step=1.6):
    for y in (h, h * .5):
        pipe(m, [(p[0], p[1] + y, p[2]) for p in pts], r, 5)
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b)
        n = max(1, round(L / step))
        for i in range(n + 1):
            p = [a[k] + (b[k] - a[k]) * i / n for k in range(3)]
            pipe(m, [p, (p[0], p[1] + h, p[2])], r, 5)


def ladder(x, y0, y1, z, dx=0, dz=1):
    """Ladder standing off a wall in direction dx, dz."""
    px, pz = -dz * .22, dx * .22
    for s in (-1, 1):
        pipe("MetalDk", [(x + s * px, y0, z + s * pz), (x + s * px, y1, z + s * pz)], .025, 5)
    for i in range(int((y1 - y0) / .5)):
        y = y0 + .25 + i * .5
        pipe("MetalDk", [(x - px, y, z - pz), (x + px, y, z + pz)], .018, 4)


def lamp(x, z, h=4.5, to=1):
    cyl("Concrete", .22, .3, x, 0, z, 10)
    pipe("MetalDk", [(x, 0, z), (x, h - .3, z), (x + to * .3, h, z), (x + to * 1.1, h + .05, z)], .06, 6)
    bx("MetalDk", .7, .1, .26, x + to * 1.2, h, z)
    bx("Glow", .55, .05, .2, x + to * 1.2, h - .05, z)


def truck(x, z, ry, box="OliveDk", tank=False):
    """Plain six-wheel lorry, 5.4 m long, its front along +z before the turn ry."""
    objs0 = set(B.bpy.data.objects)
    B.box("Black", (5.2, 1.0, .3), (0, 0, .7))
    B.prism("Olive", [(.95, .75), (.95, 2.3), (2.0, 2.35), (2.25, 1.6), (2.65, 1.45), (2.7, .7)], -1.02, 1.02, .05, 2)
    B.prism("Window", [(2.06, 2.22), (2.29, 1.63), (2.27, 1.6), (2.02, 2.2)], -.85, .85, .0)
    for s in (-1, 1):
        B.prism("Window", [(1.2, 1.6), (1.2, 2.15), (1.9, 2.15), (2.1, 1.6)], s * 1.03 - .012, s * 1.03 + .012, 0)
        B.box("Black", (.1, .1, .3), (2.05, s * 1.2, 1.9), bevel=.02)
        B.lathe("Glow", [(.11, 0), (.1, .03), (0, .04)], (2.7, s * .75, 1.0), "x", 12)
        B.box("Red", (.03, .2, .1), (-2.62, s * .85, .85))
        for wx in (1.75, -.75, -1.95):
            B.lathe("Tyre", [(.3, -.17), (.46, -.14), (.46, .14), (.3, .17)], (wx, s * .98, .46), "y", 18)
            B.lathe("Olive", [(.29, -.15), (.29, .15), (.12, .19), (0, .19)] if s < 0 else [(0, -.19), (.12, -.19), (.29, -.15), (.29, .15)], (wx, s * .98, .46), "y", 12)
            B.box("OliveDk", (1.02, .4, .05), (wx, s * 1.0, .98))
    B.box("Black", (.06, 1.3, .4), (2.7, 0, 1.1))
    if tank:
        B.lathe(box, [(0, -1.75), (.7, -1.72), (.86, -1.6), (.86, 1.6), (.7, 1.72), (0, 1.75)], (-.9, 0, 1.75), "x", 22)
        for q in (-1, 0, 1):
            B.lathe("Metal", [(.87, -.04), (.885, -.04), (.885, .04), (.87, .04)], (-.9 + q * 1.1, 0, 1.75), "x", 22)
        B.lathe("Metal", [(.25, 0), (.25, .1), (.15, .15), (0, .15)], (-.9, 0, 2.58), "z", 12)
    else:
        B.box("Wood", (3.45, 2.1, .12), (-.9, 0, .98))
        arch = [(-1.06, 1.05), (-1.06, 2.35), (-.85, 2.75), (-.4, 2.93), (.4, 2.93), (.85, 2.75), (1.06, 2.35), (1.06, 1.05)]
        o = B.prism(box, arch, -.82, 2.62, .02)
        o.data.transform(Matrix.Rotation(math.pi / 2, 4, "Z"))
        for q in range(5):
            o = B.prism("Olive", [(a * 1.012, b * 1.004) for a, b in arch], -.8 + q * .84, -.74 + q * .84, 0)
            o.data.transform(Matrix.Rotation(math.pi / 2, 4, "Z"))
    # built along Blender +x (game x): turn the front to +z, then by ry
    M = Matrix.Translation(g(x, 0, z)) @ Matrix.Rotation(ry - math.pi / 2, 4, "Z")
    for o in set(B.bpy.data.objects) - objs0:
        o.matrix_world = M @ o.matrix_world


def sandbags(cx, cz, r, a0, a1, rows=3):
    n = int(abs(a1 - a0) * r / .82)
    for k in range(rows):
        for i in range(n - (k % 2)):
            a = a0 + (a1 - a0) * (i + .5 + (k % 2) * .5) / n
            bx("Sand" if (i + k) % 3 else "SandDk", .84, .3, .46, cx + math.sin(a) * r, k * .27, cz + math.cos(a) * r, .07, a)


def fence(x0, x1, z0, z1, h=2.2, gate=None):
    pts = [(x0, z0), (x1, z0), (x1, z1), (x0, z1), (x0, z0)]
    for (ax, az), (bx_, bz) in zip(pts, pts[1:]):
        L = math.dist((ax, az), (bx_, bz))
        n = round(L / 2.6)
        for i in range(n):
            x, z, x2, z2 = (ax + (bx_ - ax) * i / n, az + (bz - az) * i / n, ax + (bx_ - ax) * (i + 1) / n, az + (bz - az) * (i + 1) / n)
            pipe("MetalDk", [(x, 0, z), (x, h, z), (x + (x - (x0 + x1) / 2) * .03, h + .35, z + (z - (z0 + z1) / 2) * .03)], .045, 5)
            if gate and az == z1 == bz and abs((x + x2) / 2 - gate) < 1.4:
                continue
            for y in (.12, h * .5, h):
                pipe("Metal", [(x, y, z), (x2, y, z2)], .022, 4)
            for k in range(1, 6):  # a coarse mesh
                f = k / 6
                pipe("Metal", [(x + (x2 - x) * f, .12, z + (z2 - z) * f), (x + (x2 - x) * f, h, z + (z2 - z) * f)], .011, 3)


# ---------------------------------------------------------------------------------------------- buildings
def bar():
    for z in (-7, 0, 7):
        gable(0, z, 24, 4.6, 3.3, 1.25, "Olive", "RoofGreen", 7)
        door(0, z + 2.3, "RoofGreen")
        aircon(9.6, 0, z - 2.95, 1.2, .8, .6)
    bx("Pave", 26, .12, 2, 0, 0, 10.7)
    for i in range(13):
        bx("PaveDk", .04, .13, 2, -12 + i * 2, 0, 10.7)
    for x in (-10, -5, 5, 10):  # benches and planters
        for y, d in ((.42, .5),):
            bx("Wood", 1.8, .08, d, x, y, 11.7, .01)
        for q in (-.7, .7):
            bx("ConcreteDk", .15, .42, .45, x + q, 0, 11.7)
    for x in (-7.5, 7.5):
        bx("Concrete", 1.4, .55, .8, x, 0, 11.7, .04)
        for q in (-.35, 0, .35):
            B.lathe("Camo", [(0, -.32), (.28, -.2), (.34, 0), (.25, .22), (0, .32)], g(x + q, .8, 11.7), "z", 9)
    for x in (-12.6, 12.6):
        lamp(x, 10.7, 4.6, -1 if x > 0 else 1)


def air():
    bx("Tar", 74, .25, 10, 0, 0, 0)
    for s in (-1, 1):
        bx("Mark", 73, .012, .16, 0, .25, s * 4.7)
        for j in range(8):
            bx("Mark", 3.4, .012, .55, s * 34.3, .25, (j - 3.5) * 1.12)
        for j in (-1, 1):
            bx("Mark", 4, .012, 1.0, s * 24, .25, j * 1.9)
    for i in range(-20, 21, 8):
        bx("Mark", 4, .012, .4, i, .25, 0)
    for i in range(-36, 37, 8):
        for s in (-1, 1):
            cyl("MetalDk", .13, .2, i, 0, s * 5.25, 8)
            B.lathe("Glow", [(.11, 0), (.11, .08), (.06, .15), (0, .16)], g(i, .2, s * 5.25), "z", 8)
    # apron with joints and a taxi line
    bx("Pave", 24, .22, 16, 10, 0, 13)
    for i in range(1, 6):
        bx("PaveDk", .05, .225, 16, -2 + i * 4, 0, 13)
    for i in range(1, 4):
        bx("PaveDk", 24, .225, .05, 10, 0, 5 + i * 4)
    # hangar: ribbed arch along x with half-open sliding doors at the +x end
    X0, X1, ZC, R = 1, 19, 15, 6.9
    n = 22
    prof = [(ZC + R * math.cos(math.pi * i / n), .35 + (R - .35) * math.sin(math.pi * i / n)) for i in range(n + 1)]
    for a, b, m, k in ((X0, X1, "Metal", 1),):
        poly(m, [[(a, p[1], p[0]), (b, p[1], p[0]), (b, q[1], q[0]), (a, q[1], q[0])] for p, q in zip(prof, prof[1:])]
             + [[(a + .02, ZC and .4 + (p[1] - .4) * .965, ZC + (p[0] - ZC) * .965), (b - .02, .4 + (p[1] - .4) * .965, ZC + (p[0] - ZC) * .965),
                 (b - .02, .4 + (q[1] - .4) * .965, ZC + (q[0] - ZC) * .965), (a + .02, .4 + (q[1] - .4) * .965, ZC + (q[0] - ZC) * .965)][::-1] for p, q in zip(prof, prof[1:])])
    for i in range(10):
        x = X0 + (X1 - X0) * i / 9
        pipe("MetalDk", [(x, p[1] * 1.012, ZC + (p[0] - ZC) * 1.012) for p in prof], .11, 6)
    for s in (-1, 1):
        bx("ConcreteDk", X1 - X0, .6, .5, (X0 + X1) / 2, 0, ZC + s * R)
    poly("Olive", [[(X0 + .1, p[1], p[0]) for p in prof] + [(X0 + .1, 0, ZC - R), (X0 + .1, 0, ZC + R)][::1]])
    poly("Olive", [[(X1 - .1, y, z) for z, y in prof if y > 4.55][::1] + [(X1 - .1, 4.5, ZC - 5.3), (X1 - .1, 4.5, ZC + 5.3)]])
    bx("MetalDk", .4, .3, 12.4, X1 + .12, 4.4, ZC)
    for s in (-1, 1):
        for k in range(2):
            zc = ZC + s * (4.35 - k * .55)
            bx("OliveDk" if k else "Olive", .12, 4.2, 2.5, X1 + .22 + k * .14, .25, zc)
            for q in (-.8, 0, .8):
                bx("MetalDk", .06, 4.1, .08, X1 + .3 + k * .14, .3, zc + q)
    bx("Black", .05, 4.2, 9, X1 - 4.5, .25, ZC)           # dark back wall so the opening reads as deep
    for x in (4, 10, 16):
        cyl("Metal", .35, .55, x, 6.75, ZC, 14)
        cyl("MetalDk", .5, .16, x, 7.3, ZC, 14, .25)
    for z in (-3.4, 3.4):
        window(X0 + .1, 1.4, ZC + z, 2, 1.4, -1, "x", mull=2)
    bx("Glow", .14, .16, .5, X1 + .35, 5.2, ZC)
    # control tower
    x, z = -8, 13
    bx("ConcreteDk", 4.6, .35, 4.6, x, 0, z)
    sq = lambda r: [(-r, -r), (r, -r), (r, r), (-r, r)]  # noqa: E731
    B.slab("Concrete", sq(1.95), sq(1.6), 0, 6.6, .05, 1).location = g(x, 0, z)
    for y in (2.0, 4.0):
        window(x, y, z + 1.95 - y * .053, .7, 1.1, 1, "z", mull=0)
        window(x + 1.95 - y * .053, y, z, .7, 1.1, 1, "x", mull=0)
        window(x - 1.95 + y * .053, y, z, .7, 1.1, -1, "x", mull=0)
    door(x, z + 1.95, "RoofGrey", 1.1)
    B.slab("Concrete", sq(1.62), sq(2.7), 6.3, 6.95, .03, 1).location = g(x, 0, z)
    bx("ConcreteDk", 5.8, .18, 5.8, x, 6.95, z, .03)
    r = 2.8
    rail("Metal", [(x - r, 7.1, z - r), (x + r, 7.1, z - r), (x + r, 7.1, z + r), (x - r, 7.1, z + r), (x - r, 7.1, z - r)], .025, .9, 1.4)
    bx("Olive", 4.0, .7, 4.0, x, 7.13, z)
    B.slab("Window", sq(2.0), sq(2.35), 7.83, 9.35, 0, 1).location = g(x, 0, z)
    for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        pipe("White2", [(x + a * 2.0, 7.8, z + b * 2.0), (x + a * 2.37, 9.4, z + b * 2.37)], .07, 5)
    for q in (-.7, .7):
        for s in (-1, 1):
            pipe("White2", [(x + q, 7.8, z + s * 2.02), (x + q * 1.15, 9.4, z + s * 2.37)], .04, 4)
            pipe("White2", [(x + s * 2.02, 7.8, z + q), (x + s * 2.37, 9.4, z + q * 1.15)], .04, 4)
    bx("RoofGrey", 5.3, .28, 5.3, x, 9.38, z, .05)
    aircon(x - 1.2, 9.66, z - 1.0, 1.2, .6, .9)
    pipe("Metal", [(x, 9.6, z), (x, 12.7, z)], .06, 6)
    for y in (10.6, 11.3, 12.0):
        pipe("Metal", [(x - .6, y, z), (x + .6, y, z)], .025, 4)
    B.lathe("GlowRed", [(.16, 0), (.16, .14), (.09, .26), (0, .28)], g(x, 12.7, z), "z", 10)
    B.lathe("Dish", [(0, 0), (.3, .05), (.5, .18), (.48, .2), (.28, .08), (0, .03)], g(x + 1.5, 10.2, z + 1.2), None, 16, rot=(1.1, 0, .3))
    pipe("MetalDk", [(x + 1.5, 9.6, z + 1.1), (x + 1.5, 10.2, z + 1.15)], .04, 5)
    # windsock: banded cone on a hinged ring
    pipe("Metal", [(-14, 0, -8), (-14, 6.1, -8)], .07, 8)
    for k in range(5):
        a, b = k / 5, (k + 1) / 5
        p = [(-14, 5.85 - .55 * t * t, -7.8 + 2.6 * t) for t in (a, b)]
        B.tube("Hazard" if k % 2 == 0 else "White2", [(g(*p[0]), .42 - .2 * a), (g(*p[1]), .42 - .2 * b)], 12)
    # fire cabinet, chocks and barrels by the hangar
    bx("Red", .9, 1.2, .5, 20.6, .22, 8.0, .03)
    for i in range(4):
        cyl("OliveDk" if i % 2 else "Metal", .3, .88, -.6 + (i % 2) * .66, .22, 7.4 + (i // 2) * .66, 14)


def sil():
    bx("Concrete", 16, .6, 16, 0, 0, 0, .12)
    for q in (-4, 4):
        bx("ConcreteDk", .05, .605, 16, q, 0, 0)
        bx("ConcreteDk", 16, .605, .05, 0, 0, q)
    # raised collar, closed double door with ribs, hinges and locking bolts
    B.lathe("ConcreteDk", [(0, 0), (4.5, 0), (4.35, .55), (3.75, .8), (3.75, .55), (0, .55)], g(0, .6, 0), "z", 48)
    B.lathe("MetalDk", [(0, 0), (3.72, 0), (3.72, .32), (3.5, .42), (0, .5)], g(0, 1.0, 0), "z", 48)
    bx("Black", .09, .06, 7.0, 0, 1.47, 0)
    for s in (-1, 1):
        for k in (1.0, 2.1, 3.0):
            L = 2 * math.sqrt(3.45 ** 2 - k * k)
            bx("Metal", .2, .16, L, s * k, 1.4, 0, .03)
        for z in (-1.7, 1.7):
            bx("Metal", 1.1, .4, .7, s * 3.75, 1.15, z, .06)
            pipe("Steel", [(s * 3.9, 1.55, z - .5), (s * 3.9, 1.55, z + .5)], .13, 10)
    for i in range(24):
        a = i * math.tau / 24
        cyl("Steel", .09, .1, 4.05 * math.cos(a), 1.22, 4.05 * math.sin(a), 6)
    # hazard border: slanted blocks
    for s in (-1, 1):
        for i in range(15):
            for ax in (0, 1):
                c = -6.9 + i * .93
                f = [(c, s * 7.65), (c + .46, s * 7.65), (c + .76, s * 7.15), (c + .3, s * 7.15)]
                poly("Hazard", [[(p[0], .612, p[1]) if ax == 0 else (p[1], .612, p[0]) for p in f]])
    # vent stacks, pipes, control hut
    for x, z in ((-6, -6), (-6, 6), (6, -6)):
        cyl("Metal", .42, 1.7, x, .6, z, 16)
        cyl("MetalDk", .62, .18, x, 2.35, z, 16, .3)
        for i in range(4):
            cyl("MetalDk", .45, .05, x, 1.75 + i * .13, z, 16)
        bx("ConcreteDk", 1.2, .15, 1.2, x, .6, z, .03)
    pipe("Metal", [(-6, .85, -5.5), (-6, .85, 5.5)], .1, 8)
    pipe("Metal", [(-5.5, .85, -6), (5.5, .85, -6)], .1, 8)
    bx("Olive", 2.2, 2.5, 2.2, 5.7, .6, 5.7, .05)
    bx("RoofGreen", 2.6, .18, 2.6, 5.7, 3.1, 5.7, .04)
    bx("Door", .9, 1.95, .08, 5.7, .62, 6.82)
    bx("Glow", .3, .13, .14, 5.7, 2.75, 6.88)
    window(4.6, 1.7, 5.7, .8, .7, -1, "x", mull=0)
    pipe("Metal", [(6.3, 3.2, 5.0), (6.3, 5.4, 5.0)], .03, 5)
    B.lathe("GlowRed", [(.1, 0), (.1, .1), (0, .18)], g(6.3, 5.4, 5.0), "z", 8)
    fence(-9, 9, -9, 9, 2.1, gate=0)
    lamp(-8.2, 8.2, 4.6)
    lamp(8.2, -8.2, 4.6, -1)


def rad():
    flat(0, 0, 6, 5, 3.6, "White2", "RoofGrey", 1, 2, "RoofGrey")
    door(0, 2.5, "RoofGrey", 1.2)
    aircon(-2.0, 3.65, -1.4, 1.3, .7, .9)
    # lattice mast on the roof
    y0, y1 = 3.6, 10.6
    leg = lambda q, y: q * (1.05 - .55 * (y - y0) / (y1 - y0))  # noqa: E731
    for a in (-1, 1):
        for b in (-1, 1):
            pipe("Metal", [(leg(a, y0), y0, leg(b, y0)), (leg(a, y1), y1, leg(b, y1))], .07, 6)
            bx("ConcreteDk", .4, .2, .4, leg(a, y0), y0, leg(b, y0))
    lv = [y0 + (y1 - y0) * i / 5 for i in range(6)]
    for i, y in enumerate(lv):
        c = [(leg(a, y), y, leg(b, y)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        if i:
            pipe("Metal", c + c[:1], .035, 4)
        if i < 5:
            t = [(leg(a, lv[i + 1]), lv[i + 1], leg(b, lv[i + 1])) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            for k in range(4):
                pipe("Metal", [c[k], t[(k + 1) % 4]], .025, 4)
                pipe("Metal", [c[(k + 1) % 4], t[k]], .025, 4)
    cyl("MetalDk", .75, .2, 0, 10.55, 0, 20)
    ladder(0, 3.7, 10.5, .85, 0, 1)
    # turning head: pedestal, yoke, ribbed dish and feed (Dish* materials turn around the mast)
    cyl("DishArm", .5, .55, 0, 10.75, 0, 18)
    tilt = 0.55
    M = Matrix.Translation(g(0, 12.4, .35)) @ Matrix.Rotation(math.pi / 2 - tilt, 4, "X")
    R, D = 3.9, 1.15
    prof = [(0, .0)] + [(R * k / 9, D * (k / 9) ** 2) for k in range(1, 10)]
    o = B.lathe("Dish", prof + [(R * 1.012, D + .02), (R * 1.0, D - .1)] + [(R * k / 9, D * (k / 9) ** 2 - .1) for k in range(8, 0, -1)] + [(0, -.1)], (0, 0, 0), "z", 40)
    o.matrix_world = M
    for i in range(12):
        a = i * math.tau / 12
        o = B.tube("DishArm", [((R * f * math.cos(a), R * f * math.sin(a), D * f * f - .16 - .25 * (1 - f)), .045) for f in (.12, .45, .75, .98)], 5)
        o.matrix_world = M
    o = B.lathe("DishArm", [(R * .55, D * .3 - .32), (R * .55 + .06, D * .3 - .26), (R * .55, D * .3 - .2), (R * .55 - .06, D * .3 - .26), (R * .55, D * .3 - .32)], (0, 0, 0), "z", 32)
    o.matrix_world = M
    o = B.lathe("DishArm", [(0, -.75), (.55, -.7), (.6, -.3), (.35, -.1), (0, -.1)], (0, 0, 0), "z", 18)
    o.matrix_world = M
    for i in range(3):
        a = i * math.tau / 3 + .5
        o = B.tube("DishArm", [((R * .8 * math.cos(a), R * .8 * math.sin(a), D * .64), .04), ((.14 * math.cos(a), .14 * math.sin(a), 2.55), .035)], 5)
        o.matrix_world = M
    o = B.lathe("DishArm", [(0, 2.35), (.24, 2.4), (.2, 2.75), (0, 2.8)], (0, 0, 0), "z", 14)
    o.matrix_world = M
    for s in (-1, 1):
        pipe("DishArm", [(s * .42, 11.2, 0), (s * .55, 12.0, -.1), (s * .4, 12.35, .05)], .13, 8)
    # ground kit: generator, cable tray, guard rail
    bx("OliveDk", 2.0, 1.3, 1.1, -4.6, .15, -1, .06)
    bx("ConcreteDk", 2.4, .15, 1.5, -4.6, 0, -1)
    for i in range(5):
        bx("Black", .05, .7, .03, -5.2 + i * .15, .45, -.44)
    pipe("Black", [(-3.6, .4, -1), (-3.0, .4, -1)], .08, 6)
    lamp(4.4, 2.6, 4.2, -1)


def pat():
    bx("Pave", 19.6, .06, 15.5, 0, 0, .2)
    for x in (-5, 5):  # two launcher trailers
        bx("OliveDk", 2.4, .35, 7.2, x, .75, 0, .04)
        for z in (-2.6, -1.5, 2.4):
            for s in (-1, 1):
                B.lathe("Tyre", [(.3, -.18), (.5, -.15), (.5, .15), (.3, .18)], g(x + s * 1.2, .5, z), "x", 18)
                B.lathe("Olive", [(.29, -.16), (.29, .16), (.1, .2), (0, .2)] if s > 0 else [(0, -.2), (.1, -.2), (.29, -.16), (.29, .16)], g(x + s * 1.2, .5, z), "x", 12)
        for z in (-3.2, 3.2):  # outriggers
            for s in (-1, 1):
                pipe("MetalDk", [(x + s * 1.1, .9, z), (x + s * 2.1, .75, z), (x + s * 2.1, .1, z)], .1, 6)
                cyl("MetalDk", .32, .08, x + s * 2.1, .06, z, 12)
        cyl("Olive", 1.05, .3, x, 1.1, -.6, 24)
        bx("Olive", 1.9, .55, 2.2, x, 1.35, -1.0, .05)
        # raised box of four plain closed canisters
        t = .6
        c = Vector((x, 0, 0))
        cs, sn = math.cos(t), math.sin(t)
        P = lambda a, u, v: (x + a, 2.0 + u * sn + v * cs, -1.9 + u * cs - v * sn)  # noqa: E731
        for a in (-.72, .72):
            for v in (.68, 2.06):
                q = P(a, 2.5, v)
                bx("Olive", 1.32, 1.28, 5.0, q[0], q[1] - .64, q[2], .05, 0, -t)
                for u in (.35, 1.75, 3.2, 4.65):
                    q = P(a, u, v)
                    bx("OliveDk", 1.4, 1.36, .14, q[0], q[1] - .68, q[2], 0, 0, -t)
                q = P(a, 5.02, v)
                bx("Black", 1.05, 1.02, .05, q[0], q[1] - .51, q[2], 0, 0, -t)
        for s in (-1, 1):  # lifting rams
            a, b = (x + s * .75, 1.5, .6), P(s * .75, 3.4, 0)
            m = tuple((a[k] + b[k]) / 2 for k in range(3))
            pipe("OliveDk", [a, m], .12, 8)
            pipe("Steel", [m, b], .075, 8)
        bx("Metal", .8, .7, .7, x, 1.1, 3.0, .03)
    # control cabin on a frame, generator, flat plain radar face
    bx("OliveDk", 3, 2.3, 2.4, 0, .45, -7, .06)
    for i in range(6):
        bx("Olive", .08, 2.2, .05, -1.25 + i * .5, .5, -5.79)
    bx("Door", .8, 1.8, .06, .75, .5, -5.77)
    window(-.6, 1.5, -5.8, .8, .6, 1, mull=0)
    for q in (-1.2, 1.2):
        bx("Black", .25, .45, 2.4, q, 0, -7)
    aircon(-.6, 2.75, -7, 1.1, .5, .8)
    pipe("MetalDk", [(1.2, 2.7, -7.8), (1.2, 5.2, -7.8)], .03, 5)
    bx("Olive", 2.2, 1.3, 1.5, -6.8, .2, -6.6, .06)
    for i in range(6):
        bx("Black", .06, .8, .03, -7.5 + i * .16, .45, -5.84)
    pipe("Black", [(-5.7, .5, -6.6), (-3.5, .08, -6.2), (-1.5, .3, -6.6)], .06, 6)
    bx("OliveDk", 1.9, .7, 1.7, 6.8, .1, -6.6, .05)
    pipe("MetalDk", [(6.8, .8, -6.7), (6.8, 1.6, -6.7)], .16, 8)
    bx("Olive", 2.3, 1.9, .3, 6.8, 1.5, -6.5, .05, 0, -.25)
    bx("Metal", 1.9, 1.5, .06, 6.8, 1.72, -6.31, 0, 0, -.25)
    # camouflage net sagging between poles, open over the launch boxes
    for x in (-9, 0, 9):
        for z in (-8.4, -4.4):
            pipe("Wood", [(x, 0, z), (x, 4.0 + (.4 if x == 0 else 0), z)], .07, 6)
    nx, nz = 24, 6
    H = lambda i, j: (3.6 + (.45 if abs(i - nx / 2) < 1 else 0) + .55 * abs(math.cos(math.pi * i / nx * 2)) * 1.0 - .35 * math.sin(math.pi * j / nz) + .12 * math.sin(i * 2.7 + j * 4.1))  # noqa: E731
    V = lambda i, j: (-9.4 + 18.8 * i / nx, H(i, j), -8.8 + 4.8 * j / nz)  # noqa: E731
    for k, m in enumerate(("Camo", "OliveDk", "TankGreen")):
        fs = [[V(i, j), V(i + 1, j), V(i + 1, j + 1), V(i, j + 1)] for i in range(nx) for j in range(nz) if (i * 7 + j * 5 + (i * j) % 3) % 3 == k and (i * 5 + j * 3) % 11]
        poly(m, fs + [[(p[0], p[1] - .05, p[2]) for p in f][::-1] for f in fs])
    sandbags(0, 0, 9.3, -1.0, 1.0, 3)
    for s in (-1, 1):  # short walls where the hitboxes of BaseModels.lua have their side bags
        sandbags(0, 0, 9.5, s * 1.44 - .14, s * 1.44 + .14, 3)


def dep():
    bx("ConcreteDk", 18.4, .12, 13.6, 0, 0, 0)
    for s in (-1, 1):  # low spill wall
        bx("Concrete", 18.4, .6, .25, 0, 0, s * 6.8, .03)
        bx("Concrete", .25, .6, 13.6, s * 9.1, 0, 0, .03)
    for i, (x, z) in enumerate(((-6, -4), (0, -4), (6, -4), (-6, 4), (0, 4), (6, 4))):
        m = "Tank" if z < 0 else "TankGreen"
        cyl("Concrete", 2.55, .25, x, .1, z, 36)
        B.lathe(m, [(0, 0), (2.35, 0), (2.35, 4.55), (2.2, 4.75), (1.2, 5.2), (0, 5.35)], g(x, .3, z), "z", 30)
        for y in (1.4, 2.6, 3.8):
            B.lathe("Metal", [(2.34, 0), (2.39, .02), (2.39, .08), (2.34, .1)], g(x, y, z), "z", 24)
        B.lathe("Hazard", [(2.345, 0), (2.365, 0), (2.365, .3), (2.345, .3)], g(x, 4.35, z), "z", 30)
        r = 2.15
        ring = [(x + r * math.cos(a), 4.95, z + r * math.sin(a)) for a in [k * math.tau / 10 for k in range(11)]]
        for h in (.45, .85):
            pipe("Metal", [(p[0], p[1] + h, p[2]) for p in ring], .025, 4)
        for p in ring[:-1]:
            pipe("Metal", [p, (p[0], p[1] + .85, p[2])], .025, 4)
        cyl("Metal", .3, .25, x + .5, 5.45, z, 12)
        s = -1 if z < 0 else 1
        ladder(x + (.9 if i % 3 else -.9), .3, 5.6, z - s * 2.36, 0, 1)
        # outlet with a valve wheel, down to the main pipe
        pipe("Metal", [(x, .8, z - s * 2.2), (x, .8, z - s * 3.4)], .14, 8)
        B.lathe("Red", [(.2, 0), (.24, .02), (.24, .05), (.2, .07)], g(x, 1.12, z - s * 2.95), "z", 14)
        pipe("MetalDk", [(x, .8, z - s * 2.95), (x, 1.15, z - s * 2.95)], .04, 5)
    for z in (-.35, .35):
        pipe("Metal", [(-8, .8, z), (8, .8, z)], .16, 10)
        for x in (-7.5, -3, 3, 7.5):
            bx("ConcreteDk", .3, .64, .3, x, .1, z)
    # overhead pipe bridge to the loading bay
    for x in (-8, 8):
        for z in (0, 7.6):
            pipe("MetalDk", [(x, .1, z), (x, 3.2, z)], .1, 6)
    for x in (-8, 8):
        pipe("Metal", [(x, .8, 0), (x, 3.3, 0), (x, 3.3, 7.6)], .11, 8)
    pipe("Metal", [(-8, 3.3, 7.6), (8, 3.3, 7.6)], .11, 8)
    for x in (-3.3, 4.7):
        pipe("Metal", [(x, 3.3, 7.6), (x, 3.3, 9.4)], .08, 6)
        pipe("Black", [(x, 3.3, 9.4), (x, 2.9, 9.6)], .07, 6)
    bx("Pave", 18, .12, 5.6, 0, 0, 10)
    for q in (-9, 0, 9):
        bx("Hazard", .1, .13, 5.4, q * .985, 0, 10)
    truck(-4, 10, math.pi / 2, "Tank", True)
    truck(4, 10, math.pi / 2, "OliveDk")


def lab():
    flat(0, 0, 16, 10, 6, "White2", "RoofGrey", 2, 6, "Navy")
    # glazed entrance hall
    bx("Navy", 5.2, .3, 2.2, 0, 3.05, 5.6, .04)
    bx("Concrete", 5.6, .14, 2.8, 0, 0, 5.9, .03)
    for s in (-1, 1):
        pipe("White2", [(s * 2.3, .1, 6.5), (s * 2.3, 3.1, 6.5)], .09, 10)
    bx("Window", 3.6, 2.5, .1, 0, .14, 5.08)
    for q in (-1.8, -.9, 0, .9, 1.8):
        bx("White2", .09, 2.6, .16, q, .14, 5.1)
    bx("White2", 3.7, .09, .16, 0, 2.2, 5.1)
    bx("White2", 3.7, .1, .16, 0, 2.66, 5.1)
    bx("Glow", 2.4, .05, .3, 0, 3.0, 5.7)
    # observatory dome with a shutter slot
    cyl("White2", 3.1, .95, 4, 6.0, 0, 40)
    B.lathe("Navy", [(3.08, 0), (3.2, .03), (3.2, .2), (3.08, .23)], g(4, 6.75, 0), "z", 40)
    B.lathe("Dish", [(3.05 * math.cos(a), 3.05 * math.sin(a)) for a in [i * math.pi / 2 / 9 for i in range(9)]] + [(0, 3.05)], g(4, 6.95, 0), "z", 40)
    for w, m, k in ((1.15, "White2", 1.02), (.72, "Black", 1.035)):
        arc = [(k * 3.05 * math.cos(a), k * 3.05 * math.sin(a)) for a in [math.radians(8 + i * 9.6) for i in range(10)]]
        poly(m, [[(4 - w / 2, 6.95 + p[1], p[0]), (4 + w / 2, 6.95 + p[1], p[0]), (4 + w / 2, 6.95 + q[1], q[0]), (4 - w / 2, 6.95 + q[1], q[0])] for p, q in zip(arc, arc[1:])]
             + [[(4 + s * w / 2, 6.95 + p[1], p[0]), (4 + s * w / 2, 6.95 + q[1], q[0]), (4 + s * w / 2, 6.95 + q[1] * .95, q[0] * .95), (4 + s * w / 2, 6.95 + p[1] * .95, p[0] * .95)] for p, q in zip(arc, arc[1:]) for s in (-1, 1)])
    # roof kit: solar rows, air handling, ducts, aerial mast
    for r in range(3):
        z = -3 + r * 2.3
        bx("Solar", 5.4, .07, 1.5, -4.2, 6.5, z, 0, 0, .45)
        for q in range(7):
            bx("Metal", .04, .08, 1.52, -6.9 + q * .9, 6.503, z, 0, 0, .45)
        for q in (-6.4, -2.0):
            pipe("MetalDk", [(q, 6.05, z - .5), (q, 6.85, z - .5)], .04, 5)
    aircon(-.6, 6.06, -3.5, 1.7, 1.0, 1.4)
    pipe("Metal", [(-.4, 6.5, -2.8), (-.4, 6.9, -2.0), (-.4, 6.9, .5), (-.4, 6.0, 1.2)], .22, 10)
    pipe("Metal", [(-7, 6, -4.3), (-7, 11, -4.3)], .05, 6)
    for y in (8.5, 9.4, 10.3):
        pipe("Metal", [(-7.5, y, -4.3), (-6.5, y, -4.3)], .02, 4)
    B.lathe("GlowRed", [(.14, 0), (.14, .12), (0, .24)], g(-7, 11, -4.3), "z", 10)
    for x in (-5.4, 5.4):  # planters
        bx("Concrete", 3.0, .5, .8, x, 0, 5.75, .04)
        for q in (-1, -.35, .35, 1):
            B.lathe("Camo", [(0, -.35), (.33, -.2), (.4, 0), (.28, .25), (0, .36)], g(x + q, .75, 5.75), "z", 9)


BASE = {"bar": bar, "air": air, "sil": sil, "rad": rad, "pat": pat, "dep": dep, "lab": lab}
B.UNITS.update(BASE)

if __name__ == "__main__":
    out = os.path.abspath(sys.argv[1])
    os.makedirs(out, exist_ok=True)
    for n in sys.argv[2:] or BASE:
        t = B.build(n)
        B.bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "base_" + n + ".blend"))
        B.bpy.ops.export_scene.gltf(filepath=os.path.join(out, "base_" + n + ".glb"), export_format="GLB")
        print("BASE", n, sum(t.values()), "triangles")

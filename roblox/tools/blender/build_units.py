#!/usr/bin/env python3
"""Detailed military base units for both games, built in Blender.

    pip install bpy
    python3 roblox/tools/blender/build_units.py OUTDIR [tank soldier helicopter jet]

Writes per unit: <unit>.blend (source), <unit>.glb and <unit>.fbx. Metres, +X is the front, feet / tracks on the ground.
Everything that shares a material is joined into one mesh. No insignia, no roof machine gun (same content rules as
export_mil.py). To put the models into the games run export_units.py, which writes data/mil/*.glb (web) and
Shared/BaseUnits/Mesh_*.lua (Roblox).
"""
import math
import os
import sys

import bpy  # first: the pip bpy module provides bmesh and mathutils
import bmesh
from mathutils import Matrix, Vector

COL = {  # name: (sRGB hex, roughness, metallic)
    "Paint": ("6f7a4c", 0.62, 0.0), "PaintDark": ("4c5636", 0.7, 0.0), "Steel": ("6c7075", 0.42, 0.7),
    "Rubber": ("24262a", 0.85, 0.0), "Track": ("3b3a38", 0.6, 0.45), "Glass": ("27485c", 0.12, 0.1),
    "Lamp": ("fff1c4", 0.2, 0.0), "TailLamp": ("a52a22", 0.3, 0.0), "Canvas": ("9a875f", 0.92, 0.0),
    "Uniform": ("66704a", 0.9, 0.0), "Vest": ("474f36", 0.85, 0.0), "Skin": ("c98f6b", 0.6, 0.0),
    "JetGrey": ("9aa3ad", 0.5, 0.0), "JetDark": ("6b737d", 0.55, 0.0), "Canopy": ("2b5570", 0.1, 0.1),
    "Rotor": ("2f3338", 0.6, 0.0), "TailRotor": ("2f3338", 0.6, 0.0), "White": ("e8ebee", 0.6, 0.0),
    "Boot": ("3a2d22", 0.7, 0.0), "Gear": ("2a2d30", 0.5, 0.2),
}


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    h, rough, metal = COL[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    c = tuple(lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4)) + (1,)
    b.inputs["Base Color"].default_value = c
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    m.diffuse_color = c
    return m


def add(bm, m, bevel=0.0, seg=1, smooth=True, M=None):
    """Finish a bmesh into an object: weld, bevel sharp edges, smooth with sharp-edge split."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel:
        es = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(28)]
        bmesh.ops.bevel(bm, geom=es, offset=bevel, segments=seg, affect="EDGES", profile=0.5, clamp_overlap=True)
    if M is not None:
        bm.transform(M)
        if M.determinant() < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = smooth
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(50):
            e.smooth = False
    me = bpy.data.meshes.new("m")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat(m))
    o = bpy.data.objects.new(m, me)
    bpy.context.collection.objects.link(o)
    return o


def TR(loc=(0, 0, 0), rot=(0, 0, 0)):
    return Matrix.Translation(loc) @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")


def box(m, size, loc, rot=(0, 0, 0), bevel=0.02, seg=1, taper=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        if taper and v.co.z > 0:
            v.co.x *= taper[0]
            v.co.y *= taper[1]
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    return add(bm, m, bevel, seg, M=TR(loc, rot))


def prism(m, pts, y0, y1, bevel=0.03, seg=1):
    """Side profile (x, z) extruded across the width."""
    bm = bmesh.new()
    a = [bm.verts.new((x, y0, z)) for x, z in pts]
    b = [bm.verts.new((x, y1, z)) for x, z in pts]
    bm.faces.new(a)
    bm.faces.new(b)
    n = len(pts)
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    return add(bm, m, bevel, seg)


def slab(m, low, high, z0, z1, bevel=0.03, seg=1):
    """Plan outline (x, y) at z0 lofted to another outline with the same point count at z1."""
    bm = bmesh.new()
    a = [bm.verts.new((x, y, z0)) for x, y in low]
    b = [bm.verts.new((x, y, z1)) for x, y in high]
    bm.faces.new(a)
    bm.faces.new(b)
    n = len(a)
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    return add(bm, m, bevel, seg)


AX = {"x": (0, math.pi / 2, 0), "y": (-math.pi / 2, 0, 0), "z": (0, 0, 0)}


def lathe(m, prof, loc, axis="z", n=20, rot=None):
    """Profile (radius, height) turned round an axis."""
    bm = bmesh.new()
    rings = []
    for r, z in prof:
        if r < 1e-6:
            rings.append([bm.verts.new((0, 0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z)) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            k = (i + 1) % n
            q = [a[i % len(a)], a[k % len(a)], b[k % len(b)], b[i % len(b)]]
            q = list(dict.fromkeys(q))
            if len(q) > 2:
                bm.faces.new(q)
    for r in (rings[0], rings[-1]):
        if len(r) > 1:
            bm.faces.new(r)
    return add(bm, m, M=TR(loc, rot or AX[axis]))


def tube(m, path, n=10, up=(0, 0, 1), closed_ends=True):
    """Loft of ellipses along path: [(x, y, z), side radius, up radius]."""
    bm = bmesh.new()
    P = [Vector(p[0]) for p in path]
    rings = []
    for i, p in enumerate(path):
        t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
        u = Vector(up)
        if abs(t.dot(u)) > 0.95:
            u = Vector((1, 0, 0))
        s = t.cross(u).normalized()
        w = s.cross(t).normalized()
        r2 = p[2] if len(p) > 2 else p[1]
        rings.append([bm.verts.new(P[i] + s * p[1] * math.cos(2 * math.pi * k / n) + w * r2 * math.sin(2 * math.pi * k / n)) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if closed_ends:
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
    return add(bm, m)


# ------------------------------------------------------------------------------------------------ tank
def tank():
    # lower hull between the tracks, then the wide upper hull with a sloped glacis
    prism("PaintDark", [(-2.25, .55), (-2.05, .36), (1.75, .36), (2.3, .72), (2.1, 1.0), (-2.3, 1.0)], -.98, .98)
    prism("Paint", [(-2.38, 1.0), (-2.38, 1.42), (-2.2, 1.5), (.95, 1.5), (2.42, 1.08), (2.42, .98), (2.2, .92)], -1.5, 1.5, .035, 2)
    # wheel stations, x and radius: idler, six road wheels, sprocket
    R, ZW = .33, .42
    wheels = [-1.52 + .62 * i for i in range(6)]
    fr, bk = (2.02, .66, .27), (-2.08, .66, .28)
    for s in (-1, 1):
        yc = s * 1.29
        for x in wheels:
            for dy in (-.13, .13):
                lathe("Rubber", [(R - .06, -.075), (R, -.06), (R, .06), (R - .06, .075)], (x, yc + dy, ZW), "y", 16)
            f = s * .16
            lathe("Paint", [(.27, 0), (.25, .055 * s), (.13, .03 * s), (.12, .09 * s), (.06, .11 * s), (0, .11 * s)], (x, yc + f + .04 * s, ZW), None, 18, rot=(-math.pi / 2 * 1, 0, 0) if s > 0 else (-math.pi / 2, 0, 0))
        for x, z, r in (fr, bk):
            lathe("PaintDark", [(r - .05, -.17), (r, -.13), (r, .13), (r - .05, .17), (.12, .2), (0, .2)], (x, yc, z), "y", 18)
        # track centre line: straight runs and arcs round the end wheels, then evenly spaced links
        th = .05
        pts = []
        lo, hi = ZW - R - th / 2, .98
        a0 = (fr[0], fr[1], fr[2] + th / 2)
        b0 = (bk[0], bk[1], bk[2] + th / 2)
        pts += [(x, lo) for x in (wheels[0], 0, wheels[-1])]
        pts += [(a0[0] + a0[2] * math.cos(t), a0[1] + a0[2] * math.sin(t)) for t in [math.radians(d) for d in range(-50, 91, 14)]]
        pts += [(1.0, .925), (0, .915), (-1.0, .925)]
        pts += [(b0[0] + b0[2] * math.cos(t), b0[1] + b0[2] * math.sin(t)) for t in [math.radians(d) for d in range(90, 231, 14)]]
        L = [0]
        for p, q in zip(pts, pts[1:] + pts[:1]):
            L.append(L[-1] + math.dist(p, q))
        N = 60
        cyc = pts + pts[:1]
        for i in range(N):
            d = L[-1] * i / N
            k = next(j for j in range(len(L) - 1) if L[j + 1] >= d - 1e-9)
            f = (d - L[k]) / max(1e-9, L[k + 1] - L[k])
            x, z = (cyc[k][j] + (cyc[k + 1][j] - cyc[k][j]) * f for j in (0, 1))
            an = math.atan2(cyc[k + 1][1] - cyc[k][1], cyc[k + 1][0] - cyc[k][0])
            box("Track", (L[-1] / N * .86, .5, th), (x, yc, z), (0, -an, 0), 0)
            nx, nz = math.sin(an), -math.cos(an)
            box("Track", (.035, .44, .03), (x + nx * .035, yc, z + nz * .035), (0, -an, 0), 0)
        # side skirts: separate panels with a stepped lower edge and bolts
        xs = [-2.3, -1.5, -.7, .1, .9, 1.7]
        for i in range(5):
            w = xs[i + 1] - xs[i] - .025
            box("Paint" if i % 2 else "PaintDark", (w, .05, .46), (xs[i] + w / 2, s * 1.585, 1.0 - .0), (0, 0, 0), .014)
            for bx in (.12, w - .12):
                lathe("Steel", [(.03, 0), (.03, .02), (0, .026)], (xs[i] + bx, s * 1.608, 1.14), None, 6, rot=(-s * math.pi / 2, 0, 0))
        box("Paint", (.62, .5, .04), (2.12, s * 1.32, 1.1), (0, .28, 0), .012)          # front mudguard
        box("Rubber", (.03, .48, .26), (2.43, s * 1.32, .9), (0, -.12, 0), .006)          # mud flap
        box("Rubber", (.03, .48, .3), (-2.42, s * 1.32, .86), (0, .08, 0), .006)
        # headlights in a guard, tail lights
        lathe("PaintDark", [(.05, -.1), (.1, -.04), (.105, .05), (.09, .05)], (1.98, s * 1.05, 1.36), "x", 16)
        lathe("Lamp", [(.088, .03), (.06, .055), (0, .065)], (1.98, s * 1.05, 1.36), "x", 16)
        tube("Steel", [((2.02, s * .9, 1.17), .012), ((2.08, s * .9, 1.45), .012), ((2.08, s * 1.05, 1.5), .012), ((2.08, s * 1.2, 1.45), .012), ((2.02, s * 1.2, 1.17), .012)], 6)
        box("TailLamp", (.03, .16, .07), (-2.4, s * 1.2, 1.3), bevel=.008)
        # tow hooks front and rear
        for x, z in ((2.3, .72), (-2.3, .74)):
            box("Steel", (.14, .05, .13), (x, s * .62, z), bevel=.015)
        # tow cable along the hull, clamped
        tube("Steel", [((-1.95, s * 1.28, 1.53), .02), ((-.9, s * 1.33, 1.535), .02), ((.1, s * 1.3, 1.535), .02), ((.85, s * 1.22, 1.53), .02)], 6)
    # glacis: driver hatch, periscopes, splash strip, spare track links
    box("PaintDark", (.62, .7, .05), (1.02, .0, 1.505), (0, .1, 0), .02)
    for y in (-.2, 0, .2):
        box("Glass", (.05, .14, .07), (1.4, y, 1.42), (0, .28, 0), .008)
        box("PaintDark", (.09, .17, .03), (1.375, y, 1.475), (0, .28, 0), .006)
    prism("Paint", [(1.55, 1.3), (1.6, 1.4), (1.63, 1.4), (1.63, 1.29)], -.85, .85, .004)
    for y in (-.36, -.12, .12, .36):
        box("Track", (.2, .21, .05), (1.95, y, 1.235), (0, .28, 0), .012)
    # engine deck: louvres, grilles, exhausts, stowage
    box("PaintDark", (1.0, 1.5, .04), (-1.75, 0, 1.51), bevel=.012)
    for i in range(9):
        box("Gear", (.05, 1.3, .035), (-2.15 + i * .1, 0, 1.54), (0, .5, 0), .004)
    for s in (-1, 1):
        lathe("Gear", [(.09, -.2), (.1, -.18), (.1, .16), (.075, .18), (.06, .1)], (-2.42, s * .62, 1.2), None, 14, rot=(0, -math.pi / 2, 0))
    box("PaintDark", (.7, .3, .26), (-1.9, 1.28, 1.63), bevel=.02)
    box("Steel", (.06, .02, .08), (-1.75, 1.44, 1.66), bevel=.004)
    for i in range(3):  # jerrycans
        box("PaintDark", (.14, .3, .36), (-2.0 + i * .17, -1.28, 1.69), bevel=.03, seg=2)
        box("Gear", (.05, .16, .03), (-2.0 + i * .17, -1.28, 1.885), bevel=.008)

    # turret: faceted wedge front, bustle at the back
    low = [(.95, .42), (.95, -.42), (.35, -1.12), (-.95, -1.12), (-1.3, -.85), (-1.3, .85), (-.95, 1.12), (.35, 1.12)]
    mid = [(1.18, .4), (1.18, -.4), (.42, -1.22), (-1.0, -1.22), (-1.42, -.92), (-1.42, .92), (-1.0, 1.22), (.42, 1.22)]
    top = [(.62, .36), (.62, -.36), (.18, -.86), (-.95, -.9), (-1.3, -.72), (-1.3, .72), (-.95, .9), (.18, .86)]
    lathe("PaintDark", [(1.0, 0), (1.0, .08)], (-.2, 0, 1.49), "z", 32)
    slab("Paint", low, mid, 1.56, 1.78, .025, 1)
    slab("Paint", mid, top, 1.78, 2.22, .03, 2)
    # mantlet and gun: sleeve sections, bore evacuator, plain muzzle collar
    box("PaintDark", (.42, .62, .4), (1.12, 0, 1.87), bevel=.07, seg=2)
    lathe("PaintDark", [(.17, 0), (.15, .22), (.105, .26)], (1.3, 0, 1.87), "x", 20)
    lathe("Paint", [(.095, .2), (.092, .85), (.098, .86), (.098, .9), (.088, .91), (.125, .97), (.125, 1.32), (.085, 1.38), (.078, 1.95), (.1, 1.97), (.1, 2.12), (.065, 2.13), (.065, 1.95), (0, 1.95)], (1.3, 0, 1.87), "x", 20)
    for d in (.42, .66, 1.6, 1.78):
        lathe("PaintDark", [(.09, 0), (.104, .005), (.104, .03), (.09, .035)], (1.3 + d, 0, 1.87), "x", 20)
    # roof: commander cupola with vision blocks, loader hatch, gunner sight, vents
    cx, cy = -.35, -.42
    lathe("Paint", [(.36, 0), (.35, .13), (.31, .15), (.27, .15)], (cx, cy, 2.21), "z", 24)
    lathe("PaintDark", [(.28, .14), (.28, .18), (.22, .21), (0, .22)], (cx, cy, 2.21), "z", 24)
    for i in range(8):
        a = i * math.pi / 4 + .2
        box("Glass", (.03, .13, .065), (cx + .35 * math.cos(a), cy + .35 * math.sin(a), 2.29), (0, 0, a), .006)
    lathe("PaintDark", [(.27, 0), (.27, .04), (.23, .06), (0, .065)], (-.35, .45, 2.215), "z", 22)
    tube("Steel", [((-.45, .4, 2.27), .012), ((-.45, .4, 2.32), .012), ((-.45, .52, 2.32), .012), ((-.45, .52, 2.27), .012)], 6)
    box("PaintDark", (.3, .3, .26), (.22, -.46, 2.33), bevel=.03, seg=2)
    box("Glass", (.02, .22, .15), (.375, -.46, 2.35), bevel=.006)
    lathe("PaintDark", [(.1, 0), (.1, .22), (.13, .24), (.13, .4), (.09, .44), (0, .45)], (.05, .5, 2.2), "z", 16)
    box("Glass", (.02, .12, .09), (.18, .5, 2.53), bevel=.006)
    lathe("PaintDark", [(.12, 0), (.12, .05), (.09, .08), (0, .085)], (-.95, 0, 2.215), "z", 14)
    # stowage rack round the bustle with rolled canvas and packs
    for z in (1.86, 2.02, 2.18):
        tube("Steel", [((-1.05, -1.14, z), .014), ((-1.35, -1.12, z), .014), ((-1.8, -.86, z), .014), ((-1.8, .86, z), .014), ((-1.35, 1.12, z), .014), ((-1.05, 1.14, z), .014)], 6)
    for y in (-.86, -.43, 0, .43, .86):
        tube("Steel", [((-1.8, y, 1.84), .012), ((-1.8, y, 2.2), .012)], 6)
    box("Steel", (.36, 1.7, .02), (-1.6, 0, 1.84), bevel=0)
    tube("Canvas", [((-1.6, -.78, 1.98), .1), ((-1.6, -.74, 1.98), .13), ((-1.6, -.1, 1.985), .135), ((-1.6, -.06, 1.98), .1)], 14)
    box("Canvas", (.28, .4, .3), (-1.6, .22, 2.0), bevel=.06, seg=2)
    box("PaintDark", (.28, .34, .26), (-1.6, .64, 1.98), bevel=.05, seg=2)
    for s in (-1, 1):  # side stowage boxes and lifting eyes
        box("PaintDark", (.6, .13, .22), (-.55, s * 1.2, 1.93), (s * -.0, 0, 0), .02)
        for x in (.4, -.9):
            tube("Steel", [((x - .05, s * .8, 2.2), .014), ((x - .04, s * .8, 2.27), .014), ((x + .04, s * .8, 2.27), .014), ((x + .05, s * .8, 2.2), .014)], 6)
    for y, h in ((.72, 1.05), (-.72, .85)):  # aerials
        lathe("Gear", [(.035, 0), (.035, .08), (.014, .1), (.006, h), (0, h)], (-1.15, y, 2.2), "z", 8)


# --------------------------------------------------------------------------------------------- soldier
def soldier():
    for s in (-1, 1):
        x0 = .05 * s  # small stride
        # boots: sole, foot, shaft, laces
        tube("Gear", [((x0 - .108, s * .125, .016), .034, .015), ((x0 - .085, s * .125, .016), .053, .016), ((x0 + .0, s * .125, .016), .05, .016), ((x0 + .09, s * .125, .016), .06, .016), ((x0 + .15, s * .125, .016), .05, .016), ((x0 + .188, s * .125, .016), .024, .014)], 12)
        tube("Boot", [((x0 - .1, s * .125, .075), .042, .04), ((x0 - .06, s * .125, .085), .052, .058), ((x0 + .05, s * .125, .08), .052, .052), ((x0 + .13, s * .125, .065), .052, .036), ((x0 + .175, s * .125, .052), .036, .022)], 12)
        tube("Boot", [((x0 - .035, s * .125, .08), .054, .06), ((x0 - .03, s * .124, .17), .05, .056), ((x0 - .03, s * .122, .26), .06, .066), ((x0 - .03, s * .122, .275), .054, .06)], 12)
        for i in range(4):
            box("Gear", (.012, .06, .01), (x0 + .035 - i * .006, s * .124, .135 + i * .033), (0, -.3, 0), 0)
        # trousers bloused over the boot, knee pad, thigh pocket
        kx = x0 + .03
        tube("Uniform", [((x0 - .03, s * .122, .24), .058, .062), ((x0 - .03, s * .122, .27), .078, .084), ((x0 - .02, s * .12, .36), .076, .084), ((kx, s * .115, .49), .068, .074), ((kx, s * .112, .56), .074, .08), ((x0 * .6 + .01, s * .105, .72), .088, .1), ((x0 * .2, s * .09, .86), .098, .118), ((0, s * .075, .94), .1, .125)], 14)
        tube("Vest", [((kx + .062, s * .115, .445), .035, .012), ((kx + .078, s * .115, .465), .055, .02), ((kx + .083, s * .114, .53), .058, .022), ((kx + .075, s * .113, .575), .035, .012)], 10, up=(1, 0, 0))
        box("Uniform", (.14, .035, .17), (x0 * .6, s * .197, .69), (s * .06, 0, 0), .014, 2)
        box("Uniform", (.146, .02, .05), (x0 * .6, s * .211, .755), (s * .06, 0, 0), .006)
    # torso (wider than deep), collar, belt
    ty = (0, 1, 0)
    tube("Uniform", [((0, 0, .88), .105, .155), ((0, 0, .96), .118, .168), ((0, 0, 1.06), .108, .155), ((0, 0, 1.2), .118, .172), ((0, 0, 1.34), .122, .19), ((-.005, 0, 1.44), .1, .165), ((-.008, 0, 1.49), .07, .095), ((-.005, 0, 1.52), .06, .068)], 18, up=ty)
    tube("Gear", [((0, 0, .965), .124, .175), ((0, 0, 1.01), .122, .172)], 18, up=ty)
    # plate carrier: front and back plates, side straps, shoulder straps
    box("Vest", (.055, .3, .34), (.128, 0, 1.235), (0, -.03, 0), .022, 2, taper=(.9, .78))
    box("Vest", (.055, .3, .36), (-.13, 0, 1.235), (0, .03, 0), .022, 2, taper=(.9, .8))
    tube("Vest", [((0, 0, 1.08), .128, .178), ((0, 0, 1.2), .13, .184)], 18, up=ty)
    for s in (-1, 1):
        tube("Vest", [((.13, s * .1, 1.38), .035, .012), ((.075, s * .11, 1.462), .036, .014), ((-.02, s * .115, 1.488), .038, .014), ((-.1, s * .11, 1.45), .036, .014), ((-.14, s * .1, 1.38), .035, .012)], 8)
    for i in range(3):  # pouches
        box("Vest", (.05, .078, .13), (.17, -.088 + i * .088, 1.125), bevel=.012, seg=2)
        box("PaintDark", (.056, .082, .035), (.171, -.088 + i * .088, 1.18), bevel=.008)
    box("Vest", (.035, .11, .06), (.165, .055, 1.265), bevel=.01)                    # admin pouch
    box("Gear", (.04, .05, .11), (.158, -.1, 1.3), bevel=.01)                         # radio
    lathe("Gear", [(.006, 0), (.004, .16), (0, .16)], (.158, -.115, 1.35), "z", 6)
    for s in (-1, 1):
        box("Vest", (.1, .05, .12), (-.02, s * .2, 1.0), bevel=.016, seg=2)
    # backpack with lid, side pockets, bed roll
    box("Canvas", (.17, .31, .38), (-.24, 0, 1.23), bevel=.045, seg=2, taper=(.85, .92))
    box("PaintDark", (.19, .32, .09), (-.238, 0, 1.425), bevel=.03, seg=2)
    box("PaintDark", (.06, .2, .17), (-.335, 0, 1.15), bevel=.02, seg=2)
    for s in (-1, 1):
        box("PaintDark", (.12, .05, .2), (-.24, s * .17, 1.15), bevel=.018, seg=2)
        box("Gear", (.012, .022, .3), (-.325, s * .1, 1.27), bevel=0)
    tube("PaintDark", [((-.25, -.2, 1.0), .05), ((-.25, -.19, 1.0), .062), ((-.25, .19, 1.0), .062), ((-.25, .2, 1.0), .05)], 12)
    # neck and head
    tube("Skin", [((0, 0, 1.49), .052, .054), ((.008, 0, 1.58), .05, .052)], 14, up=ty)
    tube("Skin", [((.03, 0, 1.545), .03, .028), ((.026, 0, 1.56), .062, .048), ((.018, 0, 1.6), .082, .064), ((.012, 0, 1.65), .09, .073), ((.006, 0, 1.7), .092, .076), ((0, 0, 1.75), .078, .066)], 16, up=ty)
    prism("Skin", [(.095, 1.655), (.122, 1.622), (.118, 1.612), (.095, 1.608)], -.012, .012, .004)
    for s in (-1, 1):
        box("Skin", (.03, .014, .05), (.0, s * .077, 1.635), bevel=.006)
        box("Gear", (.008, .02, .009), (.1, s * .031, 1.652), bevel=.002)            # eyes
        box("Boot", (.01, .032, .007), (.101, s * .031, 1.671), (s * .1, 0, 0), .002)
    box("Boot", (.006, .036, .006), (.1, 0, 1.585), bevel=.002)
    # helmet: shell with ear cut-outs, rim, rail, goggles on the brow, chin strap
    bm = bmesh.new()
    NU, NV = 24, 7
    rows = []
    for j in range(NV):
        ph = j / (NV - 1)
        row = []
        for i in range(NU):
            a = 2 * math.pi * i / NU
            c = math.cos(a)
            zlow = 1.69 if c > .35 else (1.60 if c < -.35 else 1.625)
            e = math.sin(ph * math.pi / 2)
            k = math.cos(ph * math.pi / 2)
            f = 1.0 + .05 * (1 - ph) ** 3
            row.append(bm.verts.new((-.004 + .122 * k * f * c, .1 * k * f * math.sin(a), zlow + (1.8 - zlow) * e)))
        rows.append(row)
    for a, b in zip(rows, rows[1:]):
        for i in range(NU):
            bm.faces.new((a[i], a[(i + 1) % NU], b[(i + 1) % NU], b[i]))
    add(bm, "Vest")
    for s in (-1, 1):
        box("Gear", (.09, .012, .022), (-.01, s * .1, 1.685), bevel=.004)
        tube("Gear", [((.03, s * .086, 1.65), .006), ((.05, s * .07, 1.585), .006), ((.05, s * .03, 1.547), .006), ((.05, 0, 1.543), .006)], 6)
    tube("Gear", [((.075, -.085, 1.735), .012, .024), ((.112, -.045, 1.74), .014, .03), ((.122, 0, 1.74), .014, .026), ((.112, .045, 1.74), .014, .03), ((.075, .085, 1.735), .012, .024)], 8)
    for s in (-1, 1):
        box("Glass", (.012, .055, .036), (.124, s * .034, 1.742), (0, -.15, s * .3), .008, 2)
    box("Gear", (.012, .035, .035), (.108, 0, 1.775), (0, -.6, 0), .004)
    # arms and gloves: right hand on the grip, left hand under the fore-end (rifle held low across the chest)
    rh = Vector((.25, -.13, 1.08))
    q = Vector((.2, .8, .45)).to_track_quat("X", "Z")
    M = Matrix.Translation(rh) @ q.to_matrix().to_4x4() @ Matrix.Translation((.07, 0, .065))  # grip in the right hand
    lh = M @ Vector((.2, 0, -.035))
    for s, el, h in ((-1, Vector((.0, -.3, 1.13)), rh), (1, Vector((.1, .31, 1.13)), lh)):
        sh = Vector((-.005, s * .19, 1.4))
        tube("Uniform", [(sh + Vector((0, -s * .05, .035)), .05, .06), (sh, .068, .072), (sh.lerp(el, .4), .062, .064), (sh.lerp(el, .85), .054, .056), (el.lerp(h, .08), .054, .055), (el.lerp(h, .4), .05, .05), (el.lerp(h, .74), .042, .042)], 12)
        tube("Vest", [(el.lerp(sh, .16), .058, .06), (el.lerp(h, .02), .064, .066), (el.lerp(h, .2), .056, .058)], 12)
        d = (h - el).normalized()
        tube("Gear", [(el.lerp(h, .7), .044, .044), (el.lerp(h, .8), .036, .036), (h - d * .02, .042, .036), (h + d * .035, .04, .034), (h + d * .06, .024, .02)], 10)
    # plain rifle, built along +X then laid across the chest from right hip to left shoulder
    before = set(bpy.data.objects)
    box("Gear", (.24, .036, .062), (0, 0, 0), bevel=.007)
    box("Gear", (.2, .042, .046), (.21, 0, .008), bevel=.01)
    lathe("Gear", [(.0095, .3), (.0095, .47), (.014, .475), (.014, .53), (0, .53)], (0, 0, .01), "x", 10)
    box("Gear", (.09, .02, .03), (-.155, 0, -.002), bevel=.004)
    prism("Gear", [(-.18, .028), (-.33, .03), (-.33, -.075), (-.29, -.075), (-.19, -.022)], -.017, .017, .006)
    prism("Gear", [(-.075, -.025), (-.03, -.025), (-.06, -.125), (-.1, -.115)], -.014, .014, .006)
    box("Gear", (.1, .026, .04), (.0, 0, .055), bevel=.008)
    for o in set(bpy.data.objects) - before:
        o.data.transform(M)
    tube("Gear", [(tuple(M @ Vector((-.3, 0, 0))), .004, .014), ((.02, -.2, 1.25), .004, .014), ((.0, -.12, 1.475), .004, .014), ((-.05, .02, 1.5), .004, .014), ((.03, .13, 1.47), .004, .014), (tuple(M @ Vector((.27, 0, 0))), .004, .014)], 6)


# ------------------------------------------------------------------------------------------ helicopter
def mirror(fn):
    for s in (-1, 1):
        fn(s)


def wing(m, root, tip, t0, t1, bevel=0.0):
    """Flat-sided wing between two chords: root / tip = [(x, y, z) leading, (x, y, z) trailing], thickness t0 / t1.
    The section is a six-point diamond so the edges are sharp."""
    bm = bmesh.new()
    rings = []
    for (a, b), t in ((root, t0), (tip, t1)):
        a, b = Vector(a), Vector(b)
        span = (Vector(tip[0]) - Vector(root[0]))
        n = (b - a).cross(span).normalized()
        p, q = a.lerp(b, .3), a.lerp(b, .72)
        rings.append([bm.verts.new(v) for v in (a, p + n * t / 2, q + n * t / 2, b, q - n * t / 2, p - n * t / 2)])
    r0, r1 = rings
    bm.faces.new(r0)
    bm.faces.new(r1)
    for i in range(6):
        k = (i + 1) % 6
        bm.faces.new((r0[i], r0[k], r1[k], r1[i]))
    return add(bm, m, bevel)


def curve(secs, xs):
    """Smooth sections at the given x positions (cubic Hermite through secs, which run front to back)."""
    P = sorted(secs)
    tan = []
    for i in range(len(P)):
        a, b = P[max(i - 1, 0)], P[min(i + 1, len(P) - 1)]
        tan.append([(b[k] - a[k]) / (b[0] - a[0]) for k in range(1, 4)])
    out = []
    for x in xs:
        i = next(j for j in range(len(P) - 1) if x <= P[j + 1][0] + 1e-9)
        a, b, h = P[i], P[i + 1], P[i + 1][0] - P[i][0]
        t = (x - a[0]) / h
        v = [(2 * t ** 3 - 3 * t ** 2 + 1) * a[k] + (t ** 3 - 2 * t ** 2 + t) * h * tan[i][k - 1] + (3 * t ** 2 - 2 * t ** 3) * b[k] + (t ** 3 - t ** 2) * h * tan[i + 1][k - 1] for k in range(1, 4)]
        out.append((x, *v))
    return out


def loft(m, secs, n=20, p=2.4, glass=None):
    """Body along X from superellipse sections (x, z centre, half width, half height). glass(x, degrees) picks the faces
    that become a separate Canopy mesh, so windows follow the body exactly."""
    if glass:
        for want in (False, True):
            _loft("Canopy" if want else m, secs, n, p, lambda x, d: glass(x, d) == want, not want)
        return
    return _loft(m, secs, n, p, lambda x, d: True, True)


def _loft(m, secs, n, p, keep, caps):
    bm = bmesh.new()
    rings = []
    for x, z, w, h in secs:
        ring = []
        for k in range(n):
            t = 2 * math.pi * (k + .5) / n
            c, s = math.cos(t), math.sin(t)
            ring.append(bm.verts.new((x, w * math.copysign(abs(c) ** (2 / p), c), z + h * math.copysign(abs(s) ** (2 / p), s))))
        rings.append(ring)
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        for k in range(n):
            if keep((secs[i][0] + secs[i + 1][0]) / 2, 360 * (k + 1) / n % 360):
                bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if caps:
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    return add(bm, m)


def helicopter():
    # cabin, engine housing, tail boom
    body = [(2.5, 1.0, .06, .06), (2.36, 1.03, .36, .27), (2.0, 1.1, .64, .46), (1.45, 1.24, .82, .66), (.7, 1.34, .9, .78), (-.5, 1.35, .9, .78), (-1.15, 1.42, .74, .66), (-1.75, 1.6, .42, .42), (-2.2, 1.68, .28, .3)]

    def glass(x, d):
        d = min(d, 180 - d) if d <= 180 else 999  # both sides alike: 0 = the side, 90 = the top
        if 1.32 < x < 2.14:
            return 25 <= d <= 80          # windscreen halves with a centre post
        return .74 < x < 1.22 and 15 <= d <= 45   # front door window

    loft("Paint", curve(body, [2.5, 2.44, 2.36, 2.26, 2.14, 1.95, 1.75, 1.55, 1.32, 1.22, 1.0, .74, .3, -.1, -.5, -.85, -1.15, -1.45, -1.75, -2.0, -2.2]), 36, 2.9, glass)
    tube("Paint", [((-2.1, 0, 1.68), .27, .29), ((-3.0, 0, 1.75), .2, .22), ((-4.2, 0, 1.84), .14, .155)], 16)
    loft("PaintDark", [(.95, 2.08, .22, .08), (.8, 2.14, .42, .17), (.2, 2.2, .5, .24), (-.8, 2.17, .48, .24), (-1.5, 2.05, .3, .16)], 18, 3)
    box("PaintDark", (2.6, 1.3, .1), (.1, 0, .6), bevel=.03)
    def side(s):
        box("PaintDark", (1.2, .05, 1.02), (.08, s * .895, 1.33), bevel=.02)             # sliding door
        box("Canopy", (.46, .03, .4), (.36, s * .925, 1.55), bevel=.05, seg=2)
        box("Canopy", (.46, .03, .4), (-.2, s * .925, 1.55), bevel=.05, seg=2)
        box("Steel", (.16, .03, .03), (.58, s * .93, 1.26), bevel=.006)
        box("Steel", (2.3, .025, .035), (-.35, s * .91, 1.87), bevel=.005)               # door rail
        # engine intake and exhaust
        lathe("Gear", [(.15, -.03), (.17, .06), (.12, .07), (.1, -.02)], (.82, s * .3, 2.2), "x", 16)
        tube("Steel", [((-1.05, s * .3, 2.2), .13), ((-1.35, s * .42, 2.24), .13), ((-1.55, s * .55, 2.26), .125)], 14)
        tube("Gear", [((-1.5, s * .52, 2.255), .1), ((-1.56, s * .555, 2.262), .1)], 14)
        # skids with cross tubes and step
        tube("Gear", [((1.95, s * .98, .32), .035), ((1.75, s * .98, .14), .042), ((1.45, s * .98, .06), .045), ((-1.35, s * .98, .06), .045), ((-1.5, s * .98, .07), .035)], 10)
        for x in (.95, -.75):
            tube("Gear", [((x, s * .35, .62), .04), ((x, s * .72, .5), .04), ((x, s * .93, .24), .036), ((x, s * .98, .07), .036)], 8)
        box("Gear", (.42, .16, .03), (1.05, s * .97, .42), bevel=.008)
        # stabiliser with end plates
        wing("Paint", [(-3.25, s * .1, 1.76), (-3.68, s * .1, 1.76)], [(-3.38, s * .92, 1.76), (-3.68, s * .92, 1.76)], .06, .04)
        wing("PaintDark", [(-3.3, s * .92, 1.55), (-3.72, s * .92, 1.55)], [(-3.45, s * .92, 2.05), (-3.76, s * .92, 2.05)], .035, .025)
        lathe("Lamp" if s > 0 else "TailLamp", [(.035, 0), (.03, .03), (0, .04)], (-3.5, s * .94, 1.72), "z", 8)
    mirror(side)
    # nose sensor, landing light, tail fin, bumper
    lathe("Gear", [(.1, 0), (.14, .05), (.14, .14), (.09, .2), (0, .22)], (1.95, 0, .72), None, 16, rot=(math.pi, 0, 0))
    lathe("Lamp", [(.075, 0), (.05, .02), (0, .03)], (2.36, 0, .93), "x", 14)
    lathe("PaintDark", [(.03, 0), (.02, .35), (0, .36)], (2.35, .18, 1.02), "x", 8)
    wing("Paint", [(-3.85, 0, 1.8), (-4.45, 0, 1.8)], [(-4.42, 0, 2.72), (-4.8, 0, 2.72)], .13, .07)
    wing("Paint", [(-4.0, 0, 1.8), (-4.4, 0, 1.8)], [(-4.35, 0, 1.3), (-4.6, 0, 1.3)], .1, .05)
    tube("Gear", [((-4.45, 0, 1.33), .018), ((-4.62, 0, 1.12), .018), ((-4.8, 0, 1.1), .018)], 6)
    lathe("TailLamp", [(.05, 0), (.045, .05), (0, .07)], (-.9, 0, 2.4), "z", 10)
    tube("Gear", [((-2.3, 0, 1.97), .01), ((-2.35, 0, 2.3), .006)], 6)
    # mast and swash plate
    lathe("Steel", [(.14, 0), (.14, .06), (.07, .08), (.07, .36)], (.0, 0, 2.4), "z", 14)
    lathe("Steel", [(.17, 0), (.17, .04), (.08, .05)], (.0, 0, 2.55), "z", 14)
    lathe("Steel", [(.09, -.12), (.09, .02), (.05, .05)], (-4.52, 0, 2.3), "y", 12)
    # main rotor (4 blades) and tail rotor: separate meshes that the games can turn round their own centre
    lathe("Rotor", [(.0, -.06), (.15, -.06), (.17, 0), (.15, .06), (.07, .1), (0, .11)], (0, 0, 2.76), "z", 16)
    for i in range(4):
        M = Matrix.Translation((0, 0, 2.76)) @ Matrix.Rotation(i * math.pi / 2 + .5, 4, "Z")
        o = box("Rotor", (.5, .09, .05), (.35, 0, 0), bevel=.012)
        o.data.transform(M)
        o = wing("Rotor", [(.55, .12, .0), (.55, -.14, .012)], [(3.4, .12, -.05), (3.4, -.14, -.035)], .035, .02)
        o.data.transform(M)
    lathe("TailRotor", [(.0, -.03), (.06, -.03), (.06, .03), (0, .05)], (-4.52, .16, 2.3), None, 12, rot=(-math.pi / 2, 0, 0))
    for i in range(4):
        M = Matrix.Translation((-4.52, .16, 2.3)) @ Matrix.Rotation(i * math.pi / 2 + .4, 4, "Y")
        o = wing("TailRotor", [(.05, .0, .05), (.05, .012, -.05)], [(.55, .0, .045), (.55, .012, -.045)], .02, .012)
        o.data.transform(M)


# ------------------------------------------------------------------------------------------------- jet
def jet():
    Z = 1.5
    # fuselage: pointed nose, cockpit hump, flat rear between the engines
    loft("JetGrey", [(5.55, Z - .08, .26, .24), (4.9, Z - .05, .4, .38), (4.0, Z, .52, .52), (3.0, Z + .05, .6, .62), (1.6, Z + .08, .66, .62), (0, Z + .04, .72, .5), (-2.2, Z, .74, .4), (-4.2, Z, .6, .28), (-5.0, Z, .3, .12)], 24, 2.5)
    loft("JetDark", [(6.9, Z - .13, .015, .015), (6.6, Z - .125, .085, .08), (6.1, Z - .105, .18, .165), (5.55, Z - .08, .26, .24)], 24, 2.2)
    tube("Steel", [((6.85, 0, Z - .13), .014), ((7.15, 0, Z - .13), .008)], 6)
    # canopy with frame
    loft("Canopy", [(4.35, Z + .4, .1, .06), (4.05, Z + .5, .27, .2), (3.5, Z + .6, .36, .34), (2.9, Z + .64, .37, .38), (2.3, Z + .62, .3, .3), (1.75, Z + .58, .12, .14)], 20, 2)
    tube("JetGrey", [((3.62, -.37, Z + .55), .025), ((3.6, -.27, Z + .83), .025), ((3.58, 0, Z + .955), .025), ((3.6, .27, Z + .83), .025), ((3.62, .37, Z + .55), .025)], 6)
    loft("JetGrey", [(2.35, Z + .58, .2, .22), (1.4, Z + .55, .3, .25), (0, Z + .42, .3, .16), (-1.6, Z + .34, .2, .06)], 16, 2.2)   # spine
    def side(s):
        # intake box running back to the engine
        prism("JetGrey", [(2.55, Z - .5), (2.2, Z + .34), (-.6, Z + .36), (-3.0, Z + .3), (-3.0, Z - .42), (.6, Z - .56)], s * .56, s * 1.18, .06, 2)
        prism("Gear", [(2.52, Z - .4), (2.24, Z + .26), (2.1, Z + .26), (2.3, Z - .4)], s * .64, s * 1.1, .01)
        lathe("JetGrey", [(.44, 0), (.46, .9), (.43, 1.9), (.4, 2.2)], (-2.6, s * .72, Z - .04), None, 20, rot=(0, -math.pi / 2, 0))
        lathe("Steel", [(.4, 0), (.39, .3), (.33, .68), (.29, .68), (.33, .2), (0, .15)], (-4.75, s * .72, Z - .04), None, 20, rot=(0, -math.pi / 2, 0))
        for i in range(3):
            lathe("Gear", [(.4 - .02 * i, 0), (.408 - .022 * i, .015), (.4 - .022 * i, .03)], (-4.9 - .16 * i, s * .72, Z - .04), None, 20, rot=(0, -math.pi / 2, 0))
        # leading edge extension, main wing with flap and aileron, tip rail
        wing("JetGrey", [(3.1, s * .5, Z + .2), (.2, s * .5, Z + .2)], [(1.3, s * 1.35, Z + .14), (.2, s * 1.35, Z + .14)], .1, .1)
        wing("JetGrey", [(1.45, s * 1.05, Z + .15), (-2.1, s * 1.05, Z + .15)], [(-1.0, s * 4.25, Z + .05), (-2.1, s * 4.25, Z + .05)], .2, .07)
        wing("JetDark", [(-1.93, s * 1.25, Z + .15), (-2.45, s * 1.25, Z + .13)], [(-1.98, s * 2.7, Z + .1), (-2.45, s * 2.7, Z + .08)], .09, .07)
        wing("JetDark", [(-1.98, s * 2.78, Z + .1), (-2.4, s * 2.78, Z + .08)], [(-2.0, s * 4.1, Z + .055), (-2.35, s * 4.1, Z + .04)], .07, .05)
        tube("JetDark", [((-.75, s * 4.3, Z + .05), .025), ((-.95, s * 4.3, Z + .05), .05), ((-2.3, s * 4.3, Z + .05), .05), ((-2.4, s * 4.3, Z + .05), .03)], 10)
        lathe("TailLamp" if s > 0 else "Lamp", [(.035, 0), (.03, .03), (0, .045)], (-1.4, s * 4.3, Z + .095), "z", 8)
        # drop tank on a pylon
        prism("JetDark", [(.35, Z + .06), (-1.1, Z + .06), (-.95, Z - .22), (.1, Z - .22)], s * 2.3 - .04, s * 2.3 + .04, .012)
        tube("JetGrey", [((1.35, s * 2.3, Z - .45), .02), ((1.05, s * 2.3, Z - .45), .12), ((.5, s * 2.3, Z - .45), .22), ((-.7, s * 2.3, Z - .45), .23), ((-1.4, s * 2.3, Z - .45), .14), ((-1.75, s * 2.3, Z - .45), .03)], 14)
        # tailplane and canted fin with rudder
        wing("JetGrey", [(-3.4, s * 1.05, Z), (-4.9, s * 1.05, Z)], [(-4.75, s * 2.7, Z - .03), (-5.45, s * 2.7, Z - .03)], .11, .05)
        wing("JetGrey", [(-2.5, s * .92, Z + .32), (-4.2, s * .92, Z + .32)], [(-4.1, s * 1.42, Z + 1.95), (-4.72, s * 1.42, Z + 1.95)], .13, .06)
        wing("JetDark", [(-4.1, s * .97, Z + .5), (-4.52, s * .97, Z + .5)], [(-4.6, s * 1.34, Z + 1.7), (-4.9, s * 1.34, Z + 1.7)], .06, .04)
        # main landing gear
        tube("White", [((-.75, s * .95, Z - .4), .06), ((-.85, s * 1.18, .42), .05)], 10)
        tube("White", [((-.2, s * .95, Z - .42), .03), ((-.82, s * 1.12, .7), .03)], 8)
        lathe("Rubber", [(.22, -.1), (.33, -.075), (.33, .075), (.22, .1)], (-.85, s * 1.28, .33), "y", 20)
        lathe("White", [(.2, -.105), (.2, .105), (.07, .13), (0, .13)], (-.85, s * 1.28, .33), "y", 14)
        box("JetGrey", (1.0, .03, .42), (-.6, s * .74, Z - .72), (s * -.12, 0, 0), .01)
        box("JetDark", (.5, .012, .3), (.7, s * 1.185, Z - .05), bevel=0)
    mirror(side)
    # nose gear with two wheels and landing light
    tube("White", [((3.35, 0, Z - .5), .055), ((3.45, 0, .27), .045)], 10)
    tube("White", [((2.75, 0, Z - .5), .028), ((3.42, 0, .6), .028)], 8)
    for s in (-1, 1):
        lathe("Rubber", [(.15, -.055), (.24, -.04), (.24, .04), (.15, .055)], (3.45, s * .13, .24), "y", 18)
        lathe("White", [(.14, -.058), (.14, .058), (0, .06)], (3.45, s * .13, .24), "y", 12)
        box("JetGrey", (.9, .025, .32), (3.0, s * .27, Z - .72), (s * -.1, 0, 0), .008)
    lathe("Lamp", [(.06, 0), (.04, .02), (0, .025)], (3.5, 0, .78), "x", 12)
    # pilot seat and helmet under the glass are not visible: left out. Aerial and spine light
    prism("JetDark", [(.9, Z + .74), (.72, Z + 1.0), (.6, Z + 1.0), (.55, Z + .72)], -.015, .015, 0)


UNITS = {"tank": tank, "soldier": soldier, "helicopter": helicopter, "jet": jet}


def build(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    UNITS[name]()
    by = {}
    for o in list(bpy.data.objects):
        by.setdefault(o.data.materials[0].name, []).append(o)
    for k, obs in by.items():  # one mesh per material
        bpy.ops.object.select_all(action="DESELECT")
        for o in obs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        if len(obs) > 1:
            bpy.ops.object.join()
        bpy.context.object.name = name + "_" + k
    tri = {}
    for o in bpy.data.objects:
        o.data.calc_loop_triangles()
        tri[o.name] = len(o.data.loop_triangles)
    return tri


if __name__ == "__main__":
    out = os.path.abspath(sys.argv[1])
    os.makedirs(out, exist_ok=True)
    for n in sys.argv[2:] or UNITS:
        t = build(n)
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, n + ".blend"))
        bpy.ops.export_scene.gltf(filepath=os.path.join(out, n + ".glb"), export_format="GLB")
        bpy.ops.export_scene.fbx(filepath=os.path.join(out, n + ".fbx"))
        print("UNIT", n, sum(t.values()), "triangles", len(t), "meshes", t)

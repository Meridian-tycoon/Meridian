#!/usr/bin/env python3
"""Builds the base units with build_units.py and writes them into both games.

    pip install bpy zstandard
    python3 roblox/tools/blender/export_units.py            # all four units
    python3 roblox/tools/blender/export_units.py tank jet   # some of them
    python3 roblox/tools/blender/export_units.py city       # the street view (build_city.py, Roblox only)
    python3 roblox/tools/blender/export_units.py rooms      # the walk-in rooms (build_rooms.py, Roblox only)
    python3 roblox/tools/blender/export_units.py decor      # the president's office decor (build_decor.py, Roblox only)
    python3 roblox/tools/blender/export_units.py store      # the supermarket's goods and fixtures (build_store.py, Roblox only)
    python3 roblox/tools/blender/export_units.py globe      # planes and ships over the globe (build_globe.py, Roblox only)
    python3 roblox/tools/blender/export_units.py base       # everything on the military base (build_base.py, Roblox only)

Web:    data/mil/<unit>.glb, one mesh per material (parts/military-units.js loads them).
Roblox: roblox/src/shared/BaseUnits/Mesh_<unit>.lua, read by Shared/UnitMesh.lua, which turns them into MeshParts at run
        time (EditableMesh), so nothing has to be uploaded as an asset. The box = {...} footprint in
        BaseUnits/<unit>.lua is updated too; its part list stays as the low graphics / fallback model.

Mesh data (little endian, then zstd, then base64), per piece: positions as u16 x3 over the piece's box, normals as two
octahedral bytes, vertices in order of first use, triangle corners as "newest vertex so far minus this vertex" (u16).
Every number is split into byte planes (all low bytes, then all high bytes), which packs much better.
"""
import base64
import math
import os
import re
import sys

import numpy as np
import zstandard

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import build_base  # noqa: E402  (adds the buildings to B.UNITS)
import build_city  # noqa: E402  (the same for the city streets)
import build_rooms  # noqa: E402  (and for the walk-in rooms)
import build_decor  # noqa: E402  (and for the president's decor)
import build_store  # noqa: E402  (and for the supermarket's goods and fixtures)
import build_globe  # noqa: E402  (and for the traffic over the globe)
import build_units as B  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
FILES = {"tank": "armored", "soldier": "infantry", "helicopter": "helicopter", "jet": "jet"}
# The squad stands in a row along x, shoulder to shoulder, facing the middle of the base (+z in both games).
TURN = {"soldier": -math.pi / 2}
# Materials that become a MeshPart of their own: look = Roblox reflectance; pivot = the axis it turns around (game axes).
PIECES = {
    "Canopy": {"name": "Glass", "shine": 0.25},
    "Rotor": {"name": "Rotor", "hub": (0, 2.76, 0), "axis": "y"},
    "TailRotor": {"name": "TailRotor", "hub": (-4.52, 2.3, -0.16), "axis": "z"},
}
# the base buildings: windows shine, lamps glow, and the radar dish turns around its mast
BASE_PIECES = {
    "Window": {"name": "Glass", "shine": 0.2},
    "Glow": {"name": "Glow", "neon": True},
    "GlowRed": {"name": "GlowRed", "neon": True},
    "Dish": {"name": "Dish", "only": "rad", "hub": (0, 11.3, 0), "axis": "y"},
    "DishArm": {"name": "Dish", "only": "rad", "hub": (0, 11.3, 0), "axis": "y"},
}
# Roblox only: share of each unit's triangles to keep. The whole base has to fit in the memory Roblox gives a game for
# run-time meshes (roughly 100,000 triangles, globe included), and the units are seen from walking distance.
LIGHT = {"tank": 0.5, "soldier": 0.6, "helicopter": 0.75, "jet": 0.75}
# the city: "Accent" takes the shop's colour in the game, lit windows glow
CITY_PIECES = {
    "Accent": {"name": "Accent"},
    "Lit": {"name": "Lit", "neon": True},
    "GlowRed": {"name": "GlowRed", "neon": True},
}
# the walk-in rooms: screens and lamps glow, water shines
ROOM_PIECES = {
    "Lit": {"name": "Lit", "neon": True},
    "Screen": {"name": "Screen", "neon": True},
    "Water": {"name": "Glass", "shine": 0.2},
    "Glass2": {"name": "Glass", "shine": 0.2},
}
# the globe's traffic is one Neon piece per model, which has no light and shade of its own: every face gets one of these
# steps of its colour, by how much it looks up (game axes)
SHADE = ((.55, 1.0), (.1, .8), (-.3, .62), (-2, .42))
MAXB64 = 180000  # a Roblox script source may hold 200,000 characters


def oct_encode(n):
    n = n / np.abs(n).sum(1, keepdims=True)
    x, y, z = n.T
    fx = np.where(z < 0, (1 - abs(y)) * np.where(x >= 0, 1, -1), x)
    fy = np.where(z < 0, (1 - abs(x)) * np.where(y >= 0, 1, -1), y)
    return np.round((np.stack([fx, fy], 1) * 0.5 + 0.5) * 255).astype(np.uint8)


def planes(a):
    a = a.astype("<u2")
    return (a & 255).astype(np.uint8).tobytes() + (a >> 8).astype(np.uint8).tobytes()


def pieces(turn, special=PIECES, unit=None):
    """{piece name: {info, groups: [(colour hex, corner positions, corner normals)]}} in game axes (y up)."""
    out = {}
    for o in sorted(bpy.data.objects, key=lambda o: o.name):
        mat = o.data.materials[0].name
        info = special.get(mat, {"name": "Body"})
        if info.get("only", unit) != unit:
            info = {"name": "Body"}
        me = o.data
        me.transform(turn @ o.matrix_world)
        me.calc_loop_triangles()
        li = np.array([t.loops for t in me.loop_triangles]).ravel()
        co = np.array([v.co for v in me.vertices])
        vi = np.array([lp.vertex_index for lp in me.loops])
        no = np.array([c.vector for c in me.corner_normals])
        yup = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)  # noqa: E731
        p = out.setdefault(info["name"], {"info": info, "groups": []})
        p["groups"].append((B.COL[mat][0], yup(co[vi[li]]), yup(no[li])))
    return out


def shaded(ps):
    """One Neon piece with the light from above baked into the face colours."""
    out = {}
    for p in ps.values():
        for hexc, co, no in p["groups"]:
            f = np.cross(co[1::3] - co[0::3], co[2::3] - co[0::3])
            ny = f[:, 1] / np.maximum(np.linalg.norm(f, axis=1), 1e-9) + .12 * np.sign(f[:, 0])  # and a little from the right
            for i in range(len(ny)):
                k = next(s for lim, s in SHADE if ny[i] > lim)
                c = "".join("%02x" % round(int(hexc[j:j + 2], 16) * k) for j in (0, 2, 4))
                a, b = out.setdefault(c, ([], []))
                a.append(co[i * 3:i * 3 + 3])
                b.append(no[i * 3:i * 3 + 3])
    return {"Body": {"info": {"name": "Body", "neon": True}, "groups": [(c, np.concatenate(a), np.concatenate(b)) for c, (a, b) in sorted(out.items())]}}


def lighten(ratio):
    """Fewer triangles in every object of the scene that has some to spare."""
    for o in bpy.data.objects:
        if len(o.data.polygons) > 40:
            o.modifiers.new("light", "DECIMATE").ratio = ratio
    dg = bpy.context.evaluated_depsgraph_get()
    new = [(o, bpy.data.meshes.new_from_object(o.evaluated_get(dg))) for o in bpy.data.objects]
    for o, me in new:
        o.modifiers.clear()
        o.data = me


def pack(p):
    pos = np.concatenate([g[1] for g in p["groups"]])
    lo, hi = pos.min(0), pos.max(0)
    q = np.round((pos - lo) / (hi - lo) * 65535).astype(np.uint16)
    nr = oct_encode(np.concatenate([g[2] for g in p["groups"]]))
    seen, V, N, idx, groups = {}, [], [], [], []
    at = 0
    for hexc, gp, _ in p["groups"]:
        n0 = len(idx)
        for t in range(at, at + len(gp), 3):
            if len({tuple(q[t + k]) for k in range(3)}) < 3:
                continue  # collapsed by the rounding
            for k in range(3):
                key = (tuple(q[t + k]), tuple(nr[t + k]))
                if key not in seen:
                    seen[key] = len(V)
                    V.append(key[0])
                    N.append(key[1])
                    idx.append(0)
                else:
                    idx.append(len(V) - seen[key])
        at += len(gp)
        groups.append((hexc, (len(idx) - n0) // 3))
    V, N = np.array(V), np.array(N, np.uint8)
    # neighbouring vertices are close to each other: store the step from the one before
    dv = np.diff(V.astype(np.int64), axis=0, prepend=np.zeros((1, 3), np.int64)) & 65535
    raw = b"".join(planes(dv[:, k]) for k in range(3)) + N[:, 0].tobytes() + N[:, 1].tobytes() + planes(np.array(idx))
    return raw, len(V), len(idx) // 3, lo, hi, groups


def lua(unit, ps):
    f3 = lambda v: "{ %s }" % ", ".join("%.4f" % x for x in v)  # noqa: E731
    L = ["-- Generated by roblox/tools/blender/export_units.py (shapes: build_units.py / build_base.py): do not edit.",
         "-- Read by Shared/UnitMesh.lua. Metres, y up. groups = { colour, triangles } in order.", "return {"]
    total = 0
    for name in sorted(ps):
        p = ps[name]
        raw, nv, nt, lo, hi, groups = pack(p)
        b64 = base64.b64encode(zstandard.ZstdCompressor(level=22).compress(raw)).decode()
        total += nt
        i = p["info"]
        extra = ""
        if "shine" in i:
            extra += " shine = %g," % i["shine"]
        if "neon" in i:
            extra += " neon = true,"
        if "hub" in i:
            extra += ' hub = %s, axis = "%s",' % (f3(i["hub"]), i["axis"])
        L.append('\t{ name = "%s", nv = %d, nt = %d, lo = %s, hi = %s,%s' % (name, nv, nt, f3(lo), f3(hi), extra))
        L.append("\t\tgroups = { %s }," % ", ".join('{ "%s", %d }' % g for g in groups))
        L.append('\t\tdata = "%s" },' % b64)
    L.append("}")
    s = "\n".join(L) + "\n"
    assert len(s) < MAXB64, (unit, len(s))
    return s, total


def main(units):
    base = os.path.join(ROOT, "roblox", "src", "shared", "BaseUnits")
    todo = [k for kit, all_ in ((build_base.BASE, "base"), (build_city.CITY, "city"), (build_rooms.ROOMS, "rooms"), (build_decor.DECOR, "decor"), (build_store.STORE, "store"), (build_globe.GLOBE, "globe")) for k in kit if all_ in units or k in units]
    for k in todo:
        B.build(k)
        ps = pieces(Matrix.Identity(4), ROOM_PIECES if k in build_rooms.ROOMS or k in build_decor.DECOR or k in build_store.STORE else CITY_PIECES if k in build_city.CITY else BASE_PIECES, k)
        if k in build_globe.GLOBE:
            ps = shaded(ps)
        s, tris = lua(k, ps)
        with open(os.path.join(base, "Mesh_%s.lua" % k), "w") as h:
            h.write(s)
        pts = np.concatenate([g[1] for p in ps.values() for g in p["groups"]])
        print("BASE", k, tris, "triangles", "lua", len(s), {n: sum(len(g[1]) for g in p["groups"]) // 3 for n, p in ps.items()}, pts.min(0).round(2), pts.max(0).round(2))
    for unit in [u for u in units if u in FILES]:
        f = FILES[unit]
        B.build(unit)
        turn = Matrix.Rotation(TURN.get(unit, 0), 4, "Z")
        for o in bpy.data.objects:
            o.matrix_world = turn @ o.matrix_world
        bpy.ops.export_scene.gltf(filepath=os.path.join(ROOT, "data", "mil", f + ".glb"), export_format="GLB", export_texcoords=False)
        lighten(LIGHT[unit])
        ps = pieces(Matrix.Identity(4))
        s, tris = lua(unit, ps)
        base = os.path.join(ROOT, "roblox", "src", "shared", "BaseUnits")
        with open(os.path.join(base, "Mesh_%s.lua" % f), "w") as h:
            h.write(s)
        pts = np.concatenate([g[1] for p in ps.values() for g in p["groups"]])
        lo, hi = pts.min(0), pts.max(0)
        if "Rotor" in ps:  # room for the turning blades
            r = ps["Rotor"]["groups"][0][1]
            r = float(np.hypot(r[:, 0], r[:, 2]).max())
            lo, hi = np.minimum(lo, [-r, 0, -r]), np.maximum(hi, [r, 0, r])
        p = os.path.join(base, f + ".lua")
        t = open(p).read()
        old = [float(x) for x in re.search(r"box = \{([^}]*)\}", t).group(1).split(",")]
        # the footprint covers both models; the part list has the simple model for low graphics
        box = [min(old[0], lo[0]), max(old[1], hi[0]), min(old[2], lo[2]), max(old[3], hi[2]), max(old[4], hi[1])]
        t = re.sub(r"box = \{[^}]*\}", "box = { %s }" % ", ".join("%g" % round(float(x), 3) for x in box), t, count=1)
        open(p, "w").write(t)
        print("UNIT", unit, tris, "triangles", "lua", len(s), "glb", os.path.getsize(os.path.join(ROOT, "data", "mil", f + ".glb")), "box", old, "->", [round(float(x), 3) for x in box])


if __name__ == "__main__":
    main(sys.argv[1:] or list(FILES))

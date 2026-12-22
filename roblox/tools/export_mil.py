#!/usr/bin/env python3
"""NOT RE-RUNNABLE on today's data/mil: since 2026-12-22 those GLBs are the detailed models of blender/export_units.py.
The part lists this script made earlier stay as the low graphics models.

Turn the web's military unit models (data/mil/*.glb, built in Blender by tools/mil/build_units.py) into Roblox Part lists.

Run from the repo root (plain python3 + numpy; no other libraries):
    python3 roblox/tools/export_mil.py

Writes roblox/src/shared/BaseUnits/<unit>.lua for infantry, armored, helicopter and jet (bomber and battleship are not
shown at the base on the web either; web milUnitsInto ~15752). Like roblox/tools/export_interiors/conv.py, every glTF
mesh node becomes one Part from its node transform and its mesh bounds. build_units.py only uses Blender primitives, so
each node is classified from its own vertices:
  - box (8 corners)                     -> Part (Block)
  - cylinder (two equal rings, axis +Y) -> Part (Cylinder), turned so the Roblox cylinder axis (local X) follows the mesh Y
  - cone (ring + apex)                  -> two Cylinder segments that step down towards the apex
  - sphere / ellipsoid                  -> "ball" if round, else "ell" (Block + SpecialMesh Sphere)
Colours: the GLB baseColorFactor is linear; the web turns it to sRGB at load (parts/military-units.js
convertLinearToSRGB), so the same conversion is applied here. Glass stays opaque (the web material is opaque too).
Content rules (Roblox): the infantry magazine and the armoured vehicle's roof machine gun are left out, so the only
weapon shapes are a plain rifle box and a plain gun barrel. The models have no insignia.

Output (local metres, glTF axes: +X is the unit's front, +Y up, feet on y = 0) uses the BaseView part tuple
{ w, h, d, x, y (bottom of the unrotated box), z, colour, solid, kind, rot = { rx, ry, rz } for CFrame.Angles } so
BaseView only offsets x/z. One invisible solid box ("wall") per unit is added from HITBOX so the character walks round
the unit and BaseView.Unstick has an exact box; every visible part is CanCollide = false.
"""
import json
import math
import os
import struct
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "data", "mil")
OUT = os.path.join(ROOT, "roblox", "src", "shared", "BaseUnits")
UNITS = ["infantry", "armored", "helicopter", "jet"]
SKIP = {"infantry": {"magazine"}, "armored": {"mg"}}
# invisible collision box per unit, local metres: (x0, x1, y0, y1, z0, z1); the body only (rotor blades, wings and the
# rifle stay walk-through so the character cannot get caught on a thin part)
HITBOX = {
    "infantry": (-0.2, 0.2, 0, 1.8, -0.3, 0.3),
    "armored": (-2.4, 2.8, 0, 2.7, -1.65, 1.65),
    "helicopter": (-0.8, 2.0, 0, 2.6, -0.95, 0.95),
    "jet": (-5.7, 6.9, 0, 2.0, -0.9, 0.9),
}


def glb(path):
    b = open(path, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jl])
    off = 20 + jl
    bl = struct.unpack("<I", b[off:off + 4])[0]
    return j, b[off + 8:off + 8 + bl]


def positions(j, bin_, acc_i):
    a = j["accessors"][acc_i]
    v = j["bufferViews"][a["bufferView"]]
    assert a["componentType"] == 5126 and a["type"] == "VEC3"
    start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = v.get("byteStride", 12)
    raw = np.frombuffer(bin_, dtype=np.uint8, count=stride * (a["count"] - 1) + 12, offset=start)
    out = np.zeros((a["count"], 3))
    for i in range(a["count"]):
        out[i] = np.frombuffer(raw[i * stride:i * stride + 12].tobytes(), dtype="<f4")
    return out


def qmat(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])


def euler_xyz(R):
    """rx, ry, rz with R = Rx(rx) * Ry(ry) * Rz(rz) (Roblox CFrame.Angles / fromEulerAnglesXYZ)."""
    ry = math.asin(max(-1.0, min(1.0, R[0, 2])))
    if abs(R[0, 2]) < 0.999999:
        rx = math.atan2(-R[1, 2], R[2, 2])
        rz = math.atan2(-R[0, 1], R[0, 0])
    else:  # gimbal lock: fold rz into rx
        rx = math.atan2(R[2, 1], R[1, 1])
        rz = 0.0
    return rx, ry, rz


Z90 = np.array([[0, -1, 0], [1, 0, 0], [0, 0, 1]], dtype=float)  # local X -> local Y


def srgb(c):
    c = max(0.0, min(1.0, c))
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def hexcol(f):
    return "%02x%02x%02x" % tuple(int(round(srgb(f[i]) * 255)) for i in range(3))


def r3(v):
    v = float("%.3f" % v)
    return 0.0 if v == 0 else v


def classify(P):
    """('box'|'cyl'|'cone'|'ell', info) from the mesh's local vertices."""
    U = np.unique(np.round(P, 4), axis=0)
    if len(U) == 8:
        return "box", None
    ys = np.unique(np.round(U[:, 1], 4))
    if len(ys) == 2:
        lo = U[np.abs(U[:, 1] - ys[0]) < 1e-3]
        hi = U[np.abs(U[:, 1] - ys[1]) < 1e-3]
        if len(lo) == 1 or len(hi) == 1:  # ring + apex (some exporters also add a centre vertex to the ring cap)
            return "cone", 1 if len(hi) == 1 else -1
        if len(lo) <= 2 and len(hi) > 2:
            return "cone", -1
        if len(hi) <= 2 and len(lo) > 2:
            return "cone", 1
        return "cyl", None
    if len(ys) == 3:  # a cone whose base cap has a centre vertex (y = base): apex = the level with one vertex
        cnt = [int(np.sum(np.abs(U[:, 1] - y) < 1e-3)) for y in ys]
        if cnt[-1] == 1:
            return "cone", 1
        if cnt[0] == 1:
            return "cone", -1
    return "ell", None


def tup(w, h, d, c, R, col, kind):
    """BaseView part tuple from size (part local), centre and rotation matrix."""
    rot = None
    if not np.allclose(R, np.eye(3), atol=1e-6):
        rot = [r3(a) for a in euler_xyz(R)]
    return [r3(w), r3(h), r3(d), r3(c[0]), r3(c[1] - h / 2), r3(c[2]), col, False, kind, rot]


def convert(name):
    j, bin_ = glb(os.path.join(SRC, name + ".glb"))
    mats = [hexcol(m["pbrMetallicRoughness"]["baseColorFactor"]) for m in j["materials"]]
    paint = [m["name"].startswith("paint") for m in j["materials"]]
    parts, kinds = [], {}
    for nd in j["nodes"]:
        if "mesh" not in nd or nd.get("name") in SKIP.get(name, ()):
            continue
        assert "children" not in nd, "nested nodes are not expected in build_units.py output"
        pr = j["meshes"][nd["mesh"]]["primitives"][0]
        P = positions(j, bin_, pr["attributes"]["POSITION"])
        s = np.array(nd.get("scale", [1, 1, 1]), dtype=float)
        R = qmat(nd.get("rotation", [0, 0, 0, 1]))
        t = np.array(nd.get("translation", [0, 0, 0]), dtype=float)
        mn, mx = P.min(0) * s, P.max(0) * s
        lo, hi = np.minimum(mn, mx), np.maximum(mn, mx)
        cen, size = (lo + hi) / 2, hi - lo
        col = mats[pr.get("material", 0)]
        kind, info = classify(P)
        kinds[kind] = kinds.get(kind, 0) + 1
        world = lambda v: t + R @ v  # noqa: E731
        if kind == "box":
            parts.append(tup(size[0], size[1], size[2], world(cen), R, col, None))
        elif kind == "cyl":
            parts.append(tup(size[1], min(size[0], size[2]), min(size[0], size[2]), world(cen), R @ Z90, col, "xcyl"))
        elif kind == "cone":
            L, dia = size[1], min(size[0], size[2])
            for i in range(2):  # base half, then the half towards the apex (info = +1: apex at +Y)
                f = (i + 0.5) / 2
                y = cen[1] - info * L / 2 + info * f * L
                d = dia * (1 - f) * 1.15  # a little fuller so the two steps read as one taper
                parts.append(tup(L / 2, d, d, world(np.array([cen[0], y, cen[2]])), R @ Z90, col, "xcyl"))
        else:
            if max(size) - min(size) < 1e-3 and np.allclose(R, np.eye(3)):
                parts.append(tup(size[0], size[1], size[2], world(cen), R, col, "ball"))
            else:
                parts.append(tup(size[0], size[1], size[2], world(cen), R, col, "ell"))
    hb = HITBOX[name]
    parts.append([r3(hb[1] - hb[0]), r3(hb[3] - hb[2]), r3(hb[5] - hb[4]), r3((hb[0] + hb[1]) / 2), r3(hb[2]),
                  r3((hb[4] + hb[5]) / 2), "000000", True, "wall", None])
    # footprint (x0, x1, z0, z1) and top of the visible model, from the rotated corners of every part
    x0 = z0 = math.inf
    x1 = z1 = top = -math.inf
    for p in parts[:-1]:
        w, h, d = p[0], p[1], p[2]
        c = np.array([p[3], p[4] + h / 2, p[5]])
        Rp = np.eye(3)
        if p[9]:
            rx, ry, rz = p[9]
            cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
            Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
            Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
            Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
            Rp = Rx @ Ry @ Rz
        for sxx in (-1, 1):
            for syy in (-1, 1):
                for szz in (-1, 1):
                    v = c + Rp @ np.array([sxx * w / 2, syy * h / 2, szz * d / 2])
                    x0, x1, z0, z1, top = min(x0, v[0]), max(x1, v[0]), min(z0, v[2]), max(z1, v[2]), max(top, v[1])
    os.makedirs(OUT, exist_ok=True)
    L = [
        "-- GENERATED by roblox/tools/export_mil.py from data/mil/%s.glb (web tools/mil/build_units.py). Do not edit by hand." % name,
        "-- Part tuples in local metres (+X = front, feet on y = 0): { w, h, d, x, y (bottom), z, colour, solid, kind, rot }.",
        "return {",
        "\tbox = { %s, %s, %s, %s, %s },  -- footprint x0, x1, z0, z1 and top of the model" % tuple(r3(v) for v in (x0, x1, z0, z1, top)),
        "\tparts = {",
    ]
    for p in parts:
        rot = "nil" if p[9] is None else "{ %s, %s, %s }" % tuple(p[9])
        kind = "nil" if p[8] is None else '"%s"' % p[8]
        L.append('\t\t{ %s, %s, %s, %s, %s, %s, "%s", %s, %s, %s },' % (p[0], p[1], p[2], p[3], p[4], p[5], p[6],
                                                                     "true" if p[7] else "false", kind, rot))
    L += ["\t},", "}", ""]
    open(os.path.join(OUT, name + ".lua"), "w").write("\n".join(L))
    print("%-10s %2d parts (incl. 1 hitbox)  %s  footprint x %.2f..%.2f z %.2f..%.2f top %.2f" % (
        name, len(parts), kinds, x0, x1, z0, z1, top))
    return len(parts)


if __name__ == "__main__":
    for n in sys.argv[1:] or UNITS:
        convert(n)

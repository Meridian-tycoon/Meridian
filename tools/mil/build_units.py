"""Build Meridian military unit models with Blender (bpy) and export them as GLB.

Run (headless Blender, or any Python with the bpy module):
    blender -b --factory-startup -P tools/mil/build_units.py -- data/mil
    # or: python tools/mil/build_units.py -- data/mil   (with bpy installed)

Conventions (match data/sm/*.glb):
- Units are metres. Each model stands on y=0 (glTF Y-up) and is centred on x/z.
- Forward is +X in Blender, which is -Z in glTF. Pilots/crews face the same way.
- Material names starting with "paint" are the accent colour a game can tint at load time.
- Outputs: infantry, armored, helicopter, jet, bomber, battleship (.glb).
"""
import bpy
import math
import os
import sys

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "data/mil"
os.makedirs(OUT, exist_ok=True)

_mats = {}


def mat(name, hexcol, rough=0.7, metal=0.0):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    r, g, b = (int(hexcol[i:i + 2], 16) / 255 for i in (1, 3, 5))
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (r, g, b, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    m.diffuse_color = (r, g, b, 1)
    _mats[name] = m
    return m


def _place(o, m):
    if m is not None:
        o.data.materials.clear()
        o.data.materials.append(m)
    return o


def box(name, size, loc, m, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = size
    return _place(o, m)


def cyl(name, r, h, loc, m, rot=(0, 0, 0), verts=16):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=h, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    return _place(o, m)


def cone(name, r, h, loc, m, rot=(0, 0, 0), verts=16):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=0, depth=h, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    return _place(o, m)


def sph(name, r, loc, m, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=16, ring_count=8)
    o = bpy.context.object
    o.name = name
    o.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    return _place(o, m)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export(name):
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(
        filepath=os.path.abspath(path),
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
    )
    print("wrote", path)


# ---------- infantry: one standing soldier, rifle at the shoulder ----------
def build_infantry():
    uni = mat("paint_uniform", "#4d5d31", 0.9)
    gear = mat("gear", "#2b2f23", 0.8)
    skin = mat("skin", "#c68e6a", 0.6)
    helmet = mat("helmet", "#3a4a2a", 0.5)
    metal = mat("metal", "#1f2328", 0.4, 0.8)
    boot = mat("boot", "#1a1a1a", 0.8)
    box("legL", (0.16, 0.18, 0.8), (-0.11, 0, 0.4), boot)
    box("legR", (0.16, 0.18, 0.8), (0.11, 0, 0.4), boot)
    box("torso", (0.36, 0.26, 0.62), (0, 0, 1.11), uni)
    box("vest", (0.38, 0.28, 0.30), (0, 0, 1.18), gear)
    box("armL", (0.12, 0.12, 0.55), (-0.25, 0, 1.12), uni)
    box("armR", (0.12, 0.12, 0.55), (0.25, 0, 1.12), uni)
    box("hand", (0.1, 0.1, 0.1), (0.22, 0.08, 0.95), skin)
    sph("head", 0.12, (0, 0, 1.62), skin)
    cyl("helmetBowl", 0.15, 0.10, (0, 0, 1.70), helmet)
    box("rifle", (0.9, 0.05, 0.12), (0.28, 0.25, 1.05), metal, (0, 0, 0))
    box("magazine", (0.05, 0.03, 0.12), (0.12, 0.25, 0.98), metal)


# ---------- armored: APC-style vehicle with turret, facing +X ----------
def build_armored():
    olive = mat("paint_hull", "#5c6b3a", 0.8)
    dark = mat("dark", "#2a2f23", 0.7)
    track = mat("track", "#1d1f1a", 0.9)
    metal = mat("metal", "#3b4048", 0.4, 0.8)
    glass = mat("glass", "#2d4a5c", 0.2, 0.3)
    box("hull", (4.6, 2.5, 1.0), (0, 0, 0.95), olive)
    box("hullFront", (1.2, 2.3, 0.5), (2.2, 0, 1.0), olive, (0, math.radians(-18), 0))
    for side, y in (("L", 1.35), ("R", -1.35)):
        box("track" + side, (4.8, 0.55, 0.7), (0, y, 0.45), track)
        for i in range(-2, 3):
            cyl("wheel" + side + str(i), 0.26, 0.12, (i * 0.9, y + (0.06 if side == "L" else -0.06), 0.4),
                dark, (math.radians(90), 0, 0))
    box("turretRing", (1.9, 1.7, 0.2), (-0.2, 0, 1.6), dark)
    cyl("turret", 0.85, 0.9, (-0.2, 0, 2.15), olive, verts=24)
    box("barrel", (1.9, 0.14, 0.14), (1.2, 0, 2.2), metal)
    cyl("mg", 0.05, 0.6, (0.6, 0.35, 2.4), metal, (0, math.radians(90), 0))
    box("hatch", (0.5, 0.5, 0.08), (-0.4, 0, 2.66), dark)
    box("windshield", (0.04, 1.6, 0.35), (2.0, 0, 1.6), glass, (0, math.radians(-30), 0))


# ---------- helicopter: fuselage, tail boom, main and tail rotors, skids ----------
def build_helicopter():
    green = mat("paint_body", "#4b5a3a", 0.6)
    dark = mat("dark", "#23281e", 0.6)
    glass = mat("glass", "#1e3a4c", 0.15, 0.4)
    metal = mat("metal", "#50565e", 0.4, 0.7)
    sph("cabin", 1.0, (0.6, 0, 1.6), green, (1.4, 0.95, 0.95))
    box("bodyBelly", (2.6, 1.7, 1.2), (-0.3, 0, 1.45), green)
    box("cockpitGlass", (0.05, 1.5, 0.7), (1.85, 0, 1.75), glass, (0, math.radians(-15), 0))
    box("tailBoom", (3.2, 0.32, 0.32), (-2.8, 0, 1.75), green)
    box("tailFin", (0.5, 0.06, 0.8), (-4.3, 0, 2.1), dark)
    cyl("tailRotorHub", 0.09, 0.14, (-4.3, 0.2, 2.2), metal, (math.radians(90), 0, 0))
    box("tailRotorBlade", (0.02, 0.1, 1.0), (-4.3, 0.22, 2.2), dark)
    for side, y in (("L", 0.8), ("R", -0.8)):
        box("skid" + side, (2.6, 0.08, 0.08), (-0.1, y, 0.22), dark)
        box("strut" + side + "F", (0.06, 0.06, 0.5), (0.7, y, 0.6), dark)
        box("strut" + side + "B", (0.06, 0.06, 0.5), (-0.7, y, 0.6), dark)
    cyl("mast", 0.1, 0.5, (0, 0, 2.55), metal)
    box("mainRotor", (6.8, 0.22, 0.03), (0, 0, 2.84), dark)
    box("mainRotorCross", (0.22, 6.8, 0.03), (0, 0, 2.84), dark)


# ---------- jet fighter: long fuselage, swept wings, twin tails, nozzle ----------
def build_jet():
    grey = mat("paint_body", "#6b7280", 0.45, 0.2)
    dark = mat("dark", "#2b2f36", 0.5)
    glass = mat("glass", "#1e3a5a", 0.1, 0.5)
    metal = mat("metal", "#8a919c", 0.3, 0.6)
    cyl("fuselage", 0.6, 9.0, (0, 0, 1.2), grey, (0, math.radians(90), 0), verts=20)
    cone("nose", 0.6, 2.4, (5.7, 0, 1.2), grey, (0, math.radians(90), 0), verts=20)
    sph("canopy", 0.5, (2.4, 0, 1.75), glass, (1.8, 0.7, 0.55))
    box("wingL", (3.2, 3.8, 0.1), (-0.4, 2.1, 1.1), grey, (0, 0, math.radians(-14)))
    box("wingR", (3.2, 3.8, 0.1), (-0.4, -2.1, 1.1), grey, (0, 0, math.radians(14)))
    box("intakeL", (2.2, 0.5, 0.45), (1.6, 0.9, 1.0), dark)
    box("intakeR", (2.2, 0.5, 0.45), (1.6, -0.9, 1.0), dark)
    for side, y in (("L", 1.0), ("R", -1.0)):
        box("tail" + side, (1.6, 0.1, 1.5), (-3.9, y, 1.9), grey, (0, math.radians(-20), math.radians(15 if side == "L" else -15)))
    box("tailPlane", (1.5, 3.0, 0.1), (-3.8, 0, 1.4), grey)
    cone("nozzle", 0.5, 1.0, (-5.2, 0, 1.2), metal, (0, math.radians(-90), 0), verts=20)
    box("pylonL", (0.6, 0.2, 0.2), (0.2, 1.7, 0.85), dark)
    box("pylonR", (0.6, 0.2, 0.2), (0.2, -1.7, 0.85), dark)


# ---------- bomber: wide flying-wing style body with four engine pods ----------
def build_bomber():
    grey = mat("paint_body", "#5f6b5a", 0.6)
    dark = mat("dark", "#2a2e28", 0.6)
    glass = mat("glass", "#1e3a4c", 0.15, 0.4)
    metal = mat("metal", "#7b8178", 0.4, 0.5)
    cyl("fuselage", 0.9, 13.0, (0, 0, 1.4), grey, (0, math.radians(90), 0), verts=20)
    cone("nose", 0.9, 2.0, (6.5, 0, 1.4), grey, (0, math.radians(90), 0), verts=20)
    sph("cockpit", 0.7, (5.0, 0, 2.1), glass, (1.2, 1.0, 0.6))
    box("wingL", (5.5, 7.5, 0.18), (-0.8, 4.2, 1.3), grey, (0, 0, math.radians(-4)))
    box("wingR", (5.5, 7.5, 0.18), (-0.8, -4.2, 1.3), grey, (0, 0, math.radians(4)))
    for i, y in enumerate((2.5, 5.2, -2.5, -5.2)):
        cyl("engine%d" % i, 0.5, 2.0, (1.2, y, 0.9), metal, (0, math.radians(90), 0), verts=16)
        cyl("prop%d" % i, 0.05, 0.1, (2.3, y, 0.9), dark, (0, math.radians(90), 0))
    box("tailFin", (2.0, 0.15, 2.6), (-5.8, 0, 2.6), grey)
    box("tailPlaneL", (1.8, 2.4, 0.12), (-5.8, 1.5, 1.5), grey)
    box("tailPlaneR", (1.8, 2.4, 0.12), (-5.8, -1.5, 1.5), grey)
    cyl("bombBay", 0.5, 4.0, (-0.5, 0, 0.9), dark, (0, math.radians(90), 0), verts=16)


# ---------- battleship: hull, two superstructure towers, three gun turrets, funnels ----------
def build_battleship():
    hull = mat("paint_hull", "#3b4450", 0.6, 0.3)
    deck = mat("deck", "#8b9098", 0.7)
    tower = mat("paint_tower", "#c3c8cf", 0.5, 0.2)
    gun = mat("gun", "#2e333b", 0.5, 0.6)
    stripe = mat("stripe", "#9b2226", 0.6)
    box("hull", (26.0, 5.0, 2.4), (0, 0, 1.2), hull)
    box("bow", (4.0, 3.6, 2.2), (14.0, 0, 1.1), hull, (0, 0, 0))
    box("deck", (25.0, 4.8, 0.15), (0, 0, 2.5), deck)
    box("waterline", (26.2, 5.1, 0.3), (0, 0, 0.5), stripe)
    box("bridge", (4.0, 2.8, 2.6), (-2.0, 0, 3.8), tower)
    box("bridgeTop", (2.6, 2.0, 0.4), (-2.0, 0, 5.3), tower)
    box("aftTower", (3.2, 2.4, 2.0), (-9.5, 0, 3.5), tower)
    cyl("mast", 0.12, 5.5, (-2.0, 0, 6.8), gun)
    cyl("mastAft", 0.1, 3.5, (-9.5, 0, 6.0), gun)
    cyl("funnel1", 0.7, 3.0, (-5.0, 0, 4.2), tower, verts=20)
    cyl("funnel2", 0.7, 2.4, (-7.4, 0, 4.0), tower, verts=20)
    for i, x in enumerate((9.5, 6.0, -12.5)):
        sph("turretBase%d" % i, 1.3, (x, 0, 3.0), gun, (1, 1, 0.5))
        cyl("gunL%d" % i, 0.22, 3.0, (x + 1.5, 0.6, 3.1), gun, (0, math.radians(90), 0))
        cyl("gunR%d" % i, 0.22, 3.0, (x + 1.5, -0.6, 3.1), gun, (0, math.radians(90), 0))
    cone("bowRam", 0.7, 2.0, (18.0, 0, 1.2), hull, (0, math.radians(90), 0), verts=12)


BUILDERS = {
    "infantry": build_infantry,
    "armored": build_armored,
    "helicopter": build_helicopter,
    "jet": build_jet,
    "bomber": build_bomber,
    "battleship": build_battleship,
}

if __name__ == "__main__":
    for name, fn in BUILDERS.items():
        reset()
        _mats.clear()
        fn()
        export(name)

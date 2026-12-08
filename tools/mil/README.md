# Military unit models

`build_units.py` builds the six military unit GLBs in `data/mil/` with Blender's Python API (bpy).

    blender -b --factory-startup -P tools/mil/build_units.py -- data/mil

Units: infantry, armored, helicopter, jet, bomber, battleship.
Metres, feet on y=0, forward is +X in Blender (-Z in glTF). Materials named `paint*` are accent colours a game can tint.
Not yet wired into index.html; a loader like parts/supermarket.js (GLTFLoader, data/mil/<name>.glb) comes next.

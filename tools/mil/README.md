# Military unit models

`build_units.py` builds the six military unit GLBs in `data/mil/` with Blender's Python API (bpy).

    blender -b --factory-startup -P tools/mil/build_units.py -- data/mil

Units: infantry, armored, helicopter, jet, bomber, battleship.
Metres, feet on y=0, forward is +X in Blender (-Z in glTF). Materials named `paint*` are accent colours a game can tint.
`parts/military-units.js` loads them at the military base.

Since 2026-12-22 the live infantry, armored, helicopter and jet GLBs come from `roblox/tools/blender/export_units.py`
(more detail, same models in both games). Running this script into `data/mil` would overwrite them with the old ones:
use it for bomber and battleship only.

# export_interiors

Copies the web game's walk-in 3D rooms into Roblox (Shared/Interiors/*.lua).

1. Serve a copy of the site with `window.__dbg=f=>eval(f);` added before the main script's final `})();`,
   on http://localhost:8811 (see memory note "meridian-cloud-testing"). In the copy, `bake(` in parts/logistics.js
   returns early (so meshes aren't merged) and the player avatar is hidden (`av.visible=false`) in logistics.js and bunker.js.
2. Put three.js r128 at site/three.min.js (`npm i three@0.128.0`).
3. `node exp.js hq|pres|lc|bunker` loads the scene headlessly and writes out/<name>.json (every mesh: shape, box, transform, colour, texture).
4. `python3 conv.py hq pres lc bunker` writes Shared/Interiors/<Name>.lua (+ <Name>TexN.lua textures, run-length RGBA). 1 web unit = 3.5 studs.

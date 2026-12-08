# Earth surface

`node mask2.js` rasterises the game's own coastlines (vendor/world.js) into masks, then
`Blender -b --factory-startup -P build_earth.py` paints and bakes the surface (biomes, shallows, ice) to earth_albedo.png.
Convert it to data/earth.jpg (4096x2048, equirectangular).

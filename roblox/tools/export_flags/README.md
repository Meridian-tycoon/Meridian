# export_flags

Renders the web game's flagSvg() for every country to 60x40 PNGs and writes src/shared/Flags.lua (used by the presidential computer wallpaper).

1. Serve the web harness like export_interiors (index.html on :8811 with window.__dbg).
2. `node flags.js /tmp/ex/out/flags.json`
3. `python3 conv.py /tmp/ex/out/flags.json`

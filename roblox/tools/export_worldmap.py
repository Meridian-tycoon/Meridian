# Builds roblox/src/shared/WorldMap.lua (1-degree land/ice/water mask) from data/earth.jpg.
from PIL import Image
im = Image.open('data/earth.jpg').convert('RGB').resize((360, 180), Image.BOX)
rows = []
for y in range(180):
    s = ''
    for x in range(360):
        r, g, b = im.getpixel((x, y))
        water = b > r + 12 and b >= g - 8
        ice = r > 200 and g > 200 and b > 200
        s += 'i' if ice else ('.' if water else '#')
    out, i = [], 0
    while i < 360:
        j = i
        while j < 360 and s[j] == s[i]:
            j += 1
        out.append(f"{s[i]}{j - i}")
        i = j
    rows.append(''.join(out))
lua = "-- GENERATED from data/earth.jpg by roblox/tools/export_worldmap.py: 1 degree land mask.\n-- Row 1 is latitude 89.5N, column 1 is longitude 179.5W. '#' land, 'i' ice, '.' water, run-length encoded.\nreturn {\n" + ",\n".join('\t"%s"' % r for r in rows) + ",\n}\n"
open('roblox/src/shared/WorldMap.lua', 'w').write(lua)

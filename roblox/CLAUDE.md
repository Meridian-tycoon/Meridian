# Roblox Meridia: how to port

Roblox Meridia is a Luau copy of the web game. `index.html` (repo root) is the source of truth; Roblox must match it.

1. Read `roblox/PORTING.md` to find the system's web code (line numbers) and its Luau module.
2. Data tables: add them to `roblox/tools/export_data.js` and run `node roblox/tools/export_data.js`; never hand-type numbers into `GameData.lua`.
3. Rules and formulas: copy them from the web functions into a `src/shared/<System>.lua` module (shared, so server and client agree). Server applies them; client only shows.
4. UI: match the web screen (same tabs, labels, colours from the theme in `Main.client.lua`).
5. Update the SYSTEMS list in `roblox/tools/port_map.js`, run it, then build: `cd roblox && rojo build -o Meridia.rbxlx`.
6. One system per PR.

// Rebuilds cities.json from the game's CITIES list in index.html (run after adding a city):
//   node universa/games/meridian/make-cities.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const html = fs.readFileSync(path.join(__dirname, "..", "..", "..", "index.html"), "utf8");
const a = html.indexOf("const CITIES=cityPermBuild(["), b = html.indexOf("const CITY_BY_KEY=");
if (a < 0 || b < 0) throw new Error("Couldn't find CITIES in index.html");
const ctx = { console: { error() {} } };
vm.runInNewContext(html.slice(a, b).replace("const CITIES=", "CITIES="), ctx);
const out = ctx.CITIES.filter(Boolean).map(c => ({ id: c.id, name: c.name, country: c.country, lat: c.lat, lon: c.lon, size: c.size }));
fs.writeFileSync(path.join(__dirname, "cities.json"), JSON.stringify(out));
console.log(`Wrote ${out.length} cities`);

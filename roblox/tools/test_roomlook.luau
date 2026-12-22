-- Stub tests for Shared/RoomLook.lua (the Blender pieces of the walk-in rooms).
--   /tmp/dl/luau/luau roblox/tools/test_roomlook.luau -a "$(cat roblox/src/shared/RoomLook.lua)"
local src = ...
assert(type(src) == "string", "pass RoomLook.lua")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local RL = loadstring(src, "RoomLook")()
local DATA = { hq = require("../src/shared/Interiors/Hq"), lc = require("../src/shared/Interiors/Lc"), pres = require("../src/shared/Interiors/Pres"), bunker = require("../src/shared/Interiors/Bunker") }
local SPAWN = { hq = { 0, 20.1 }, lc = { 0, 79.1 }, pres = { 0, 20.1 }, bunker = { 0, 30.45 } }
local KEEP = { pres = { [132] = true, [136] = true }, bunker = { [24] = true, [25] = true, [26] = true, [27] = true, [133] = true } } -- flags; floor lights and the hologram
for key, D in pairs(DATA) do
	local tris, seen, hidden = 0, {}, 0
	for _, step in ipairs(RL.ROOMS[key]) do
		for i, b in ipairs(step.hide or {}) do
			local n = 0
			for pi, p in ipairs(D.parts) do
				if RL.In({ b }, p[5], p[6], p[7]) then
					n += 1
					check(key .. ": floors and long walls stay", not (p[2] > 30 and p[4] > 20), p[2])
					check(key .. ": hidden walls are only the sky", p[2] < 40 or p[14] == 1 or p[3] < 4 or key == "bunker" and p[6] > 7.5, p[6])
					check(key .. ": the wall behind stays", not (p[3] > 10 and math.max(p[2], p[4]) > 5 and p[2] > 0.1) or key == "bunker" and (pi == 72 or pi == 73), pi) -- 72, 73: the old wall screen
				end
			end
			hidden += n
			check(key .. " hide box finds its parts (rooms exported again?)", n > 0, i .. " of " .. step.put[1][1])
		end
		for _, q in ipairs(step.put) do
			local M = require("../src/shared/BaseUnits/Mesh_" .. q[1])
			if not seen[q[1]] then
				seen[q[1]] = true
				for _, p in ipairs(M) do
					tris += p.nt
				end
			end
			if q[6] then -- a solid piece leaves the way in free
				check(key .. ": spawn is free", math.abs(q[2] * 3.5 - SPAWN[key][1]) > 4 or math.abs(q[4] * 3.5 - SPAWN[key][2]) > 6, q[1])
			end
		end
	end
	for i in pairs(KEEP[key] or {}) do
		local p = D.parts[i]
		for _, step in ipairs(RL.ROOMS[key]) do
			check(key .. ": part stays", not RL.In(step.hide or {}, p[5], p[6], p[7]), i)
		end
	end
	check(key .. " under 14,000 triangles", tris < 14000, tris)
	check(key .. " hides something", hidden > 10, hidden)
end
for _, u in pairs(RL.SWAP) do
	check("model " .. u, #require("../src/shared/BaseUnits/Mesh_" .. u) >= 1)
end
for _, u in ipairs({ "r_fork", "r_driver", "r_crew", "r_staff" }) do
	check("crew model " .. u, #require("../src/shared/BaseUnits/Mesh_" .. u) >= 1)
end
check("accents", RL.Upper("Montréal") == "MONTRÉAL" and RL.Upper("Paris") == "PARIS")
local r, g, b = RL.Calm(1, 1, 1)
check("white is calmed", math.abs(r - 0.8) < 1e-9 and math.abs(b - 0.8) < 1e-9 and g == r)
check("dark stays", select(1, RL.Calm(0.2, 0.3, 0.9)) == 0.2)
check("money", RL.Money(1234567) == "$1.23M" and RL.Money(-5e9) == "-$5.00B" and RL.Money(12) == "$12" and RL.Money(nil) == "$0")
print(("test_roomlook: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

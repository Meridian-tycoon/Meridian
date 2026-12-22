-- Stub tests for Shared/GlobeTraffic.lua (planes and ships over the globe).
--   /tmp/dl/luau/luau roblox/tools/test_globetraffic.luau -a "$(cat roblox/src/shared/GlobeTraffic.lua)"
local src = ...
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local GT = loadstring((src:gsub("local Config = [^\n]*", "", 1)), "GlobeTraffic")()
local tris = 0
for kind in pairs(GT.SIZE) do
	local M = require("../src/shared/BaseUnits/Mesh_" .. kind)
	check(kind .. " is one piece", #M == 1 and M[1].neon, #M)
	check(kind .. " longer than wide or a plane", M[1].hi[3] - M[1].lo[3] > 5)
	for _, p in ipairs(M) do
		tris += p.nt
	end
end
check("all six under 3,000 triangles (they stay loaded)", tris < 3000, tris)
local n = {}
for i = 1, 28 do
	local k = GT.PlaneKind(i)
	n[k] = (n[k] or 0) + 1
	check("plane kind has a size", GT.SIZE[k])
end
check("all three planes fly", n.g_air > 12 and n.g_cargo > 3 and n.g_jet > 2)
for _, l in ipairs(GT.LANES) do
	check("lane model", GT.SIZE[l[3]], l[3])
	check("lane points come in pairs", #l[2] % 2 == 0 and #l[2] >= 4)
	for i = 1, #l[2], 2 do
		check("lane point on the globe", math.abs(l[2][i]) < 60 and math.abs(l[2][i + 1]) <= 180, l[2][i])
	end
end
local u, du = GT.Along(0, 100, 0.25, false)
check("ship outbound", u == 0.5 and du > 0)
u, du = GT.Along(75, 100, 0, false)
check("ship on the way back", u == 0.5 and du < 0)
u, du = GT.Along(130, 100, 0, true)
check("plane starts over", math.abs(u - 0.3) < 1e-9 and du > 0)
print(("test_globetraffic: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

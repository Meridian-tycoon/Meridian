-- Stub tests for Shared/CityLook.lua (which Blender pieces go on which street building).
--   /tmp/dl/luau/luau roblox/tools/test_citylook.luau -a "$(cat roblox/src/shared/CityLook.lua)"
local src = ...
assert(type(src) == "string", "pass CityLook.lua")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local CL = loadstring(src, "CityLook")()
local kit = {}
for _, u in ipairs(CL.KIT) do
	kit[u] = true
	local M = require("../src/shared/BaseUnits/Mesh_" .. u)
	check("mesh file " .. u, #M >= 1)
	if u == "cap" or u == "gable" or u == "crown" then -- stretched over the box: must be about 1 x 1 across
		for _, p in ipairs(M) do
			check(u .. " is a unit piece", p.lo[1] >= -0.6 and p.hi[1] <= 0.6 and p.lo[3] >= -0.6 and p.hi[3] <= 0.6 and p.hi[2] <= 1.3)
		end
	end
end
local tris = 0
for _, u in ipairs({ "cap", "gable", "crown", "plant", "tank", "antenna", "shop1", "shop2", "shop3", "eiffel" }) do
	for _, p in ipairs(require("../src/shared/BaseUnits/Mesh_" .. u)) do
		tris += p.nt
	end
end
check("one city's meshes stay under 15,000 triangles", tris < 15000, tris)
for _, L in ipairs({ 5, 12, 30, 80, 300 }) do
	for _, W in ipairs({ 4, 10, 16, 60 }) do
		for _, h in ipairs({ 3, 8, 13.9, 14, 30, 40, 120, 400 }) do
			for k = 1, 12 do
				local R = CL.Roof(L, W, h, 0, k)
				check("one to two pieces", #R >= 1 and #R <= 2)
				for _, r in ipairs(R) do
					check("known piece", kit[r[1]], r[1])
					check("on the roof", math.abs(r[2]) <= L / 2 and r[3] >= 0 and r[5] > 0 and r[6] > 0 and r[7] > 0)
					check("roof plant fits", r[1] ~= "plant" or math.abs(r[2]) + 4.9 <= L / 2 + 0.5, L .. " " .. r[2])
				end
				check("the roof piece covers the box", R[1][5] == L and R[1][7] == W)
			end
		end
	end
end
check("a house gets a gable", CL.Roof(12, 9, 8, 0, 1)[1][1] == "gable")
check("a tower gets a crown", CL.Roof(40, 30, 150, 0, 1)[1][1] == "crown")
check("no gable on a tower's upper part", CL.Roof(12, 9, 8, 5, 1)[1][1] == "cap")
check("shop fronts: near the centre, on the ground, not on sheds", CL.Front(20, 12, 15, 0, 1) and not CL.Front(20, 12, 15, 0, CL.FRONTS + 1) and not CL.Front(20, 12, 60, 20, 1) and not CL.Front(20, 12, 5, 0, 1))
check("the map's own tower makes room for the landmark", CL.Under("cn", 10, 10, 440) and not CL.Under("cn", 60, 0, 440) and not CL.Under("cn", 10, 0, 9))
for n in pairs(CL.ROOM) do
	check("a model for " .. n, #require("../src/shared/BaseUnits/Mesh_" .. n) >= 1)
end
print(("test_citylook: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

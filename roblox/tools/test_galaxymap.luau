-- Stub tests for Shared/GalaxyMap.lua (web glxGate, glxShow, the 150-system list with Sol) and the map button's data helpers.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_galaxymap.luau -a "$(cat roblox/src/shared/Deep.lua)" "$(cat roblox/src/shared/GalaxyMap.lua)"
local deepSrc, mapSrc = ...
assert(type(deepSrc) == "string" and type(mapSrc) == "string", "pass Deep.lua and GalaxyMap.lua (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local Stubs = { GameData = Data, WorldExtras = {} }
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared }, game = { GetService = function() return {} end }, Vector3 = { new = function(x, y, z) return { X = x, Y = y, Z = z } end } }, { __index = getfenv(1) })
env.require = function(n)
	return assert(Stubs[n], "unstubbed " .. tostring(n))
end
local function load(src, nm)
	local f, err = loadstring(src, "=" .. nm)
	assert(f, err)
	setfenv(f, env)
	return f()
end
local D = load(deepSrc, "Deep")
Stubs.Deep = D
local M = load(mapSrc, "GalaxyMap")

-- 150 systems in every galaxy, Sol first in the home galaxy (web glxGen: 150 incl. "0:0")
check("home galaxy 150 with Sol", #M.Systems(1) == 150 and M.Systems(1)[1].id == 0, #M.Systems(1))
check("other galaxies 150, no Sol", #M.Systems(2) == 150 and M.Systems(2)[1].id ~= 0)
-- web glxGate: farthest from the core
for gi = 1, 4 do
	local g, bd = M.Gate(gi), -1
	local best
	for _, sy in ipairs(D.GAL[gi]) do
		local d = math.sqrt(sy.x * sy.x + sy.z * sy.z)
		if d > bd then
			bd, best = d, sy.id
		end
	end
	check("gate galaxy " .. gi, g == best and D.BY[g].gi == gi)
end
-- glxShow filters
local g = { sys = {} }
local sy = D.GAL[1][1]
local spSys
for _, y in ipairs(D.GAL[1]) do
	if y.sp then
		spSys = y
	end
end
check("unscouted shows in all/u, not s", M.Show(g, sy, "all") and M.Show(g, sy, "u") and not M.Show(g, sy, "s"))
g.sys[tostring(sy.id)] = 1
check("scouted shows in s, not u", M.Show(g, sy, "s") and not M.Show(g, sy, "u"))
check("species filter needs scouting", not M.Show(g, spSys, "a"))
g.sys[tostring(spSys.id)] = 1
check("species filter", M.Show(g, spSys, "a") and not M.Show(g, sy, "a"))
check("Sol always scouted", M.Show(g, { id = 0 }, "s"))
-- positions and flight progress
check("Sol position", M.Pos(0).X == D.SOL[1])
check("unknown id has no position", M.Pos(123456) == nil)
local s = { deep = { tech = {}, rt = {} } }
local _, sec = D.Trip("s", 0, sy.id, s)
check("progress mid-trip", math.abs(M.Prog(s, "s", 0, sy.id, 1000 + sec / 2, 1000) - 0.5) < 1e-6)
check("progress clamps", M.Prog(s, "s", 0, sy.id, 0, 1e9) == 1 and M.Prog(s, "s", 0, sy.id, 1e12, 0) == 0)
check("class colours = web GLXCL", M.CL.G == "fff4ea" and M.CL.M == "ffad6b" and M.CL.O == "9bb0ff")

print(("galaxymap: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

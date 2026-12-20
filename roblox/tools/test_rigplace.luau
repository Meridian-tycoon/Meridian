-- Stub tests for free open-ocean rig placement (web rigPlace + wtLand): Rigs.Act "buildat" with a lat/lon picked on the globe.
-- Rigs.lua takes MapImage and Fleet from script.Parent, so its source is passed in and loaded with a stub script.Parent.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_rigplace.luau -a "$(cat roblox/src/shared/Rigs.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Rigs.lua source as an argument (see header)")
local Data = require("../src/shared/GameData")
local Mods = {
	GameData = Data,
	MapImage = require("../src/shared/MapImage"),
	Retail = { RIVALS = {} },
	Staff = { NrgK = function()
		return 1
	end },
	Fleet = {
		Km = function(a, b)
			local r = math.pi / 180
			local h = math.sin((b.lat - a.lat) * r / 2) ^ 2 + math.cos(a.lat * r) * math.cos(b.lat * r) * math.sin((b.lon - a.lon) * r / 2) ^ 2
			return 12742 * math.asin(math.min(1, math.sqrt(h)))
		end,
	},
}
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n)
	return n
end } } }, { __index = getfenv(1) })
env.require = function(n)
	return assert(Mods[n], "unstubbed " .. tostring(n))
end
local f = assert(loadstring(src, "=Rigs"))
setfenv(f, env)
local R = f()

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function save(cash)
	return { cash = cash or 1e12, rigs = {}, rigPmt = { ok = true } }
end
-- an open-ocean spot (mid Pacific) and a land spot (central Asia)
local seaLat, seaLon = 0, -150
local landLat, landLon = 45, 90
check("map: sea", R.IsSea(seaLat, seaLon) == true)
check("map: land", R.IsSea(landLat, landLon) == false)
local s = save()
check("needs permit", R.Act({ cash = 1e12, rigs = {} }, "buildat", seaLat, seaLon) == false)
local ok, msg = R.Act(s, "buildat", landLat, landLon)
check("land refused", ok == false and msg == "That's land: oil rigs go in the ocean", msg)
check("bad coords refused", R.Act(s, "buildat", "x", 3) == false and R.Act(s, "buildat", 0 / 0, 3) == false and R.Act(s, "buildat", 95, 0) == false)
local c0 = s.cash
ok, msg = R.Act(s, "buildat", seaLat, seaLon)
check("sea spot builds", ok == true and #s.rigs == 1 and s.rigs[1].lat == seaLat and s.rigs[1].lon == seaLon, msg)
check("cost taken", c0 - s.cash == R.C.lv[1].cost)
check("named off the nearest city", type(s.rigs[1].n) == "string" and s.rigs[1].n:find("off ") ~= nil)
local poor = save(1)
check("cash check", R.Act(poor, "buildat", seaLat, seaLon) == false and #poor.rigs == 0)
for i = 2, R.C.max do
	R.Act(s, "buildat", seaLat, seaLon + i)
end
check("max rigs", R.Act(s, "buildat", seaLat, seaLon - 5) == false and #R.List(s) == R.C.max)
print(("rigplace: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

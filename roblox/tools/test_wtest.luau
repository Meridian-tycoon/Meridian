-- Stub tests for presidential computer wave 18: weapon tests on a picked site (web wtLand, wtRoll, wtCityNear, wtOwn, wtWar,
-- wtPlayer confirms) in Shared/Intel.lua.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wtest.luau -a "$(cat roblox/src/shared/Intel.lua)"
local src = ...
assert(type(src) == "string", "pass Intel.lua source")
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
local hits = {}
local A = {
	W = { msl = { n = "Missile", city = 0.3, days = 3, appr = -2, loy = -1, resist = 2 }, nuke = { n = "Nuke", city = 0.8, days = 10, appr = -20, loy = -10, resist = 20 } },
	WC = { ownHit = 0.5 }, C = { frontStart = 50 },
	Enemy = function() return 100 end, Terrain = function() return "plains" end, Str = function() return 50 end,
	Sanction = function(m, k) m.sanc.k = k end, WlStrike = function() end,
}
function A.M(s)
	s.pol.mil = s.pol.mil or {}
	local m = s.pol.mil
	m.wpn, m.wars, m.occ, m.strikes, m.sanc = m.wpn or {}, m.wars or {}, m.occ or {}, m.strikes or {}, m.sanc or {}
	return m, s.pol
end
local Stubs = { GameData = Data, Army = A, Death = { Hit = function(_, k, ci) table.insert(hits, ci) end } }
local Shared = { WaitForChild = function(_, n) return n end }
local function load(code, nm)
	local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
	env.require = function(n) return assert(Stubs[n], "unstubbed " .. tostring(n)) end
	local f = assert(loadstring(code, "=" .. nm))
	setfenv(f, env)
	return f()
end
local I = load(src, "Intel")
local function city(n)
	for i, c in ipairs(Data.Cities) do
		if c.name == n then
			return i, c
		end
	end
end
local NYi, NY = city("New York")
local TOi, TO = city("Toronto")
local sea = function(la, lo) return la < -60 end -- everything south of -60 is ocean in this stub
local land = function() return false end
local function lead()
	return { cash = 0, pol = { r = 3, c = "USA", appr = 60, ctrl = {}, mil = { wpn = { msl = 3, nuke = 2 } } }, loc = { city = NYi } }
end
local never = function() return 0.99 end
local now = 1.8e9
-- wtLand
check("ocean: nil", I.WtLand(-70, 0, sea) == nil)
check("land near a city: its country", I.WtLand(NY.lat, NY.lon, land) == "USA")
check("land far from any city: remote land", I.WtLand(-55, -140, land) == "")
check("ocean names (web wtName)", I.WtName(-70, 0, nil) == "Southern Ocean" and I.WtName(10, 60, nil) == "Indian Ocean")
local la, lo = I.WtVeer(0, 0, function() return 0 end)
check("veer 200 km north at bearing 0", math.abs(I.Km(0, 0, la, lo) - 200) < 1)
-- open sea test
do
	local s = lead()
	local ok, t = I.WtPlayer(s, {}, "msl", -70, 10, now, never, sea)
	check("ocean test: clean, one missile spent", ok and s.pol.mil.wpn.msl == 2 and t:find("MISSILE TEST") ~= nil, t)
	check("logged", s.wtest.l[1].k == "msl")
	local ok2, t2 = I.WtPlayer(s, {}, "msl", -70, 10, now, function() return 0.01 end, sea)
	check("fizzle (fail roll + fizzle roll)", not ok2 and t2:find("fizzled") ~= nil, t2)
	check("not a leader: refused", not I.WtPlayer({ pol = { r = 1, c = "USA", mil = { wpn = { msl = 1 } } } }, {}, "msl", -70, 0, now, never, sea))
	check("bad numbers refused", not I.WtPlayer(lead(), {}, "msl", 0 / 0, 0, now, never, sea))
	local e = lead()
	e.pol.mil.wpn.msl = 0
	check("no stock: refused", not I.WtPlayer(e, {}, "msl", -70, 0, now, never, sea))
end
-- foreign land: confirm, then war
do
	local s = lead()
	local ok, t = I.WtPlayer(s, {}, "msl", TO.lat, TO.lon, now, never, land)
	check("Canada: confirm first, nothing spent", not ok and t:find("starts a war") ~= nil and s.pol.mil.wpn.msl == 3, t)
	ok, t = I.WtPlayer(s, {}, "msl", TO.lat, TO.lon, now + 5, never, land)
	check("same spot again: launched, war with Canada", s.pol.mil.wars.Canada ~= nil and s.pol.mil.wars.Canada.weariness == 60 and s.pol.mil.wpn.msl == 2, t)
	check("city in range hit", hits[#hits] == TOi and s.pol.mil.strikes[1].city == TOi)
	check("approval cost", s.pol.appr == 58)
	local d = lead()
	I.WtPlayer(d, { dev = true }, "nuke", TO.lat, TO.lon, now, never, land)
	I.WtPlayer(d, { dev = true }, "nuke", TO.lat, TO.lon, now + 1, never, land)
	check("dev: no approval loss; WMD sanctions + flags", d.pol.appr == 60 and d.pol.mil.sanc.k == "nuke" and d.pol.mil.wars.Canada.nk == true)
	local x = lead()
	I.WtPlayer(x, {}, "msl", TO.lat, TO.lon, now, never, land)
	local ok3, t3 = I.WtPlayer(x, {}, "msl", TO.lat, TO.lon, now + 30, never, land)
	check("confirm expires after 20 s", not ok3 and x.pol.mil.wpn.msl == 3, t3)
end
-- own city
do
	local s = lead()
	s.loc = { city = 1 }
	local ok, t = I.WtPlayer(s, {}, "nuke", NY.lat, NY.lon, now, never, land)
	check("own city in range: confirm", not ok and t:find("your own city") ~= nil, t)
	I.WtPlayer(s, {}, "nuke", NY.lat, NY.lon, now + 1, never, land)
	check("own city hit at half damage", s.pol.mil.strikes[1].city == NYi and s.pol.mil.strikes[1].dmg == 0.4 and next(s.pol.mil.wars) == nil)
end
print(("wtest: %d passed, %d failed"):format(pass, fail))

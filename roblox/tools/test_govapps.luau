-- Stub tests for the presidential computer Calendar, Air Defence and Arsenal windows in Shared/GovApps.lua
-- (web PCW.cal 10292, PCW.ad 10346, PCW.ars 10354 -> wpnHtml 8383): G.CalEvents, G.AdView, G.ArsView.
-- The windows are read-only views; their buttons send the existing army actions, so these tests check what is shown,
-- what is enabled, and that only the player's own state is read.
-- GovApps.lua, Army.lua and Pres.lua read `script.Parent` and Roblox globals at load, so their sources are passed in as
-- arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_govapps.luau -a "$(cat roblox/src/shared/GovApps.lua)" "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Pres.lua)"
local govSrc, armySrc, presSrc = ...
assert(type(govSrc) == "string" and #govSrc > 1000, "pass GovApps.lua, Army.lua and Pres.lua sources (see header)")
assert(type(armySrc) == "string" and #armySrc > 1000 and type(presSrc) == "string" and #presSrc > 1000, "pass Army.lua and Pres.lua sources")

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

local any = setmetatable({}, {
	__index = function(t)
		return t
	end,
})
local NOW = 1797000000
local Mods = {
	GameData = Data,
	Office = { O = { 1, 2, 3, 4, 5, 6 }, BLv = function()
		return 0
	end },
	War = {},
	Diplomacy = { INV = { warn = 3 } },
	Council = { End = function()
		return NOW + 2 * 86400
	end },
	WorldExtras = { SsnLeft = function()
		return 10
	end },
	Intel = {},
	Deep = {},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({
	script = { Parent = Shared },
	Color3 = { fromHex = function(h)
		return h
	end, new = function()
		return {}
	end },
	Enum = any,
	Vector2 = { new = function(x, y)
		return { X = x, Y = y }
	end },
	UDim2 = { new = function()
		return {}
	end },
}, { __index = getfenv(1) })
env.require = function(n)
	local m = Mods[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	Mods[name] = f()
	return Mods[name]
end
local Army = load(armySrc, "Army")
local Pres = load(presSrc, "Pres")
local G = load(govSrc, "GovApps")
check("windows registered", G.KEYS.cal and G.KEYS.ad and G.KEYS.ars and G.W.cal and G.W.ad and G.W.ars and G.Has("cal") and G.Has("ad") and G.Has("ars"))
check("window titles", G.TITLE.cal == "Calendar" and G.TITLE.ad == "Air Defence" and G.TITLE.ars == "Arsenal & WMD")

-- a home country with 2+ cities of different sizes, and one abroad
local home, abroad
local cnt = {}
for _, c in ipairs(Data.Cities) do
	cnt[c.country] = (cnt[c.country] or 0) + 1
end
for _, c in ipairs(Data.Cities) do
	if not home and cnt[c.country] >= 3 then
		home = c.country
	end
end
for i, c in ipairs(Data.Cities) do
	if not abroad and c.country ~= home then
		abroad = i
	end
end
local function leader(extra)
	local s = { cash = 1e12, pol = { r = 6, c = home, ctrl = {}, mil = { ad = {}, adc = 0, ads = { n = 0, h = 0 }, wpn = {}, wq = {}, wars = {}, units = { air = 0 } } } }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end

-- 1. Calendar (web PCW.cal)
local ev = G.CalEvents({}, NOW)
check("old save: season + council only", #ev == 2, #ev)
check("sorted ascending", ev[1].t <= ev[2].t)
check("council week first", ev[1].n == "World Council voting week ends" and ev[1].t == NOW + 2 * 86400)
check("season in 10 days", ev[2].t == NOW + 10 * 86400 and ev[2].ic == "🍂")
local s = leader({
	gov = { [home] = { next = NOW + 3600 }, ["Elsewhere"] = { next = NOW + 60 } },
	pres = { eo = { tax = NOW + 7200, cur = NOW - 5 }, deal = { France = NOW + 1800, Spain = NOW - 1 } },
	dip = { day = 11, inv = { by = "Mordor", stage = 1, day = 10 } },
})
ev = G.CalEvents(s, NOW)
local names = {}
for _, e in ipairs(ev) do
	names[e.n] = e.t
end
check("own election", names[home .. " election"] == NOW + 3600)
check("no other country's election", names["Elsewhere election"] == nil)
check("running order ends", names["Tax cut ends"] == NOW + 7200)
check("expired order hidden", names["Curfew ends"] == nil)
check("deal ends", names["Trade deal with France ends"] == NOW + 1800)
check("expired deal hidden", names["Trade deal with Spain ends"] == nil)
check("invasion in warn - elapsed days", names["Mordor attacks"] == NOW + 2 * Pres.DAY, names["Mordor attacks"])
check("calendar sorted", (function()
	for i = 2, #ev do
		if ev[i - 1].t > ev[i].t then
			return false
		end
	end
	return true
end)())
s.dip.inv.stage = 2
ev = G.CalEvents(s, NOW)
local inv = false
for _, e in ipairs(ev) do
	inv = inv or e.n == "Mordor attacks"
end
check("invasion under way is not a calendar date", not inv)
check("junk eo values ignored", #G.CalEvents({ pres = { eo = { tax = "x", mar = 0 / 0 }, deal = "bad" } }, NOW) == 2)

-- 2. Air Defence (web PCW.ad)
check("no office: no view", G.AdView({ cash = 1e12, pol = { r = -1, c = home } }) == nil)
check("old save without pol", G.AdView({}) == nil)
s = leader()
local v = G.AdView(s, nil, nil)
check("defaults to your country", v.ct == home)
check("cities sorted by size", Data.Cities[v.cs[1]].size >= Data.Cities[v.cs[#v.cs]].size)
check("defaults to the biggest city", v.sel == v.cs[1])
check("home city: no fee", v.mine and v.fx == 1)
check("dev systems hidden", #v.sys == 1 and v.sys[1].k == "pat", #v.sys)
check("patriot cost", v.sys[1].cost == 250e6 and not v.sys[1].dis)
check("charges buyable", v.adc == 0 and not v.chgDis)
s.devp = true
check("dev sees all systems", #G.AdView(s).sys == 3)
s.devp = nil
-- abroad: +20%, picked city in another country
local ac = Data.Cities[abroad].country
v = G.AdView(s, ac, abroad)
check("abroad pick kept", v.ct == ac and v.sel == abroad)
check("abroad fee", not v.mine and v.sys[1].cost == math.floor(250e6 * 1.2), v.sys[1].cost)
-- a city id not in the picked country falls back to its biggest city
v = G.AdView(s, home, abroad)
check("bad city falls back", v.sel == v.cs[1])
check("unknown country falls back", G.AdView(s, "Atlantis", nil).ct == home)
-- levels, max and coverage counts
s.pol.mil.ad[tostring(v.cs[1])] = { pat = 3 }
s.pol.mil.ad[tostring(abroad)] = { pat = 1 }
s.pol.mil.adc = 50
v = G.AdView(s, home, v.cs[1])
check("max level disables deploy", v.sys[1].n == 3 and v.sys[1].full and v.sys[1].dis)
check("covered cities", v.cov == 2 and v.abroad == 1, v.cov .. "/" .. v.abroad)
check("full charges disable buy", v.adc == 50 and v.chgDis)
s.pol.mil.adc = 999
check("charges clamped to max", G.AdView(s).adc == 50)
-- not the Leader / short of cash: buttons disabled (the server refuses too)
s.pol.mil.adc = 0
s.pol.r = 3
v = G.AdView(s, home, v.cs[2])
check("not Leader: deploy disabled", v.sys[1].dis and v.chgDis)
s.pol.r, s.cash = 6, 1e6
v = G.AdView(s, home, v.cs[2])
check("short of cash: disabled", v.sys[1].dis and v.chgDis)

-- 3. Arsenal (web wpnHtml)
s = leader()
local a = G.ArsView(s, NOW, false)
check("seven weapons", #a.rows == 7)
check("no air wings: cannot build", not a.rows[1].ok and a.rows[1].dis)
s.pol.mil.units.air = 40
a = G.ArsView(s, NOW, false)
check("missile buildable", a.rows[1].ok and not a.rows[1].dis)
check("nuke needs Rocketry", not a.rows[4].ok and a.rows[4].dis)
a = G.ArsView(s, NOW, true)
check("nuke with Rocketry", a.rows[4].ok and not a.rows[4].dis)
s.pol.mil.wq = { { k = "nuke", done = NOW + 600 }, { k = "icbm", done = NOW + 60 }, { k = "emp", done = NOW + 9 }, { k = "msl", done = NOW + 30 } }
a = G.ArsView(s, NOW, true)
check("queue counts nukes/ICBMs only", a.nf == 3 and a.qlen == 4)
check("full queue blocks nukes", a.rows[4].dis)
check("full queue keeps missiles", not a.rows[1].dis)
check("queue next", a.rows[4].qn == 1 and a.rows[4].next == 600)
check("no stock: no strike list", #a.wars == 0)
s.pol.mil.wpn = { msl = 5, nuke = 1 }
s.pol.mil.wars = { Zeta = {}, Alpha = {} }
a = G.ArsView(s, NOW, true)
check("strike list sorted", #a.wars == 2 and a.wars[1] == "Alpha")
check("weapons in stock", #a.have == 2 and a.cnt.msl == 5 and a.msl == 5)
s.pol.r = 2
check("not Leader: no strike list", #G.ArsView(s, NOW, true).wars == 0)
s.pol.r = 6
s.pol.mil.sanc = { f = 0.25, till = NOW - 1 }
check("old sanctions hidden", G.ArsView(s, NOW, true).sanc == nil)
s.pol.mil.sanc.till = NOW + 100
check("sanctions shown", G.ArsView(s, NOW, true).sanc ~= nil)
check("old save arsenal", #G.ArsView({}, NOW, false).rows == 7)

print(("govapps: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("govapps tests failed")
end

-- Stub tests for the election campaigns in Shared/Office.lua (web ELCFG 7186, elCamp 7187, elCost 7188, elBonus 7189,
-- elDebateChance 7190, elAct 7191-7200, polChance 7215, polRun support spend 7229-7231): ads (max 8), rallies (2 h cooldown),
-- debates (6 h, +10 / -6), support worth at most +35% inside the 5-90% clamp, must be in the country and not on a trip.
-- Office.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (fake Gov, controllable math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_office.luau -a "$(cat roblox/src/shared/Office.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Office.lua source as an argument (see header)")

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

local roll = 0.5
local fakeMath = setmetatable({
	random = function(...)
		if select("#", ...) == 0 then
			return roll
		end
		return math.random(...)
	end,
}, { __index = math })
local GovStub = { SCALE = { Canada = 1, Japan = 2 } }
local Stubs = { GameData = Data, Gov = GovStub, Borders = require("../src/shared/Borders") }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Office")
assert(f, err)
setfenv(f, env)
local Off = f()

for _, n in ipairs({ "Here", "Race", "Camp", "ElCost", "ElBonus", "DebateChance", "Campaign" }) do
	check("Off." .. n .. " exists", type(Off[n]) == "function")
end
if fail > 0 then
	print(("office: %d passed, %d failed"):format(pass, fail))
	error("campaign API missing")
end

local canadaCi, japanCi
for i, c in ipairs(Data.Cities) do
	if c.country == "Canada" and not canadaCi then
		canadaCi = i
	end
	if c.country == "Japan" and not japanCi then
		japanCi = i
	end
end
assert(canadaCi and japanCi)
local T0 = 1.8e9
local function S(cash, extra)
	local s = { cash = cash, loc = { city = canadaCi } }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end

-- cost: polCost x 4% / 6% / 3% (Councillor 25k in a scale-1 country)
do
	local s = S(1e6)
	local c = Off.Camp(s, false)
	check("view does not store", s.pol == nil or s.pol.camp == nil)
	check("race is Councillor of Canada", c.r == 1 and c.c == "Canada")
	check("ad cost", Off.ElCost("ad", c) == 1000)
	check("rally cost", Off.ElCost("ra", c) == 1500)
	check("debate cost", Off.ElCost("db", c) == 750)
end

-- ads: +5 each, 8 slots
do
	local s = S(1e6)
	for i = 1, 8 do
		local ok = Off.Act(s, "camp", "ad", 0, false)
		check("ad " .. i, ok)
	end
	check("ad support 40", s.pol.camp.sup == 40, s.pol.camp.sup)
	check("ad cash", s.cash == 1e6 - 8000)
	local ok = Off.Act(s, "camp", "ad", 0, false)
	check("9th ad refused", not ok and s.cash == 1e6 - 8000 and s.pol.camp.sup == 40)
	check("bonus 40 -> 14%", math.abs(Off.ElBonus(s, 1, "Canada") - 0.14) < 1e-9)
	check("bonus other race 0", Off.ElBonus(s, 2, "Canada") == 0 and Off.ElBonus(s, 1, "Japan") == 0)
end

-- rally cooldown 2 h, debate 6 h, debate win / loss
do
	local s = S(1e6)
	check("rally ok", (Off.Campaign(s, "ra", 0, T0)))
	check("rally +9 (no office)", s.pol.camp.sup == 9)
	check("rally cooldown", not Off.Campaign(s, "ra", 0, T0 + 7199) and s.pol.camp.sup == 9)
	check("rally after 2h", (Off.Campaign(s, "ra", 0, T0 + 7200)) and s.pol.camp.sup == 18)
	roll = 0.0
	check("debate win", (Off.Campaign(s, "db", 0, T0)) and s.pol.camp.sup == 28)
	check("debate cooldown", not Off.Campaign(s, "db", 0, T0 + 6 * 3600 - 1) and s.pol.camp.sup == 28)
	roll = 0.99
	check("debate loss", (Off.Campaign(s, "db", 0, T0 + 6 * 3600)) and s.pol.camp.sup == 22)
	roll = 0.5
	check("unknown action", not Off.Campaign(s, "zz", 0, T0) and not Off.Campaign(s, { "ad" }, 0, T0))
end

-- support cap 100, bonus cap 35%, Chance clamp 90%
do
	local s = S(1e9)
	s.pol = { r = -1, appr = 60, camp = { c = "Canada", r = 1, sup = 99, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 } }
	check("ad to 100", (Off.Campaign(s, "ad", 0, T0)) and s.pol.camp.sup == 100)
	check("full refused", not Off.Campaign(s, "ad", 0, T0) and s.pol.camp.ad == 1)
	s.pol.camp.sup = 1e9
	check("forged support capped", math.abs(Off.ElBonus(s, 1, "Canada") - 0.35) < 1e-9)
	local base = Off.Chance({ pol = { r = -1, appr = 60 } }, 1, "Canada", 0)
	check("chance +35%", math.abs(Off.Chance(s, 1, "Canada", 0) - math.min(0.9, base + 0.35)) < 1e-9)
	check("chance never above 90%", Off.Chance(s, 1, "Canada", 1e12) <= 0.9)
end

-- must be in the country and not travelling; office holders campaign in their country
do
	local s = S(1e6, { trip = { arr = 1 } })
	check("trip refused", not Off.Campaign(s, "ad", 0, T0) and s.cash == 1e6)
	local s2 = S(1e6)
	s2.pol = { r = 1, c = "Japan", appr = 50 }
	check("office holder abroad refused", not Off.Campaign(s2, "ad", 0, T0) and s2.cash == 1e6)
	s2.loc.city = japanCi
	check("office holder at home ok", (Off.Campaign(s2, "ad", 0, T0)) and s2.pol.camp.c == "Japan" and s2.pol.camp.r == 2)
	check("minister ad cost", s2.cash == 1e6 - 20000, s2.cash)
	local s3 = S(1e6)
	s3.pol = { r = 3, c = "Canada", appr = 50 }
	check("top office cannot campaign", not Off.Campaign(s3, "ad", 0, T0) and s3.cash == 1e6)
	local s4 = S(100)
	check("short of cash", not Off.Campaign(s4, "ad", 0, T0) and s4.cash == 100)
	local s5 = { cash = 1e6 }
	check("never travelled: falls back to city 1 without writing s.loc", Off.Here(s5) == Data.Cities[1].country and s5.loc == nil)
end

-- rally scales with approval when in office (0.6 + appr/125)
do
	local s = S(1e6)
	s.pol = { r = 1, c = "Canada", appr = 75 }
	Off.Campaign(s, "ra", 0, T0)
	check("rally in office", math.abs(s.pol.camp.sup - 9 * 1.2) < 1e-9, s.pol.camp.sup)
end

-- moving to another race resets support (web elCamp)
do
	local s = S(1e6)
	Off.Campaign(s, "ad", 0, T0)
	s.loc.city = japanCi
	Off.Campaign(s, "ad", 0, T0)
	check("new race resets", s.pol.camp.c == "Japan" and s.pol.camp.sup == 5 and s.pol.camp.ad == 1)
end

-- debate odds
do
	check("debate base 45%", math.abs(Off.DebateChance({}, 0) - 0.45) < 1e-9)
	check("debate nw cap", math.abs(Off.DebateChance({}, 1e30) - 0.6) < 1e-9)
	check("debate approval", math.abs(Off.DebateChance({ pol = { r = 1, appr = 95 } }, 0) - (0.45 + 45 / 300)) < 1e-9)
	check("debate clamp", Off.DebateChance({ pol = { r = 1, appr = -1000 } }, 0) == 0.25)
end

-- support is spent on the race: cleared on a win, zeroed on a loss
do
	local s = S(1e9)
	s.pol = { r = -1, appr = 60, camp = { c = "Canada", r = 1, sup = 60, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 } }
	roll = 0.999
	local ok = Off.Act(s, "run", "Canada", 1e7, false)
	check("lost race", not ok and s.pol.camp.sup == 0)
	s.pol.camp.sup, s.pol.cd = 60, 0
	roll = 0.0
	local ok2 = Off.Act(s, "run", "Canada", 1e7, false)
	check("won race clears camp", ok2 and s.pol.camp == nil and s.pol.r == 1)
	roll = 0.5
end

-- ---------- military base plot (web MBACFG 15687, mbaLv 15699, mbaNear 15705, mbaPlace 15706, mbaPlot 15712, mbaBuild 15713) ----------
do
	check("base API", type(Off.Sites) == "function" and type(Off.Site) == "function" and type(Off.PlotCost) == "function" and type(Off.MBase) == "function")
	if type(Off.Sites) == "function" then
		local sites = Off.Sites("Canada")
		check("Canada has candidate sites", #sites > 0, #sites)
		local okAll = true
		for _, x in ipairs(sites) do
			local _, km = Off.Near(x.lat, x.lon)
			local z = Off.Sz(km)
			if km < 40 or z[2] ~= x.sz or z[3] ~= x.cap or Data.Cities[x.ci].country ~= "Canada" or not Off.InLand("Canada", x.lat, x.lon) then
				okAll = false
			end
		end
		check("every site: 40+ km from any city, in Canada, size from the distance", okAll)
		check("size bands", Off.Sz(50)[2] == "Small" and Off.Sz(80)[2] == "Medium" and Off.Sz(149)[3] == 8 and Off.Sz(249)[2] == "Large" and Off.Sz(5000)[3] == 20)
		check("open sea is not land", not Off.InLand("Canada", 45, -40))
		-- site the base: Leader only, server-side site, fee
		local s = S(1e12, { pol = { r = 3, c = "Canada", appr = 50, cd = 0 } })
		local ok, m1 = Off.Act(s, "mbase", "999|Vast", 0, false)
		check("unknown site refused", not ok, m1)
		local ok2, m2 = Off.Act(s, "mbase", sites[1].id, 0, false)
		check("base sited", ok2 and s.mbase and s.mbase.cap == sites[1].cap and s.mbase.pl == 0 and s.cash == 1e12 - 500e6, m2)
		do -- web mbaPlace: a spot picked on the globe {lat, lon}
			Stubs.Rigs = { IsSea = function(la, lo)
				return la == 45 and lo == -40
			end }
			local g = S(1e12, { pol = { r = 3, c = "Canada", appr = 50, cd = 0 } })
			local okA, mA = Off.Act(g, "mbase", { lat = 45, lon = -40 }, 0, false)
			check("globe pick: open sea", not okA and mA == "That's open sea: pick a spot on land", mA)
			local okB, mB = Off.Act(g, "mbase", { lat = 39, lon = -100 }, 0, false)
			check("globe pick: other country", not okB and mB == "That land is not in Canada", mB)
			local near
			for _, x in ipairs(sites) do
				local cx = Data.Cities[x.ci]
				for f = 0.05, 0.6, 0.05 do
					local la, lo = cx.lat + (x.lat - cx.lat) * f, cx.lon + (x.lon - cx.lon) * f
					local _, km = Off.Near(la, lo)
					if not near and km < Off.MB.minKm and Off.InLand("Canada", la, lo) then
						near = { lat = la, lon = lo }
					end
				end
			end
			local okC, mC = Off.Act(g, "mbase", near or { lat = 0, lon = 0 }, 0, false)
			check("globe pick: too close to a city", not okC and tostring(mC):find("Too close to") ~= nil, mC)
			check("globe pick: NaN refused", not Off.Act(g, "mbase", { lat = 0 / 0, lon = 1 }, 0, false))
			local okD, mD = Off.Act(g, "mbase", { lat = sites[1].lat, lon = sites[1].lon }, 0, false)
			check("globe pick: sited", okD and g.mbase and g.mbase.cap == sites[1].cap and g.mbase.km == sites[1].km and g.cash == 1e12 - 500e6, mD)
			Stubs.Rigs = nil
		end
		local ok3 = Off.Act(s, "mbuild", "bar", 0, false)
		check("no plot: build refused", not ok3)
		local c0 = s.cash
		local ok4, m4 = Off.Act(s, "mplot", nil, 0, false)
		check("plot 1 costs 150M", ok4 and c0 - s.cash == 150e6 and s.mbase.pl == 1, m4)
		c0 = s.cash
		Off.Act(s, "mplot", nil, 0, false)
		check("plot 2 costs 150M x 1.35", c0 - s.cash == math.floor(150e6 * 1.35 + 0.5))
		local ok5 = Off.Act(s, "mbuild", "bar", 0, false)
		check("build on a cleared plot", ok5)
		s.mbase.pl = s.mbase.cap
		local ok6, m6 = Off.Act(s, "mplot", nil, 0, false)
		check("plot cap", not ok6 and string.find(m6, "plots are cleared", 1, true) ~= nil, m6)
		local poor = S(10, { pol = { r = 3, c = "Canada", appr = 50, cd = 0 } })
		check("fee needed", not Off.Act(poor, "mbase", sites[1].id, 0, false) and poor.mbase == nil)
		local minister = S(1e12, { pol = { r = 2, c = "Canada", appr = 50, cd = 0 } })
		check("Leader only", not Off.Act(minister, "mbase", sites[1].id, 0, false))
		-- old save: fixed 8 free plots already paid for: all 8 count as cleared, no new paid gate
		local o = S(1e12, { pol = { r = 3, c = "Canada", appr = 50, cd = 0 }, mbase = { cty = "Canada", b = { bar = { lv = 2 }, air = { lv = 1 } } } })
		Off.MBase(o)
		check("old save: cap 8, all 8 plots cleared", o.mbase.cap == 8 and o.mbase.pl == 8 and o.mbase.sz == "Medium", o.mbase.pl)
		check("old save: a third building needs no new plot", (Off.Act(o, "mbuild", "rad", 0, false)))
		o.mbase.b.rad = nil
		check("old save: upgrade still works", (Off.Act(o, "mbuild", "bar", 0, false)))
		-- mbaLv: whole levels 0..10, only while you govern the base's country
		o.mbase.b.air = { lv = 0 / 0 }
		o.mbase.b.sil = { lv = 55.7 }
		check("BLv sanitised", Off.BLv(o, "air") == 0 and Off.BLv(o, "sil") == 10)
		o.pol.c = "Japan"
		check("BLv 0 outside the base's country", Off.BLv(o, "bar") == 0)
	end
end

-- wave 15: bigMove (web 7152): office holders' big purchases become public notes + story journal lines
do
	local j = {}
	Stubs.Bazaar = { StNews = function(_, _, t) table.insert(j, t) end }
	local s = { pol = { r = -1 } }
	check("bigmove: no office, no note", Off.BigMove(s, "builds an offshore oil rig ($1B)", 1e9) == false)
	s.pol = { r = 2, c = "France" }
	check("bigmove: small buy skipped", Off.BigMove(s, "buys a pen", 1000) == false)
	check("bigmove: under 3% of net worth skipped", Off.BigMove(s, "x", 1e6, false, 1e9) == false)
	check("bigmove: note", Off.BigMove(s, "builds an offshore oil rig ($1B)", 1e9) == true and s.pol.notes[1].t == "Minister of France: builds an offshore oil rig ($1B)", s.pol.notes and s.pol.notes[1] and s.pol.notes[1].t)
	check("bigmove: same note not repeated", Off.BigMove(s, "builds an offshore oil rig ($1B)", 1e9) == false and #s.pol.notes == 1)
	for i = 1, 15 do
		Off.BigMove(s, "move " .. i, 1, true)
	end
	check("bigmove: 12 kept, journal written", #s.pol.notes == 12 and #j == 16, #j)
	s.pol.r = 3
	Off.BigMove(s, "z", 1, true)
	check("bigmove: Leader name without the crown", s.pol.notes[1].t == "Leader of France: z", s.pol.notes[1].t)
	Stubs.Bazaar = nil
end
-- BaseTick: unknown or corrupt building entries are skipped, real builds still finish
do
	local k0 = next(Off.MB.b)
	local s = { mbase = { b = { zzz = { to = 1 }, bad = 5, [k0] = { lv = 1, to = 1 } } } }
	local lg = {}
	local ok, e = pcall(Off.BaseTick, s, lg)
	check("basetick: no crash on bad entries", ok, e)
	check("basetick: real build finished", s.mbase.b[k0].lv == 2 and s.mbase.b[k0].to == nil and #lg == 1, #lg)
end
print(("office: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("office tests failed")
end

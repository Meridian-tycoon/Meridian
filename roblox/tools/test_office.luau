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
local Stubs = { GameData = Data, Gov = GovStub }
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

print(("office: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("office tests failed")
end

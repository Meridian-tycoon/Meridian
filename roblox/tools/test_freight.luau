-- Stub tests for the freight market (web FREIGHT SYSTEMS index.html 11780-11816: FXT, FXW, FX, fuelM, fxTier, fxHire, fxCap, fxCond,
-- fxUp, fxFee, fxWear, fxTon, fxDay, fxService; vFuel 1613, carrierQuote 6459, vSellP 11798) in Fleet.lua and Logistics.lua.
-- The modules read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_freight.luau -a "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/shared/Logistics.lua)" "$(cat roblox/src/server/Main.server.lua)"
local fleetSrc, logiSrc, serverSrc = ...
assert(type(fleetSrc) == "string" and #fleetSrc > 1000 and type(logiSrc) == "string" and #logiSrc > 1000, "pass Fleet.lua and Logistics.lua sources (see header)")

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
local function near(a, b, e)
	return math.abs(a - b) < (e or 1e-6)
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local DICE = { q = {} }
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #DICE.q > 0 and table.remove(DICE.q, 1) or 0.99
		if a == nil then
			return v
		end
		return b or a
	end,
}, { __index = math })
local Research = {
	VehCap = function() return 1 end,
	VehSpd = function() return 1 end,
	Wh = function() return 1 end,
}
local Retail = { RIVALS = { { n = "Carrier One" }, { n = "Carrier Two" } } }
function Retail.RivalFee() end -- wave 16 (rule tested in test_sites.luau)
local Shared = { WaitForChild = function(_, n) return n end }
local Staff = { Has = function(s, k) return (s.heads or {})[k] == true end }
local Civil = { Unh = function(s, ci) return (s.unhT or {})[ci] == true end }
local HQs = { Ship = function() return 1 end }
local function load(src, name, mods)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath }, { __index = getfenv(1) })
	env.require = function(n)
		local m = mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local F = load(fleetSrc, "Fleet", { GameData = Data, Research = Research, Staff = Staff, Civil = Civil, HQ = HQs })
local F2 = load(fleetSrc, "Fleet2", { GameData = Data, Research = Research, Staff = Staff, Civil = Civil, HQ = HQs }) -- a second server
local L = load(logiSrc, "Logistics", { GameData = Data, Research = Research, Retail = Retail, Fleet = F })

for _, n in ipairs({ "FuelWalk", "FuelM", "FX", "Tier", "HireM", "SlotCap", "Upkeep", "Fee", "Wear", "Ton", "Day", "Service", "ServiceAll" }) do
	check("Fleet." .. n .. " exists", type(F[n]) == "function")
end
if fail > 0 then
	print(("freight: %d passed, %d failed"):format(pass, fail))
	error("freight API missing")
end

-- ---------- fuel index: deterministic per game day, same on every server ----------
do
	local day = F.GameDay()
	local a, b = F.FuelWalk(day), F2.FuelWalk(day)
	check("same index on two servers", a.fuel == b.fuel, a.fuel .. " vs " .. b.fuel)
	check("24 points of history", #a.h == 24 and #b.h == 24)
	local same = true
	for i = 1, 24 do
		same = same and a.h[i] == b.h[i]
	end
	check("same history on two servers", same)
	check("history ends at today's index", near(a.h[24], a.fuel, 6e-4))
	local lo, hi, evs, moved = 9, 0, 0, 0
	local prev = nil
	for d = 400000, 401500 do
		local w = F.FuelWalk(d)
		lo, hi = math.min(lo, w.fuel), math.max(hi, w.fuel)
		if w.ev then
			evs += 1
		end
		if prev and w.fuel ~= prev then
			moved += 1
		end
		prev = w.fuel
	end
	check("index stays 0.6-2", lo >= 0.6 and hi <= 2, lo .. ".." .. hi)
	check("index moves from day to day", moved > 1000, moved)
	check("spikes and crashes happen", evs > 50, evs)
	check("yesterday's history matches", near(F.FuelWalk(400100).fuel, F.FuelWalk(400101).h[23], 2e-3))
	check("FuelM is today's index", F.FuelM() == F.FuelWalk(F.GameDay()).fuel)
	local v = { id = 1, type = "truck", city = 1 }
	local V = F.ByKey.truck
	check("vFuel x fuel index", near(F.Fuel(v, 1000, 30), 1000 * V.km * F.FuelM(), 1e-6), F.Fuel(v, 1000, 30))
end

-- ---------- condition, wear, breakdown ----------
do
	local v = { id = 1, type = "truck", city = 1 }
	check("old vehicle: 100% condition", F.Cond(v) == 100)
	check("junk condition reads 100", F.Cond({ cond = 250 }) == 100 and F.Cond({ cond = -3 }) == 100)
	F.Wear(v, 1000, function() return 0.99 end)
	check("truck wears 4% per 1000 km", near(v.cond, 96), v.cond)
	local sh = { id = 2, type = "ship", city = 1 }
	F.Wear(sh, 2000, function() return 0.99 end)
	check("ship wears 1.5% per 1000 km", near(sh.cond, 97), sh.cond)
	local w = { id = 3, type = "truck", cond = 20, dep = 100, arr = 1100 }
	local msg = F.Wear(w, 0, function() return 0 end)
	check("breakdown under 40%: +15% leg", w.arr == 1250 and w.bd == 1 and msg ~= nil, w.arr)
	local ok = { id = 4, type = "truck", cond = 60, dep = 100, arr = 1100 }
	check("no breakdown above 40%", F.Wear(ok, 0, function() return 0 end) == nil and ok.arr == 1100)
	local s = { cash = 1e6, fleet = { { id = 5, type = "truck", city = 1 } } }
	F.EnsureWh(s, 1)
	local fine = F.Depart(s, s.fleet[1], 2)
	check("Depart wears the vehicle", fine and s.fleet[1].cond < 100, s.fleet[1].cond)
end

-- ---------- reputation tiers ----------
do
	local s = { cash = 0, fleet = {} }
	check("start tier Local Haulier", F.Tier(s).n == "Local Haulier" and F.Tier(s).i == 1)
	local log = {}
	F.Ton(s, "steel", 1500 / F.Tpu("steel"), log)
	check("1500 t: Regional Carrier", F.Tier(s).n == "Regional Carrier" and #log == 1, F.Tier(s).n)
	F.Ton(s, "steel", -5, log)
	F.Ton(s, "steel", 0 / 0, log)
	check("bad tonnes ignored", near(s.fx.tons, 1500))
	s.fx.tons = 150000
	check("Global Freight", F.Tier(s).disc == 0.1 and F.Tier(s).jobs == 40 and F.Tier(s).sv == 0.15)
	check("hire mult", near(F.HireM(s), (0.4 + 0.6 * F.FuelM()) * 0.9))
	check("slot cap 100 + 40", F.SlotCap(s) == 140)
	local delivered = { cash = 0, fleet = { { id = 9, type = "truck", from = 1, dest = 2, cargo = { g = "steel", q = 10 }, dep = clock - 10, arr = clock - 1 } } }
	F.Run(delivered)
	check("own delivery builds reputation", near(delivered.fx.tons, 10 * F.Tpu("steel")), delivered.fx and delivered.fx.tons)
end

-- ---------- service ----------
do
	local s = { cash = 1e6, fleet = { { id = 1, type = "truck", city = 1, paid = 60000, cond = 50 }, { id = 2, type = "truck", city = 1, paid = 60000, cond = 100 }, { id = 3, type = "truck", paid = 60000, cond = 10, arr = clock + 50 } } }
	local fee = F.Fee(s, s.fleet[1])
	check("fee = price x 1.5% x wear", fee == 450, fee)
	local ok, msg = F.Service(s, 1)
	check("service ok", ok and s.cash == 1e6 - 450 and s.fleet[1].cond == 100 and s.fx.svc == 450, msg)
	ok = F.Service(s, 1)
	check("second service refused (nothing to fix)", not ok and s.cash == 1e6 - 450)
	ok = F.Service(s, 3)
	check("no service on the road", not ok and s.fleet[3].cond == 10)
	s.cash = 10
	s.fleet[1].cond = 0
	ok = F.Service(s, "1")
	check("service needs the cash", not ok and s.cash == 10 and s.fleet[1].cond == 0)
	s.cash = 1e6
	s.fx.tons = 150000
	check("Global Freight service -15%", F.Fee(s, s.fleet[1]) == math.floor(60000 * 0.015 * 0.85 + 0.5), F.Fee(s, s.fleet[1]))
	ok = F.ServiceAll(s)
	check("service all: parked only", ok and s.fleet[1].cond == 100 and s.fleet[3].cond == 10)
	check("service all twice refused", not F.ServiceAll(s))
end

-- ---------- daily upkeep: once per day crossed (web accrue runs fxDay per game hour, offline too), never below zero ----------
do
	local s = { cash = 1e6, fleet = { { id = 1, type = "truck", city = 1, paid = 60000, cond = 100 }, { id = 2, type = "ship", city = 1, paid = 12e6, cond = 0 } } }
	check("old save: no back-charge on first tick", F.Day(s) == 0 and s.cash == 1e6)
	clock += 3600
	local want = 60000 * 3e-4 + 12e6 * 3e-4 * 2
	local paid = F.Day(s)
	check("one day of upkeep (worn x2)", near(paid, want) and near(s.cash, 1e6 - want), paid)
	check("same day: no second charge", F.Day(s) == 0)
	clock += 3600 * 50
	local c0 = s.cash
	F.Day(s)
	check("50 days offline: charged once per day (web accrue)", near(c0 - s.cash, 50 * want), c0 - s.cash)
	s.cash = 1000
	clock += 3600
	F.Day(s)
	check("upkeep never takes more than the cash", s.cash == 0)
	s.cash = -500
	clock += 3600
	F.Day(s)
	check("in debt: no upkeep taken", s.cash == -500)
	s.fx.day = "junk"
	F.FX(s)
	check("junk day reset", type(s.fx.day) == "number")
end

-- ---------- resale follows condition, never above what was paid ----------
do
	local v = { id = 1, type = "truck", city = 1, paid = 60000, cond = 50 }
	check("resale scaled by condition", F.SellP(v) == 18000, F.SellP(v))
	v.cond = 100
	check("full condition 60%", F.SellP(v) == 36000)
	v.cond = 1e9
	check("resale never above paid", F.SellP(v) <= 60000)
	local s = { cash = 0, fleet = { { id = 1, type = "truck", city = 1, paid = 60000, cond = 0 } } }
	s.cash = 1e6
	F.Service(s, 1)
	local spent = 1e6 - s.cash
	F.Sell(s, 1)
	check("service + sell never makes money", s.cash - 1e6 + spent <= 60000 and s.cash < 1e6 + 60000)
end

-- ---------- hired carriers: fee x fxHire, slot cap ----------
do
	local s = { cash = 1e9, fleet = {}, inv = {}, wh = {} }
	F.EnsureWh(s, 1)
	F.EnsureWh(s, 2)
	F.Inv(s, 1).steel = 1000
	local Q = L.Quote(s, 1, 1, 2, 100, "steel")
	s.fx = { tons = 150000 }
	local Q2 = L.Quote(s, 1, 1, 2, 100, "steel")
	check("quote takes the reputation discount", Q2.price < Q.price and near(Q2.price / Q.price, 0.9, 0.01), Q2.price .. "/" .. Q.price)
	s.hired = {}
	for i = 1, F.SlotCap(s) do
		s.hired[i] = { arr = clock + 999 }
	end
	local c0 = F.Inv(s, 1).steel
	local ok, msg = L.Hire(s, 1, 1, 2, "steel", 10)
	check("hire refused at the slot cap", not ok and msg == "Too many shipments in flight" and F.Inv(s, 1).steel == c0 and s.cash == 1e9, msg)
	table.remove(s.hired)
	ok = L.Hire(s, 1, 1, 2, "steel", 10)
	check("hire ok under the cap", ok)
end

if type(serverSrc) == "string" then
	check("server vsvc uses Fleet.Service", serverSrc:find("function handlers.vsvc%(player, s, id%)%s*return Fleet.Service%(s, id%)") ~= nil)
	check("server vsvcall uses Fleet.ServiceAll", serverSrc:find("function handlers.vsvcall%(player, s%)%s*return Fleet.ServiceAll%(s%)") ~= nil)
end

print(("freight: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

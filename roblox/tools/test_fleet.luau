-- Stub tests for Shared/Fleet.lua vehicle upgrades and resale (web FUP 1533, fupMig 1535, fupLv/fupM/fupCostL/fupCost/fupSpent
-- 1536-1540, fupBuy 1543, fupMaxCost/fupMax 1545-1548, vSellP/vSellOk/fxCond 11798-11799; capV 1541, legMs 1676).
-- Expected costs were made by running the web fupCostL in node.
-- Fleet.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_fleet.luau -a "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/server/Main.server.lua)"
local src, serverSrc = ...
assert(type(src) == "string" and #src > 1000, "pass Fleet.lua source as an argument (see header)")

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

local ResearchStub = {
	VehCap = function()
		return 1
	end,
	VehSpd = function()
		return 1
	end,
	Wh = function()
		return 1
	end,
}
local DipStub = {
	EmbOn = function(s, a, b)
		return a and b and a ~= b and s.gov and s.gov[a] and s.gov[a].emb and s.gov[a].emb[b] and true or false
	end,
}
local Stubs = {
	GameData = Data,
	Research = ResearchStub,
	Diplomacy = DipStub,
	Staff = {
		Has = function(s, k)
			return (s.heads or {})[k] == true
		end,
	},
	Civil = {
		Unh = function(s, ci)
			return (s.unhT or {})[ci] == true
		end,
	},
	HQ = {
		Ship = function(s)
			return s.hqShip or 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Fleet")
assert(f, err)
setfenv(f, env)
local F = f()

local function api(n)
	local ok = type(F[n]) == "function"
	check("Fleet." .. n .. " exists", ok)
	return ok
end
for _, n in ipairs({ "Mig", "Lv", "M", "UpCostL", "UpCost", "UpMaxCost", "UpSpent", "UpBuy", "UpMax", "Cond", "SellOk", "SellP", "Sell" }) do
	api(n)
end
if fail > 0 then
	print(("fleet: %d passed, %d failed"):format(pass, fail))
	error("fleet upgrade API missing")
end

-- web fupCostL numbers
check("cost spd 0", F.UpCostL("spd", 0) == 25000)
check("cost spd 1", F.UpCostL("spd", 1) == 40000)
check("cost spd 10", F.UpCostL("spd", 10) == 2748779, F.UpCostL("spd", 10))
check("cost spd 11 (x1.3 past 10)", F.UpCostL("spd", 11) == 3573413, F.UpCostL("spd", 11))
check("cost cap 19", F.UpCostL("cap", 19) == 34979311, F.UpCostL("cap", 19))

local function S(cash, fleet)
	return { cash = cash, fleet = fleet or {} }
end

-- buy one level: server-side price, cash and level
do
	local s = S(100000, { { id = 1, type = "truck", city = 1, paid = 60000 } })
	local ok = F.UpBuy(s, 1, "spd")
	check("buy spd ok", ok)
	check("buy spd level 1", F.Lv(s.fleet[1], "spd") == 1)
	check("buy spd cash", s.cash == 75000, s.cash)
	check("buy tracks paid", s.fleet[1].upPaid == 25000)
	check("speed mult", math.abs(F.M(s.fleet[1], "spd") - 1.08) < 1e-9)
	local ok2 = F.UpBuy(s, 1, "spd") -- 40000 left 75000
	check("buy 2nd", ok2 and s.cash == 35000)
	local ok3, m3 = F.UpBuy(s, 1, "spd") -- 64000 > 35000
	check("buy refused short of cash", not ok3 and s.cash == 35000 and F.Lv(s.fleet[1], "spd") == 2, m3)
	check("bad key refused", not F.UpBuy(s, 1, "zzz") and s.cash == 35000)
	check("unknown vehicle refused", not F.UpBuy(s, 99, "spd") and s.cash == 35000)
	check("string id ok", F.UpBuy(S(1e6, { { id = 4, type = "ship", city = 1 } }), "4", "cap"))
end

-- maxed vehicle
do
	local s = S(1e12, { { id = 1, type = "truck", city = 1, up = { spd = 20 } } })
	local ok = F.UpBuy(s, 1, "spd")
	check("maxed refused", not ok and s.cash == 1e12)
	check("maxed cost 0", F.UpCost(s.fleet[1], "spd") == 0)
	check("maxed Max refused", not F.UpMax(s, 1, "spd") and s.cash == 1e12)
	check("level clamp", F.Lv({ type = "truck", up = { spd = 999 } }, "spd") == 20 and F.Lv({ type = "truck", up = { spd = -4 } }, "spd") == 0)
	check("fractional level floors", F.Lv({ type = "truck", up = { cap = 3.7 } }, "cap") == 3)
	check("unknown type level 0", F.Lv({ type = "nope", up = { spd = 5 } }, "spd") == 0)
end

-- Max: all levels when the cash covers it, else as many as it covers
do
	local s = S(200000000, { { id = 1, type = "truck", city = 1 } })
	check("max cost all spd", F.UpMaxCost(s.fleet[1], "spd") == 121691215, F.UpMaxCost(s.fleet[1], "spd"))
	local ok = F.UpMax(s, 1, "spd")
	check("max all ok", ok and F.Lv(s.fleet[1], "spd") == 20)
	check("max all cash", s.cash == 200000000 - 121691215, s.cash)
	check("max all paid", s.fleet[1].upPaid == 121691215)
	local s2 = S(70000, { { id = 1, type = "truck", city = 1 } }) -- 25000 + 40000 = 65000, next 64000
	local ok2 = F.UpMax(s2, 1, "spd")
	check("max partial", ok2 and F.Lv(s2.fleet[1], "spd") == 2 and s2.cash == 5000, s2.cash)
	local s3 = S(100, { { id = 1, type = "truck", city = 1 } })
	check("max none affordable", not F.UpMax(s3, 1, "spd") and s3.cash == 100 and s3.fleet[1].up == nil)
end

-- upgrades change capacity and trip time
do
	local v0 = { id = 1, type = "truck", city = 1 }
	local v = { id = 2, type = "truck", city = 1, up = { cap = 5, spd = 5 } }
	check("capU with chassis", math.abs(F.CapU(v, "x", nil) - F.CapU(v0, "x", nil) * 1.6) < 1e-6)
	local a, b = F.LegSec(v0, 1, 2, nil), F.LegSec(v, 1, 2, nil)
	check("legSec with engine", math.abs(b - a / 1.4) < 1e-6, b)
end

-- fupMig: fleet-wide levels once, levels only, no cash, no resale credit
do
	local s = S(500, { { id = 1, type = "truck", city = 1, paid = 60000 }, { id = 2, type = "ship", city = 1, up = { spd = 1 } } })
	s.fup = { spd = 3, cap = 50 }
	F.Mig(s)
	check("mig sets flag", s.fupMig == 1)
	check("mig copies levels", F.Lv(s.fleet[1], "spd") == 3 and F.Lv(s.fleet[1], "cap") == 20 and s.fleet[1].up.cap == 20)
	check("mig keeps existing", s.fleet[2].up.spd == 1 and s.fleet[2].up.cap == nil)
	check("mig no cash", s.cash == 500)
	check("mig no resale credit", F.SellP(s.fleet[1]) == 36000, F.SellP(s.fleet[1]))
	s.fleet[1].up = nil
	s.fup = { spd = 9 }
	F.Mig(s)
	check("mig runs once", s.fleet[1].up == nil)
	local n = S(0, { { id = 1, type = "truck", city = 1 } })
	F.Mig(n)
	check("mig nothing to move", n.fupMig == 1 and n.fleet[1].up == nil)
end

-- resale: 60% of paid x condition + half the upgrades, never more than paid
do
	check("sellP base", F.SellP({ type = "truck", paid = 60000, city = 1 }) == 36000)
	check("sellP default paid", F.SellP({ type = "truck", city = 1 }) == 36000)
	check("sellP condition", F.SellP({ type = "truck", paid = 60000, cond = 50, city = 1 }) == 18000)
	check("sellP bad condition = 100", F.SellP({ type = "truck", paid = 60000, cond = 150, city = 1 }) == 36000)
	local s = S(1e9, { { id = 1, type = "truck", city = 1, paid = 60000 } })
	for _ = 1, 3 do
		F.UpBuy(s, 1, "spd")
		F.UpBuy(s, 1, "cap")
	end
	check("spent3", F.UpSpent(s.fleet[1]) == 283800)
	check("sellP with upgrades", F.SellP(s.fleet[1]) == 36000 + 141900, F.SellP(s.fleet[1]))
	check("sellP below cost paid", F.SellP(s.fleet[1]) <= 60000 + s.fleet[1].upPaid)
	local forged = { type = "truck", city = 1, paid = 60000, up = { spd = 20, cap = 20 }, upPaid = 1e15 }
	check("sellP forged upPaid capped by levels", F.SellP(forged) <= 36000 + F.UpSpent(forged) * 0.5 + 1)
	check("sellP negative paid", F.SellP({ type = "truck", city = 1, paid = -5e6 }) == 0)
end

-- sell rules: parked, empty, idle; one step; no double sell
do
	local busy = {
		{ arr = 1 },
		{ route = { from = 1, to = 2, g = "x" } },
		{ cargo = { g = "x", q = 1 } },
		{ job = 1 },
		{ lco = 1 },
		{ al = 1 },
		{ ish = 1 },
		{ hm = 0 },
		{ city = false },
	}
	for i, b in ipairs(busy) do
		local v = { id = 7, type = "truck", city = 1, paid = 60000 }
		for k, x in pairs(b) do
			v[k] = x ~= false and x or nil
		end
		local s = S(10, { v })
		local ok = F.Sell(s, 7)
		check("busy not sold " .. i, not ok and #s.fleet == 1 and s.cash == 10)
	end
	local s = S(10, { { id = 7, type = "truck", city = 1, paid = 60000 }, { id = 8, type = "truck", city = 1, paid = 60000 } })
	local ok = F.Sell(s, 7)
	check("sold", ok and s.cash == 36010 and #s.fleet == 1 and s.fleet[1].id == 8)
	local ok2 = F.Sell(s, 7)
	check("no double sell", not ok2 and s.cash == 36010 and #s.fleet == 1)
	check("sell unknown", not F.Sell(s, "nope") and s.cash == 36010)
end

-- server wiring (optional second argument)
-- embargoes block a manual dispatch with goods (web embWhy 4406 in dvGo 13546)
do
	local A, B
	for i, c in ipairs(Data.Cities) do
		if not A then
			A = i
		elseif not B and c.country ~= Data.Cities[A].country then
			B = i
		end
	end
	local ca, cb = Data.Cities[A].country, Data.Cities[B].country
	local s = { cash = 1e9, gov = {}, fleet = {} }
	check("EmbWhy empty with no embargo", F.EmbWhy(s, A, B) == "")
	s.gov[cb] = { emb = { [ca] = true } }
	local why = F.EmbWhy(s, A, B)
	check("EmbWhy names the embargo", why == ("%s has an embargo on goods from %s"):format(cb, ca), why)
	check("EmbWhy only one way", F.EmbWhy(s, B, A) == "")
	local v = { id = 1, type = Data.Vehicles and Data.Vehicles[1] and Data.Vehicles[1].key or "truck", city = A }
	local ok, msg = F.Depart(s, v, B, "steel", nil, true)
	check("Depart with goods refused by the embargo", ok == false and msg == why and v.city == A, msg)
end

-- wave 2: fleet value with condition (indAssets), fxMgr heads, fupMaxAll, uninhabitable cities (runFleet / routeStep), fxDay on join
do
	check("value uses condition", math.abs(F.Value(S(0, { { id = 1, type = "truck", city = 1, paid = 60000, cond = 50 } })) - 60000 * 0.6 * 0.8) < 1e-6)
	check("value full condition", math.abs(F.Value(S(0, { { id = 1, type = "truck", city = 1, paid = 60000 } })) - 36000) < 1e-6)
	-- Trucking head: idle trucks under 45%; Depot head: any idle vehicle under 99.5%
	local s = S(1e6, { { id = 1, type = "truck", city = 1, paid = 60000, cond = 50 }, { id = 2, type = "truck", city = 1, paid = 60000, cond = 30 } })
	s.heads = { truck = true }
	check("trucking head skips 50%", not F.Mgr(s, s.fleet[1]) and s.fleet[1].cond == 50)
	check("trucking head services 30%", F.Mgr(s, s.fleet[2]) and s.fleet[2].cond == 100 and s.cash < 1e6)
	s.heads = { depot = true }
	check("depot head services 50%", F.Mgr(s, s.fleet[1]) and s.fleet[1].cond == 100)
	s.heads = {}
	s.fleet[1].cond = 10
	check("no head: no service", not F.Mgr(s, s.fleet[1]))
	-- max all trucks, cheapest levels first, ships untouched
	local m = S(25000 + 25000 + 1, { { id = 1, type = "truck", city = 1 }, { id = 2, type = "ship", city = 1 } })
	local ok = F.MaxAll(m)
	check("max all buys cheapest levels", ok and F.Lv(m.fleet[1], "spd") + F.Lv(m.fleet[1], "cap") >= 1 and F.Lv(m.fleet[2], "spd") == 0, m.cash)
	check("max all no trucks", not F.MaxAll(S(1e9, { { id = 2, type = "ship", city = 1 } })))
	-- uninhabitable destination: arrive, park, keep cargo; route paused; unload once habitable
	local u = S(1e9, { { id = 1, type = "truck", city = nil, from = 1, dest = 2, dep = os.time() - 100, arr = os.time() - 1, cargo = { g = "steel", q = 10 }, route = { from = 1, to = 2, g = "steel" } } })
	u.inv = {}
	u.unhT = { [2] = true }
	local lg = F.Run(u)
	local v = u.fleet[1]
	check("holds cargo in an uninhabitable city", v.city == 2 and v.cargo ~= nil and not v.arr and ((u.inv["2"] or {}).steel or 0) == 0, lg[1])
	check("route paused text", (F.RouteWhy(u, v) or ""):find("uninhabitable") ~= nil)
	u.unhT = {}
	F.Run(u)
	check("unloads once habitable", v.cargo == nil or v.cargo.q ~= 10)
	-- fxDay: an unset day marker (0) starts the clock without charging
	local d = S(1e6, { { id = 1, type = "truck", city = 1, paid = 60000 } })
	d.fx = { tons = 0, paid = 0, svc = 0, day = 0 }
	check("join: no charge", F.Day(d, os.time()) == 0 and d.cash == 1e6)
	check("same day: no charge", F.Day(d, os.time()) == 0)
	check("next day: charged", F.Day(d, os.time() + 7 * 24 * 3600) > 0)
end

if type(serverSrc) == "string" then
	check("server sendveh checks embargoes", serverSrc:find("return Fleet.Depart%(s, v, to, g, nil, true%)") ~= nil)
	check("server sellveh uses Fleet.Sell", serverSrc:find("function handlers.sellveh%(player, s, id%)%s*return Fleet.Sell%(s, id%)") ~= nil)
	check("server vup", serverSrc:find("function handlers.vup%(") ~= nil and serverSrc:find("Fleet.UpBuy%(s, id, k%)") ~= nil)
	check("server vupmax", serverSrc:find("function handlers.vupmax%(") ~= nil and serverSrc:find("Fleet.UpMax%(s, id, k%)") ~= nil)
	check("server runs fupMig on load", serverSrc:find("Fleet.Mig%(s%)") ~= nil)
	check("ships sell in every city (web)", serverSrc:find("Ships need a size 3+", 1, true) == nil)
	check("auto-line off after every load (web S.aline = false)", serverSrc:find("s.aline = nil -- web: Auto-line is off after every load", 1, true) ~= nil)
	check("server vupall", serverSrc:find("Fleet.MaxAll(s)", 1, true) ~= nil)
	check("old sale price gone", serverSrc:find("%(v.paid or Fleet.ByKey%[v.type%].cost%) %* 0.6") == nil)
end

-- Fleet.Day: persisted f.day stops double charges; missed days (offline / at join) are charged once each, capped at 720
do
	local T = 3600 * 500000
	local s = S(1e9, { { id = 1, type = "truck", city = 1 } })
	local f = F.FX(s)
	f.day = F.GameDay(T)
	local u = F.Upkeep(s.fleet[1])
	check("same day: no charge", F.Day(s, T + 10) == 0 and s.cash == 1e9)
	local c0 = s.cash
	local p1 = F.Day(s, T + 3600)
	check("rejoin after one day boundary pays once", math.abs(p1 - u) < 1e-6 and math.abs(s.cash - (c0 - u)) < 1e-6, p1)
	check("calling again the same day pays nothing", F.Day(s, T + 3700) == 0)
	-- fresh session table (as after a rejoin) with the saved marker: no repeat charge
	local s2 = S(1e9, s.fleet)
	s2.fx = s.fx
	check("rejoin same day: no double charge", F.Day(s2, T + 3800) == 0 and s2.cash == 1e9)
	local p3 = F.Day(s, T + 3600 * 4)
	check("three missed days charged three times", math.abs(p3 - 3 * u) < 1e-3 * u, p3)
	local p4 = F.Day(s, T + 3600 * 2000)
	check("missed days capped at 720", math.abs(p4 - 720 * u) < 1e-3 * u, p4)
end

print(("fleet: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("fleet tests failed")
end

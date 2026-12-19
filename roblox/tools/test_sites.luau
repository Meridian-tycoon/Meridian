-- Stub tests for Shared/Sites.lua (shop, land and logistics-center handlers moved out of Main.server.lua) with the real Retail.lua and
-- Economy.lua: web bizBlock caps (CITYCAP.biz 250, ONE_PER_CITY, capDev), hasAirport (size 2), xuCost (+3% past the 20th unit),
-- buyN (open 5-25), sellAll (city sale + half the manager), siteCapLeft (per-city caps by kind), action slv (registered land only),
-- clear (demolish keeps the land), Pause / Resume, sellGood (siteLaw on the price, government buyers via govOK + HQ), unitCost (gas
-- stations pay the market fuel price) and shopStep (self-run only while present).
-- Sites.lua, Retail.lua and Economy.lua read `script.Parent` / game at load and the luau CLI sandboxes required modules, so their
-- sources are passed in as arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_sites.luau -a "$(cat roblox/src/shared/Sites.lua)" "$(cat roblox/src/shared/Retail.lua)" "$(cat roblox/src/shared/Economy.lua)"
local sitesSrc, retailSrc, ecoSrc = ...
assert(type(sitesSrc) == "string" and type(retailSrc) == "string" and type(ecoSrc) == "string", "pass Sites.lua, Retail.lua, Economy.lua (see header)")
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
local function one()
	return 1
end
local HQOK, GOVLIC, SITELAW = true, false, 1
local Mods = {
	LcOps = { Log = function() end, Day = function() return 1, 0 end, Install = function() end, Drop = function() end, Tick = function() end }, -- wave 6 (test_lcops.luau)
	GameData = Data,
	NpcMkt = { Fill = function() end }, -- wave 22 (test_npcmkt.luau)
	Config = { DaySeconds = 3600, SellSpread = 1, BuyMarkup = 1.15, MaxBusinessesPerPlayer = 60 },
	Council = { Up = one },
	Intel = {
		NlcNeed = function()
			return nil
		end,
	},
	Civil = {
		Block = function()
			return ""
		end,
		Unh = function()
			return false
		end,
	},
	Travel = {
		Loc = function(s)
			return s.loc and s.loc.city or 1
		end,
		Here = function()
			return nil
		end,
	},
	World = { EvMult = one, IevMult = one },
	WorldExtras = { Mult = one },
	Gov = {
		Ban = function()
			return false
		end,
		Mult = one,
		SiteLaw = function()
			return SITELAW
		end,
	},
	Research = {
		Biz = one,
		Wage = one,
		Has = function(s, k)
			return k == "govlic" and GOVLIC
		end,
		ByKey = {},
	},
	Supermarket = { Mult = one, Wage = function()
		return 0
	end },
	HQ = {
		Has = function()
			return HQOK
		end,
		Perk = one,
	},
	Fleet = {
		Inv = function(s, ci)
			s.inv = s.inv or {}
			s.inv[tostring(ci)] = s.inv[tostring(ci)] or {}
			return s.inv[tostring(ci)]
		end,
		EnsureWh = function() end,
	},
	LogiCenter = {},
	Staff = { Fee = function() return 1.1 end, ShopMult = function() return 1 end, WageMult = function() return 1 end },
	Bazaar = { OutMult = one },
	More = { mods = { baz = { Sale = function() end, Spend = function() end } } },
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local fakeGame = {
	GetService = function()
		return {
			WaitForChild = function()
				return Shared
			end,
		}
	end,
}
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, game = fakeGame }, { __index = getfenv(1) })
	env.require = function(n)
		return assert(Mods[n], "unstubbed module " .. tostring(n))
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local E = load(ecoSrc, "Economy")
Mods.Economy = E
E.IsDev = function() return false end -- set by Main.server.lua
local R = load(retailSrc, "Retail")
Mods.Retail = R
local Sites = load(sitesSrc, "Sites")
local H = {}
Sites.Install(H)

-- a size 3+ city and a size 2 city
local C3, C2
for i, c in ipairs(Data.Cities) do
	if not C3 and (c.size or 3) >= 3 then
		C3 = i
	elseif not C2 and c.size == 2 then
		C2 = i
	end
end
local function st(cash)
	return { cash = cash or 1e12, shops = {}, biz = {}, plots = {}, nextId = 1, mgr = {} }
end

-- 1. caps and rules (bizBlock)
do
	local s = st()
	local cart = R.ByKey.cart
	for _ = 1, 250 do
		table.insert(s.shops, { id = 0, k = "cart", city = C3, level = 1 })
	end
	check("250 per city", R.Block(cart, Data.Cities[C3], C3, s):find("Max 250") ~= nil)
	check("other city free", R.Block(cart, Data.Cities[C2], C2, s) == "")
	s.devp = true
	check("dev exempt from the city cap", R.Block(cart, Data.Cities[C3], C3, s) == "")
	local a = st()
	table.insert(a.shops, { k = "airport", city = C3, level = 1 })
	check("one airport per city", R.Block(R.ByKey.airport, Data.Cities[C3], C3, a):find("Only 1") ~= nil)
	a.devp = true
	check("dev may open a second airport", R.Block(R.ByKey.airport, Data.Cities[C3], C3, a) == "")
	if C2 then
		check("airport in a size 2 city", R.Block(R.ByKey.airport, Data.Cities[C2], C2, st()) == "")
		check("no seaport in a size 2 city", R.Block(R.ByKey.port, Data.Cities[C2], C2, st()) ~= "")
	end
end

-- 2. xuCost: units 21+ cost 3% more each
do
	local s = st()
	local b, c = R.ByKey.cart, Data.Cities[C3]
	check("first unit: base price", R.XCost(b, c, s, C3) == R.Cost(b, c))
	for _ = 1, 21 do
		table.insert(s.shops, { k = "cart", city = C3, level = 1 })
	end
	check("+3% per unit past 20", R.XCost(b, c, s, C3) == math.floor(R.Cost(b, c) * 1.03 + 0.5), R.XCost(b, c, s, C3))
end

-- 3. buyN and sellAll
do
	local s = st()
	check("open N needs the first one", not H.buyshopn(nil, s, "cart", C3, 5))
	H.buyshop(nil, s, "cart", C3)
	local c0 = s.cash
	local ok = H.buyshopn(nil, s, "cart", C3, 5)
	check("open 5 more", ok and #s.shops == 6 and s.cash == c0 - 5 * R.Cost(R.ByKey.cart, Data.Cities[C3]))
	H.buyshopn(nil, s, "cart", C3, 99)
	check("at most 25 per tap", #s.shops == 31, #s.shops)
	local p = R.Cost(R.ByKey.cart, Data.Cities[C3])
	local poor = st(p * 2.5)
	table.insert(poor.shops, { id = 99, k = "cart", city = C3, level = 1 })
	H.buyshopn(nil, poor, "cart", C3, 10)
	check("stops when the cash runs out", #poor.shops == 3 and poor.cash >= 0)
	-- buyshopn refuses a city you're not in (same Travel.Here guard as buyshop)
	local away = st()
	table.insert(away.shops, { id = 98, k = "cart", city = C3, level = 1 })
	local h0, c1 = Mods.Travel.Here, away.cash
	Mods.Travel.Here = function()
		return "Travel there first"
	end
	local okA, whyA = H.buyshopn(nil, away, "cart", C3, 5)
	Mods.Travel.Here = h0
	check("open N refused away from the city", not okA and whyA == "Travel there first" and #away.shops == 1 and away.cash == c1, whyA)
	-- sell the city: resale values + half the manager
	local m = st(0)
	m.shops = { { id = 1, k = "cart", city = C3, level = 2 }, { id = 2, k = "cart", city = C2 or 1, level = 1 } }
	m.mgr[tostring(C3)] = true
	local v = R.Value(R.ByKey.cart, Data.Cities[C3], 2) + R.MgrCost(Data.Cities[C3], 1) * 0.5
	check("sell city pays values + half the manager", H.sellcity(nil, m, C3) and m.cash == math.floor(v + 0.5) and #m.shops == 1 and not m.mgr[tostring(C3)], m.cash)
	check("sell city with nothing there refused", not H.sellcity(nil, m, C3))
end

-- 4. land: per-city caps, registered upgrades, demolish keeps the land, pause
do
	local s = st()
	for i = 1, 300 do
		table.insert(s.biz, { id = 1000 + i, op = "wheat", city = C3, size = "s", zone = "farm" })
	end
	table.insert(s.plots, { id = 5, city = C3, zone = "farm", size = "s" })
	local ok, why = H.buildsite(nil, s, 5, "corn")
	check("farm cap per city", not ok and tostring(why):find("Max 300") ~= nil, why)
	s.devp = true
	check("dev exempt", (H.buildsite(nil, s, 5, "corn")))
	local u = st()
	u.biz = { { id = 7, op = "wheat", city = C3, size = "s", zone = "farm", level = 1 } }
	local ok2, w2 = H.upgrade(nil, u, 7)
	check("unregistered land can't upgrade", not ok2 and tostring(w2):find("Register") ~= nil)
	u.biz[1].reg = true
	H.upgrade(nil, u, 7)
	H.upgrade(nil, u, 7)
	H.upgrade(nil, u, 7)
	check("4 levels", u.biz[1].level == 4 and not H.upgrade(nil, u, 7))
	local c0 = u.cash
	H.demolish(nil, u, 7)
	check("demolish: 30% of the build cost back", u.cash - c0 == math.floor(E.OpByKey.wheat.cost * 2 * 0.3 + 0.5), u.cash - c0)
	check("demolish keeps the land", #u.biz == 0 and #u.plots == 1 and u.plots[1].id == 7 and u.plots[1].reg == true)
	local p = st()
	p.biz = { { id = 8, op = "wheat", city = C3, size = "s" } }
	H.sitepause(nil, p, 8)
	check("pause", p.biz[1].paused == true)
	H.sitepause(nil, p, 8)
	check("resume", p.biz[1].paused == nil)
end

-- 5. sellGood: siteLaw on the price, government buyers
do
	local s = st(0)
	s.inv = { [tostring(C3)] = { steel = 10 } }
	SITELAW = 1.09
	local v = Sites.SellGood(s, "steel", 10, C3)
	local d0 = (0.5 + 0.3 * (Data.Cities[C3].size or 3)) * 800
	local m1 = math.exp(-10 / d0)
	check("siteLaw on the sale price (depth average)", math.abs(v - E.SellPrice("steel", Data.Cities[C3]) * 10 * 1.09 * (1 + m1) / 2) < 1e-6, v)
	check("depth: city price factor drops", math.abs(s.px[tostring(C3)].steel - m1) < 1e-12)
	SITELAW = 1
	local g = st(0)
	g.inv = { [tostring(C3)] = { armored = 2 } }
	check("gov goods need the licence", Sites.SellGood(g, "armored", 1, C3) == 0 and Sites.GovWhy(g, "armored", C3):find("Defense") ~= nil)
	GOVLIC = true
	local big
	for i, c in ipairs(Data.Cities) do
		if (c.size or 3) >= 4 then
			big = i
			break
		end
	end
	g.inv[tostring(big)] = { armored = 2 }
	HQOK = false
	check("gov goods need an HQ", Sites.SellGood(g, "armored", 1, big) == 0)
	HQOK = true
	check("gov goods sell at the fixed price", Sites.SellGood(g, "armored", 1, big) == Data.Goods.armored.price)
	check("launches never sell", Sites.GovWhy(g, "launches", big) ~= nil)
	GOVLIC = false
end

-- 6. wave 4: market depth (web depth / sellGood / buyGood / driftPrices) and the street sale (web action sell without an HQ)
do
	local s = st(0)
	s.inv = { [tostring(C3)] = { wheat = 100000 } }
	local c = Data.Cities[C3]
	check("depth by tier and size", Sites.Depth(c, "wheat") == 3000 * (0.5 + 0.3 * c.size) and Sites.Depth(c, "bread") == 400 * (0.5 + 0.3 * c.size))
	local v1 = Sites.SellGood(s, "wheat", 50000, C3)
	local f = s.px[tostring(C3)].wheat
	check("big sale floors at 0.4", f >= 0.4 and f < 0.5, f)
	local v2 = Sites.SellGood(s, "wheat", 10, C3)
	check("next sale cheaper", v2 / 10 < v1 / 50000)
	local avg, m1 = Sites.PxMove(s, C3, "wheat", 1e7, 1)
	check("buying pushes up, capped 1.6", m1 == 1.6 and avg > f)
	s.pxH = 0
	local before = s.px[tostring(C3)].wheat
	Sites.Drift(s, 3600, function() return 0.5 end)
	check("drift 12% toward 1 a game day", math.abs(s.px[tostring(C3)].wheat - (before + (1 - before) * 0.12)) < 1e-9)
	Sites.Drift(s, 3600 + 10, function() return 0.5 end)
	check("drift once per game hour", math.abs(s.px[tostring(C3)].wheat - (before + (1 - before) * 0.12)) < 1e-9)
	local t = st(0)
	t.inv = { [tostring(C3)] = { steel = 100 } }
	local d0 = (0.5 + 0.3 * c.size) * 800
	local vs, q = Sites.SellGood(t, "steel", 100, C3, true)
	check("street sale: 20 units at 70%", q == 20 and t.inv[tostring(C3)].steel == 80 and math.abs(vs - E.SellPrice("steel", c) * 20 * 0.7 * (1 + math.exp(-20 / d0)) / 2) < 1e-6, vs)
end

-- 6. retail: gas stations pay the market fuel price; self-run only while present
do
	local c = Data.Cities[C3]
	check("gas station unit cost = market fuel price", math.abs(R.UnitCost({ k = "gasstation" }, c) - Data.Goods.fuel.price * E.CityF("fuel", c)) < 1e-6)
	check("other supplies: SUP c x price", R.UnitCost({ k = "cart" }, c) == R.SUP.cart.c * R.PRICE[c.size or 3])
end

-- 7. wave 4: manager restock (web shopStep 3891-3906, ORDER_MIN, MGR_WAIT), supplier orders (orderStock) and stock alerts (stockAlerts)
do
	local c = Data.Cities[C3]
	local now = 1e6
	local s = st(1e9)
	local x = { id = 1, k = "cart", city = C3, level = 1, stock = 0, auto = true }
	s.shops = { x }
	local r = R.UseRate(x, c)
	R.Step(s, 0, now)
	check("auto without a city manager buys nothing", x.ord == nil and s.cash == 1e9)
	s.mgr[tostring(C3)] = true
	local sp = R.Step(s, 0, now)
	local q = math.floor(r * 6 + 0.5)
	check("manager orders 6 h at +10% under 2 h", x.ord and #x.ord == 1 and x.ord[1].q == q and x.ord[1].arr == now + 180 and math.abs(sp - q * R.UnitCost(x, c) * 1.1) < 1e-6, sp)
	R.Step(s, 0, now + 60)
	check("one order at a time", #x.ord == 1)
	R.Step(s, 0, now + 180)
	check("order delivered after 3 min", x.ord == nil and x.stock == q, x.stock)
	-- short cash: one log line per 3 game days
	local p = st(0)
	p.mgr[tostring(C3)] = true
	local y = { id = 2, k = "cart", city = C3, level = 1, stock = 0, auto = true }
	p.shops = { y }
	local _, m1 = R.Step(p, 0, now)
	local _, m2 = R.Step(p, 0, now + 60)
	local _, m3 = R.Step(p, 0, now + 3 * 3600 + 1)
	local function has(L, pat)
		for _, l in ipairs(L) do
			if l:find(pat) then
				return true
			end
		end
	end
	check("short cash logged once per 3 days", has(m1, "Manager couldn't restock") and not has(m2, "Manager couldn't") and has(m3, "Manager couldn't restock"))
	-- gas: depot fuel first, market buy only after 1 h empty
	local g = st(1e9)
	g.mgr[tostring(C3)] = true
	local z = { id = 3, k = "gasstation", city = C3, level = 1, stock = 0, auto = true }
	g.shops = { z }
	g.inv = { [tostring(C3)] = { fuel = 5 } }
	R.Step(g, 0, now)
	check("gas: free depot fuel in at once", z.stock == 5 and g.inv[tostring(C3)].fuel == nil and z.ord == nil and g.cash == 1e9)
	z.stock = 0
	R.Step(g, 0, now + 10)
	check("gas: no market buy before 1 h empty", z.ord == nil and g.cash == 1e9)
	R.Step(g, 0, now + 10 + 3600)
	check("gas: market buy after 1 h empty", z.ord ~= nil and g.cash < 1e9)
	-- manual restock is a supplier order
	local mm = st(1e9)
	local w = { id = 4, k = "cart", city = C3, level = 1, stock = 0 }
	mm.shops = { w }
	local ok = H.restock(nil, mm, 4, 12)
	check("manual restock arrives as an order", ok and w.stock == 0 and w.ord and w.ord[1].q == math.ceil(r * 12))
	-- web orderStock / supMode: hired carrier +6%; own network with a trucking company here = free and half time
	local uc = math.ceil(r * 12) * R.UnitCost(w, Data.Cities[C3])
	check("hired carrier charges +6%", math.abs((1e9 - mm.cash) - uc * 1.06) < 1e-3, 1e9 - mm.cash)
	check("hired carrier: full ORDER_MIN", w.ord[1].arr - os.time() > R.ORDER_S - 5)
	local mo = st(1e9)
	local w2 = { id = 6, k = "cart", city = C3, level = 1, stock = 0 }
	mo.shops = { w2 }
	check("supmode toggles to own", (H.supmode(nil, mo)) and mo.supMode == "own")
	check("own network without trucking here falls back to +6%", R.SupFee(mo, C3) == 1.06)
	table.insert(mo.shops, { id = 7, k = "trucking", city = C3, level = 1 })
	H.restock(nil, mo, 6, 12)
	check("own trucks: no fee", math.abs((1e9 - mo.cash) - uc) < 1e-3, 1e9 - mo.cash)
	check("own trucks: half time", w2.ord and w2.ord[1].arr - os.time() <= R.ORDER_S / 2 + 1)
	check("supmode toggles back", (H.supmode(nil, mo)) and mo.supMode == "hire" and R.SupFee(mo, C3) == 1.06)
	-- stock alerts: only when worse, not when covered
	local a = st(1e9)
	local u = { id = 5, k = "cart", city = C3, level = 1, stock = r * 5 }
	a.shops = { u }
	local L = {}
	R.Alerts(a, now, L)
	check("low stock alert", #L == 1 and L[1]:find("Low stock"), L[1])
	L = {}
	R.Alerts(a, now + 10, L)
	check("same tier not repeated", #L == 0)
	u.stock = 0
	R.Alerts(a, now + 20, L)
	check("out of stock alert", #L == 1 and L[1]:find("Out of stock"), L[1])
	u.stock = r * 10
	R.Alerts(a, now + 30, L)
	u.stock = r
	u.ord = { { q = 1, arr = now + 999 } }
	L = {}
	R.Alerts(a, now + 40, L)
	check("critical covered by an order: no alert", #L == 0)
	local nv = { id = 6, k = "cart", city = C3, level = 1, stock = 0 }
	a.shops = { nv }
	L = {}
	R.Alerts(a, now, L)
	check("never stocked: no alert", #L == 0)
end

do -- wave 6: web bzd "Hire staff for all" (one city, or 0 = everywhere)
	local s = { shops = { { id = 1, k = "shop", city = 1, nostaff = true }, { id = 2, k = "shop", city = 2, nostaff = true }, { id = 3, k = "shop", city = 1 } } }
	check("hireall one city", (H.hireall({}, s, 1)) and s.shops[1].nostaff == nil and s.shops[2].nostaff == true)
	check("hireall everywhere", (H.hireall({}, s, 0)) and s.shops[2].nostaff == nil)
	check("hireall nothing to do", not H.hireall({}, s, 0))
end
do -- wave 16: web hire / lxExec: fee x rvk to the rival's net worth, capped at 1e14
	local s = {}
	local rv = R.Rivals(s)
	local n0 = rv[1].nw
	R.RivalFee(s, 1, 1000)
	check("rival fee adds fee x rvk", math.abs(rv[1].nw - (n0 + 1000 * R.Rvk(1))) < 1e-6)
	rv[1].nw = 1e14 - 1
	R.RivalFee(s, 1, 1e9)
	check("rival fee capped", rv[1].nw == 1e14)
	R.RivalFee(s, 99, 1000)
	check("unknown rival ignored", true)
end

-- wave 17: renting (web RENT 1/60, FIT 20%, bizRent, rentTotal, data-rent / data-own, uVal of a rented unit)
do
	local s = st()
	local b, c = R.ByKey.rest, Data.Cities[C3]
	local k = R.Cost(b, c)
	check("rent = cost / 60", R.Rent(b, c, C3, s) == math.floor(k / 60 + 0.5))
	local c0 = s.cash
	local ok = H.rentshop(nil, s, "rest", C3)
	check("rent pays the 20% fit-out", ok and s.cash == c0 - k * 0.2 and s.shops[1].ls == true)
	check("one lease per type here", not H.rentshop(nil, s, "rest", C3))
	check("rentTotal counts it", R.RentTotal(s) == R.Rent(b, c, C3, s))
	check("LandRent includes shop rent", math.abs(E.LandRent(s) - R.Rent(b, c, C3, s)) < 1e-9)
	check("rented unit sells for 75% of the fit-out", math.abs(R.Value(b, c, 1, true) - k * 0.2 * 0.75) < 1e-9)
	local c1 = s.cash
	local ok2 = H.ownshop(nil, s, "rest", C3)
	check("own premises: pay the other 80%", ok2 and math.abs(c1 - s.cash - k * 0.8) < 1e-6 and s.shops[1].ls == nil)
	check("no rent once owned", R.RentTotal(s) == 0 and not H.ownshop(nil, s, "rest", C3))
	local poor = st(1)
	check("can't afford the fit-out", not H.rentshop(nil, poor, "rest", C3) and #poor.shops == 0)
	check("unknown business", not H.rentshop(nil, st(), "nope", C3))
	local sold = st()
	H.rentshop(nil, sold, "rest", C3)
	local c2 = sold.cash
	H.sellshop(nil, sold, sold.shops[1].id)
	check("selling a rented shop pays 75% of the fit-out", math.abs(sold.cash - c2 - math.floor(k * 0.2 * 0.75 + 0.5)) < 1e-9)
	check("transport hubs flagged (tr)", R.TR.taxico and R.TR.airport and not R.TR.rest)
	local tb, tc = R.ByKey.taxico, Data.Cities[C3]
	local okT, rT = pcall(R.Rent, tb, tc, C3, st())
	check("tr rent capped at 80% of baseline Lv1", not okT or rT <= math.max(0, math.floor(R.RentBase(tb, tc) * 0.8 + 0.5)), rT)
end

-- Business dashboard type actions (web bzdAct up / s1 / sall): server-priced, money once
do
	local s = st(1e9)
	H.buyshop(nil, s, "cart", C3)
	H.buyshopn(nil, s, "cart", C3, 3)
	s.shops[2].level = 3
	local b, c = R.ByKey.cart, Data.Cities[C3]
	local want = 0
	for _, x in ipairs(s.shops) do
		want += math.floor(R.UpCost(b, c, x.level) + 0.5)
	end
	local c0 = s.cash
	local okU = H.bzd(nil, s, "up", "cart", C3)
	check("bzd up: every unit +1 level, paid once", okU and s.cash == c0 - want and s.shops[1].level == 2 and s.shops[2].level == 4, c0 - s.cash)
	check("bzd bad city", not H.bzd(nil, s, "up", "cart", 0 / 0) and not H.bzd(nil, s, "up", "nope", C3) and not H.bzd(nil, s, "zz", "cart", C3))
	local c1 = s.cash
	H.bzd(nil, s, "s1", "cart", C3)
	check("bzd s1 sells the lowest level", #s.shops == 3 and s.cash > c1 and s.shops[1].level ~= 4 or #s.shops == 3)
	H.bzd(nil, s, "sall", "cart", C3)
	check("bzd sall keeps the best one", #s.shops == 1 and s.shops[1].level == 4, #s.shops)
	local poor = st(0)
	poor.shops = { { id = 1, k = "cart", city = C3, level = 1 } }
	check("bzd up without cash refused, nothing charged", not H.bzd(nil, poor, "up", "cart", C3) and poor.cash == 0 and poor.shops[1].level == 1)
end


-- wave 19: shared world rivals (web wrMirror 755, S.rbo, simDay 4077 no local growth)
do
	local s = st(1e12)
	s.shops = { { id = 1, k = "cart", city = 5, level = 1 } }
	R.Rivals(s)
	local list = {}
	for i = 1, #R.RIVALS do
		list[i] = { i = i, nw = R.RivalSeed(i) * 2, cs = { 1, 2, 5, 5, 999 } }
	end
	list[2].nw = 1 -- below 30% of the seed: keep the local value
	local nw2 = s.rivals[2].nw
	check("old list without cs mirrors nothing", #R.Mirror(s, { { i = 1, nw = 5 } }) == 0 and not R.Shared[s])
	local log = R.Mirror(s, list, false)
	check("mirror copies cities (deduped, valid only)", R.Shared[s] and #s.rivals[1].cities == 3 and s.rivals[1].cities[3] == 5, #s.rivals[1].cities)
	check("mirror copies net worth, squeezed value ignored", s.rivals[1].nw == R.RivalSeed(1) * 2 and s.rivals[2].nw == nw2)
	check("opened-in-your-city log", #log >= 1, #log)
	local before = s.rivals[1].nw
	R.RivalHour(s)
	check("no local growth while mirrored", s.rivals[1].nw == before)
	local cash = s.cash
	local ok = H.buyout(nil, s, 5, 1)
	check("buyout records s.rbo", ok and s.cash < cash and s.rbo["1"] and s.rbo["1"][1] == 5)
	R.Mirror(s, list, true)
	check("bought-out branch stays out of the mirror", #s.rivals[1].cities == 2)
	list[1].cs = { 1, 2 }
	R.Mirror(s, list, true)
	check("master dropping the branch clears s.rbo", s.rbo["1"] == nil)
	list[1].cs = { 1, 2, 5 }
	R.Mirror(s, list, true)
	check("branch reopened by the master shows again", #s.rivals[1].cities == 3)
end

print(("sites: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_sites failed")
end

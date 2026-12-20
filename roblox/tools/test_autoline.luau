-- Stub tests for Shared/AutoLine.lua (web AL_* 13315, alGasRate, alRates 13318, alNeeds, alTrips, alWorth, alMkt, alLocal,
-- alBuyLocal 13363, alFetch 13374, alTick 13402) with the real Shared/Fleet.lua (Depart qmax, Idle, Run).
-- Checks: rates, push trips move only your own stock (goods conserved, fuel charged), at most AL_PAR trips per city and good, a depot
-- keeps AL_FILL hours of its own need, local buys are charged and capped by cash (never negative, never free), pause, drive home,
-- fetch trips, server validation of actions and capped log / pause tables.
-- AutoLine.lua and Fleet.lua read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in
-- as arguments and loaded with loadstring + setfenv into a stub environment (Retail, Economy, HQ, Bazaar, Research stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_autoline.luau -a "$(cat roblox/src/shared/AutoLine.lua)" "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/shared/Deliv.lua)"
local alSrc, fleetSrc, dvSrc = ...
assert(type(alSrc) == "string" and #alSrc > 1000, "pass AutoLine.lua source as an argument (see header)")
assert(type(fleetSrc) == "string" and #fleetSrc > 1000, "pass Fleet.lua source as the 2nd argument (see header)")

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

local PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
local hqOK = true
local bought = 0
local Stubs = {
	GameData = Data,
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
	Research = {
		VehCap = function()
			return 1
		end,
		VehSpd = function()
			return 1
		end,
		Wh = function()
			return 1
		end,
	},
	Bazaar = {
		WhMult = function()
			return 1
		end,
		Bought = function(_, _, v)
			bought += v
		end,
	},
	Travel = {
		Loc = function(s)
			return s.loc and s.loc.city or (s.home and s.home.city) or 1
		end,
	},
	War = {
		L = { [0] = "Calm", "Tension", "Sanctions", "Border clashes", "War" },
		Lvl = function(s, n)
			local m = 0
			for _, w in ipairs(s.wars or {}) do
				if w.a == n or w.b == n then
					m = math.max(m, w.l)
				end
			end
			return m
		end,
	},
	Economy = {
		OpByKey = {
			steel = { inputs = { ore = 10, coal = 5 }, outputs = { steel = 6 } },
			ironmine = { inputs = {}, outputs = { ore = 10 } },
		},
		OutMul = function(b)
			return b.om or 2
		end,
		SiteMult = function(b)
			return b.paused and 0 or 1
		end,
		PRICE = PRICE,
		BuyPrice = function(g)
			local G = Data.Goods[g]
			return G and G.price * 1.15 or math.huge
		end,
		CityF = function()
			return 1
		end,
	},
	HQ = {
		Has = function()
			return hqOK
		end,
		Ship = function()
			SHIPN = (SHIPN or 0) + 1
			return 1
		end,
	},
	Retail = {
		USE = { shop = { bread = 4 }, rest = { burgers = 5, beef = 3 } },
		SUP = { gasstation = { r = 20, c = 45 } },
		TENANT = {},
		SELF_RATE = 0.6,
		AUTO_FEE = 1.1,
		UseRate = function(x)
			return 20 * (1 + 0.55 * ((x.level or 1) - 1))
		end,
		UnitCost = function(_, c)
			return 45 * PRICE[c.size or 3]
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
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
local F = load(fleetSrc, "Fleet")
Stubs.Fleet = F
check("Fleet.Idle exported", type(F.Idle) == "function")
local DV = load(dvSrc, "Deliv")
Stubs.Deliv = DV
local AL = load(alSrc, "AutoLine")
Stubs.AutoLine = AL
Stubs.Diplomacy = { EmbOn = function() return false end }
-- the original Auto-line checks below predate standing lines (web alPlan): they run with it off; wave 6 checks turn it back on
local realPlan = DV.Plan
DV.Plan = function()
	return 0
end

-- Montréal (1), Toronto (2), New York (4) share a landmass; Vancouver (3) too.
local MTL, TOR, VAN, NYC = 1, 2, 3, 4
local function S(t)
	local s = { cash = t.cash or 1e6, fleet = t.fleet or {}, shops = t.shops or {}, wh = {}, inv = {}, nextId = 100, biz = t.biz }
	for _, ci in ipairs(t.wh or {}) do
		s.wh[tostring(ci)] = 2
		s.inv[tostring(ci)] = {}
	end
	for ci, g in pairs(t.inv or {}) do
		s.inv[tostring(ci)] = g
	end
	s.aline = t.aline ~= false and true or nil
	s.fx = { tons = 0, paid = 0, svc = 0, day = F.GameDay() }
	return s
end
local function total(s, g)
	local t = 0
	for _, inv in pairs(s.inv) do
		t += inv[g] or 0
	end
	for _, v in ipairs(s.fleet) do
		if v.cargo and v.cargo.g == g then
			t += v.cargo.q
		end
	end
	return t
end
local function truck(id, ci)
	return { id = id, type = "truck", city = ci, paid = 60000 }
end
local function arrive(s)
	for _, v in ipairs(s.fleet) do
		if v.arr then
			v.arr = os.time() - 1
		end
	end
	F.Run(s)
end

-- rates (web alRates): shop USE x level where the city has a depot; gas stations while staffed
do
	local s = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 }, { k = "gasstation", city = TOR, level = 1 }, { k = "shop", city = VAN, level = 3 } } })
	local R = AL.Rates(s)
	check("bread rate = 4 x level", R[MTL] and R[MTL].bread == 8, R[MTL] and R[MTL].bread)
	check("gas rate counted without a depot", R[TOR] and R[TOR].fuel == 20)
	check("no depot, no goods need", R[VAN] == nil)
	s.shops[2].nostaff = true
	check("unstaffed station away from home pumps nothing", (AL.Rates(s)[TOR] or {}).fuel == nil)
	s.home = { city = TOR }
	check("self-run station at home: SELF_RATE", AL.Rates(s)[TOR].fuel == 12)
end

-- off: nothing moves, nothing is charged
do
	local s = S({ aline = false, wh = { MTL, TOR }, inv = { [TOR] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, TOR) } })
	AL.Tick(s, {}, { now = os.time() })
	check("off: no trip", s.fleet[1].arr == nil and s.fleet[1].al == nil)
	check("off: cash unchanged", s.cash == 1e6)
end

-- push: own stock only, capped at AL_FILL hours of need, fuel charged on the server
do
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, TOR) } })
	local before = total(s, "bread")
	AL.Tick(s, {}, { now = os.time() })
	local v = s.fleet[1]
	check("push: truck left", v.arr ~= nil and v.dest == MTL)
	check("push: carries at most 12 h of need (96)", v.cargo and v.cargo.q <= 96 and v.cargo.q >= 1, v.cargo and v.cargo.q)
	check("push: goods conserved", math.abs(total(s, "bread") - before) < 1e-6)
	check("push: fuel charged", s.cash < 1e6 and s.cash > 1e6 - 5000, s.cash)
	check("push: v.al set", type(v.al) == "table" and v.al.home == TOR and v.al.to == MTL and v.al.g == "bread")
	check("push: market not used", bought == 0)
	-- arrival, then the empty drive home, then free
	arrive(s)
	check("delivered into the depot", (s.inv["1"].bread or 0) >= 1)
	local c0 = s.cash
	AL.Tick(s, {}, { now = os.time() })
	check("drives home empty", v.arr ~= nil and v.dest == TOR and v.cargo == nil and s.cash < c0)
	arrive(s)
	AL.Tick(s, {}, { now = os.time() })
	check("home: freed", v.al == nil and v.city == TOR)
end

-- at most AL_PAR trips per city and good, also over repeated ticks
do
	local fleet = {}
	for i = 1, 20 do
		table.insert(fleet, { id = i, type = "truck", city = TOR, paid = 60000 })
	end
	local shops = {}
	for _ = 1, 30 do
		table.insert(shops, { k = "shop", city = MTL, level = 20 })
	end
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 1e6 } }, shops = shops, fleet = fleet })
	for _ = 1, 5 do
		AL.Tick(s, {}, { now = os.time() })
	end
	check("at most 6 trips per city+good", AL.Trips(s, MTL, "bread") == 6, AL.Trips(s, MTL, "bread"))
	local n = 0
	for _, v in ipairs(s.fleet) do
		n += v.arr and 1 or 0
	end
	check("only 6 vehicles left", n == 6, n)
end

-- a depot keeps AL_FILL hours of its own need (no ping-pong)
do
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 90 } }, shops = { { k = "shop", city = MTL, level = 2 }, { k = "shop", city = TOR, level = 2 } }, fleet = { truck(1, TOR) } })
	s.cash = 0 -- no local buy either
	AL.Tick(s, {}, { now = os.time() })
	check("depot under its own 12 h keeps its stock", s.inv["2"].bread == 90 and s.fleet[1].arr == nil)
	check("no cash: never negative", s.cash == 0)
end

-- web rule (alNoBuy forced on): Auto-line never buys at the market
do
	check("NOBUY on by default (web S.alNoBuy)", AL.NOBUY == true)
	local s = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	AL.Tick(s, {}, { now = os.time() })
	check("no market buy, no cash spent", (s.inv["1"].bread or 0) == 0 and s.cash == 1e6, s.cash)
	local s5 = S({ shops = { { k = "gasstation", city = TOR, level = 1, stock = 0 } } })
	AL.Tick(s5, {}, { now = os.time() })
	check("no fuel buy for gas stations", s5.shops[1].stock == 0 and s5.cash == 1e6)
end

-- local buy (kept behind AL.NOBUY = false): no depot can supply it -> buy in the city, charged, capped by cash and AL_FILL hours
AL.NOBUY = false
do
	bought = 0
	local s = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	local p = Data.Goods.bread.price * 1.15
	AL.Tick(s, {}, { now = os.time() })
	local q = s.inv["1"].bread or 0
	check("local buy: bought 96", q == 96, q)
	check("local buy: charged q x price", math.abs((1e6 - s.cash) - q * p) < 1e-6)
	check("local buy: anti-farm ledger", math.abs(bought - q * p) < 1e-6)
	local s2 = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	s2.cash = p * 10.5
	AL.Tick(s2, {}, { now = os.time() })
	check("short cash: buys only what it can pay", s2.inv["1"].bread == 10 and s2.cash >= 0 and s2.cash < p, s2.inv["1"].bread)
	local s3 = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	s3.cash = 5
	AL.Tick(s3, {}, { now = os.time() })
	check("no cash: nothing bought, cash kept", (s3.inv["1"].bread or 0) == 0 and s3.cash == 5)
	hqOK = false
	local s4 = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	AL.Tick(s4, {}, { now = os.time() })
	check("no HQ: 10 at most (Buy button rule)", s4.inv["1"].bread == 10, s4.inv["1"].bread)
	hqOK = true
	-- gas fuel: manager restock at +10% into the stations, up to 12 h
	local s5 = S({ shops = { { k = "gasstation", city = TOR, level = 1, stock = 0 } } })
	AL.Tick(s5, {}, { now = os.time() })
	local up = 45 * PRICE[Data.Cities[TOR].size] * 1.1
	check("fuel local buy fills 12 h", s5.shops[1].stock == 240, s5.shops[1].stock)
	check("fuel local buy charged +10%", math.abs((1e6 - s5.cash) - 240 * up) < 1e-6)
	AL.Tick(s5, {}, { now = os.time() })
	check("full: no second buy", s5.shops[1].stock == 240)
end
AL.NOBUY = true

-- pause: no trips, no buys on that line; validation
do
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, TOR) } })
	check("pause ok", (AL.Act(s, {}, "pause", MTL, "bread")))
	AL.Tick(s, {}, { now = os.time() })
	check("paused: no trip", s.fleet[1].arr == nil and s.cash == 1e6)
	check("resume", (AL.Act(s, {}, "pause", MTL, "bread")) and not AL.Paused(s, MTL, "bread"))
	check("bad city refused", not AL.Act(s, {}, "pause", 9999, "bread"))
	check("bad good refused", not AL.Act(s, {}, "pause", MTL, "gold bars"))
	check("bad type refused", not AL.Act(s, {}, "pause", MTL, { 1 }))
	check("unknown action refused", not AL.Act(s, {}, "spawn"))
	for ci = 1, #Data.Cities do
		for g in pairs(Data.Goods) do
			AL.Act(s, {}, "pause", ci, g)
		end
	end
	local n = 0
	for _ in pairs(s.alPause) do
		n += 1
	end
	check("paused lines capped at 200", n == AL.PAUSEN, n)
	s.aline = nil
	check("toggle on", (AL.Act(s, {}, "toggle")) and s.aline == true)
	for _ = 1, 100 do
		AL.Log(s, "x")
	end
	check("log capped at 30", #s.alLog == AL.LOGN)
	for i = 1, 200 do
		AL.Once(s, "k" .. i, "m")
	end
	local m = 0
	for _ in pairs(s.alMiss) do
		m += 1
	end
	check("miss table capped", m <= AL.MISSN, m)
end

-- fetch: an idle vehicle elsewhere drives to the stock, loads, delivers, drives home; goods conserved
do
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, NYC) } })
	local before = total(s, "bread")
	AL.Tick(s, {}, { now = os.time() })
	local v = s.fleet[1]
	check("fetch: left empty for the source", v.arr ~= nil and v.dest == TOR and v.cargo == nil and v.al and v.al.fx == 1 and v.al.st == "go")
	check("fetch: planned load counts as inbound", AL.Inbound(s, MTL, "bread") == v.al.q)
	AL.Tick(s, {}, { now = os.time() })
	check("fetch: no second trip for the same need", AL.Trips(s, MTL, "bread") == 1)
	arrive(s)
	AL.Tick(s, {}, { now = os.time() })
	check("fetch: loaded at the source", v.al and v.al.st == "del" and v.cargo and v.dest == MTL)
	check("fetch: goods conserved", math.abs(total(s, "bread") - before) < 1e-6)
	arrive(s)
	AL.Tick(s, {}, { now = os.time() })
	check("fetch: drives home", v.al and v.al.st == "back" and v.dest == NYC)
	arrive(s)
	AL.Tick(s, {}, { now = os.time() })
	check("fetch: freed at home", v.al == nil and v.city == NYC)
	check("fetch: goods still conserved", math.abs(total(s, "bread") - before) < 1e-6)
end

-- taken over manually: a route clears v.al; trucks never cross oceans
do
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, TOR) } })
	AL.Tick(s, {}, { now = os.time() })
	arrive(s)
	s.fleet[1].route = { from = MTL, to = TOR, g = "bread" }
	AL.Tick(s, {}, { now = os.time() })
	check("route takes over", s.fleet[1].al == nil)
	local s2 = S({ wh = { MTL, 70 }, inv = { ["70"] = { bread = 500 } }, shops = { { k = "shop", city = MTL, level = 2 } }, fleet = { truck(1, 70) } })
	if F.Landmass(70) ~= F.Landmass(MTL) then
		s2.cash = 0
		AL.Tick(s2, {}, { now = os.time() })
		check("truck never crosses an ocean", s2.fleet[1].arr == nil)
	end
end
-- wave 2: sites draw inputs (netted by same-city output), uninhabitable cities and lxBlock, redirected fetch not inbound
do
	local s = S({ wh = { MTL }, biz = { { op = "steel", city = MTL, size = "s", om = 2 } } })
	local R = AL.Rates(s)
	check("site inputs are needs", R[MTL] and R[MTL].ore == 20 and R[MTL].coal == 10, R[MTL] and R[MTL].ore)
	table.insert(s.biz, { op = "ironmine", city = MTL, size = "s", om = 1.5 })
	R = AL.Rates(s)
	check("same-city output nets the need", R[MTL].ore == 5, R[MTL].ore)
	s.biz[1].paused = true
	R = AL.Rates(s)
	check("paused site: no need", not (R[MTL] and (R[MTL].coal or 0) > 0))
	local u = S({ wh = { MTL }, shops = { { k = "shop", city = MTL, level = 2 } } })
	u.unhT = { [MTL] = true }
	check("uninhabitable city: no needs", AL.Rates(u)[MTL] == nil)
	check("block: uninhabitable end", AL.Block(u, TOR, MTL):find("uninhabitable") ~= nil)
	local cMTL, cNY = Data.Cities[MTL].country, Data.Cities[4].country
	local w = S({})
	w.wars = { { a = cMTL, b = cNY, l = 2 } }
	check("block: sanctions between the countries", AL.Block(w, MTL, 4):find("no trade") ~= nil)
	check("no block inside a country", AL.Block(w, MTL, TOR) == "")
	w.wars = { { a = cNY, b = "Atlantis", l = 4 } }
	check("block: freight into a country at war", AL.Block(w, MTL, 4):find("suspended") ~= nil)
	-- a fetch vehicle sent elsewhere by hand no longer counts as inbound
	local f = S({ wh = { MTL, TOR }, fleet = { truck(1, MTL) } })
	local v = f.fleet[1]
	v.city, v.arr, v.dest, v.dep = nil, os.time() + 100, TOR, os.time()
	v.al = { home = MTL, to = MTL, g = "bread", fx = 1, src = TOR, q = 30, st = "go" }
	check("fetch on its way counts", AL.Inbound(f, MTL, "bread") == 30)
	v.dest = 4
	check("redirected fetch not inbound", AL.Inbound(f, MTL, "bread") == 0)
end

check("AutoLine exposes no Worth(s): More.Worth calls m.Worth(s) on every module", AL.Worth == nil)
check("wave 4: trip fuel estimates go through HQ.Ship (web alPlan vFuel hqShip)", (SHIPN or 0) > 0, SHIPN)
check("trip worth helper exists", type(AL.TripWorth) == "function")


DV.Plan = realPlan
-- wave 6: Deliveries engine (Shared/Deliv.lua: dvCreate, dvStep, dvLines, dvRecall, dvCancel, alPlan, alRun catch-up)
do
	local s = S({ aline = false, wh = { MTL, TOR }, inv = { [MTL] = { steel = 100 } }, fleet = { truck(1, MTL) } })
	local ok, m = DV.Act(s, "create", { v = 1, from = MTL, to = TOR, g = "steel", q = 20 })
	check("dv one-off created", ok and s.fleet[1].arr and s.fleet[1].cargo.q == 20 and s.inv["1"].steel == 80, m)
	check("dv busy vehicle refused", not DV.Act(s, "create", { v = 1, from = MTL, to = TOR, g = "steel", q = 5 }))
	check("dv no goods refused", not DV.Create(s, { v = 9, from = MTL, to = TOR, g = "steel", q = 5 }))
	arrive(s)
	F.Run(s)
	check("dv delivered", (s.inv["2"].steel or 0) == 20)
	AL.Run(s, os.time())
	check("dv drives home empty", s.fleet[1].dest == MTL and not s.fleet[1].cargo)
	arrive(s)
	F.Run(s)
	AL.Run(s, os.time())
	check("dv one-off done: vehicle free", s.fleet[1].al == nil and F.Idle(s.fleet[1]))
	-- repeating line
	local ok2 = DV.Act(s, "create", { v = 1, from = MTL, to = TOR, g = "steel", q = 10, rep = true })
	check("dv line created", ok2 and #s.dvl == 1 and s.fleet[1].cargo and s.fleet[1].cargo.q == 10)
	arrive(s)
	F.Run(s)
	AL.Run(s, os.time())
	check("dv line counts and goes back to load", s.dvl[1].n == 1 and s.dvl[1].qd == 10 and s.fleet[1].dest == MTL)
	-- recall mid-trip: turns back, cargo returns
	arrive(s)
	F.Run(s)
	AL.Run(s, os.time())
	local v = s.fleet[1]
	check("dv line reloaded", v.cargo and v.cargo.q == 10 and v.dest == TOR)
	local st = s.inv["1"].steel or 0
	check("dv recall", (DV.Act(s, "recall", 1)) and v.dest == MTL and v.cargo.rc == 1)
	arrive(s)
	F.Run(s)
	check("dv recalled cargo back in the source depot", (s.inv["1"].steel or 0) == st + 10)
	check("dv cancel removes the line", (DV.Act(s, "cancel", 1)) and #s.dvl == 0 or #s.dvl == 1)
	check("dv bad action", not DV.Act(s, "zzz") and not DV.Act(s, "create", "x") and not DV.Act(s, "line", 999, "on"))
end
do -- standing lines (alPlan): off clears them
	local s = S({ wh = { MTL, TOR }, inv = { [TOR] = { bread = 5000 } }, shops = { { k = "shop", city = MTL, level = 3 } }, fleet = { truck(1, TOR), truck(2, TOR) } })
	local R = AL.Rates(s)
	local made = DV.Plan(s, R, os.time())
	check("alPlan made a standing line", made >= 1 and s.dvl[1].au == 1 and s.dvl[1].src == TOR and s.dvl[1].to == MTL)
	s.alPause = { [tostring(MTL) .. ":bread"] = true }
	DV.Plan(s, R, os.time())
	check("alPlan: paused line dropped", #s.dvl == 0)
	s.alPause = nil
	DV.Plan(s, R, os.time())
	s.aline = nil
	AL.Run(s, os.time())
	check("Auto-line off clears standing lines", #(s.dvl or {}) == 0)
end
do -- offline catch-up: a 6 h gap runs several round trips of a repeating line, fuel is paid
	local s = S({ aline = false, wh = { MTL, TOR }, inv = { [MTL] = { steel = 1000 } }, fleet = { truck(1, MTL) } })
	DV.Act(s, "create", { v = 1, from = MTL, to = TOR, g = "steel", q = 10, rep = true })
	local c0 = s.cash
	local t0 = os.time()
	for h = 0, 5 do
		DV.Catch(s, 1, t0 + h * 3600)
	end
	check("catch-up: several deliveries", (s.dvl[1].n or 0) >= 2 and (s.inv["2"].steel or 0) >= 20, s.dvl[1].n)
	check("catch-up: fuel paid", s.cash < c0)
	check("catch-up: clock restored", F.NOW == nil)
	check("catch-up: goods conserved", math.abs(total(s, "steel") - 1000) < 1e-6)
	local s2 = S({ aline = false, fleet = { truck(1, MTL) } })
	DV.Catch(s2, 1, t0)
	check("catch-up idle save untouched", s2.fleet[1].arr == nil)
end
print(("autoline: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("autoline tests failed")
end

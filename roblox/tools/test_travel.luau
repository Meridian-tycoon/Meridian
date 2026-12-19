-- Stub tests for Shared/Travel.lua startTrip rules (web startTrip, index.html ~17160): owner discounts (any airline -50% on flights,
-- your airport at either end a further -25%, railway -50% on trains, bus line -50% on coaches), the free private jet, no travel into
-- an uninhabitable city, and leaving the bunker when a trip starts (web bunkExit).
-- Travel.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment.
-- Also: private boat trips and Sea One (web luxBoatOpt 1968, s1Coast 8012, s1Opt 8019) and, with Life.lua as the second argument,
-- wages only at work (web lifeIncome 1921).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_travel.luau -a "$(cat roblox/src/shared/Travel.lua)" "$(cat roblox/src/shared/Life.lua)"
local src, lifeSrc = ...
assert(type(src) == "string" and #src > 1000, "pass Travel.lua source as an argument (see header)")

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

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local CivilStub = {
	Unh = function(s, ci, now)
		local u = s.unh and s.unh[tostring(ci)]
		return u ~= nil and u > (now or clock)
	end,
}
local SEA = { ["New York"] = true, London = true } -- coastal cities (stub of the globe-map ocean test; T.Coast caches per city)
local RigsStub = {
	IsSea = function(lat, lon)
		for _, c in ipairs(Data.Cities) do
			if SEA[c.name] and math.abs(c.lat - lat) < 1.2 and math.abs(c.lon - lon) < 1.6 then
				return true
			end
		end
		return false
	end,
}
local Stubs = { GameData = Data, Civil = CivilStub, Rigs = RigsStub }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Travel")
assert(f, err)
setfenv(f, env)
local T = f()

local function idx(name)
	for i, c in ipairs(Data.Cities) do
		if c.name == name then
			return i
		end
	end
	error("no city " .. name)
end
local NY, CHI, LON, PIT = idx("New York"), idx("Chicago"), idx("London"), idx("Pittsburgh")
local function peace()
	return 0
end
local function save(extra)
	local s = { cash = 1e6, loc = { city = NY }, shops = {} }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end
local function priceOf(s, from, to, m)
	local _, o = T.Options(s, from, to)
	for _, x in ipairs(o) do
		if x.m == m then
			return x.price
		end
	end
end
local function go(s, to, m)
	local c0 = s.cash
	local ok, msg = T.Go(s, to, m, false, peace)
	return ok, msg, c0 - s.cash
end

-- no discount: full price
do
	local s = save()
	local p = priceOf(s, NY, LON, "plane")
	local ok, _, paid = go(s, LON, "plane")
	check("full-price flight", ok and paid == p, paid)
end
-- airline anywhere: -50% on flights
do
	local s = save({ shops = { { k = "airline", city = idx("Tokyo") } } })
	local p = priceOf(s, NY, LON, "plane")
	local ok, msg, paid = go(s, LON, "plane")
	check("airline -50%", ok and math.abs(paid - math.floor(p * 0.5 * 100 + 0.5) / 100) < 1e-9, paid)
	check("airline message", msg and msg:find("50%% off with your airline") ~= nil, msg)
end
-- airport at the destination only: -25%
do
	local s = save({ shops = { { k = "airport", city = LON } } })
	local p = priceOf(s, NY, LON, "plane")
	local ok, _, paid = go(s, LON, "plane")
	check("airport at destination -25%", ok and math.abs(paid - math.floor(p * 0.75 * 100 + 0.5) / 100) < 1e-9, paid)
end
-- airline + airport: x0.375, both named
do
	local s = save({ shops = { { k = "airline", city = NY }, { k = "airport", city = NY } } })
	local p = priceOf(s, NY, LON, "plane")
	local ok, msg, paid = go(s, LON, "plane")
	check("airline + airport x0.375", ok and math.abs(paid - math.floor(p * 0.375 * 100 + 0.5) / 100) < 1e-9, paid)
	check("airline + airport message", msg and msg:find("63%% off with your airline %+ your airport") ~= nil, msg)
end
-- airport elsewhere does nothing
do
	local s = save({ shops = { { k = "airport", city = idx("Tokyo") } } })
	local p = priceOf(s, NY, LON, "plane")
	local _, _, paid = go(s, LON, "plane")
	check("airport elsewhere no discount", paid == p, paid)
end
-- railway at either end: -50% trains; not on coaches
do
	local s = save({ shops = { { k = "rail", city = CHI } } })
	local p = priceOf(s, NY, CHI, "train")
	local ok, _, paid = go(s, CHI, "train")
	check("railway -50% on trains", ok and math.abs(paid - p * 0.5) < 0.006, paid)
	local s2 = save({ shops = { { k = "rail", city = CHI } } })
	local p2 = priceOf(s2, NY, CHI, "bus")
	local _, _, paid2 = go(s2, CHI, "bus")
	check("railway no discount on coaches", paid2 == p2, paid2)
	local s3 = save({ shops = { { k = "rail", city = LON } } })
	local p3 = priceOf(s3, NY, PIT, "train")
	local _, _, paid3 = go(s3, PIT, "train")
	check("railway elsewhere no discount", paid3 == p3, paid3)
end
-- bus line at the origin: -50% coaches
do
	local s = save({ shops = { { k = "busline", city = NY } } })
	local p = priceOf(s, NY, CHI, "bus")
	local ok, _, paid = go(s, CHI, "bus")
	check("bus line -50% on coaches", ok and math.abs(paid - p * 0.5) < 0.006, paid)
end
-- the cash check uses the discounted price
do
	local s = save({ shops = { { k = "airline", city = NY } } })
	local p = priceOf(s, NY, LON, "plane")
	s.cash = p * 0.6
	local ok = go(s, LON, "plane")
	check("discounted price is what you need", ok == true)
end
-- private jet: free and faster
do
	local s = save({ luxv = { "jet" } })
	local _, o = T.Options(s, NY, LON)
	local jet
	for _, x in ipairs(o) do
		if x.m == "plane" then
			jet = x
		end
	end
	check("private jet is free", jet and jet.price == 0)
	check("private jet is faster", jet and jet.min < 2 + T.Km(NY, LON) / 1000)
	local ok, _, paid = go(s, LON, "plane")
	check("private jet trip costs nothing", ok and paid == 0)
end
-- uninhabitable destination: refused, nothing paid
do
	local s = save({ unh = { [tostring(LON)] = clock + 45 * 3600 } })
	local ok, msg, paid = go(s, LON, "plane")
	check("uninhabitable refused", ok == false and paid == 0 and s.trip == nil, msg)
	check("uninhabitable message", msg and msg:find("London is uninhabitable for 1 mo 15 d: nobody can travel there") ~= nil, msg)
	s.unh[tostring(LON)] = clock - 1
	check("fallout over: travel works", (go(s, LON, "plane")))
end
-- bunker exit
do
	local s = save({ bunk = { lv = 1, city = NY, inb = true } })
	local ok = go(s, LON, "plane")
	check("trip leaves the bunker", ok and s.bunk.inb == false)
	local s2 = save({ bunk = { lv = 1, city = NY, inb = true }, cash = 0 })
	go(s2, LON, "plane")
	check("refused trip keeps you in the bunker", s2.bunk.inb == true)
	local s3 = save()
	check("no bunker is fine", (go(s3, LON, "plane")))
end

-- ---------- Air One Evacuation (web AIRCFG.tiers, evBuy, evLand, evTick, airLose) ----------
check("evacuation API exists", type(T.Evac) == "function" and type(T.EV) == "table" and #T.EV.tiers == 3)
if type(T.Evac) == "function" then
	check("evacuation buying is open (enemies fire nukes / ICBMs back)", T.EV.open == true)
	check("evacuates from ICBMs and nukes only", T.EV.k.icbm and T.EV.k.nuke and not T.EV.k.msl and not T.EV.k.gas)
	check("warning per kind (web BUNKCFG.warn)", T.EV.warn.icbm == 180 and T.EV.warn.nuke == 120)
	local function gsave(cash)
		local s = save({ cash = cash or 20e9, pol = { r = 1, c = "USA" } })
		T.GovSt(s)
		return s
	end
	do
		local s = gsave()
		local ok, msg = T.GovAct(s, "evbuy")
		check("evbuy needs Air One", not ok and msg == "Requires Air One" and s.cash == 20e9, msg)
		s.a1.own = true
		ok = T.GovAct(s, "evbuy")
		check("tier 1 bought with cash", ok and s.a1.ev == 1 and s.cash == 20e9 - 1.5e9)
		T.GovAct(s, "evbuy")
		T.GovAct(s, "evbuy")
		check("tiers 2 and 3 paid on top", s.a1.ev == 3 and s.cash == 20e9 - 9e9)
		ok, msg = T.GovAct(s, "evbuy")
		check("max tier refused", not ok and s.cash == 20e9 - 9e9, msg)
		local p = gsave(1e9)
		p.a1.own = true
		ok = T.GovAct(p, "evbuy")
		check("short of cash: refused, nothing paid", not ok and p.a1.ev == 0 and p.cash == 1e9)
		local o = save({ cash = 20e9, a1 = { own = true, tl = 1 } })
		ok = T.GovAct(o, "evbuy")
		check("out of office: refused", not ok and o.cash == 20e9)
		local old = { cash = 1, a1 = { own = true, tl = 2 } }
		T.GovSt(old)
		check("old save defaults", old.a1.ev == 0 and old.a1.cd == 0 and old.a1.n == 0)
	end
	local never = function()
		return 0.99
	end
	do
		local s = gsave()
		s.a1.own, s.a1.ev = true, 1
		local log = {}
		check("a missile is not an ICBM: no evacuation", not T.Evac(s, "msl", NY, clock, log, never) and s.trip == nil)
		check("a strike on another city: no evacuation", not T.Evac(s, "icbm", CHI, clock, log, never))
		s.unh = { [tostring(PIT)] = clock + 1e6 }
		local cash = s.cash
		local ok = T.Evac(s, "icbm", NY, clock, log, never)
		check("ICBM on your city: Air One gets you out", ok and s.trip and s.trip.ev and s.trip.a1 and s.trip.from == NY and s.trip.to ~= NY and s.cash == cash)
		check("flies to the nearest habitable city", s.trip and s.trip.to ~= PIT and Data.Cities[s.trip.to] ~= nil)
		check("cooldown of tier days (game day = 1 h)", s.a1.cd == clock + 10 * 3600 and s.a1.n == 1)
		check("flight 60-600 s", s.trip and s.trip.arr - s.trip.dep >= 60 and s.trip.arr - s.trip.dep <= 600)
		check("already flying: no second evacuation", not T.Evac(s, "icbm", NY, clock, log, never))
		s.trip = nil
		check("on cooldown: no evacuation", not T.Evac(s, "icbm", NY, clock + 3600, log, never))
		check("after the cooldown it works again", T.Evac(s, "icbm", NY, clock + 10 * 3600, log, never))
		s.trip = nil
		check("a nuke on your city: Air One gets you out", T.Evac(s, "nuke", NY, clock + 20 * 3600, log, function()
			return 0.5
		end) and s.trip and s.trip.ev)
		s.trip = nil
		check("gas is not evacuated", not T.Evac(s, "gas", NY, clock + 40 * 3600, log, never))
	end
	do
		-- tier 1 (90 + 45 s) against a nuke's 120 s warning: may not get airborne (short + (1 - short) x progress)
		local s = gsave()
		s.a1.own, s.a1.ev = true, 1
		local log = {}
		local okLate = T.Evac(s, "nuke", NY, clock, log, function()
			return 0.95
		end)
		check("nuke, slow tier, bad roll: caught", not okLate and s.trip == nil and log[1] and log[1]:find("could not get airborne") ~= nil, log[1])
		s.a1.cd = 0
		check("nuke, slow tier, good roll: out", T.Evac(s, "nuke", NY, clock, {}, function()
			return 0.5
		end))
	end
	do
		-- at war: enemy fighters may shoot Air One up; it is written off and the upgrade is lost
		local s = gsave()
		s.a1.own, s.a1.ev = true, 1
		s.pol.mil = { wars = { China = {} } }
		local seq = { 0.1, 0.99 } -- attacked; escort (2 jets = 30%) fails
		local log = {}
		local ok = T.Evac(s, "icbm", NY, clock, log, function()
			return table.remove(seq, 1) or 0.99
		end)
		check("shot up: you still got out", ok and s.trip ~= nil)
		check("Air One written off, upgrade lost", s.a1.own == false and s.a1.ev == 0)
	end
	do
		local s = gsave()
		s.a1.own, s.a1.ev = true, 2
		s.pol.r = -1
		check("out of office: no evacuation", not T.Evac(s, "icbm", NY, clock, {}, never))
		local log = {}
		T.Tick(s, log)
		check("leaving office wipes the upgrade (airLose)", s.a1.ev == 0 and log[1] and log[1]:find("lost your office") ~= nil)
		s.pol.r = 1
		s.a1.ev, s.a1.own = 1, false
		T.Tick(s, {})
		check("losing Air One wipes the upgrade", s.a1.ev == 0)
	end
end

-- private boat (web luxBoatOpt): both ends coastal, marina fees km x 0.4, 0.5 + km / speed minutes
do
	local s = save({ luxv = { "yacht" } })
	local km = T.Km(NY, LON)
	local _, o = T.Options(s, NY, LON)
	local b
	for _, x in ipairs(o) do
		if x.m == "boat" then
			b = x
		end
	end
	check("boat offered between coastal cities", b ~= nil)
	check("boat price km x 0.4", b and b.price == math.floor(km * 0.4 + 0.5), b and b.price)
	check("boat time 0.5 + km / kpm", b and math.abs(b.min - (0.5 + km / 90)) < 1e-9, b and b.min)
	local ok, _, paid = go(s, LON, "boat")
	check("boat trip charges the marina fees", ok and paid == math.floor(km * 0.4 + 0.5), paid)
	check("Pittsburgh is inland", T.Coast(PIT) == false)
	check("Chicago is a Great Lakes port", T.Coast(CHI) == true)
	local _, o2 = T.Options(save({ luxv = { "yacht" } }), PIT, LON)
	local none = true
	for _, x in ipairs(o2) do
		if x.m == "boat" then
			none = false
		end
	end
	check("no boat from an inland city", none)
	-- Sea One: + S1CFG.drive[lv] minutes per inland end
	local g = save({ pol = { r = 1, c = "USA" }, s1 = { lv = 2 } })
	local _, o3 = T.Options(g, PIT, LON)
	local y
	for _, x in ipairs(o3) do
		if x.m == "s1" then
			y = x
		end
	end
	check("Sea One inland drive", y and math.abs(y.min - (1 + T.Km(PIT, LON) / 290 + 3.5)) < 1e-9, y and y.min)
	check("Sea One drive note", y and y.note:find("incl. 3.5 min drive to the coast") ~= nil, y and y.note)
end

-- wages only at work (web lifeIncome): in the job city, not on a trip, not in prison
if type(lifeSrc) == "string" then
	local LStubs = { GameData = Data, MoreData = { GEARFX = {} }, Personal = { HappyMult = function() return 1 end, Cut = function() return 0 end }, Gov = { JobLaw = function() return 1 end } }
	local lenv = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
	lenv.require = function(n)
		local m = LStubs[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local lf = assert(loadstring(lifeSrc, "=Life"))
	setfenv(lf, lenv)
	local Life = lf()
	local j = Data.Jobs and Data.Jobs[1] or Life.JOBS and Life.JOBS[1]
	local jk = j and (j.key or j.k)
	local s = { cash = 0, job = { k = jk, city = NY }, home = { k = "room", city = NY, own = true }, loc = { city = NY }, need = { f = 100, m = 100, h = 100, s = 100, e = 100, fun = 100 } }
	local w = Life.Income(s)
	check("wage paid at work", Life.AtWork(s) and w > 0, w)
	s.loc.city = CHI
	check("no wage away from the job city", not Life.AtWork(s) and Life.Income(s) == 0, Life.Income(s))
	s.loc.city = NY
	s.trip = { arr = clock + 60 }
	check("no wage while travelling", not Life.AtWork(s) and Life.Income(s) == 0)
	s.trip = nil
	s.loc = nil
	check("no loc yet: the home city counts", Life.AtWork(s))
	s.jail = { ["until"] = clock + 10 }
	check("no wage in prison", not Life.AtWork(s))
	-- log off mid-trip (review wave 1): the trip lands at arr, wages paid for every simulated hour after it, none before
	s.jail = nil
	s.loc = { city = CHI }
	s.trip = { from = CHI, to = NY, dep = clock - 60, arr = clock + 3 * 3600 }
	local paid = 0
	for h = 0, 9 do
		if Life.Income(s, clock + h * 3600) > 0 then
			paid += 1
		end
	end
	check("offline: wages from the trip's arrival on", paid == 7, paid)
	check("still unpaid while the trip is really in progress", not Life.AtWork(s) and Life.Income(s) == 0)
	check("away line names the trip", (Life.AwayLine(s) or ""):find("travelling to") ~= nil, Life.AwayLine(s))
	s.trip.arr = clock - 1
	check("arrived trip not ticked yet counts as landed", Life.AtWork(s) and Life.AwayLine(s) == nil)
	s.trip = nil
	check("away line: in another city", (Life.AwayLine(s) or ""):find("you're in .+, your job is in") ~= nil, Life.AwayLine(s))
	s.loc.city = NY
	check("no away line at work", Life.AwayLine(s) == nil)
	s.jail = { ["until"] = clock - 10 }
	check("jail served: at work", Life.AtWork(s))
	check("jail at simulated time", not Life.AtWork(s, clock - 20))
end


-- wave 17: in-city rides (web rideOptions / startTrip local) and the full LUX list (luxbuy / luxmode / luxvac / luxsell, luxIncome)
do
	check("hash01 matches web FNV (empty key)", math.abs(T.Hash01("") - (2166136261 % 100000) / 100000) < 1e-12)
	local s = save()
	local sp = T.Spots(NY)
	check("spots: airport, station, centre", #sp == 3 and sp[1].id == "air" and sp[3].id == "ctr", #sp)
	local akm = select(1, T.Rides(s, sp[1]))
	check("airport 14-24 km out", akm >= 13.9 and akm <= 24.5, akm)
	local km, o = T.Rides(s, sp[2])
	local ms = {}
	for _, x in ipairs(o) do
		ms[x.m] = x
	end
	check("station: walk under 4 km", km < 4 and ms.walk and ms.walk.price == 0 and math.abs(ms.walk.sec - km * 60) < 1e-9, km)
	check("city bus 3.25, 30 + 15/km s", ms.cbus.price == 3.25 and math.abs(ms.cbus.sec - (30 + km * 15)) < 1e-9)
	check("taxi 4 + 1.9/km", math.abs(ms.taxi.price - math.floor((4 + 1.9 * km) * 100 + 0.5) / 100) < 1e-9)
	check("no heli, no car", ms.heli == nil and ms.drive == nil)
	local _, oa = T.Rides(s, sp[1])
	local walk = false
	for _, x in ipairs(oa) do
		walk = walk or x.m == "walk"
	end
	check("no walking to the airport", not walk)
	local c0 = s.cash
	local ok, msg = T.Ride(s, "air", "taxi", false, clock)
	check("taxi ride paid and local trip set", ok and s.trip and s.trip.lcl and s.trip.lbl == "Airport" and c0 - s.cash > 4, msg)
	check("no second ride while travelling", not T.Ride(s, "ctr", "cbus", false, clock))
	s.trip.arr = clock - 1
	local log = {}
	T.Tick(s, log)
	check("arrive at the spot, same city", s.loc.city == NY and s.loc.spot == "Airport" and log[1] == "Arrived at Airport", log[1])
	check("jailed refused", not T.Ride(save(), "ctr", "cbus", true, clock))
	check("bad spot / mode refused", not T.Ride(save(), "moon", "cbus", false, clock) and not T.Ride(save(), "ctr", "rocket", false, clock))
	local s2 = save({ shops = { { k = "taxico", city = NY } } })
	local _, o2 = T.Rides(s2, T.Spots(NY)[1])
	local full
	for _, x in ipairs(o2) do
		if x.m == "taxi" then
			full = x.price
		end
	end
	local c1 = s2.cash
	local ok2, msg2 = T.Ride(s2, "air", "taxi", false, clock)
	check("taxi company -50%", ok2 and math.abs((c1 - s2.cash) - math.floor(full * 0.5 * 100 + 0.5) / 100) < 1e-9 and msg2:find("taxi company") ~= nil, msg2)
	local s3 = save({ cash = 1 })
	check("can't afford a taxi", not T.Ride(s3, "air", "taxi", false, clock) and s3.cash == 1)
	-- LUX
	local L = save({ cash = 5e6 })
	check("14 LUX rows", #T.LUX == 14 and T.LK.cruise.gr == 2300000 and T.LK.condo.cost == 250000)
	check("buy condo", T.LuxAct(L, "luxbuy", "condo", clock) and L.cash == 5e6 - 250000 and table.find(L.luxv, "condo"))
	check("no second condo", not T.LuxAct(L, "luxbuy", "condo", clock))
	check("unknown item", not T.LuxAct(L, "luxbuy", "castle", clock))
	L.need = { h = 50, f = 50, m = 50 }
	check("vacation +25 mood, +13 food", T.LuxAct(L, "luxvac", "condo", clock) and L.need.m == 75 and L.need.f == 63, L.need.f)
	check("vacation cooldown 12 h", not T.LuxAct(L, "luxvac", "condo", clock + 3600) and T.LuxAct(L, "luxvac", "condo", clock + 12 * 3600))
	check("charter it", T.LuxAct(L, "luxmode", "condo", clock) and table.find(L.luxb, "condo") and not table.find(L.luxv, "condo"))
	check("no vacation while chartered", not T.LuxAct(L, "luxvac", "condo", clock + 99 * 3600))
	check("charter net gr - up", T.LuxNet(L) == 3800 - 300)
	local c2 = L.cash
	local cost = T.Day(L, {})
	check("day pays the charter net", cost == -(3800 - 300) and L.cash == c2 + 3500, cost)
	check("sell chartered 80%", T.LuxAct(L, "luxsell", "condo", clock) and L.cash == c2 + 3500 + 200000 and #L.luxb == 0)
	local H = save({ cash = 2e6 })
	T.LuxAct(H, "luxbuy", "heli", clock)
	local _, oh = T.Rides(H, T.Spots(NY)[1])
	local heli
	for _, x in ipairs(oh) do
		heli = heli or (x.m == "heli" and x)
	end
	check("kept helicopter adds a heli ride", heli and heli.sec < 50, heli and heli.sec)
	T.LuxAct(H, "luxmode", "heli", clock)
	local _, oh2 = T.Rides(H, T.Spots(NY)[1])
	local h2 = false
	for _, x in ipairs(oh2) do
		h2 = h2 or x.m == "heli"
	end
	check("chartered helicopter: no heli ride", not h2)
	local old = { cash = 0, luxv = { "jet" } }
	T.GovSt(old)
	check("old save: luxb / luxvac defaulted", type(old.luxb) == "table" and type(old.luxvac) == "table" and old.luxv[1] == "jet")
end

print(("travel: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

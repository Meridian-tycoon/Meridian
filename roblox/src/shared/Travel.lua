-- Travel (web hasAirport, CARS, S.loc, cityOptions, startTrip, runTrip, landmass, kmBetween): you are in one city at a time and must be
-- there in person to buy or rent somewhere. Fly (both cities size 2+), train (same landmass, ≤2,500 km), coach (≤4,000 km) or drive your car.
-- s.loc = {city}; s.trip = {mode, n, from, to, dep, arr}; s.car = {k}. Trip times are real minutes, as on the web.
-- Air One, Ground One, Sea One, private jets (free, faster) and boats are ported (T.GovAct, T.LUX). startTrip rules in T.Go: owner discounts
-- (T.Disc: any airline -50% on flights, your airport at either end a further -25%, railway -50% on trains, bus line -50% on coaches),
-- no travel into an uninhabitable city (Civil.Unh), and you leave your bunker when a trip starts (web bunkExit).
-- Air One Evacuation (T.EV, web AIRCFG.tiers, evBuy, evTier, evSafe, evStart/evLand/evClear, evTick, airLose): tiers bought from the
-- Travel phone ("evbuy"); when an ICBM (web) or a nuke (Roblox, Mark 2026-12-18) lands on the city you're in, T.Evac (asked by Deep.Tick's strike-on-player path) flies you to the
-- nearest safe city and the strike's cash loss is skipped; cooldown per tier in game days; lost with your office or Air One.
-- Roblox strikes have no flight time, so there is no launch alert, city picker or live evac feed (web evAlert, evPub).
-- Not ported: rides inside a city (walk/bus/taxi/helicopter, so the taxi company discount has nothing to apply to).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local T = {}
T.CARS = {
	{ k = "compact", n = "Used compact", p = 6500, f = 1, fuel = 0.12 },
	{ k = "sedan", n = "Sedan", p = 24000, f = 1.1, fuel = 0.14 },
	{ k = "suv", n = "SUV", p = 38000, f = 1.1, fuel = 0.19 },
	{ k = "sports", n = "Sports car", p = 95000, f = 1.45, fuel = 0.24 },
	{ k = "limo", n = "Luxury limousine", p = 450000, f = 1.6, fuel = 0.3 },
	{ k = "supercar", n = "Supercar", p = 1200000, f = 1.9, fuel = 0.38 },
	{ k = "hypercar", n = "Hypercar", p = 3500000, f = 2.4, fuel = 0.5 },
}
T.CK = {}
for _, c in ipairs(T.CARS) do
	T.CK[c.k] = c
end
local ISLAND = {}
for i, c in ipairs(Data.Cities) do
	if c.name == "Reykjavík" or c.name == "Auckland" or c.name == "Tokyo" or c.name == "Manila" or c.name == "Jakarta" then
		ISLAND[i] = true
	end
end
local function money(n)
	local neg = n < 0
	n = math.floor(math.abs(n) * 100 + 0.5) / 100
	local w = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	local c = math.floor((n % 1) * 100 + 0.5)
	return (neg and "-$" or "$") .. w .. (c > 0 and (".%02d"):format(c) or "")
end
function T.Land(i)
	local c = Data.Cities[i]
	if ISLAND[i] then
		return "i" .. i
	end
	return c.lon < -30 and "am" or (c.lat < -10 and c.lon > 110) and "oc" or "afeu"
end
function T.Km(a, b)
	local A, B = Data.Cities[a], Data.Cities[b]
	local r = math.pi / 180
	local h = math.sin((B.lat - A.lat) * r / 2) ^ 2 + math.cos(A.lat * r) * math.cos(B.lat * r) * math.sin((B.lon - A.lon) * r / 2) ^ 2
	return 2 * 6371 * math.asin(math.min(1, math.sqrt(h)))
end
function T.Airport(i)
	return (Data.Cities[i].size or 1) >= 2
end
function T.Loc(s)
	if not s.loc then
		local id = s.home and s.home.city or (s.shops and s.shops[1] and s.shops[1].city) or (s.biz and s.biz[1] and s.biz[1].city) or 1
		s.loc = { city = id }
	end
	return s.loc.city
end

-- Government transport (web AIRCFG/G1CFG/S1CFG): Air One, Ground One motorcade, Sea One yacht. Office holders only (s.pol.r >= 0).
T.AIR = { base = 20000, perKm = 20, cost = 750e6, lv = {
	{ n = "Government flight", cost = 0, kpm = 2500 },
	{ n = "Priority air clearance", cost = 300e6, kpm = 3500 },
	{ n = "Long-range refit", cost = 800e6, kpm = 5000 },
	{ n = "Military escort", cost = 2e9, kpm = 6500, war = true },
	{ n = "Supersonic Air One", cost = 5e9, kpm = 9000, war = true },
} }
T.G1 = { base = 500, perKm = 8, atk = 0.25, escP = 0.08, maxP = 0.95, lv = {
	{ n = "Armoured limousine", cost = 250e6, up = 1e6, esc = 2, kpm = 300, fer = 8 },
	{ n = "Secure motorcade", cost = 500e6, up = 2e6, esc = 4, kpm = 380, fer = 7 },
	{ n = "Counter-assault team", cost = 1e9, up = 4e6, esc = 6, kpm = 460, fer = 6 },
	{ n = "War-zone convoy", cost = 2e9, up = 7e6, esc = 9, kpm = 540, fer = 4, war = true },
	{ n = "The Beast", cost = 4e9, up = 12e6, esc = 12, kpm = 620, fer = 3, war = true },
} }
T.S1 = { base = 800, perKm = 8, drive = { [0] = 0, 4, 3.5, 3, 2.5, 2 }, atk = 0.25, escP = 0.12, maxP = 0.95, lv = {
	{ n = "Patrol yacht", cost = 400e6, up = 1.5e6, esc = 1, kpm = 240 },
	{ n = "Presidential yacht", cost = 800e6, up = 3e6, esc = 2, kpm = 290 },
	{ n = "Escorted flagship", cost = 1.6e9, up = 6e6, esc = 3, kpm = 340 },
	{ n = "Carrier group", cost = 3.2e9, up = 10e6, esc = 5, kpm = 400, war = true },
	{ n = "Ocean fortress", cost = 6e9, up = 18e6, esc = 8, kpm = 460, war = true },
} }
-- Private jets and boats kept for your own use (web LUX jet/boat rows). Upkeep per game day (1 real hour).
T.LUX = {
	{ k = "condo", g = "Homes", n = "Beach condo", cost = 250000, up = 300, gr = 3800, vac = 25 },
	{ k = "pent", g = "Homes", n = "City penthouse", cost = 900000, up = 1200, gr = 13700, vac = 35 },
	{ k = "mansion", g = "Homes", n = "Hillside mansion", cost = 3000000, up = 5000, gr = 40000, vac = 50 },
	{ k = "estate", g = "Homes", n = "Private island estate", cost = 12000000, up = 20000, gr = 145000, vac = 70 },
	{ k = "jet", g = "Planes", n = "Light jet", cost = 2.5e6, up = 6000, gr = 40000, vac = 40, spd = 0.7 },
	{ k = "bizjet", g = "Planes", n = "Long-range business jet", cost = 20e6, up = 40000, gr = 290000, vac = 60, spd = 0.6 },
	{ k = "sonic", g = "Planes", n = "Supersonic jet", cost = 90e6, up = 160000, gr = 1150000, vac = 80, spd = 0.4 },
	{ k = "hsonic", g = "Planes", n = "Supersonic flagship jet", cost = 150e9, up = 250e6, gr = 1.7e9, vac = 100, spd = 0.2 },
	{ k = "heli", g = "Planes", n = "Private helicopter", cost = 1500000, up = 3500, gr = 24000, vac = 30, heli = true },
	{ k = "speed", g = "Boats", n = "Speedboat", cost = 120000, up = 250, gr = 1900, vac = 20, sea = 60, max = 1500 },
	{ k = "yacht", g = "Boats", n = "Motor yacht", cost = 4e6, up = 9000, gr = 61000, vac = 55, sea = 90 },
	{ k = "superyacht", g = "Boats", n = "Superyacht", cost = 30e6, up = 60000, gr = 420000, vac = 75, sea = 130 },
	{ k = "hydro", g = "Boats", n = "Hydrofoil superyacht", cost = 65e6, up = 120000, gr = 830000, vac = 80, sea = 200 },
	{ k = "cruise", g = "Ships", n = "Cruise ship", cost = 150e6, up = 400000, gr = 2300000, vac = 90 },
}
T.LUXVAC = 12 * 3600 -- web luxvac: 12 game days (DAYMS = 1 real hour) between vacations on one item
T.LK = {}
for _, x in ipairs(T.LUX) do
	T.LK[x.k] = x
end
-- Air One Evacuation (web AIRCFG.tiers/clr/short/atk/jetP/maxP/flyS/kmS): tiers bought on top of Air One; each costs its own price.
-- k = the strikes it gets you out of: web evLand only acts on an ICBM; Roblox also on a nuke (Mark, 2026-12-18: the WMD that enemy
-- governments actually fire back, Army retal). warn = web BUNKCFG.warn per kind, the seconds between launch and impact.
T.EV = {
	tiers = {
		{ n = "Air One Evacuation", cost = 1.5e9, prep = 90, jets = 2, cd = 10, d = "When an ICBM or a nuke is launched at the city you're in, your security detail rushes you aboard Air One and flies you out of the blast zone." },
		{ n = "Rapid scramble", cost = 2.5e9, prep = 60, jets = 4, cd = 6, d = "Engines kept hot and a crew on standby: faster takeoff, more escort jets, shorter cooldown." },
		{ n = "Continuity of government", cost = 5e9, prep = 35, jets = 6, cd = 3, d = "A second crew and a dedicated runway: the fastest takeoff and a full escort wing." },
	},
	clr = 45, short = 0.3, atk = 0.25, jetP = 0.15, maxP = 0.9, flyS = { 60, 600 }, kmS = 12, k = { icbm = true, nuke = true }, warn = { icbm = 180, nuke = 120 },
	-- open: enemy governments at war with you fire nukes and (after you fire one at them) ICBMs back at your cities (Army retal)
	open = true,
}
local GDAY = 3600 -- one web game day (DAYMS) = one real hour
function T.Gov(s)
	return s.pol ~= nil and (s.pol.r or -1) >= 0
end
function T.GovSt(s)
	s.a1 = s.a1 or { own = false, tl = 1 }
	local a = s.a1
	a.ev = math.clamp(math.floor(tonumber(a.ev) or 0), 0, #T.EV.tiers) -- web air1(): old saves have no tier
	if a.ev ~= a.ev then
		a.ev = 0
	end
	a.cd = (tonumber(a.cd) or 0) > 0 and a.cd or 0
	a.n = tonumber(a.n) or 0
	-- web air1(): a.fl = live evacuation {city, to, at, t0, clr, off, j, ok, up, arr}; dropped if malformed (old saves have none)
	if a.fl ~= nil and (type(a.fl) ~= "table" or not Data.Cities[tonumber(a.fl.city) or 0] or not Data.Cities[tonumber(a.fl.to) or 0]) then
		a.fl = nil
	end
	a.al = type(a.al) == "table" and a.al or nil -- {city, till, id}: an evacuation alert was shown for this city (no automatic evacuation then)
	s.g1 = s.g1 or { lv = 0 }
	s.s1 = s.s1 or { lv = 0 }
	s.luxv = s.luxv or {}
	s.luxb = type(s.luxb) == "table" and s.luxb or {} -- chartered items (web S.lux[i].biz); s.luxv = kept for yourself
	s.luxvac = type(s.luxvac) == "table" and s.luxvac or {}
	return s
end
local function jetSpd(s)
	local m = 1
	for _, k in ipairs(s.luxv or {}) do
		local x = T.LK[k]
		if x and x.spd then
			m = math.min(m, x.spd)
		end
	end
	return m
end
local function bestBoat(s, km)
	local b
	for _, k in ipairs(s.luxv or {}) do
		local x = T.LK[k]
		if x and x.sea and not (x.max and km > x.max) and (not b or x.sea > b.sea) then
			b = x
		end
	end
	return b
end
-- web s1Coast (8012): Great Lakes / St Lawrence ports count as coastal; otherwise any of 16 points 50 or 100 km around the city
-- is open ocean (here the globe map, Rigs.IsSea). Cached per city.
local COAST = {}
function T.Coast(ci)
	local c = Data.Cities[tonumber(ci) or 0]
	if not c then
		return false
	end
	if COAST[ci] == nil then
		local r = (c.country == "USA" or c.country == "Canada") and c.lat >= 41 and c.lat <= 49.5 and c.lon >= -92.5 and c.lon <= -66.5
		local sea = require(Shared:WaitForChild("Rigs")).IsSea
		for _, km in ipairs({ 50, 100 }) do
			for i = 0, 7 do
				local b = i * math.pi / 4
				if not r and sea(c.lat + km / 111 * math.cos(b), c.lon + km / (111 * math.max(0.2, math.cos(math.rad(c.lat)))) * math.sin(b)) then
					r = true
				end
			end
		end
		COAST[ci] = r
	end
	return COAST[ci]
end
local function govOpts(s, from, to, km, same, o)
	T.GovSt(s)
	if T.Gov(s) and s.a1.own then
		local L = T.AIR.lv[s.a1.tl] or T.AIR.lv[1]
		table.insert(o, { m = "a1", n = "✈ Air One", price = math.floor(T.AIR.base + T.AIR.perKm * km + 0.5), min = 0.3 + km / L.kpm, note = "Your official plane · " .. L.n .. (L.war and " · can enter war zones" or ""), war = L.war })
	end
	local g = T.G1.lv[s.g1.lv]
	if T.Gov(s) and g then
		table.insert(o, { m = "g1", n = "🚙 Ground One", price = math.floor(T.G1.base + T.G1.perKm * km + 0.5), min = 0.5 + km / g.kpm + (same and 0 or g.fer), note = g.n .. " · " .. g.esc .. " escort guards" .. (g.war and " · can enter war zones" or ""), war = g.war, esc = g.esc })
	end
	local y = T.S1.lv[s.s1.lv]
	if T.Gov(s) and y then
		local inl, dr = (T.Coast(from) and 0 or 1) + (T.Coast(to) and 0 or 1), T.S1.drive[s.s1.lv] or 4 -- web s1Opt 8019: drive to the coast
		table.insert(o, { m = "s1", n = "🛥 Sea One", price = math.floor(T.S1.base + T.S1.perKm * km + 0.5), min = 1 + km / y.kpm + inl * dr, note = y.n .. " · " .. y.esc .. " escort ships" .. (y.war and " · can enter war zones" or "") .. (inl > 0 and (" · incl. %g min drive to the coast"):format(inl * dr) or ""), war = y.war, esc = y.esc })
	end
	-- web luxBoatOpt (1968): both ends coastal, marina fees km × 0.4, 0.5 + km / speed minutes
	local b = T.Coast(from) and T.Coast(to) and bestBoat(s, km)
	if b then
		table.insert(o, { m = "boat", n = "⛵ Sail your " .. string.lower(b.n), price = math.floor(km * 0.4 + 0.5), min = 0.5 + km / b.sea, note = "Private boat · marina fees only" })
	end
end
function T.Options(s, from, to)
	local km = T.Km(from, to)
	local same = T.Land(from) == T.Land(to)
	local o = {}
	if T.Airport(from) and T.Airport(to) then
		local js = jetSpd(s)
		if js < 1 then
			table.insert(o, { m = "plane", n = "Fly your private jet", price = 0, min = (2 + km / 1000) * js, note = "Free, " .. math.floor((1 - js) * 100 + 0.5) .. "% faster than flying commercial" })
		else
			table.insert(o, { m = "plane", n = "Flight", price = math.floor(90 + 0.11 * km + 0.5), min = 2 + km / 1000, note = "Economy, airport to airport" })
		end
	end
	if same and km <= 2500 then
		table.insert(o, { m = "train", n = "Train", price = math.floor(15 + 0.09 * km + 0.5), min = 1 + km / 300, note = "City centre to city centre" })
	end
	if same and km <= 4000 then
		table.insert(o, { m = "bus", n = "Coach bus", price = math.floor(8 + 0.05 * km + 0.5), min = 1 + km / 180, note = "Cheapest way overland" })
	end
	if same and s.car and T.CK[s.car.k] then
		local c = T.CK[s.car.k]
		table.insert(o, { m = "car", n = "Drive your " .. string.lower(c.n), price = math.floor(km * c.fuel + 0.5), min = km / (200 * c.f), note = "Fuel only" })
	end
	govOpts(s, from, to, km, same, o)
	return km, o
end
-- nil when you can buy here, else the reason
function T.Here(s, ci)
	if s.trip then
		return "You're still travelling. Wait until you arrive."
	end
	if T.Loc(s) ~= ci then
		return ("You're in %s. Travel to %s to buy there."):format(Data.Cities[T.Loc(s)].name, Data.Cities[ci].name)
	end
	return nil
end
local function ownIn(s, ci, k)
	for _, x in ipairs(s.shops or {}) do
		if x.k == k and (ci == nil or x.city == ci) then
			return true
		end
	end
	return false
end
-- web startTrip owner discounts: returns the price factor and why (the private jet is its own free "plane" option in T.Options)
function T.Disc(s, from, to, m)
	local f, why = 1, ""
	if m == "plane" then
		if ownIn(s, nil, "airline") then
			f *= 0.5
			why = "your airline"
		end
		if ownIn(s, from, "airport") or ownIn(s, to, "airport") then
			f *= 0.75
			why = why ~= "" and why .. " + your airport" or "your airport"
		end
	elseif m == "train" and (ownIn(s, from, "rail") or ownIn(s, to, "rail")) then
		f, why = 0.5, "your railway"
	elseif m == "bus" and (ownIn(s, from, "busline") or ownIn(s, to, "busline")) then
		f, why = 0.5, "your bus line"
	end
	return f, why
end
function T.Go(s, to, m, jailed, warLvl)
	local from = T.Loc(s)
	if jailed then
		return false, "You can't travel from prison"
	end
	if s.trip then
		return false, "You're already travelling"
	end
	local dc = Data.Cities[to]
	if not dc or to == from then
		return false, "Pick another city"
	end
	local _, o = T.Options(s, from, to)
	local opt
	for _, x in ipairs(o) do
		if x.m == m then
			opt = x
		end
	end
	if not opt then
		return false, "No such connection"
	end
	local now = os.time()
	-- web startTrip: nobody can travel into an uninhabitable city
	local Civil = require(Shared:WaitForChild("Civil"))
	if Civil.Unh(s, to, now) then
		local d = math.max(0, math.ceil((s.unh[tostring(to)] - now) / 3600))
		return false, ("%s is uninhabitable for %s: nobody can travel there"):format(dc.name, d >= 30 and ("%d mo %d d"):format(d // 30, d % 30) or (d .. " d"))
	end
	if warLvl(dc.country) >= 4 and not opt.war then
		return false, dc.country .. " is at war: transport there is suspended"
	end
	local f, why = T.Disc(s, from, to, m)
	local price = opt.price
	if f < 1 then
		price = math.floor(price * f * 100 + 0.5) / 100
	end
	if s.cash < price then
		return false, "You need " .. money(price) .. " for that"
	end
	s.cash -= price
	-- web bunkExit: starting a trip takes you out of your bunker
	if type(s.bunk) == "table" and s.bunk.inb then
		s.bunk.inb = false
	end
	local dur = opt.min * 60
	s.trip = { mode = m, n = opt.n, from = from, to = to, dep = now, arr = now + dur, esc = opt.esc } -- esc: web g1Trip t.esc (shared motorcade)
	local amb = ""
	if (m == "g1" or m == "s1") and s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[dc.country] then
		local C = m == "g1" and T.G1 or T.S1
		local st = m == "g1" and s.g1 or s.s1
		if math.random() < C.atk then
			if math.random() < math.min(C.maxP, (opt.esc or 0) * C.escP) then
				amb = (" · ambushed on the way into %s: your escort fought them off"):format(dc.country)
			else
				st.lv -= 1
				s.trip.esc = st.lv > 0 and C.lv[st.lv].esc or 0 -- web g1Trip: t.esc drops with the level
				amb = st.lv > 0 and (" · ambushed in %s: you're unhurt but it drops to Level %d (%s)"):format(dc.country, st.lv, C.lv[st.lv].n)
					or (" · ambushed in %s: you're unhurt but it's written off"):format(dc.country)
			end
		end
	end
	return true, ("%s to %s · %dm · %s%s%s"):format(opt.n, dc.name, math.ceil(opt.min), money(price), f < 1 and (" · %d%% off with %s"):format(math.floor((1 - f) * 100 + 0.5), why) or "", amb)
end
-- web evTier: the evacuation tier you can use now (office, Air One and a bought tier)
function T.EvTier(s)
	T.GovSt(s)
	return T.Gov(s) and s.a1.own and T.EV.tiers[s.a1.ev] or nil
end
-- web airLose: the upgrade is wiped (no refund) when you leave office or lose Air One
local function airLose(s, why, log)
	if (s.a1.ev or 0) <= 0 then
		return
	end
	s.a1.ev = 0
	table.insert(log, ("Government: ✈ You lost the Air One Evacuation upgrade (%s). Buy it again once you qualify."):format(why))
end
-- web evTick (the loss part): checked every tick
function T.EvTick(s, log)
	T.GovSt(s)
	if s.a1.ev > 0 and not T.Gov(s) then
		airLose(s, "you lost your office", log)
	elseif s.a1.ev > 0 and not s.a1.own then
		airLose(s, "you lost Air One", log)
	end
end
-- web evSafe: the nearest habitable city that isn't the target
function T.EvSafe(s, from, now)
	local Civil = require(Shared:WaitForChild("Civil"))
	local best, bd = nil, math.huge
	for i in ipairs(Data.Cities) do
		if i ~= from and not Civil.Unh(s, i, now) then
			local d = T.Km(from, i)
			if d < bd then
				best, bd = i, d
			end
		end
	end
	return best, bd
end
-- web evSafe(from, n): up to n habitable cities that aren't the target and have no strike incoming, nearest first
function T.EvSafeN(s, from, now, n)
	local Civil = require(Shared:WaitForChild("Civil"))
	local inc = {}
	local m = type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil
	for _, x in ipairs(m and type(m.inc) == "table" and m.inc or {}) do
		if type(x) == "table" and T.EV.k[x.k] then
			inc[tonumber(x.city) or 0] = true
		end
	end
	local L = {}
	for i in ipairs(Data.Cities) do
		if i ~= from and not inc[i] and not Civil.Unh(s, i, now) then
			table.insert(L, { i, T.Km(from, i) })
		end
	end
	table.sort(L, function(a, b)
		return a[2] < b[2]
	end)
	local o = {}
	for j = 1, math.min(n or 6, #L) do
		o[j] = L[j][1]
	end
	return o
end
-- web evStart(x, to): the player pressed "Evacuate on Air One" on the alert for the incoming strike x = {k, city, at, n, t}.
-- to must be one of the 6 offered safe cities (else the nearest). Takeoff in prep s, clear of the blast zone in prep + clr s.
function T.EvStart(s, x, to, now)
	now = now or os.time()
	local E = T.EV
	local Tr = T.EvTier(s)
	local ci = type(x) == "table" and tonumber(x.city)
	local c = ci and Data.Cities[ci]
	if not Tr or not c then
		return false, "You don't have Air One Evacuation"
	end
	local a = s.a1
	if a.fl then
		return false, "Air One is already flying"
	end
	if (a.cd or 0) > now then
		return false, ("Air One is on cooldown for %dh"):format(math.ceil((a.cd - now) / 3600))
	end
	if s.trip ~= nil or T.Loc(s) ~= ci then
		return false, "You're no longer in the target city"
	end
	local safe = T.EvSafeN(s, ci, now, 6)
	local d = table.find(safe, tonumber(to)) and tonumber(to) or safe[1]
	if not d then
		return false, "No safe city to fly to"
	end
	if type(s.bunk) == "table" then
		s.bunk.inb = false -- web bunkExit(1)
	end
	local at = tonumber(x.at) or now
	a.fl = { city = ci, to = d, at = at, t0 = now, clr = now + Tr.prep + E.clr, off = now + Tr.prep, j = Tr.jets, ok = now + Tr.prep + E.clr <= at and 1 or 0 }
	a.cd = now + Tr.cd * GDAY
	a.n += 1
	return true, ("✈ Your security detail is moving you to Air One in %s: takeoff in %ds, clear of the blast zone in %ds, bound for %s%s"):format(c.name, Tr.prep, Tr.prep + E.clr, Data.Cities[d].name, a.fl.ok == 1 and "" or " · the warning is short, you may not make it")
end
-- web evClear: Air One clears the blast zone, the player is airborne (an ordinary plane trip flagged a1/ev); escort jets vs fighters
local function evClear(s, now, log, rnd)
	local a, E = s.a1, T.EV
	local f = a.fl
	local c, d = Data.Cities[f.city], Data.Cities[f.to]
	f.up = 1
	local dur = math.max(E.flyS[1], math.min(E.flyS[2], T.Km(f.city, f.to) / E.kmS))
	s.trip = { mode = "plane", n = "Air One", from = f.city, to = f.to, dep = now, arr = now + dur, a1 = true, ev = true }
	f.arr = now + dur
	table.insert(log, ("Government: ✈ Air One is clear of the blast zone over %s, bound for %s"):format(c.name, d.name))
	local m = s.pol and s.pol.mil
	if type(m) == "table" and type(m.wars) == "table" and next(m.wars) ~= nil and rnd() < E.atk then
		if rnd() < math.min(E.maxP, (tonumber(f.j) or 0) * E.jetP) then
			f.esc = 1
			table.insert(log, ("Government: ✈ Enemy fighters went after Air One: your %d escort jets drove them off"):format(f.j))
		else
			f.hit = 1
			a.own = false
			airLose(s, "Air One was shot up by enemy fighters", log)
			table.insert(log, ("Government: ✈ Enemy fighters hit Air One: it limps on to %s and is written off. You survived."):format(d.name))
		end
	end
end
-- web evTick (the flight part): clear the blast zone on time, drop a flight you walked away from or that has landed
function T.EvFly(s, log, now, rnd)
	T.GovSt(s)
	local a = s.a1
	local f = a.fl
	if not f then
		return
	end
	local here = s.trip == nil and T.Loc(s) == f.city
	if not f.up and now >= f.clr and here then
		evClear(s, now, log, rnd or math.random)
	elseif not f.up and not here and now >= f.clr then
		a.fl = nil
	elseif f.up and not (type(s.trip) == "table" and s.trip.a1) then
		a.fl = nil
	end
end
-- web evStart + evLand + evClear in one step (Roblox strikes land at once, so your detail reacts the moment it is launched):
-- k lands on city ci while you are there. Returns true if Air One got you out, so the strike's losses are skipped (web bunkPlayer).
function T.Evac(s, k, ci, now, log, rnd, sid)
	rnd = rnd or math.random
	now = now or os.time()
	local E = T.EV
	local Tr = E.k[k] and T.EvTier(s)
	local c = Data.Cities[ci]
	if not Tr or not c or s.trip or T.Loc(s) ~= ci then
		return false
	end
	local a = s.a1
	-- web evLand: a flight started from the alert (evStart) decides it; an alert you didn't act on means no evacuation
	local f = a.fl
	if f and f.city == ci and not f.up then
		if now >= f.clr then
			evClear(s, now, log, rnd)
			return true
		end
		local prog = math.clamp((now - f.t0) / math.max(1, f.clr - f.t0), 0, 1)
		if rnd() < E.short + (1 - E.short) * prog then
			evClear(s, now, log, rnd)
			table.insert(log, ("Government: ✈ Air One got airborne just ahead of the blast over %s"):format(c.name))
			return true
		end
		f.lost = 1
		a.fl = nil
		return false
	end
	-- only the alerted strike (a.al.id; old alerts without an id: any strike on that city) skips the automatic evacuation
	if type(a.al) == "table" and a.al.city == ci and now <= (tonumber(a.al.till) or 0) and (a.al.id == nil or a.al.id == sid) then
		return false
	end
	if (a.cd or 0) > now then
		table.insert(log, ("Government: ✈ Air One is on cooldown for %dh: it could not get you out of %s"):format(math.ceil((a.cd - now) / 3600), c.name))
		return false
	end
	local to, km = T.EvSafe(s, ci, now)
	if not to then
		return false
	end
	a.cd = now + Tr.cd * GDAY
	a.n += 1
	if type(s.bunk) == "table" then
		s.bunk.inb = false -- web bunkExit
	end
	-- web evLand: clear of the blast zone in prep + clr seconds; with too short a warning survival falls to short..1 by progress
	local tt = Tr.prep + E.clr
	local prog = math.min(1, (E.warn[k] or 120) / math.max(1, tt))
	if prog < 1 and rnd() >= E.short + (1 - E.short) * prog then
		table.insert(log, ("Government: ✈ Air One could not get airborne before the blast over %s"):format(c.name))
		return false
	end
	local d = Data.Cities[to]
	local dur = math.max(E.flyS[1], math.min(E.flyS[2], km / E.kmS))
	s.trip = { mode = "plane", n = "Air One", from = ci, to = to, dep = now, arr = now + dur, a1 = true, ev = true }
	table.insert(log, ("Government: ✈ Your security detail got you aboard Air One in %s: clear of the blast zone in %ds, bound for %s"):format(c.name, tt, d.name))
	-- web evClear: while you are at war, enemy fighters may go after Air One; each escort jet may drive them off
	local m = s.pol and s.pol.mil
	if type(m) == "table" and type(m.wars) == "table" and next(m.wars) ~= nil and rnd() < E.atk then
		if rnd() < math.min(E.maxP, Tr.jets * E.jetP) then
			table.insert(log, ("Government: ✈ Enemy fighters went after Air One: your %d escort jets drove them off"):format(Tr.jets))
		else
			a.own = false
			airLose(s, "Air One was shot up by enemy fighters", log)
			table.insert(log, ("Government: ✈ Enemy fighters hit Air One: it limps on to %s and is written off. You survived."):format(d.name))
		end
	end
	return true
end
function T.Tick(s, log)
	T.EvTick(s, log)
	T.EvFly(s, log, os.time())
	local t = s.trip
	if not t or os.time() < t.arr then
		return
	end
	s.trip = nil
	if t.lcl then -- web runTrip, local ride: "Arrived at <spot>"
		s.loc = { city = t.to, lat = tonumber(t.lat), lon = tonumber(t.lon), spot = t.lbl }
		table.insert(log, "Arrived at " .. tostring(t.lbl))
		return
	end
	s.loc = { city = t.to }
	table.insert(log, ("%s in %s · Welcome to %s"):format(t.mode == "plane" and "Landed" or "Arrived", Data.Cities[t.to].name, Data.Cities[t.to].name))
end
function T.Car(s, a, k)
	if a == "buy" then
		local c = T.CK[k]
		if not c then
			return false, "Pick a car"
		end
		local trade = s.car and T.CK[s.car.k] and T.CK[s.car.k].p * 0.6 or 0
		if s.cash < c.p then
			return false, c.n .. " costs " .. money(c.p)
		end
		s.cash += trade - c.p
		s.car = { k = k }
		return true, ("You bought a %s%s"):format(string.lower(c.n), trade > 0 and (" (trade-in " .. money(trade) .. ")") or "")
	elseif a == "sell" and s.car and T.CK[s.car.k] then
		local v = T.CK[s.car.k].p * 0.6
		s.cash += v
		s.car = nil
		return true, "Car sold"
	end
	return false, "No car"
end
-- buy/upgrade government transport and private jets/boats
function T.GovAct(s, a, k)
	T.GovSt(s)
	local function pay(c, what)
		if s.cash < c then
			return false, what .. " costs " .. money(c)
		end
		s.cash -= c
		return true
	end
	if a == "luxbuy" or a == "luxsell" or a == "luxmode" or a == "luxvac" then
		return T.LuxAct(s, a, k, os.time())
	end
	if not T.Gov(s) then
		return false, "Government transport is for office holders: win an office first"
	end
	if a == "a1buy" then
		if s.a1.own then
			return false, "You already own Air One"
		end
		local ok, e = pay(T.AIR.cost, "Air One")
		if not ok then
			return false, e
		end
		s.a1.own, s.a1.tl = true, 1
		return true, "✈ Air One is yours"
	elseif a == "a1up" then
		local L = T.AIR.lv[(s.a1.tl or 1) + 1]
		if not s.a1.own then
			return false, "You need Air One first"
		elseif not L then
			return false, "Air One travel is fully upgraded"
		end
		local ok, e = pay(L.cost, L.n)
		if not ok then
			return false, e
		end
		s.a1.tl += 1
		return true, "✈ Air One upgraded: " .. L.n
	elseif a == "evbuy" then
		-- web evBuy: the next tier, paid on top of the one before, from cash on the server
		local nx = (s.a1.ev or 0) + 1
		local L = T.EV.tiers[nx]
		if not T.EV.open then
			return false, "Evacuation is not available yet: nothing launches ICBMs at you in this game."
		elseif not s.a1.own then
			return false, "Requires Air One"
		elseif not L then
			return false, "Evacuation is at max tier"
		end
		local ok, e = pay(L.cost, L.n)
		if not ok then
			return false, e
		end
		s.a1.ev = nx
		return true, "✈ " .. L.n .. " ready"
	elseif a == "g1" or a == "s1" then
		local C, st = a == "g1" and T.G1 or T.S1, s[a]
		local L = C.lv[st.lv + 1]
		if not L then
			return false, "Already at max level"
		end
		local ok, e = pay(L.cost, L.n)
		if not ok then
			return false, e
		end
		st.lv += 1
		return true, ("%s %s: %s · %d escorts"):format(a == "g1" and "🚙 Ground One" or "🛥 Sea One", st.lv == 1 and "is yours" or "upgraded", L.n, L.esc)
	end
	return false, "Unknown action"
end
-- every real hour (one game day): upkeep; out of office the motorcade/yacht drop to level 1
function T.Day(s, log)
	T.GovSt(s)
	local cost = 0
	for _, pair in ipairs({ { "g1", T.G1, "Ground One" }, { "s1", T.S1, "Sea One" } }) do
		local st = s[pair[1]]
		if st.lv > 0 then
			if not T.Gov(s) then
				if st.lv > 1 then
					st.lv = 1
					table.insert(log, pair[3] .. " lost its upgrades: you're out of office")
				end
			else
				cost += pair[2].lv[st.lv].up
			end
		end
	end
	for _, k in ipairs(s.luxv) do
		cost += T.LK[k] and T.LK[k].up or 0
	end
	cost -= T.LuxNet(s) -- web luxIncome: chartered items earn gr - up
	s.cash -= cost
	return cost
end
-- web luxIncome, charter half: what chartered items net (gr - up). Roblox pays it with the other luxury upkeep in T.Day.
function T.LuxNet(s)
	local v = 0
	for _, k in ipairs(type(s.luxb) == "table" and s.luxb or {}) do
		local x = T.LK[k]
		if x then
			v += x.gr - x.up
		end
	end
	return v
end
-- web life luxbuy / luxsell / luxmode / luxvac (2071-2075)
function T.LuxAct(s, a, k, now)
	T.GovSt(s)
	local x = T.LK[k]
	if not x then
		return false, "Pick one"
	end
	local pv, pb = table.find(s.luxv, k), table.find(s.luxb, k)
	if a == "luxbuy" then
		if pv or pb then
			return false, "You already own one"
		end
		if s.cash < x.cost then
			return false, x.n .. " costs " .. money(x.cost)
		end
		s.cash -= x.cost
		table.insert(s.luxv, k)
		return true, "Bought: " .. x.n
	end
	if not (pv or pb) then
		return false, "You don't own that"
	end
	if a == "luxsell" then
		if pv then
			table.remove(s.luxv, pv)
		else
			table.remove(s.luxb, pb)
		end
		s.cash += x.cost * 0.8
		return true, ("Sold %s for %s"):format(x.n, money(x.cost * 0.8))
	elseif a == "luxmode" then
		if pv then
			table.remove(s.luxv, pv)
			table.insert(s.luxb, k)
			return true, x.n .. " now runs as a charter business"
		end
		table.remove(s.luxb, pb)
		table.insert(s.luxv, k)
		return true, x.n .. " is kept for you"
	elseif a == "luxvac" then
		if pb then
			return false, "It's chartered out: keep it for yourself first"
		end
		local at = tonumber(s.luxvac[k]) or 0
		if now < at + T.LUXVAC then
			return false, ("Next vacation in %d h"):format(math.ceil((at + T.LUXVAC - now) / 3600))
		end
		s.need = s.need or { h = 100, f = 100, m = 100 }
		s.luxvac[k] = now
		s.need.m = math.min(100, (s.need.m or 0) + x.vac)
		s.need.f = math.min(100, (s.need.f or 0) + math.floor(x.vac / 2 + 0.5))
		return true, ("Vacation on your %s: mood %d%%"):format(string.lower(x.n), math.floor(s.need.m + 0.5))
	end
	return false, "Unknown action"
end
-- web rideOptions (17153): rides inside the city you're in. Spots = web airportPos / stationPos (autoPos with hash01) and the centre.
local function fnv01(str)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		h = (bit32.band(h, 0xffff) * 16777619 + (bit32.rshift(h, 16) * 16777619) % 65536 * 65536) % 4294967296
	end
	return (h % 100000) / 100000
end
T.Hash01 = fnv01
local function autoPos(key, c, rmin, rmax)
	local a, r = fnv01(key .. "a") * math.pi * 2, rmin + fnv01(key .. "r") * (rmax - rmin)
	return c.lat + math.sin(a) * r / 111, c.lon + math.cos(a) * r / 111 / math.cos(math.rad(c.lat))
end
function T.Spots(ci)
	local c = Data.Cities[ci]
	local o = {}
	if T.Airport(ci) then
		local la, lo = autoPos("airport:" .. (ci - 1), c, 14, 24) -- web city ids are 0-based
		table.insert(o, { id = "air", label = "Airport", lat = la, lon = lo })
	end
	local la, lo = autoPos("station:" .. (ci - 1), c, 0.3, 1.2)
	table.insert(o, { id = "stn", label = "Central station", lat = la, lon = lo })
	table.insert(o, { id = "ctr", label = "City centre", lat = c.lat, lon = c.lon })
	return o
end
function T.Pos(s)
	local ci = T.Loc(s)
	local c = Data.Cities[ci]
	return tonumber(s.loc.lat) or c.lat, tonumber(s.loc.lon) or c.lon
end
function T.Rides(s, spot)
	local la, lo = T.Pos(s)
	local km = math.sqrt(((spot.lat - la) * 111) ^ 2 + ((spot.lon - lo) * 111 * math.cos(math.rad(la))) ^ 2)
	local o = {}
	if km < 4 then
		table.insert(o, { m = "walk", n = "Walk", price = 0, sec = km * 60 })
	end
	table.insert(o, { m = "cbus", n = "City bus", price = 3.25, sec = 30 + km * 15 })
	table.insert(o, { m = "taxi", n = "Taxi", price = math.floor((4 + 1.9 * km) * 100 + 0.5) / 100, sec = 15 + km * 8 })
	if table.find(type(s.luxv) == "table" and s.luxv or {}, "heli") then -- web luxHeli: a kept (not chartered) helicopter
		table.insert(o, { m = "heli", n = "Your helicopter", price = math.floor((20 + km * 6) * 100 + 0.5) / 100, sec = 8 + km * 1.5 })
	end
	local car = s.car and T.CK[s.car.k]
	if car then
		table.insert(o, { m = "drive", n = "Your car", price = math.floor(km * car.fuel * 100 + 0.5) / 100, sec = 10 + km * 7 / car.f })
	end
	return km, o
end
-- web startTrip(dest, opt, local=true): owner discounts (bus line on the city bus, taxi company on taxis), cash, a local trip
function T.Ride(s, spotId, m, jailed, now)
	if jailed then
		return false, "You can't travel from prison"
	end
	if s.trip then
		return false, "You're already travelling"
	end
	local ci = T.Loc(s)
	local spot
	for _, x in ipairs(T.Spots(ci)) do
		if x.id == spotId then
			spot = x
		end
	end
	if not spot then
		return false, "Pick a place"
	end
	local _, o = T.Rides(s, spot)
	local opt
	for _, x in ipairs(o) do
		if x.m == m then
			opt = x
		end
	end
	if not opt then
		return false, "No such ride"
	end
	local f, why, price = 1, "", opt.price
	if m == "cbus" and ownIn(s, ci, "busline") then
		f, why = 0.5, "your bus line"
	elseif m == "taxi" and ownIn(s, ci, "taxico") then
		f, why = 0.5, "your taxi company"
	end
	if f < 1 then
		price = math.floor(price * f * 100 + 0.5) / 100
	end
	if (s.cash or 0) < price then
		return false, "You need " .. money(price) .. " for that"
	end
	s.cash -= price
	if type(s.bunk) == "table" and s.bunk.inb then
		s.bunk.inb = false
	end
	s.trip = { mode = m, n = opt.n, from = ci, to = ci, dep = now, arr = now + math.max(1, opt.sec), lcl = true, lbl = spot.label, lat = spot.lat, lon = spot.lon,
		flat = (T.Pos(s)), flon = select(2, T.Pos(s)) }
	return true, ("%s to %s%s"):format(opt.n, spot.label, f < 1 and (" · %d%% off with %s"):format(math.floor((1 - f) * 100 + 0.5), why) or "")
end

return T

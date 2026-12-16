-- Personal extras from the web game: home gear (GEAR), gigs and rideshare (GIGS, gigTap, rideStart), career ranks (CAREER),
-- daily reward, goals (GOALS), net-worth ranks (RANKS) and achievements (ACH).
-- s.gear = {[k] = true}; s.gig = {i, taps, combo, last, en, today, day, t, ride = {e, pay}, rides};
-- s.career = {key, rank, ch, cd, tasks = {{k, h, v, r, e}}, since}; s.daily = {last, streak}; s.goals = {id...}; s.rank; s.ach = {[id] = time}
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local MD = require(Shared:WaitForChild("MoreData"))
local Life = require(Shared:WaitForChild("Life"))
local X = { KEY = "life" }
local DAY = 3600
X.GEAR, X.GIGS, X.RANKS = MD.GEAR, MD.GIGS, MD.RANKS
X.GK = {}
for _, g in ipairs(X.GEAR) do
	X.GK[g.k] = g
end
X.CATS = { "Appliances", "Electronics", "Furniture", "Fitness", "Fashion" }
X.RIDE = { ms = 8, en = 6, tier = MD.RIDE_TIER }
X.CAREER = {
	slots = 3, ranks = { [0] = "", "Senior ", "Lead ", "Head " }, rankW = 0.12, minH = { [0] = 6, 16, 36 }, need = 60, max = 95, peak = 90, cool = 2, failKeep = 0.5,
	T = {
		shift = { n = "Work %d h on site", h = { 3, 5 }, p = 12 },
		present = { n = "Stay in your work city %d h straight", h = { 2, 3 }, p = 8 },
		well = { n = "Keep Health/Food/Mind ≥ 60 for %d h", h = { 2, 4 }, p = 10 },
		peak = { n = "Be in top shape (all needs ≥ 90%%) %d h", h = { 1, 2 }, p = 14 },
		clean = { n = "No arrests or records for %d h", h = { 12, 24 }, p = 10 },
		study = { n = "Earn an education certificate", h = { 1, 1 }, p = 20 },
	},
	TK = { "shift", "present", "well", "peak", "clean", "study" },
}
local CA = X.CAREER

local function jailed(s)
	return s.jail ~= nil and s.jail["until"] > os.time()
end
local function hereCity(s)
	return Data.Cities[(s.loc and s.loc.city) or (s.home and s.home.city) or 1]
end
local function count(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end
local function r2(v)
	return math.floor(v * 100 + 0.5) / 100
end

-- gigs ---------------------------------------------------------------------------
function X.Gig(s, now)
	local g = s.gig
	if type(g) ~= "table" then
		g = { i = 1, taps = 0, combo = 0, last = 0, en = 100, today = 0, day = 0, t = now }
		s.gig = g
	end
	-- `now` is os.clock() (server uptime): after a restart the stored stamps are ahead of it
	if (g.t or now) > now then
		g.t = now
	end
	if (g.last or 0) > now then
		g.last = 0
	end
	g.en = math.min(100, g.en + (now - (g.t or now)) * 0.5)
	g.t = now
	if now - (g.last or 0) > 1.5 then
		g.combo = 0
	end
	local d = math.floor(os.time() / 86400)
	if d ~= g.day then
		g.day = d
		g.today = 0
	end
	return g
end
function X.GigPay(s, g)
	if jailed(s) then
		return 0.1
	end
	local c = hereCity(s)
	return r2(X.GIGS[g.i].p * Life.COL(c) * (1 + math.min(1, g.combo / 50)) * (g.en < 10 and 0.05 or 1) * (1 + math.min(0.5, (s.exp or 0) * 0.002)) * ((s.gear or {}).laptop and 1.05 or 1))
end
function X.RidePay(s)
	if not s.car then
		return 0
	end
	return r2(12 * Life.COL(hereCity(s)) * (X.RIDE.tier[s.car.k] or 1) * (1 + math.min(0.5, (s.exp or 0) * 0.002)) * ((s.gear or {}).phone and 1.05 or 1))
end

-- career -------------------------------------------------------------------------
local function eduN(s)
	return count(s.edu)
end
local function newTask(s, skip, now)
	local ks = {}
	local allEdu = eduN(s) >= #(Data.Edu or {})
	for _, k in ipairs(CA.TK) do
		if not skip[k] and not (k == "study" and allEdu) then
			table.insert(ks, k)
		end
	end
	local k = ks[math.random(#ks)]
	local t = CA.T[k]
	return { k = k, h = t.h[1] + math.random(0, t.h[2] - t.h[1]), v = 0, t = now, r = #(s.rec or {}), e = eduN(s) }
end
local function fill(s, C, now)
	while #C.tasks < CA.slots do
		local skip = {}
		for _, t in ipairs(C.tasks) do
			skip[t.k] = true
		end
		table.insert(C.tasks, newTask(s, skip, now))
	end
end
function X.Career(s, now)
	local C = s.career
	if type(C) ~= "table" then
		C = {}
		s.career = C
	end
	local key = Life.CareerKey(s)
	if C.key ~= key then
		C.key, C.rank, C.ch, C.cd, C.tasks, C.since = key, 0, 0, 0, {}, now
	end
	C.rank, C.ch, C.tasks, C.since = C.rank or 0, C.ch or 0, C.tasks or {}, C.since or now
	if s.job then
		fill(s, C, now)
	end
	return C
end
local function careerTick(s, log, ctx)
	if not s.job then
		if s.career then
			s.career.key = ""
		end
		return
	end
	local C = X.Career(s, ctx.now)
	local dt = ctx.hours or 0
	if jailed(s) then
		C.ch = 0
		C.tasks = {}
		fill(s, C, ctx.now)
		return
	end
	local atWork = not s.trip and s.loc and s.loc.city == s.job.city
	local m, rec, edu = Life.NeedMin(s), #(s.rec or {}), eduN(s)
	for _, t in ipairs(C.tasks) do
		if t.k == "shift" then
			if atWork and Life.WageMult(s) > 0 then
				t.v += dt
			end
		elseif t.k == "present" then
			t.v = atWork and t.v + dt or 0
		elseif t.k == "well" then
			t.v = m >= 60 and t.v + dt or 0
		elseif t.k == "peak" then
			t.v = m >= CA.peak and t.v + dt or 0
		elseif t.k == "clean" then
			if rec > (t.r or 0) then
				t.r, t.v = rec, 0
			else
				t.v += dt
			end
		elseif t.k == "study" then
			t.v = edu > (t.e or 0) and 1 or 0
		end
	end
	for i = #C.tasks, 1, -1 do
		local t = C.tasks[i]
		if t.v >= t.h then
			C.ch = math.min(CA.max, C.ch + CA.T[t.k].p)
			table.insert(log, ("Task done: +%d%% promotion chance"):format(CA.T[t.k].p))
			table.remove(C.tasks, i)
		end
	end
	fill(s, C, ctx.now)
end

-- goals, ranks, achievements -----------------------------------------------------------
local function region(c)
	return c.lon < -30 and "am" or (c.lat < -10 and c.lon > 100) and "oc" or (c.lon < 60 and c.lat < 36 and c.lon > -20) and "af" or c.lon < 50 and "eu" or "as"
end
function X.Facts(s, ctx)
	local f = { nw = ctx.nw or 0, inc = ctx.inc or 0, biz = #(s.shops or {}), maxLv = 0, sites = 0 }
	local cities, ctry, cont = {}, {}, {}
	local function mark(ci)
		local c = Data.Cities[tonumber(ci)]
		if c then
			cities[tonumber(ci)] = true
			ctry[c.country] = true
			cont[region(c)] = true
		end
	end
	f.has = {}
	for _, x in ipairs(s.shops or {}) do
		mark(x.city)
		f.maxLv = math.max(f.maxLv, x.level or 1)
		f.has[x.k] = true
	end
	f.ops = {}
	for _, b in ipairs(s.biz or {}) do
		if b.op then
			f.sites += 1
			f.ops[b.op] = true
			local c = Data.Cities[tonumber(b.city)]
			if c then
				cont[region(c)] = true
			end
		end
	end
	f.cities, f.ctry, f.cont = count(cities), count(ctry), count(cont)
	f.veh, f.tech, f.sats = #(s.fleet or {}), count(s.tech), s.sats or 0
	f.tour = (s.col and s.col.tourists) or 0
	f.mgr, f.hq = count(s.mgr), count(s.hq)
	f.rigs, f.rigLv = #(s.rigs or {}), 0
	for _, r in ipairs(s.rigs or {}) do
		f.rigLv = math.max(f.rigLv, r.lv or 1)
	end
	f.truck = (s.logi and s.logi.done) or 0
	f.day, f.earned = s.days or 0, s.earned or 0
	local moon, mars = false, false
	for _, c in ipairs((s.col and s.col.list) or {}) do
		moon = moon or c.p == "moon" or c.body == "moon"
		mars = mars or c.p == "mars" or c.body == "mars"
	end
	f.moon, f.mars = moon, mars or (s.mb ~= nil)
	local hold = false
	for _, h in pairs((s.mkt and s.mkt.hold) or {}) do
		hold = hold or (type(h) == "table" and (h.q or 0) > 0)
	end
	f.stock = hold
	return f
end
X.GOALS = {
	{ id = "g1", n = "First customer", d = "Open your first business", t = 1, v = "biz", r = 1000 },
	{ id = "g2", n = "Street empire", d = "Own 5 businesses", t = 5, v = "biz", r = 5000 },
	{ id = "g3", n = "Frequent flyer", d = "Do business in 5 cities", t = 5, v = "cities", r = 15000 },
	{ id = "g4", n = "Steady earner", d = "Make $5K profit per hour", t = 5000, v = "inc", r = 20000 },
	{ id = "g5", n = "Top of the line", d = "Get a business to level 5", t = 5, v = "maxLv", r = 40000 },
	{ id = "g6", n = "Five continents", d = "Own something on 5 continents", t = 5, v = "cont", r = 25000 },
	{ id = "g7", n = "Millionaire", d = "Reach $1M net worth", t = 1e6, v = "nw", r = 50000 },
	{ id = "g8", n = "Global brand", d = "Do business in 20 cities", t = 20, v = "cities", r = 60000 },
	{ id = "g9", n = "Hotelier", d = "Make $100K profit per hour", t = 100000, v = "inc", r = 250000 },
	{ id = "g11", n = "Breaking ground", d = "Build a farm, mine or factory", t = 1, v = "sites", r = 3000 },
	{ id = "g12", n = "Industrialist", d = "Run 6 production sites", t = 6, v = "sites", r = 60000 },
	{ id = "g13", n = "Supply chain", d = "Own 3 vehicles", t = 3, v = "veh", r = 40000 },
	{ id = "g14", n = "Eureka", d = "Research 3 technologies", t = 3, v = "tech", r = 25000 },
	{ id = "g15", n = "Into orbit", d = "Launch a satellite from the Space app", t = 1, v = "sats", r = 5e6 },
	{ id = "g16", n = "Space tourism", d = "Fly 100 space tourists to your colonies", t = 100, v = "tour", r = 2.5e7 },
	{ id = "g10", n = "Billionaire", d = "Reach $1B net worth", t = 1e9, v = "nw", r = 0 },
}
local function ge(k, n)
	return function(f)
		return (f[k] or 0) >= n
	end
end
X.ACH = {
	{ "biz1", "🏪", "Open for business", "Open your first business", ge("biz", 1) },
	{ "biz5", "🛍️", "Small chain", "Own 5 businesses", ge("biz", 5) },
	{ "biz25", "🏬", "Franchise", "Own 25 businesses", ge("biz", 25) },
	{ "biz100", "🏙️", "Conglomerate", "Own 100 businesses", ge("biz", 100) },
	{ "city3", "🗺️", "Branching out", "Do business in 3 cities", ge("cities", 3) },
	{ "city10", "🧭", "Ten-city tour", "Do business in 10 cities", ge("cities", 10) },
	{ "city30", "🌆", "Metropolitan", "Do business in 30 cities", ge("cities", 30) },
	{ "city60", "🌃", "Everywhere at once", "Do business in 60 cities", ge("cities", 60) },
	{ "ctry2", "✈️", "Gone abroad", "Do business in 2 countries", ge("ctry", 2) },
	{ "ctry5", "🌍", "Multinational", "Do business in 5 countries", ge("ctry", 5) },
	{ "ctry15", "🌐", "Global player", "Do business in 15 countries", ge("ctry", 15) },
	{ "ctry30", "🪐", "World empire", "Do business in 30 countries", ge("ctry", 30) },
	{ "cont5", "🧳", "Five continents", "Own something on 5 continents", ge("cont", 5) },
	{ "nw1e4", "💵", "Pocket money", "Reach $10K net worth", ge("nw", 1e4) },
	{ "nw1e5", "💰", "Six figures", "Reach $100K net worth", ge("nw", 1e5) },
	{ "nw1e6", "🥂", "Millionaire", "Reach $1M net worth", ge("nw", 1e6) },
	{ "nw1e7", "🛥️", "Multi-millionaire", "Reach $10M net worth", ge("nw", 1e7) },
	{ "nw1e8", "🏝️", "Nine figures", "Reach $100M net worth", ge("nw", 1e8) },
	{ "nw1e9", "👑", "Billionaire", "Reach $1B net worth", ge("nw", 1e9) },
	{ "nw1e10", "💎", "Ten-figure tycoon", "Reach $10B net worth", ge("nw", 1e10) },
	{ "inc1e3", "📈", "Cash flow", "Make $1K profit per hour", ge("inc", 1e3) },
	{ "inc1e4", "📊", "Money machine", "Make $10K profit per hour", ge("inc", 1e4) },
	{ "inc1e5", "🚀", "Printing money", "Make $100K profit per hour", ge("inc", 1e5) },
	{ "earn1e6", "🧾", "First million earned", "Earn $1M over your career", ge("earned", 1e6) },
	{ "earn1e9", "🏦", "Billion-dollar career", "Earn $1B over your career", ge("earned", 1e9) },
	{ "lv5", "⭐", "Top of the line", "Get a business to level 5", ge("maxLv", 5) },
	{ "hotel", "🏨", "Hotelier", "Own a hotel", function(f) return f.has.hotel == true end },
	{ "casino", "🎰", "The house always wins", "Open a casino", function(f) return f.has.casino == true end },
	{ "mgr1", "🧑‍💼", "Delegator", "Hire a city manager", ge("mgr", 1) },
	{ "mgr10", "👔", "Management team", "Have 10 city managers", ge("mgr", 10) },
	{ "hq", "🏢", "Headquarters", "Open a company HQ", ge("hq", 1) },
	{ "site1", "🏭", "Breaking ground", "Run a farm, mine or factory", ge("sites", 1) },
	{ "site10", "⚙️", "Industrial base", "Run 10 production sites", ge("sites", 10) },
	{ "oilwell", "🛢️", "Black gold", "Drill an oil well", function(f) return f.ops.oilwell == true end },
	{ "veh1", "🚚", "On the road", "Own a vehicle", ge("veh", 1) },
	{ "veh10", "🚛", "Fleet owner", "Own 10 vehicles", ge("veh", 10) },
	{ "truck1", "📦", "First haul", "Complete a trucking job", ge("truck", 1) },
	{ "truck50", "🛣️", "Logistics pro", "Complete 50 trucking jobs", ge("truck", 50) },
	{ "rig1", "🌊", "Offshore", "Build an oil rig", ge("rigs", 1) },
	{ "rig3", "⛽", "Oil baron", "Run 3 oil rigs", ge("rigs", 3) },
	{ "rig5lv", "🏗️", "Super rig", "Upgrade an oil rig to level 5", ge("rigLv", 5) },
	{ "tech1", "🔬", "Eureka", "Research a technology", ge("tech", 1) },
	{ "tech5", "🧪", "R&D lab", "Research 5 technologies", ge("tech", 5) },
	{ "tech15", "🧠", "Innovator", "Research 15 technologies", ge("tech", 15) },
	{ "sat", "🛰️", "Into orbit", "Launch a satellite from the Space app", ge("sats", 1) },
	{ "tour", "🎢", "Space tourism", "Fly 100 space tourists to your colonies", ge("tour", 100) },
	{ "pand", "😷", "Weathered the storm", "Live through a pandemic", function(_, s) return s.pand ~= nil and #(s.pand.hist or {}) > 0 end },
	{ "war", "⚔️", "War profiteer", "Earn from a war supply contract", function(_, s) return (s.wsupT or 0) > 0 end },
	{ "bunk", "🛡️", "Prepper", "Build a bunker", function(_, s) return s.bunk ~= nil and (s.bunk.lv or 0) >= 1 end },
	{ "bank", "🏛️", "Bank founder", "Found your own bank", function(_, s) return s.ob ~= nil end },
	{ "elect", "🗳️", "Elected", "Win your first election", function(_, s) return s.pol ~= nil and (s.pol.r or -1) >= 0 end },
	{ "leader", "🎖️", "Head of state", "Win the top office in a country", function(_, s) return s.pol ~= nil and (s.pol.r or -1) >= 2 end },
	{ "moon", "🌙", "Moon base", "Run a colony on the Moon", function(f) return f.moon end },
	{ "mars", "🔴", "Red planet", "Run a colony on Mars", function(f) return f.mars end },
	{ "gang", "🕶️", "Connected", "Join or start a crew", function(_, s) return s.ug ~= nil and s.ug.gang ~= nil end },
	{ "stock", "📉", "Investor", "Hold a stock or asset on the market", function(f) return f.stock end },
	{ "day30", "📅", "Month in", "Play to day 30", ge("day", 30) },
	{ "day365", "🎂", "One year on", "Play to day 365", ge("day", 365) },
	{ "goals", "🏆", "Goal getter", "Complete every goal", function(_, s) return #(s.goals or {}) >= #X.GOALS end },
}
function X.RankOf(nw)
	local i = 1
	for k, r in ipairs(X.RANKS) do
		if nw >= r[3] then
			i = k
		end
	end
	return i
end
local function has(list, id)
	for _, v in ipairs(list) do
		if v == id then
			return true
		end
	end
	return false
end
local function checks(s, log, ctx)
	s.goals = s.goals or {}
	local f = X.Facts(s, ctx)
	for _, g in ipairs(X.GOALS) do
		if not has(s.goals, g.id) and (f[g.v] or 0) >= g.t then
			table.insert(s.goals, g.id)
			s.cash += g.r
			table.insert(log, ("Goal: %s%s"):format(g.n, g.r > 0 and (" · +$%d"):format(g.r) or ""))
		end
	end
	local i = X.RankOf(f.nw)
	if s.rank == nil then
		s.rank = i
	elseif i > s.rank then
		s.rank = i
		local r = X.RANKS[i]
		local bonus = math.floor(r[3] * 0.02 + 0.5)
		s.cash += bonus
		table.insert(log, ("%s Rank up: %s! Bonus $%d"):format(r[1], r[2], bonus))
	end
	local first = type(s.ach) ~= "table"
	if first then
		s.ach = {}
	end
	local got = {}
	for _, a in ipairs(X.ACH) do
		if not s.ach[a[1]] then
			local ok, v = pcall(a[5], f, s)
			if ok and v then
				s.ach[a[1]] = ctx.now
				table.insert(got, a)
			end
		end
	end
	if #got > 3 or (first and #got > 0) then
		table.insert(log, ("🏆 %d achievements unlocked · see Trophies on your phone"):format(#got))
	else
		for _, a in ipairs(got) do
			table.insert(log, "🏆 Achievement: " .. a[3])
		end
	end
end

function X.Tick(s, log, ctx)
	local g = s.gig
	if g and g.ride and ctx.now >= g.ride.e then
		local v = g.ride.pay
		g.ride = nil
		g.rides = (g.rides or 0) + 1
		s.cash += v
		s.earned = (s.earned or 0) + v
		g.today = (g.today or 0) + v
		table.insert(log, ("Ride complete · +$%.2f"):format(v))
	end
	careerTick(s, log, ctx)
	s.chk = (s.chk or 0) + 1
	if s.chk % 3 == 0 then
		checks(s, log, ctx)
	end
end
function X.Worth(s)
	local t = 0
	for k in pairs(s.gear or {}) do
		t += X.GK[k] and X.GK[k].p * 0.5 or 0
	end
	return t
end
local function dayN(now)
	return math.floor(now / 86400)
end
function X.DailyValue(inc, streak)
	return math.min(10000, math.floor(math.clamp(inc * 0.05, 100, 1500) * math.min(7, streak) + 0.5))
end
function X.Act(s, ctx, a, x)
	local now = ctx.now
	if a == "buygear" or a == "sellgear" then
		local G = X.GK[x]
		if not G then
			return false, "Unknown item"
		end
		s.gear = s.gear or {}
		if a == "buygear" then
			if s.gear[x] then
				return false, "Already owned"
			end
			if s.cash < G.p then
				return false, "Not enough cash"
			end
			s.cash -= G.p
			s.gear[x] = true
			return true, G.n .. " bought"
		end
		if not s.gear[x] then
			return false, "Not owned"
		end
		s.gear[x] = nil
		s.cash += G.p * 0.5
		return true, G.n .. " sold"
	elseif a == "gigtap" then
		local g = X.Gig(s, os.clock())
		local t = os.clock()
		if t - (g.last or 0) < 0.15 then
			return false, nil
		end
		local v = X.GigPay(s, g)
		g.combo = (t - (g.last or 0) < 1.5) and g.combo + 1 or 1
		g.last = t
		g.taps += 1
		g.en = math.max(0, g.en - 1.2)
		s.cash += v
		s.earned = (s.earned or 0) + v
		g.today = (g.today or 0) + v
		if s.need and g.taps % 40 == 0 then
			s.need.m = math.max(0, s.need.m - 1)
		end
		return true, nil
	elseif a == "gigpick" then
		local g = X.Gig(s, os.clock())
		local i = tonumber(x)
		if not X.GIGS[i] or g.taps < X.GIGS[i].u then
			return false, "Not unlocked yet"
		end
		g.i = i
		return true, nil
	elseif a == "ride" then
		local g = X.Gig(s, os.clock())
		if not s.car then
			return false, "Buy a car to drive"
		end
		if g.ride or jailed(s) then
			return false, "Already driving"
		end
		if g.en < X.RIDE.en then
			return false, "Too tired to drive, rest a bit"
		end
		g.en -= X.RIDE.en
		g.ride = { e = now + X.RIDE.ms, pay = X.RidePay(s) }
		return true, "Ride accepted"
	elseif a == "promo" then
		if not s.job then
			return false, "No job"
		end
		local C = X.Career(s, now)
		local r = C.rank
		if r >= 3 or jailed(s) then
			return false, "Top of the ladder"
		end
		local inR = (now - C.since) / DAY
		if inR < CA.minH[r] then
			return false, "Needs more time in role"
		end
		if not ctx.dev and now < (C.cd or 0) then
			return false, "Promotion on cooldown"
		end
		if C.ch < 1 then
			return false, "Complete tasks first"
		end
		if math.random() * 100 < C.ch then
			C.rank += 1
			C.ch = 0
			C.since = now
			C.tasks = {}
			fill(s, C, now)
			local j = Life.JobByKey[s.job.k]
			return true, ("Promoted to %s%s! +12%% pay"):format(CA.ranks[C.rank], j and j.name or "")
		end
		C.ch = math.floor(C.ch * CA.failKeep)
		C.cd = ctx.dev and 0 or now + CA.cool * DAY
		return true, "Promotion denied. Try again later."
	elseif a == "daily" then
		local D = s.daily
		if type(D) ~= "table" then
			D = { last = 0, streak = 0 }
			s.daily = D
		end
		local d = dayN(now)
		if D.last >= d then
			return false, "Come back tomorrow"
		end
		D.streak = D.last == d - 1 and D.streak + 1 or 1
		D.last = d
		local v = X.DailyValue(ctx.inc or 0, D.streak)
		s.cash += v
		return true, ("🎁 Daily reward: +$%d · streak day %d"):format(v, D.streak)
	end
	return false, "Unknown action"
end

-- phone screens: Shop (gear), Gigs, Trophies; the career card shows inside Gigs.
local shopTab = "Appliances"
local function shopUI(body, kit)
	local s, T = kit.state, kit.T
	local tr = kit.buttons(body, 1)
	for _, c in ipairs(X.CATS) do
		kit.pill(tr, c, c == shopTab and "solid" or "ghost", function()
			shopTab = c
			kit.repaint()
		end)
	end
	local o = 1
	for _, g in ipairs(X.GEAR) do
		if g.c == shopTab then
			o += 1
			local own = (s.gear or {})[g.k]
			local r = kit.row(body, o)
			kit.text(r, g.n .. (own and " · Owned" or ""), 14, T.ink, kit.BOLD, 1)
			kit.text(r, g.e .. (own and " · Sell for 50%" or ""), 12, T.muted, kit.SANS, 2)
			kit.pill(kit.buttons(r, 3), own and ("Sell " .. kit.money(g.p * 0.5)) or ("Buy " .. kit.money(g.p)), own and "ghost" or "solid", function()
				kit.act("more", "life", own and "sellgear" or "buygear", g.k)
			end)
		end
	end
	kit.text(body, "One of each. Comfort bonuses stack up to 25% slower drain per need.", 11, T.muted, kit.SANS, o + 1)
end
local function gigUI(body, kit)
	local s, T = kit.state, kit.T
	local g = s.gig or { i = 1, taps = 0, combo = 0, en = 100, today = 0 }
	local pay = X.GigPay(s, { i = g.i or 1, combo = g.combo or 0, en = g.en or 100 })
	kit.text(body, ("Energy %d%% · combo ×%.2f · earned today %s · %d taps"):format(math.floor(g.en or 100), 1 + math.min(1, (g.combo or 0) / 50), kit.money(g.today or 0), g.taps or 0), 12, T.muted, kit.MONO, 1)
	local tr = kit.buttons(body, 2)
	for i, x in ipairs(X.GIGS) do
		local locked = (g.taps or 0) < x.u
		kit.pill(tr, locked and (x.u .. " taps") or x.n, i == (g.i or 1) and "solid" or "ghost", function()
			kit.act("more", "life", "gigpick", i)
		end)
	end
	local big = kit.pill(kit.buttons(body, 3), ("%s  ·  +$%.2f"):format(X.GIGS[g.i or 1].v, pay), "solid", function()
		kit.act("more", "life", "gigtap")
	end)
	big.Size = UDim2.new(1, 0, 0, 64)
	big.AutomaticSize = Enum.AutomaticSize.None
	big.TextSize = 18
	if not s.car then
		kit.text(body, "🔒 Rideshare: buy a car to drive", 12, T.muted, kit.SANS, 4)
	elseif g.ride then
		kit.text(body, ("🚗 Driving a passenger… +$%.2f"):format(g.ride.pay), 13, T.good, kit.BOLD, 4)
	else
		kit.pill(kit.buttons(body, 4), ("🚗 Rideshare · Accept ride  +$%.2f · 8s · −6 energy"):format(X.RidePay(s)), "ghost", function()
			kit.act("more", "life", "ride")
		end)
	end
	local D = s.daily or { last = 0, streak = 0 }
	if D.last < dayN(os.time()) then
		kit.pill(kit.buttons(body, 5), ("🎁 Daily reward · day %d"):format(D.last == dayN(os.time()) - 1 and D.streak + 1 or 1), "chip", function()
			kit.act("more", "life", "daily")
		end)
	end
	if s.job and s.career and s.career.key == Life.CareerKey(s) then
		local C, j = s.career, Life.JobByKey[s.job.k]
		local r = C.rank or 0
		local top = r >= 3
		local inR = (os.time() - (C.since or os.time())) / DAY
		kit.section(body, "Career", 6)
		kit.text(body, ("Rank: %slevel · time in rank %.1f h%s"):format(r == 0 and "Entry " or CA.ranks[r], inR, top and "" or (" · next: %s%s (+12%% pay), needs %d h in rank"):format(CA.ranks[r + 1], j and j.name or "", CA.minH[r])), 12, T.ink, kit.SANS, 7)
		kit.text(body, ("Promotion chance %d%% (60%%+ advised)"):format(math.floor(C.ch or 0)), 13, (C.ch or 0) >= CA.need and T.good or T.ink, kit.BOLD, 8)
		if not top then
			local o = 8
			for _, t in ipairs(C.tasks or {}) do
				o += 1
				local TT = CA.T[t.k]
				kit.text(body, ("• %s — %s · +%d%%"):format(TT.n:format(t.h), t.k == "study" and (t.v > 0 and "done" or "—") or ("%.1f/%d"):format(math.min(t.h, t.v), t.h), TT.p), 12, T.muted, kit.SANS, o)
			end
			kit.pill(kit.buttons(body, o + 1), ("Request promotion (%d%%)"):format(math.floor(C.ch or 0)), "solid", function()
				kit.act("more", "life", "promo")
			end)
		end
	end
end
local function trophyUI(body, kit)
	local s, T = kit.state, kit.T
	local A = s.ach or {}
	local n = 0
	for _, a in ipairs(X.ACH) do
		n += A[a[1]] and 1 or 0
	end
	local nw = kit.nw and kit.nw() or 0
	local i = X.RankOf(nw)
	local r, nx = X.RANKS[i], X.RANKS[i + 1]
	kit.text(body, ("%s Rank %d: %s%s"):format(r[1], i, r[2], nx and (" · next: %s %s at %s net worth"):format(nx[1], nx[2], kit.money(nx[3])) or " · top rank!"), 14, T.ink, kit.BOLD, 1)
	kit.section(body, ("Goals · %d / %d"):format(#(s.goals or {}), #X.GOALS), 2)
	local o = 2
	for _, g in ipairs(X.GOALS) do
		o += 1
		local done = has(s.goals or {}, g.id)
		kit.text(body, ("%s %s — %s%s"):format(done and "✅" or "⬜", g.n, g.d, g.r > 0 and (" · " .. kit.money(g.r)) or ""), 12, done and T.good or T.muted, kit.SANS, o)
	end
	o += 1
	kit.section(body, ("Achievements · %d / %d unlocked"):format(n, #X.ACH), o)
	for _, a in ipairs(X.ACH) do
		o += 1
		local u = A[a[1]]
		kit.text(body, ("%s <b>%s</b> — %s"):format(u and a[2] or "🔒", a[3], a[4]), 12, u and T.ink or T.muted, kit.SANS, o)
	end
end
X.APPS = { gearshop = { { "gearshop", "Home Shop", "db2777", "🛋" }, shopUI }, gig = { { "gig", "Gigs", "b45309", "✋" }, gigUI }, trophy = { { "trophy", "Trophies", "a16207", "🏆" }, trophyUI } }
return X

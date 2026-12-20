-- Rental property (web PROPS, propCost, mktRent, simProps) and property flipping (web FLIP, flipMk, flipList, flipDay, flipTick).
-- You act in the city you are in. Rent is paid per real hour; tenants, the market index and listings move once per game day (1 real hour).
-- s.props = {{id, city, k, pct, occ, furn}}; s.flip = {mk, sh, dz, pv, list = {[ci] = {d, l}}, own, hist, n, pr, seq, t}
-- War factor (web flipWar): war level x city damage (Civil.DmgLvl) x 0.9 while an AI missile hit is live. Not ported: flipDay's extra damage odds from city damage and AI hits.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local War = require(Shared:WaitForChild("War"))
local Gov = require(Shared:WaitForChild("Gov"))
-- world events (web wevPropF / wevRenoF, Bazaar.PropF / RenoF): the Construction Boom lifts the property market (6-18%, start and lift
-- hashed from the week, the same on every server) and cuts renovation costs 15%. Bazaar is loaded lazily; a failed load counts as no event.
local function baz()
	local ok, B = pcall(require, Shared:WaitForChild("Bazaar"))
	return ok and type(B) == "table" and B or nil
end
local function evF(k, lo, hi)
	local B = baz()
	local f = B and B[k] and B[k]() or 1
	return (type(f) == "number" and f >= lo and f <= hi) and f or 1
end
local P = { KEY = "prop", APP = { "realty", "Real Estate", "166534", "🏘" } }
local PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
local DEMAND = { 0.7, 0.85, 1, 1.25, 1.6 }
local DAY = 3600
P.LIST = {
	{ k = "studio", n = "Studio flat", cost = 40000, rent = 200, furn = 8000, d = "Singles and students. Quick to fill." },
	{ k = "family", n = "Family apartment", cost = 110000, rent = 520, furn = 20000, d = "Three bedrooms. Families stay a long time." },
	{ k = "suite", n = "Office suite", cost = 250000, rent = 1150, furn = 40000, d = "Small firms. Furnished suites rent for more." },
	{ k = "retail", n = "Retail unit", cost = 400000, rent = 1800, furn = 0, d = "Street-front shop space. Leased unfurnished." },
}
P.PK = {}
for _, x in ipairs(P.LIST) do
	P.PK[x.k] = x
end
P.PCTS = { 60, 75, 100, 120 }
P.FLIP = {
	fee = 0.05, close = 0.02, upk = 0.0015, perCity = 3, max = 20,
	T = {
		condo = { n = "Condo", i = "🏢", b = 55000, s = 1, sz = { 45, 80 }, w = 3 },
		town = { n = "Townhouse", i = "🏘️", b = 110000, s = 1, sz = { 90, 140 }, w = 3 },
		house = { n = "Family house", i = "🏡", b = 170000, s = 2, sz = { 120, 200 }, w = 3 },
		loft = { n = "Loft", i = "🏙️", b = 240000, s = 3, sz = { 110, 180 }, w = 2 },
		shop = { n = "Commercial unit", i = "🏬", b = 380000, s = 3, sz = { 150, 400 }, w = 2 },
		mansion = { n = "Mansion", i = "🏰", b = 1400000, s = 4, sz = { 400, 900 }, w = 1 },
	},
	TK = { "condo", "town", "house", "loft", "shop", "mansion" },
	R = {
		{ k = "cos", n = "Cosmetic", i = "🖌️", cost = 0.06, f = 0.35, cap = 0.8, d = 1 },
		{ k = "full", n = "Full", i = "🔨", cost = 0.17, f = 0.7, cap = 1, d = 3 },
		{ k = "lux", n = "Luxury", i = "💎", cost = 0.2, f = 0.6, cap = 1.25, d = 4, min = 0.7 },
	},
	over = { p = 0.15, lo = 0.2, hi = 0.5 }, ssn = { a = 0.065, b = 0.01 }, war = { [0] = 1, 1, 0.96, 0.82, 0.65 },
}
local FL = P.FLIP
local function city(ci)
	return Data.Cities[tonumber(ci)]
end
local function sz(c)
	return math.clamp(c.size or 3, 1, 5)
end
local function round(v)
	return math.floor(v + 0.5)
end

-- flipping market ----------------------------------------------------------------
function P.F(s)
	local f = s.flip
	if type(f) ~= "table" then
		f = {}
		s.flip = f
	end
	for _, k in ipairs({ "mk", "sh", "dz", "pv", "list" }) do
		if type(f[k]) ~= "table" then
			f[k] = {}
		end
	end
	f.own = f.own or {}
	f.hist = f.hist or {}
	f.n = f.n or 0
	f.pr = f.pr or 0
	f.seq = f.seq or 0
	return f
end
local function drift0(ci)
	return 1 + ((((ci - 1) * 37) % 17) - 8) / 100
end
function P.Ssn(c)
	local t = os.date("!*t")
	local ph = ((((t.yday - 60) % 365) / 365) + (c.lat < 0 and 0.5 or 0)) % 1
	return (FL.ssn.b + FL.ssn.a * math.sin(2 * math.pi * (ph - 0.125))) * (math.abs(c.lat) < 23.5 and 0.5 or 1)
end
-- web flipHit: a live AI missile hit on the city (s.aim.h, Intel.lua)
function P.Hit(s, ci, now)
	now = now or os.time()
	local a = type(s.aim) == "table" and s.aim.h
	for _, x in ipairs(type(a) == "table" and a or {}) do
		if type(x) == "table" and x.city == ci and now < (tonumber(x["until"]) or 0) then
			return x
		end
	end
	return nil
end
-- web flipWar: war level, then lasting city damage (1 - min(0.6, dmgLvl x 0.8), Civil.DmgLvl), then a live AI missile hit x0.9
function P.WarF(s, c, ci)
	local m = FL.war[math.clamp(War.Lvl(s, c.country), 0, 4)] or 1
	if ci then
		local ok, Civil = pcall(require, Shared:WaitForChild("Civil"))
		local dl = ok and Civil.DmgLvl(s, ci) or 0
		if dl > 0 then
			m *= 1 - math.min(0.6, dl * 0.8)
		end
		if P.Hit(s, ci) then
			m *= 0.9
		end
	end
	return m
end
function P.Pres(s, ci)
	local n = 0
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			n += 1
		end
	end
	return 1 + math.min(0.05, n * 0.01)
end
function P.Mk(s, ci)
	local c = city(ci)
	if not c then
		return 1
	end
	local f = s.flip or {}
	local d = (f.mk and f.mk[tostring(ci)]) or drift0(ci)
	local sh = math.min(0, (f.sh and f.sh[tostring(ci)]) or 0)
	return math.clamp(d * (1 + sh) * (1 + P.Ssn(c)) * P.WarF(s, c, ci) * P.Pres(s, ci) * evF("PropF", 1, 1.18), 0.3, 1.7)
end
function P.Why(s, ci)
	local c, f, out = city(ci), s.flip or {}, {}
	local d = ((f.mk and f.mk[tostring(ci)]) or drift0(ci)) - 1
	local sh = math.min(0, (f.sh and f.sh[tostring(ci)]) or 0)
	local ss, w, p = P.Ssn(c), P.WarF(s, c, ci) - 1, P.Pres(s, ci) - 1
	if math.abs(d) >= 0.01 then
		table.insert(out, { d > 0 and "📈 Local demand" or "📉 Local demand", d })
	end
	if math.abs(ss) >= 0.005 then
		table.insert(out, { "🗓 Season", ss })
	end
	if sh <= -0.01 then
		table.insert(out, { "🏚️ Disaster aftermath", sh })
	end
	if w <= -0.01 then
		table.insert(out, { "⚔ War", w })
	end
	if p > 0 then
		table.insert(out, { "🏢 Your businesses", p })
	end
	local e = evF("PropF", 1, 1.18) - 1
	if e > 0 then
		table.insert(out, { "🏗️ Construction Boom", e })
	end
	return out
end
function P.Base(k, c)
	return FL.T[k].b * PRICE[sz(c)] ^ 1.3
end
function P.CondF(cn, c)
	return cn <= 1 and 0.45 + 0.7 * cn or 1.15 + (cn - 1) * (0.4 + 0.25 * sz(c))
end
function P.Val(s, h)
	local c = city(h.city)
	return P.Base(h.k, c) * P.CondF(h.c, c) * P.Mk(s, h.city)
end
function P.Cond(cn)
	return cn < 0.45 and "Distressed" or cn < 0.7 and "Fair" or cn < 0.9 and "Good" or cn < 1.05 and "Renovated" or "Luxury"
end
function P.Heat(m)
	return m >= 1.12 and "Hot" or m >= 1.03 and "Warm" or m > 0.95 and "Steady" or m > 0.82 and "Cool" or "Cold"
end
function P.Ask(s, x, ci)
	local c = city(ci)
	return round(P.Base(x.k, c) * P.CondF(x.c, c) * P.Mk(s, ci) * x.p * (1 + FL.close))
end
function P.RvCost(h, R, c)
	return round(P.Base(h.k, c) * R.cost * evF("RenoF", 0.85, 1))
end
function P.RvTo(h, R)
	if h.c >= R.cap or h.c < (R.min or 0) then
		return h.c
	end
	return h.c + (R.cap - h.c) * R.f
end
local function newListing(s, f, ci)
	local c = city(ci)
	local ks, tw = {}, 0
	for _, k in ipairs(FL.TK) do
		if FL.T[k].s <= sz(c) then
			table.insert(ks, k)
			tw += FL.T[k].w
		end
	end
	local r0, k = math.random() * tw, ks[1]
	for _, x in ipairs(ks) do
		r0 -= FL.T[x].w
		if r0 <= 0 then
			k = x
			break
		end
	end
	local T, m, r = FL.T[k], P.Mk(s, ci), math.random()
	local pD = math.clamp(0.3 + (1 - m) * 0.8, 0.15, 0.7)
	local cl = r < pD and 1 or (r < pD + (1 - pD) * 0.6 and 2 or 3)
	local cn = ({ 0.2, 0.5, 0.75 })[cl] + math.random() * ({ 0.25, 0.2, 0.15 })[cl]
	local p = ({ 0.94, 0.95, 0.97 })[cl] + math.random() * ({ 0.08, 0.1, 0.1 })[cl]
	f.seq += 1
	return { id = f.seq, k = k, c = round(cn * 1000) / 1000, sz = round(T.sz[1] + math.random() * (T.sz[2] - T.sz[1])), p = round(p * 1000) / 1000 }
end
-- listings for a city (server: refreshes them; the client reads s.flip.list)
function P.Listings(s, ci, day)
	local f, c = P.F(s), city(ci)
	local key = tostring(ci)
	local e = f.list[key]
	if type(e) ~= "table" or type(e.l) ~= "table" then
		e = { d = day, l = {} }
		f.list[key] = e
	end
	local n = 3 + (sz(c) >= 3 and 1 or 0) + (sz(c) >= 5 and 1 or 0)
	for _ = 1, math.min(10, day - (e.d or day)) do
		for i = #e.l, 1, -1 do
			if math.random() <= 0.3 then
				table.remove(e.l, i)
			end
		end
		while #e.l < n do
			table.insert(e.l, newListing(s, f, ci))
		end
	end
	while #e.l < n do
		table.insert(e.l, newListing(s, f, ci))
	end
	e.d = day
	return e.l
end
function P.FlipDay(s, log)
	local f = P.F(s)
	for ci in ipairs(Data.Cities) do
		local key = tostring(ci)
		if f.mk[key] or f.list[key] then
			local d = f.mk[key] or drift0(ci)
			local g = (math.random() + math.random() + math.random() - 1.5) * 0.04
			f.mk[key] = math.clamp(d + (1 - d) * 0.08 + g, 0.8, 1.22)
		end
	end
	for id, v in pairs(f.sh) do
		v *= 0.88
		f.sh[id] = v > -0.005 and nil or v
	end
	local act = (s.dsx and s.dsx.act) or {}
	for id in pairs(f.dz) do
		if not act[id] then
			f.dz[id] = nil
		end
	end
	for id, a in pairs(act) do
		local c = city(id)
		if c and f.dz[id] ~= (a.day or a.d) then
			f.dz[id] = a.day or a.d
			local sev = math.max(0.1, 1 - (a.m or 0.6))
			f.sh[id] = math.min(f.sh[id] or 0, -(0.1 + sev * 0.4))
			for oi, o in ipairs(Data.Cities) do
				if o.country == c.country and tostring(oi) ~= id then
					f.sh[tostring(oi)] = math.min(f.sh[tostring(oi)] or 0, -(0.03 + sev * 0.1))
				end
			end
			for _, h in ipairs(f.own) do
				if tostring(h.city) == id then
					table.insert(log, ("🏚️ House prices in %s drop %d%% after the disaster"):format(c.name, round((0.1 + sev * 0.4) * 100)))
					break
				end
			end
		end
	end
	-- web flipDay war damage (2510-2515): war level, lasting city damage (dmgLvl >= 0.05: +3%) and new AI missile hits since f.ah (+35%)
	local ah, hits = tonumber(f.ah) or 0, {}
	for _, x in ipairs(type(s.aim) == "table" and type(s.aim.h) == "table" and s.aim.h or {}) do
		if type(x) == "table" and (tonumber(x.t) or 0) > (tonumber(f.ah) or 0) then
			hits[tonumber(x.city) or 0] = true
			ah = math.max(ah, tonumber(x.t) or 0)
		end
	end
	local okC, Civil = pcall(require, Shared:WaitForChild("Civil"))
	for _, h in ipairs(f.own) do
		local c = city(h.city)
		local wl = War.Lvl(s, c.country)
		local p = wl >= 4 and 0.05 or wl >= 3 and 0.02 or 0
		if okC and Civil.DmgLvl(s, h.city) >= 0.05 then
			p += 0.03
		end
		if hits[tonumber(h.city) or 0] then
			p += 0.35
		end
		if p > 0 and math.random() < p then
			local loss = 0.1 + math.random() * 0.25
			h.c = math.max(0.05, h.c - loss)
			if h.rv then
				h.rv.c1 = math.max(0.05, h.rv.c1 - loss)
			end
			table.insert(log, ("💥 Your %s in %s was damaged in the fighting (condition −%d)"):format(string.lower(FL.T[h.k].n), c.name, round(loss * 100)))
		end
	end
	f.ah = ah
	for id in pairs(f.list) do
		f.pv[id] = P.Mk(s, tonumber(id))
	end
end
function P.FlipTick(s, log, now)
	local f = s.flip
	if not f or not f.own then
		return
	end
	for _, h in ipairs(f.own) do
		if h.rv and now >= h.rv.e then
			local R, c, x = FL.R[h.rv.t], city(h.city), round(h.rv.x or 0)
			h.c = h.rv.c1
			h.rv = nil
			if x > 0 then
				local pay = math.clamp(math.floor(s.cash), 0, x)
				s.cash -= pay
				h.owe += x - pay
				h.paid += x
			end
			table.insert(log, ("%s %s renovation done: %s in %s%s"):format(R.i, R.n, string.lower(FL.T[h.k].n), c.name, x > 0 and (" (cost overrun $%d)"):format(x) or ""))
		end
	end
end

-- rentals ------------------------------------------------------------------------
function P.Cost(X, c)
	return round(X.cost * PRICE[sz(c)] ^ 1.3)
end
function P.MktRent(pr)
	local X, c = P.PK[pr.k], city(pr.city)
	return round(X.rent * PRICE[sz(c)] * DEMAND[sz(c)] * (pr.furn and 1.25 or 1))
end
function P.AskRent(pr)
	return round(P.MktRent(pr) * pr.pct / 100)
end
function P.FillP(pct)
	return pct <= 60 and 0.9 or pct <= 75 and 0.45 or pct <= 100 and 0.15 or 0.04
end
function P.LeaveP(pct)
	return pct <= 75 and 0.005 or pct <= 100 and 0.015 or 0.06
end
function P.SellVal(s, pr)
	local X, c = P.PK[pr.k], city(pr.city)
	return round(P.Cost(X, c) * math.min(0.95, 0.8 * P.Mk(s, pr.city))) + (pr.furn and round(X.furn * PRICE[sz(c)] * 0.5) or 0)
end
-- per real hour. web propIncome0 (2256): no rent in an uninhabitable city, rent × rentLaw × dmgMult
function P.Income(s)
	local t = 0
	local Civil = require(Shared:WaitForChild("Civil"))
	for _, pr in ipairs(s.props or {}) do
		if pr.occ and not Civil.Unh(s, pr.city) then
			t += P.AskRent(pr) * Gov.RentLaw(s, city(pr.city)) * Civil.DmgMult(s, pr.city)
		end
	end
	for _, h in ipairs((s.flip and s.flip.own) or {}) do
		t -= P.Val(s, h) * FL.upk
	end
	return t
end
function P.Worth(s)
	local t = 0
	for _, pr in ipairs(s.props or {}) do
		t += P.SellVal(s, pr)
	end
	for _, h in ipairs((s.flip and s.flip.own) or {}) do
		t += math.max(0, P.Val(s, h) * (1 - FL.fee) - (h.owe or 0))
	end
	return t
end
function P.Tick(s, log, ctx)
	s.props = s.props or {}
	local f = P.F(s)
	P.FlipTick(s, log, ctx.now)
	f.t = f.t or ctx.now
	local n = math.min(24, math.floor((ctx.now - f.t) / DAY))
	if n > 0 then
		f.t = (ctx.now - f.t > 25 * DAY) and ctx.now or f.t + n * DAY
		for i = 1, n do
			local quiet = i < n
			for _, pr in ipairs(s.props) do
				local X, c = P.PK[pr.k], city(pr.city)
				if not pr.occ then
					if math.random() < P.FillP(pr.pct) then
						pr.occ = true
						if not quiet then
							table.insert(log, ("New tenant: %s in %s"):format(X.n, c.name))
						end
					end
				elseif math.random() < P.LeaveP(pr.pct) then
					pr.occ = false
					if not quiet then
						table.insert(log, ("Tenant moved out of your %s in %s"):format(string.lower(X.n), c.name))
					end
				end
			end
			P.FlipDay(s, quiet and {} or log)
		end
	end
	-- keep listings fresh for the city the player is in
	local ci = s.loc and s.loc.city
	if ci and city(ci) then
		P.Listings(s, ci, math.floor(ctx.now / DAY))
	end
end
function P.Act(s, ctx, a, x, y)
	local ci = s.loc and s.loc.city
	local c = ci and city(ci)
	if not c then
		return false, "Travel to a city first"
	end
	s.props = s.props or {}
	local f = P.F(s)
	local function find(list, id)
		for i, v in ipairs(list) do
			if v.id == tonumber(id) then
				return v, i
			end
		end
	end
	if a == "buy" then
		local X = P.PK[x]
		if not X then
			return false, "Unknown property"
		end
		local k = P.Cost(X, c)
		if s.cash < k then
			return false, "Not enough cash"
		end
		s.cash -= k
		f.seq += 1
		table.insert(s.props, { id = f.seq, city = ci, k = X.k, pct = 75, occ = false, furn = false })
		return true, ("Bought a %s in %s. Listed at 75%% of market."):format(string.lower(X.n), c.name)
	elseif a == "pct" or a == "furn" or a == "sell" then
		local pr, i = find(s.props, x)
		if not pr then
			return false, "Property not found"
		end
		if a == "pct" then
			local okp = false
			for _, v in ipairs(P.PCTS) do
				okp = okp or v == tonumber(y)
			end
			if not okp then
				return false, "Bad rent"
			end
			pr.pct = tonumber(y)
			if pr.occ and pr.pct > 100 and math.random() < 0.5 then
				pr.occ = false
				return true, "The tenant refused the rent rise and left"
			end
			return true, ("Rent set to %d%% of market"):format(pr.pct)
		elseif a == "furn" then
			local X, pc = P.PK[pr.k], city(pr.city)
			local k = X.furn * PRICE[sz(pc)]
			if pr.furn or X.furn <= 0 then
				return false, "Already furnished"
			end
			if s.cash < k then
				return false, "Not enough cash"
			end
			s.cash -= k
			pr.furn = true
			return true, "Furnished: market rent +25%"
		else
			local v = P.SellVal(s, pr)
			s.cash += v
			table.remove(s.props, i)
			return true, ("Property sold for $%d"):format(v)
		end
	elseif a == "fbuy" then
		local l = P.Listings(s, ci, math.floor(ctx.now / DAY))
		local li, idx = find(l, x)
		if not li then
			return false, "That listing is gone"
		end
		local here = 0
		for _, h in ipairs(f.own) do
			here += h.city == ci and 1 or 0
		end
		if here >= FL.perCity or #f.own >= FL.max then
			return false, "No room for another property"
		end
		local ask = P.Ask(s, li, ci)
		if s.cash < ask then
			return false, ("Need $%d"):format(ask)
		end
		s.cash -= ask
		table.insert(f.own, { id = li.id, city = ci, k = li.k, c = li.c, sz = li.sz, paid = ask, at = ctx.now, owe = 0 })
		table.remove(l, idx)
		return true, ("Bought a %s in %s"):format(string.lower(FL.T[li.k].n), c.name)
	elseif a == "frv" then
		local h = find(f.own, x)
		local R = FL.R[tonumber(y)]
		if not h or not R or h.rv then
			return false, "Can't renovate now"
		end
		local hc = city(h.city)
		local k, to = P.RvCost(h, R, hc), P.RvTo(h, R)
		if to - h.c < 0.01 then
			return false, h.c < (R.min or 0) and "Needs Good condition first" or "No gain from this renovation"
		end
		if s.cash < k then
			return false, ("Need $%d"):format(k)
		end
		s.cash -= k
		h.paid += k
		local ov = math.random() < FL.over.p
		local xx = ov and round(k * (FL.over.lo + math.random() * (FL.over.hi - FL.over.lo))) or 0
		h.rv = { t = tonumber(y), e = ctx.now + (R.d + (ov and 1 or 0)) * DAY, c1 = round(to * 1000) / 1000, x = xx }
		return true, ("%s %s renovation started: ready in %dh%s"):format(R.i, R.n, R.d + (ov and 1 or 0), ov and " (the builders found problems)" or "")
	elseif a == "fsell" then
		local h, i = find(f.own, x)
		if not h then
			return false, "Property not found"
		end
		local sold = round(P.Val(s, h) * (1 - FL.fee) - (h.owe or 0))
		local pr = sold - h.paid
		s.cash += sold
		-- web 2706: a flip profit scores for the Construction Boom when the house was bought after the event started (wevFlipOK 13773)
		if pr > 0 then
			local okB, B = pcall(require, Shared:WaitForChild("Bazaar"))
			local c = okB and B.EvCur and B.EvCur()
			if c and c.e.k == "build" and (tonumber(h.at) or 0) >= c.t0 then
				B.Score(s, "build", pr)
			end
		end
		table.remove(f.own, i)
		f.n += 1
		f.pr += pr
		table.insert(f.hist, 1, { k = h.k, city = h.city, paid = round(h.paid), sold = sold, pr = round(pr), days = math.max(0, math.floor((ctx.now - (h.at or ctx.now)) / DAY)) })
		while #f.hist > 8 do
			table.remove(f.hist)
		end
		return true, ("Sold for $%d: %s $%d"):format(sold, pr >= 0 and "profit" or "loss", math.abs(pr))
	end
	return false, "Unknown action"
end

local tab = "rent"
function P.UI(body, kit)
	local s, T = kit.state, kit.T
	local ci = s.loc and s.loc.city
	local c = ci and city(ci)
	local tr = kit.buttons(body, 1)
	kit.pill(tr, "Rentals", tab == "rent" and "solid" or "ghost", function()
		tab = "rent"
		kit.repaint()
	end)
	kit.pill(tr, "Flipping", tab == "flip" and "solid" or "ghost", function()
		tab = "flip"
		kit.repaint()
	end)
	if not c then
		kit.text(body, "Travel to a city to buy property there.", 13, T.muted, kit.SANS, 2)
		return
	end
	local o = 2
	local function nx()
		o += 1
		return o
	end
	local function pc(v)
		return ("%s%d%%"):format(v > 0 and "+" or "", round(v * 100))
	end
	if tab == "rent" then
		kit.text(body, ("Rental property in %s. Price at 60%% of market and they fill within the hour; 75%% fills in a couple of hours; full market rent can take days; above market rarely fills."):format(c.name), 12, T.muted, kit.SANS, nx())
		local tot = 0
		for _, pr in ipairs(s.props or {}) do
			if pr.occ then
				tot += P.AskRent(pr)
			end
			if pr.city == ci then
				local X = P.PK[pr.k]
				local r = kit.row(body, nx())
				kit.text(r, ("%s%s  ·  <font color=\"#%s\">%s</font>"):format(X.n, pr.furn and " · furnished" or "", pr.occ and "4ade80" or "f87171", pr.occ and "Rented" or "Vacant"), 14, T.ink, kit.BOLD, 1)
				kit.text(r, ("Asking %s/hr (%d%% of %s market)%s"):format(kit.money(P.AskRent(pr)), pr.pct, kit.money(P.MktRent(pr)), pr.occ and "" or (" · %d%% chance of a tenant each hour"):format(round(P.FillP(pr.pct) * 100))), 12, T.muted, kit.SANS, 2)
				local br = kit.buttons(r, 3)
				for _, v in ipairs(P.PCTS) do
					kit.pill(br, v .. "%", v == pr.pct and "chipOn" or "chip", function()
						kit.act("more", "prop", "pct", pr.id, v)
					end)
				end
				local br2 = kit.buttons(r, 4)
				if not pr.furn and X.furn > 0 then
					kit.pill(br2, "Furnish " .. kit.money(X.furn * PRICE[sz(c)]), "ghost", function()
						kit.act("more", "prop", "furn", pr.id)
					end)
				end
				kit.pill(br2, "Sell " .. kit.money(P.SellVal(s, pr)), "ghost", function()
					kit.act("more", "prop", "sell", pr.id)
				end)
			end
		end
		kit.section(body, ("For sale in %s · all your rent %s/hr"):format(c.name, kit.money(tot)), nx())
		for _, X in ipairs(P.LIST) do
			local base = round(X.rent * PRICE[sz(c)] * DEMAND[sz(c)])
			local r = kit.row(body, nx())
			kit.text(r, X.n, 14, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s Market rent %s/hr%s."):format(X.d, kit.money(base), X.furn > 0 and (", %s furnished"):format(kit.money(base * 1.25)) or ""), 12, T.muted, kit.SANS, 2)
			kit.pill(kit.buttons(r, 3), "Buy " .. kit.money(P.Cost(X, c)), "solid", function()
				kit.act("more", "prop", "buy", X.k)
			end)
		end
		return
	end
	local f = s.flip or {}
	local m = P.Mk(s, ci)
	local pv = (f.pv and f.pv[tostring(ci)]) or m
	kit.text(body, ("%s property market  <b>%d</b>  ·  %s  ·  %s%.1f today"):format(c.name, round(m * 100), P.Heat(m), m - pv >= 0 and "▲" or "▼", math.abs((m - pv) * 100)), 14, T.ink, kit.BOLD, nx())
	local why = {}
	for _, w in ipairs(P.Why(s, ci)) do
		table.insert(why, w[1] .. " " .. pc(w[2]))
	end
	kit.text(body, #why > 0 and table.concat(why, "  ·  ") or "No big factors right now", 12, T.muted, kit.SANS, nx())
	local mine = {}
	for _, h in ipairs(f.own or {}) do
		if h.city == ci then
			table.insert(mine, h)
		end
	end
	kit.section(body, ("Your properties here · %d/%d"):format(#mine, FL.perCity), nx())
	if #mine == 0 then
		kit.text(body, "Buy low (distressed homes, cold markets, disaster or war discounts), renovate, and sell when the market is hot. 5% agent fee on sale, 2% closing costs on purchase, property tax 0.15% of value per hour.", 12, T.muted, kit.SANS, nx())
	end
	local now = os.time()
	for _, h in ipairs(mine) do
		local TT = FL.T[h.k]
		local v = P.Val(s, h)
		local net = round(v * (1 - FL.fee) - (h.owe or 0))
		local pl = net - h.paid
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s · %s%s"):format(TT.i, TT.n, P.Cond(h.c), h.rv and (" · %s %.1fh left"):format(FL.R[h.rv.t].i, math.max(0, (h.rv.e - now) / DAY)) or ""), 14, T.ink, kit.BOLD, 1)
		kit.text(r, ("%d m² · sells for %s · paid %s · %s%s%s"):format(h.sz, kit.money(net), kit.money(h.paid), pl >= 0 and "+" or "−", kit.money(math.abs(pl)), (h.owe or 0) > 0 and (" · owes " .. kit.money(h.owe)) or ""), 12, pl >= 0 and T.good or T.bad, kit.SANS, 2)
		local br = kit.buttons(r, 3)
		kit.pill(br, "Sell " .. kit.money(net), "solid", function()
			kit.act("more", "prop", "fsell", h.id)
		end)
		if not h.rv then
			for i, R in ipairs(FL.R) do
				local to = P.RvTo(h, R)
				if to - h.c >= 0.01 then
					kit.pill(br, ("%s %s %s · %dh"):format(R.i, R.n, kit.money(P.RvCost(h, R, c)), R.d), "ghost", function()
						kit.act("more", "prop", "frv", h.id, i)
					end)
				end
			end
		end
	end
	kit.section(body, "For sale in " .. c.name, nx())
	local e = f.list and f.list[tostring(ci)]
	for _, x in ipairs((e and e.l) or {}) do
		local TT = FL.T[x.k]
		local full = P.Base(x.k, c) * P.CondF(math.max(x.c, P.RvTo(x, FL.R[2])), c) * m
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s · %s"):format(TT.i, TT.n, P.Cond(x.c)), 14, T.ink, kit.BOLD, 1)
		kit.text(r, ("%d m² · %safter a full renovation (%s) worth ≈%s net"):format(x.sz, x.p < 0.97 and "motivated seller · " or "", kit.money(P.RvCost(x, FL.R[2], c)), kit.money(full * (1 - FL.fee))), 12, T.muted, kit.SANS, 2)
		kit.pill(kit.buttons(r, 3), "Buy " .. kit.money(P.Ask(s, x, ci)), "solid", function()
			kit.act("more", "prop", "fbuy", x.id)
		end)
	end
	kit.text(body, "Listings change every game day.", 11, T.muted, kit.SANS, nx())
	if #(f.hist or {}) > 0 then
		kit.section(body, ("Recent flips · %d done · %s%s total"):format(f.n or 0, (f.pr or 0) >= 0 and "+" or "−", kit.money(math.abs(f.pr or 0))), nx())
		for i = 1, math.min(5, #f.hist) do
			local x = f.hist[i]
			local TT = FL.T[x.k] or { i = "🏠", n = "Property" }
			kit.text(body, ("%s %s · %s · held %dh · paid %s → sold %s · %s%s"):format(TT.i, TT.n, (city(x.city) or {}).name or "", x.days, kit.money(x.paid), kit.money(x.sold), x.pr >= 0 and "+" or "−", kit.money(math.abs(x.pr))), 12, x.pr >= 0 and T.good or T.bad, kit.SANS, nx())
		end
	end
end
return P

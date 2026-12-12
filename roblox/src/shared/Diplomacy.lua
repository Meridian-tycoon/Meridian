-- World diplomacy (web DIPCFG, dip, dipGrow, dipPower, ALLYCFG, sidePower, allyDay, warJoin, PEACE, peaceOffer, peaceAiDay, peaceEnd,
-- EMBCFG, embOn, embMult). Runs once per game day (one real hour), after War.Hour.
-- s.dip = {day, gdp, ph, phc, gr, pcd (truce until day by pair), news}; wars in s.wars get w.al = {country = "a"|"b"};
-- embargoes live in s.gov[country].emb = {[target] = time}; your country's embargoes are set by you as Leader.
-- Not ported: AI conquest of whole countries and liberation (s.dip.ruler), living-war troop battles for cities, the shared online
-- world wars, cabinet votes (embargoes pass at once here), troop march animations.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local D = {}
D.C = { gdpK = 10, g0 = 0.0004, apprG = 0.0003, taxG = 0.0001, warG = -0.0006, revert = 0.0002, boom = 0.0015, rec = -0.0015, phP = 0.024, phMin = 8, phVar = 12, phCd = 15, nearKm = 5000, keep = 8 }
D.ALLY = { p = 0.04, max = 3, share = 0.6, armyMax = 0.6, cost = 0.5, loss = 0.006 }
D.PEACE = { lo = 0.4, hi = 0.6, ai = 0.03, truce = 10 }
D.EMB = { own = 0.02, hit = 0.04, ownMax = 0.1, hitMax = 0.2 }
D.GDPMAX = 2e9
local CC, COUNTRIES = {}, {}
for _, c in ipairs(Data.Cities) do
	if not CC[c.country] then
		CC[c.country] = { size = 0, lat = 0, lon = 0, n = 0 }
		table.insert(COUNTRIES, c.country)
	end
	local x = CC[c.country]
	x.size += c.size or 1
	x.lat += c.lat
	x.lon += c.lon
	x.n += 1
end
table.sort(COUNTRIES)
D.COUNTRIES = COUNTRIES
local function hashS(str)
	local a = 7
	for _, cp in utf8.codes(str) do
		a = (a * 31 + cp) % 4294967296
	end
	return a
end
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
function D.Base(n)
	return D.C.gdpK * math.max(1, CC[n] and CC[n].size or 1)
end
function D.Dist(a, b)
	local A, B = CC[a], CC[b]
	local y1, x1, y2, x2 = A.lat / A.n, A.lon / A.n, B.lat / B.n, B.lon / B.n
	local r = math.pi / 180
	local h = math.sin((y2 - y1) * r / 2) ^ 2 + math.cos(y1 * r) * math.cos(y2 * r) * math.sin((x2 - x1) * r / 2) ^ 2
	return 12742 * math.asin(math.min(1, math.sqrt(h)))
end
function D.S(s)
	s.dip = s.dip or {}
	local d = s.dip
	d.day = d.day or 0
	for _, k in ipairs({ "gdp", "ph", "phc", "gr", "pcd" }) do
		d[k] = d[k] or {}
	end
	d.news = d.news or {}
	for _, n in ipairs(COUNTRIES) do
		if not d.gdp[n] or d.gdp[n] <= 0 then
			d.gdp[n] = D.Base(n) * (0.85 + hashS(n .. "g") % 30 / 100)
		end
	end
	return d
end
local function gov(s, n)
	return require(Shared:WaitForChild("Gov")).G(s, n)
end
local function warLvl(s, n)
	return require(Shared:WaitForChild("War")).Lvl(s, n)
end
local function key(a, b)
	return a < b and a .. "|" .. b or b .. "|" .. a
end
local function pc(s)
	local p = s.pol
	return p and (p.r or -1) >= 0 and p.c or nil
end
local function lead(s)
	return s.pol and s.pol.r == 3
end
local function say(s, t, log, imp)
	local d = D.S(s)
	table.insert(d.news, 1, ("Day %d: %s"):format(d.day, t))
	while #d.news > D.C.keep do
		table.remove(d.news)
	end
	if imp then
		table.insert(log, "World: " .. t)
	end
end
function D.Power(s, n)
	local d = D.S(s)
	return d.gdp[n] * (0.75 + gov(s, n).appr / 200)
end
local function warOf(s, a, b)
	for _, w in ipairs(s.wars or {}) do
		if (w.a == a and w.b == b) or (w.a == b and w.b == a) then
			return w
		end
	end
	return nil
end
function D.SidePower(s, w, side)
	local Army = require(Shared:WaitForChild("Army"))
	local me = pc(s)
	local o = side == "a" and w.b or w.a
	local v = D.Power(s, w[side])
	for n, sd in pairs(w.al or {}) do
		if sd == side then
			v += D.ALLY.share * D.Power(s, n)
		end
	end
	if me and w.al and w.al[me] == side and s.pol.mil then
		v *= 1 + math.min(D.ALLY.armyMax, Army.Str(s, Army.Terrain(o)) / math.max(1, Army.Enemy(o)) * 0.5)
	end
	return v
end
local function grow(s, n, d)
	local C = D.C
	local g = gov(s, n)
	local base = D.Base(n)
	local ph = d.ph[n]
	local r = C.g0 + (g.appr - 50) / 50 * C.apprG + (2 - (g.laws.tax or 2)) * C.taxG + C.warG * warLvl(s, n) - math.log(d.gdp[n] / base) * C.revert
	if ph then
		r += ph.g
		g.appr = math.max(5, math.min(95, g.appr + (ph.g < 0 and -0.15 or 0.1)))
		ph.left -= 1
		if ph.left <= 0 then
			d.ph[n] = nil
			d.phc[n] = d.day + C.phCd
		end
	elseif d.day >= (d.phc[n] or 0) and math.random() < C.phP * (g.appr > 60 and 1.3 or g.appr < 35 and 0.8 or 1) then
		local rec = math.random() < ((warLvl(s, n) >= 3 or g.appr < 35) and 0.7 or g.appr > 60 and 0.3 or 0.5)
		d.ph[n] = { g = rec and C.rec or C.boom, left = C.phMin + math.random(0, C.phVar - 1) }
		say(s, rec and (n .. " slides into recession") or (n .. " economy booms"), {}, false)
	end
	d.gr[n] = r
	d.gdp[n] = math.min(D.GDPMAX, math.max(base * 0.4, math.min(base * 6, d.gdp[n] * (1 + r))))
end
local function peaceEnd(s, w)
	local d = D.S(s)
	w.l = 0
	d.pcd[key(w.a, w.b)] = d.day + D.PEACE.truce
end
-- one game day (every real hour)
function D.Day(s, log)
	local d = D.S(s)
	d.day += 1
	for _, n in ipairs(COUNTRIES) do
		grow(s, n, d)
	end
	local ws = s.wars or {}
	local me = pc(s)
	-- truce: a pair that just made peace can't restart for 10 days
	for i = #ws, 1, -1 do
		local w = ws[i]
		if w.l == 1 and not w.al and (d.pcd[key(w.a, w.b)] or 0) > d.day then
			table.remove(ws, i)
		end
	end
	-- allies join wars at border clashes or worse
	for _, w in ipairs(ws) do
		if w.al then
			for n, sd in pairs(w.al) do
				if n == w.a or n == w.b or not CC[n] or (sd ~= "a" and sd ~= "b") then
					w.al[n] = nil
				end
			end
		end
	end
	for _, w in ipairs(ws) do
		if w.l >= 3 then
			local al = w.al or {}
			if me and al[me] and w.l >= 4 and s.pol.mil then
				local Army = require(Shared:WaitForChild("Army"))
				if Army.Str(s) > 0 then
					for _, k in ipairs(Army.ORDER) do
						local x = s.pol.mil.units[k] * D.ALLY.loss
						s.pol.mil.units[k] -= math.min(s.pol.mil.units[k], math.floor(x + (math.random() < x % 1 and 1 or 0)))
					end
				end
			end
			local cnt = 0
			for _ in pairs(al) do
				cnt += 1
			end
			if cnt < D.ALLY.max and math.random() <= D.ALLY.p then
				local cand = {}
				for _, n in ipairs(COUNTRIES) do
					if n ~= w.a and n ~= w.b and n ~= me and not al[n] and not (warOf(s, n, w.a) and warOf(s, n, w.b)) and math.min(D.Dist(n, w.a), D.Dist(n, w.b)) < D.C.nearKm then
						table.insert(cand, n)
					end
				end
				if #cand > 0 then
					local n = cand[math.random(#cand)]
					local sd = warOf(s, n, w.a) and "b" or warOf(s, n, w.b) and "a" or (D.Dist(n, w.a) <= D.Dist(n, w.b) and "a" or "b")
					w.al = al
					al[n] = sd
					say(s, ("%s sends troops to back %s against %s"):format(n, w[sd], sd == "a" and w.b or w.a), log, me == w.a or me == w.b)
				end
			end
		end
	end
	-- AI peace deals
	for _, w in ipairs(ws) do
		if w.l >= 3 and w.a ~= me and w.b ~= me and math.random() <= D.PEACE.ai then
			local by = math.random() < 0.5 and w.a or w.b
			local to = by == w.a and w.b or w.a
			local ch = D.PEACE.lo + math.random() * (D.PEACE.hi - D.PEACE.lo)
			if math.random() < ch then
				peaceEnd(s, w)
				say(s, ("%s accepts %s's peace deal: the %s–%s war is over"):format(to, by, w.a, w.b), log, me and w.al and w.al[me])
			else
				say(s, ("%s rejects a peace deal from %s"):format(to, by), log, false)
			end
		end
	end
	local keep = {}
	for _, w in ipairs(ws) do
		if w.l > 0 then
			table.insert(keep, w)
		end
	end
	s.wars = keep
end
-- embargoes: businesses lose a little from their own country's embargoes and more from embargoes against it
function D.EmbOn(s, a, b)
	return a and b and a ~= b and s.gov and s.gov[a] and s.gov[a].emb and s.gov[a].emb[b] and true or false
end
function D.EmbMult(s, c)
	local n = c and c.country
	if not n or not s.gov then
		return 1
	end
	local own, hit = 0, 0
	for _ in pairs(s.gov[n] and s.gov[n].emb or {}) do
		own += 1
	end
	for a, g in pairs(s.gov) do
		if a ~= n and g.emb and g.emb[n] then
			hit += 1
		end
	end
	return (1 - math.min(D.EMB.ownMax, own * D.EMB.own)) * (1 - math.min(D.EMB.hitMax, hit * D.EMB.hit))
end
function D.Act(s, a, id, side)
	local me = pc(s)
	local War = require(Shared:WaitForChild("War"))
	local Army = require(Shared:WaitForChild("Army"))
	if a == "emb" then
		if not lead(s) then
			return false, "Only a Leader can set embargoes"
		end
		local tg = id
		if not CC[tg] or tg == me then
			return false, "Pick another country"
		end
		local g = gov(s, me)
		g.emb = g.emb or {}
		if g.emb[tg] then
			g.emb[tg] = nil
			return true, ("%s lifts its embargo on %s"):format(me, tg)
		end
		g.emb[tg] = os.time()
		return true, ("%s puts an embargo on goods from %s"):format(me, tg)
	end
	local w = War.Find(s, tonumber(id))
	if not w then
		return false, "That war is over"
	end
	if a == "join" then
		if not me or not lead(s) then
			return false, "Only a Leader can send troops"
		end
		if w.a == me or w.b == me then
			return false, "It's your own war"
		end
		if side == "leave" then
			if w.al and w.al[me] then
				w.al[me] = nil
				return true, "Troops brought home"
			end
			return false, "No troops there"
		end
		if w.l < 3 then
			return false, "Only once it reaches border clashes"
		end
		if side ~= "a" and side ~= "b" then
			return false, "Pick a side"
		end
		local c = math.floor(War.Cost(w) * D.ALLY.cost + 0.5)
		if s.cash < c then
			return false, "Need " .. money(c)
		end
		if Army.Str(s) <= 0 then
			return false, "Raise an army first (Army app)"
		end
		s.cash -= c
		w.al = w.al or {}
		w.al[me] = side
		return true, ("Your troops join %s's side against %s"):format(w[side], side == "a" and w.b or w.a)
	elseif a == "peace" then
		if not (me and lead(s) and w.l >= 2 and (w.a == me or w.b == me or (w.al and w.al[me]))) then
			return false, "Only a Leader whose country fights in this war can send a peace deal"
		end
		local d = D.S(s)
		if (w.pdc or 0) > d.day then
			return false, "They are still weighing your last offer: try again next hour"
		end
		w.pdc = d.day + 1
		local sd = w.a == me and "a" or w.b == me and "b" or w.al[me]
		local en = sd == "a" and w.b or w.a
		local ch = D.PEACE.lo + math.random() * (D.PEACE.hi - D.PEACE.lo)
		local pct = math.floor(ch * 100 + 0.5)
		if math.random() < ch then
			peaceEnd(s, w)
			local t = ("%s accepts %s's peace deal: the %s–%s war is over (%d%% chance)"):format(en, me, w.a, w.b, pct)
			say(s, t, {}, false)
			return true, "🕊 " .. t
		end
		return false, ("%s rejects %s's peace deal (%d%% chance)"):format(en, me, pct)
	end
	return false, "Unknown action"
end
return D

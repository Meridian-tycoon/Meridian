-- Conflicts between countries (web WARL, CF_EFF, warLvl, warMult, warCost, tension, warHour, warAct, WSUP/wsupSign/wsupDay).
-- s.wars = {{id, a, b, l (1..4)}}, s.wsup = {{w, s, n, o, amt, got}}. Runs every real hour from the server.
-- Anonymous funding, tension meters, feuds and backer offers: Shared/WarFund.lua.
-- Living wars (web WLCFG, wlInit, wlSide, wlTarget, wlDay, wlStrike, wlLost): War.WlDay runs from Diplomacy.Day; shown in GovApps Diplomacy.
-- Conquest and diplomacy live in Shared/Diplomacy.lua.
-- A collapse of the side you govern starts the invasion of your country (Diplomacy.Invade) instead of handing it over at once.
-- World-war alert level (web wwScore/wwHour, s.wwL) runs at the end of War.Hour; War.TensList feeds the Gov tab "Rising tensions" list (web tensHtml).
-- Shared online wars, wjoin and the World War (web wwPublish/wwMirror/wjPub/WWCFG/wwarDay) are in Shared/WWar.lua.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
-- web lawRisk() (Underground.LawRisk), loaded lazily
local function lawRisk(s)
	local ok, UG = pcall(require, Shared:WaitForChild("Underground"))
	return ok and UG.LawRisk and UG.LawRisk(s) or 1
end

local War = {}
War.L = { [0] = "Calm", "Tension", "Sanctions", "Border clashes", "War" }
War.COL = { [0] = "33aa99", "b9961c", "e07a2a", "d84a4a", "9b1111" }
War.EFF = { [0] = "", "Markets jittery: −3% profit", "Sanctions: −10% profit, land output +5%", "Clashes: −20% profit, land output +10%", "War: −40% profit, land output +20%, businesses can be damaged" }
War.MULT = { [0] = 1, 0.97, 0.9, 0.8, 0.6 }
War.SITE = { [0] = 1, 1, 1.05, 1.1, 1.2 }
War.SUP = { stake = 2, r3 = 0.03, r4 = 0.06, peace = 0.5, max = 3, risk = 0.01, fine = 0.5 }

local COUNTRIES, SCALE, CAP, CITIES = {}, {}, {}, {}
for i, c in ipairs(Data.Cities) do
	if not SCALE[c.country] then
		SCALE[c.country] = 0
		CITIES[c.country] = {}
		table.insert(COUNTRIES, c.country)
	end
	table.insert(CITIES[c.country], i)
	SCALE[c.country] += c.size or 1
	if not CAP[c.country] or (c.size or 0) > (CAP[c.country].size or 0) then
		CAP[c.country] = c
	end
end
War.CAP, War.SCALE, War.COUNTRIES = CAP, SCALE, COUNTRIES -- also read by WarFund.lua
local function km(a, b)
	local r = math.rad
	local dl, dn = r(b.lat - a.lat), r(b.lon - a.lon)
	local h = math.sin(dl / 2) ^ 2 + math.cos(r(a.lat)) * math.cos(r(b.lat)) * math.sin(dn / 2) ^ 2
	return 6371 * 2 * math.asin(math.min(1, math.sqrt(h)))
end
War.Km = km
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end

function War.Lvl(s, n)
	local m = 0
	for _, w in ipairs(s.wars or {}) do
		if w.a == n or w.b == n then
			m = math.max(m, w.l)
		end
	end
	return m
end
function War.Mult(s, c)
	return War.MULT[War.Lvl(s, c.country)] * require(Shared:WaitForChild("Army")).CityMult(s, c) * require(Shared:WaitForChild("Diplomacy")).EmbMult(s, c) * require(Shared:WaitForChild("Diplomacy")).OccMult(s, c)
		* require(Shared:WaitForChild("Diplomacy")).WmdMult(s, c) -- web lawMult × wmdMult (AI WMD slump)
end
function War.Site(s, c)
	return War.SITE[War.Lvl(s, c.country)]
end
function War.Cost(w)
	return math.floor(4000 * (SCALE[w.a] + SCALE[w.b]) * (1 + w.l) + 0.5)
end
function War.Tension(s)
	local t = 0
	for _, w in ipairs(s.wars or {}) do
		t += w.l * w.l
	end
	return math.min(100, math.floor(t / math.max(1, #COUNTRIES) * 25 + 0.5))
end
function War.Find(s, id)
	for _, w in ipairs(s.wars or {}) do
		if w.id == id then
			return w
		end
	end
end
local function supOf(s, id)
	for _, x in ipairs(s.wsup or {}) do
		if x.w == id then
			return x
		end
	end
end
War.SupOf = supOf
local function prune(s)
	local keep = {}
	for _, w in ipairs(s.wars) do
		if w.l > 0 then
			table.insert(keep, w)
		end
	end
	s.wars = keep
end

-- One real hour: new tensions, escalation, war damage to your shops, supply contract payouts.
function War.Hour(s, log)
	s.wars = s.wars or {}
	local ws = s.wars
	if #ws < 6 and math.random() < 0.05 then
		local a = COUNTRIES[math.random(#COUNTRIES)]
		local near = {}
		for _, b in ipairs(COUNTRIES) do
			if b ~= a and km(CAP[a], CAP[b]) < 5000 then
				local dup = false
				for _, w in ipairs(ws) do
					if (w.a == a and w.b == b) or (w.a == b and w.b == a) then
						dup = true
					end
				end
				if not dup then
					table.insert(near, b)
				end
			end
		end
		if #near > 0 then
			s.wid = (s.wid or 0) + 1
			local b = near[math.random(#near)]
			table.insert(ws, { id = s.wid, a = a, b = b, l = 1 })
			table.insert(log, ("Politics: tension rising between %s and %s"):format(a, b))
		end
	end
	local glob = War.Tension(s)
	local Gov = require(Shared:WaitForChild("Gov"))
	for _, w in ipairs(ws) do
		if w.gid then
			continue -- a shared war mirrored from the master world (Shared/WWar.lua) moves only there
		end
		-- web: w.pin > day (a war just started by war funding) can't de-escalate
		local up, dn, r = 0.05 + glob / 800, (w.pin or 0) > os.time() and 0 or w.l >= 4 and 0.05 or 0.07, math.random()
		if w.inv then
			-- web dipDay: an invasion front (Diplomacy.InvDay) sets its own level
			r = 0.5
			up, dn = 0, 0
		end
		if r < up and w.l < 4 then
			w.l += 1
			table.insert(log, ("Politics: %s–%s escalates to %s"):format(w.a, w.b, string.lower(War.L[w.l])))
			if w.l == 4 then
				for _, n in ipairs({ w.a, w.b }) do
					local g = Gov.G(s, n)
					g.appr = math.min(90, g.appr + 10)
				end
			end
		elseif r > 1 - dn then
			w.l -= 1
			table.insert(log, w.l > 0 and ("Politics: %s–%s de-escalates to %s"):format(w.a, w.b, string.lower(War.L[w.l])) or ("Politics: %s and %s sign a peace deal"):format(w.a, w.b))
		end
		if w.l >= 4 then
			-- 3% a city each hour: fighting knocks one of your shops there down a level (gone at 0)
			local hit = {}
			for i, x in ipairs(s.shops or {}) do
				local c = Data.Cities[x.city]
				if c and (c.country == w.a or c.country == w.b) then
					hit[x.city] = hit[x.city] or {}
					table.insert(hit[x.city], i)
				end
			end
			local gone = {}
			for ci, list in pairs(hit) do
				if math.random() < 0.03 then
					local i = list[math.random(#list)]
					local x = s.shops[i]
					x.level = (x.level or 1) - 1
					if x.level <= 0 then
						gone[i] = true
					end
					table.insert(log, ("Politics: fighting in %s damaged your %s"):format(Data.Cities[ci].name, string.lower(x.k)))
				end
			end
			if next(gone) then
				local keep = {}
				for i, x in ipairs(s.shops) do
					if not gone[i] then
						table.insert(keep, x)
					end
				end
				s.shops = keep
			end
		end
	end
	prune(s)
	require(Shared:WaitForChild("Diplomacy")).Day(s, log)
	War.SupDay(s, log)
	War.WwHour(s, log)
	pcall(function()
		require(Shared:WaitForChild("WWar")).Day(s, log, false) -- web wwarDay (World War), Shared/WWar.lua
	end)
end

-- web wwFullWars: wars at stage 4, minus ruled countries and minus your-country-vs-X wars already counted as a player war
local function wfTens(s)
	local d = type(s.wf) == "table" and s.wf or nil
	return d and type(d.tens) == "table" and d.tens or {}
end
function War.WwFull(s)
	local ruler = type(s.dip) == "table" and type(s.dip.ruler) == "table" and s.dip.ruler or {}
	local pc = War.PlayerC(s)
	local m = s.pol and s.pol.mil
	local mw = m and type(m.wars) == "table" and m.wars or {}
	local o = {}
	for _, w in ipairs(s.wars or {}) do
		if w and (w.l or 0) >= 4 and not ruler[w.a] and not ruler[w.b] and not (pc and ((w.a == pc and mw[w.b]) or (w.b == pc and mw[w.a]))) then
			table.insert(o, w)
		end
	end
	return o
end
-- web wwPlayerWars + wwarCount (player alliances are online only, so .al counts AI allies only)
function War.WwCount(s)
	local ws = War.WwFull(s)
	local m = s.pol and s.pol.mil
	local pn = 0
	for _, v in pairs(m and type(m.wars) == "table" and m.wars or {}) do
		if v then
			pn += 1
		end
	end
	local al = 0
	for _, w in ipairs(ws) do
		if type(w.al) == "table" and next(w.al) then
			al += 1
		end
	end
	-- web wwPlayerWars: player wars count as allied when you have an active player alliance (Commons s.pal)
	if type(s.pal) == "table" and next(s.pal) then
		al += pn
	end
	return { n = #ws + pn, al = al }
end
-- web wwScore: full wars + tension meters at 80 or more
function War.WwScore(s)
	local w, t = War.WwCount(s).n, 0
	for _, T in pairs(wfTens(s)) do
		if (tonumber(type(T) == "table" and T.v) or 0) >= 80 then
			t += 1
		end
	end
	return { w = w, t = t, n = w + t }
end
War.WWMSG = {
	"⚠️ World on the brink: %d full-scale wars and %d tensions near breaking point. A world war could start soon.",
	"🚨 WORLD WAR WARNING: %d full-scale wars and %d tensions at breaking point. The world is on the edge of a world war.",
}
-- web wwHour: level 1 at a score of 3+, level 2 at 5+; only a rise writes the warning (s.wwL keeps the last level)
function War.WwHour(s, log, quiet)
	local r = War.WwScore(s)
	local lv = r.n >= 5 and 2 or r.n >= 3 and 1 or 0
	local was = tonumber(s.wwL) or 0
	s.wwL = lv
	if lv <= was or quiet then
		return
	end
	table.insert(log, War.WWMSG[lv]:format(r.w, r.t))
end
-- web tensHtml filter: meters above 0 that involve n (or all when n is nil), not already at war, highest first.
-- Shown only when you own a business in some country (web: COUNTRIES.some(ownsIn) || spDev()).
function War.TensList(s, n, dev)
	local Gov = require(Shared:WaitForChild("Gov"))
	if not dev then
		local any = false
		for _, c in ipairs(COUNTRIES) do
			if Gov.OwnsIn(s, c) then
				any = true
				break
			end
		end
		if not any then
			return {}
		end
	end
	local WF = require(Shared:WaitForChild("WarFund"))
	local T, ks = wfTens(s), {}
	for k, x in pairs(T) do
		local a, b = WF.Split(k)
		if a and type(x) == "table" and (tonumber(x.v) or 0) > 0 and (not n or a == n or b == n) and not WF.AtWar(s, a, b) then
			table.insert(ks, k)
		end
	end
	table.sort(ks, function(x, y)
		local vx, vy = tonumber(T[x].v) or 0, tonumber(T[y].v) or 0
		if vx ~= vy then
			return vx > vy
		end
		return x < y
	end)
	return ks
end
function War.SupDay(s, log)
	local L = s.wsup
	if not L or #L == 0 then
		return
	end
	local keep = {}
	for _, c in ipairs(L) do
		local w = War.Find(s, c.w)
		local v, ended = 0, nil
		if not w then
			v = math.floor(c.amt * War.SUP.peace + 0.5)
			ended = ("Peace between %s and %s: reconstruction bonus %s"):format(c.n, c.o, money(v))
		else
			v = math.floor(c.amt * (w.l >= 4 and War.SUP.r4 or w.l >= 3 and War.SUP.r3 or 0) + 0.5)
			if w.l >= 4 and math.random() < War.SUP.risk * lawRisk(s) then
				local f = math.floor(c.amt * War.SUP.fine + 0.5)
				s.cash -= f
				table.insert(log, ("Politics: war profiteering probe: fined %s over your %s contract"):format(money(f), c.n))
			end
		end
		if v > 0 then
			s.cash += v
			c.got += v
		end
		if ended then
			table.insert(log, ("Politics: %s (total earned %s on %s)"):format(ended, money(c.got), money(c.amt)))
		else
			table.insert(keep, c)
		end
	end
	s.wsup = keep
end
-- ---------- Living wars (web WLCFG, wlTroops, wlPT, wlK, WLMIX, WLSTK, wlLs, wlLoss, wlStrike, wlInit, wlGov, wlSide, wlTarget, wlDay, wlLost) ----------
-- Level 3+ wars carry real troops: w.tr / w.t0 = {a, b} troops now / at the start, w.at = {country = troops} allies (your country too),
-- w.fp = front 5..95 (0 = a's capital, 100 = b's), w.pu = pushing side, w.bt = {c = city index, s, ha, hb} the battle under way (health 0..1),
-- w.cc = {["cityIndex"] = "a"|"b"} captured cities, w.ev = last captures {d, c, s}, w.ls = {a|b = {inf, veh, air, stk}} units killed.
-- All optional: old saves start them on the next day. Wars live in each player's own save (s.wars), so nothing here is shared between servers.
War.WL = { k = 5000, rec = 0.03, cap = 0.08, loss = 0.03, dmg = 0.22, fp = 7, ev = 8, pT = 100, ally = 0.35 }
War.WLMIX = { inf = 0.7, veh = 0.2, air = 0.1 }
War.WLSTK = { msl = 0.01, gas = 0.04, nuke = 0.15, icbm = 0.3 } -- share of a side's units killed by one strike on its city
War.CITIES = CITIES -- country -> city indexes
local function Dip()
	return require(Shared:WaitForChild("Diplomacy"))
end
local function round(x)
	return math.floor(x + 0.5)
end
local function clampFp(x)
	return math.max(5, math.min(95, x))
end
-- web dipPlayerC
local function playerC(s)
	local p = s.pol
	return p and (p.r or -1) >= 0 and p.c or nil
end
War.PlayerC = playerC
function War.WlTroops(s, n)
	return round(math.sqrt(math.max(1, Dip().Power(s, n))) * War.WL.k)
end
-- web wlPT: the player's own army (milStr x 100); no army, no troops
function War.WlPT(s)
	local m = s.pol and s.pol.mil
	if type(m) ~= "table" or type(m.units) ~= "table" then
		return 0
	end
	local ok, v = pcall(function()
		return require(Shared:WaitForChild("Army")).Str(s)
	end)
	v = ok and tonumber(v) or 0
	return v == v and round(v * War.WL.pT) or 0
end
function War.WlK(n)
	n = math.max(0, round(tonumber(n) or 0))
	return n >= 1e6 and ("%.1fM"):format(n / 1e6) or n >= 1e4 and (round(n / 1e3) .. "k") or n >= 1e3 and ("%.1fk"):format(n / 1e3) or tostring(n)
end
local function wlLs(w, sd)
	w.ls = type(w.ls) == "table" and w.ls or {}
	local o = type(w.ls[sd]) == "table" and w.ls[sd] or {}
	w.ls[sd] = o
	for _, k in ipairs({ "inf", "veh", "air", "stk" }) do
		if not ((tonumber(o[k]) or -1) >= 0) then
			o[k] = 0
		end
	end
	return o
end
War.WlLs = wlLs
local function wlLoss(w, sd, n)
	n = math.max(0, round(n or 0))
	if n == 0 then
		return
	end
	local o = wlLs(w, sd)
	local left = n
	for _, k in ipairs({ "veh", "air" }) do
		local v = round(n * War.WLMIX[k])
		o[k] += v
		left -= v
	end
	o.inf += math.max(0, left)
end
-- web wlStrike(k, c): a strike on a city kills a share of the troops of every living-war side that city belongs to
function War.WlStrike(s, k, ci)
	local f, c = War.WLSTK[k], Data.Cities[ci]
	if not f or not c then
		return false
	end
	local hit = false
	for _, w in ipairs(s.wars or {}) do
		if (w.l or 0) >= 3 and type(w.tr) == "table" then
			for _, sd in ipairs({ "a", "b" }) do
				if w[sd] == c.country then
					local n = round((tonumber(w.tr[sd]) or 0) * f)
					if n > 0 then
						w.tr[sd] -= n
						wlLs(w, sd).stk += n
						hit = true
					end
				end
			end
		end
	end
	return hit
end
function War.WlInit(s, w)
	if type(w.tr) == "table" and (tonumber(w.tr.a) or -1) >= 0 and (tonumber(w.tr.b) or -1) >= 0 then
		return
	end
	w.tr = { a = War.WlTroops(s, w.a), b = War.WlTroops(s, w.b) }
	w.t0 = { a = w.tr.a, b = w.tr.b }
	w.fp = 50
	w.pu = w.att == w.b and "b" or "a"
	w.cc, w.ev, w.at = {}, {}, {}
end
-- web wlGov: a side governed by the player fights as one army: the country's troops plus the player's own
local function wlGov(s, w, sd)
	local pc = playerC(s)
	return (pc and w[sd] == pc and not (w.al and w.al[pc])) and War.WlPT(s) or 0
end
War.WlGov = wlGov
-- web wlSide; online players who joined this shared war on that side (web wlRemote, Shared/WWar.lua sets War.Remote)
function War.WlSide(s, w, sd)
	local v = (type(w.tr) == "table" and w.tr[sd] or 0) + wlGov(s, w, sd) + (War.Remote and War.Remote(s, w, sd) or 0)
	for n, t in pairs(w.at or {}) do
		if w.al and w.al[n] == sd then
			v += tonumber(t) or 0
		end
	end
	return v
end
-- web bgLerp: a point on the great circle between the two capitals (d3.geoInterpolate), f kept to 0.1..0.9
local function geoLerp(a, b, f)
	local A, B = CAP[a], CAP[b]
	if not (A and B) then
		return nil
	end
	f = math.max(0.1, math.min(0.9, f))
	local r = math.rad
	local function v3(c)
		local la, lo = r(c.lat), r(c.lon)
		return math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la)
	end
	local x1, y1, z1 = v3(A)
	local x2, y2, z2 = v3(B)
	local dd = math.acos(math.max(-1, math.min(1, x1 * x2 + y1 * y2 + z1 * z2)))
	if dd < 1e-9 then
		return { lat = A.lat, lon = A.lon }
	end
	local ka, kb = math.sin((1 - f) * dd) / math.sin(dd), math.sin(f * dd) / math.sin(dd)
	local x, y, z = ka * x1 + kb * x2, ka * y1 + kb * y2, ka * z1 + kb * z2
	return { lat = math.deg(math.atan2(z, math.sqrt(x * x + y * y))), lon = math.deg(math.atan2(y, x)) }
end
War.GeoLerp = geoLerp
-- web wlTarget: the attacker first retakes its own lost cities, else the enemy city nearest the front
function War.WlTarget(w, sd)
	local o = sd == "a" and "b" or "a"
	local cc = type(w.cc) == "table" and w.cc or {}
	local f = geoLerp(w.a, w.b, (w.fp or 50) / 100)
	if not f then
		return nil
	end
	local own, def = {}, {}
	for _, i in ipairs(CITIES[w[sd]] or {}) do
		if cc[tostring(i)] == o then
			table.insert(own, i)
		end
	end
	for _, i in ipairs(CITIES[w[o]] or {}) do
		if cc[tostring(i)] ~= sd then
			table.insert(def, i)
		end
	end
	local pool = #own > 0 and own or def
	local best, bd = nil, math.huge
	for _, i in ipairs(pool) do
		local dk = km(Data.Cities[i], f)
		if dk < bd then
			best, bd = i, dk
		end
	end
	return best
end
-- web wlDay: one game day of every living war. H = {say(text, important), rel(w), conquer(w, winner, loser), invade(w, by), invading()}
-- from Diplomacy.Day.
-- Bounded: one pass over s.wars, one battle step per war; it runs once per game day (one real hour, online time only).
function War.WlDay(s, d, H, rnd)
	rnd = rnd or math.random
	local C, pc, D = War.WL, playerC(s), Dip()
	local ruler = d.ruler or {}
	for _, w in ipairs(s.wars or {}) do
		if w.gid then
			continue
		end
		if (w.l or 0) < 3 or ruler[w.a] or ruler[w.b] then
			if type(w.cc) == "table" and next(w.cc) ~= nil and (w.l or 0) < 3 then
				H.say(("%s and %s hand back captured cities"):format(w.a, w.b), H.rel(w))
			end
			w.cc, w.bt, w.tr = nil, nil, nil
			continue
		end
		War.WlInit(s, w)
		w.at = type(w.at) == "table" and w.at or {}
		for n in pairs(w.al or {}) do
			if w.at[n] == nil then
				w.at[n] = n == pc and War.WlPT(s) or round(War.WlTroops(s, n) * C.ally)
			end
		end
		for n in pairs(w.at) do
			if not (w.al and w.al[n]) then
				w.at[n] = nil
			end
		end
		if pc and w.al and w.al[pc] then
			w.at[pc] = War.WlPT(s)
		end
		if w.inv then
			continue
		end
		for _, sd in ipairs({ "a", "b" }) do
			local n = w[sd]
			if n ~= pc then
				local base = War.WlTroops(s, n)
				if w.tr[sd] < base and w.tr[sd] >= base * 0.1 then
					w.tr[sd] = math.min(base, round(w.tr[sd] + base * C.rec))
				end
			end
		end
		local inten = w.l >= 4 and 1 or 0.35
		local A, B = War.WlSide(s, w, "a"), War.WlSide(s, w, "b")
		do
			-- Roblox: the side you govern has already collapsed while another invasion of your country runs: this front holds still
			-- (no more battles, so Army.Kill can't bleed your army every day)
			local lo, hi = math.min(A, B), math.max(A, B)
			local los = w[A > B and "b" or "a"]
			if pc and los == pc and hi >= 200 and lo <= math.max(25, hi * 0.01) and H.invading and H.invading() then
				continue
			end
		end
		local qa = D.SidePower(s, w, "a") / math.max(1e-9, D.Power(s, w.a))
		local qb = D.SidePower(s, w, "b") / math.max(1e-9, D.Power(s, w.b))
		local ea = A * math.min(2, qa) * (0.6 + 0.8 * rnd())
		local eb = B * math.min(2, qb) * (0.6 + 0.8 * rnd())
		local tot = math.max(1, ea + eb)
		local la, lb = math.min(A * C.cap, eb * C.loss * inten), math.min(B * C.cap, ea * C.loss * inten)
		for _, x in ipairs({ { "a", la, A }, { "b", lb, B } }) do
			local sd, l, T = x[1], x[2], x[3]
			local f = T > 0 and 1 - l / T or 1
			local b0 = w.tr[sd]
			w.tr[sd] = round(w.tr[sd] * f)
			for n, v in pairs(w.at) do
				if w.al and w.al[n] == sd and n ~= pc then
					w.at[n] = round(v * f)
				end
			end
			if f < 1 and wlGov(s, w, sd) > 0 then
				-- the governing player's own army shares the side's losses (web milKill(mil(), 1 - f))
				pcall(function()
					require(Shared:WaitForChild("Army")).Kill(s, 1 - f)
				end)
			end
			wlLoss(w, sd, b0 - w.tr[sd])
		end
		do
			local A2, B2 = War.WlSide(s, w, "a"), War.WlSide(s, w, "b")
			local lo, hi = math.min(A2, B2), math.max(A2, B2)
			if hi >= 200 and lo <= math.max(25, hi * 0.01) then
				local ws2 = A2 > B2 and "a" or "b"
				local win, los = w[ws2], w[ws2 == "a" and "b" or "a"]
				if los ~= pc then
					H.say(("🏳 %s's army collapsed (%d troops left vs %d): %s surrenders to %s"):format(los, round(lo), round(hi), los, win), true)
					H.conquer(w, win, los)
					return
				end
				-- Roblox: the country you govern is not handed over at once: the winner invades it (Diplomacy.Invade, web dipInvade)
				-- and the war pauses here (w.inv) until the invasion is repelled, stalls or takes the country
				H.say(("🏳 %s's army collapsed (%d troops left vs %d): %s marches on %s"):format(los, round(lo), round(hi), win, los), true)
				if H.invade then
					H.invade(w, win)
				end
				continue
			end
		end
		local mv = (ea - eb) / tot * C.fp * inten * 2
		w.fp = clampFp((w.fp or 50) + mv)
		w.pu = mv >= 0 and "a" or "b"
		local sd = w.pu
		local o = sd == "a" and "b" or "a"
		if type(w.bt) ~= "table" or w.bt.s ~= sd or not Data.Cities[w.bt.c] then
			local c = War.WlTarget(w, sd)
			w.bt = c and { c = c, s = sd, ha = 1, hb = 1 } or nil
		end
		local bt = w.bt
		if bt then
			local r = (sd == "a" and ea or eb) / tot
			bt["h" .. o] = math.max(0, (bt["h" .. o] or 1) - C.dmg * r * inten * 2)
			bt["h" .. sd] = math.max(0, (bt["h" .. sd] or 1) - C.dmg * (1 - r) * inten * 1.4)
			local c = Data.Cities[bt.c]
			if bt["h" .. o] <= 0 then
				local back = c.country == w[sd]
				w.cc = type(w.cc) == "table" and w.cc or {}
				w.cc[tostring(bt.c)] = (not back) and sd or nil
				w.ev = type(w.ev) == "table" and w.ev or {}
				table.insert(w.ev, 1, { d = d.day, c = bt.c, s = sd })
				while #w.ev > C.ev do
					table.remove(w.ev)
				end
				w.bt = nil
				w.fp = clampFp(w.fp + (sd == "a" and 6 or -6))
				H.say(("%s %s %s"):format(w[sd], back and "recaptured" or "captured", c.name), true)
				if H.st then -- web stBattle: a general's line (narration only)
					H.st(w, w[sd], c, back and 2 or 1)
				end
			elseif bt["h" .. sd] <= 0 then
				w.bt = nil
				w.fp = clampFp(w.fp + (sd == "a" and -5 or 5))
				H.say(("%s holds %s against %s"):format(w[o], c.name, w[sd]), H.rel(w))
				if H.st then
					H.st(w, w[o], c, 0)
				end
			end
		end
	end
end
-- web wlLost: units killed on one side, as text ("" when none)
function War.WlLost(w, sd)
	local o = type(w.ls) == "table" and w.ls[sd]
	if type(o) ~= "table" then
		return ""
	end
	local t = (o.inf or 0) + (o.veh or 0) + (o.air or 0) + (o.stk or 0)
	if t <= 0 then
		return ""
	end
	local K = War.WlK
	return (" −%s (🪖%s 🚙%s ✈%s 💥%s)"):format(K(t), K(o.inf), K(o.veh), K(o.air), K(o.stk))
end

-- Player actions: fund peace talks, sell arms, sign a supply contract.
function War.Act(s, a, id, side, isDev)
	local w = War.Find(s, tonumber(id))
	if not w then
		return false, "That conflict is over"
	end
	local cst = War.Cost(w)
	if a == "sup" then
		if w.l < 3 or (side ~= "a" and side ~= "b") then
			return false, "Supply contracts open at border clashes"
		end
		s.wsup = s.wsup or {}
		if supOf(s, w.id) then
			return false, "You already supply this war"
		end
		if #s.wsup >= War.SUP.max then
			return false, ("At most %d supply contracts"):format(War.SUP.max)
		end
		local amt = math.floor(cst * War.SUP.stake + 0.5)
		if s.cash < amt then
			return false, "Need " .. money(amt)
		end
		s.cash -= amt
		local n, o = w[side], side == "a" and w.b or w.a
		table.insert(s.wsup, { w = w.id, s = side, n = n, o = o, amt = amt, got = 0 })
		return true, ("Supplying %s: pays out every hour while the fighting lasts"):format(n)
	end
	if s.cash < cst then
		return false, "Need " .. money(cst)
	end
	s.cash -= cst
	local msg
	if a == "peace" then
		if math.random() < 0.55 then
			w.l -= 1
			msg = w.l > 0 and ("Talks worked: %s–%s eases to %s"):format(w.a, w.b, string.lower(War.L[w.l])) or ("Talks worked: %s and %s make peace"):format(w.a, w.b)
		else
			msg = "Talks collapsed"
		end
	elseif a == "arms" then
		if not isDev and math.random() < 0.12 * lawRisk(s) then -- web warAct 4636: × lawRisk, arrest for arms trafficking (36 h)
			local f = cst * 3
			s.cash -= f
			local c = require(Shared:WaitForChild("Gov")).Cap(w.a)
			local jail = c and require(Shared:WaitForChild("Underground")).Arrest(s, "arms trafficking", 36, c, true, isDev)
			return false, ("Arms dealing exposed: fined %s%s"):format(money(f), jail and ". Arrested for arms trafficking" or "")
		end
		s.cash += cst * 1.6
		if w.l < 4 and math.random() < 0.6 then
			w.l += 1
		end
		msg = ("Arms sold: +%s profit"):format(money(cst * 0.6))
	else
		s.cash += cst
		return false, "Unknown action"
	end
	prune(s)
	return true, msg
end
return War

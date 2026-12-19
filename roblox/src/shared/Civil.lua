-- Population, pandemics, city damage, uninhabitable cities, reconstruction and the courts.
-- Web: POPCFG, popTick, popKill, popStrike, DEATHCFG, wdLog; PANDS, pandDay, pandMult; DMG, dmgStrike, dmgLvl, dmgMult; UNH_DAYS, unhBuy, ROY;
--      RCN (government contracts), RB (rebuilding bids for companies), rbTick; CRTCFG, crtClaim, crtSued, crtKey, crtEvB, crtFile, crtSettle, crtVerdict;
--      court event hooks crtSpyRing, crtPlot, crtExpose (Intel), crtLate, crtCargo (Logistics); shared fallout unhPub / unhListen and
--      shared rebuild jobs RBJ, rbjPub, rbjDel, rbjListen, rbjOther, rbjActive (Firestore unh / rbjob).
-- s.popn[country] = {p, p0, b, d, bt, dt, c, ct, day, fb, fd}; s.wd = {tot, c, log}; s.pand = {cur = {k, left}, hist, t};
-- s.dmg[ci] = {l0, t, own, k, sp, rc}; s.unh[ci] = until; s.roy[ci] = {n, amt}; s.rb[ci] = {t, cost, pay}; s.rbX[ci] = strike time bid on;
-- s.court = {claims, cases, hist, inj, keys, nid, won, lost, day}; s.civo = outbox of shared writes {k = "unh"|"rbj"|"rbjx", ci, u, till}.
-- Strikes are read from Army's s.pol.mil.strikes (each is counted once).
-- Shared fallout and rebuild jobs (web: every player's game sees another player's ICBM fallout and who is rebuilding a city):
--   Roblox keeps them in one MemoryStore sorted map ("u<ci>" = {u, by, at}, "r<ci>" = {by, name, till, at}) written and read by
--   Main.server.lua; this module only builds the writes (ShWrite), validates what is read (ShRead) and applies it (ShMerge, Rbj*).
--   No money moves through it: a write is queued by the server from its own state (own ICBM, own won/cancelled/finished job), never
--   from a client value; reads are checked (known city, finite times within the fallout/rebuild window) before they touch a save.
-- Royalty offers between players: Shared/Royo.lua. Not ported: court claims from the online player freight board (crtFrMiss, crtFrLost:
-- Roblox has no player freight board), the offline verdict summary (crtOffNote) and the cancelled trip into a city that a shared ICBM hits.
-- Court news (web stNews in crtFile/crtVerdict) goes to the story journal through Bazaar.StNews.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local C = { KEY = "civil" }
local DAY = 3600
C.POP = {
	c = { Argentina = { 45.7e6, 12.5, 7.6 }, Australia = { 26.7e6, 11.4, 6.6 }, Brazil = { 211.1e6, 12.3, 7.1 }, Canada = { 39.7e6, 9.6, 8.0 }, Chile = { 19.7e6, 10.6, 6.6 }, China = { 1409e6, 6.4, 7.9 }, Colombia = { 52.9e6, 12.8, 6.0 }, ["DR Congo"] = { 109.3e6, 40.4, 8.6 }, Egypt = { 116.5e6, 21.5, 5.6 }, France = { 66.5e6, 9.9, 9.6 }, Germany = { 84.6e6, 8.3, 12.2 }, Iceland = { 0.39e6, 11.8, 6.6 }, India = { 1450.9e6, 16.1, 6.9 }, Indonesia = { 283.5e6, 15.5, 6.9 }, Iraq = { 46.0e6, 25.8, 4.1 }, Italy = { 59.0e6, 6.4, 11.2 }, Japan = { 123.8e6, 5.9, 12.7 }, Kenya = { 56.4e6, 26.1, 5.7 }, Mexico = { 130.9e6, 14.4, 6.7 }, Mongolia = { 3.5e6, 20.9, 6.1 }, Morocco = { 38.1e6, 16.9, 5.4 }, Netherlands = { 18.2e6, 9.4, 9.8 }, ["New Zealand"] = { 5.2e6, 11.4, 6.9 }, Nigeria = { 232.7e6, 33.5, 12.4 }, Peru = { 34.2e6, 15.5, 6.3 }, Philippines = { 115.8e6, 17.9, 6.4 }, Poland = { 38.5e6, 7.6, 11.4 }, Russia = { 144e6, 8.6, 13.0 }, ["Saudi Arabia"] = { 33.9e6, 15.5, 3.5 }, Singapore = { 5.9e6, 8.0, 5.9 }, ["South Africa"] = { 64.0e6, 18.9, 9.5 }, ["South Korea"] = { 51.7e6, 4.6, 7.1 }, Spain = { 47.9e6, 6.9, 9.2 }, Sweden = { 10.6e6, 9.5, 8.9 }, Thailand = { 71.7e6, 7.5, 8.6 }, ["Türkiye"] = { 87.5e6, 12.8, 6.0 }, UAE = { 11.0e6, 9.6, 1.8 }, UK = { 69.1e6, 9.8, 9.4 }, USA = { 345.4e6, 10.8, 9.1 } },
	def = { 10e6, 15, 7.5 }, split = { 0.63, 0.29, 0.08 }, war = 2e-5, occ = 3e-6, stormSick = 0.6, stormAcc = 2, cityPop = { 4e5, 1.2e6, 3.5e6, 8e6, 18e6 },
}
C.CAUSE = { "Natural / old age", "Sickness", "Accidents", "War" }
C.WPN = { msl = { 0.05, 0.01, 1 }, clu = { 0.8, 0.03, 0.4 }, gas = { 2, 0.02, 0.3 }, nuke = { 50, 0.45, 1 }, hbomb = { 200, 0.5, 1 }, emp = { 0, 0, 0 }, icbm = { 500, 0.6, 1 } } -- area km2, mortality, structures wrecked
C.DEATH = { mult = { msl = 1.5, gas = 2, nuke = 6, icbm = 12 }, cap = { msl = 0.02, gas = 0.1, nuke = 0.6, icbm = 0.9 }, wound = { msl = 3, gas = 4, nuke = 2, icbm = 1.5 } }
C.DMG = { core = { 10, 25, 60, 120, 250 }, k = 1.5, rep = { 7, 113 }, out = 0.9, dead = 0.9, ownHit = 0.5 }
C.UNH_DAYS = 180
C.UNHB = { min = 800e9, perBn = 10e9 }
C.ROY = 0.01
C.RCN = { cost = 1e9, appr = 20, bids = { { "Budget", 0.6, 1.6 }, { "Standard", 1, 2.5 }, { "Rapid", 1.7, 4 } }, firms = { "Ironbridge Construction", "Halvorsen & Pike", "Sunrise Rebuild Co.", "Atlas Civil Works", "Meridian Builders", "Kestrel Engineering", "Northgate Infrastructure", "Orchid Pacific Works" } }
C.RB = { sp = 2, mat = 0.8, bids = { { "Lean", 1.15, 0.8 }, { "Fair", 1.35, 0.55 }, { "Steep", 1.7, 0.3 } } }
C.PANDS = { { k = "covid", n = "Covid-19", p = 0.10, d = 120, hos = 0.8, ret = 0.92, hl = 1.15 }, { k = "h1n1", n = "H1N1 flu", p = 0.04, d = 60, hos = 0.92, ret = 0.97, hl = 1.08 }, { k = "ebola", n = "Ebola outbreak", p = 0.01, d = 40, hos = 0.94, ret = 0.97, hl = 1.06 } }
C.PAND_HOS = { hotel = true, airline = true, airport = true, casino = true, taxico = true, busline = true, rest = true }
C.PAND_HL = { ambulance = true, pharmacy = true, hospital = true }
C.CRT = { exp = 3, maxClaims = 10, maxCases = 6, keep = 20, hear = { nat = 0.25, int = 0.5 }, settleAt = 0.35, fee = { nat = { 0.03, 200 }, int = { 0.03, 20000 } },
	lw = { { n = "Public defender", r = 0, min = 0, o = 0 }, { n = "Law firm", r = 0.06, min = 300, o = 0.12 }, { n = "Elite firm", r = 0.14, min = 1500, o = 0.22 } },
	opp = { co = 0.08, gov = 0.1, pl = 0.04 }, base = 0.32, evW = 0.4, inj = { co = 5, gov = 4 }, injCut = 0.5, lose = { cost = 1.5, appr = 2, rep = 5 }, sueLate = 0.3 }
local COUNTRIES, seenC = {}, {}
for _, c in ipairs(Data.Cities) do
	if not seenC[c.country] then
		seenC[c.country] = true
		table.insert(COUNTRIES, c.country)
	end
end
C.COUNTRIES = COUNTRIES
local function pandOf(k)
	for _, P in ipairs(C.PANDS) do
		if P.k == k then
			return P
		end
	end
	return nil
end
local function fmtPop(n)
	n = math.floor(n + 0.5)
	local a = math.abs(n)
	if a >= 1e9 then
		return ("%.2fB"):format(n / 1e9)
	elseif a >= 1e6 then
		return ("%.1fM"):format(n / 1e6)
	elseif a >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	end
	return tostring(n)
end
C.FmtPop = fmtPop

-- population ---------------------------------------------------------------------------------
local function dayNo(now)
	return math.floor(now / DAY)
end
function C.PopOf(s, n, now)
	s.popn = type(s.popn) == "table" and s.popn or {}
	local p = s.popn[n]
	local R = C.POP.c[n] or C.POP.def
	if type(p) ~= "table" or not ((p.p or 0) > 0) then
		p = { p = R[1], p0 = R[1], b = 0, d = 0, bt = 0, dt = 0, c = { 0, 0, 0, 0 }, ct = { 0, 0, 0, 0 }, day = dayNo(now or os.time()), fb = 0, fd = { 0, 0, 0, 0 } }
		s.popn[n] = p
	end
	return p
end
local function wdLog(s, e, now)
	local d = type(s.wd) == "table" and s.wd or { tot = 0, c = {}, log = {} }
	s.wd = d
	d.tot = (d.tot or 0) + e.n
	d.c[e.c] = (d.c[e.c] or 0) + e.n
	if e.war then
		for _, l in ipairs(d.log) do
			if l.war and l.c == e.c and l.day == dayNo(now) then
				l.n += e.n
				return
			end
		end
		table.insert(d.log, 1, { war = true, c = e.c, n = e.n, day = dayNo(now), t = now })
	else
		table.insert(d.log, 1, { k = e.k, city = e.city, c = e.c, n = e.n, t = now })
	end
	while #d.log > 40 do
		table.remove(d.log)
	end
end
local function popKill(s, n, i, x, now, quiet)
	local p = C.PopOf(s, n, now)
	x = math.min(math.max(0, x), p.p)
	if p.day ~= dayNo(now) then
		p.day, p.d, p.b, p.ct = dayNo(now), 0, 0, { 0, 0, 0, 0 }
	end
	p.fd[i] += x
	local w = math.floor(p.fd[i])
	p.fd[i] -= w
	p.p -= w
	p.d += w
	p.dt += w
	p.c[i] += w
	p.ct[i] += w
	if i == 4 and w > 0 and not quiet then
		wdLog(s, { war = true, c = n, n = w }, now)
	end
	return w
end
local function popTick(s, days, now)
	local M = s.pol and s.pol.mil
	local today = dayNo(now)
	-- countries with a weather storm over one of their cities (web popTick: storm[c.country])
	local storm = {}
	local GXm = require(Shared:WaitForChild("WorldExtras"))
	for _, c in ipairs(Data.Cities) do
		if GXm.StormAt(c, now) then
			storm[c.country] = 1
		end
	end
	for _, n in ipairs(COUNTRIES) do
		local p = C.PopOf(s, n, now)
		local R = C.POP.c[n] or C.POP.def
		if p.day ~= today then
			p.day, p.b, p.d, p.ct = today, 0, 0, { 0, 0, 0, 0 }
		end
		local yr = days / 365
		local base = p.p * R[3] / 1000 * yr
		p.fb += p.p * R[2] / 1000 * yr
		local bw = math.floor(p.fb)
		p.fb -= bw
		p.p += bw
		p.b += bw
		p.bt += bw
		popKill(s, n, 1, base * C.POP.split[1], now)
		local sw = storm[n] or 0
		popKill(s, n, 2, base * C.POP.split[2] * (1 + sw * C.POP.stormSick), now)
		popKill(s, n, 3, base * C.POP.split[3] * (1 + sw * C.POP.stormAcc), now)
		if M then
			local w, o = M.wars and M.wars[n], M.occ and M.occ[n]
			if w then
				popKill(s, n, 4, p.p * C.POP.war * days * (0.5 + ((w.enemyMax or 0) > 0 and w.enemyStr / w.enemyMax or 0)) * (1 + (w.weariness or 0) / 100), now)
			end
			if o then
				popKill(s, n, 4, p.p * C.POP.occ * days * (o.resist or 0) / 100, now)
			end
		end
	end
end
function C.PopRatio(s, n)
	local p = s.popn and s.popn[n]
	return (p and p.p > 0 and (p.p0 or 0) > 0) and p.p / p.p0 or 1
end

-- city damage --------------------------------------------------------------------------------
local function dmgHit(k, c)
	local W = C.WPN[k]
	return W and 1 - math.exp(-C.DMG.k * W[1] / C.DMG.core[c.size or 1]) or 0
end
local function repDays(l)
	return math.floor(C.DMG.rep[1] + C.DMG.rep[2] * math.min(1, l) + 0.5)
end
local function sp(e)
	return (e.sp or 1) > 1 and math.min(10, e.sp) or 1
end
function C.Unh(s, ci, now)
	local u = s.unh and s.unh[tostring(ci)]
	return u ~= nil and u > (now or os.time())
end
function C.DmgLvl(s, ci, now)
	local e = s.dmg and s.dmg[tostring(ci)]
	if type(e) ~= "table" or not ((e.l0 or 0) > 0) then
		return 0
	end
	now = now or os.time()
	local l0 = math.min(1, e.l0)
	local st = math.max(e.t or 0, (s.unh and s.unh[tostring(ci)]) or 0)
	if now <= st then
		return l0
	end
	return math.max(0, l0 * (1 - (now - st) / (repDays(l0) / sp(e) * DAY)))
end
function C.DmgLeft(s, ci, now)
	local e = s.dmg and s.dmg[tostring(ci)]
	local l = C.DmgLvl(s, ci, now)
	if not e or l <= 0 then
		return 0
	end
	local st = math.max(e.t or 0, (s.unh and s.unh[tostring(ci)]) or 0)
	return math.max(0, st + repDays(e.l0) / sp(e) * DAY - now)
end
function C.DmgWord(l)
	return l >= C.DMG.dead and "destroyed" or l >= 0.4 and "devastated" or l >= 0.1 and "heavily damaged" or l >= 0.02 and "damaged" or "lightly damaged"
end
-- web dmgMult (11452): rent/demand cut by lasting city damage; a Security head softens it (×max(.1, 1 − .3 × level))
function C.DmgMult(s, ci, now)
	local l = C.DmgLvl(s, ci, now)
	if l <= 0 then
		return 1
	end
	local St, sc = require(Shared:WaitForChild("Staff")), 1
	if St.Has(s, "sec") then
		sc = math.max(0.1, 1 - 0.3 * St.P(s, "sec"))
	end
	return math.max(0.05, 1 - C.DMG.out * l * sc * (s.dmg[tostring(ci)].own and C.DMG.ownHit or 1))
end
-- web popDem (2027): shopper demand from the country's population vs its start
function C.PopDem(s, n)
	return math.clamp(1 + 2 * (C.PopRatio(s, n) - 1), 0.8, 1.1)
end
-- demand multiplier for a city: population, damage, fallout (used by World.EvMult)
function C.CityMult(s, ci)
	if not s then
		return 1
	end
	local c = Data.Cities[tonumber(ci)]
	if not c then
		return 1
	end
	if s.unh and C.Unh(s, ci) then
		return 0
	end
	local m = 1
	if s.aim then
		m *= require(Shared:WaitForChild("Intel")).AimMult(s, tonumber(ci))
	end
	if s.scy then
		m *= require(Shared:WaitForChild("Deep")).ScyMult(s, tonumber(ci))
	end
	if s.popn then
		m *= math.clamp(1 + 2 * (C.PopRatio(s, c.country) - 1), 0.8, 1.1)
	end
	if s.dmg and s.dmg[tostring(ci)] then
		local l = C.DmgLvl(s, ci)
		if l > 0 then
			m *= require(Shared:WaitForChild("Staff")).SecK(s, math.max(0.05, 1 - C.DMG.out * l * (s.dmg[tostring(ci)].own and C.DMG.ownHit or 1)))
		end
	end
	return m
end
-- web pandShared/pandSync 12590-12598: the pandemic roll is the same for every player on a game day (seeded by the day number
-- and the pandemic's index, like the Bazaar week), so players on every server agree; returns 0 <= x < 1
function C.PandRoll(day, i)
	local x = bit32.bxor(bit32.band(day * 2654435761, 0xFFFFFFFF), bit32.band(i * 40503 + 0x9E3779B9, 0xFFFFFFFF))
	x = bit32.band(bit32.bxor(x, bit32.rshift(x, 16)) * 0x45d9f3b, 0xFFFFFFFF)
	x = bit32.band(bit32.bxor(x, bit32.rshift(x, 16)) * 0x45d9f3b, 0xFFFFFFFF)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x / 4294967296
end
-- web pandMult 12600: only RETAIL kinds (4391) get the retail factor, every other kind 1
C.PAND_RET = { cart = true, coffeecart = true, icecream = true, taco = true, pretzel = true, noodle = true, smoothie = true, kiosk = true, shop = true, gasstation = true, rest = true }
-- pandemic multiplier for a business type (used by Retail.Profit)
function C.BizMult(s, k)
	local cur = s and s.pand and s.pand.cur
	local P = cur and pandOf(cur.k)
	if not P then
		return 1
	end
	return math.clamp(C.PAND_HOS[k] and P.hos or C.PAND_HL[k] and P.hl or k == "shop" and 1 + (P.hl - 1) / 3 or C.PAND_RET[k] and P.ret or 1, 0.7, 1.2)
end
local RANK = { msl = 1, clu = 2, gas = 3, emp = 3, nuke = 4, hbomb = 5, icbm = 6 }
-- dev = the dev account (no losses on its developments, web skyHit GOV_IMMUNE)
local function strike(s, x, now, log, dev)
	local ci, k = x.city, x.k
	local c = Data.Cities[ci]
	if not (c and C.WPN[k]) then
		return
	end
	s.dmg = type(s.dmg) == "table" and s.dmg or {}
	local key = tostring(ci)
	local cur, o = C.DmgLvl(s, ci, now), s.dmg[key]
	local add = dmgHit(k, c) * C.WPN[k][3]
	local l = k == "icbm" and 1 or math.min(1, 1 - (1 - cur) * (1 - add))
	local mine = not x.foe
	local pk = (o and cur > 0 and (RANK[o.k] or 0) > (RANK[k] or 0)) and o.k or k
	if l > 0 then
		s.dmg[key] = { l0 = math.floor(l * 1e4 + 0.5) / 1e4, t = now, own = (mine and (not o or cur <= 0 or o.own)) or nil, k = pk }
	end
	-- web dmgStrike -> skyHit(c, add): unfinished developments in the city are set back
	if s.sky then
		require(Shared:WaitForChild("RealEstate")).Hit(s, ci, add, dev, log)
	end
	if s.rb and s.rb[key] then
		s.rb[key] = nil
		C.ShQueue(s, { k = "rbjx", ci = ci })
		table.insert(log, ("A new strike on %s cancelled your rebuilding job. Materials lost"):format(c.name))
	end
	if k == "icbm" then
		s.unh = type(s.unh) == "table" and s.unh or {}
		s.unh[key] = now + C.UNH_DAYS * DAY
		-- web unhStrike(c, by, pub): only your own ICBM is shared with every other player
		if mine then
			C.ShQueue(s, { k = "unh", ci = ci, u = s.unh[key], at = now })
		end
	end
	local pop = C.POP.cityPop[c.size or 1]
	local dead = popKill(s, c.country, 4, math.min(pop * (C.DEATH.cap[k] or 1), pop * dmgHit(k, c) * C.WPN[k][2] * (C.DEATH.mult[k] or 1) * (0.8 + math.random() * 0.4)), now, true)
	wdLog(s, { k = k, city = ci, c = c.country, n = dead }, now)
	if dead > 0 then
		-- web deathPop card: Killed / Wounded (DEATHCFG.wound) / Death rate, as one log line
		local inj = math.floor(dead * (C.DEATH.wound[k] or 2) + 0.5)
		local r = dead / math.max(1, pop)
		local rate = r < 1e-4 and "<0.01" or (r < 0.01 and ("%.2f"):format(r * 100) or ("%.1f"):format(r * 100))
		table.insert(log, ("☠ Strike on %s, %s: %s killed · %s wounded · death rate %s%%"):format(c.name, c.country, fmtPop(dead), fmtPop(inj), rate))
	end
	-- an enemy strike on a city where you run businesses gives grounds to sue that government
	if x.foe and x.from then
		local n = 0
		for _, sh in ipairs(s.shops or {}) do
			n += sh.city == ci and 1 or 0
		end
		if n > 0 then
			C.Claim(s, { k = "msl", who = "gov", n = x.from, amt = math.max(5e4, add * n * 2e6), ev = 0.6, txt = ("its strike on %s hit your businesses"):format(c.name) }, now)
		end
	end
end

-- courts -------------------------------------------------------------------------------------
function C.Court(s)
	local x = type(s.court) == "table" and s.court or {}
	s.court = x
	x.claims, x.cases, x.hist, x.inj, x.keys = x.claims or {}, x.cases or {}, x.hist or {}, x.inj or {}, x.keys or {}
	x.nid, x.won, x.lost = x.nid or 0, x.won or 0, x.lost or 0
	return x
end
-- web crtKey: an event gives grounds once (60 keys remembered)
local function crtKey(x, k)
	if not k then
		return true
	end
	k = tostring(k)
	for _, v in ipairs(x.keys) do
		if v == k then
			return false
		end
	end
	table.insert(x.keys, 1, k)
	while #x.keys > 60 do
		table.remove(x.keys)
	end
	return true
end
local function crtFee(amt, court)
	local f = C.CRT.fee[court] or C.CRT.fee.nat
	return math.floor(math.max(f[2], amt * f[1]) + 0.5)
end
local function lwCost(amt, i)
	local W = C.CRT.lw[i]
	return (W and W.r > 0) and math.floor(math.max(W.min, amt * W.r) + 0.5) or 0
end
C.CrtFee, C.LwCost = crtFee, lwCost
function C.Odds(c, lw)
	local W = C.CRT.lw[lw or c.lw] or C.CRT.lw[1]
	local o = C.CRT.opp[c.who] or 0
	local e = C.CRT.base + C.CRT.evW * (c.ev or 0)
	return math.clamp(c.def and 1 - (e + o - W.o) or e + W.o - o, 0.08, 0.92)
end
function C.DefSettle(c)
	return math.floor(c.amt * (0.3 + 0.5 * (1 - C.Odds(c))) + 0.5)
end
-- web crtClaim: o = {k, who = "co"|"gov"|"pl", n, amt, ev, txt, key}; nil when there is nothing to claim or the event was claimed already
function C.Claim(s, o, now)
	local x = C.Court(s)
	if not (o and type(o.amt) == "number" and o.amt > 0 and o.amt < math.huge) or not crtKey(x, o.key) then
		return nil
	end
	now = now or os.time()
	x.nid += 1
	table.insert(x.claims, 1, { id = x.nid, k = tostring(o.k or ""), who = o.who, n = tostring(o.n or "?"):sub(1, 40), amt = math.max(100, math.floor(o.amt + 0.5)), ev = math.clamp(o.ev or 0, 0, 1), txt = tostring(o.txt or ""):sub(1, 120), t = now, exp = now + C.CRT.exp * DAY })
	while #x.claims > C.CRT.maxClaims do
		table.remove(x.claims)
	end
	return x.claims[1]
end
-- web crtSued
function C.Sued(s, o, now)
	local x = C.Court(s)
	if not (o and type(o.amt) == "number" and o.amt > 0 and o.amt < math.huge) or #x.cases >= C.CRT.maxCases or not crtKey(x, o.key) then
		return nil
	end
	now = now or os.time()
	local court = o.who == "gov" and "int" or "nat"
	x.nid += 1
	local c = { id = x.nid, k = tostring(o.k or ""), who = o.who, n = tostring(o.n or "?"):sub(1, 40), amt = math.max(100, math.floor(o.amt + 0.5)), ev = math.clamp(o.ev or 0, 0, 1), txt = tostring(o.txt or ""):sub(1, 120), t = now, at = now + C.CRT.hear[court] * DAY, lw = 1, def = true, fee = 0, spent = 0, so = 0, court = court, rem = "dmg" }
	table.insert(x.cases, 1, c)
	return c
end

-- court event hooks (web crtSpyRing, crtPlot, crtExpose, crtLate, crtCargo). Each is called inside the caller's pcall.
-- web ctyScale: the sizes of a country's cities added up (still used for crtPlot). Claim and suit amounts use intCost(k, n), which on
-- Roblox is the op cost Intel actually charges (Intel.Cost: largest city size, not the web's sum), so a counterintelligence run
-- can never pay more in expected damages than it costs.
local function ctyScale(n)
	local t = 0
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			t += c.size or 1
		end
	end
	return t
end
local function intCost(k, n)
	local I = require(Shared:WaitForChild("Intel"))
	return I.Cost({}, k, n)
end
C.CtyScale, C.IntCost = ctyScale, intCost
-- web intTens: on Roblox the tension between two countries is their s.wars level
local function tens(s, a, b)
	for _, w in ipairs(s.wars or {}) do
		if (w.a == a and w.b == b) or (w.a == b and w.b == a) then
			return w.l or 0
		end
	end
	return 0
end
local function gameDay(now)
	return math.floor((now or os.time()) / DAY)
end
-- counterintelligence arrested a spy ring at home (pc): the country most at odds with pc gets the blame; returns its name
function C.SpyRing(s, pc, now)
	now = now or os.time()
	local fx = {}
	for _, n in ipairs(COUNTRIES) do
		if n ~= pc then
			table.insert(fx, n)
		end
	end
	if #fx == 0 then
		return nil
	end
	local n, b = nil, 0
	for _, c in ipairs(fx) do
		local t = tens(s, c, pc)
		if t > b then
			b, n = t, c
		end
	end
	n = n or fx[math.random(#fx)]
	C.Claim(s, { k = "spy", who = "gov", n = n, amt = intCost("ci", pc) * 1.2, ev = 0.45, txt = ("%s's spy ring was caught operating in %s"):format(n, pc), key = "sr" .. now .. "_" .. n }, now)
	return n
end
-- counterintelligence foiled n's planned strike with weapon k on your country
function C.Plot(s, n, k, now)
	local pc = s.pol and s.pol.c
	if not pc then
		return nil
	end
	local W = require(Shared:WaitForChild("Army")).W[k]
	local I = require(Shared:WaitForChild("Intel"))
	return C.Claim(s, { k = "plot", who = "gov", n = n, amt = I.C.k * 0.3 * math.max(3, ctyScale(pc)), ev = 0.5, txt = ("%s planned a %s strike on %s"):format(n, (W and W.n or "missile"):lower(), pc), key = "pl" .. n .. gameDay(now) }, now)
end
-- your operation opk in country n was exposed: n sues you at the International Court
function C.Expose(s, n, opk, now)
	now = now or os.time()
	local pc = s.pol and s.pol.c
	local I = require(Shared:WaitForChild("Intel"))
	if not pc or not I.OP[opk] then
		return nil
	end
	return C.Sued(s, { k = "spy", who = "gov", n = n, amt = intCost(opk, n) * 1.5, ev = 0.7, txt = ("your %s operation in %s was exposed"):format(I.OP[opk].s, n), key = "ex" .. n .. now }, now)
end
local function rivalName(ri)
	local R = require(Shared:WaitForChild("Retail")).RIVALS
	local r = R and R[ri]
	return r and r.n or nil
end
-- a trucking contract was delivered late: the rival who posted it may sue (30%)
function C.Late(s, j, now)
	local nm = rivalName(j.ri)
	if not nm or math.random() >= C.CRT.sueLate then
		return nil
	end
	return C.Sued(s, { k = "late", who = "co", n = nm, amt = (j.pay or 0) * 0.8, ev = 0.55, txt = ("your trucks delivered their %d t of %s late"):format(j.tons or 0, tostring(j.g)), key = "lt" .. tostring(j.id) .. "_" .. tostring(j.dep) }, now)
end
-- web gq
local function gq(n)
	if n >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	elseif n >= 100 then
		return tostring(math.floor(n + 0.5))
	end
	return ("%.1f"):format(n)
end
-- a hired carrier lost your shipment: grounds to sue it for 120% of the goods' value
function C.Cargo(s, h, now)
	local G = Data.Goods[h.g]
	local nm = rivalName(h.ri)
	local v = G and G.price * h.q * 1.2 or 0
	if v < 100 or not nm then
		return nil
	end
	local to = Data.Cities[h.to]
	return C.Claim(s, { k = "cargo", who = "co", n = nm, amt = v, ev = 0.6, txt = ("lost your %s %s shipment to %s"):format(gq(h.q), G.name:lower(), to and to.name or "its destination"), key = "hl" .. tostring(h.dep or h.arr) .. "_" .. tostring(h.ri) }, now)
end
-- web crtEvB: extra evidence from the Intelligence Agency for cases against governments
function C.EvB(s, cl)
	local r = {}
	if cl.who ~= "gov" then
		return r
	end
	local ok, I = pcall(require, Shared:WaitForChild("Intel"))
	if not ok then
		return r
	end
	if cl.k == "spy" or cl.k == "plot" then
		if I.Know(s, cl.n, "s") then
			table.insert(r, { "SIGINT intercepts", 0.15 })
		end
		local lv = I.Net(s, cl.n)
		if lv > 0 then
			table.insert(r, { ("spy network level %d"):format(lv), 0.04 * lv })
		end
	end
	if cl.k == "msl" and I.Know(s, cl.n, "i") then
		table.insert(r, { "satellite imagery", 0.1 })
	end
	return r
end
function C.Ev(s, cl)
	local e = cl.ev or 0
	for _, b in ipairs(C.EvB(s, cl)) do
		e += b[2]
	end
	return math.min(1, e)
end
local function crtEnd(s, c, res, net, txt, log)
	local x = C.Court(s)
	for i, z in ipairs(x.cases) do
		if z == c then
			table.remove(x.cases, i)
			break
		end
	end
	table.insert(x.hist, 1, { t = os.time(), n = c.n, res = res, net = math.floor(net + 0.5), def = c.def, court = c.court, txt = txt })
	while #x.hist > C.CRT.keep do
		table.remove(x.hist)
	end
	if log then
		table.insert(log, "⚖️ " .. txt)
	end
end
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
-- web crtBy / crtMe: who you are in court
function C.CrtBy(s, c)
	if c.court == "int" then
		return (s.pol and s.pol.c) or "your government"
	end
	return string.sub(tostring(s.name or "Meridian Holdings"), 1, 24)
end
-- web stNews: a journal line in the story app (Bazaar.StNews); the court's own log line is written separately
function C.News(s, t)
	pcall(function()
		require(Shared:WaitForChild("Bazaar")).StNews(s, {}, t)
	end)
end
local function verdict(s, c, log, now)
	local x, K = C.Court(s), C.CRT
	local win = math.random() < C.Odds(c)
	local p = s.pol
	local cash, txt
	if not c.def then
		if win then
			local dam = math.floor(c.amt * (c.rem == "inj" and K.injCut or 1) + 0.5)
			cash = dam + c.spent
			local ij = ""
			if c.rem == "inj" then
				local d = K.inj[c.who] or 4
				local key = c.who .. ":" .. c.n
				x.inj[key] = math.max(x.inj[key] or 0, now) + d * DAY
				ij = (" and a %d-day injunction"):format(d)
			end
			txt = ("Won against %s: %s damages%s, costs refunded"):format(c.n, money(dam), ij)
			x.won += 1
		else
			local cost = math.floor(math.max(300, c.fee * K.lose.cost) + 0.5)
			cash = -cost
			if c.court == "int" and p and (p.r or -1) >= 0 and p.appr then
				p.appr = math.max(0, p.appr - K.lose.appr)
			end
			txt = ("Lost against %s: paid %s of their costs"):format(c.n, money(cost))
			x.lost += 1
		end
	else
		if win then
			cash = c.spent
			txt = ("Case dismissed: %s's claim thrown out"):format(c.n)
			x.won += 1
		else
			local pay = c.amt + math.floor(crtFee(c.amt, c.court) * 0.5 + 0.5)
			cash = -pay
			txt = ("Lost: ordered to pay %s %s"):format(c.n, money(pay))
			x.lost += 1
		end
	end
	s.cash += cash
	crtEnd(s, c, win and "won" or "lost", cash - c.spent, txt, log)
	-- web crtVerdict stNews lines (journal)
	local cn = c.court == "int" and "International Court" or "National Court"
	local by = C.CrtBy(s, c)
	local t
	if not c.def then
		t = win and ("%s fines %s %s%s, ruling for %s"):format(cn, c.n, money(math.floor(c.amt * (c.rem == "inj" and K.injCut or 1) + 0.5)), c.rem == "inj" and " and grants an injunction" or "", by)
			or ("%s throws out the case against %s brought by %s"):format(cn, c.n, by)
	else
		t = win and ("%s dismisses %s's case against %s"):format(cn, c.n, by) or ("%s orders %s to pay %s %s"):format(cn, by, c.n, money(c.amt))
	end
	C.News(s, "⚖️ " .. t)
end
function C.Inj(s, key)
	local j = s.court and s.court.inj
	return j ~= nil and (j[key] or 0) > os.time()
end
local function hasLaw(s)
	for _, x in ipairs(s.shops or {}) do
		if x.k == "lawfirm" then
			return true
		end
	end
	return false
end
local DISPUTES = { { "poached your staff with forged contracts", 0.5 }, { "copied your storefront and menu", 0.45 }, { "broke a supply contract with you", 0.65 }, { "ran false adverts about your business", 0.55 } }
local SUITS = { "says your delivery vans blocked its loading dock", "claims you undercut it with below-cost prices", "says your new sign copies its trademark" }
local function crtDay(s, ctx, log)
	local now = ctx.now
	if #(s.shops or {}) < 3 then
		return
	end
	local Retail = require(Shared:WaitForChild("Retail"))
	local names = {}
	for _, r in ipairs(Retail.RIVALS or {}) do
		local nm = type(r) == "table" and (r.n or r.name or r[1]) or r
		if type(nm) == "string" then
			table.insert(names, nm)
		end
	end
	if #names == 0 then
		return
	end
	local inc = math.max(2000, ctx.inc or 0)
	if math.random() < 0.06 then
		local nm = names[math.random(#names)]
		local d = DISPUTES[math.random(#DISPUTES)]
		local cl = C.Claim(s, { k = "co", who = "co", n = nm, amt = inc * (2 + math.random() * 4), ev = d[2], txt = d[1] }, now)
		if cl then
			table.insert(log, ("⚖️ Grounds to sue %s for %s: file within %d days in Courts"):format(nm, money(cl.amt), C.CRT.exp))
		end
	end
	local nm = names[math.random(#names)]
	if math.random() < (hasLaw(s) and 0.008 or 0.04) * require(Shared:WaitForChild("Staff")).LawK(s) and not C.Inj(s, "co:" .. nm) and not ctx.dev and not require(Shared:WaitForChild("Intel")).Shield(s) then
		local c = C.Sued(s, { k = "co", who = "co", n = nm, amt = inc * (1 + math.random() * 3), ev = 0.3 + math.random() * 0.4, txt = SUITS[math.random(#SUITS)] }, now)
		if c then
			table.insert(log, ("⚖️ %s is suing you for %s"):format(nm, money(c.amt)))
		end
	end
end

-- reconstruction -----------------------------------------------------------------------------
function C.RbBase(s, ci, now)
	local c = Data.Cities[ci]
	return math.floor(C.RCN.cost * (c.size or 1) * C.DmgLvl(s, ci, now) / 1e5 + 0.5) * 1e5
end
function C.UnhCost(s, n)
	local g = (s.dip and s.dip.gdp and s.dip.gdp[n]) or 500
	return math.floor(C.UNHB.min + g * C.UNHB.perBn + 0.5)
end
local function govOf(s, n)
	return s.pol ~= nil and (s.pol.r or -1) >= 0 and s.pol.c == n
end
function C.Income(s)
	local t = 0
	for ci, r in pairs(type(s.roy) == "table" and s.roy or {}) do
		if type(r) == "table" and (r.amt or 0) > 0 and not govOf(s, r.n) and Data.Cities[tonumber(ci)] then
			t += r.amt * C.ROY
		end
	end
	return t
end

-- shared fallout and rebuild jobs --------------------------------------------------------------
C.SH = { max = 20, slack = 300, name = 20 } -- outbox cap, clock slack (s), name length
C.RBJ = {} -- [ci] = {by, name, till}: everyone's rebuild jobs as last read (set by the server, or read from ReplicatedStorage "RBJ" on a client)
local function fin(v)
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end
local function cityIx(ci)
	ci = tonumber(ci)
	return (ci and ci == math.floor(ci) and Data.Cities[ci]) and ci or nil
end
-- queue a shared write (server state only, never a client value); a newer write for the same city replaces an older one
function C.ShQueue(s, op)
	local q = type(s.civo) == "table" and s.civo or {}
	s.civo = q
	local kind = op.k == "unh" and "u" or "r"
	for i = #q, 1, -1 do
		if q[i].ci == op.ci and (q[i].k == "unh" and "u" or "r") == kind then
			table.remove(q, i)
		end
	end
	table.insert(q, op)
	while #q > C.SH.max do
		table.remove(q, 1)
	end
end
-- the key an op writes, and (inside the store's atomic UpdateAsync) the new value from the old one; false = leave the stored value
function C.ShKey(op)
	return (op.k == "unh" and "u" or "r") .. tostring(op.ci)
end
-- when a fallout op happened: the strike or the paid clear (op.at); an op queued before `at` was carried works it out from u
local function opAt(op, now)
	if fin(op.at) then
		return op.at
	end
	return (fin(op.u) and op.u > 0) and op.u - C.UNH_DAYS * DAY or now
end
local function liveJob(v, now)
	return type(v) == "table" and fin(v.till) and v.till > now
end
function C.ShWrite(op, old, uid, name, now)
	if not cityIx(op.ci) then
		return false
	end
	if op.k == "unh" then
		local at = opAt(op, now)
		if not (at <= now + C.SH.slack and at >= now - C.UNH_DAYS * DAY) then
			return false
		end
		if not (fin(op.u) and (op.u == 0 or (op.u > now and op.u <= at + C.UNH_DAYS * DAY + C.SH.slack))) then
			return false
		end
		-- a stale op (queued before a newer strike or a government's paid clear was stored) never overwrites the newer entry
		if type(old) == "table" and fin(old.at) and old.at > at then
			return false
		end
		-- web unhPub: {u, by, c, at}; u = 0 says the city was rebuilt early; at = when it happened
		return { u = math.floor(op.u), by = uid, at = math.floor(at) }
	elseif op.k == "rbj" then
		if not (fin(op.till) and op.till > now and op.till <= now + (C.DMG.rep[1] + C.DMG.rep[2]) * DAY + C.SH.slack) then
			return false
		end
		-- someone else's job there is still live: leave it
		if liveJob(old, now) and old.by ~= uid then
			return false
		end
		return { by = uid, name = tostring(name or "A player"):sub(1, C.SH.name), till = math.floor(op.till), at = now }
	elseif op.k == "rbjx" then
		-- web rbjDel; only the job's own holder clears it. A sorted map can't remove conditionally, so the clear is an ended job
		-- (till = 0, read as nothing by ShRead) written in the same atomic update that checked the owner
		if not (liveJob(old, now) and old.by == uid) then
			return false
		end
		return { by = uid, name = "", till = 0, at = now }
	end
	return false
end
-- how long the store keeps what ShWrite returned (s)
function C.ShTtl(v, now)
	local ttl = 0
	if type(v) == "table" then
		if v.u ~= nil then
			ttl = v.u > 0 and v.u - now or C.UNH_DAYS * DAY
		elseif fin(v.till) then
			ttl = v.till - now
		end
	end
	return math.clamp(math.floor(ttl) + 60, 60, 3888000)
end
-- check what was read (key -> value) and split it into fallout and rebuild jobs
function C.ShRead(entries, now)
	local unh, rbj = {}, {}
	for key, v in pairs(entries or {}) do
		local kind, ci = tostring(key):match("^([ur])(%d+)$")
		ci = cityIx(ci)
		if ci and type(v) == "table" and fin(v.at) and v.at <= now + C.SH.slack and type(v.by) == "number" then
			if kind == "u" and fin(v.u) and (v.u == 0 or v.u <= v.at + C.UNH_DAYS * DAY + C.SH.slack) then
				unh[ci] = { u = v.u, by = v.by, at = v.at }
			elseif kind == "r" and fin(v.till) and v.till > now and v.till <= v.at + (C.DMG.rep[1] + C.DMG.rep[2]) * DAY + C.SH.slack and type(v.name) == "string" then
				rbj[ci] = { by = v.by, name = v.name:sub(1, C.SH.name), till = v.till }
			end
		end
	end
	return unh, rbj
end
-- web rbjOther: someone else's live job in city ci (s.civu = my user id, set by the server)
function C.RbjOther(s, ci, now)
	local j = C.RBJ[tonumber(ci)]
	now = now or os.time()
	if j and j.till > now and j.by ~= (s and s.civu) and not (s and s.rb and s.rb[tostring(ci)]) then
		return j
	end
	return nil
end
-- web bizBlock: no new businesses in an uninhabitable city or one that is being rebuilt
function C.Block(s, ci, now)
	local c = Data.Cities[tonumber(ci) or 0]
	if not (s and c) then
		return ""
	end
	now = now or os.time()
	if C.Unh(s, ci, now) then
		return ("%s is uninhabitable for %d more days after an ICBM strike"):format(c.name, math.ceil((s.unh[tostring(ci)] - now) / DAY))
	end
	local oj = C.RbjOther(s, ci, now)
	if oj or (s.rb and s.rb[tostring(ci)]) then
		return ("%s is being rebuilt by %s: no new businesses until it's done"):format(c.name, oj and oj.name or "you")
	end
	return ""
end
-- web unhListen + the republish half of rbTick: apply what was read to one player's save; returns true if the save changed
function C.ShMerge(s, unh, uid, now)
	s.civu = uid
	local ch = false
	for ci, v in pairs(unh or {}) do
		local key = tostring(ci)
		s.unh = type(s.unh) == "table" and s.unh or {}
		local mine = s.unh[key] or 0
		local cleared = type(s.unhx) == "table" and tonumber(s.unhx[key]) or 0
		if v.u > now and v.u > mine + 60 and v.at > cleared then
			s.unh[key] = v.u
			s.dmg = type(s.dmg) == "table" and s.dmg or {}
			s.dmg[key] = { l0 = 1, t = math.min(v.at, now), k = "icbm" }
			if type(s.trip) == "table" and tonumber(s.trip.to) == tonumber(ci) then -- web unhListen 7693: the trip into that city is off
				s.trip = nil
			end
			ch = true
		elseif v.u == 0 and mine > now and v.at > mine - C.UNH_DAYS * DAY + 60 then
			s.unh[key] = now
			s.unhx = type(s.unhx) == "table" and s.unhx or {}
			s.unhx[key] = v.at
			if s.dmg and s.dmg[key] then
				s.dmg[key].t = now
			end
			ch = true
		end
	end
	-- my own jobs that the shared map doesn't show as mine (a lost write, or a job from before this was ported): publish them again
	for key, j in pairs(type(s.rb) == "table" and s.rb or {}) do
		local ci = tonumber(key)
		local o = ci and C.RBJ[ci]
		local left = ci and C.DmgLeft(s, ci, now) or 0
		if ci and type(j) == "table" and (not o or o.by ~= uid) and not (o and o.by ~= uid and o.till > now) and left > 0 then
			C.ShQueue(s, { k = "rbj", ci = ci, till = now + left })
		end
	end
	return ch
end

function C.Tick(s, log, ctx)
	local now = ctx.now
	-- strikes that Army recorded since the last tick
	local M = s.pol and s.pol.mil
	if M and M.strikes then
		for _, x in ipairs(M.strikes) do
			if not x.cv then
				x.cv = true
				strike(s, x, now, log, ctx.dev)
			end
		end
	end
	-- population: once a minute is plenty
	s.popT = s.popT or now
	if now - s.popT >= 60 then
		popTick(s, math.min(48, (now - s.popT) / DAY), now)
		s.popT = now
	end
	-- pandemics: one roll per game day
	local P = type(s.pand) == "table" and s.pand or { hist = {} }
	s.pand = P
	P.t = P.t or now
	local n = 0
	while now - P.t >= DAY and n < 48 do
		P.t += DAY
		n += 1
		local c = P.cur
		if c then
			c.left -= 1
			local d = pandOf(c.k)
			if not d or c.left <= 0 then
				P.cur = nil
				table.insert(P.hist, c.k)
				table.insert(log, ("%s is over: trade is recovering"):format(d and d.n or "The pandemic"))
			end
		else
			for i, d in ipairs(C.PANDS) do
				if C.PandRoll(math.floor(P.t / DAY), i) < 1 - (1 - d.p) ^ (1 / 365) then
					P.cur = { k = d.k, left = d.d }
					table.insert(log, ("%s declared: travel, hotels and shops slump, health firms gain (%d days)"):format(d.n, d.d))
					break
				end
			end
		end
		crtDay(s, ctx, log)
	end
	if now - P.t >= DAY then
		P.t = now
	end
	-- rebuilding jobs (web rbTick): a newer strike (or shared fallout) cancels the job, otherwise it pays when the city is rebuilt
	for key, j in pairs(type(s.rb) == "table" and s.rb or {}) do
		local ci = tonumber(key)
		local c = Data.Cities[ci]
		local e = s.dmg and s.dmg[key]
		if not c or not e or e.rc ~= "Your company" or e.t ~= j.t then
			s.rb[key] = nil
			C.ShQueue(s, { k = "rbjx", ci = ci })
			table.insert(log, ("A new strike on %s cancelled your rebuilding job. Materials lost"):format(c and c.name or "a city"))
		elseif C.DmgLvl(s, ci, now) < 0.005 or C.DmgLeft(s, ci, now) <= 0 then
			s.cash += j.pay
			s.rb[key] = nil
			C.ShQueue(s, { k = "rbjx", ci = ci })
			table.insert(log, ("%s is rebuilt. The city paid you %s"):format(c.name, money(j.pay)))
		end
	end
	-- courts: settlement offers and verdicts
	local x = s.court
	if type(x) == "table" then
		for i = #(x.claims or {}), 1, -1 do
			if x.claims[i].exp <= now then
				table.remove(x.claims, i)
			end
		end
		for i = #(x.cases or {}), 1, -1 do
			local c = x.cases[i]
			if now >= c.at then
				verdict(s, c, log, now)
			elseif not c.def and (c.so or 0) == 0 and now >= c.t + (c.at - c.t) * C.CRT.settleAt then
				c.so = math.max(100, math.floor(c.amt * (c.rem == "inj" and C.CRT.injCut or 1) * (0.35 + 0.45 * C.Odds(c)) + 0.5))
				table.insert(log, ("⚖️ %s offers to settle for %s"):format(c.n, money(c.so)))
			end
		end
	end
end
local function caseById(x, id)
	for _, c in ipairs(x.cases) do
		if c.id == tonumber(id) then
			return c
		end
	end
	return nil
end
function C.Act(s, ctx, a, x, y, z)
	local now = ctx.now
	if a == "file" then
		-- x = claim id, y = lawyer tier 1..3, z = "inj" or "dmg"
		local K = C.Court(s)
		local cl, at
		for i, c in ipairs(K.claims) do
			if c.id == tonumber(x) and c.exp > now then
				cl, at = c, i
			end
		end
		if not cl then
			return false, "That claim has expired"
		end
		local court = cl.who == "gov" and "int" or "nat"
		if court == "int" and not (s.pol and (s.pol.r or -1) >= 0 and s.pol.c) then
			return false, "Only an office holder can take a government to the International Court"
		end
		if #K.cases >= C.CRT.maxCases then
			return false, ("At most %d cases at once"):format(C.CRT.maxCases)
		end
		local tier = math.clamp(math.floor(tonumber(y) or 1), 1, 3)
		local fee = crtFee(cl.amt, court)
		local cost = fee + lwCost(cl.amt, tier)
		if s.cash < cost then
			return false, ("You need %s for court and lawyer fees"):format(money(cost))
		end
		s.cash -= cost
		table.remove(K.claims, at)
		local c = { id = cl.id, k = cl.k, who = cl.who, n = cl.n, amt = cl.amt, ev = C.Ev(s, cl), txt = cl.txt, t = now, at = now + C.CRT.hear[court] * DAY, lw = tier, def = false, fee = fee, spent = cost, so = 0, court = court, rem = z == "inj" and "inj" or "dmg" }
		table.insert(K.cases, 1, c)
		C.News(s, ("⚖️ %s sues %s at the %s: %s"):format(C.CrtBy(s, c), c.n, court == "int" and "International Court" or "National Court", c.txt)) -- web crtFile stNews
		return true, ("Case filed against %s: %d%% to win"):format(c.n, math.floor(C.Odds(c) * 100 + 0.5))
	elseif a == "lawyer" then
		local c = caseById(C.Court(s), x)
		if not c then
			return false, "Case closed"
		end
		local tier = math.clamp(math.floor(tonumber(y) or 1), 1, 3)
		if tier <= c.lw then
			return false, "You already have that lawyer"
		end
		local cost = lwCost(c.amt, tier) - lwCost(c.amt, c.lw)
		if s.cash < cost then
			return false, "You need " .. money(cost)
		end
		s.cash -= cost
		c.spent += cost
		c.lw = tier
		return true, ("%s hired: %d%% to win"):format(C.CRT.lw[tier].n, math.floor(C.Odds(c) * 100 + 0.5))
	elseif a == "settle" then
		local c = caseById(C.Court(s), x)
		if not c then
			return false, "Case closed"
		end
		if c.def then
			local pay = C.DefSettle(c)
			if s.cash < pay then
				return false, ("You need %s to settle"):format(money(pay))
			end
			s.cash -= pay
			crtEnd(s, c, "settled", -pay - c.spent, ("Settled %s's claim for %s"):format(c.n, money(pay)))
			return true, "Settled for " .. money(pay)
		end
		if (c.so or 0) <= 0 then
			return false, "No settlement offer yet"
		end
		s.cash += c.so
		crtEnd(s, c, "settled", c.so - c.spent, ("%s settled for %s"):format(c.n, money(c.so)))
		return true, c.n .. " settled for " .. money(c.so)
	end
	-- reconstruction: x = city index
	local ci = tonumber(x)
	local c = ci and Data.Cities[ci]
	if not c then
		return false, "Unknown city"
	end
	local key = tostring(ci)
	local e = s.dmg and s.dmg[key]
	local l = C.DmgLvl(s, ci, now)
	if a == "bid" then
		local b = C.RB.bids[tonumber(y) or 0]
		local oj = C.RbjOther(s, ci, now)
		if oj then
			return false, ("%s is already being rebuilt by %s"):format(c.name, oj.name)
		end
		if not b or not e or l < 0.005 or e.rc or govOf(s, c.country) or (s.rb and s.rb[key]) or (s.rbX and s.rbX[key] == e.t) or C.Unh(s, ci, now) then
			return false, "No tender open for " .. c.name
		end
		local base = C.RbBase(s, ci, now)
		local m = math.floor(base * C.RB.mat + 0.5)
		if s.cash < m then
			return false, "Not enough cash for materials"
		end
		s.rbX = s.rbX or {}
		s.rbX[key] = e.t
		if not ctx.dev and math.random() >= b[3] then
			return false, ("Your %s bid to rebuild %s lost"):format(b[1]:lower(), c.name)
		end
		s.cash -= m
		s.dmg[key] = { l0 = math.floor(l * 1e4 + 0.5) / 1e4, t = now, own = e.own, k = e.k, sp = C.RB.sp, rc = "Your company" }
		s.rb = s.rb or {}
		s.rb[key] = { t = now, cost = m, pay = math.floor(base * b[2] + 0.5) }
		C.ShQueue(s, { k = "rbj", ci = ci, till = now + C.DmgLeft(s, ci, now) })
		return true, ("You won the contract to rebuild %s. Paid %s for materials"):format(c.name, money(m))
	elseif a == "rbcancel" then
		if not (s.rb and s.rb[key]) then
			return false, "No job there"
		end
		s.rb[key] = nil
		C.ShQueue(s, { k = "rbjx", ci = ci })
		if e and e.rc == "Your company" then
			s.dmg[key] = { l0 = math.floor(l * 1e4 + 0.5) / 1e4, t = now, own = e.own, k = e.k }
		end
		return true, ("Rebuild contract in %s cancelled"):format(c.name)
	elseif a == "rcn" then
		local b = C.RCN.bids[tonumber(y) or 0]
		if not govOf(s, c.country) then
			return false, "Only that country's government can hire a contractor"
		end
		if not b or not e or l < 0.005 or e.rc or C.Unh(s, ci, now) then
			return false, "Nothing to rebuild"
		end
		local price = ctx.dev and 0 or math.floor(C.RCN.cost * (c.size or 1) * l * b[2] / 1e5 + 0.5) * 1e5
		if s.cash < price then
			return false, "Not enough cash"
		end
		s.cash -= price
		local firm = C.RCN.firms[(ci * 3 + (tonumber(y) - 1)) % #C.RCN.firms + 1]
		s.dmg[key] = { l0 = math.floor(l * 1e4 + 0.5) / 1e4, t = now, own = e.own, k = e.k, sp = b[3], rc = firm }
		local up = math.min(8, C.RCN.appr * l)
		local g = s.gov and s.gov[c.country]
		if g and g.appr then
			g.appr = ctx.dev and 100 or math.min(100, g.appr + up)
		end
		return true, ("%s is rebuilding %s at %s× speed"):format(firm, c.name, tostring(b[3]))
	elseif a == "rcncancel" then
		if not (e and e.rc and e.rc ~= "Your company" and govOf(s, c.country)) then
			return false, "No contract there"
		end
		s.dmg[key] = { l0 = math.floor(l * 1e4 + 0.5) / 1e4, t = now, own = e.own, k = e.k }
		return true, "Contract cancelled"
	elseif a == "unhbuy" then
		if not (s.pol and (s.pol.r or -1) >= 0 and s.pol.c) then
			return false, "Only a government office holder can pay to rebuild"
		end
		if not C.Unh(s, ci, now) then
			return false, c.name .. " is not uninhabitable"
		end
		local cost = C.UnhCost(s, c.country)
		if s.cash < cost then
			return false, ("You need %s to rebuild %s now"):format(money(cost), c.name)
		end
		s.cash -= cost
		s.unh[key] = now
		-- when this city was last cleared: a shared strike from before it can't make it uninhabitable again (ShMerge)
		s.unhx = type(s.unhx) == "table" and s.unhx or {}
		s.unhx[key] = now
		s.roy = type(s.roy) == "table" and s.roy or {}
		s.roy[key] = { n = c.country, amt = cost, t = now }
		if e then
			e.t = now
		end
		C.ShQueue(s, { k = "unh", ci = ci, u = 0, at = now })
		return true, ("%s: rebuilding starts now"):format(c.name)
	elseif a == "royx" then
		if not (s.roy and s.roy[key]) then
			return false, "No deal there"
		end
		require(Shared:WaitForChild("Royo")).Queue(s, ci, s.roy[key]) -- web royCancel -> royOfferPub
		s.roy[key] = nil
		return true, ("Royalty deal for %s ended; other governments can now take it over"):format(c.name)
	elseif a == "royt" then
		local RY = require(Shared:WaitForChild("Royo"))
		return RY.Escrow(s, ci, ctx.uid or (ctx.player and ctx.player.UserId), RY.LIST, now)
	end
	return false, "Unknown action"
end

-- screens ------------------------------------------------------------------------------------
local function popUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local today = dayNo(now)
	local P, b, d, bt, dt = 0, 0, 0, 0, 0
	local ct = { 0, 0, 0, 0 }
	local rows = {}
	local M = s.pol and s.pol.mil
	for _, n in ipairs(COUNTRIES) do
		local R = C.POP.c[n] or C.POP.def
		local p = (s.popn and s.popn[n]) or { p = R[1], b = 0, d = 0, bt = 0, dt = 0, c = { 0, 0, 0, 0 }, ct = { 0, 0, 0, 0 }, day = today }
		P += p.p
		bt += p.bt
		dt += p.dt
		local net = 0
		if p.day == today then
			b += p.b
			d += p.d
			net = p.b - p.d
			for i = 1, 4 do
				ct[i] += p.ct[i] or 0
			end
		end
		table.insert(rows, { n = n, p = p, net = net, w = M and ((M.wars and M.wars[n] and " · at war") or (M.occ and M.occ[n] and " · occupied")) or "" })
	end
	table.sort(rows, function(x, y)
		return x.p.p > y.p.p
	end)
	local o = 1
	kit.text(body, fmtPop(P), 28, T.ink, kit.BOLD, o)
	o += 1
	kit.text(body, ("people in %d countries"):format(#COUNTRIES), 12, T.muted, kit.SANS, o)
	local function line(a, v)
		o += 1
		local r = kit.row(body, o)
		kit.text(r, a, 12, T.muted, kit.SANS, 1)
		kit.text(r, v, 13, T.ink, kit.MONO, 2)
	end
	line("Born today", fmtPop(b))
	line("Died today", fmtPop(d))
	for i, t in ipairs(C.CAUSE) do
		line(t, fmtPop(ct[i]))
	end
	line("All-time born", fmtPop(bt))
	line("All-time died", fmtPop(dt))
	if s.wd and (s.wd.tot or 0) > 0 then
		line("War dead in total", fmtPop(s.wd.tot))
	end
	local cur = s.pand and s.pand.cur
	if cur and pandOf(cur.k) then
		o += 1
		kit.text(body, ("🦠 %s: %d days left. Travel, hotels and shops slump; health firms gain."):format(pandOf(cur.k).n, cur.left), 12, T.bad, kit.SANS, o)
	end
	o += 1
	kit.section(body, "By country · net change today", o)
	for _, r in ipairs(rows) do
		o += 1
		kit.text(body, ("%s · %s   %s%s today%s%s"):format(r.n, fmtPop(r.p.p), r.net < 0 and "−" or "+", fmtPop(math.abs(r.net)), (r.p.c[4] or 0) > 0 and (" · %s war dead"):format(fmtPop(r.p.c[4])) or "", r.w or ""), 12, r.net < 0 and T.bad or T.ink, kit.SANS, o)
	end
end
local pick = { tier = 2, rem = "dmg" }
local function courtUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local x = type(s.court) == "table" and s.court or {}
	local o = 0
	local function txt(t, col, size, font)
		o += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, o)
	end
	txt("When a rival company wrongs you, a carrier loses your cargo, counterintelligence catches a foreign spy ring or plot, or a foreign strike hits your businesses, you get grounds to sue. Late trucking deliveries and exposed spy operations get you sued. File within 3 days, pick a lawyer, and the court rules a few hours later. Rivals sue you too: settle, hire a better lawyer, or trust the public defender. A law firm of your own makes suits rare.")
	txt(("Record: %d won · %d lost"):format(x.won or 0, x.lost or 0), T.ink, 13, kit.MONO)
	o += 1
	kit.section(body, "Lawyer for new cases", o)
	o += 1
	local br = kit.buttons(body, o)
	for i, W in ipairs(C.CRT.lw) do
		kit.pill(br, W.n, pick.tier == i and "solid" or "ghost", function()
			pick.tier = i
			kit.repaint()
		end)
	end
	o += 1
	local rr = kit.buttons(body, o)
	kit.pill(rr, "Ask for damages", pick.rem == "dmg" and "solid" or "ghost", function()
		pick.rem = "dmg"
		kit.repaint()
	end)
	kit.pill(rr, "Ask for an injunction", pick.rem == "inj" and "solid" or "ghost", function()
		pick.rem = "inj"
		kit.repaint()
	end)
	o += 1
	kit.section(body, ("Grounds to sue (%d)"):format(#(x.claims or {})), o)
	if #(x.claims or {}) == 0 then
		txt("No grounds right now. Lost cargo, rival feuds, caught spies and missile strikes give you grounds to sue.")
	end
	for _, cl in ipairs(x.claims or {}) do
		if cl.exp > now then
			local court = cl.who == "gov" and "int" or "nat"
			local cost = crtFee(cl.amt, court) + lwCost(cl.amt, pick.tier)
			local odds = C.Odds({ who = cl.who, ev = C.Ev(s, cl), def = false, lw = pick.tier })
			o += 1
			local r = kit.row(body, o)
			kit.text(r, ("%s %s"):format(cl.n, cl.txt or ""), 13, T.ink, kit.BOLD, 1)
			local eb = {}
			for _, b in ipairs(C.EvB(s, cl)) do
				table.insert(eb, b[1])
			end
			kit.text(r, ("%s · %s · evidence %d%%%s · %d%% to win · expires in %.1f d"):format(kit.money(cl.amt), court == "int" and "International Court" or "National Court", math.floor(C.Ev(s, cl) * 100 + 0.5), #eb > 0 and (" (" .. table.concat(eb, ", ") .. ")") or "", math.floor(odds * 100 + 0.5), (cl.exp - now) / DAY), 12, T.muted, kit.SANS, 2)
			kit.pill(kit.buttons(r, 3), "File · " .. kit.money(cost), "solid", function()
				kit.act("more", "civil", "file", cl.id, pick.tier, pick.rem)
			end)
		end
	end
	o += 1
	kit.section(body, ("Cases (%d)"):format(#(x.cases or {})), o)
	for _, c in ipairs(x.cases or {}) do
		o += 1
		local r = kit.row(body, o)
		kit.text(r, c.def and ("%s is suing you: %s"):format(c.n, c.txt or "") or ("You v. %s: %s"):format(c.n, c.txt or ""), 13, c.def and T.bad or T.ink, kit.BOLD, 1)
		kit.text(r, ("%s · %s · %d%% to win · hearing in %.1f h"):format(kit.money(c.amt), C.CRT.lw[c.lw].n, math.floor(C.Odds(c) * 100 + 0.5), math.max(0, (c.at - now) / DAY * 24)), 12, T.muted, kit.SANS, 2)
		local b2 = kit.buttons(r, 3)
		if c.def then
			kit.pill(b2, "Settle · " .. kit.money(C.DefSettle(c)), "chip", function()
				kit.act("more", "civil", "settle", c.id)
			end)
		elseif (c.so or 0) > 0 then
			kit.pill(b2, "Accept " .. kit.money(c.so), "chip", function()
				kit.act("more", "civil", "settle", c.id)
			end)
		end
		for i = c.lw + 1, 3 do
			kit.pill(b2, ("%s · %s"):format(C.CRT.lw[i].n, kit.money(lwCost(c.amt, i) - lwCost(c.amt, c.lw))), "ghost", function()
				kit.act("more", "civil", "lawyer", c.id, i)
			end)
		end
	end
	for i, h in ipairs(x.hist or {}) do
		if i <= 8 then
			txt(("%s %s (%s%s)"):format(h.res == "won" and "✔" or h.res == "lost" and "✗" or "•", h.txt, h.net >= 0 and "+" or "-", kit.money(math.abs(h.net))), h.res == "lost" and T.bad or T.muted)
		end
	end
end
local function rebuildUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local o = 0
	local function txt(t, col, size, font)
		o += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, o)
	end
	txt("Missile strikes damage cities: demand, output and rents fall until the city is rebuilt. Your company can bid to rebuild a damaged city, and a government can hire contractors or pay to clear ICBM fallout.")
	-- other players' rebuild jobs, mirrored by the server to ReplicatedStorage "RBJ" (JSON {key = value} as stored)
	pcall(function()
		local raw = game:GetService("ReplicatedStorage"):GetAttribute("RBJ")
		if type(raw) == "string" and raw ~= C.rbjRaw then
			C.rbjRaw = raw
			local _, rbj = C.ShRead(game:GetService("HttpService"):JSONDecode(raw), now)
			C.RBJ = rbj
		end
	end)
	local any = false
	for ci, c in ipairs(Data.Cities) do
		local key = tostring(ci)
		local e = s.dmg and s.dmg[key]
		local l = C.DmgLvl(s, ci, now)
		local unh = C.Unh(s, ci, now)
		if e and (l >= 0.005 or unh) then
			any = true
			o += 1
			local r = kit.row(body, o)
			kit.text(r, ("%s, %s · %s %d%%%s"):format(c.name, c.country, C.DmgWord(l), math.floor(l * 100 + 0.5), e.rc and (" · " .. e.rc .. " ×" .. tostring(sp(e))) or ""), 13, T.ink, kit.BOLD, 1)
			local j = s.rb and s.rb[key]
			if unh then
				kit.text(r, ("☢ Uninhabitable for %d more days. Businesses there earn nothing."):format(math.ceil((s.unh[key] - now) / DAY)), 12, T.bad, kit.SANS, 2)
				if s.pol and (s.pol.r or -1) >= 0 then
					kit.pill(kit.buttons(r, 3), "Rebuild now · " .. kit.money(C.UnhCost(s, c.country)), "solid", function()
						kit.act("more", "civil", "unhbuy", ci)
					end)
				end
			elseif j then
				kit.text(r, ("You are rebuilding it. Paid %s for materials; the city pays %s when done in %.1f days. A new strike cancels the job."):format(kit.money(j.cost), kit.money(j.pay), C.DmgLeft(s, ci, now) / DAY), 12, T.good, kit.SANS, 2)
				kit.pill(kit.buttons(r, 3), "Cancel contract", "ghost", function()
					kit.act("more", "civil", "rbcancel", ci)
				end)
			elseif C.RbjOther(s, ci, now) then
				local oj = C.RbjOther(s, ci, now)
				kit.text(r, ("Being rebuilt by %s. Done in %.1f days. No other bids and no new businesses until then."):format(oj.name, (oj.till - now) / DAY), 12, T.muted, kit.SANS, 2)
			elseif govOf(s, c.country) then
				kit.text(r, ("Rebuilt in %.1f days. Hire a contractor to rebuild faster and win approval."):format(C.DmgLeft(s, ci, now) / DAY), 12, T.muted, kit.SANS, 2)
				local b2 = kit.buttons(r, 3)
				if e.rc then
					kit.pill(b2, "Cancel contract", "ghost", function()
						kit.act("more", "civil", "rcncancel", ci)
					end)
				else
					for i, b in ipairs(C.RCN.bids) do
						kit.pill(b2, ("%s %s× · %s"):format(b[1], tostring(b[3]), kit.money(math.floor(C.RCN.cost * (c.size or 1) * l * b[2] / 1e5 + 0.5) * 1e5)), "chip", function()
							kit.act("more", "civil", "rcn", ci, i)
						end)
					end
				end
			elseif e.rc then
				kit.text(r, ("Being rebuilt. Done in %.1f days."):format(C.DmgLeft(s, ci, now) / DAY), 12, T.muted, kit.SANS, 2)
			elseif s.rbX and s.rbX[key] == e.t then
				kit.text(r, "Your bid lost. Another firm took the job.", 12, T.muted, kit.SANS, 2)
			else
				local base = C.RbBase(s, ci, now)
				kit.text(r, ("The city is taking bids. Materials cost %s up front if you win. You rebuild 2× faster than normal."):format(kit.money(base * C.RB.mat)), 12, T.muted, kit.SANS, 2)
				local b2 = kit.buttons(r, 3)
				for i, b in ipairs(C.RB.bids) do
					kit.pill(b2, ("%s · %s · %d%% win"):format(b[1], kit.money(base * b[2]), b[3] * 100), "chip", function()
						kit.act("more", "civil", "bid", ci, i)
					end)
				end
			end
		end
	end
	if not any then
		txt("No damaged cities right now.", T.ink)
	end
	local first = true
	for key, r in pairs(type(s.roy) == "table" and s.roy or {}) do
		local c = Data.Cities[tonumber(key)]
		if c then
			if first then
				first = false
				o += 1
				kit.section(body, "Rebuild royalties", o)
			end
			o += 1
			local row = kit.row(body, o)
			kit.text(row, ("%s, %s · pays you %s every game day"):format(c.name, r.n, kit.money(r.amt * C.ROY)), 12, T.ink, kit.SANS, 1)
			kit.pill(kit.buttons(row, 2), "Cancel deal", "ghost", function()
				kit.act("more", "civil", "royx", tonumber(key))
			end)
		end
	end
	-- web royHtml: other players' ended deals up for grabs (Shared/Royo.lua board, replicated as ReplicatedStorage Royo)
	if s.pol and (s.pol.r or -1) >= 0 then
		pcall(function()
			local RY = require(Shared:WaitForChild("Royo"))
			local list = game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute("Royo") or "[]")
			local me = game:GetService("Players").LocalPlayer and game:GetService("Players").LocalPlayer.UserId
			for _, ro in ipairs(RY.Open(list, me, s)) do
				local c = Data.Cities[ro.ci]
				if first then
					first = false
					o += 1
					kit.section(body, "Rebuild royalties", o)
				end
				o += 1
				local row = kit.row(body, o)
				kit.text(row, ("%s, %s · up for grabs. %s ended this deal. Take it over for %s and get %s every game day while an AI governs %s."):format(c.name, tostring(ro.n), tostring(ro.name or "A player"), kit.money(ro.amt), kit.money(ro.amt * C.ROY), tostring(ro.n)), 12, T.ink, kit.SANS, 1)
				kit.pill(kit.buttons(row, 2), "Take deal · " .. kit.money(ro.amt), (s.cash or 0) >= ro.amt and "solid" or "ghost", function()
					kit.act("more", "civil", "royt", ro.ci)
				end)
			end
		end)
	end
	for i, l in ipairs((s.wd and s.wd.log) or {}) do
		if i <= 8 then
			local c = l.city and Data.Cities[l.city]
			txt(l.war and ("⚔ %s: %s war dead"):format(l.c, fmtPop(l.n)) or ("☠ %s strike on %s: %s killed"):format(l.k or "?", c and c.name or l.c, fmtPop(l.n)))
		end
	end
end
C.APPS = { pop = { { "pop", "Population", "0e7490", "👥" }, popUI }, court = { { "court", "Courts", "92400e", "⚖️" }, courtUI }, rebuild = { { "rebuild", "Rebuilding", "b91c1c", "🏗" }, rebuildUI } }
return C

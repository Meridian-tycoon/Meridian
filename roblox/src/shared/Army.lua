-- National army, wars of conquest, occupation and weapons (web MILCFG, mil, milStr, milUpkeep, milSupply, milKill, WARPACE, milRecruit,
-- milDisband, milDeclare, milEndWar, milPeace, milGarrison, milHome, milReinforce, milHour, milOccIncome; WPNCFG, wpnBuild, wpnTick, wpnFire,
-- wpnRetal, wpnLand, wpnBuildN, BARRAGE / wpnBarrage, milDisbandAll; AGCFG, agSend, agHome, agHour garrisons abroad). Only a Leader (Office.lua) runs it.
-- s.pol.mil = {units, morale, supply, wars, occ, cd, rep, log, wpn, wq, strikes, agar = {ally country = infantry stationed there}};
-- s.pol.ctrl = countries you won. One web DAYMS = one real hour, so a "game hour" tick is every real hour too (same as the web hourly loop).
-- Death counts, city damage and fallout live in Civil.lua. Air defence (web ADCFG, adCover, adRoll, ironDome, bunkIntercept): A.Intercept is the one roll for
-- every strike on the player's cities (wpnLand here, AI missiles in Intel.Tick); the parked God's Scythe (Deep.ScyGuard, web scyGuard) is checked
-- in A.Intercept and fire (wave 15). Other players' batteries (adPeer) and the launch countdown for fire and barrage (lnStart) come from
-- Commons through A.PreFire; garrisons go to AI allies and player-pact allies (allies(), web allySet + paAllyC); scorch marks, fallout zones
-- and flight arcs are client visuals in GlobeFx.lua.
-- Every WMD fired (yours in fire, an AI government's in retal) calls A.Wmd, which starts the RPL rally on the server (web xrpBoomGo).
-- Living wars: every strike that lands (wpnLand, fire) thins the troops of the struck city's country (War.WlStrike, web wlStrike), and
-- A.Kill is web milKill for War.WlDay when the side you govern takes losses. AI missiles (Intel) and test misfires don't call it yet.
-- Garrisons abroad: the ally pays 50% of their upkeep and relations rise each hour; Diplomacy.Day pulls your army into a war on a garrisoned ally (agDefend).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local A = {}
A.C = {
	units = {
		inf = { n = "Infantry", cost = 120e3, up = 80, str = 1, t = { plains = 1, mountains = 1.15, jungle = 1.2, desert = 0.9, urban = 1.25 } },
		arm = { n = "Armor", cost = 500e3, up = 320, str = 4, t = { plains = 1.3, mountains = 0.6, jungle = 0.55, desert = 1.2, urban = 0.75 } },
		air = { n = "Air wing", cost = 1e6, up = 600, str = 7, t = { plains = 1.1, mountains = 0.9, jungle = 0.7, desert = 1.25, urban = 0.9 } },
		log = { n = "Logistics", cost = 200e3, up = 150, str = 0.3, t = { plains = 1, mountains = 1, jungle = 1, desert = 1, urban = 1 } },
	},
	batch = 5, reserveUp = 0.25, terrains = { "plains", "mountains", "jungle", "desert", "urban" },
	enemyStr = 12, enemyMin = 24, enemyVar = 0.4, enemyRegen = 0.004, defBonus = 1.15,
	frontStart = 50, frontSwing = 6, battleNoise = 0.25, loss = 0.025,
	maxWars = 2, warCd = 3, warAppr = -8, warMob = 0.04, wearRate = 0.4, wearAppr = 0.06,
	moraleBase = 70, moraleWin = 2, moraleLose = -3, moraleUnpaid = -8, desert = 0.03,
	supplyBase = 55, supplyLogi = 10, supplyDist = 25, peaceCd = 0.5, repShare = 0.25, repHours = 48, lossAppr = -20, winAppr = 6,
	occResist = 70, occDrift = 0.5, occGar = 3, occIncome = 2, occCalm = 20, occDays = 0.5, occRevolt = 85, occLoy = 45,
	annexCost = 4e6, annexStep = 0.3, share = 0.6,
}
A.ORDER = { "inf", "arm", "air", "log" }
A.AG = { max = 50, fee = 0.5, rel = 0.5, relCap = 60 } -- web AGCFG: max infantry per ally, share of upkeep the ally pays, relations per hour per batch, relations cap
A.BARRAGE = { n = 30 } -- web BARRAGE: at most 30 missiles in one salvo
A.BUILDN = 99 -- web wpnBuildN: 1-99 at once
A.PACE = { low = 0.2, lowMult = 1.5, rfN = 25, rfMult = 0.15, rfMax = 5 }
A.PEACE = { lo = 0.4, hi = 0.6 }
A.W = {
	msl = { n = "Cruise missile", i = "🚀", cost = 2e6, build = 0.25, enemy = 0.06, front = 3, city = 0.15, days = 2, appr = -1, loy = 0, wear = 2, resist = 0, need = "5 air wings", air = 5 },
	clu = { n = "Cluster barrage", i = "🎆", cost = 8e6, build = 0.5, enemy = 0.1, front = 5, city = 0.3, days = 2, appr = -5, loy = -6, wear = 5, resist = 5, need = "8 air wings", air = 8 },
	gas = { n = "Gas bomb", i = "☣", cost = 6e6, build = 0.75, enemy = 0.14, front = 7, city = 0.45, days = 3, appr = -12, loy = -15, wear = 10, resist = 10, need = "10 air wings", air = 10 },
	nuke = { n = "Nuclear warhead", i = "☢", cost = 400e6, build = 4, enemy = 0.35, front = 15, city = 0.85, days = 5, appr = -30, loy = -35, wear = 25, resist = 25, need = "Rocketry tech and 20 air wings", air = 20, tech = true },
	hbomb = { n = "Hydrogen bomb", i = "💥", cost = 100e9, build = 8, enemy = 0.45, front = 22, city = 1, days = 10, appr = -38, loy = -42, wear = 32, resist = 32, need = "Rocketry tech and 30 air wings", air = 30, tech = true },
	emp = { n = "EMP bomb", i = "⚡", cost = 900e6, build = 6, enemy = 0.25, front = 10, city = 0.95, days = 8, appr = -15, loy = -20, wear = 15, resist = 15, need = "Rocketry tech and 30 air wings", air = 30, tech = true },
	icbm = { n = "ICBM", i = "☠", cost = 2.5e9, build = 12, enemy = 0.6, front = 30, city = 1, days = 6, appr = -45, loy = -50, wear = 40, resist = 40, need = "Rocketry tech and 40 air wings", air = 40, tech = true },
}
A.WORDER = { "msl", "clu", "gas", "nuke", "hbomb", "emp", "icbm" }
A.WC = {
	queue = 3, free = { msl = true, clu = true, gas = true }, frontCap = 85, strFloor = 0.15, nukeCap = 98, ownHit = 0.5,
	-- icbm (web WPNCFG.ret): only after you fired one at them (w.ic), only online, ~0.3%/hour x their strength left, 120 h cooldown;
	-- aim = web BUNKCFG.aim, the chance an ICBM goes for the city you're in (Roblox applies it to ICBMs only)
	ret = { odds = { msl = 0.12, gas = 0.05, nuke = 0.05, icbm = 0.003 }, cd = { msl = 4, gas = 12, nuke = 48, icbm = 120 }, minPow = 0.15, nukeMin = 40, icbmMin = 60, aim = 0.35,
		hit = { msl = { city = 0.8, front = 1, appr = -1, loy = -2 }, gas = { city = 0.9, front = 3, appr = -4, loy = -6 }, nuke = { city = 1, front = 6, appr = -8, loy = -12 }, icbm = { city = 1, front = 10, appr = -15, loy = -25 } } },
	sanc = { msl = { f = 0.05, days = 0.25 }, clu = { f = 0.08, days = 1 }, gas = { f = 0.12, days = 3 }, emp = { f = 0.18, days = 4 }, nuke = { f = 0.25, days = 5 }, hbomb = { f = 0.32, days = 7 }, icbm = { f = 0.4, days = 10 } },
}
local H = 3600
local CC, COUNTRIES, IDX = {}, {}, {}
for i, c in ipairs(Data.Cities) do
	IDX[c] = i
	if not CC[c.country] then
		CC[c.country] = {}
		table.insert(COUNTRIES, c.country)
	end
	table.insert(CC[c.country], i)
end
table.sort(COUNTRIES)
A.COUNTRIES = COUNTRIES
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function hashS(str)
	local a = 7
	for _, cp in utf8.codes(str) do
		a = (a * 31 + cp) % 4294967296
	end
	return a
end
function A.Scale(n)
	local t = 0
	for _, i in ipairs(CC[n] or {}) do
		t += Data.Cities[i].size or 1
	end
	return t
end
function A.Terrain(n)
	local cs = CC[n] or {}
	local lat = 0
	for _, i in ipairs(cs) do
		lat += math.abs(Data.Cities[i].lat)
	end
	lat /= math.max(1, #cs)
	if A.Scale(n) > 60 then
		return "urban"
	end
	if lat < 15 then
		return hashS(n) % 2 == 1 and "jungle" or "plains"
	end
	if lat < 32 and hashS(n) % 3 == 0 then
		return "desert"
	end
	return A.C.terrains[hashS(n) % 5 + 1]
end
-- web wmdPeaceOk (7661): a foreign country you don't govern, control or occupy can be struck without a war
-- web milOccLeft: the occupation countdown text
function A.OccLeft(s, n)
	local p = type(s.pol) == "table" and s.pol or {}
	local m = type(p.mil) == "table" and p.mil or {}
	local o = m.occ and m.occ[n]
	if not o then
		return ""
	end
	local C = A.C
	local need, full = math.max(1, A.Scale(n) * 0.5), C.occDays * 24
	local dr = C.occDrift - C.occGar * 2 * math.min(1.5, (o.gar or 0) / need) + (p.r == 3 and 0 or 0.5)
	if (o.resist or 0) < C.occCalm then
		return (" · ⏳ ~%dh left (calm %d/%dh)"):format(math.max(1, full - (o.calm or 0)), o.calm or 0, full)
	end
	if dr >= 0 then
		return " · ⏳ add garrison to calm it"
	end
	return (" · ⏳ ~%dh left"):format(math.ceil(((o.resist or 0) - C.occCalm) / -dr) + full)
end
function A.PeaceOk(s, n)
	local p = type(s.pol) == "table" and s.pol or {}
	local m = type(p.mil) == "table" and p.mil or {}
	if type(n) ~= "string" or n == p.c or (p.ctrl and p.ctrl[n]) or (m.occ and m.occ[n]) or (m.wars and m.wars[n]) then
		return false
	end
	local Data = require(script.Parent:WaitForChild("GameData"))
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			return true
		end
	end
	return false
end
-- web Army app "Strike without war" picker (8392): sorted countries that pass wmdPeaceOk
function A.PeaceList(s)
	local Data = require(script.Parent:WaitForChild("GameData"))
	local seen, out = {}, {}
	for _, c in ipairs(Data.Cities) do
		if not seen[c.country] then
			seen[c.country] = true
			if A.PeaceOk(s, c.country) then
				table.insert(out, c.country)
			end
		end
	end
	table.sort(out)
	return out
end
function A.Enemy(n)
	local C = A.C
	return math.floor(math.max(C.enemyMin, A.Scale(n) * C.enemyStr * (1 - C.enemyVar + (hashS(n .. "#") % 100) / 100 * 2 * C.enemyVar)) + 0.5)
end
function A.M(s)
	s.pol = s.pol or { r = -1 }
	local p = s.pol
	p.ctrl = p.ctrl or {}
	p.mil = p.mil or {}
	local m = p.mil
	m.units = m.units or {}
	for k in pairs(A.C.units) do
		m.units[k] = m.units[k] or 0
	end
	m.morale = m.morale or A.C.moraleBase
	m.supply = m.supply or A.C.supplyBase
	m.wars, m.occ, m.rep, m.log = m.wars or {}, m.occ or {}, m.rep or {}, m.log or {}
	m.cd = m.cd or 0
	m.wpn, m.wq, m.strikes, m.sanc = m.wpn or {}, m.wq or {}, m.strikes or {}, m.sanc or {}
	m.agar = type(m.agar) == "table" and m.agar or {}
	m.inc = type(m.inc) == "table" and m.inc or {} -- web mil.inc: enemy strikes in flight {n, k, city, t, at} (old saves: none)
	for k in pairs(A.W) do
		m.wpn[k] = m.wpn[k] or 0
	end
	return m, p
end
local function lead(s)
	return s.pol and s.pol.r == 3
end
local function logm(m, t)
	table.insert(m.log, 1, t)
	while #m.log > 8 do
		table.remove(m.log)
	end
end
-- web mbaLv through Office.BLv (whole levels 0..10, only while you govern the base's country), so Barracks and Airfield bonuses
-- stay within +30% strength, -20% upkeep and -40% build time and never turn a value negative
local function blv(s, k)
	local ok, Off = pcall(require, Shared:WaitForChild("Office"))
	local v = ok and Off.BLv and Off.BLv(s, k) or 0
	return (type(v) == "number" and v == v) and math.clamp(math.floor(v), 0, 10) or 0
end
A.BLv = blv
-- web presFx(kind): presidential office tool bonuses (Pres.Fx), 0 unless Leader
local function pfx(s, k)
	local ok, v = pcall(function()
		return require(Shared:WaitForChild("Pres")).Fx(s, k)
	end)
	return ok and tonumber(v) or 0
end
A.Pfx = pfx
function A.AnnexCost(s, n)
	local k = 0
	for _ in pairs(A.M(s) and s.pol.ctrl) do
		k += 1
	end
	return math.floor(A.C.annexCost * A.Scale(n) * (1 + A.C.annexStep * k) * (1 - pfx(s, "cost")) + 0.5) -- web annexCost 7210
end
-- web agTot: infantry stationed with allies
function A.AgTot(s)
	local m = s.pol and s.pol.mil
	local g = 0
	for _, v in pairs(m and type(m.agar) == "table" and m.agar or {}) do
		g += tonumber(v) or 0
	end
	return g
end
-- web milGar: occupation garrisons plus garrisons abroad (both stay out of your own battles)
function A.Gar(s)
	-- read-only (the client calls it on its state copy): no s.pol / mil is created here
	local m = s.pol and s.pol.mil
	local g = 0
	for _, o in pairs(type(m) == "table" and type(m.occ) == "table" and m.occ or {}) do
		g += o.gar or 0
	end
	return g + A.AgTot(s)
end
-- web allySet: your AI allies (Pres.lua) and player-pact allies (paAllyC); never your own country
local function allies(s)
	local o = {}
	local p = s.pol
	local me = p and (p.r or -1) >= 0 and p.c or nil
	if not me then
		return o
	end
	for n in pairs(type(s.pres) == "table" and type(s.pres.ally) == "table" and s.pres.ally or {}) do
		if n ~= me then
			o[n] = true
		end
	end
	-- web paAllyC: countries of the player governments you have a pact with (Commons player alliances, s.pal[id].c)
	for _, a in pairs(type(s.pal) == "table" and s.pal or {}) do
		local c = type(a) == "table" and a.c
		if type(c) == "string" and c ~= me and require(Shared:WaitForChild("War")).SCALE[c] ~= nil then
			o[c] = true
		end
	end
	return o
end
A.Allies = allies
-- web agHome
local function agHome(m, n, why, log)
	if m.agar[n] == nil then
		return nil
	end
	m.agar[n] = nil
	local t = ("🏠 Garrison home from %s%s"):format(n, why and (" (" .. why .. ")") or "")
	logm(m, t)
	if log and why then
		table.insert(log, "Government: " .. t)
	end
	return t
end
-- web agHour: losses at the front come out of garrisons abroad, the ally pays part of their upkeep, relations rise
function A.AgHour(s, log)
	local m = s.pol and s.pol.mil
	if not (m and type(m.agar) == "table" and next(m.agar)) then
		return
	end
	local occ = 0
	for _, o in pairs(m.occ or {}) do
		occ += o.gar or 0
	end
	local over = A.AgTot(s) + occ - (m.units.inf or 0)
	local als = allies(s)
	local x = require(Shared:WaitForChild("Pres")).S(s)
	local names = {}
	for n in pairs(m.agar) do
		table.insert(names, n)
	end
	table.sort(names)
	for _, n in ipairs(names) do
		local g = tonumber(m.agar[n]) or 0
		if over > 0 then
			local c = math.min(g, over)
			g -= c
			over -= c
		end
		m.agar[n] = g
		if g <= 0 then
			m.agar[n] = nil
		elseif not als[n] then
			agHome(m, n, "alliance ended", log)
		else
			-- out of office the army costs only reserve upkeep, so the ally pays half of that (never more than the troops cost you)
			s.cash += g * A.C.units.inf.up * A.AG.fee * (lead(s) and 1 or A.C.reserveUp)
			x.rel[n] = math.min(A.AG.relCap, (x.rel[n] or 0) + A.AG.rel * g / A.C.batch)
		end
	end
end
-- only (optional): one unit type's share of the same total (the base view's unit labels, BaseView.UnitLabels)
function A.Str(s, ter, only)
	local m = A.M(s)
	local v = 0
	for k, U in pairs(A.C.units) do
		if not only or k == only then
			local c = k == "inf" and math.max(0, m.units.inf - A.Gar(s)) or m.units[k]
			v += c * U.str * (ter and U.t[ter] or 1)
		end
	end
	return v * (1 + 0.03 * blv(s, "bar"))
end
function A.Upkeep(s)
	local m = s.pol and s.pol.mil
	if not m or not m.units then
		return 0
	end
	local v = 0
	for k, U in pairs(A.C.units) do
		v += (m.units[k] or 0) * U.up
	end
	return lead(s) and v * (1 - pfx(s, "upk")) * (1 - 0.02 * blv(s, "bar")) or v * A.C.reserveUp -- web milUpkeep 7482
end
-- web Army app unit row (7565): one unit's upkeep an hour, × (1 − presFx upk) as Leader, × reserveUp otherwise
function A.UnitUp(s, k)
	local U = A.C.units[k]
	return U and U.up * (lead(s) and (1 - pfx(s, "upk")) or A.C.reserveUp) or 0
end
function A.OccIncome(s)
	local m = s.pol and s.pol.mil
	if not m or not m.occ then
		return 0
	end
	local v = 0
	for n, o in pairs(m.occ) do
		v += A.C.share * A.C.occIncome * A.Scale(n) * (1 - o.resist / 100)
	end
	return v
end
local function center(n)
	local x, y, cs = 0, 0, CC[n] or {}
	for _, i in ipairs(cs) do
		x += Data.Cities[i].lon
		y += Data.Cities[i].lat
	end
	return x / math.max(1, #cs), y / math.max(1, #cs)
end
function A.Dist(a, b)
	local x1, y1 = center(a)
	local x2, y2 = center(b)
	local r = math.pi / 180
	local h = math.sin((y2 - y1) * r / 2) ^ 2 + math.cos(y1 * r) * math.cos(y2 * r) * math.sin((x2 - x1) * r / 2) ^ 2
	return 12742 * math.asin(math.min(1, math.sqrt(h)))
end
function A.Supply(s, n)
	local m, p = A.M(s)
	local C = A.C
	local combat = m.units.inf + m.units.arm + m.units.air
	local lg = combat > 0 and m.units.log / combat * 10 * C.supplyLogi or C.supplyLogi * 2
	local dist = p.c and math.min(1, A.Dist(p.c, n) / 15000) * C.supplyDist or 0
	local nw = 0
	for _ in pairs(m.wars) do
		nw += 1
	end
	return math.max(10, math.min(100, C.supplyBase + lg - dist - (nw - 1) * 8))
end
local function kill(s, m, share)
	for _, k in ipairs(A.ORDER) do
		local x = m.units[k] * share
		local lost = math.min(m.units[k], math.floor(x + (math.random() < x % 1 and 1 or 0)))
		m.units[k] -= lost
	end
	local g = A.Gar(s)
	if g > m.units.inf then
		local over = g - m.units.inf
		for _, o in pairs(m.occ) do
			local d = math.min(over, o.gar or 0)
			o.gar -= d
			over -= d
		end
	end
end
-- web milKill(mil(), share): used by living wars (War.WlDay) when the side you govern takes losses
function A.Kill(s, share)
	share = tonumber(share) or 0
	if not (share > 0) then
		return
	end
	local m = A.M(s)
	kill(s, m, math.min(1, share))
end
-- web wlStrike hook (called from dmgStrike): a strike landing on a city thins the living-war troops of its country
local function wlStrike(s, k, ci)
	pcall(function()
		require(Shared:WaitForChild("War")).WlStrike(s, k, ci)
	end)
end
function A.Pace(s, w)
	local mine = A.Str(s, w.terrain)
	local low = (w.enemyMax > 0 and w.enemyStr <= w.enemyMax * A.PACE.low) or ((w.myMax or 0) > 0 and mine <= w.myMax * A.PACE.low)
	return (low and A.PACE.lowMult or 1) * (1 + A.PACE.rfMult * math.min(A.PACE.rfMax, w.rf or 0))
end
-- web polAtHome: standing in the governed country or any country you own (the server's own location, not the client's city)
local function atHome(s)
	local p = s.pol
	local h = require(Shared:WaitForChild("Office")).Here(s)
	return h ~= nil and (h == p.c or (type(p.own) == "table" and p.own[h] ~= nil))
end
function A.AtHome(s)
	return s.pol ~= nil and atHome(s)
end
function A.EndWar(s, n, kind, log)
	local m, p = A.M(s)
	local C = A.C
	if not m.wars[n] then
		return
	end
	m.wars[n] = nil
	local big = C.annexCost * A.Scale(n) * C.repShare
	local t
	if kind == "win" then
		m.occ[n] = { since = os.time(), resist = C.occResist, gar = 0, calm = 0 }
		p.appr = math.min(95, (p.appr or 50) + C.winAppr)
		m.morale = math.min(100, m.morale + 10)
		t = n .. " capitulated: it is now under your occupation"
	elseif kind == "lose" then
		p.appr = math.max(0, (p.appr or 50) + C.lossAppr)
		m.morale = math.max(0, m.morale - 30)
		table.insert(m.rep, { to = n, left = big, per = big / C.repHours })
		t = ("You lost the war with %s: you owe %s in reparations"):format(n, money(big))
	elseif kind == "theyPay" then
		s.cash += big * 0.5
		t = ("Peace with %s: they pay you %s"):format(n, money(big * 0.5))
	elseif kind == "wePay" then
		local v = big * 0.5
		table.insert(m.rep, { to = n, left = v, per = v / C.repHours })
		t = ("Peace with %s: you pay %s in reparations"):format(n, money(v))
	else
		t = "White peace with " .. n
	end
	logm(m, t)
	table.insert(log, "Government: " .. t)
end
local function sanction(m, k)
	local x = A.WC.sanc[k]
	if not x then
		return
	end
	local now = os.time()
	if (m.sanc.till or 0) < now then
		m.sanc.f, m.sanc.till = x.f, now + x.days * H
	else
		m.sanc.f = math.max(m.sanc.f or 0, x.f)
		m.sanc.till = math.max(m.sanc.till, now) + x.days * H
	end
end
A.Sanction = function(m, k) sanction(m, k) end -- (Intel weapon tests: web wpnSanction)
-- demand/profit multiplier for a city: strikes there (fade to 0 over their days) and world sanctions on all your cities
function A.CityMult(s, ci)
	if type(ci) == "table" then
		ci = IDX[ci]
	end
	local m = s.pol and s.pol.mil
	if not m or not m.strikes then
		return 1
	end
	local now, f = os.time(), 1
	for _, x in ipairs(m.strikes) do
		if x.city == ci and x.till > now then
			f *= 1 - x.dmg * (x.till - now) / (x.till - x.t)
		end
	end
	if m.sanc and (m.sanc.till or 0) > now then
		f *= 1 - (m.sanc.f or 0)
	end
	return math.max(0, f)
end
-- Air defence (web ADCFG/adCover/adRoll/adBuy/adChg): batteries over your cities (or sent abroad +20%), one interceptor charge per attempt.
A.AD = { max = 3, fee = 0.2, chg = { max = 50, cost = 5e9 }, order = { "pat", "thd", "gmd" }, s = {
	pat = { n = "Patriot battery", ic = "🛡", cost = 250e6, p = 0.35, k = { msl = true, clu = true } },
	thd = { n = "THAAD battery", ic = "🛰", cost = 2e9, p = 0.3, k = { nuke = true, hbomb = true, emp = true }, dev = true },
	gmd = { n = "GMD interceptor", ic = "🚀", cost = 8e9, p = 0.25, k = { icbm = true }, dev = true },
} }
function A.ADSt(s)
	local m = A.M(s)
	m.ad = m.ad or {}
	m.adc = math.clamp(m.adc or 0, 0, A.AD.chg.max)
	m.ads = m.ads or { n = 0, h = 0 }
	return m
end
-- web adMine: a city of the country you govern or control
local function adMine(s, c)
	local p = s.pol
	return c ~= nil and p ~= nil and (p.r or -1) >= 0 and p.c ~= nil and (c.country == p.c or (p.ctrl ~= nil and p.ctrl[c.country] ~= nil))
end
-- web adCover: chance your batteries over city ci shoot down weapon k (levels stack as independent rolls);
-- a Military-base Patriot Site adds 3% per level to Patriot batteries over your own cities (web mbaLv("pat"));
-- dev-only batteries (THAAD, GMD) roll only for the dev account (web adOk: !y.dev || devGod())
function A.ADCover(s, k, ci, dev)
	local p = s.pol
	if not p or (p.r or -1) < 0 or not p.c then
		return 0
	end
	local b = A.ADSt(s).ad[tostring(ci)]
	if not b then
		return 0
	end
	local q = 1
	for key, y in pairs(A.AD.s) do
		if y.k[k] and (b[key] or 0) > 0 and (not y.dev or dev == true or s.devp == true) then
			q *= (1 - y.p) ^ math.min(A.AD.max, b[key])
		end
	end
	if (b.pat or 0) > 0 and adMine(s, Data.Cities[tonumber(ci) or 0]) then
		local ok, Off = pcall(require, Shared:WaitForChild("Office"))
		q *= 1 - 0.03 * (ok and Off.BLv(s, "pat") or 0)
	end
	return 1 - q
end
-- web adRoll: one interceptor charge per attempt (none used when nothing covers the city)
function A.ADRoll(s, k, ci, rnd, dev)
	local pr = A.ADCover(s, k, ci, dev)
	if pr <= 0 then
		return false
	end
	local m = A.ADSt(s)
	if m.adc < 1 then
		return false
	end
	m.adc -= 1
	m.ads.n += 1
	local h = (rnd or math.random()) < pr
	if h then
		m.ads.h += 1
	end
	return h
end
-- web ironDome: dev account only, while on (s.dome ~= 0) every missile and WMD aimed at a city of the country the dev governs is stopped
function A.IronDome(s, ci, dev)
	local p, c = s.pol, Data.Cities[tonumber(ci) or 0]
	return (dev == true or s.devp == true) and s.dome ~= 0 and c ~= nil and p ~= nil and (p.r or -1) >= 0 and p.c ~= nil and c.country == p.c
end
-- web bunkIntercept: Iron Dome, then your batteries (adRoll), then the bunker's own air defence (BUNKCFG.ad, Level 2+, regular missiles only).
-- Returns "dome" | "ad" | "bunk" when the strike is shot down, nil when it lands.
-- web wpnLand / aimLand m.icpt: every interception is remembered for the globe ring (GlobeFx.NewIcpt); kept 60 s, at most 8
local function icpt(s, ci)
	local m = type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil
	if not m then
		return
	end
	local now = os.time()
	local l = {}
	for _, x in ipairs(type(m.icpt) == "table" and m.icpt or {}) do
		if type(x) == "table" and now - (tonumber(x.t) or 0) < 60 and #l < 7 then
			table.insert(l, x)
		end
	end
	A.icN = (A.icN or 0) + 1
	table.insert(l, { city = tonumber(ci), t = now, n = A.icN % 1000 })
	m.icpt = l
end
function A.Intercept(s, k, ci, dev, rnd)
	local by = A.Intercept0(s, k, ci, dev, rnd)
	if by then
		pcall(icpt, s, ci)
	end
	return by
end
function A.Intercept0(s, k, ci, dev, rnd)
	if A.IronDome(s, ci, dev) then
		return "dome"
	end
	local c = Data.Cities[tonumber(ci) or 0]
	local okD, Dp = pcall(require, Shared:WaitForChild("Deep"))
	if c and okD and Dp.ScyGuard then -- web scyGuard (parked God's Scythe, yours or another server's via the player directory)
		local okC, CM = pcall(require, Shared:WaitForChild("Commons"))
		if Dp.ScyGuard(c.country, s, nil, okC and CM.dir or nil) then
			return "scy"
		end
	end
	if A.ADRoll(s, k, ci, rnd, dev) then
		return "ad"
	end
	local ok, Deep = pcall(require, Shared:WaitForChild("Deep"))
	if ok and Deep.BunkAD(s) and Deep.BUNK.ad.k[k] and (rnd or math.random()) < Deep.BUNK.ad.p then
		return "bunk"
	end
	return nil
end
local function wpnLand(s, n, k, ci, log, sid, at)
	local m, p = A.M(s)
	local W, E = A.W[k], A.WC.ret.hit[k]
	if require(Shared:WaitForChild("Intel")).Foil(s, n, k, log) then
		return
	end
	local by = A.Intercept(s, k, ci, A.hourDev == true)
	if by then
		local t = ("🛡 %s intercepted over %s%s"):format(W.n, Data.Cities[ci].name, by == "dome" and " by Iron Dome" or by == "scy" and " by the God's Scythe" or "")
		logm(m, t)
		table.insert(log, "Government: " .. t)
		pcall(function() require(Shared:WaitForChild("Pulse")).Strike(s, k, n, ci, true, n .. " government", true) end) -- web sfPost (wave 7 shared feed)
		return
	end
	local now = at or os.time()
	local w = m.wars[n]
	for i = #m.strikes, 1, -1 do
		if m.strikes[i].city == ci and m.strikes[i].k == k then
			table.remove(m.strikes, i)
		end
	end
	table.insert(m.strikes, { city = ci, k = k, t = now, till = now + W.days * H, dmg = W.city * E.city, from = n, foe = true })
	pcall(function() require(Shared:WaitForChild("Pulse")).Strike(s, k, n, ci, false, n .. " government", true, now) end)
	wlStrike(s, k, ci)
	if w then
		w.front = math.max(0, w.front - E.front)
	end
	p.appr = math.max(0, (p.appr or 50) + E.appr)
	local c = Data.Cities[ci]
	if p.ctrl[c.country] then
		p.ctrl[c.country].loy = math.max(0, p.ctrl[c.country].loy + E.loy)
	end
	local t = ("%s %s struck %s with a %s%s, approval %d · businesses there are hit"):format(W.i, n, c.name, string.lower(W.n), w and (", front −" .. E.front) or "", E.appr)
	logm(m, t)
	table.insert(log, "Government: " .. t)	-- web wpnLand 7757 bunkPlayer(k,c,n,quiet,0): the strike hits you if you're in the city (Iron Dome for the server-verified
	-- developer, Air One evacuation, bunker survival inside Death.Hit). sid = the in-flight strike id (GovMove.Id) for the evac alert.
	require(Shared:WaitForChild("Death")).Hit(s, k, ci, n, false, A.hourDev == true, log, nil, now, sid)
end
-- A government used a WMD: the server sets A.OnWmd (the RPL rally, Market.RplGo); nil on the client and in tests. Never fails the strike.
function A.Wmd(by)
	if A.OnWmd then
		pcall(A.OnWmd, by)
	end
end
local function retal(s, n, w, log)
	local m, p = A.M(s)
	local C = A.WC.ret
	local now = os.time()
	if now < (w.rcd or 0) then
		return
	end
	local pw = w.enemyMax > 0 and w.enemyStr / w.enemyMax or 0
	if pw < C.minPow then
		return
	end
	local cs = {}
	for i, c in ipairs(Data.Cities) do
		if c.country == p.c or p.ctrl[c.country] then
			table.insert(cs, i)
		end
	end
	if #cs == 0 then
		return
	end
	local k
	if w.ic and w.enemyMax >= C.icbmMin and math.random() < C.odds.icbm * pw then
		k = "icbm"
	elseif w.nk and w.enemyMax >= C.nukeMin and math.random() < C.odds.nuke * pw then
		k = "nuke"
	elseif (w.wmd or w.weariness > 50) and math.random() < C.odds.gas * pw then
		k = "gas"
	elseif math.random() < C.odds.msl * pw then
		k = "msl"
	end
	if not k then
		return
	end
	w.rcd = now + C.cd[k] * H
	if k ~= "msl" then
		A.Wmd(n) -- web wmdStrike -> xrpBoomGo: an AI government used a WMD
	end
	local ci = cs[math.random(1, #cs)]
	local here = s.loc and tonumber(s.loc.city)
	if k == "icbm" and here and table.find(cs, here) and math.random() < C.aim then
		ci = here -- web: here && Math.random() < BUNKCFG.aim
	end
	-- web wpnRetal 7747: the strike is launched now and lands after BUNKCFG.warn s (+3 s per Military Base radar level); A.IncTick lands it.
	-- The warning is what the evacuation alert (Shared/GovMove.lua, web evAlert) and the bunker give you time for.
	local wn = (A.WARN[k] or 90) + 3 * blv(s, "rad")
	table.insert(m.inc, { n = n, k = k, city = ci, t = now, at = now + wn })
	while #m.inc > 20 do
		local d = table.remove(m.inc, 1)
		warn(("[Army.Retal] 20 strikes in flight: dropped %s %s at city %s"):format(tostring(d.n), tostring(d.k), tostring(d.city)))
	end
end
A.Retal = retal -- (tests)
A.WlStrike = function(s, k, ci) wlStrike(s, k, ci) end -- (Intel weapon tests)
A.WARN = { msl = 90, clu = 90, gas = 90, emp = 120, nuke = 120, hbomb = 150, icbm = 180 } -- web BUNKCFG.warn (seconds)
-- web polTick 7813: land the strikes whose time has come (every 5 s from GovMove.Tick). dev = server-verified developer.
function A.IncTick(s, log, now, dev)
	local p = s.pol
	local m = p and p.mil
	if type(m) ~= "table" or type(m.inc) ~= "table" or #m.inc == 0 then
		return 0
	end
	A.M(s)
	local due, keep = {}, {}
	for _, x in ipairs(m.inc) do
		if type(x) == "table" and A.W[x.k] and Data.Cities[tonumber(x.city) or 0] then
			table.insert((tonumber(x.at) or 0) <= now and due or keep, x)
		end
	end
	m.inc = keep
	A.hourDev = dev == true
	for _, x in ipairs(due) do
		-- each landing on its own: one error must not drop the others (they're already off m.inc)
		local ok, err = pcall(wpnLand, s, tostring(x.n), x.k, tonumber(x.city), log, tostring(x.city) .. ":" .. tostring(x.t), now)
		if not ok then
			warn("[Army.IncTick] landing failed: " .. tostring(err))
		end
		if s.dead then
			break
		end
	end
	return #due
end
-- every real hour
-- dev = server-verified developer (Economy.IsDev): Iron Dome / dev-only batteries on AI retaliation strikes (TODO wave5 low)
function A.Hour(s, log, dev)
	A.hourDev = dev == true
	local p = s.pol
	if not p or not p.mil then
		return
	end
	local m = A.M(s)
	local C = A.C
	local ld = lead(s)
	local now = os.time()
	for i = #m.wq, 1, -1 do
		if m.wq[i].done <= now then
			m.wpn[m.wq[i].k] += 1
			table.insert(log, ("%s %s ready in your arsenal"):format(A.W[m.wq[i].k].i, A.W[m.wq[i].k].n))
			table.remove(m.wq, i)
		end
	end
	for i = #m.strikes, 1, -1 do
		if m.strikes[i].till <= now then
			table.remove(m.strikes, i)
		end
	end
	if not ld and next(m.wars) then
		for n in pairs(m.wars) do
			A.EndWar(s, n, "white", log)
		end
		for _, o in pairs(m.occ) do
			o.resist = math.min(100, o.resist + 20)
		end
	end
	local upk = A.Upkeep(s)
	s.cash -= upk
	if s.cash < 0 and upk > 0 then
		m.morale = math.max(0, m.morale + C.moraleUnpaid)
		kill(s, m, C.desert)
		table.insert(log, "Army unpaid: morale falling, troops deserting")
	else
		m.morale += (C.moraleBase - m.morale) * 0.05
	end
	for i = #m.rep, 1, -1 do
		local r = m.rep[i]
		local v = math.min(r.left, r.per)
		s.cash -= v
		r.left -= v
		if r.left <= 1 then
			table.remove(m.rep, i)
		end
	end
	s.cash += A.OccIncome(s)
	local sup, nw = 0, 0
	local names = {}
	for n in pairs(m.wars) do
		table.insert(names, n)
	end
	for _, n in ipairs(names) do
		local w = m.wars[n]
		local sp = A.Supply(s, n)
		sup += sp
		nw += 1
		w.myMax = math.max(w.myMax or 0, A.Str(s, w.terrain))
		if not w.home then
			local ps = A.Str(s, w.terrain) * (0.4 + 0.6 * m.morale / 100) * (sp / 100) * (1 + (math.random() * 2 - 1) * C.battleNoise)
			local es = w.enemyStr * C.defBonus * (1 + (math.random() * 2 - 1) * C.battleNoise)
			local tot = ps + es
			if tot == 0 then
				tot = 1
			end
			local r = ps / tot
			local pace = A.Pace(s, w)
			local mv = (r - 0.5) * 2 * C.frontSwing * pace
			w.front = math.max(0, math.min(100, w.front + mv))
			local my = A.Str(s)
			if my == 0 then
				my = 1
			end
			kill(s, m, C.loss * (es / tot) * math.min(2, es / my))
			w.enemyStr = math.max(0, w.enemyStr - w.enemyStr * C.loss * 2 * r * pace) + w.enemyMax * C.enemyRegen
			m.morale = math.max(0, math.min(100, m.morale + (mv > 0 and C.moraleWin or C.moraleLose)))
			w.weariness = math.min(100, w.weariness + C.wearRate + (mv < 0 and 0.5 or 0))
			p.appr = math.max(0, (p.appr or 50) - C.wearAppr * w.weariness / 10)
			table.insert(w.battles, 1, { t = now, mv = math.floor(mv * 10 + 0.5) / 10, ps = math.floor(ps + 0.5), es = math.floor(es + 0.5) })
			while #w.battles > 5 do
				table.remove(w.battles)
			end
			if ld then
				retal(s, n, w, log)
			end
			if w.front >= 100 or w.enemyStr < w.enemyMax * 0.05 then
				A.EndWar(s, n, "win", log)
			elseif w.front <= 0 or A.Str(s) <= 0 then
				A.EndWar(s, n, "lose", log)
			end
		end
	end
	m.supply = nw > 0 and sup / nw or C.supplyBase
	A.AgHour(s, log)
	for n, o in pairs(m.occ) do
		local need = math.max(1, A.Scale(n) * 0.5)
		o.resist = math.max(0, math.min(100, o.resist + C.occDrift - C.occGar * 2 * math.min(1.5, (o.gar or 0) / need) + (ld and 0 or 0.5) + (math.random() - 0.5)))
		o.calm = o.resist < C.occCalm and (o.calm or 0) + 1 or 0
		pcall(function() -- web stOcc (story arc 3: occupation timer lines, narration only)
			require(Shared:WaitForChild("Bazaar")).StOcc(s, log, n, o, C.occDays * 24, A.OccLeft(s, n), m.occ)
		end)
		if o.calm >= C.occDays * 24 then
			m.occ[n] = nil
			p.ctrl[n] = { since = now, loy = C.occLoy }
			logm(m, n .. " has been integrated into your controlled countries")
			table.insert(log, "Government: " .. n .. " has been integrated into your controlled countries")
		elseif o.resist > C.occRevolt and math.random() < 0.12 then
			local g = o.gar or 0
			m.occ[n] = nil
			m.units.inf = math.max(0, m.units.inf - g)
			p.appr = math.max(0, (p.appr or 50) - 10)
			table.insert(log, "Government: Revolt! " .. n .. " threw off your occupation")
		end
	end
end
-- Military Intelligence missions (web MISCFG 8769, misSt, misTargets, misCost, misOdds, misRun 8770-8778). Needs the "milint" tool from the
-- presidential office shop (Pres.TOOLS). Targets: countries you are at war with, and the enemy of a side you fight for in a living war.
-- Success: recon +3 front, sabotage −12% of enemy max strength, airstrike +7 front (own wars); in joined wars sabotage/airstrike cut the
-- enemy's GDP 3%/5%. Failure: 2% of your troops and 1 approval. m.mis = {cd = {k = t}, log, ok, n}. Cooldowns are real minutes (web).
A.MIS = {
	t = {
		recon = { n = "Recon flight", i = "🛰️", cost = 0.25, base = 0.9, cd = 3, d = "Map enemy positions" },
		sab = { n = "Sabotage", i = "💣", cost = 0.6, base = 0.65, cd = 6, d = "Hit supply depots" },
		air = { n = "Precision airstrike", i = "✈️", cost = 1, base = 0.55, cd = 10, d = "Strike front-line targets" },
	},
	order = { "recon", "sab", "air" },
	k = 150000, loss = 0.02, appr = 1, keep = 12,
}
function A.MisOn(s)
	return type(s.poff) == "table" and type(s.poff.tools) == "table" and s.poff.tools.milint == 1
end
function A.MisSt(s)
	local m = A.M(s)
	local x = type(m.mis) == "table" and m.mis or {}
	m.mis = x
	x.cd = type(x.cd) == "table" and x.cd or {}
	x.log = type(x.log) == "table" and x.log or {}
	x.ok, x.n = tonumber(x.ok) or 0, tonumber(x.n) or 0
	return x
end
function A.MisTargets(s)
	local m, p = A.M(s)
	local out = {}
	for n, w in pairs(m.wars) do
		table.insert(out, { n = n, own = true, w = w })
	end
	table.sort(out, function(a, b)
		return a.n < b.n
	end)
	local pc = p and (p.r or -1) >= 0 and p.c
	if pc then
		for _, w in ipairs(type(s.wars) == "table" and s.wars or {}) do
			local sd = type(w) == "table" and type(w.al) == "table" and w.al[pc]
			if sd then
				local en = sd == "a" and w.b or w.a
				local dup = false
				for _, o in ipairs(out) do
					dup = dup or o.n == en
				end
				if en and not dup then
					table.insert(out, { n = en, own = false, w = w, fr = w[sd] })
				end
			end
		end
	end
	return out
end
function A.MisCost(k, n)
	return math.floor(A.MIS.k * A.MIS.t[k].cost * math.max(1, A.Scale(n)) + 0.5)
end
function A.MisOdds(s, k, n)
	local r = A.Str(s, A.Terrain(n)) / math.max(1, A.Enemy(n))
	local net = 0
	pcall(function()
		net = require(Shared:WaitForChild("Intel")).Net(s, n)
	end)
	return math.max(0.1, math.min(0.95, A.MIS.t[k].base * (0.6 + 0.4 * math.min(2, r)) + 0.02 * net))
end
function A.MisRun(s, k, n, rnd)
	rnd = rnd or math.random
	local T, x, now = A.MIS.t[k], A.MisSt(s), os.time()
	local tg
	for _, o in ipairs(A.MisTargets(s)) do
		if o.n == n then
			tg = o
		end
	end
	if not T or not tg then
		return false, "No target"
	end
	if not A.MisOn(s) then
		return false, "Buy Military Intelligence first"
	end
	if not lead(s) then
		return false, "Only a Leader can order missions"
	end
	if A.Str(s) <= 0 then
		return false, "Raise an army first"
	end
	if (x.cd[k] or 0) > now then
		return false, ("%s ready in %d min"):format(T.n, math.ceil((x.cd[k] - now) / 60))
	end
	local c = A.MisCost(k, n)
	if s.cash < c then
		return false, "Need " .. money(c)
	end
	s.cash -= c
	x.cd[k] = now + T.cd * 60
	x.n += 1
	local ok = rnd() < A.MisOdds(s, k, n)
	local res
	if ok then
		x.ok += 1
		if tg.own then
			local w = tg.w
			if k == "recon" then
				w.front = math.min(99, w.front + 3)
				res = "enemy positions mapped, front +3"
			elseif k == "sab" then
				local v = math.floor(w.enemyMax * 0.12 + 0.5)
				w.enemyStr = math.max(0, w.enemyStr - v)
				res = ("depots destroyed, enemy strength −%d"):format(v)
			else
				w.front = math.min(99, w.front + 7)
				res = "targets hit, front +7"
			end
		elseif k == "recon" then
			res = "intel shared with " .. tostring(tg.fr)
		else
			local f = k == "sab" and 0.03 or 0.05
			local d = require(Shared:WaitForChild("Diplomacy")).S(s)
			if d.gdp and d.gdp[n] then
				d.gdp[n] *= 1 - f
			end
			res = ("%s's war economy −%d%%"):format(n, math.floor(f * 100 + 0.5))
		end
	else
		kill(s, A.M(s), A.MIS.loss)
		s.pol.appr = math.max(0, (s.pol.appr or 50) - A.MIS.appr)
		res = ("mission failed: troops lost, approval −%d"):format(A.MIS.appr)
	end
	table.insert(x.log, 1, { t = now, k = k, n = n, ok = ok and 1 or 0, c = c, res = res })
	while #x.log > A.MIS.keep do
		table.remove(x.log)
	end
	logm(A.M(s), ("%s on %s: %s"):format(T.n, n, res))
	return true, (ok and "✅ " or "❌ ") .. ("%s on %s: %s"):format(T.n, n, res)
end
function A.Act(s, a, x, y, city, hasRocketry, isDev)
	local m, p = A.M(s)
	local C = A.C
	local now = os.time()
	local ld = lead(s)
	if a == "mis" then
		return A.MisRun(s, x, y)
	end
	if a == "rec" or a == "dis" then
		local U = C.units[x]
		if not U then
			return false, "Pick a unit"
		end
		local q = math.floor(tonumber(y) or 0)
		q = q > 0 and math.min(q, 9999) or C.batch
		if a == "dis" then
			local n = math.min(q, m.units[x] - (x == "inf" and A.Gar(s) or 0))
			if n <= 0 then
				return false, "No free troops to disband"
			end
			m.units[x] -= n
			return true, ("Disbanded %d %s"):format(n, U.n)
		end
		if not ld then
			return false, "Only a Leader can raise an army"
		end
		if not atHome(s, city) then
			return false, ("Recruit from %s or a country you own"):format(p.c or "your country")
		end
		local c = math.floor(U.cost * q * (1 - pfx(s, "cost")) + 0.5) -- web milBatchCost: −presFx cost
		if s.cash < c then
			return false, ("%d %s cost %s"):format(q, U.n, money(c))
		end
		s.cash -= c
		m.units[x] += q
		return true, ("+%d %s"):format(q, U.n)
	elseif a == "declare" then
		local n = x
		if not ld then
			return false, "Only a Leader can declare war"
		end
		if not CC[n] or n == p.c or p.ctrl[n] or m.occ[n] or m.wars[n] then
			return false, "You can't declare war on " .. tostring(n)
		end
		local k = 0
		for _ in pairs(m.wars) do
			k += 1
		end
		if k >= C.maxWars then
			return false, ("At most %d wars at once"):format(C.maxWars)
		end
		if not isDev and now < m.cd then
			return false, ("War cooldown: %d min"):format(math.ceil((m.cd - now) / 60))
		end
		if A.Str(s) <= 0 then
			return false, "Recruit an army first"
		end
		local c = math.floor(A.AnnexCost(s, n) * C.warMob + 0.5)
		if s.cash < c then
			return false, "Mobilisation costs " .. money(c)
		end
		s.cash -= c
		m.cd = isDev and 0 or now + C.warCd * H * (1 - pfx(s, "cd"))
		p.appr = math.max(0, (p.appr or 50) + C.warAppr)
		local e = A.Enemy(n)
		m.wars[n] = { since = now, front = C.frontStart, enemyStr = e, enemyMax = e, terrain = A.Terrain(n), weariness = 0, battles = {}, pcd = 0 }
		logm(m, "You declared war on " .. n)
		return true, ("You declared war on %s. ⚠ %s will strike back with cruise missiles"):format(n, n)
	elseif a == "peace" then
		local w = m.wars[x]
		if not w then
			return false, "No war"
		end
		if now < w.pcd then
			return false, ("They won't talk yet: %d min"):format(math.ceil((w.pcd - now) / 60))
		end
		w.pcd = now + C.peaceCd * H * (1 - pfx(s, "cd"))
		local ch = A.PEACE.lo + math.random() * (A.PEACE.hi - A.PEACE.lo)
		if math.random() < ch then
			local log = {}
			A.EndWar(s, x, w.front >= 65 and "theyPay" or w.front <= 35 and "wePay" or "white", log)
			return true, log[1]:gsub("^Government: ", "")
		end
		return false, ("%s rejected peace (%d%%)"):format(x, math.floor(ch * 100 + 0.5))
	elseif a == "home" then
		local w = m.wars[x]
		if not w then
			return false, "No war"
		end
		w.home = not w.home
		return true, w.home and ("🏠 Troops are coming home from %s. The front holds until you send them back"):format(x) or ("🪖 Troops sent back to " .. x)
	elseif a == "rf" then
		local w = m.wars[x]
		if not w then
			return false, "No war"
		end
		if not ld then
			return false, "Only a Leader can send troops"
		end
		if (w.rf or 0) >= A.PACE.rfMax then
			return false, "Already sent the most reinforcements to " .. x
		end
		local cost = C.units.inf.cost * A.PACE.rfN
		if s.cash < cost then
			return false, ("Sending %d troops costs %s"):format(A.PACE.rfN, money(cost))
		end
		s.cash -= cost
		m.units.inf += A.PACE.rfN
		w.rf = (w.rf or 0) + 1
		w.myMax = math.max(w.myMax or 0, A.Str(s, w.terrain))
		return true, ("🪖 %d troops sent to %s · war pace +%d%%"):format(A.PACE.rfN, x, math.floor(A.PACE.rfMult * w.rf * 100 + 0.5))
	elseif a == "gar" then
		local o = m.occ[x]
		if not o then
			return false, "Not occupied"
		end
		local d = tonumber(y) or 1
		if d > 0 and m.units.inf - A.Gar(s) < C.batch then
			return false, "Not enough free infantry"
		end
		o.gar = math.max(0, (o.gar or 0) + d * C.batch)
		return true, ("Garrison in %s: %d infantry"):format(x, o.gar)
	elseif a == "abandon" then
		if m.occ[x] then
			m.occ[x] = nil
			return true, "You withdrew from " .. x
		end
		return false, "Not occupied"
	elseif a == "build" or a == "buildn" then
		-- web wpnBuild / wpnBuildN: n = 1-99 (server clamps); the whole batch is checked and paid in one step, so it
		-- builds as many as the queue and cash allow (web stops at the first one that fails) and says where it stopped
		local W = A.W[x]
		if not W then
			return false, "Pick a weapon"
		end
		if not ld then
			return false, "Only a Leader can build weapons"
		end
		if require(Shared:WaitForChild("Intel")).NLCK[x] and require(Shared:WaitForChild("Intel")).NlcNeed(s, isDev) then
			return false, require(Shared:WaitForChild("Intel")).NlcNeed(s, isDev)
		end
		if m.units.air < W.air or (W.tech and not hasRocketry) then
			return false, ("%s needs %s"):format(W.n, W.need)
		end
		local want = a == "buildn" and math.floor(tonumber(y) or 1) or 1
		if want ~= want then
			want = 1
		end
		want = math.clamp(want, 1, A.BUILDN)
		local got, why = want, nil
		if not isDev and not A.WC.free[x] then
			local q = 0
			for _, e in ipairs(m.wq) do
				if not A.WC.free[e.k] then
					q += 1
				end
			end
			local room = math.max(0, A.WC.queue - q)
			if room < got then
				got, why = room, ("At most %d nukes/ICBMs in production"):format(A.WC.queue)
			end
		end
		local wcost = math.floor(W.cost * require(Shared:WaitForChild("Council")).Arms(s) + 0.5)
		local afford = wcost > 0 and math.floor(math.max(0, s.cash) / wcost) or got
		if afford < got then
			got, why = afford, ("%s costs %s%s"):format(W.n, money(wcost), wcost > W.cost and " (World Council arms embargo)" or "")
		end
		if got < 1 then
			return false, why
		end
		s.cash -= wcost * got
		local stop = got < want and why and (" · stopped at %d of %d: %s"):format(got, want, why) or ""
		local what = got > 1 and ("%d × %s"):format(got, W.n) or W.n
		if isDev then
			m.wpn[x] += got
			return true, what .. " ready in your arsenal (developer: instant build)" .. stop
		end
		local bt = W.build * H * (1 - 0.04 * blv(s, "air"))
		for _ = 1, got do
			table.insert(m.wq, { k = x, done = now + bt })
		end
		return true, ("%s in production · ready in %d min%s"):format(what, math.ceil(bt / 60), stop)
	elseif a == "disall" then
		-- web milDisbandAll: every free unit goes; infantry on garrison duty (occupied and allied countries) stays
		local g, n = A.Gar(s), 0
		for _, k in ipairs(A.ORDER) do
			local d = math.max(0, (m.units[k] or 0) - (k == "inf" and g or 0))
			m.units[k] -= d
			n += d
		end
		if n <= 0 then
			return false, "No free troops to disband"
		end
		return true, ("Disbanded %d units. Upkeep is now %s/hr"):format(n, money(A.Upkeep(s)))
	elseif a == "agsend" then
		-- web agSend: a Leader stations infantry with an ally, one batch (5) at a time, at most 50 per ally
		if not ld then
			return false, "Only a Leader can move garrisons"
		end
		if type(x) ~= "string" then
			return false, "Pick an ally"
		end
		local B = C.batch
		if (tonumber(y) or 0) > 0 then
			if not allies(s)[x] then
				return false, x .. " is not your ally"
			end
			if m.units.inf - A.Gar(s) < B then
				return false, "Not enough free infantry"
			end
			if (m.agar[x] or 0) + B > A.AG.max then
				return false, ("At most %d infantry per ally"):format(A.AG.max)
			end
			m.agar[x] = (m.agar[x] or 0) + B
			if m.agar[x] == B then
				logm(m, "🛡 Garrison sent to " .. x)
			end
			return true, ("🛡 %d infantry now stationed in %s"):format(m.agar[x], x)
		end
		if not m.agar[x] then
			return false, "No garrison in " .. x
		end
		m.agar[x] = math.max(0, m.agar[x] - B)
		if m.agar[x] <= 0 then
			return true, agHome(m, x, nil, nil)
		end
		return true, ("%d infantry stationed in %s"):format(m.agar[x], x)
	elseif a == "aghome" then
		if type(x) ~= "string" or m.agar[x] == nil then
			return false, "No garrison there"
		end
		return true, agHome(m, x, nil, nil)
	elseif a == "barrage" then
		-- web wpnBarrage: up to 30 regular missiles at one city, each a normal missile strike; stops when the war ends
		local ci = tonumber(y) or tonumber(x)
		local c = ci and Data.Cities[ci]
		if not c then
			return false, "Pick a target"
		end
		if not ld then
			return false, "Only a Leader can order strikes"
		end
		-- web wpnBarrage + wmdPeaceOk: a peacetime barrage at a country you don't own, control or occupy (each missile is a
		-- peacetime strike: sanctions and approval costs per missile); at war it stops when the war ends
		local pz = not m.wars[c.country]
		if pz and (c.country == p.c or (p.ctrl and p.ctrl[c.country]) or (m.occ and m.occ[c.country])) then
			return false, "You can't strike " .. c.country
		end
		local n = math.min(A.BARRAGE.n, m.wpn.msl or 0)
		if n < 2 then
			return false, "A barrage needs at least 2 missiles in stock"
		end
		if A.PreFire and not A.go then
			local wait = A.PreFire(s, "msl", ci, isDev, now, n, false, true)
			if wait then
				return true, wait
			end
		end
		local w = m.wars[c.country] or { enemyStr = 0, front = 0 }
		local e0, f0, fired, last = w.enemyStr, w.front, 0, nil
		local g0 = A.go
		A.go = true
		for _ = 1, n do
			if not ((m.wpn.msl or 0) > 0 and (pz or m.wars[c.country])) then
				break
			end
			local ok, msg = A.Act(s, "fire", "msl", ci, city, hasRocketry, isDev)
			if not ok then
				break
			end
			fired += 1
			last = msg
		end
		A.go = g0
		if fired == 0 then
			return false, "No missiles fired"
		end
		local t = ("🎆 Missile barrage: %d missiles launched at %s"):format(fired, c.name)
		if not pz and m.wars[c.country] then
			t ..= (": enemy −%d, front +%s"):format(math.floor(e0 - w.enemyStr + 0.5), tostring(math.floor((w.front - f0) * 10 + 0.5) / 10))
		elseif last then
			t ..= " · " .. last
		end
		return true, t
	elseif a == "adbuy" then
		local y, ci = A.AD.s[x], tonumber(y)
		local c = ci and Data.Cities[ci]
		if not y or not c or (y.dev and not isDev) then
			return false, "Pick a system and a city"
		end
		if not ld then
			return false, "Only a Leader can order air defence"
		end
		local mine = c.country == p.c or (p.ctrl and p.ctrl[c.country])
		local cost = math.floor(y.cost * (mine and 1 or 1 + A.AD.fee))
		local am = A.ADSt(s)
		local b = am.ad[tostring(ci)] or {}
		if (b[x] or 0) >= A.AD.max then
			return false, c.name .. " already has the maximum " .. y.n .. " level"
		end
		if s.cash < cost then
			return false, ("A %s costs $%s"):format(y.n, string.format("%.0f", cost))
		end
		s.cash -= cost
		b[x] = (b[x] or 0) + 1
		am.ad[tostring(ci)] = b
		return true, ("%s %s deployed over %s (level %d)"):format(y.ic, y.n, c.name, b[x])
	elseif a == "adchg" then
		if not ld then
			return false, "Only a Leader can order interceptors"
		end
		local am = A.ADSt(s)
		local qx = math.floor(tonumber(x) or 1)
		if qx ~= qx then
			qx = 1
		end
		local q = math.min(qx, A.AD.chg.max - am.adc, math.floor(s.cash / A.AD.chg.cost))
		if A.AD.chg.max - am.adc <= 0 then
			return false, "Interceptor stock is full (" .. A.AD.chg.max .. ")"
		end
		if q < 1 then
			return false, "One interceptor charge costs $5B"
		end
		s.cash -= q * A.AD.chg.cost
		am.adc += q
		return true, ("🚀 %d interceptor charges bought (%d/%d)"):format(q, am.adc, A.AD.chg.max)
	elseif a == "fire" then
		local W = A.W[x]
		local ci = tonumber(y)
		local c = ci and Data.Cities[ci]
		if not W or not c then
			return false, "Pick a weapon and a target"
		end
		if not ld then
			return false, "Only a Leader can order strikes"
		end
		if require(Shared:WaitForChild("Intel")).NLCK[x] and require(Shared:WaitForChild("Intel")).NlcNeed(s, isDev) then
			return false, require(Shared:WaitForChild("Intel")).NlcNeed(s, isDev)
		end
		local WC = require(Shared:WaitForChild("Council"))
		if WC.NUKES[x] and WC.On(s, "nuke") then
			return false, "☢ The World Council's nuclear ban is in force this season"
		end
		-- web wpnFire 7664: a nuke, H-bomb or ICBM on the city you stand in (outside your bunker) needs sure (city = 1 here)
		local Death = require(Shared:WaitForChild("Death"))
		local bk = type(s.bunk) == "table" and s.bunk
		if (x == "icbm" or x == "nuke" or x == "hbomb") and Death.Present(s, ci) and not (bk and bk.inb and bk.city == ci and (bk.lv or 0) > 0) and city ~= 1 then
			return false, ("You are in %s: a %s here would kill you"):format(c.name, string.lower(W.n)), "sure"
		end
		local okD, Dp = pcall(require, Shared:WaitForChild("Deep"))
		local okC, CM = pcall(require, Shared:WaitForChild("Commons"))
		if okD and Dp.ScyGuard and Dp.ScyGuard(c.country, s, nil, okC and CM.dir or nil) then -- web wpnFire 7665
			return false, ("🛰 The God's Scythe is parked over %s: strikes there are blocked"):format(c.country)
		end
		-- web wmdPeaceOk 7661: a strike on a country you're not at war with (not yours, not one you control or occupy) uses a
		-- throwaway war record (front 0, peace): damage, sanctions, approval and loyalty costs apply, no war starts
		local w = m.wars[c.country]
		if not w and (c.country == p.c or (p.ctrl and p.ctrl[c.country]) or (m.occ and m.occ[c.country])) then
			return false, x == "msl" and ("You're not at war with " .. c.country) or ("You can't strike " .. c.country)
		end
		if not w then
			local e = A.Enemy(c.country)
			w = { front = 0, enemyStr = e, enemyMax = e, weariness = 0, peace = true }
		end
		if m.wpn[x] < 1 then
			return false, ("No %s in stock"):format(string.lower(W.n))
		end
		-- wave 7 (Shared/Commons.lua): web lnStart (30 s countdown on a country another player governs) and adPeer (their batteries)
		if A.PreFire then
			local wait, pd = A.PreFire(s, x, ci, isDev, now, 1, A.go)
			if wait then
				return true, wait
			end
			if pd then
				m.wpn[x] -= 1
				pcall(function() require(Shared:WaitForChild("Pulse")).Strike(s, x, p.c, ci, true, nil, false, now, pd.u) end)
				local t = ("🛡 Your %s was shot down over %s by %s's air defence"):format(string.lower(W.n), c.name, tostring(pd.n))
				logm(m, t)
				return true, t
			end
		end
		m.wpn[x] -= 1
		if x == "msl" and w.peace then
			sanction(m, "msl")
			if not isDev then
				p.appr = math.max(0, (p.appr or 50) - 2)
			end
		end
		if x ~= "msl" then
			w.wmd = true
			if x == "nuke" or x == "hbomb" or x == "icbm" then
				w.nk = true
			end
			if x == "icbm" then
				w.ic = true -- web: they may fire an ICBM back only after you fired one at them
			end
			sanction(m, x)
			A.Wmd(p.c) -- web wpnFire -> xrpBoomGo
		end
		local kl = math.max(0, math.min(w.enemyMax * W.enemy, w.enemyStr - w.enemyMax * A.WC.strFloor))
		local f0 = w.front
		w.enemyStr = math.max(0, w.enemyStr - kl)
		w.front = math.max(f0, math.min((x == "nuke" or x == "hbomb" or x == "icbm") and A.WC.nukeCap or A.WC.frontCap, f0 + W.front))
		local push = math.floor((w.front - f0) * 10 + 0.5) / 10
		w.weariness = math.min(100, w.weariness + W.wear)
		if not isDev then
			p.appr = math.max(0, math.min(95, (p.appr or 50) + W.appr))
			for _, cx in pairs(p.ctrl) do
				cx.loy = math.max(0, cx.loy + W.loy)
			end
			for _, o in pairs(m.occ) do
				o.resist = math.min(100, o.resist + W.resist)
			end
		end
		for i = #m.strikes, 1, -1 do
			if m.strikes[i].city == ci and m.strikes[i].k == x then
				table.remove(m.strikes, i)
			end
		end
		table.insert(m.strikes, { city = ci, k = x, t = now, till = now + W.days * H, dmg = W.city * A.WC.ownHit, from = p.c })
		pcall(function() require(Shared:WaitForChild("Pulse")).Strike(s, x, p.c, ci, false, nil, false, now) end) -- web sfPost
		wlStrike(s, x, ci)
		local t = ("%s %s hit %s, %s: enemy −%d, front +%s%s"):format(W.i, W.n, c.name, c.country, math.floor(kl + 0.5), tostring(push), (W.appr ~= 0 and not isDev) and (", approval " .. W.appr) or "")
		logm(m, t)
		-- web: a nuke, H-bomb or ICBM that takes the front to WPNCFG.nukeCap wins the war (Roblox checked 100, which a strike never reaches)
		if not w.peace and m.wars[c.country] and (x == "nuke" or x == "hbomb" or x == "icbm") and w.front >= A.WC.nukeCap then
			local log = {}
			A.EndWar(s, c.country, "win", log)
			if log[1] then
				t ..= " · " .. log[1]:gsub("^Government: ", "")
			end
		end
		-- web bunkPlayer(k, c, p.c, 0, 1): your own strike on the city you stand in hits you too
		local hl = {}
		Death.Hit(s, x, ci, p.c, true, isDev, hl, nil, now)
		if hl[1] then
			t ..= " · " .. hl[1]:gsub("^Government: ", "")
		end
		return true, t
	end
	return false, "Unknown action"
end
return A

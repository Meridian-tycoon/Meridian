-- World diplomacy (web DIPCFG, dip, dipGrow, dipPower, ALLYCFG, sidePower, allyDay, warJoin, PEACE, peaceOffer, peaceAiDay, peaceEnd,
-- EMBCFG, embOn, embMult). Runs once per game day (one real hour), after War.Hour.
-- s.dip = {day, gdp, ph, phc, gr, pcd (truce until day by pair), news}; wars in s.wars get w.al = {country = "a"|"b"};
-- embargoes live in s.gov[country].emb = {[target] = time}; your country's embargoes are set by you as Leader.
-- AI conquest and liberation (web dipConquer): s.dip.ruler[country] = conqueror, rsince, ccd. The player's own country is never taken this way.
-- Garrisons abroad (Army.lua s.pol.mil.agar): a war on a garrisoned ally pulls your army into its defence (web agDefend).
-- Living wars (War.WlDay, web wlDay): level 3+ wars have troops per side, a daily battle for the city nearest the front, captured
-- cities (handed back below level 3 or at peace) and a moving front; shown in the GovApps Diplomacy window.
-- Surprise invasion of the country you govern (web DIPCFG, dipInvade, dipInvDay, dipRally, dipFall): s.dip.inv = {by, n, w, day, stage,
-- prog, rcd, fort, sd, atk, def}; a 3-day warning, then a daily front 0-100 (you lose the country at 100). A collapse of your own side
-- in a living war (War.WlDay) starts it too. Rally once a day (GovApps Red Phone via Pres.Act "rally"); orders and budget fortify it.
-- Not ported: the occupation income cut (web dipMult) and the bunker hint toast,
-- shared online world wars, wjoin and the World War are in Shared/WWar.lua, cabinets in Shared/Cabinet.lua; troop march animations are not ported.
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
	if type(d.inv) ~= "table" then
		d.inv = nil
	end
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
	local v = d.gdp[n] * (0.75 + gov(s, n).appr / 200)
	for m, r in pairs(d.ruler or {}) do
		if r == n and d.gdp[m] then
			v += 0.8 * d.gdp[m]
		end
	end
	return v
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
	local r = C.g0 + (g.appr - 50) / 50 * C.apprG + (2 - (g.laws.tax or 2)) * C.taxG + C.warG * warLvl(s, n) - math.log(d.gdp[n] / base) * C.revert + ((d.ruler or {})[n] and D.CONQ.ruledG or 0)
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
-- web DIPCFG invasion fields
D.INV = { rivInvP = 0.03, warn = 3, start = 30, swing = 8, mom = 0.5, rally = 20, fort = 10, fortMax = 40, rallyCost = 0.5, stall = 40, truce = 25, repelAppr = 8, home = 0.5, levy = 0.05 }
D.CONQ = { ruledG = -0.0005, t4 = 6, ratio = 1.5, conqP = 0.03, conqMax = 0.12, conqCd = 8, ruledFrac = 0.25, libAfter = 20, libP = 0.02, win = 6, lose = 6 }
-- a wins the war outright: b is ruled by a until it breaks free
local function conquer(s, w, a, b, log)
	local d = D.S(s)
	local me = pc(s)
	if me and w.al and w.al[me] and s.pol then
		local won = w[w.al[me]] == a
		s.pol.appr = math.clamp((s.pol.appr or 50) + (won and D.CONQ.win or -D.CONQ.lose), 0, 95)
		table.insert(log, won and ("Victory: %s, backed by your troops, conquers %s. Approval +%d"):format(a, b, D.CONQ.win) or ("Defeat: %s, the side you backed, falls to %s. Approval −%d"):format(b, a, D.CONQ.lose))
	end
	d.ruler[b], d.rsince[b], d.ccd = a, d.day, d.day + D.CONQ.conqCd
	for _, x in ipairs(s.wars or {}) do
		if x.a == b or x.b == b then
			x.l = 0
		end
	end
	d.gdp[b] *= 0.8
	d.ph[b] = { g = -0.001, left = 10 }
	d.phc[b] = nil
	gov(s, b).appr = 35
	for m, r in pairs(d.ruler) do
		if r == b then
			d.ruler[m] = nil
		end
	end
	say(s, ("🏳 %s surrenders: %s now rules %s"):format(b, a, b), log, true)
	if a ~= me then -- web stConq (story arc 3, narration only)
		pcall(function()
			require(Shared:WaitForChild("Bazaar")).StConq(s, log, a, b, me)
		end)
	end
end
-- web warSide: "a" or "b" for country n in war w
local function side(w, n)
	return w.a == n and "a" or w.b == n and "b" or (w.al and w.al[n]) or nil
end
-- web dipInvade: an AI rival masses troops on the border of the country you govern; the attack comes after DIPCFG.warn days
function D.Invade(s, w, by, log)
	local d = D.S(s)
	local n = pc(s)
	if not n or d.inv or not w or n == by then
		return false
	end
	d.inv = { by = by, n = n, w = w.id, day = d.day, stage = 1, prog = 0, rcd = 0, fort = 0 }
	w.inv = 1
	local t = ("WARNING: %s masses troops on %s's border. Invasion in %d days: fund talks, rally defences, build an army"):format(by, n, D.INV.warn)
	say(s, t, log, true)
	-- web dipInvade 5510: bunker hint
	local lv = type(s.bunk) == "table" and tonumber(s.bunk.lv) or 0
	table.insert(log, ("⚠ War is coming to %s: %s"):format(n, lv > 0 and "know the way to your bunker" or "consider building a bunker (Gov › Bunker)"))
	return true
end
-- web dipFall: the invader takes your country. Cash levy, the country is ruled by the invader, you lose office (not the dev account).
-- Runs once: d.inv is cleared before anything else, and dipInvDay stops for a ruled country.
function D.Fall(s, by, log)
	local d = D.S(s)
	local inv = d.inv
	local p = s.pol
	if not inv or not p then
		return 0
	end
	local n = inv.n
	local Office = require(Shared:WaitForChild("Office"))
	local O = Office.O[p.r]
	local o = O and O.n or "office holder"
	local lv = math.floor(math.max(0, tonumber(s.cash) or 0) * D.INV.levy + 0.5)
	d.inv = nil
	s.cash -= lv
	local w = nil
	for _, x in ipairs(s.wars or {}) do
		if x.id == inv.w then
			w = x
		end
	end
	if w then
		w.inv = nil
	end
	conquer(s, w or { a = by, b = n }, by, n, log)
	local lost = Office.Fall(s)
	table.insert(log, ("Government: %s occupies %s! %s. Occupation levy %s; your businesses stay but earn %d%% less until it is liberated"):format(by, n, lost and ("You lose office as " .. o) or ("You stay on as " .. o), money(lv), math.floor((1 - D.OCC) * 100 + 0.5)))
	return lv
end
-- web dipInvDay: one game day of the invasion of your country (called from D.Day after the living wars).
function D.InvDay(s, d, log)
	local C, inv, p = D.INV, d.inv, s.pol
	if not inv then
		return
	end
	if type(inv) ~= "table" then
		d.inv = nil
		return
	end
	local w = nil
	for _, x in ipairs(s.wars or {}) do
		if x.id == inv.w then
			w = x
		end
	end
	if not ((tonumber(inv.day) or -1) >= 0) then
		inv.day = d.day
	end
	if inv.stage == 2 and not ((tonumber(inv.sd) or -1) >= 0) then
		inv.sd = d.day
	end
	if inv.stage == 2 and not ((tonumber(inv.prog) or -1) >= 0) then
		inv.prog = C.start
	end
	d.ruler = d.ruler or {}
	if not p or pc(s) ~= inv.n or d.ruler[inv.n] or d.ruler[inv.by] then
		if w then
			w.inv = nil
		end
		d.inv = nil
		return
	end
	if not w or (w.l or 0) < 3 then
		if w then
			w.inv = nil
		end
		d.inv = nil
		d.pcd[key(inv.n, inv.by)] = d.day + C.truce
		say(s, ("%s stands down: the invasion of %s is called off"):format(inv.by, inv.n), log, true)
		return
	end
	w.l = math.max(w.l, 3)
	if inv.stage ~= 2 then
		if d.day - inv.day >= C.warn then
			inv.stage, inv.sd = 2, d.day
			inv.prog = math.max(5, C.start - (tonumber(inv.fort) or 0))
			w.l = 4
			say(s, ("%s invades %s! Hold the front"):format(inv.by, inv.n), log, true)
		end
		return
	end
	local Army = require(Shared:WaitForChild("Army"))
	local sb, sn = side(w, inv.by), side(w, inv.n)
	local ratio = math.max(1, math.min(2.5, (sb and D.SidePower(s, w, sb) or 1) / math.max(1, sn and D.SidePower(s, w, sn) or 1)))
	local atk = Army.Enemy(inv.by) * ratio
	local m = p.mil
	local army, det = 0, 1
	if type(m) == "table" and type(m.units) == "table" then
		army = Army.Str(s, Army.Terrain(inv.n)) * (0.4 + 0.6 * (tonumber(m.morale) or 0) / 100) * ((s.cash or 0) < 0 and 0.5 or 1)
		local wp = type(m.wpn) == "table" and m.wpn or {}
		det = 1 + 0.15 * ((wp.nuke or 0) + (wp.icbm or 0))
	end
	local def = army * det * Army.C.defBonus + Army.Enemy(inv.n) * C.home
	local mv = math.max(-1, math.min(1, (atk - def) / math.max(atk, def, 1))) * C.swing + C.mom
	inv.prog = math.max(0, math.min(100, inv.prog + mv))
	inv.atk, inv.def = math.floor(atk + 0.5), math.floor(def + 0.5)
	if army > 0 then
		Army.Kill(s, 0.01) -- fighting costs troops
	end
	if inv.prog >= 100 then
		D.Fall(s, inv.by, log)
		return
	end
	if inv.prog <= 0 then
		w.inv, w.l, d.inv = nil, 2, nil
		d.pcd[key(inv.n, inv.by)] = d.day + C.truce
		p.appr = math.min(95, (p.appr or 0) + C.repelAppr)
		say(s, ("You repelled %s's invasion of %s! Approval +%d"):format(inv.by, inv.n, C.repelAppr), log, true)
		return
	end
	if d.day - inv.sd >= C.stall then
		w.inv, w.l, d.inv = nil, 3, nil
		w.tr = nil -- Roblox: the living war starts over with fresh troops on both sides (a collapsed side would re-trigger the invasion at once)
		d.pcd[key(inv.n, inv.by)] = d.day + C.truce
		say(s, ("The invasion of %s stalls; %s falls back to border clashes"):format(inv.n, inv.by), log, true)
	end
end
-- web dipRally: once a game day, pay half a talks fund: before the attack +10 fortification (max 40), after it the front −20 (min 1)
function D.Rally(s)
	local d = D.S(s)
	local inv = d.inv
	if not inv or pc(s) ~= inv.n then
		return false, "No invasion to defend against"
	end
	local w = nil
	for _, x in ipairs(s.wars or {}) do
		if x.id == inv.w then
			w = x
		end
	end
	if not w then
		return false, "That war is over"
	end
	if d.day < (tonumber(inv.rcd) or 0) then
		return false, "Defences already rallied today"
	end
	local War = require(Shared:WaitForChild("War"))
	local c = math.floor(War.Cost(w) * D.INV.rallyCost + 0.5)
	if (s.cash or 0) < c then
		return false, "Need " .. money(c)
	end
	s.cash -= c
	inv.rcd = d.day + 1
	if inv.stage ~= 2 then
		inv.fort = math.min(D.INV.fortMax, (tonumber(inv.fort) or 0) + D.INV.fort)
		return true, "Defences strengthened before the attack"
	end
	inv.prog = math.max(1, inv.prog - D.INV.rally)
	return true, "Defences rallied: front pushed back"
end
-- one game day (every real hour)
function D.Day(s, log)
	local d = D.S(s)
	d.day += 1
	d.ruler = d.ruler or {}
	d.rsince = d.rsince or {}
	d.ccd = d.ccd or 0
	do
		local me, p = pc(s), s.pol
		local nr = 0
		for n, by in pairs(d.ruler) do
			nr += 1
			if not (CC[n] and CC[by]) or by == n or d.ruler[by] == n then
				d.ruler[n] = nil
			elseif p and ((p.ctrl and p.ctrl[n]) or (p.mil and p.mil.occ and p.mil.occ[n])) then
				d.ruler[n] = nil
				say(s, ("You free %s from %s"):format(n, by), log, true)
			elseif d.day - (d.rsince[n] or d.day) >= D.CONQ.libAfter and math.random() < D.CONQ.libP + (warLvl(s, by) >= 3 and 0.03 or 0) + (gov(s, by).appr < 40 and 0.02 or 0) then
				d.ruler[n] = nil
				gov(s, n).appr = 55
				say(s, ("%s breaks free from %s and is independent again"):format(n, by), log, true)
				pcall(function() -- web stFree
					require(Shared:WaitForChild("Bazaar")).StFree(s, log, n, by)
				end)
			end
		end
		for _, w in ipairs(s.wars or {}) do
			if w.l >= 4 then
				w.t4 = (w.t4 or 0) + 1
			else
				w.t4 = nil
			end
			-- web dipDay: a rival at border clashes or war with your country may invade it (rare surprise, or a winning war)
			if me and (w.a == me or w.b == me) and not w.inv and not w.gid and not d.inv and not d.ruler[w.a] and not d.ruler[w.b] then
				local by = w.a == me and w.b or w.a
				if w.l >= 3 and d.day >= d.ccd and math.random() < D.INV.rivInvP then
					if D.Invade(s, w, by, log) then
						d.ccd = d.day + D.CONQ.conqCd
					end
				elseif w.l >= 4 and w.t4 >= D.CONQ.t4 and d.day >= d.ccd and nr < math.max(2, math.floor(#COUNTRIES * D.CONQ.ruledFrac)) and (d.pcd[key(w.a, w.b)] or 0) <= d.day then
					local sb, sm = w.a == by and "a" or "b", w.a == me and "a" or "b"
					local ratio = D.SidePower(s, w, sb) / math.max(1e-9, D.SidePower(s, w, sm))
					if ratio >= D.CONQ.ratio and math.random() < math.min(D.CONQ.conqMax, D.CONQ.conqP * (ratio - 0.5)) then
						if D.Invade(s, w, by, log) then
							d.ccd = d.day + D.CONQ.conqCd
						end
					end
				end
			end
			if w.l >= 4 and w.t4 >= D.CONQ.t4 and d.day >= d.ccd and w.a ~= me and w.b ~= me and not d.ruler[w.a] and not d.ruler[w.b] and nr < math.max(2, math.floor(#COUNTRIES * D.CONQ.ruledFrac)) then
				local pa, pb = D.SidePower(s, w, "a"), D.SidePower(s, w, "b")
				local a, b, ratio = w.a, w.b, pa / math.max(1e-9, pb)
				if ratio < 1 then
					a, b, ratio = w.b, w.a, 1 / math.max(1e-9, ratio)
				end
				if ratio >= D.CONQ.ratio and math.random() < math.min(D.CONQ.conqMax, D.CONQ.conqP * (ratio - 0.5)) then
					conquer(s, w, a, b, log)
					nr += 1
				end
			end
		end
	end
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
	-- web agDefend: someone attacks a country where you station a garrison (Army garrisons abroad): your army joins its defence
	do
		local agar = me and s.pol and s.pol.mil and type(s.pol.mil.agar) == "table" and s.pol.mil.agar or nil
		for n, g in pairs(agar or {}) do
			if (tonumber(g) or 0) > 0 then
				for _, w in ipairs(ws) do
					if w.l >= 3 and (w.a == n or w.b == n) and w.a ~= me and w.b ~= me and not w.inv and not (w.al and w.al[me]) then
						local sd = w.a == n and "a" or "b"
						local en = sd == "a" and w.b or w.a
						if en ~= me then
							w.al = w.al or {}
							w.al[me] = sd
							say(s, ("🛡 Your garrison in %s fights back against %s: your army joins the defence"):format(n, en), log, true)
						end
					end
				end
			end
		end
	end
	-- web paDefend: your army defends allied player governments' countries (Shared/Commons.lua, s.pal)
	pcall(function()
		require(Shared:WaitForChild("Commons")).PaDefend(s, ws, me, function(t)
			say(s, t, log, true)
		end)
	end)
	-- web wlDay: living wars (level 3+) fight a daily battle for a city, move the front, capture and hand back cities
	do
		local War = require(Shared:WaitForChild("War"))
		local ok, e = type(War.WlDay) ~= "function", nil
		if not ok then
			ok, e = pcall(War.WlDay, s, d, {
				say = function(t, imp)
					say(s, t, log, imp)
				end,
				-- web dipRel: your country, or one where you run businesses
				rel = function(w)
					if me and (w.a == me or w.b == me) then
						return true
					end
					for _, x in ipairs(s.shops or {}) do
						local c = Data.Cities[x.city]
						if c and (c.country == w.a or c.country == w.b) then
							return true
						end
					end
					return false
				end,
				conquer = function(w, a, b)
					conquer(s, w, a, b, log)
				end,
				st = function(w, n, c, k) -- web stBattle (story arc 3)
					pcall(function()
						require(Shared:WaitForChild("Bazaar")).StBattle(s, log, w, n, c, k)
					end)
				end,
				-- the side you govern collapsed: the winner invades your country (web dipConquer would hand it over at once)
				invade = function(w, by)
					if d.inv then
						return false
					end
					local started = D.Invade(s, w, by, log)
					if started then
						d.ccd = d.day + D.CONQ.conqCd
					end
					return started
				end,
				invading = function()
					return d.inv ~= nil
				end,
			})
		end
		if not ok then
			warn("wl", e)
		end
	end
	-- web dipDay -> wmdDay: AI governments using WMD on each other
	local okW, eW = pcall(D.WmdDay, s, log)
	if not okW then
		warn("wmd", eW)
	end
	-- AI peace deals
	for _, w in ipairs(ws) do
		-- web peaceAiDay: no AI peace in an invasion, or for a war where either side is ruled by a conqueror (d.ruler)
		if w.l >= 3 and not w.inv and w.a ~= me and w.b ~= me and not (d.ruler or {})[w.a] and not (d.ruler or {})[w.b] and math.random() <= D.PEACE.ai then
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
	-- web dipInvDay: the invasion of your country
	do
		local ok, e = pcall(D.InvDay, s, d, log)
		if not ok then
			warn("inv", e)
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
-- web dipMult (4851, DIPCFG.occMult): businesses in a country ruled by an AI conqueror earn 8% less until it is liberated
D.OCC = 0.92
-- AI governments using WMD on each other (web WMDCFG 4667, wmdMult 4669, wmdSide 4670, wmdStrike 4671, wmdDay 4680). Runs once per
-- game day from D.Day. s.wmd = {t = {days}, h = {country = {k, d, u, e, c, by}}}; per war es (days at war), wc, wn, pin (os.time, like
-- the war-funding pin). The hit country's businesses earn ×0.6 (gas) / ×0.35 (nuke), recovering linearly over eff days (D.WmdMult in War.Mult).
-- Roblox: no globe marker, banner or strike-feed post.
D.WMD = { nuke = { USA = true, China = true, UK = true, France = true, India = true }, minDays = 12, ramp = 30, gasP = 0.012, nukeP = 0.008, nukeDays = 30, wcd = 15, gcd = 4, capN = 2, capDays = 30,
	mult = { gas = 0.6, nuke = 0.35 }, eff = { gas = 10, nuke = 20 }, pin = 6, ceaseP = 0.15, apprHit = 15, apprAtt = 8, react = 2, maxWars = 11 }
function D.WmdMult(s, c)
	local W = type(s.wmd) == "table" and type(s.wmd.h) == "table" and s.wmd.h
	local h = W and c and W[c.country]
	local day = type(s.dip) == "table" and s.dip.day or 0
	if type(h) ~= "table" or not ((h.u or 0) > day) then
		return 1
	end
	local f = math.clamp((h.u - day) / math.max(1, h.e or 1), 0, 1)
	return 1 - (1 - (D.WMD.mult[h.k] or 1)) * f
end
local function wmdSide(s, w)
	local me, p = pc(s), s.pol or {}
	local m = p.mil or {}
	local function own(c)
		return c and (c == me or c == p.c or (p.ctrl and p.ctrl[c]) or (m.occ and m.occ[c]) or (m.wars and m.wars[c]))
	end
	return not own(w.a) and not own(w.b)
end
function D.WmdStrike(s, w, att, def, k, log)
	local C, d = D.WMD, D.S(s)
	local W = s.wmd
	local cs = {}
	for i, c in ipairs(Data.Cities) do
		if c.country == def then
			table.insert(cs, i)
		end
	end
	table.sort(cs, function(x, y)
		return (Data.Cities[x].size or 0) > (Data.Cities[y].size or 0)
	end)
	local n3 = math.min(3, #cs)
	local ci = n3 > 0 and cs[math.random(n3)] or nil
	local ct = ci and Data.Cities[ci]
	table.insert(W.t, d.day)
	W.h[def] = { k = k, d = d.day, u = d.day + C.eff[k], e = C.eff[k], c = ci or -1, by = att }
	pcall(function()
		require(Shared:WaitForChild("Army")).Wmd(att) -- web xrpBoomGo
	end)
	w.wc = d.day + C.wcd
	w.wn = (w.wn or 0) + 1
	w.l = 4
	w.pin = os.time() + C.pin * 3600 -- one game day = one real hour
	gov(s, def).appr = math.max(5, gov(s, def).appr - C.apprHit)
	gov(s, att).appr = math.max(5, gov(s, att).appr - C.apprAtt)
	local where = ct and (" (" .. ct.name .. ")") or ""
	say(s, k == "nuke" and ("%s launches a nuclear strike on %s%s!"):format(att, def, where) or ("%s uses chemical weapons against %s%s!"):format(att, def, where), log, true)
	local pool, me = {}, pc(s)
	for _, x in ipairs(COUNTRIES) do
		if x ~= att and x ~= def and x ~= me and not (d.ruler or {})[x] and not warOf(s, x, att) then
			table.insert(pool, x)
		end
	end
	local n = 0
	while #pool > 0 and n < C.react and #s.wars < C.maxWars do
		local x = table.remove(pool, math.random(#pool))
		s.wid = (s.wid or 0) + 1
		table.insert(s.wars, { id = s.wid, a = x, b = att, l = 2, att = x })
		n += 1
	end
	if n > 0 then
		say(s, ("%d countr%s impose sanctions on %s"):format(n, n == 1 and "y" or "ies", att), log, false)
	end
end
function D.WmdDay(s, log)
	local C, d = D.WMD, D.S(s)
	local ws = s.wars or {}
	local W = s.wmd
	if type(W) == "table" then
		W.t = type(W.t) == "table" and W.t or {}
		W.h = type(W.h) == "table" and W.h or {}
		local keep = {}
		for _, x in ipairs(W.t) do
			if d.day - x < C.capDays then
				table.insert(keep, x)
			end
		end
		W.t = keep
		for n, h in pairs(W.h) do
			if not ((tonumber(h.u) or 0) > d.day - 30) then
				W.h[n] = nil
			end
		end
	end
	local now = os.time()
	for _, w in ipairs(ws) do
		if (w.l or 0) < 4 then
			w.es = nil
			if w.wn then
				w.pin = nil -- web: a WMD pin ends when the war drops below war (war-funding pins carry no wn and are kept)
			end
		else
			w.es = math.min(9999, (w.es or 0) + 1)
			if w.wn and (w.pin or 0) > 0 and w.pin <= now then
				w.pin = nil
				if w.wn >= 2 or math.random() < C.ceaseP then
					w.l, w.es = 2, 0
					say(s, ("%s and %s agree to a ceasefire after the horror of the strike"):format(w.a, w.b), log, false)
				end
			end
		end
	end
	if type(W) == "table" and (#W.t >= C.capN or (#W.t > 0 and d.day - W.t[#W.t] < C.gcd)) then
		return
	end
	local best
	for _, x in ipairs(ws) do
		if (x.l or 0) >= 4 and not x.inv and wmdSide(s, x) and not (d.ruler or {})[x.a] and not (d.ruler or {})[x.b] and (x.es or 0) >= C.minDays and d.day >= (x.wc or 0) and not ((x.pin or 0) > now) then
			if not best or x.es > best.es then
				best = x
			end
		end
	end
	if not best then
		return
	end
	local w = best
	local pa, pb = D.Power(s, w.a), D.Power(s, w.b)
	local strong = pa >= pb and w.a or w.b
	local weak = strong == w.a and w.b or w.a
	local ratio = math.max(pa, pb) / math.max(1, math.min(pa, pb))
	local f = (1 + math.min(2, (w.es - C.minDays) / C.ramp)) * math.min(1.5, 0.7 + 0.3 * ratio)
	local att, def, half = strong, weak, 1
	if not C.nuke[strong] and C.nuke[weak] and w.wn then
		att, def, half = weak, strong, 0.5
	end
	local useNuke = C.nuke[att] and ((w.wn or 0) > 0 or w.es >= C.nukeDays)
	local p = (useNuke and C.nukeP or C.gasP) * f * half
	if not (math.random() < p) then
		return
	end
	s.wmd = type(s.wmd) == "table" and s.wmd or { t = {}, h = {} }
	s.wmd.t, s.wmd.h = s.wmd.t or {}, s.wmd.h or {}
	D.WmdStrike(s, w, att, def, useNuke and "nuke" or "gas", log)
end
function D.OccMult(s, c)
	local r = c and type(s.dip) == "table" and s.dip.ruler
	return (r and r[c.country]) and D.OCC or 1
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

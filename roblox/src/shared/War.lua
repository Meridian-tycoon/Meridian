-- Conflicts between countries (web WARL, CF_EFF, warLvl, warMult, warCost, tension, warHour, warAct, WSUP/wsupSign/wsupDay).
-- s.wars = {{id, a, b, l (1..4)}}, s.wsup = {{w, s, n, o, amt, got}}. Runs every real hour from the server.
-- Anonymous funding, tension meters, feuds and backer offers: Shared/WarFund.lua.
-- Not ported: the shared online tension board, world-war alerts, conquest/diplomacy, arrests, the military base (needs player office).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local War = {}
War.L = { [0] = "Calm", "Tension", "Sanctions", "Border clashes", "War" }
War.COL = { [0] = "33aa99", "b9961c", "e07a2a", "d84a4a", "9b1111" }
War.EFF = { [0] = "", "Markets jittery: −3% profit", "Sanctions: −10% profit, land output +5%", "Clashes: −20% profit, land output +10%", "War: −40% profit, land output +20%, businesses can be damaged" }
War.MULT = { [0] = 1, 0.97, 0.9, 0.8, 0.6 }
War.SITE = { [0] = 1, 1, 1.05, 1.1, 1.2 }
War.SUP = { stake = 2, r3 = 0.03, r4 = 0.06, peace = 0.5, max = 3, risk = 0.01, fine = 0.5 }

local COUNTRIES, SCALE, CAP = {}, {}, {}
for _, c in ipairs(Data.Cities) do
	if not SCALE[c.country] then
		SCALE[c.country] = 0
		table.insert(COUNTRIES, c.country)
	end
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
	return War.MULT[War.Lvl(s, c.country)] * require(Shared:WaitForChild("Army")).CityMult(s, c) * require(Shared:WaitForChild("Diplomacy")).EmbMult(s, c)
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
		-- web: w.pin > day (a war just started by war funding) can't de-escalate
		local up, dn, r = 0.05 + glob / 800, (w.pin or 0) > os.time() and 0 or w.l >= 4 and 0.05 or 0.07, math.random()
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
			if w.l >= 4 and math.random() < War.SUP.risk then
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
		if not isDev and math.random() < 0.12 then
			local f = cst * 3
			s.cash -= f
			return false, ("Arms dealing exposed: fined %s"):format(money(f))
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

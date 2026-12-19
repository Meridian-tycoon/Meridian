-- City Market Leader and antitrust probes (web MLD, mlShare, mlLead, mlMult, atFine, lobbyScan, mlFine, mlAi, mlCourt,
-- mlProbe, mlOpen, mlHour, mlAct, mlLine; index.html "City Market Leader + antitrust probe", PR #973).
-- Share in a city = business types you own there / types open to you there (computed live, never saved).
-- >= D.lead: Market Leader, +3% profit there. >= D.probe: each real hour a chance (stricter parties sooner) of an
-- antitrust case. Every antitrust-style fine (probes, courts, lobbying scandals) goes through AT.Fine.
-- s.ml = {cd = {[cityIndex string] = os.time until cleared}, pr = {city, n, fine, at, src, cid?} or nil,
--   cs = {city, n, fine, at, st = "q" (to send) | "s" (sent), id?, by?, name?} or nil (a case waiting on another player who
--   leads that country), ob = {{id, n, st, v, t}} (answers still to write to that case), plus the Leader-side fields of
--   Shared/ATCase.lua (ib, rl, cr, lc, hb)}.
-- The player-Leader case card (web mlLeader / mlOpen's atc/{country} doc, mlSweep, mlRule, mlLeadSweep, mlPhone) is in
-- Shared/ATCase.lua (one DataStore record per country, meridia_atc_v1). AT.Live (set by ATCase) says whether it is reachable;
-- when it isn't, every case is decided by the AI government at once, as the web does with no player Leader.
-- Not ported: cartel turf / price-fixing fines (no cartel on Roblox).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Gov = require(Shared:WaitForChild("Gov"))

local AT = {}
AT.D = Data.Antitrust -- exported from the web MLD table (times in seconds)
AT.FINE_MIN = 5000 -- mlFine floor
local money = Gov.Money
function AT.Fin(x)
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end

function AT.Dur(sec)
	local m = math.max(0, math.floor(sec / 60 + 0.5))
	return m >= 60 and ("%dh %02dm"):format(m // 60, m % 60) or (m .. " min")
end

function AT.S(s)
	local m = type(s.ml) == "table" and s.ml or {}
	s.ml = m
	if type(m.cd) ~= "table" then
		m.cd = {}
	end
	if m.pr and not (type(m.pr) == "table" and Data.Cities[tonumber(m.pr.city) or 0]) then
		m.pr = nil
	end
	-- web mlS drops a case for an unknown city; a bad fine or time drops it too (NaN-safe)
	local cs = m.cs
	if cs and not (type(cs) == "table" and Data.Cities[tonumber(cs.city) or 0] and Gov.SCALE[cs.n] and AT.Fin(cs.fine) and AT.Fin(cs.at)) then
		m.cs = nil
	end
	if type(m.ob) ~= "table" then
		m.ob = {}
	end
	return m
end

-- a shop's business type for market share: each custom brand is its own type (web: brands are their own BIZ entry)
function AT.Kind(x)
	return x.cn and ("cb:" .. tostring(x.cn)) or x.k
end
-- the probe's country, falling back to the city's country if the saved one is unknown (old or bad saves)
function AT.Country(p)
	if not p then
		return nil
	end
	if Gov.SCALE[p.n] then
		return p.n
	end
	local c = Data.Cities[tonumber(p.city) or 0]
	return c and Gov.SCALE[c.country] and c.country or nil
end

-- Share cache: Retail.Profit asks for the share once per shop, so the owned-types map is built once per
-- state table and rebuilt when the second, the shop count, the shop list or the HQ count changes.
local cache = setmetatable({}, { __mode = "k" })
local function hqCount(s)
	local n = 0
	for _ in pairs(type(s.hq) == "table" and s.hq or {}) do
		n += 1
	end
	return n
end
local function owned(s)
	local shops = s.shops or {}
	local now, n, h = os.time(), #shops, hqCount(s)
	local e = cache[s]
	if e and e.t == now and e.n == n and e.h == h and e.ref == shops then
		return e
	end
	e = { t = now, n = n, h = h, ref = shops, own = {}, sh = {} }
	for _, x in ipairs(shops) do
		if x.city ~= nil then
			local o = e.own[x.city]
			if not o then
				o = {}
				e.own[x.city] = o
			end
			o[AT.Kind(x)] = true
		end
	end
	cache[s] = e
	return e
end

-- business types you own in city ci / types open to you there (company-only types need an HQ in the country)
function AT.Share(s, ci)
	if not s then
		return 0
	end
	local e = owned(s)
	local v = e.sh[ci]
	if v then
		return v
	end
	local own = e.own[ci]
	if not own then
		return 0
	end
	local c = Data.Cities[ci]
	local hq = nil
	local n, t = 0, 0
	for k in pairs(own) do
		if string.sub(k, 1, 3) == "cb:" then
			n += 1
			t += 1
		end
	end
	for _, b in ipairs(Data.Biz) do
		local o = own[b.key]
		if not o and b.co and hq == nil then
			hq = require(Shared:WaitForChild("HQ")).Has(s, c) and true or false
		end
		if o or not b.co or hq then
			t += 1
			if o then
				n += 1
			end
		end
	end
	v = t > 0 and n / t or 0
	e.sh[ci] = v
	return v
end
function AT.Lead(s, ci)
	return AT.Share(s, ci) >= AT.D.lead
end
-- profit multiplier in city ci. Web: max(cartel turf +6%, Market Leader +3%); Roblox has no cartel, so turf is 1.
function AT.Mult(s, ci)
	local turf = 1
	local m = (s and AT.Lead(s, ci)) and AT.D.bonus or 1
	return math.max(turf, m)
end

-- web lawRisk(): a law firm cuts legal risk to 20%; a Legal head cuts it 25% per level (floor 10%)
function AT.LawRisk(s)
	local k = 1
	local St = require(Shared:WaitForChild("Staff"))
	if St.Has(s, "law") then
		k = math.max(0.1, 1 - 0.25 * St.P(s, "law"))
	end
	for _, x in ipairs(s.shops or {}) do
		if x.k == "lawfirm" then
			return 0.2 * k
		end
	end
	return k
end
local function hqIn(s, n)
	for ci in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(ci) or 0]
		if c and c.country == n then
			return true
		end
	end
	return false
end
-- chance a lobbying attempt in country n turns into a scandal (web lobbyScan)
function AT.LobbyScan(s, n)
	return (0.08 + (hqIn(s, n) and 0 or 0.07)) * AT.LawRisk(s)
end

-- The one fine path (web atFine). auto = charged without the player choosing: never takes cash below 0.
-- Returns what was actually paid. Dev accounts pay nothing.
function AT.Fine(s, v, n, auto, dev, log)
	v = math.max(0, math.floor((tonumber(v) or 0) + 0.5))
	if v == 0 or dev then
		return 0
	end
	if auto then
		local t = math.min(v, math.max(0, math.floor(s.cash + 0.5)))
		if t < v and log then
			table.insert(log, ("Antitrust: only %s of %s could be taken (not enough cash)"):format(money(t), money(v)))
		end
		v = t
		if v == 0 then
			return 0
		end
	end
	s.cash -= v
	if n and Gov.SCALE[n] then
		local g = Gov.G(s, n)
		g.atF = (g.atF or 0) + v
	end
	return v
end

function AT.CityProfit(s, ci)
	local HQ = require(Shared:WaitForChild("HQ"))
	local t = 0
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			t += HQ.ShopProfit(s, x)
		end
	end
	return t
end
-- 24 h of your income in that city, $5k to $5M
function AT.FineFor(s, ci)
	return math.floor(math.min(AT.D.fineCap, math.max(AT.FINE_MIN, AT.D.fineH * math.max(0, AT.CityProfit(s, ci)))) + 0.5)
end

local function note(log, t)
	table.insert(log, "Antitrust: " .. t)
end
-- web mlDone: cooldown, and both the probe and the Leader case are closed
local function done(s, ci)
	local m = AT.S(s)
	m.cd[tostring(ci)] = os.time() + AT.D.cd
	m.pr = nil
	m.cs = nil
end
AT.Done = done
-- web mlProbe (cid: the Leader case this probe came from, so the answer is written back to it)
local function probe(s, ci, fine, src, log, cid)
	local m = AT.S(s)
	local c = Data.Cities[ci]
	m.cs = nil
	m.pr = { city = ci, n = c.country, fine = fine, at = os.time(), src = string.sub(tostring(src or ""), 1, 40), cid = cid }
	note(log, ("%s opened an antitrust probe into you in %s. Answer it on the city's Business tab within 24 h"):format(m.pr.src, c.name))
end
-- AI government rule (web mlAi): stricter parties open a probe more often; a puppet government rarely does
local function ai(s, ci, fine, log, src)
	local c = Data.Cities[ci]
	local g = Gov.G(s, c.country)
	local p = AT.D.open[g.party] or 0.65
	if g.ctrl then
		p = 0.1
	end
	src = src or ("The " .. c.country .. " government")
	if math.random() < p then
		probe(s, ci, fine, src, log)
	else
		done(s, ci)
		note(log, ("%s waved through your dominance of %s"):format(src, c.name))
	end
end
AT.Probe, AT.Ai = probe, ai
-- you lead this country: the courts decide (web mlCourt)
local function court(s, ci, fine, log, dev)
	local c = Data.Cities[ci]
	local p = require(Shared:WaitForChild("Office")).P(s)
	if math.random() < 0.5 then
		local v = AT.Fine(s, fine * 1.5, c.country, true, dev, log)
		p.appr = math.max(0, (tonumber(p.appr) or 0) - 5)
		done(s, ci)
		note(log, ("The courts ruled against your monopoly in %s: fined %s, approval −5"):format(c.name, money(v)))
	else
		done(s, ci)
		note(log, ("The courts cleared your market position in %s"):format(c.name))
	end
end
local function open(s, ci, log, dev)
	local c = Data.Cities[ci]
	local fine = AT.FineFor(s, ci)
	if dev then
		done(s, ci)
		return
	end
	if s.pol and s.pol.c == c.country and require(Shared:WaitForChild("Office")).Leader(s) then
		court(s, ci, fine, log, dev)
		return
	end
	-- web mlOpen: a case for the player who leads that country (Shared/ATCase.lua sends it, or hands it to the AI if there is no
	-- such Leader). The shared record can't be reached: the AI government decides now.
	if AT.Live and AT.Live() then
		AT.S(s).cs = { city = ci, n = c.country, fine = fine, at = os.time(), st = "q" }
		return
	end
	ai(s, ci, fine, log)
end

-- Dev test tool: open a probe in city ci right now (no roll, no share needed). Returns ok, message.
function AT.Force(s, ci, log)
	local c = Data.Cities[ci]
	if not c then
		return false, "Unknown city"
	end
	local m = AT.S(s)
	if m.pr then
		return false, "A probe is already open"
	end
	if m.cs then
		return false, "A case is waiting on a Leader" -- a probe now would be closed again by that case's ruling
	end
	m.cd[tostring(ci)] = nil
	probe(s, ci, AT.FineFor(s, ci), "Dev test: the " .. c.country .. " government", log)
	return true, "Probe opened"
end

-- the business type "Sell weakest business" would sell in city ci: kind, display name, how many shops.
-- Lowest summed profit wins; ties go to the first in Data.Biz order, then brands by name.
function AT.Weakest(s, ci)
	local HQ = require(Shared:WaitForChild("HQ"))
	local Retail = require(Shared:WaitForChild("Retail"))
	local sum, cnt, nm, cbs = {}, {}, {}, {}
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			local k = AT.Kind(x)
			if not sum[k] then
				sum[k], cnt[k] = 0, 0
				if x.cn then
					nm[k] = tostring(x.cn)
					table.insert(cbs, k)
				end
			end
			sum[k] += HQ.ShopProfit(s, x)
			cnt[k] += 1
		end
	end
	table.sort(cbs)
	local k, lo = nil, math.huge
	for _, b in ipairs(Data.Biz) do
		if sum[b.key] and sum[b.key] < lo then
			k, lo = b.key, sum[b.key]
		end
	end
	for _, ck in ipairs(cbs) do
		if sum[ck] < lo then
			k, lo = ck, sum[ck]
		end
	end
	if not k then
		return nil
	end
	local b = Retail.ByKey[k]
	return k, nm[k] or (b and string.lower(b.name)) or k, cnt[k]
end

-- web mlAct's atc update: a probe opened by a player Leader is marked paid (with what was actually paid) so the Leader's
-- treasury gets it; Shared/ATCase.lua writes it to the case (m.ob, at most 5 kept)
function AT.Owe(m, p, n, paid)
	if type(p.cid) == "string" and n then
		table.insert(m.ob, { id = p.cid, n = n, st = "paid", v = paid, t = os.time() })
		while #m.ob > 5 do
			table.remove(m.ob, 1)
		end
	end
end
-- the owner answers an open probe: "sell" | "fine" | "lobby" (web mlAct). Returns ok, message.
local function answer(s, a, auto, dev, log)
	local m = AT.S(s)
	local p = m.pr
	if not p then
		return false, "No antitrust probe open"
	end
	local ci = tonumber(p.city)
	local c, n = Data.Cities[ci], AT.Country(p)
	local Retail = require(Shared:WaitForChild("Retail"))
	local msg, paid = nil, 0
	if a == "sell" then
		local k, label = AT.Weakest(s, ci)
		if not k or dev then
			AT.Owe(m, p, n, 0) -- web leaves the Leader's doc at "o" here; Roblox clears it (nothing paid)
			done(s, ci)
			msg = "Probe closed"
			note(log, msg)
			return true, msg
		end
		for i = #s.shops, 1, -1 do
			local x = s.shops[i]
			if x.city == ci and AT.Kind(x) == k then
				-- same sale price as the Business tab's Sell button
				s.cash += math.floor(Retail.Value(Retail.ByKey[x.k], c, x.level or 1, x.ls) * (x.cm or 1) + 0.5)
				table.remove(s.shops, i)
			end
		end
		msg = ("Probe closed: you sold your %s in %s"):format(label, c.name)
		note(log, msg)
	elseif a == "lobby" then
		if not n then
			return false, "Can't lobby: unknown country"
		end
		local g = Gov.G(s, n)
		local cost = Gov.LobbyCost(s, n)
		if s.cash < cost then
			return false, ("Need %s to lobby"):format(money(cost))
		end
		s.cash -= cost
		s.lobbied = (s.lobbied or 0) + 1
		if not dev and math.random() < AT.LobbyScan(s, n) then
			local v = AT.Fine(s, cost * 2 + p.fine, n, true, dev, log)
			paid = v
			g.appr = math.max(5, g.appr - 6)
			table.insert(log, ("Politics: lobbying scandal in %s: fined %s"):format(n, money(v)))
			msg = ("Lobbying the probe backfired: fined %s"):format(money(v))
			note(log, msg)
			require(Shared:WaitForChild("Underground")).Arrest(s, "bribing officials", 12, c, true)
		elseif math.random() < math.min(0.9, 0.5 + (g.favor or 0) + (hqIn(s, n) and 0.05 or 0)) then
			msg = ("Your lobbyists got the probe in %s dropped"):format(c.name)
			note(log, msg)
		else
			local v = AT.Fine(s, p.fine, n, true, dev, log)
			paid = v
			msg = ("Lobbying failed: antitrust fine of %s for %s"):format(money(v), c.name)
			note(log, msg)
		end
	elseif a == "fine" then
		if not auto and not dev and s.cash < p.fine then
			return false, "Need " .. money(p.fine) .. " to pay the fine"
		end
		local v = AT.Fine(s, p.fine, n, auto, dev, log)
		paid = v
		msg = ("%santitrust fine of %s for your dominance of %s"):format(auto and "No answer in 24 h: " or "", money(v), c.name)
		note(log, msg)
	else
		return false, "Unknown action"
	end
	-- web mlAct: a probe opened by a player Leader is marked paid (with what was paid) so their treasury gets it
	AT.Owe(m, p, n, paid)
	done(s, ci)
	return true, msg
end

-- player button on the Business tab (server applies). log gets extra lines for the news feed.
function AT.Act(s, a, dev, log)
	return answer(s, a, false, dev, log or {})
end

-- one real hour (web mlHour, called from govHour)
function AT.Hour(s, log, dev)
	local m = AT.S(s)
	local now = os.time()
	if m.pr and now - (tonumber(m.pr.at) or 0) > AT.D.wait then
		answer(s, "fine", true, dev, log)
	end
	-- web mlHour: a case that can't be followed through the shared record (store down) goes to the AI an hour after the 24 h.
	-- With the store up the case sweep handles it (a Leader's ruling still counts when you come back later, like the web).
	local cs = m.cs
	if cs and now - cs.at > AT.D.wait + 3600 and not (AT.Live and AT.Live()) then
		m.cs = nil
		ai(s, tonumber(cs.city), cs.fine, log)
	end
	if m.pr or m.cs then
		return
	end
	local seen = {}
	for _, x in ipairs(s.shops or {}) do
		local ci = x.city
		if not seen[ci] and Data.Cities[ci] then
			seen[ci] = true
			if (m.cd[tostring(ci)] or 0) <= now and AT.Share(s, ci) >= AT.D.probe then
				local g = Gov.G(s, Data.Cities[ci].country)
				if math.random() < (AT.D.odds[g.party] or 0.035) * AT.LawRisk(s) then
					open(s, ci, log, dev)
					return
				end
			end
		end
	end
end

return AT

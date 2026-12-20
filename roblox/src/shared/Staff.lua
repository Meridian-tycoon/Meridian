-- Head office departments (web OFD, ofHire, ofFire, ofLv, ofP, ofCamp), the CFO desk (web cfoTaxK, cfoCredK, ofCfoCut, cfoSweep,
-- cfoTip, cfoBrief) and HR schedules and pay (web HRCFG, hrOut, hrPay, hrDay, hrAct).
-- s.off = {d = {key = {nm, at}}, camp = until, sw = keep-in-cash level, swT, le, rp, depH}; shops carry x.sch (0 Day, 1 Extended, 2 24h) and x.wadj (-3..3).
-- Heads on Roblox: Logistics, Marketing, HR, Finance, R&D, Security, Real Estate, Legal, Trucking, Space, Airline, Energy, Depot,
-- Warehouse. Each one's perk is wired into the game and bounded (perk strength S.P is 1..2):
--   Logistics S.Fee (Retail auto-restock +10% -> +5%, never below cost), Airline S.AirK (Airline.Est fuel), Energy S.NrgK (Rigs.Day),
--   Warehouse S.WhK (LogiCenter.Day spoilage and theft odds), Depot (S.Tick services parked vehicles at the normal Fleet.Fee),
--   Space S.SpFee (Colony.lua), CFO S.CfoCut (Bank.Hour loan interest, floored at Bank.MINRATE) and S.CredK (on-time credit).
-- The Exchange head is the exchange manager in Shared/Exchange.lua (hired there, only by the exchange owner; perk grows with level).
-- Campaign head (web OFROLES camp): needed with Marketing for takeover elections (Office.BidWhy). Not ported: the Warehouse morale and
-- keep-stock targets (Roblox logistics centers have no crew or Stock app), desks and people in the 3D office, poaching.
-- Wave 4: raise asks (ofTick/ofAsk, h.sm) and head deals (OFEV, ofEvTick, ofEv, h.deal: the perk counts double) via S.AskTick.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local S = { KEY = "staff" }
local DAY = 3600
S.OFD = {
	{ "log", "📦", "Logistics", 1000, "Auto-restock costs +5% instead of +10%." },
	{ "camp", "🗳️", "Campaign", 5000, "Needed (with Marketing) to run in another country's elections." },
	{ "mkt", "📣", "Marketing", 3000, "All businesses earn 6% more, and can run 3-day ad campaigns for +10%." },
	{ "hr", "🧑‍💼", "HR", 2500, "Other heads cost 15% less in salary and their signing bonuses are 25% lower." },
	{ "cfo", "💼", "Finance (CFO)", 6000, "Loan interest 20% lower, business taxes 10% lower, credit builds twice as fast, plus a daily brief, stock tip and profit sweep." },
	{ "rnd", "🔬", "R&D", 4000, "You earn 15% more research points." },
	{ "sec", "🛡️", "Security", 5000, "Strike damage cuts your business income 30% less." },
	{ "re", "🏘️", "Real Estate", 3000, "Property rent pays 8% more." },
	{ "law", "⚖️", "Legal", 4000, "Lawsuits from rivals are 25% less likely." },
	{ "truck", "🚚", "Trucking", 3000, "Delivered trucking contracts pay 8% more." },
	{ "space", "🚀", "Space", 8000, "Space manager buys cargo at +5% (space freight +15%) instead of +10% / +25%." },
	{ "air", "✈️", "Airline", 5000, "Airline fuel costs 20% less on every flight." },
	{ "nrg", "🛢️", "Energy", 6000, "Oil rigs pump 10% more oil and fuel." },
	{ "depot", "🔧", "Depot", 4000, "Every truck, ship and plane in your fleet is serviced back to 100% condition automatically (normal service fee), so nothing breaks down." },
	{ "wh", "🏭", "Warehouse Manager", 6000, "Every logistics center: food spoilage and night thefts halved (grows with level)." },
}
S.BY = {}
for _, d in ipairs(S.OFD) do
	S.BY[d[1]] = d
end
S.OFN = { { "Ava", "Liam", "Noah", "Mia", "Zoe", "Omar", "Lina", "Kai", "Sofia", "Ravi", "Elena", "Jonah", "Priya", "Mateo", "Hana", "Leo", "Nadia", "Theo", "Aisha", "Felix" }, { "Moreau", "Chen", "Okafor", "Silva", "Novak", "Haddad", "Tanaka", "Brennan", "Rossi", "Kowalski", "Dubois", "Mensah", "Lindqvist", "Park", "Ortiz", "Reyes", "Weber", "Ito", "Nair", "Laurent" } }
S.MAX = 5
S.SW = { 0, 1e6, 1e7, 1e8, 1e9 }
S.HR = { sched = { { "Day", 1, 1 }, { "Extended", 1.35, 1.5 }, { "24h", 1.7, 2.2 } }, step = 0.1, maxUp = 3, maxDn = 3, upOut = 0.04, dnOut = 0.06, quit = 0.03 }
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
function S.Has(s, k)
	return s ~= nil and type(s.off) == "table" and type(s.off.d) == "table" and type(s.off.d[k]) == "table"
end
function S.Lv(h, now)
	return h and math.clamp(1 + math.floor(((now or os.time()) - (h.at or os.time())) / (24 * DAY)), 1, S.MAX) or 0
end
-- perk strength: 1 at level 1, +25% a level
function S.P(s, k)
	if not S.Has(s, k) then
		return 0
	end
	local h = s.off.d[k]
	return 1 + 0.25 * (S.Lv(h) - 1) + ((tonumber(h.deal) or 0) > os.time() and 1 or 0) -- web ofP: a running deal adds 1
end
-- web ofSav / ofGain / ofGainY: what a head saved today and yesterday (game days), h.sv = {d, v}, h.svp = yesterday
function S.Sav(s, k, v, now)
	if not (S.Has(s, k) and type(v) == "number" and v > 0 and v == v and v < math.huge) then
		return
	end
	local h = s.off.d[k]
	local d = math.floor((now or os.time()) / DAY)
	if type(h.sv) ~= "table" or h.sv.d ~= d then
		h.svp = type(h.sv) == "table" and h.sv.d == d - 1 and (tonumber(h.sv.v) or 0) or 0
		h.sv = { d = d, v = 0 }
	end
	h.sv.v += v
end
function S.SavT(s, k, now)
	local h = S.Has(s, k) and s.off.d[k]
	local d = math.floor((now or os.time()) / DAY)
	if not h or type(h.sv) ~= "table" then
		return 0, 0
	end
	if h.sv.d == d then
		return h.sv.v, tonumber(h.svp) or 0
	end
	return 0, h.sv.d == d - 1 and h.sv.v or 0
end
function S.Pay(s, k)
	local d = S.BY[k]
	if not (d and S.Has(s, k)) then
		return 0
	end
	-- web ofPay: WAGECUT 0.95 on every head's wage, rounded
	return math.floor(0.95 * d[4] * (1 + 0.1 * (S.Lv(s.off.d[k]) - 1)) * (tonumber(s.off.d[k].sm) or 1) * ((k ~= "hr" and S.Has(s, "hr")) and 0.85 or 1) + 0.5)
end
-- web OFEV / OFEVD / OFEVX / ofEvCost: head deals (the perk counts double for 7 game days); raise asks (ofTick / ofAsk)
S.OFEV = { log = "found a bulk supplier: restocking at cost", space = "can book cheap cargo slots on the next launches", truck = "wants to run a driver bonus week to land premium contracts",
	air = "found a fuel deal with a refinery", mkt = "pitches a viral campaign", hr = "wants to run a training week so every desk runs smoother", exch = "can sign a market-maker deal to pull in more volume",
	cfo = "can refinance your loans at a better rate", rnd = "wants to run a lab sprint", sec = "can hire extra guards for your sites", re = "found tenants willing to pay a premium", nrg = "can run the rigs on overtime", law = "wants to retain a top law firm" }
S.OFEVD, S.OFEVX = 7, 12
-- web ofGain: HR = 15% of every other head's base wage; the rest = what the head saved today (ofSav tally, S.SavT). The web's
-- live figures for Marketing / Exchange / Real Estate / Energy (shop profit, exchange boost, rent, rigs) are not worked out here: 0.
function S.Gain(s, k, now)
	if not S.Has(s, k) then
		return 0
	end
	if k == "hr" then
		local v = 0
		for x in pairs(s.off.d) do
			if x ~= "hr" and S.Has(s, x) then
				v += S.Pay(s, x) / 0.85 * 0.15
			end
		end
		return v
	end
	if k == "mkt" or k == "exch" or k == "re" or k == "nrg" then
		return 0
	end
	return (S.SavT(s, k, now))
end
-- web ofEvCost: max(1000, round(max(pay x 5, gain x 3) / 1000) x 1000)
function S.EvCost(s, k, now)
	local g = math.max(0, tonumber(S.Gain(s, k, now)) or 0)
	return math.max(1000, math.floor(math.max(S.Pay(s, k) * 5, g * 3) / 1000 + 0.5) * 1000)
end
local function gap(s, base)
	return base * DAY * (0.75 + math.random() * 0.5)
end
-- web ofEvTick + the raise half of ofTick; o = s.off, needs heads and an HQ (the caller checks)
function S.AskTick(s, o, log, now, dev)
	if o.ev and (not o.d[o.ev.k] or now - (o.ev.at or 0) >= S.OFEVX * DAY) then
		o.ev = nil
	end
	if not o.ev then
		if not o.enx then
			o.enx = now + gap(s, 72)
		elseif now >= o.enx then
			o.enx = now + gap(s, 72)
			local free = {}
			for _, D in ipairs(S.OFD) do
				local h = o.d[D[1]]
				if h and S.OFEV[D[1]] and not ((tonumber(h.deal) or 0) > now) then
					table.insert(free, D[1])
				end
			end
			if #free > 0 then
				local k = free[math.random(#free)]
				o.ev = { k = k, at = now, c = S.EvCost(s, k, now) }
				table.insert(log, ("💼 %s %s. Answer in the Office."):format(o.d[k].nm, S.OFEV[k]))
			end
		end
	end
	for k, h in pairs(o.d) do
		if type(h) == "table" and h.ask and now - h.ask >= 24 * DAY then
			local _, m = S.Ask(s, k, false, true, dev)
			table.insert(log, m)
		end
	end
	if not o.nx then
		o.nx = now + gap(s, S.Has(s, "hr") and 96 or 48)
		return
	end
	if now < o.nx then
		return
	end
	o.nx = now + gap(s, S.Has(s, "hr") and 96 or 48)
	local free = {}
	for _, D in ipairs(S.OFD) do
		if o.d[D[1]] and not o.d[D[1]].ask then
			table.insert(free, D[1])
		end
	end
	if #free > 0 then
		local k = free[math.random(#free)]
		o.d[k].ask = now
		table.insert(log, ("💼 %s (%s) is asking for a 10%% raise. Answer in the Office."):format(o.d[k].nm, S.BY[k][3]))
	end
end
-- web ofAsk: yes = salary x1.1 (h.sm); no / ignored 24 days = 40% chance the head quits (never with an HR head or on the dev account)
function S.Ask(s, k, yes, late, dev)
	local h = S.Has(s, k) and s.off.d[k]
	if not (h and h.ask) then
		return false, "No raise request"
	end
	h.ask = nil
	if yes then
		h.sm = math.floor((tonumber(h.sm) or 1) * 1.1 * 1000 + 0.5) / 1000
		return true, h.nm .. " got a 10% raise."
	end
	if not S.Has(s, "hr") and not dev and math.random() < 0.4 then
		s.off.d[k] = nil
		return true, ("%s quit after the raise was %s. The %s desk is empty."):format(h.nm, late and "ignored" or "refused", S.BY[k][3])
	end
	return true, h.nm .. " accepted the answer and stays."
end
-- web ofEv
function S.Deal(s, yes, now, dev)
	local o = s.off
	local e = o and o.ev
	if not e then
		return false, "No offer open"
	end
	local h = o.d[e.k]
	if not h then
		o.ev = nil
		return false, "That head left"
	end
	if not yes then
		o.ev = nil
		return true, h.nm .. ' shrugs: "Maybe next time."'
	end
	local c = dev and 0 or (tonumber(e.c) or 0)
	if s.cash < c then
		return false, "You need " .. money(c) .. " for this deal."
	end
	s.cash -= c
	h.deal = now + S.OFEVD * DAY
	o.ev = nil
	o.dl = (o.dl or 0) + 1
	return true, ("Deal done: the %s perk counts double for %d game days%s."):format(S.BY[e.k][3], S.OFEVD, c > 0 and (" (paid " .. money(c) .. ")") or "")
end
function S.Upkeep(s)
	local u = 0
	for _, d in ipairs(S.OFD) do
		u += S.Pay(s, d[1])
	end
	return u
end
function S.Sign(s, k, dev)
	local d = S.BY[k]
	if not d or dev then
		return 0
	end
	return math.floor(d[4] * 5 * ((k ~= "hr" and S.Has(s, "hr")) and math.max(0.5, 1 - 0.25 * S.P(s, "hr")) or 1) + 0.5)
end
function S.CampOn(s)
	return S.Has(s, "mkt") and (s.off.camp or 0) > os.time()
end
-- hooks
function S.ShopMult(s, x)
	local m = 1
	if x.sch or x.wadj then
		local a = math.clamp(x.wadj or 0, -S.HR.maxDn, S.HR.maxUp)
		m *= (S.HR.sched[(x.sch or 0) + 1] or S.HR.sched[1])[2] * (1 + (a > 0 and S.HR.upOut or S.HR.dnOut) * a)
	end
	if s and S.Has(s, "mkt") then
		m *= (1 + 0.06 * S.P(s, "mkt")) * (S.CampOn(s) and 1.1 or 1)
	end
	return m
end
function S.WageMult(x)
	if not (x.sch or x.wadj) then
		return 1
	end
	return (S.HR.sched[(x.sch or 0) + 1] or S.HR.sched[1])[3] * (1 + S.HR.step * math.clamp(x.wadj or 0, -S.HR.maxDn, S.HR.maxUp))
end
-- web ofSpFee: the Space head cuts a Space manager surcharge f (0.1 -> 0.05, 0.25 -> 0.15 at level 1; grows with level, never below 0)
function S.SpFee(s, f)
	local p = S.P(s, "space")
	return p > 0 and math.max(0, f - (f / 2 - (f > 0.2 and 0.025 or 0)) * p) or f
end
-- web ofFee: the auto-restock surcharge (1.1 -> 1.05 with a Logistics head, grows with level, never below cost)
function S.Fee(s)
	return math.max(1, 1.1 - 0.05 * S.P(s, "log"))
end
-- web airEst: fuel x (1 - 0.2 x ofP("air")), never below 10%
function S.AirK(s)
	return math.max(0.1, 1 - 0.2 * S.P(s, "air"))
end
-- web rigDay: rigs pump 1 + 0.1 x ofP("nrg") (at most +20% at level 5)
function S.NrgK(s)
	return 1 + 0.1 * math.min(2, S.P(s, "nrg"))
end
-- web lcDay wk = 1 / (1 + ofP("wh")): spoilage and theft odds
function S.WhK(s)
	return 1 / (1 + S.P(s, "wh"))
end
-- web ofCfoCut: loan interest x max(0.1, 1 - 0.2 x ofP("cfo"))
function S.CfoCut(s)
	return math.max(0.1, 1 - 0.2 * S.P(s, "cfo"))
end
-- web cfoCredK: on-time payments count 1 + ofP("cfo") times
function S.CredK(s)
	return S.Has(s, "cfo") and 1 + S.P(s, "cfo") or 1
end
-- web cfoTip: the stock furthest below its recent average. list = {{s, n, px, h = {prices}}}; needs 5+ prices
function S.Tip(list)
	local best
	for _, a in ipairs(list) do
		local h, px = a.h, tonumber(a.px)
		if type(h) == "table" and #h >= 5 and px and px > 0 then
			local sum = 0
			for _, v in ipairs(h) do
				sum += v
			end
			local avg = sum / #h
			if avg > 0 then
				local r = px / avg
				if not best or r < best.r then
					best = { s = a.s, n = a.n, r = r }
				end
			end
		end
	end
	return best and { s = best.s, n = best.n, off = math.floor((1 - best.r) * 1000 + 0.5) / 10 } or nil
end
-- web ofLive: the Energy desk needs a rig, the Warehouse desk a logistics center
function S.Live(s, k)
	if k == "nrg" then
		return type(s.rigs) == "table" and next(s.rigs) ~= nil
	elseif k == "wh" then
		return type(s.lc) == "table" and next(s.lc) ~= nil
	end
	return true
end
function S.TaxK(s)
	return S.Has(s, "cfo") and math.max(0.5, 1 - 0.1 * S.P(s, "cfo")) or 1
end
function S.LawK(s)
	return S.Has(s, "law") and math.max(0.25, 1 - 0.25 * S.P(s, "law")) or 1
end
-- damage multiplier m (below 1) hurts 30% less with a Security head
function S.SecK(s, m)
	if m < 1 and S.Has(s, "sec") then
		return 1 - (1 - m) * math.max(0.2, 1 - 0.3 * S.P(s, "sec"))
	end
	return m
end
function S.Income(s)
	local t = -S.Upkeep(s)
	if S.Has(s, "re") then
		local k = 0.08 * S.P(s, "re")
		t += (require(Shared:WaitForChild("RealEstate")).Income(s) + require(Shared:WaitForChild("Props")).Income(s)) * k
	end
	return t
end
function S.Tick(s, log, ctx)
	local now = ctx.now
	-- pay cuts: staff may walk out (3% a day per cut step)
	if ctx.hours then
		for _, x in ipairs(s.shops or {}) do
			if (x.wadj or 0) < 0 and not x.nostaff and math.random() < S.HR.quit * -x.wadj * ctx.hours then
				x.nostaff, x.wadj, x.sch = true, nil, nil
				local b, c = require(Shared:WaitForChild("Retail")).ByKey[x.k], Data.Cities[x.city]
				table.insert(log, ("Staff at your %s in %s quit over pay cuts"):format(x.cn or (b and b.name) or x.k, c and c.name or "?"))
			end
		end
	end
	if type(s.off) ~= "table" or type(s.off.d) ~= "table" then
		return
	end
	local o = s.off
	if next(s.hq or {}) == nil then
		if next(o.d) ~= nil then
			o.d = {}
			table.insert(log, "Your head office closed with your last HQ: the department heads left")
		end
		return
	end
	local okA, eA = pcall(S.AskTick, s, o, log, now, ctx.dev)
	if not okA and not S.askWarned then
		S.askWarned = true
		warn("Staff.AskTick failed: " .. tostring(eA))
	end
	-- R&D: 15% on top of the research points earned since the last tick
	local rp = s.rp or 0
	if S.Has(s, "rnd") and o.rp and rp > o.rp then
		s.rp = rp + (rp - o.rp) * 0.15 * S.P(s, "rnd")
	end
	o.rp = s.rp or 0
	-- Trucking: 8% on top of delivered contracts
	local le = type(s.logi) == "table" and tonumber(s.logi.earned) or 0 -- the logistics state is s.logi
	if S.Has(s, "truck") and o.le and le > o.le then
		local bonus = (le - o.le) * 0.08 * S.P(s, "truck")
		s.cash += bonus
		S.Sav(s, "truck", bonus, now) -- web ofSav("truck", pay - p0)
	end
	o.le = le
	-- web fxMgr: the Depot head services every parked vehicle below 99.5% back to 100% at the normal fee, once a game day
	if S.Has(s, "depot") and type(s.fleet) == "table" then
		local h = math.floor(now / DAY)
		if o.depH ~= h then
			o.depH = h
			local Fleet = require(Shared:WaitForChild("Fleet"))
			local n, paid = 0, 0
			for _, v in ipairs(s.fleet) do
				if type(v) == "table" and not v.arr and Fleet.ByKey[v.type] and Fleet.Cond(v) < 99.5 then
					local fee = Fleet.Fee(s, v)
					if fee > 0 and s.cash >= fee then
						s.cash -= fee
						Fleet.FX(s).svc += fee
						v.cond = 100
						n += 1
						paid += fee
					end
				end
			end
			if n > 0 then
				table.insert(log, ("🔧 Depot manager serviced %d vehicle%s (%s)"):format(n, n > 1 and "s" or "", money(paid)))
			end
		end
	end
	-- CFO profit sweep into the bunker vault, once an hour
	if S.Has(s, "cfo") and (o.sw or 0) > 0 and type(s.bunk) == "table" and (s.bunk.lv or 0) > 0 then
		local h = math.floor(now / DAY)
		if o.swH ~= h then
			o.swH = h
			local room = ctx.dev and math.huge or math.max(0, 150e12 - (s.bunk.vault or 0))
			local x = math.floor(math.min(s.cash - o.sw, room))
			if x >= 1 then
				s.cash -= x
				s.bunk.vault = (s.bunk.vault or 0) + x
				o.swT = (o.swT or 0) + x
			end
		end
	end
end
local function shop(s, id)
	for _, x in ipairs(s.shops or {}) do
		if x.id == tonumber(id) then
			return x
		end
	end
	return nil
end
function S.Act(s, ctx, a, x, y)
	local now = ctx.now
	if a == "sch" or a == "up" or a == "dn" then
		local sh = shop(s, x)
		if not sh then
			return false, "Business not found"
		end
		if sh.nostaff then
			return false, "Hire staff there first"
		end
		if a == "sch" then
			sh.sch = ((sh.sch or 0) + 1) % #S.HR.sched
			local nm = S.HR.sched[sh.sch + 1][1]
			if sh.sch == 0 then
				sh.sch = nil
			end
			return true, nm .. " hours"
		end
		local v = math.clamp((sh.wadj or 0) + (a == "up" and 1 or -1), -S.HR.maxDn, S.HR.maxUp)
		sh.wadj = v ~= 0 and v or nil
		return true, ("Wages %+d%%"):format(v * 10)
	end
	s.off = type(s.off) == "table" and s.off or {}
	local o = s.off
	o.d = type(o.d) == "table" and o.d or {}
	if a == "hire" then
		local d = S.BY[x]
		if not d or o.d[x] then
			return false, "That desk is taken"
		end
		if next(s.hq or {}) == nil then
			return false, "Open an HQ first: the office lives in your HQ"
		end
		if not S.Live(s, x) then
			return false, x == "nrg" and "Own an oil rig first" or "Own a logistics center first"
		end
		local sign = S.Sign(s, x, ctx.dev)
		if s.cash < sign then
			return false, "Signing bonus is " .. money(sign)
		end
		s.cash -= sign
		local nm = S.OFN[1][math.random(#S.OFN[1])] .. " " .. S.OFN[2][math.random(#S.OFN[2])]
		o.d[x] = { nm = nm, at = now }
		return true, ("%s joined as head of %s"):format(nm, d[3])
	elseif a == "fire" then
		local h = o.d[x]
		if not h then
			return false, "Nobody at that desk"
		end
		o.d[x] = nil
		return true, h.nm .. " left the company"
	elseif a == "camp" then
		if not S.Has(s, "mkt") then
			return false, "Hire a Marketing head first"
		end
		if S.CampOn(s) then
			return false, "A campaign is already running"
		end
		local c = S.Pay(s, "mkt") * 5
		if s.cash < c then
			return false, "A campaign costs " .. money(c)
		end
		s.cash -= c
		o.camp = now + 3 * DAY
		return true, "Ad campaign launched: businesses earn 10% more for 3 game days"
	elseif a == "raise" then
		if not S.BY[x] then
			return false, "Unknown desk"
		end
		return S.Ask(s, x, y == true or y == 1, false, ctx.dev)
	elseif a == "deal" then
		return S.Deal(s, x == true or x == 1, now, ctx.dev)
	elseif a == "sweep" then
		if not S.Has(s, "cfo") then
			return false, "Hire a CFO first"
		end
		local i = table.find(S.SW, o.sw or 0) or 1
		o.sw = S.SW[i % #S.SW + 1]
		return true, o.sw > 0 and ("The CFO sweeps cash above %s into the vault every hour"):format(money(o.sw)) or "Profit sweep off"
	end
	return false, "Unknown action"
end

local ui = { tab = "heads" }
S.ui = ui
local function officeUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function act(...)
		kit.act("more", "staff", ...)
	end
	n += 1
	local tb = kit.buttons(kit.row(body, n), 1)
	for _, t in ipairs({ { "heads", "🏢 Departments" }, { "hr", "👷 Staff" }, { "cfo", "💼 CFO" }, { "wr", "📊 Report" } }) do
		kit.pill(tb, t[2], ui.tab == t[1] and "solid" or "ghost", function()
			ui.tab = t[1]
			kit.repaint()
		end)
	end
	local o = type(s.off) == "table" and s.off or {}
	local d = type(o.d) == "table" and o.d or {}
	if ui.tab == "wr" then -- web wrHtml (wave 6): weekly empire report
		for _, l in ipairs(require(Shared:WaitForChild("Report")).Lines(s, now)) do
			txt(l[1], l[2] == "good" and T.good or l[2] == "bad" and T.bad or l[2] == "ink" and T.ink or T.muted)
		end
		return
	end
	if ui.tab == "heads" then
		txt(("Department heads work from your HQ. Salaries %s/day. A head levels up every 24 days (max 5): perks +25%% and salary +10%% a level."):format(kit.money(S.Upkeep(s))))
		if next(s.hq or {}) == nil then
			txt("Open an HQ first: the office lives in your HQ.", T.bad)
		end
		for _, D in ipairs(S.OFD) do
			local h = d[D[1]]
			if not h and not S.Live(s, D[1]) then
				continue
			end
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s %s%s"):format(D[2], D[3], h and (" · " .. h.nm .. " · Lv " .. S.Lv(h, now)) or ""), 13, T.ink, kit.BOLD, 1)
			kit.text(r, D[5], 12, T.muted, kit.SANS, 2)
			local b = kit.buttons(r, 3)
			if h then
				local sv, svy = S.SavT(s, D[1], now)
				kit.text(b, kit.money(S.Pay(s, D[1])) .. "/day" .. ((sv > 0 or svy > 0) and (" · saved %s today, %s yesterday"):format(kit.money(sv), kit.money(svy)) or ""), 11, T.good, kit.MONO, 1)
				if D[1] == "mkt" then
					kit.pill(b, S.CampOn(s) and "Campaign running" or ("Ad campaign " .. kit.money(S.Pay(s, "mkt") * 5)), S.CampOn(s) and "ghost" or "chip", function()
						act("camp")
					end)
				end
				kit.pill(b, "Let go", "ghost", function()
					act("fire", D[1])
				end)
				if (tonumber(h.deal) or 0) > now then
					txt(("🔥 Deal running: perk counts double · %dh left"):format(math.ceil((h.deal - now) / 3600)), T.good)
				end
				if o.ev and o.ev.k == D[1] then
					txt(("💡 %s %s. Pay %s now and this perk counts double for %d game days."):format(h.nm, S.OFEV[D[1]] or "", kit.money(kit.dev and 0 or o.ev.c or 0), S.OFEVD), T.ink)
					n += 1
					local eb = kit.buttons(kit.row(body, n), 1)
					kit.pill(eb, "Yes, do it", "solid", function()
						act("deal", 1)
					end)
					kit.pill(eb, "No thanks", "ghost", function()
						act("deal", 0)
					end)
				end
				if h.ask then
					txt(("💼 Asking for a 10%% raise (%s/day more)."):format(kit.money(S.Pay(s, D[1]) * 0.1)), T.ink)
					n += 1
					local ab = kit.buttons(kit.row(body, n), 1)
					kit.pill(ab, "Give raise", "solid", function()
						act("raise", D[1], 1)
					end)
					kit.pill(ab, "Refuse", "ghost", function()
						act("raise", D[1], 0)
					end)
				end
			else
				kit.pill(b, ("Hire · bonus %s · %s/day"):format(kit.money(S.Sign(s, D[1], kit.dev)), kit.money(D[4])), "solid", function()
					act("hire", D[1])
				end)
			end
		end
		return
	end
	if ui.tab == "hr" then
		txt("Opening hours: Day ×1 income at ×1 wages, Extended ×1.35 at ×1.5, 24h ×1.7 at ×2.2. Each 10% raise adds 4% output; each 10% cut loses 6% and staff may quit.")
		local Retail = require(Shared:WaitForChild("Retail"))
		local any = false
		for _, x in ipairs(s.shops or {}) do
			local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
			if b and c and not Retail.TENANT[x.k] then
				any = true
				n += 1
				local r = kit.row(body, n)
				kit.text(r, ("%s · %s"):format(x.cn or b.name, c.name), 13, T.ink, kit.BOLD, 1)
				if x.nostaff then
					kit.text(r, "No staff: hire them from the business card", 12, T.bad, kit.SANS, 2)
				else
					kit.text(r, ("%s hours · wages %+d%% · %s/hr"):format(S.HR.sched[(x.sch or 0) + 1][1], (x.wadj or 0) * 10, kit.money(Retail.Profit(x, s))), 12, T.muted, kit.MONO, 2)
					local bb = kit.buttons(r, 3)
					kit.pill(bb, "Hours", "chip", function()
						act("sch", x.id)
					end)
					kit.pill(bb, "Pay −", "ghost", function()
						act("dn", x.id)
					end)
					kit.pill(bb, "Pay +", "ghost", function()
						act("up", x.id)
					end)
				end
			end
		end
		if not any then
			txt("Open a business first.")
		end
		return
	end
	if not d.cfo then
		txt("Hire a Finance head (CFO) in Departments to get the daily brief, lower taxes and the profit sweep.")
		return
	end
	local inc = kit.state and require(Shared:WaitForChild("Bank")).IncomeHr(s) or 0
	local debt = 0
	for _, l in ipairs(s.bank and s.bank.loans or {}) do
		debt += l.bal or 0
	end
	debt += s.bank and s.bank.card and s.bank.card.bal or 0
	txt(("💼 %s · CFO · Lv %d"):format(d.cfo.nm, S.Lv(d.cfo, now)), T.ink, 15, kit.BOLD)
	txt(("Daily brief: cash flow %s/day · debt %s · head office salaries %s/day"):format(kit.money(inc), kit.money(debt), kit.money(S.Upkeep(s))), T.good, 12, kit.MONO)
	txt(("Business taxes ×%.2f · loan interest ×%.2f · on-time payments build credit %.1f× as fast"):format(S.TaxK(s), S.CfoCut(s), S.CredK(s)))
	do
		-- web cfoTip: from the replicated market (daily closes)
		local mf = game:GetService("ReplicatedStorage"):FindFirstChild("Market")
		local Market = require(Shared:WaitForChild("Market"))
		local list = {}
		for _, a in ipairs(Market.ASSETS) do
			local v = mf and mf:FindFirstChild(a.s)
			if a.t == "s" and v then
				local h = {}
				for _, c in ipairs(Market.Dec(v:GetAttribute("Days"))) do
					table.insert(h, c.c)
				end
				table.insert(list, { s = a.s, n = a.n, px = v.Value, h = h })
			end
		end
		local tp = S.Tip(list)
		txt(tp and tp.off > 0 and ("📈 Stock tip: %s (%s) trades %.1f%% below its recent average"):format(tp.n or tp.s, tp.s, tp.off) or "📈 Stock tip: nothing looks cheap today", T.ink)
	end
	n += 1
	local r = kit.row(body, n)
	kit.text(r, (o.sw or 0) > 0 and ("Profit sweep: keep %s in cash, the rest goes to the bunker vault each hour (swept so far %s)"):format(kit.money(o.sw), kit.money(o.swT or 0)) or "Profit sweep is off", 12, T.ink, kit.SANS, 1)
	kit.pill(kit.buttons(r, 2), "Change level", "chip", function()
		act("sweep")
	end)
	if not (type(s.bunk) == "table" and (s.bunk.lv or 0) > 0) then
		txt("The sweep needs a bunker with a vault.", T.bad)
	end
end
S.APP = { "hoffice", "Head Office", "0e7490", "🏢" }
S.UI = officeUI
return S

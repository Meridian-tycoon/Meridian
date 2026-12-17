-- Auction house (web AUCL, aucLots, aucBid, aucMult), item shop (web ISH_DEFS, ishE, ishQuote, ishBuy, ishSell),
-- weekly world events (web WEVK, WEVFX, WEVR) and the story chapters (web STORYCH, stUnlock, stJournal).
-- s.auc = {bids = {lot = {amt}}, own = {{k, t, n, inc, pb, lb, city, paid}}, log, wk}; s.ish = {own, val, wk, st, le, mr};
-- s.evt = {s = {week = score}, paid = {week = true}, log, nx = {w, b = {good = $ bought this week}, pb = {good = $ bought last week}}}; s.story = {u = {chapter = day}, j = {{t, d}}}.
-- Roblox: each server has one player's world, so auctions are bid against the rival companies (each has a secret limit that it climbs to
-- through the week) and event rankings are against the same rivals. Event scores come from this save only.
-- Not ported: item financing, truck speed bonus, event price moves for goods, fuel, property and stocks, the Yellow Sea story arc and its choices.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Retail = require(Shared:WaitForChild("Retail"))
local B = { KEY = "baz" }
local DAY = 3600
local RDAY = 86400
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
local function rng(seed)
	local x = seed % 2147483647
	if x <= 0 then
		x += 2147483646
	end
	return function()
		x = x * 16807 % 2147483647
		return (x - 1) / 2147483646
	end
end

-- ---------- auctions ----------
B.AUCL = {
	{ k = "opera", t = "b", n = "Old Opera House", base = 6e7, inc = 4e5 }, { k = "vault", t = "b", n = "Gold Vault Bank", base = 9e7, inc = 6e5 }, { k = "casino", t = "b", n = "Grand Royale Casino", base = 1.2e8, inc = 8e5 },
	{ k = "tower", t = "b", n = "Glass Spire Tower", base = 1.5e8, inc = 1e6 }, { k = "studio", t = "b", n = "Silver Screen Studio", base = 8e7, inc = 5.2e5 }, { k = "vineyard", t = "b", n = "Château Vineyard", base = 5e7, inc = 3.2e5 },
	{ k = "aurora", t = "y", n = "Superyacht Aurora", base = 4e7, pb = 0.02 }, { k = "leviathan", t = "y", n = "Superyacht Leviathan", base = 7e7, pb = 0.03 }, { k = "seraph", t = "y", n = "Superyacht Seraph", base = 3e7, pb = 0.015 }, { k = "tempest", t = "y", n = "Superyacht Tempest", base = 5.5e7, pb = 0.025 },
	{ k = "arch", t = "l", n = "Triumphal Arch", base = 9e7, lb = 0.1 }, { k = "clock", t = "l", n = "Clock Tower", base = 7e7, lb = 0.08 }, { k = "bridge", t = "l", n = "Golden Bridge", base = 1.1e8, lb = 0.12 }, { k = "statue", t = "l", n = "Harbour Statue", base = 8e7, lb = 0.09 },
}
B.AUCT = { b = { "🏛️", "Rare building" }, y = { "🛥️", "Superyacht" }, l = { "🗽", "City landmark" } }
B.AUCCAP = { y = 0.1, l = 0.3 }
function B.Wk(t)
	return math.floor(((t or os.time()) / RDAY - 4) / 7)
end
function B.WkEnd(w)
	return ((w + 1) * 7 + 4) * RDAY
end
local lotCache = {}
function B.Lots(w)
	w = w or B.Wk()
	if lotCache[w] then
		return lotCache[w]
	end
	local r, pool, out = rng(90001 + w * 7919), table.clone(B.AUCL), {}
	for i = 1, 3 do
		local x = table.remove(pool, 1 + math.floor(r() * #pool))
		local o = table.clone(x)
		o.id, o.wk, o.i = w .. "_" .. i, w, i
		if o.t == "l" then
			o.city = 1 + math.floor(r() * #Data.Cities)
			o.n = Data.Cities[o.city].name .. " " .. o.n
		end
		o.top = math.floor(o.base * (1.15 + r() * 1.5)) -- the rivals' secret limit
		o.who = Retail.RIVALS[1 + math.floor(r() * #Retail.RIVALS)].n
		table.insert(out, o)
	end
	lotCache = { [w] = out }
	return out
end
-- what the rival bidder has on the table right now
function B.Rival(o, now)
	local t0 = B.WkEnd(o.wk) - 7 * RDAY
	local p = math.clamp((now - t0) / (7 * RDAY), 0, 1)
	return math.floor(o.base * 0.6 + (o.top - o.base * 0.6) * p ^ 0.7)
end
function B.Auc(s)
	local a = type(s.auc) == "table" and s.auc or {}
	s.auc = a
	a.bids = a.bids or {}
	a.own = a.own or {}
	a.log = a.log or {}
	return a
end
function B.MinBid(s, o, now)
	local mine = (type(s.auc) == "table" and s.auc.bids and s.auc.bids[o.id] or {}).amt or 0
	local hi = math.max(mine, B.Rival(o, now))
	return math.max(o.base, math.floor(hi * 1.05) + 1)
end
function B.Perk(o)
	return o.t == "b" and ("+%s/day income"):format(money(o.inc)) or o.t == "y" and ("Prestige · +%.1f%% profit everywhere"):format(o.pb * 100) or ("+%d%% profit in %s"):format(o.lb * 100, Data.Cities[o.city] and Data.Cities[o.city].name or "its city")
end
function B.AucMult(s, ci)
	local a = s.auc
	if type(a) ~= "table" or type(a.own) ~= "table" or #a.own == 0 then
		return 1
	end
	local y, l = 0, 0
	for _, o in ipairs(a.own) do
		if o.t == "y" then
			y += o.pb or 0
		elseif o.t == "l" and o.city == ci then
			l += o.lb or 0
		end
	end
	return 1 + math.min(B.AUCCAP.y, y) + math.min(B.AUCCAP.l, l)
end
local function aucLog(a, m, now)
	table.insert(a.log, 1, { t = now, m = m })
	while #a.log > 20 do
		table.remove(a.log)
	end
end
local function aucTick(s, log, now)
	if type(s.auc) ~= "table" then
		return
	end
	local a = B.Auc(s)
	local w = B.Wk(now)
	for id, b in pairs(a.bids) do
		local lw = tonumber(id:match("^(-?%d+)_"))
		local o
		for _, x in ipairs(B.Lots(lw)) do
			if x.id == id then
				o = x
			end
		end
		if not o then
			s.cash += b.amt
			a.bids[id] = nil
		elseif lw < w then
			a.bids[id] = nil
			if b.amt > o.top then
				local won = { k = o.k, t = o.t, n = o.n, inc = o.inc, pb = o.pb, lb = o.lb, city = o.city, paid = b.amt }
				table.insert(a.own, won)
				aucLog(a, ("Won %s for %s"):format(o.n, money(b.amt)), now)
				table.insert(log, ("🔨 Sold! %s is yours for %s · %s"):format(o.n, money(b.amt), B.Perk(o)))
			else
				s.cash += b.amt
				aucLog(a, ("Lost %s to %s"):format(o.n, o.who), now)
				table.insert(log, ("🔨 %s went to %s. Your %s is back"):format(o.n, o.who, money(b.amt)))
			end
		elseif B.Rival(o, now) > b.amt then
			s.cash += b.amt
			a.bids[id] = nil
			aucLog(a, ("Outbid on %s by %s"):format(o.n, o.who), now)
			table.insert(log, ("🔨 %s outbid you on %s. Your %s is back"):format(o.who, o.n, money(b.amt)))
		end
	end
end

-- ---------- item shop ----------
B.CATS = { { "veh", "Vehicles" }, { "mac", "Machinery" }, { "upg", "Upgrades" }, { "fac", "Facilities" }, { "tec", "Tech" } }
local DEFS = {
	{ "pickup", "veh", "Light pickup", "Adds a contract truck; small loads pay a little less.", 16000, 5, 6, 1, "", "", { pay = -0.08 }, 1 },
	{ "box", "veh", "Box truck", "The all-rounder. Adds a truck; slightly bigger loads.", 38000, 12, 5, 1, "", "pickup", { pay = 0.05 }, 1 },
	{ "semi", "veh", "Semi-trailer", "Big loads. Adds a truck.", 95000, 30, 3, 2, "", "box", { pay = 0.32 }, 1 },
	{ "reefer", "veh", "Refrigerated semi", "Premium freight rates. Adds a truck.", 150000, 48, 2, 3, "logi", "semi", { pay = 0.45 }, 1 },
	{ "roadtrain", "veh", "Road train", "Triple trailers. Adds two trucks and heavy loads.", 420000, 120, 2, 4, "container", "reefer", { pay = 0.38 }, 2 },
	{ "convoy", "veh", "Autonomous convoy", "Driverless platoon. Adds three trucks, best paid.", 1400000, 320, 1, 5, "robotics", "roadtrain", { pay = 0.5 }, 3 },
	{ "tractor", "mac", "Tractor", "Farms and ranches produce 10% more.", 60000, 14, 3, 1, "", "", { farm = 0.10 } },
	{ "combine", "mac", "Combine harvester", "Farms and ranches produce 20% more.", 210000, 40, 2, 2, "mechfarm", "tractor", { farm = 0.20 } },
	{ "rig", "mac", "Drill rig", "Mines and wells produce 10% more.", 90000, 22, 3, 1, "", "", { mine = 0.10 } },
	{ "tbm", "mac", "Tunnel boring machine", "Mines and wells produce 30% more.", 480000, 100, 1, 3, "", "rig", { mine = 0.30 } },
	{ "cnc", "mac", "CNC machining line", "Factories produce 8% more.", 150000, 35, 2, 2, "", "", { fac = 0.08 } },
	{ "cells", "mac", "Robot assembly cells", "Factories produce 18% more.", 700000, 160, 2, 3, "robotics", "cnc", { fac = 0.18 } },
	{ "genset", "mac", "Backup generator", "Every farm, mine and factory produces 3% more.", 55000, 18, 3, 1, "", "", { farm = 0.03, mine = 0.03, fac = 0.03 } },
	{ "pos", "upg", "Point-of-sale terminals", "Shops, carts and restaurants earn 4% more.", 24000, 4, 4, 1, "", "", { ret = 0.04 } },
	{ "crm", "upg", "Customer analytics", "Shops, carts and restaurants earn 6% more.", 180000, 30, 2, 2, "", "pos", { ret = 0.06 } },
	{ "academy", "upg", "Staff training academy", "Every business you own earns 2.5% more.", 70000, 12, 2, 1, "", "", { biz = 0.025 } },
	{ "erp", "upg", "ERP software", "Every business you own earns 4% more.", 260000, 45, 1, 3, "semis", "", { biz = 0.04 } },
	{ "autoproc", "upg", "Process automation", "Every business you own earns 6% more.", 900000, 150, 1, 4, "robotics", "erp", { biz = 0.06 } },
	{ "racking", "fac", "Pallet racking", "+20% warehouse capacity in every depot.", 32000, 8, 4, 1, "", "", { wh = 0.20 } },
	{ "cold", "fac", "Cold storage hall", "+35% warehouse capacity in every depot.", 240000, 55, 2, 2, "", "racking", { wh = 0.35 } },
	{ "asrs", "fac", "Automated storage (AS/RS)", "+80% warehouse capacity in every depot.", 950000, 190, 1, 4, "robotics", "cold", { wh = 0.80 } },
	{ "solar", "fac", "Solar array", "Land operations cost 7% less to run.", 340000, 0, 2, 2, "renew", "", { upk = 0.07 } },
	{ "lab", "tec", "Research bench", "+1.5 research points per day.", 55000, 15, 3, 1, "", "", { rp = 1.5 } },
	{ "cluster", "tec", "Compute cluster", "+5 research points per day.", 380000, 90, 2, 3, "semis", "lab", { rp = 5 } },
	{ "telem", "tec", "Telemetry network", "+6 research points per day and every business earns 2% more.", 1200000, 260, 1, 4, "aero", "cluster", { rp = 6, biz = 0.02 } },
}
B.ISH, B.ISHC = {}, {}
for _, a in ipairs(DEFS) do
	local i = { k = a[1], cat = a[2], n = a[3], d = a[4], cost = a[5], up = a[6], lim = a[7], sz = a[8], tech = a[9], prev = a[10], eff = a[11], tr = a[12] or 0 }
	table.insert(B.ISH, i)
	B.ISHC[i.k] = i
end
B.CAP = { biz = 0.25, ret = 0.4, farm = 0.6, mine = 0.6, fac = 0.6, wh = 3, upk = 0.35, rp = 40, pay = 0.6 }
B.DIM, B.SELL, B.PB = 0.6, 0.5, 50
B.RET = { shop = true, rest = true, smkt = true }
function B.Ish(s)
	local x = type(s.ish) == "table" and s.ish or {}
	s.ish = x
	x.own = x.own or {}
	x.val = x.val or {}
	x.st = x.st or {}
	return x
end
local function dim(n)
	return n > 0 and 1 + B.DIM * (n - 1) or 0
end
function B.E(s)
	local e = { biz = 0, ret = 0, farm = 0, mine = 0, fac = 0, wh = 0, upk = 0, rp = 0, pay = 0 }
	local x = s and s.ish
	if type(x) ~= "table" or type(x.own) ~= "table" then
		return e
	end
	local p, tr = 0, math.max(1, s.lg and s.lg.trucks or 2)
	for _, i in ipairs(B.ISH) do
		local n = x.own[i.k] or 0
		if n > 0 then
			for k, v in pairs(i.eff) do
				if k ~= "pay" then
					e[k] += v * dim(n)
				end
			end
			if i.tr > 0 then
				p += n * i.tr * (i.eff.pay or 0)
			end
		end
	end
	for k, c in pairs(B.CAP) do
		e[k] = math.min(c, e[k])
	end
	e.pay = math.clamp(p / tr, -0.3, B.CAP.pay)
	return e
end
function B.IshUpkeep(s)
	local u = 0
	for _, i in ipairs(B.ISH) do
		u += i.up * ((s.ish and s.ish.own and s.ish.own[i.k]) or 0)
	end
	return u
end
function B.Size(s)
	local m = 1
	for _, x in ipairs(s.shops or {}) do
		local c = Data.Cities[x.city]
		m = math.max(m, c and c.size or 1)
	end
	for _, x in ipairs(s.biz or {}) do
		local c = Data.Cities[x.city]
		m = math.max(m, c and c.size or 1)
	end
	return m
end
local function week(now)
	return math.floor(math.floor(now / DAY) / 7)
end
function B.Mk(cat, now)
	local x = 1
	for j, c in ipairs(B.CATS) do
		if c[1] == cat then
			x = j
		end
	end
	local d = math.floor(now / DAY)
	return 1 + 0.12 * math.sin(week(now) * 1.3 + x * 2.1) + 0.05 * math.sin(d * 0.7 + x)
end
local pc = { t = 0 }
local function profits(s)
	local now = os.time()
	if pc.t == now and pc.s == s then
		return pc.all, pc.ret
	end
	local all, ret = 0, 0
	for _, x in ipairs(s.shops or {}) do
		local p = math.max(0, Retail.Profit(x, s))
		all += p
		if Retail.CARTS[x.k] or B.RET[x.k] then
			ret += p
		end
	end
	pc = { t = now, s = s, all = all, ret = ret }
	return all, ret
end
-- business upgrades are priced by what they would earn you (web ishScale: about 50 days to pay back)
function B.Scale(s, i)
	if not (i.eff.biz or i.eff.ret) then
		return 1
	end
	local all, ret = profits(s)
	local gain = (i.eff.biz or 0) * all + (i.eff.ret or 0) * ret
	return math.max(0.1, gain * B.PB / i.cost)
end
function B.Quote(s, i, q, now)
	local n = (s.ish and s.ish.own and s.ish.own[i.k]) or 0
	local t, mk, sc = 0, B.Mk(i.cat, now), B.Scale(s, i)
	for j = 0, q - 1 do
		t += i.cost * sc * mk * 1.05 ^ (n + j)
	end
	local disc = q >= 10 and 0.12 or q >= 5 and 0.08 or q >= 3 and 0.04 or 0
	return math.floor(t * (1 - disc) + 0.5)
end
function B.Req(s, i)
	local m = {}
	if i.sz > B.Size(s) then
		table.insert(m, ("a business in a size %d+ city"):format(i.sz))
	end
	if i.tech ~= "" and not (s.tech and s.tech[i.tech]) then
		local nm = i.tech
		for _, t in ipairs(Data.Tech or {}) do
			if t.key == i.tech then
				nm = t.name
			end
		end
		table.insert(m, "research: " .. nm)
	end
	if i.prev ~= "" and ((s.ish and s.ish.own and s.ish.own[i.prev]) or 0) < 1 then
		table.insert(m, "own a " .. string.lower(B.ISHC[i.prev].n))
	end
	return m
end
function B.Left(s, i, now)
	local x = s.ish
	if type(x) ~= "table" or x.wk ~= week(now) then
		return i.lim
	end
	return math.max(0, i.lim - ((x.st or {})[i.k] or 0))
end
-- hooks
function B.ShopMult(s, k, ci)
	if not s then
		return 1
	end
	local m = 1
	if s.ish then
		local e = B.E(s)
		m *= 1 + e.biz + ((Retail.CARTS[k] or B.RET[k]) and e.ret or 0)
	end
	if s.auc then
		m *= B.AucMult(s, ci)
	end
	return m * B.EvBiz(k)
end
function B.OutMult(s, cat)
	if not (s and s.ish) then
		return 1
	end
	local e = B.E(s)
	return 1 + ((cat == "Farm" or cat == "Ranch") and e.farm or cat == "Mine" and e.mine or cat == "Factory" and e.fac or 0)
end
function B.UpMult(s)
	return s and s.ish and (1 - B.E(s).upk) or 1
end
function B.WhMult(s)
	return s and s.ish and (1 + B.E(s).wh) or 1
end

-- ---------- weekly world events ----------
B.WEVK = {
	{ k = "rush", n = "Freight Rush", i = "🚚", goal = 250000, how = "Deliver haulage contracts. Score = what your contract trucks earn.", fx = "Trucking, railways, seaports and airlines +15% income" },
	{ k = "tour", n = "Tourism Week", i = "🏖️", goal = 400000, how = "Run tourism businesses. Score = what your hotels, restaurants, casinos, airlines, airports, taxis, buses and street carts earn.", fx = "Those businesses +20% income" },
	{ k = "harvest", n = "Harvest Festival", i = "🌾", goal = 100000, how = "Sell farm goods on the market. Score = sale value of wheat, corn, cattle, flour, beef, bread and burgers, minus what you paid on the market for the same good this week or last.", fx = "Street carts, corner shops and restaurants +10% income" },
	{ k = "build", n = "Construction Boom", i = "🏗️", goal = 150000, how = "Build. Score = what you spend on business upgrades.", fx = "A week for builders" },
	{ k = "tech", n = "Tech Boom", i = "💻", goal = 50000, how = "Trade on the Stocks app. Score = realised profit when you sell above what you paid.", fx = "A week for traders" },
	{ k = "oil", n = "Oil Shock", i = "🛢️", goal = 150000, how = "Sell crude oil and fuel on the market. Score = sale value, minus what you paid on the market for the same good this week or last.", fx = "A week for oil sellers" },
}
local TOUR = { hotel = 0.2, rest = 0.2, casino = 0.2, airline = 0.2, airport = 0.2, taxico = 0.2, busline = 0.2 }
for k in pairs(Retail.CARTS) do
	TOUR[k] = 0.2
end
local HARV = { shop = 0.1, rest = 0.1 }
for k in pairs(Retail.CARTS) do
	HARV[k] = 0.1
end
B.WEVFX = { rush = { biz = { trucking = 0.15, rail = 0.15, port = 0.15, airline = 0.15 } }, tour = { biz = TOUR }, harvest = { biz = HARV, goods = { wheat = true, corn = true, cattle = true, flour = true, beef = true, bread = true, burgers = true } }, build = {}, tech = {}, oil = { goods = { oil = true, fuel = true } } }
B.WEVR = { { a = 1, b = 1, pct = 0.03, min = 250000, t = "🏆", n = "Champion" }, { a = 2, b = 2, pct = 0.02, min = 150000, t = "🥈", n = "Runner-up" }, { a = 3, b = 3, pct = 0.015, min = 100000, t = "🥉", n = "Third place" }, { a = 4, b = 5, pct = 0.01, min = 60000, t = "🎖️", n = "Top 5" }, { a = 6, b = 10, pct = 0.005, min = 30000, t = "🎗️", n = "Top 10" } }
B.WEVRCAP, B.WEVGB, B.WEVCAP = 2.5e8, { pct = 0.005, min = 20000, cap = 5e7 }, 5e6
function B.EvCur(now)
	now = now or os.time()
	local w = B.Wk(now)
	local t0, t1 = (w * 7 + 4) * RDAY, (w * 7 + 10) * RDAY
	if now >= t0 and now < t1 then
		return { w = w, e = B.WEVK[(w * 5) % 6 + 1], t0 = t0, t1 = t1 }
	end
	return nil
end
function B.EvBiz(k)
	local c = B.EvCur()
	local f = c and B.WEVFX[c.e.k].biz
	return f and f[k] and 1 + f[k] or 1
end
function B.Evt(s)
	local E = type(s.evt) == "table" and s.evt or {}
	s.evt = E
	E.s = E.s or {}
	E.paid = E.paid or {}
	E.log = E.log or {}
	return E
end
function B.Score(s, k, v)
	if not (type(v) == "number" and v > 0 and v < math.huge) then
		return
	end
	local c = B.EvCur()
	if not c or c.e.k ~= k then
		return
	end
	local E = B.Evt(s)
	local key = tostring(c.w)
	E.s[key] = math.min(B.WEVCAP, (E.s[key] or 0) + v / 1000)
end
-- anti-farm ledger (web wevLed/wevBuy/wevSale): market spend per good this week and last offsets Harvest/Oil sale scores,
-- so buying goods and selling them straight back scores nothing (the 15% buy markup makes the net negative)
local function evLed(s)
	local E = B.Evt(s)
	local w = B.Wk(os.time())
	local L = type(E.nx) == "table" and E.nx or { w = w, b = {}, pb = {} }
	E.nx = L
	if L.w ~= w then
		L.pb = (L.w == w - 1 and type(L.b) == "table") and L.b or {}
		L.b, L.w = {}, w
	end
	L.b = type(L.b) == "table" and L.b or {}
	L.pb = type(L.pb) == "table" and L.pb or {}
	return L
end
-- server hooks: a market buy, a market sale and an upgrade
function B.Bought(s, good, v)
	if type(v) == "number" and v > 0 and v < math.huge then
		local L = evLed(s)
		L.b[good] = (L.b[good] or 0) + v
	end
end
function B.Sale(s, good, v)
	local c = B.EvCur()
	local g = c and B.WEVFX[c.e.k].goods
	if g and g[good] and type(v) == "number" and v > 0 then
		local L = evLed(s)
		for _, m in ipairs({ L.pb, L.b }) do
			local o = math.min(v, m[good] or 0)
			if o > 0 then
				m[good] -= o
				v -= o
			end
		end
		B.Score(s, c.e.k, v)
	end
end
function B.Spend(s, v)
	B.Score(s, "build", v)
end
-- the rival companies' scores for a week (fixed per week)
function B.EvBoard(w, mine)
	local e = B.WEVK[(w * 5) % 6 + 1]
	local r, rows = rng(31337 + w * 104729), {}
	for _, x in ipairs(Retail.RIVALS) do
		table.insert(rows, { n = x.n, s = math.floor(e.goal * (0.02 + r() * 0.18)) })
	end
	table.insert(rows, { n = "You", s = math.floor(mine or 0), me = true })
	table.sort(rows, function(a, b)
		return a.s > b.s
	end)
	local tot, rank = 0, #rows
	for i, x in ipairs(rows) do
		tot += x.s
		if x.me then
			rank = i
		end
	end
	return rows, rank, tot, e
end
local function evTick(s, log, ctx)
	local now = ctx.now
	local c = B.EvCur(now)
	if c then
		local E = B.Evt(s)
		if c.e.k == "tour" and ctx.hours then
			local t = 0
			for _, x in ipairs(s.shops or {}) do
				if TOUR[x.k] then
					t += math.max(0, Retail.Profit(x, s))
				end
			end
			B.Score(s, "tour", t * ctx.hours)
		end
		local le = s.lg and s.lg.earned or 0
		if E.le and le > E.le then
			B.Score(s, "rush", le - E.le)
		end
		E.le = le
		local mr = s.mkt and s.mkt.realized or 0
		if E.mr and mr > E.mr then
			B.Score(s, "tech", mr - E.mr)
		end
		E.mr = mr
	end
	if type(s.evt) ~= "table" then
		return
	end
	local E = B.Evt(s)
	for key, sc in pairs(E.s) do
		local w = tonumber(key)
		if w and now >= (w * 7 + 10) * RDAY and not E.paid[key] then
			E.paid[key] = true
			local _, rank, tot, e = B.EvBoard(w, sc)
			local pay, title = 0, nil
			if sc > 0 then
				for _, R in ipairs(B.WEVR) do
					if rank >= R.a and rank <= R.b then
						pay = math.min(B.WEVRCAP, math.max(R.min, math.floor((ctx.nw or 0) * R.pct)))
						title = R.t .. " " .. R.n
					end
				end
				if tot >= e.goal then
					pay += math.min(B.WEVGB.cap, math.max(B.WEVGB.min, math.floor((ctx.nw or 0) * B.WEVGB.pct)))
				end
			end
			if pay > 0 then
				s.cash += pay
				table.insert(log, ("%s %s is over: you placed #%d%s · reward %s"):format(e.i, e.n, rank, title and (" (" .. title .. ")") or "", money(pay)))
			end
			table.insert(E.log, 1, { w = w, k = e.k, rank = rank, s = math.floor(sc), pay = pay })
			while #E.log > 8 do
				table.remove(E.log)
			end
		end
	end
	for key in pairs(E.s) do
		if E.paid[key] and tonumber(key) < B.Wk(now) - 2 then
			E.s[key], E.paid[key] = nil, nil
		end
	end
end

-- ---------- story ----------
local function anyWar(s, min)
	local n = 0
	for _, w in ipairs(s.wars or {}) do
		if type(w) == "table" and (w.l or 0) >= min then
			n += 1
		end
	end
	return n
end
local YS = { Japan = true, ["South Korea"] = true, China = true }
B.STORY = {
	{ id = "pro", t = "Prologue: the Long Calm is over", w = function() return true end, x = "For thirty years after the Halden Accords the world traded more than it fought, and eight giant companies grew so large people joked they were the real governments. Then crop failures, a debt panic and close elections brought old border quarrels back. Money nobody will sign their name to now flows to whoever is ready to escalate. The press calls it the Quiet Ledger. You arrive with a food cart and a bank balance." },
	{ id = "mil", t = "Chapter 1: A name in the city", w = function(_, ctx) return (ctx.nw or 0) >= 1e6 end, x = "Your first million. The boardrooms of the eight giants have started to notice a new name on the ledger, and so has a man who only calls himself Mr Gray." },
	{ id = "riv", t = "Chapter 2: Boardroom rivalries", w = function(s)
		for _, x in ipairs(s.shops or {}) do
			if #Retail.RivalsIn(s, x.city) > 0 then
				return true
			end
		end
		return false
	end, x = "The giant companies are at each other's throats, and their chiefs settle scores in the cities you share. Profits there are never quite safe while a feud runs." },
	{ id = "ys", t = "Chapter 3: The Kestrel Shoal", w = function(s)
		for _, w in ipairs(s.wars or {}) do
			if type(w) == "table" and YS[w.a] and YS[w.b] then
				return true
			end
		end
		return false
	end, x = "A boat is rammed off the Kestrel Shoal in the Yellow Sea. Japan, South Korea and China trade protests, and Talia Okonjo in Busan writes down two facts and one rumour: the crew was not fishing." },
	{ id = "off", t = "Chapter 4: Mr Gray calls", w = function(s) return type(s.ug) == "table" or type(s.cspy) == "table" end, x = "\"Good afternoon. No names. Six days.\" Mr Gray offers anonymous money to whoever will push a quarrel further. Taking it, or not, is now part of your story." },
	{ id = "gov", t = "Chapter 5: In office", w = function(s) return s.pol ~= nil and (s.pol.r or -1) >= 0 end, x = "You hold public office. Wars, taxes and treaties are no longer things that happen to your business; some of them are now your decision." },
	{ id = "war", t = "Chapter 6: The first war", w = function(s) return anyWar(s, 4) > 0 end, x = "The Long Calm is properly over: two neighbours are at war. Generals report captures and holds, markets swing, and anonymous money clears the Notary on both sides of the line." },
	{ id = "aft", t = "Chapter 7: Aftermath", w = function(s) return type(s.story) == "table" and s.story.u ~= nil and s.story.u.war ~= nil and anyWar(s, 4) == 0 end, x = "The war ends in an accord, a shaky ceasefire or a changed map. Nobody calls it peace, and the Counting House is already tallying who paid for what." },
	{ id = "ww", t = "Chapter 8: The Long Calm Breaks", w = function(s) return anyWar(s, 4) >= 6 end, x = "Six wars at once, and the alliances drag in everyone else. Markets crash, fuel doubles in price, and every newsroom on Earth runs the same two words. Talia Okonjo files from Busan every night. When it ends, the world will be counting who held and who folded." },
}
local function storyTick(s, log, ctx)
	local st = type(s.story) == "table" and s.story or {}
	s.story = st
	st.u = st.u or {}
	st.j = st.j or {}
	for _, c in ipairs(B.STORY) do
		if st.u[c.id] == nil then
			local ok, r = pcall(c.w, s, ctx)
			if ok and r then
				st.u[c.id] = s.days or 0
				if c.id ~= "pro" then
					table.insert(st.j, 1, { t = c.t, d = s.days or 0 })
					while #st.j > 60 do
						table.remove(st.j)
					end
					table.insert(log, "📖 " .. c.t .. " · open Story on your phone")
				end
			end
		end
	end
end

function B.Income(s)
	local t = 0
	for _, o in ipairs(type(s.auc) == "table" and s.auc.own or {}) do
		if o.t == "b" then
			t += o.inc or 0
		end
	end
	return t - B.IshUpkeep(s)
end
function B.Worth(s)
	local t = 0
	if type(s.auc) == "table" then
		for _, o in ipairs(s.auc.own or {}) do
			t += (o.paid or 0) * 0.6
		end
		for _, b in pairs(s.auc.bids or {}) do
			t += b.amt or 0
		end
	end
	if type(s.ish) == "table" then
		for _, v in pairs(s.ish.val or {}) do
			t += v * B.SELL
		end
	end
	return t
end
function B.Tick(s, log, ctx)
	aucTick(s, log, ctx.now)
	evTick(s, log, ctx)
	storyTick(s, log, ctx)
	if type(s.ish) == "table" then
		local x = B.Ish(s)
		local e = B.E(s)
		if e.rp > 0 and ctx.hours then
			s.rp = (s.rp or 0) + e.rp * ctx.hours
		end
		-- vehicle pay bonus on what the contract trucks earned since the last tick
		local le = s.lg and s.lg.earned or 0
		if x.le and le > x.le and e.pay ~= 0 then
			s.cash += (le - x.le) * e.pay
		end
		x.le = le
	end
end
function B.Act(s, ctx, a, x, y)
	local now = ctx.now
	if a == "bid" then
		local o = B.Lots(B.Wk(now))[tonumber(x) or 0]
		local amt = math.floor(tonumber(y) or 0)
		if not o then
			return false, "No such lot"
		end
		local A = B.Auc(s)
		local mine = A.bids[o.id] and A.bids[o.id].amt or 0
		local min = B.MinBid(s, o, now)
		if amt < min then
			return false, "The lowest bid now is " .. money(min)
		end
		if s.cash + mine < amt then
			return false, "Not enough cash for that bid"
		end
		s.cash -= amt - mine
		A.bids[o.id] = { amt = amt }
		return true, ("🔨 You lead %s with %s. It is held until the hammer falls"):format(o.n, money(amt))
	elseif a == "ibuy" then
		local i = B.ISHC[x]
		local q = math.clamp(math.floor(tonumber(y) or 1), 1, 10)
		if not i then
			return false, "Unknown item"
		end
		local S = B.Ish(s)
		if S.wk ~= week(now) then
			S.wk, S.st = week(now), {}
		end
		if #B.Req(s, i) > 0 then
			return false, "Needs: " .. table.concat(B.Req(s, i), ", ")
		end
		if q > B.Left(s, i, now) then
			return false, "Not enough stock this week"
		end
		local tot = B.Quote(s, i, q, now)
		if s.cash < tot then
			return false, "Needs " .. money(tot)
		end
		s.cash -= tot
		S.own[i.k] = (S.own[i.k] or 0) + q
		S.val[i.k] = (S.val[i.k] or 0) + tot
		S.st[i.k] = (S.st[i.k] or 0) + q
		if i.tr > 0 and type(s.lg) == "table" then
			s.lg.trucks = (s.lg.trucks or 2) + i.tr * q
		end
		return true, ("Bought %d × %s for %s"):format(q, i.n, money(tot))
	elseif a == "isell" then
		local i = B.ISHC[x]
		local S = B.Ish(s)
		local n = i and S.own[i.k] or 0
		if n < 1 then
			return false, "Nothing to sell"
		end
		for _, j in ipairs(B.ISH) do
			if j.prev == i.k and (S.own[j.k] or 0) > 0 and n == 1 then
				return false, ("Sell your %s first"):format(string.lower(j.n))
			end
		end
		local v = math.floor((S.val[i.k] or 0) / n * B.SELL)
		S.val[i.k] = (S.val[i.k] or 0) * (n - 1) / n
		S.own[i.k] = n - 1
		s.cash += v
		if i.tr > 0 and type(s.lg) == "table" then
			s.lg.trucks = math.max(2, (s.lg.trucks or 2) - i.tr)
		end
		return true, ("Sold a %s for %s"):format(string.lower(i.n), money(v))
	end
	return false, "Unknown action"
end

-- ---------- phone screens ----------
local ui = { cat = "veh", bid = {} }
B.ui = ui
local function left(sec)
	sec = math.max(0, sec)
	local d = math.floor(sec / RDAY)
	return d > 0 and ("%dd %dh"):format(d, math.floor(sec % RDAY / 3600)) or sec >= 3600 and ("%.1f h"):format(sec / 3600) or ("%d min"):format(math.ceil(sec / 60))
end
local function head(body, kit)
	local n = 0
	return function(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or kit.T.muted, font or kit.SANS, n)
	end, function()
		n += 1
		return n
	end
end
local function auctionUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local txt, nx = head(body, kit)
	local a = type(s.auc) == "table" and s.auc or {}
	local w = B.Wk(now)
	txt("🔨 Auction house", T.ink, 15, kit.BOLD)
	txt(("Three one-of-a-kind lots a week, bid against the rival companies. Your bid is held until you are outbid or the hammer falls in %s."):format(left(B.WkEnd(w) - now)))
	for i, o in ipairs(B.Lots(w)) do
		local mine = a.bids and a.bids[o.id] and a.bids[o.id].amt
		local riv = B.Rival(o, now)
		local min = B.MinBid(s, o, now)
		ui.bid[i] = math.max(ui.bid[i] or 0, min)
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s"):format(B.AUCT[o.t][1], o.n), 13, T.ink, kit.BOLD, 1)
		kit.text(r, ("%s · %s"):format(B.AUCT[o.t][2], B.Perk(o)), 12, T.good, kit.SANS, 2)
		kit.text(r, mine and ("You lead with %s · %s is at %s"):format(kit.money(mine), o.who, kit.money(riv)) or ("%s leads with %s"):format(o.who, kit.money(math.max(riv, o.base * 0.6))), 12, mine and T.accent or T.muted, kit.MONO, 3)
		local b = kit.buttons(r, 4)
		kit.pill(b, "+5%", "ghost", function()
			ui.bid[i] = math.floor(ui.bid[i] * 1.05)
			kit.repaint()
		end)
		kit.pill(b, "+25%", "ghost", function()
			ui.bid[i] = math.floor(ui.bid[i] * 1.25)
			kit.repaint()
		end)
		kit.pill(b, "Bid " .. kit.money(ui.bid[i]), "solid", function()
			local v = ui.bid[i]
			ui.bid[i] = nil
			kit.act("more", "baz", "bid", i, v)
		end)
	end
	if #(a.own or {}) > 0 then
		kit.section(body, "Your collection", nx())
		for _, o in ipairs(a.own) do
			txt(("%s %s · %s · paid %s"):format(B.AUCT[o.t][1], o.n, B.Perk(o), kit.money(o.paid or 0)), T.ink)
		end
	end
	for _, l in ipairs(a.log or {}) do
		txt("· " .. l.m)
	end
end
local function shopUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local txt, nx = head(body, kit)
	local own = type(s.ish) == "table" and s.ish.own or {}
	local e = B.E(s)
	txt("🛒 Item shop", T.ink, 15, kit.BOLD)
	txt(("Upkeep %s/day · business +%.1f%% · retail +%.1f%% · farms +%d%% · mines +%d%% · factories +%d%% · depots +%d%% · research +%.1f/day"):format(kit.money(B.IshUpkeep(s)), e.biz * 100, e.ret * 100, e.farm * 100, e.mine * 100, e.fac * 100, e.wh * 100, e.rp), T.good, 12, kit.MONO)
	local tb = kit.buttons(kit.row(body, nx()), 1)
	for _, c in ipairs(B.CATS) do
		kit.pill(tb, c[2], ui.cat == c[1] and "solid" or "ghost", function()
			ui.cat = c[1]
			kit.repaint()
		end)
	end
	txt(("Prices move each week (now ×%.2f). Each extra copy costs 5%% more and adds 60%% of the first one's effect. Stock refills every 7 days."):format(B.Mk(ui.cat, now)))
	for _, i in ipairs(B.ISH) do
		if i.cat == ui.cat then
			local n = own[i.k] or 0
			local req = B.Req(s, i)
			local r = kit.row(body, nx())
			kit.text(r, ("%s%s"):format(i.n, n > 0 and (" ×" .. n) or ""), 13, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s Upkeep %s/day · %d in stock"):format(i.d, kit.money(i.up), B.Left(s, i, now)), 12, T.muted, kit.SANS, 2)
			local b = kit.buttons(r, 3)
			if #req > 0 then
				kit.text(b, "Needs: " .. table.concat(req, ", "), 11, T.bad, kit.SANS, 1)
			else
				kit.pill(b, "Buy " .. kit.money(B.Quote(s, i, 1, now)), "solid", function()
					kit.act("more", "baz", "ibuy", i.k, 1)
				end)
			end
			if n > 0 then
				kit.pill(b, "Sell", "ghost", function()
					kit.act("more", "baz", "isell", i.k)
				end)
			end
		end
	end
end
local function eventsUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local txt, nx = head(body, kit)
	local E = type(s.evt) == "table" and s.evt or {}
	local c = B.EvCur(now)
	if not c then
		local w = B.Wk(now)
		local e = B.WEVK[((w + 1) * 5) % 6 + 1]
		txt("🌍 World events", T.ink, 15, kit.BOLD)
		txt(("Rest day. Next: %s %s starts in %s."):format(e.i, e.n, left((w * 7 + 11) * RDAY - now)))
	else
		local mine = (E.s or {})[tostring(c.w)] or 0
		local rows, rank, tot = B.EvBoard(c.w, mine)
		txt(("%s %s"):format(c.e.i, c.e.n), T.ink, 15, kit.BOLD)
		txt(c.e.how)
		txt("This week: " .. c.e.fx, T.good)
		txt(("Ends in %s · world goal %d%% (%s of %s)"):format(left(c.t1 - now), math.min(100, tot / c.e.goal * 100), kit.money(tot * 1000), kit.money(c.e.goal * 1000)), T.accent, 12, kit.MONO)
		kit.section(body, ("Standings · you are #%d"):format(rank), nx())
		for i, x in ipairs(rows) do
			txt(("%d. %s · %s"):format(i, x.n, kit.money(x.s * 1000)), x.me and T.accent or T.ink, 12, x.me and kit.BOLD or kit.SANS)
		end
		txt("Rewards when the week ends: #1 3% of net worth, #2 2%, #3 1.5%, top 5 1%, top 10 0.5%, plus 0.5% if the world goal is reached. You must score to be paid.")
	end
	if #(E.log or {}) > 0 then
		kit.section(body, "Past events", nx())
		for _, l in ipairs(E.log) do
			txt(("#%d · score %s · reward %s"):format(l.rank, kit.money(l.s * 1000), kit.money(l.pay)), T.ink)
		end
	end
end
local function storyUI(body, kit)
	local s, T = kit.state, kit.T
	local txt, nx = head(body, kit)
	local st = type(s.story) == "table" and s.story or {}
	local u = st.u or { pro = 0 }
	local n = 0
	for _, c in ipairs(B.STORY) do
		if u[c.id] ~= nil then
			n += 1
		end
	end
	txt("📖 The Quiet Ledger", T.ink, 15, kit.BOLD)
	txt(("%d of %d chapters unlocked"):format(n, #B.STORY), T.accent, 12, kit.MONO)
	for _, c in ipairs(B.STORY) do
		if u[c.id] ~= nil then
			kit.section(body, c.t, nx())
			txt(c.x, T.ink)
		else
			txt("🔒 " .. c.t:match("^[^:]+") .. ": not yet reached")
		end
	end
end
B.APPS = { auction = { { "auction", "Auctions", "7c2d12", "🔨" }, auctionUI }, ishop = { { "ishop", "Item Shop", "0f766e", "🛒" }, shopUI }, events = { { "events", "Events", "1d4ed8", "🌍" }, eventsUI }, story = { { "story", "Story", "581c87", "📖" }, storyUI } }
return B

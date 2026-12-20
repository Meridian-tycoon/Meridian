-- Auction house (web AUCL, aucLots, aucBid, aucMult), item shop (web ISH_DEFS, ishE, ishQuote, ishBuy, ishSell),
-- weekly world events (web WEVK, WEVFX, WEVR), the story chapters (web STORYCH, stUnlock, stJournal) and the narration-only story
-- layer: Yellow Sea arc (ysStep), fault-line lines (stSeen) and company feud lines F1-F5 (stRvHour).
-- s.auc = {bids = {lot = {amt}}, own = {{k, t, n, inc, pb, lb, city, paid}}, log, wk}; s.ish = {own, val, wk, st, le, mr, pl, fin = {{k, n, left, pay}}};
-- Item-shop financing (web ISH_DOWN/ISH_INT/ISH_TERM/ISH_MAXFIN, ishBuy fin, ishFinHr, ishTick billing capped at the balance) and shop trucks
-- in the contract fleet (web s.pl, ishTr clamped to the truck count, ishSpd) are ported; Logistics reads them through Fleet.ShopTrucks/ShopSpd.
-- s.evt = {s = {week = score}, paid = {week = true}, log, nx = {w, b = {good = $ bought this week}, pb = {good = $ bought last week}}}; s.story = {u = {chapter = day}, j = {{t, f, d}}, t, seen, ys = {st, d0, pair, fav, ch, cd, z, d5, t, sk}, rv = {feud, cd, sk, nd}}.
-- Roblox: each server has one player's world, so auctions are bid against the rival companies (each has a secret limit that it climbs to
-- through the week) and event rankings are against the same rivals. Event scores come from this save only.
-- Event price moves (web WEVFX prices, wevGoodF, wevFuelF, wevPropF, wevRenoF, wevStk, wevBoom/wevRnd/wevPropAt): GoodF, FuelF, PropF,
-- RenoF, WevStk, Boom. Every factor comes from the shared week (os.time), never from a per-server roll, so all servers agree; read by
-- Economy.CityF/BuyPrice (goods, both ways as web cityF), Fleet.FuelM, Props.Mk/RvCost and Market.WevStep.
-- Story: every fault-line row (web FL), backer-offer echoes, Priya/Ines calls (wave 12), generals, conquest, liberation and occupation
-- lines (wave 14) are in. F2 needle trigger (web stNeedle via WarFund.AI) wave 15.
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
		if type(b) == "table" and b.sh then
			continue -- shared (real-player) bid: settled by Shared/Weekly.lua from the shared doc
		end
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
	{ "pickup", "veh", "Light pickup", "Adds a contract truck; small loads pay a little less.", 16000, 5, 6, 1, "", "", { pay = -0.08, spd = 0.12 }, 1 },
	{ "box", "veh", "Box truck", "The all-rounder. Adds a truck; slightly bigger loads.", 38000, 12, 5, 1, "", "pickup", { pay = 0.05, spd = 0.04 }, 1 },
	{ "semi", "veh", "Semi-trailer", "Big loads. Adds a truck.", 95000, 30, 3, 2, "", "box", { pay = 0.32, spd = -0.04 }, 1 },
	{ "reefer", "veh", "Refrigerated semi", "Premium freight rates. Adds a truck.", 150000, 48, 2, 3, "logi", "semi", { pay = 0.45 }, 1 },
	{ "roadtrain", "veh", "Road train", "Triple trailers. Adds two trucks and heavy loads.", 420000, 120, 2, 4, "container", "reefer", { pay = 0.38, spd = -0.06 }, 2 },
	{ "convoy", "veh", "Autonomous convoy", "Driverless platoon. Adds three trucks, best paid.", 1400000, 320, 1, 5, "robotics", "roadtrain", { pay = 0.5, spd = 0.2 }, 3 },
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
B.CAP = { biz = 0.25, ret = 0.4, farm = 0.6, mine = 0.6, fac = 0.6, wh = 3, upk = 0.35, rp = 40, pay = 0.6, spd = 0.4 }
B.DIM, B.SELL, B.PB = 0.6, 0.5, 50
-- web ISH_DOWN, ISH_INT, ISH_TERM (game days = real hours), ISH_MAXFIN, TRK_CEIL
B.DOWN, B.INT, B.TERM, B.MAXFIN, B.CEIL = 0.25, 0.12, 72, 8, 1e6
B.RET = { shop = true, rest = true, smkt = true }
function B.Ish(s)
	local x = type(s.ish) == "table" and s.ish or {}
	s.ish = x
	x.own = type(x.own) == "table" and x.own or {}
	x.val = type(x.val) == "table" and x.val or {}
	x.st = type(x.st) == "table" and x.st or {}
	-- web ishS: finance deals keep only sane entries for items still owned, at most ISH_MAXFIN
	local fin = {}
	for _, f in ipairs(type(x.fin) == "table" and x.fin or {}) do
		local left, pay = type(f) == "table" and tonumber(f.left), type(f) == "table" and tonumber(f.pay)
		-- a huge balance is clamped to 1e15, never dropped (dropping would forgive the debt and keep the item)
		if left and pay and left == left and pay == pay and left > 0 and pay > 0 and B.ISHC[f.k] and (x.own[f.k] or 0) > 0 and #fin < B.MAXFIN then
			table.insert(fin, { k = f.k, n = math.clamp(math.floor(tonumber(f.n) or 1), 1, 99), left = math.min(left, 1e15), pay = pay })
		end
	end
	x.fin = fin
	-- web ishS: s.pl = trucks the shop put into the contract pool. Old Roblox saves wrote them to an unused s.lg, so the trucks of
	-- vehicles already owned join the pool once here (clamped to TRK_CEIL), as the web counts them.
	if type(x.pl) ~= "number" or x.pl ~= x.pl then
		local t = 0
		for _, i in ipairs(B.ISH) do
			t += i.tr * math.max(0, math.floor(tonumber(x.own[i.k]) or 0))
		end
		x.pl = 0
		if t > 0 then
			local l = require(Shared:WaitForChild("Logistics")).LG(s)
			local a = math.max(0, math.min(t, B.CEIL - (l.trucks or 2)))
			l.trucks = (l.trucks or 2) + a
			x.pl = a
		end
	end
	x.pl = math.max(0, math.floor(x.pl))
	-- one-time: old saves kept x.le = 0 (read from the never-existing s.lg), so the first tick would pay lifetime contract earnings
	-- times the vehicle pay bonus as cash. Start the bonus from what the trucks have earned so far (all saves, with or without x.pl).
	if not x.lem then
		x.lem = true
		local le = tonumber(type(s.logi) == "table" and s.logi.earned) or 0
		x.le = le == le and le or 0
	end
	return x
end
-- web ishTr: shop trucks in the pool, never more than the pool itself
function B.Tr(s)
	local x = s and s.ish
	local pl = type(x) == "table" and tonumber(x.pl) or 0
	return math.max(0, math.min(pl or 0, s and type(s.logi) == "table" and tonumber(s.logi.trucks) or 2))
end
-- web ishFinHr: finance payments per game day
function B.FinHr(s)
	local u = 0
	for _, f in ipairs(type(s.ish) == "table" and type(s.ish.fin) == "table" and s.ish.fin or {}) do
		u += tonumber(f.pay) or 0
	end
	return u
end
function B.FinLeft(s)
	local u = 0
	for _, f in ipairs(type(s.ish) == "table" and type(s.ish.fin) == "table" and s.ish.fin or {}) do
		u += tonumber(f.left) or 0
	end
	return u
end
-- web ishTick billing: pay = min(left, pay x days), the last cent settles the deal; never pays out
function B.FinBill(s, hours)
	local x = s.ish
	if type(x) ~= "table" or type(x.fin) ~= "table" or not hours or hours <= 0 then
		return 0, 0
	end
	local h = math.min(hours, 48)
	local paid, keep = 0, {}
	for _, f in ipairs(x.fin) do
		local left, pay = tonumber(f.left) or 0, tonumber(f.pay) or 0
		local p = math.clamp(pay * h, 0, math.max(0, left))
		if left - p <= 0.5 then
			p = math.max(0, left)
		end
		f.left = left - p
		s.cash -= p
		paid += p
		if f.left > 0.5 then
			table.insert(keep, f)
		end
	end
	local done = #x.fin - #keep
	x.fin = keep
	return paid, done
end
local function dim(n)
	return n > 0 and 1 + B.DIM * (n - 1) or 0
end
function B.E(s)
	local e = { biz = 0, ret = 0, farm = 0, mine = 0, fac = 0, wh = 0, upk = 0, rp = 0, pay = 0, spd = 0 }
	local x = s and s.ish
	if type(x) ~= "table" or type(x.own) ~= "table" then
		return e
	end
	local p, sp, tr = 0, 0, math.max(1, type(s.logi) == "table" and tonumber(s.logi.trucks) or 2)
	for _, i in ipairs(B.ISH) do
		local n = x.own[i.k] or 0
		if n > 0 then
			for k, v in pairs(i.eff) do
				if k ~= "pay" and k ~= "spd" then
					e[k] += v * dim(n)
				end
			end
			if i.tr > 0 then
				p += n * i.tr * (i.eff.pay or 0)
				sp += n * i.tr * (i.eff.spd or 0)
			end
		end
	end
	for k, c in pairs(B.CAP) do
		e[k] = math.min(c, e[k])
	end
	e.pay = math.clamp(p / tr, -0.3, B.CAP.pay)
	e.spd = math.clamp(sp / tr, -0.3, B.CAP.spd)
	return e
end
-- web ishSpd: contract trucks drive 1 + spd times as fast (fleet average, -30%..+40%)
function B.Spd(s)
	return s and type(s.ish) == "table" and (1 + B.E(s).spd) or 1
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
	{ k = "rush", n = "Freight Rush", i = "🚚", goal = 250000, how = "Deliver haulage contracts. Score = what your contract trucks earn.", fx = "Your fleet's fuel costs −25% · Trucking, railways, seaports and airlines +15% income" },
	{ k = "tour", n = "Tourism Week", i = "🏖️", goal = 400000, how = "Run tourism businesses. Score = what your hotels, restaurants, casinos, airlines, airports, taxis, buses and street carts earn.", fx = "Those businesses +20% income · Airline stocks rally up to +20%" },
	{ k = "harvest", n = "Harvest Festival", i = "🌾", goal = 100000, how = "Sell farm goods on the market. Score = sale value of wheat, corn, cattle, flour, beef, bread and burgers, minus what you paid on the market for the same good this week or last.", fx = "Wheat, corn, cattle, flour, beef, bread and burgers +30% price · Street carts, corner shops and restaurants +10% income" },
	{ k = "build", n = "Construction Boom", i = "🏗️", goal = 150000, how = "Build. Score = what you spend on business upgrades.", fx = "Property market up 6–18% in every city: the boom starts at an unannounced time in the first 3 days and builds over a day · Renovations −15%" },
	{ k = "tech", n = "Tech Boom", i = "💻", goal = 50000, how = "Trade on the Stocks app. Score = realised profit when you sell above what you paid.", fx = "Tech stocks rally up to +25%" },
	{ k = "oil", n = "Oil Shock", i = "🛢️", goal = 150000, how = "Sell crude oil and fuel: on the market, through contracts or from your oil rigs. Score = sale value, minus what you paid on the market for the same good this week or last.", fx = "Crude oil and fuel +40% price · Fuel index +30%: freight costs more · Energy stocks rally up to +25%" },
}
local TOUR = { hotel = 0.2, rest = 0.2, casino = 0.2, airline = 0.2, airport = 0.2, taxico = 0.2, busline = 0.2 }
for k in pairs(Retail.CARTS) do
	TOUR[k] = 0.2
end
local HARV = { shop = 0.1, rest = 0.1 }
for k in pairs(Retail.CARTS) do
	HARV[k] = 0.1
end
-- web WEVFX 13726 (goods: price share added; fuel: fuel index factor; prop: Construction Boom base lift; reno: renovation cost factor;
-- stk: the one sector that rallies and by how much)
B.WEVFX = {
	rush = { fuel = 0.75, biz = { trucking = 0.15, rail = 0.15, port = 0.15, airline = 0.15 } },
	tour = { biz = TOUR, stk = { "travel", 0.2 } },
	harvest = { biz = HARV, goods = { wheat = 0.3, corn = 0.3, cattle = 0.3, flour = 0.3, beef = 0.3, bread = 0.3, burgers = 0.3 } },
	build = { prop = 0.12, reno = 0.85 },
	tech = { stk = { "tech", 0.25 } },
	oil = { goods = { oil = 0.4, fuel = 0.4 }, fuel = 1.3, stk = { "energy", 0.25 } },
}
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
local function evFx(now)
	local c = B.EvCur(now)
	return c and B.WEVFX[c.e.k], c
end
-- web wevGoodF: goods price factor (1.3 / 1.4 on the event's goods, else 1)
function B.GoodF(g, now)
	local f = evFx(now)
	return f and f.goods and f.goods[g] and 1 + f.goods[g] or 1
end
-- web wevFuelF: fuel index factor (0.75 Freight Rush, 1.3 Oil Shock, else 1)
function B.FuelF(now)
	local f = evFx(now)
	return f and f.fuel or 1
end
-- web wevRenoF: renovation cost factor (0.85 in a Construction Boom)
function B.RenoF(now)
	local f = evFx(now)
	return f and f.reno or 1
end
-- web wevRnd 13747: quadratic mixing mod 65521 (exact in doubles, the same numbers as the web)
function B.WevRnd(w, n)
	local m = 65521
	local wm = w % m
	local x = (wm + 12345) % m
	local o = {}
	for i = 0, n - 1 do
		for j = 0, 3 do
			x = (x * x + wm * 31 + i * 977 + j * 131 + 7) % m
		end
		table.insert(o, x / m)
	end
	return o
end
-- web wevBoom 13748: lift = prop x (0.5..1.5) and start 0-72 h after the event opens, from a hash of the week
function B.Boom(w)
	local r = B.WevRnd(w, 2)
	return { lift = B.WEVFX.build.prop * (0.5 + r[1]), at = (w * 7 + 4) * RDAY + r[2] * 72 * 3600 }
end
-- web wevPropF / wevPropAt: property market factor, builds over 24 h from the boom start and eases off over the event's last 24 h
function B.PropF(now)
	now = now or os.time()
	local f, c = evFx(now)
	if not (f and f.prop) then
		return 1
	end
	local b = B.Boom(c.w)
	local r = math.max(0, math.min(1, (now - b.at) / RDAY, (c.t1 - now) / RDAY))
	return 1 + b.lift * r
end
-- web wevStk 13757: {sec, f} for the sector that rallies (ramps up over the first 24 h, holds, eases off over the last 24 h), or nil
function B.WevStk(now)
	now = now or os.time()
	local f, c = evFx(now)
	if not (f and f.stk) then
		return nil
	end
	local r = math.max(0, math.min(1, (now - c.t0) / RDAY, (c.t1 - now) / RDAY))
	return { sec = f.stk[1], f = 1 + f.stk[2] * r }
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
	E.s[key] = (E.s[key] or 0) + v / 1000 -- web wevAdd: no total cap (WEVCAP limits each shared write, Shared/Weekly.lua)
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
	-- one-time: old saves kept E.le = 0, so a live Freight Rush would score lifetime contract earnings at once
	if type(s.evt) == "table" and not s.evt.lem then
		s.evt.lem = true
		local le = tonumber(type(s.logi) == "table" and s.logi.earned) or 0
		s.evt.le = le == le and le or 0
	end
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
		local le = type(s.logi) == "table" and tonumber(s.logi.earned) or 0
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
		if w and now >= (w * 7 + 10) * RDAY and not E.paid[key] and B.ShEv and ctx.player then
			-- shared board (Shared/Weekly.lua): pay from the final board once it has been read; weeks older than 3 are dropped (web wevClaim)
			local bd = B.ShBoard and B.ShBoard(w)
			if bd then
				require(Shared:WaitForChild("Weekly")).PayOut(s, key, bd, ctx.player.UserId, ctx.nw or 0, log)
			elseif w < B.Wk(now) - 3 then
				E.paid[key] = true
			end
		elseif w and now >= (w * 7 + 10) * RDAY and not E.paid[key] then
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
		if type(s.story) == "table" and type(s.story.ys) == "table" and (s.story.ys.st or 0) >= 1 then -- web: story().ys.st >= 1
			return true
		end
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
	{ id = "aft", t = "Chapter 7: Aftermath", w = function(s) local y = type(s.story) == "table" and type(s.story.ys) == "table" and s.story.ys or {} return y.st == 5 or (y.ch and y.ch.l == 1) or (type(s.story) == "table" and s.story.u ~= nil and s.story.u.war ~= nil and anyWar(s, 4) == 0) end, x = "The war ends in an accord, a shaky ceasefire or a changed map. Nobody calls it peace, and the Counting House is already tallying who paid for what." },
	{ id = "ww", t = "Chapter 8: The Long Calm Breaks", w = function(s) return anyWar(s, 4) >= 6 end, x = "Six wars at once, and the alliances drag in everyone else. Markets crash, fuel doubles in price, and every newsroom on Earth runs the same two words. Talia Okonjo files from Busan every night. When it ends, the world will be counting who held and who folded." },
}
-- Story layer (web stNews, flNews, ysStep, ysBeat, ysEpi, stSeen, stRvHour, stFeudBeat, wfFeudEnd; docs/story/arc-yellow-sea.md,
-- arc-rivalries.md). Narration only: it reads tension (s.wf.tens), wars (s.wars), rulers (s.dip.ruler) and company feuds (s.wf.cr)
-- and never writes any of them. It steps once per game day (one real hour, like WarFund's wfLocalHour); missed steps run quiet
-- and leave one summary line. Real brand names in the web text are swapped for the Roblox rival names.
local YSC, YSK = { "Japan", "South Korea", "China" }, { "China|Japan", "China|South Korea", "Japan|South Korea" }
local YSN = { [0] = "", "The Shoal", "The Incident", "Mobilisation", "War", "Aftermath" }
B.YSK = YSK
local STFIG = { "Dale Pruett", "Sasha Kovalenko", "Kenji Hasegawa", "Sir Alistair Penrose", "Mina Castell", "Lars Vinding", "Evelyn Marsh", "Claudine Vautrin" }
local STCEO = { "Cal Brannigan", "Imogen Trask", "Takeshi Aoyagi", "Dame Philippa Wren", "Oliver Ostrander", "Mette Haraldsen", "Walter Kessler", "Henri Vautier" }
-- marquee feud voices, key = rival indexes low_high (1-based), value = {{speaker, line}}
local STMQ = { ["2_3"] = { { 3, "We build cars. They deliver parcels. Know your place." } }, ["3_7"] = { { 7, "I lend to everyone. Even Tokyo." } }, ["4_8"] = { { 4, "Water is not a commodity." }, { 8, "Neither is oil, apparently." } },
	["4_6"] = { { 6, "I will sail around you." } }, ["1_2"] = { { 2, "Vancouver delivers." }, { 1, "Houston delivers first." } }, ["1_5"] = { { 1, "Phones are not shelf space." }, { 5, "Neither is loyalty." } } }
local function rn(i)
	return (Retail.RIVALS[i] or {}).n or "?"
end
-- fault lines (web FL): the Yellow Sea row and the catch-all row; t/h/b/w = Tense, Hostile, Brink, War start
local FL = {
	{ YSC, 0, { t = { '@Japan:Hideaki Morosawa: "We do not forget eleven names"', "@South Korea:Park Ji-hwan urges calm as {A} and {B} swap ambassadors' protests" },
		h = { "Boat rammed off Kestrel Shoal; {A} and {B} blame each other", '@China:Lin Shoumei: "Our waters, our laws"; Seoul closes its airspace' },
		b = { "@China:{A} mobilises reservists, {B} carrier group leaves Qingdao", '@South Korea:Talia Okonjo, Busan: "Streets are empty, ports are not"' },
		w = { "War in the Yellow Sea: {fav} and {oth} exchange fire after anonymous money surges", "@Japan:War in the Yellow Sea: {fav} and {oth} exchange fire after anonymous money surges. " .. rn(3) .. " halts Tokyo lines" } } },
	-- §27 (wave 14): the other fault lines (web FL rows 2-9), real brand names swapped for the Roblox rivals
	{ { "USA", "Canada" }, 0, { t = { "{B} taxes cloud traffic; Ruth Calloway calls " .. rn(2) .. ' "a company with a country attached"', "@Canada:Mark Dev recalls trade envoy from {capA}" },
		h = { "{A}-{B} talks collapse in {capB}; truckers block the border at {city}", "Dale Pruett: " .. rn(1) .. ' shelves "at risk" if the Data Act stays' },
		b = { "Reservists called up on both sides of the 49th parallel", 'Doug Tremblay: "Not one more tariff" as {capA} masses on the border' },
		w = { "Unthinkable: {fav} and {oth} at war after a surge of anonymous funding" } } },
	{ { "Saudi Arabia", "UAE", "Iraq", "India" }, 0, { t = { "{A} undercuts {B} on crude again", '@Saudi Arabia,UAE:{A} undercuts {B} on crude again; Hassan Kirkuki "listens to both"' },
		h = { "OPEC-style talks fail in Istanbul; Kerem Aydınlı offers a new round", "Pipeline row: India quietly funds a bypass" },
		b = { "{A} moves armour toward the {B} border; tankers wait off Fujairah", "Sir Alistair Penrose denies " .. rn(4) .. " money is behind the build-up" },
		w = { "Gulf war: {fav} and {oth} clash; Brent jumps, Lars Vinding reroutes the fleet" } } },
	{ { "UK", "France", "Germany", "Poland" }, 0, { t = { '@UK,France:Clare Ashdown recalls envoy; Étienne Marchais: "Paris will not be lectured"', '@Germany,Poland:Ewa Kowalczyk accuses Matthias Brandl of pipeline "games"' },
		h = { "{A}-{B} fishing and port talks collapse; Claudine Vautrin: \"" .. rn(8) .. ' has no comment"', "@UK:Dominic Faulke demands a Channel blockade" },
		b = { "Nuclear powers {A} and {B} on alert; Solène Darrieux calls for a general strike", "{A} and {B} on alert; Solène Darrieux calls for a general strike" },
		w = { "Europe at war: {fav} and {oth} exchange fire. Kerem Aydınlı calls for talks" } } },
	{ { "Brazil", "Argentina", "Chile" }, 0, { t = { '@Brazil,Argentina:Rodrigo Bastião: "The Cone is ours"; Mariela Quiroga closes another port to {B} steel' },
		h = { "Grain dispute turns to ban: {A} and {B} expel ambassadors; Chile sells copper to both" },
		b = { "{A} troops mass on the River Plate; " .. rn(1) .. " warns of empty shelves in {capB}" },
		w = { "South America at war: {fav} advances on {oth}'s grain belt" } } },
	{ { "DR Congo", "Kenya", "South Africa", "Nigeria" }, 0, { t = { "{A} accuses {B} of smuggling cobalt through Lubumbashi" },
		h = { "Mine seized at Kolwezi; Dr Amara Nwosu counts new arrivals at Nairobi camps" },
		b = { "Mercenaries cross the {A}-{B} border; every battery maker watches the price" },
		w = { "War over the Copper Belt: {fav} moves on {oth}. " .. rn(5) .. "'s Mina Castell flies to {capA}" } } },
	{ { "Singapore", "Indonesia", "Thailand" }, 0, { t = { "Toll hike on the lane; " .. rn(6) .. ' "reviewing routes"' }, h = { "{A} detains a tanker; Lars Vinding raises rates" }, b = {}, w = { "Straits closed: {fav} and {oth} at war, ships detour via Lombok" } } },
	{ { "Australia", "New Zealand" }, 0, { t = { "Sheep tariff: Kieran Walsh vs Hana Te Rangi" }, h = { 'Both ambassadors recalled; "this is not a joke anymore"' }, b = {}, w = { "Tasman war: {fav} and {oth} exchange fire, farmers fume" } } },
	{ { "Türkiye" }, 1, { t = { "Drone sales to {B} anger {A}; Selin Oztürkmen demands an inquiry" }, h = { "{A} suspends talks hosted in Istanbul; Yusuf Demirel flies shuttle to {capB}" }, b = { "Turkish drones spotted on both sides of the {A}-{B} line" },
		w = { '{fav} and {oth} at war; Istanbul offers to host the ceasefire talks "the moment anyone asks"' } } },
	{ nil, 0, { t = { "Old wounds: {A} recalls its ambassador from {capB}" }, h = { "{A}-{B} talks collapse; markets slide" }, b = { "Brink: {A} mobilises reservists, {B} closes its border" }, w = {} } },
}
B.FL = FL
local function pick(t)
	return t[math.random(#t)]
end
local function cty(n)
	local L = {}
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			table.insert(L, c)
		end
	end
	return L
end
-- web cap: the country's biggest city (first one on ties)
local function capOf(n)
	local best
	for _, c in ipairs(cty(n)) do
		if not best or (c.size or 0) > (best.size or 0) then
			best = c
		end
	end
	return best
end
local function pairK(a, b)
	if a > b then
		a, b = b, a
	end
	return a .. "|" .. b
end
local function split(k)
	return k:match("^(.-)|(.+)$")
end
local function idx(t, v)
	for i, x in ipairs(t) do
		if x == v then
			return i
		end
	end
	return nil
end
-- web flNews
function B.FlNews(a, b, lv, x)
	x = x or {}
	local f = FL[#FL]
	for _, e in ipairs(FL) do -- web FL.find: first row whose countries hold both (row flag 1: the first country is either side)
		if not e[1] or (e[2] == 1 and (e[1][1] == a or e[1][1] == b)) or (e[2] ~= 1 and idx(e[1], a) and idx(e[1], b)) then
			f = e
			break
		end
	end
	local A, Bc = a, b
	if lv < 4 and f[1] and f[2] ~= 1 and idx(f[1], a) > idx(f[1], b) then
		A, Bc = b, a
	end
	local fav = x.fav == Bc and Bc or A
	local oth = fav == A and Bc or A
	local cs = cty(Bc)
	local cx = { A = A, B = Bc, fav = fav, oth = oth, capA = (capOf(A) or {}).name or A, capB = (capOf(Bc) or {}).name or Bc, city = #cs > 0 and pick(cs).name or Bc, co = rn(math.random(#Retail.RIVALS)) }
	local rows = {}
	for _, r in ipairs(f[3][({ "t", "h", "b", "w" })[lv]] or {}) do
		local m = r:match("^@([^:]+):")
		local ok = true
		if m then
			for c in (m .. ","):gmatch("([^,]+),") do
				if c ~= A and c ~= Bc then
					ok = false
				end
			end
		end
		if ok then
			table.insert(rows, r)
		end
	end
	if #rows == 0 then
		return ""
	end
	return (pick(rows):gsub("^@[^:]+:", ""):gsub("{(%w+)}", function(k)
		return cx[k] or ("{" .. k .. "}")
	end))
end
local function stS(s)
	local st = type(s.story) == "table" and s.story or {}
	s.story = st
	st.u = type(st.u) == "table" and st.u or {}
	st.j = type(st.j) == "table" and st.j or {}
	st.seen = type(st.seen) == "table" and st.seen or {}
	local y = type(st.ys) == "table" and st.ys or {}
	st.ys = y
	if not (type(y.st) == "number" and y.st >= 0 and y.st <= 5) then
		y.st = 0
	end
	for _, k in ipairs({ "d0", "cd", "z", "d5" }) do
		if not (type(y[k]) == "number" and y[k] >= 0) then
			y[k] = 0
		end
	end
	if not idx(YSK, y.pair) then
		y.pair, y.st = nil, 0
	end
	if type(y.fav) ~= "string" then
		y.fav = nil
	end
	y.ch = type(y.ch) == "table" and y.ch or {}
	y.sk = type(y.sk) == "table" and y.sk or {}
	local r = type(st.rv) == "table" and st.rv or {}
	st.rv = r
	for _, k in ipairs({ "feud", "cd", "sk", "nd" }) do
		r[k] = type(r[k]) == "table" and r[k] or {}
	end
	return st
end
-- web stNews + stJournal: a journal line (from = a character's phone message) and a log line
local STMIN_ -- set below (STMIN)
local function news(s, log, t, from)
	local st = stS(s)
	table.insert(st.j, 1, { t = t, f = from, d = s.days or 0 })
	while #st.j > 60 do
		table.remove(st.j)
	end
	table.insert(log, from and ("📨 " .. from .. ": " .. t) or ("📰 " .. t))
end
B.StNews = news -- other modules' story/news lines (Civil court news)
-- Arc 3 (web stBattle, stConq, stFree, stOcc; docs/story/arc-wars.md): generals on captures and holds (one line per war per 5 days),
-- conquest, liberation and the occupation timer. Narration only. s.story.wg = {war key = day a general last spoke}, s.story.oc = {country = {d, h}}
B.STGEN = { USA = { "General Dana Reyes", "Hold the line, count the cost." }, China = { "General Gao Wenbo", "The sea does not forget." }, India = { "General Vikram Rathore", "We do not start, we finish." },
	Japan = { "Admiral Noriko Hayakawa", "The tide decides, not the speech." }, UK = { "General Sir Rupert Ainsley", "Steady, gentlemen." }, France = { "General Bastien Roche", "We carry our own flag." },
	["Türkiye"] = { "General Orhan Tekin", "Air is cheaper than blood." }, Brazil = { "General Ana Beatriz Lacerda", "Supply first, glory later." } }
local function wgS(s)
	local st = stS(s)
	st.wg = type(st.wg) == "table" and st.wg or {}
	st.oc = type(st.oc) == "table" and st.oc or {}
	return st
end
-- k: 0 hold, 1 capture, 2 recapture
function B.StBattle(s, log, w, n, c, k)
	local st, day = wgS(s), s.days or 0
	local id = tostring(w.id or w.gid or ((w.a or "") .. "|" .. (w.b or "")))
	for i, v in pairs(st.wg) do
		if v < day - 30 then
			st.wg[i] = nil
		end
	end
	local g = B.STGEN[n]
	if not g or (st.wg[id] ~= nil and day < st.wg[id] + 5) then
		return
	end
	st.wg[id] = day
	news(s, log, ('%s after %s %s: "%s"'):format(g[1], k == 2 and "retaking" or k == 1 and "taking" or "holding", c.name, g[2]))
end
function B.StConq(s, log, a, b, pc)
	local g, m = B.STGEN[a], STMIN_[b]
	local cb = capOf(b)
	news(s, log, g and ('%s: "%s has fallen." Meridian Wire: the map has changed'):format(g[1], cb and cb.name or b) or ('%s takes control of %s; Meridian Wire: "the map has changed"'):format(a, b))
	if m and b ~= pc then
		news(s, log, ('%s, from exile in Istanbul: "%s is not a province of %s"'):format(m, b, a))
	end
end
function B.StFree(s, log, n, by)
	local cn = capOf(n)
	news(s, log, ("%s is free again; crowds fill %s as %s's garrison leaves"):format(n, cn and cn.name or n, by))
end
-- o = occupation record after this hour's calm update; full = occDays x 24; left = web milOccLeft text
function B.StOcc(s, log, n, o, full, left, occ)
	local st, day = wgS(s), s.days or 0
	local pc = s.pol and s.pol.c
	local g = B.STGEN[pc or ""]
	local who = g and g[1] or "Your chief of staff"
	local x = st.oc[n] or {}
	st.oc[n] = x
	local t = ""
	if o.calm == 1 and x.d ~= day then
		t = ("Resistance in %s down to %d%%"):format((capOf(n) or { name = n }).name, math.floor((o.resist or 0) + 0.5))
	elseif o.calm == math.ceil(full / 2) and x.h ~= day then
		x.h = day
		t = ("Garrison holds; %d h until %s is ours"):format(full - o.calm, n)
	end
	if t == "" then
		return
	end
	x.d = day
	news(s, log, t .. (left or ""), who)
	for k in pairs(st.oc) do
		if not (occ and occ[k]) and k ~= n then
			st.oc[k] = nil
		end
	end
end
-- WarFund story hooks (web stOffer, stOfferDone, stPriya, stPriyaAns, rv.off): Mr Gray delivers backer offers, Dr Amara Nwosu thanks
-- a player who declined 3, Priya Lindqvist calls about the Ledger on the 3rd taken offer (and when an echo turns to war/conquest),
-- Ines Barros sometimes leaks after you talk to Priya. Flavour only: no cash or odds change.
local STMIN = { USA = "Marcus Whitlock", China = "Zhao Yilan", India = "Kavita Menon", Japan = "Shingo Kurata", UK = "Hugh Marlowe", France = "Camille Duvernay", ["Türkiye"] = "Berna Karaca", Brazil = "Tiago Valadares", Canada = "Mark Dev", ["South Korea"] = "Park Ji-hwan", ["Saudi Arabia"] = "Faisal al-Qadri", UAE = "Noor bint Rashed", Iraq = "Hassan Kirkuki", Argentina = "Mariela Quiroga", ["DR Congo"] = "Joseph-Désiré Mbala", Australia = "Kieran Walsh", ["New Zealand"] = "Hana Te Rangi", Germany = "Matthias Brandl", Poland = "Ewa Kowalczyk" }
STMIN_ = STMIN
local OFFN = { [0] = "Councillor", [1] = "Minister", [2] = "👑 Leader" }
local function rvOff(s)
	local r = stS(s).rv
	local o = type(r.off) == "table" and r.off or {}
	r.off = o
	for _, k in ipairs({ "taken", "declined", "last", "pr", "il" }) do
		o[k] = (type(o[k]) == "number" and o[k] >= 0) and o[k] or 0
	end
	r.ech = type(r.ech) == "table" and r.ech or {}
	if r.pc ~= nil and not (type(r.pc) == "table" and type(r.pc.d) == "number") then
		r.pc = nil
	end
	return r, o
end
local function priya(s, log, t)
	news(s, log, t, "Priya Lindqvist")
	stS(s).rv.pc = { d = s.days or 0 }
end
function B.StOffer(s, o, log)
	local i
	for j, x in ipairs(Retail.RIVALS) do
		if x.n == o.fr then
			i = j
		end
	end
	local g = tostring(o.fr):sub(15)
	local who = o.ty == "co" and i and ("%s of %s"):format(STFIG[i], o.fr) or STMIN[g] and ("The office of " .. STMIN[g]) or ("A friend of the " .. tostring(o.fr))
	local r = s.pol and s.pol.r or 0
	news(s, log, ("Good afternoon, %s. %s has %s available, should %s %s %s. No names. Six days."):format(OFFN[r] or OFFN[0], who, money(o.amt), o.to, o.k == "w" and "press on against" or "take a firmer line with", o.vs), "Mr Gray")
end
function B.StOfferDone(s, o, yes, log)
	local r, f = rvOff(s)
	local day = s.days or 0
	f.last, f.by = day, o.fr
	if not yes then
		news(s, log, "A pity. The offer was sincere.", "Mr Gray")
		f.declined += 1
		if f.declined >= 3 and f.taken == 0 and not f.nw then
			f.nw = 1
			news(s, log, "Thank you to whoever turned down money to start a fight. Our camps noticed the quiet.", "Dr Amara Nwosu")
		end
		return
	end
	f.taken += 1
	table.insert(r.ech, { amt = o.amt, to = o.to, vs = o.vs, d = day, b = 0 })
	while #r.ech > 10 do
		table.remove(r.ech, 1)
	end
	if f.taken == 3 and day >= f.pr then
		f.pr = day + 10
		priya(s, log, "I am writing about the Ledger. The same Notary keeps clearing the same kind of transfer. Do you want to comment?")
	end
end
-- web B3/B4 echoes: a taken offer whose pair goes to war (or one rules the other) within 3 days brings Priya's call; an echo lives 3 days
function B.StEcho(s, log, atWar)
	local r, f = rvOff(s)
	local day, keep = s.days or 0, {}
	for _, e in ipairs(r.ech) do
		if type(e) == "table" then
			local ru = type(s.dip) == "table" and type(s.dip.ruler) == "table" and s.dip.ruler or {}
			local war = atWar(e.to, e.vs) or ru[e.vs] == e.to or ru[e.to] == e.vs
			if bit32.band(e.b or 0, 1) == 0 and war then
				e.b = bit32.bor(e.b or 0, 1)
				news(s, log, ("The Counting House: a transfer of exactly %s cleared the Notary this week"):format(money(e.amt or 0)))
				if day >= f.pr then
					f.pr = day + 10
					priya(s, log, ("I am writing about the Ledger. A transfer tied to %s and %s keeps coming up. Do you want to comment?"):format(tostring(e.to), tostring(e.vs)))
				end
			end
			if day <= (e.d or 0) + 3 then
				table.insert(keep, e)
			end
		end
	end
	r.ech = keep
end
local LEAK = { "The Ledger keeps two books. The second one lists countries, not people.", "Mr Gray never signs anything. Check who pays his hotel bills.", "They told me the money was for peace. I left when I read the totals." }
-- web stPriyaAns(ask): answer the waiting call (expires after 3 days)
function B.StPriyaAns(s, ask, log, rnd)
	local r, f = rvOff(s)
	local day = s.days or 0
	if not r.pc or day > r.pc.d + 3 then
		r.pc = nil
		return false, "Nobody is waiting for an answer"
	end
	r.pc = nil
	if not ask then
		news(s, log, "Understood. The piece runs Friday, with or without a quote.", "Priya Lindqvist")
		return true, "No comment"
	end
	news(s, log, "Only what the Notary shows: transfers, dates, a Counting House stamp. No names. Not yet.", "Priya Lindqvist")
	rnd = rnd or math.random
	if day >= f.il and rnd() < 0.35 then
		f.il = day + 20
		news(s, log, LEAK[1 + math.floor(rnd() * #LEAK) % #LEAK], "Ines Barros (leak)")
	end
	return true, "You talked to Priya"
end
local function tens(s)
	return type(s.wf) == "table" and type(s.wf.tens) == "table" and s.wf.tens or {}
end
local function ruler(s)
	return type(s.dip) == "table" and type(s.dip.ruler) == "table" and s.dip.ruler or {}
end
local function ysRuled(s)
	local R = ruler(s)
	for _, c in ipairs(YSC) do
		if R[c] then
			return c
		end
	end
	return nil
end
-- web ysLv: stage of the pair's tension (1 Tense, 2 Hostile, 3 Brink) or its war level, whichever is higher
function B.YsLv(s, k)
	local T = tens(s)[k]
	local v = type(T) == "table" and tonumber(T.v) or 0
	local w
	for _, x in ipairs(s.wars or {}) do
		if type(x) == "table" and (x.l or 0) > 0 and x.a and x.b and pairK(x.a, x.b) == k then
			w = x
			break
		end
	end
	return type(T) == "table" and T or nil, w, math.max(v >= 80 and 3 or v >= 50 and 2 or v >= 25 and 1 or 0, w and w.l or 0)
end
local function ysBeat(s, log, n, T)
	local ys = stS(s).ys
	local a, b = split(ys.pair)
	local fav = ys.fav or a
	local oth = fav == a and b or a
	local jp = ys.pair:find("Japan") ~= nil
	local f = B.FlNews(a, b, n, { fav = fav, oth = oth })
	if f ~= "" then
		news(s, log, f .. ((n == 4 and ys.ch.f) and ". Funds cleared by the Notary." or ""))
	end
	if n == 1 and jp then
		news(s, log, "Benedikt Sauer: yen and won wobble, " .. rn(3) .. " shares dip")
	end
	if n == 2 then
		news(s, log, "Two facts: a boat was rammed off the Kestrel Shoal and Seoul has closed its airspace. One rumour, unconfirmed: the crew was not fishing. — MW", "Talia Okonjo, Busan")
	end
	if n == 3 and T then
		local t = 0
		for _, v in pairs(type(T.f) == "table" and T.f or {}) do
			t += tonumber(v) or 0
		end
		if t > 0 then
			news(s, log, ("The Counting House: %s in anonymous money has cleared the Notary on the %s–%s line"):format(money(t), a, b))
		end
	end
	if n == 4 then
		news(s, log, jp and ('Kenji Hasegawa: %s\'s Tokyo lines stay shut "until the water is calm"'):format(rn(3)) or ('Evelyn Marsh: %s "lends to everyone", and says it will keep lending'):format(rn(7)))
	end
end
local function ysEpi(s, i)
	local ys = stS(s).ys
	local a, b = split(ys.pair)
	local fav = ys.fav or a
	local oth = fav == a and b or a
	local e = ys.ch.e
	if e == "c" then
		local r = ysRuled(s)
		if i then
			return 'Meridian Wire: "the map has changed"'
		end
		return ("%s takes control of %s; %s condemns it"):format(r and ruler(s)[r] or "?", r or "?", ys.pair:find("Japan") and "Aiko Tanabe" or "Wen Kaixuan")
	end
	if i then
		local m = 0
		for _, x in ipairs(type(s.wf) == "table" and type(s.wf.mine) == "table" and s.wf.mine or {}) do
			if type(x) == "table" and (x.t or 0) >= (ys.t or 0) and x.k == "e" and x.to == fav and idx(YSC, x.vs) then
				m += tonumber(x.amt) or 0
			end
		end
		if m > 0 then
			return ("The Counting House: %s reached %s through the Notary before the war"):format(money(m), fav)
		end
		return e == "a" and "Dr Amara Nwosu's relief agency opens its first reconstruction camp" or 'Talia Okonjo, Busan: "Nobody here calls it peace"'
	end
	return e == "a" and ("Ambassador Yusuf Demirel hosts the Seoul Accord in Istanbul: %s and %s agree to stop fighting"):format(fav, oth) or ("A shaky ceasefire holds between %s and %s; sanctions stay"):format(fav, oth)
end
-- web ysStep: S.story.ys = {st 0 dormant, 1-4 beats, 5 aftermath; d0, pair, fav, ch, cd, z, d5, t, sk}
function B.YsStep(s, quiet, log)
	local ys, day = stS(s).ys, s.days or 0
	if not quiet and #ys.sk > 0 then
		local seen, n = {}, {}
		for _, i in ipairs(ys.sk) do
			if not seen[i] and YSN[i] then
				seen[i] = true
				table.insert(n, YSN[i])
			end
		end
		ys.sk = {}
		table.insert(log, "World: while you were away the Yellow Sea went through " .. table.concat(n, ", "))
	end
	if ys.st == 5 then
		if day >= ys.d5 + 4 and not (ys.ch.l and ys.ch.l ~= 0) then
			ys.ch.l = 1
			if quiet then
				table.insert(ys.sk, 5)
			else
				news(s, log, ysEpi(s, true))
			end
		end
		if day >= ys.d5 + 8 then
			ys.st, ys.pair, ys.fav, ys.ch, ys.cd = 0, nil, nil, {}, day + 40
		end
		return
	end
	if ys.st == 0 then
		if day < ys.cd or ysRuled(s) then
			return
		end
		local best
		for _, k in ipairs(YSK) do
			local _, w, lv = B.YsLv(s, k)
			if lv > 0 and (not w or w.l <= 1) and (not best or lv > best.lv) then
				best = { k = k, lv = lv }
			end
		end
		if not best then
			return
		end
		ys.pair, ys.d0, ys.t, ys.fav, ys.ch, ys.z = best.k, day, os.time(), (split(best.k)), {}, 0
	end
	local T, w, lv = B.YsLv(s, ys.pair)
	local a, b = split(ys.pair)
	if T and type(T.f) == "table" then
		ys.ch.f = 1
		ys.fav = (tonumber(T.f[a]) or 0) >= (tonumber(T.f[b]) or 0) and a or b
	end
	if w and w.att then
		ys.fav = w.att
	end
	local function beat(n)
		if quiet then
			table.insert(ys.sk, n)
		else
			ysBeat(s, log, n, T)
		end
	end
	if ys.st < 4 and lv > ys.st then
		while ys.st < math.min(lv, 4) do
			ys.st += 1
			beat(ys.st)
		end
		ys.z = 0
	elseif ys.st < 4 and lv == 0 then
		ys.z += 1
		if ys.z >= 6 then
			if not quiet then
				news(s, log, "Meridian Wire: the Yellow Sea cools, Kestrel Shoal ferries run normally")
			end
			ys.st, ys.pair, ys.cd, ys.z = 0, nil, day + 15, 0
		end
	elseif ys.st == 4 then
		local r = ysRuled(s)
		if r or not w or w.l <= 2 then
			ys.ch.e = r and "c" or (not w and "a" or "f")
			ys.st, ys.d5, ys.ch.l = 5, day, 0
			if quiet then
				table.insert(ys.sk, 5)
			else
				news(s, log, ysEpi(s, false))
			end
		end
	end
	while #ys.sk > 50 do
		table.remove(ys.sk, 1)
	end
end
-- web stSeen: a fault-line line when a pair's tension stage or war level rises (at most 2 a step; the arc's own pair is skipped)
function B.StSeen(s, quiet, log)
	local st = stS(s)
	local seen, ys, now, fv = st.seen, st.ys, {}, {}
	for k, T in pairs(tens(s)) do
		local v = type(T) == "table" and tonumber(T.v) or 0
		if v >= 25 then
			now[k] = v >= 80 and 3 or v >= 50 and 2 or 1
		end
	end
	for _, w in ipairs(s.wars or {}) do
		if type(w) == "table" and (w.l or 0) > 0 and w.a and w.b then
			local k = pairK(w.a, w.b)
			if w.l >= (now[k] or 0) then
				now[k], fv[k] = w.l, w.att or w.a
			end
		end
	end
	local keys = {}
	for k in pairs(now) do
		table.insert(keys, k)
	end
	table.sort(keys)
	local n = 0
	for _, k in ipairs(keys) do
		if now[k] ~= seen[k] then
			local up = now[k] > (seen[k] or 0)
			seen[k] = now[k]
			if up and not quiet and n < 2 and not (ys.st > 0 and ys.pair == k) then
				local a, b = split(k)
				local f = a and B.FlNews(a, b, math.clamp(now[k], 1, 4), { fav = fv[k] }) or ""
				if f ~= "" then
					n += 1
					news(s, log, f)
				end
			end
		end
	end
	for k in pairs(seen) do
		if not now[k] then
			seen[k] = nil
		end
	end
end
-- company feud lines F1-F5 (web stRvHour, stFeudBeat, wfFeudEnd; docs/story/arc-rivalries.md). Feud ends are os.time() here.
local function hqC(i)
	local st = Retail.RIVAL_START[i]
	local c = st and Data.Cities[st[1] + 1]
	return c and c.country
end
local function meC(s)
	local c = Data.Cities[(s.home and s.home.city) or 1] or Data.Cities[1]
	return c.country
end
local function feudPair(s, x)
	local a, b = hqC(x.a), x.b == -1 and meC(s) or hqC(x.b)
	return (a and b and a ~= b) and { a, b } or nil
end
local function stageOf(s, a, b)
	local T = tens(s)[pairK(a, b)]
	local v = type(T) == "table" and tonumber(T.v) or 0
	return v >= 80 and 3 or v >= 50 and 2 or v >= 25 and 1 or 0
end
local function atWar4(s, a, b)
	for _, w in ipairs(s.wars or {}) do
		if type(w) == "table" and (w.l or 0) >= 4 and ((w.a == a and w.b == b) or (w.a == b and w.b == a)) then
			return true
		end
	end
	return false
end
local function liveFeuds(s, now)
	local L = {}
	for _, x in ipairs(type(s.wf) == "table" and type(s.wf.cr) == "table" and s.wf.cr or {}) do
		if type(x) == "table" and Retail.RIVALS[x.a] and (x.b == -1 or Retail.RIVALS[x.b]) and (tonumber(x["end"]) or 0) > now then
			table.insert(L, x)
		end
	end
	return L
end
local function feudBeat(s, log, n, x, now)
	local A, Bn, cA, hp = rn(x.a), x.b == -1 and "your company" or rn(x.b), STCEO[x.a] or "?", feudPair(s, x)
	local rc = type(s.rivals) == "table" and s.rivals[x.a] and s.rivals[x.a].cities or {}
	local sh = {}
	for _, ci in ipairs(rc) do
		local mine = false
		if x.b == -1 then
			for _, o in ipairs(s.shops or {}) do
				mine = mine or o.city == ci
			end
			for _, o in ipairs(s.biz or {}) do
				mine = mine or o.city == ci
			end
		else
			mine = type(s.rivals[x.b]) == "table" and table.find(s.rivals[x.b].cities or {}, ci) ~= nil
		end
		if mine then
			table.insert(sh, ci)
		end
	end
	local ct = Data.Cities[#sh > 0 and pick(sh) or ((Retail.RIVAL_START[x.a] or { 0 })[1] + 1)] or Data.Cities[1]
	if n == 1 then
		news(s, log, ('%s snubs %s at the %s trade fair; %s calls it "a misunderstanding"'):format(A, Bn, ct.name, cA))
		if x.b == -1 then
			news(s, log, ("You took %s. We noticed."):format(ct.name), ("%s, %s"):format(STFIG[x.a] or "?", A))
		else
			for _, q in ipairs(STMQ[math.min(x.a, x.b) .. "_" .. math.max(x.a, x.b)] or {}) do
				news(s, log, '"' .. q[2] .. '"', ("%s, %s"):format(STFIG[q[1]], rn(q[1])))
			end
		end
	elseif n == 2 then
		news(s, log, "Counting House: money flows from the boardroom, not the ministry")
	elseif n == 3 and hp then
		local f = B.FlNews(hp[1], hp[2], 1)
		news(s, log, ("%s-%s tension rising; both CEOs accused of lobbying"):format(A, x.b == -1 and "rival" or Bn) .. ((f ~= "" and f:sub(1, 10) ~= "Old wounds") and (". " .. f) or ""))
	elseif n == 4 then
		if hp and atWar4(s, hp[1], hp[2]) then
			news(s, log, ('%s says the war "is nobody\'s fault". Shares of %s up %d%%'):format(cA, A, 3 + math.random(0, 9)))
		else
			news(s, log, x.b == -1 and ('%s of %s is "open to a conversation" in %s'):format(cA, A, ct.name) or ("%s and %s CEOs shake hands at %s"):format(A, Bn, ct.name))
		end
	end
end
-- web wfFeudEnd (F5)
local function feudEnd(s, log, f)
	if f.bb == -1 then
		news(s, log, "No hard feelings. Profit in shared cities is back to normal.", STCEO[f.a] or "?")
	else
		local c = capOf(hqC(f.a) or "")
		news(s, log, ("%s and %s shake hands at %s; the %s-%s rivalry is over"):format(STCEO[f.a] or "?", STCEO[f.bb] or "?", c and c.name or "?", rn(f.a), rn(f.bb)))
	end
end
function B.StRv(s, quiet, log, now)
	local r, day = stS(s).rv, s.days or 0
	now = now or os.time()
	local sk = r.sk
	if not quiet and (sk.f or 0) > 0 then
		table.insert(log, ("World: while you were away boardroom rivalries went through %d story beat%s"):format(sk.f, sk.f > 1 and "s" or ""))
		r.sk = {}
		sk = r.sk
	end
	local function fire(f, n, x)
		local bit = bit32.lshift(1, n)
		if bit32.band(f.b, bit) ~= 0 then
			return
		end
		f.b = bit32.bor(f.b, bit)
		if f.q then
			return
		end
		if quiet then
			sk.f = (sk.f or 0) + 1
		else
			feudBeat(s, log, n, x, now)
		end
	end
	local live = {}
	for _, x in ipairs(liveFeuds(s, now)) do
		local k, pk = tostring(x.a) .. "_" .. tostring(x.b) .. "_" .. tostring(x["end"]), tostring(x.a) .. "_" .. tostring(x.b)
		live[k] = true
		local f = r.feud[k]
		if type(f) ~= "table" then
			f = { d0 = day, b = 0, st = 0, a = x.a, bb = x.b }
			r.feud[k] = f
			if (r.cd[pk] or 0) > day then
				f.q = 1
			else
				r.cd[pk] = day + 30
			end
		end
		f.b = tonumber(f.b) or 0
		local hp = feudPair(s, x)
		local st = hp and stageOf(s, hp[1], hp[2]) or 0
		fire(f, 1, x)
		if (tonumber(r.nd[tostring(x.a)]) or -1) >= (f.d0 or 0) or day >= (f.d0 or 0) + 2 then -- web stNeedle (F2 on a needling donation)
			fire(f, 2, x)
		end
		if st > math.max(f.st or 0, 0) and st >= 1 and st <= 2 then
			fire(f, 3, x)
		end
		f.st = math.max(f.st or 0, st)
		if (hp and atWar4(s, hp[1], hp[2])) or x["end"] - now <= DAY then
			fire(f, 4, x)
		end
	end
	for k, f in pairs(r.feud) do
		if not live[k] and type(f) == "table" then
			f.b = tonumber(f.b) or 0
			if bit32.band(f.b, 32) == 0 then -- F5: the feud ended
				f.b = bit32.bor(f.b, 32)
				if quiet then
					if not f.q then
						sk.f = (sk.f or 0) + 1
					end
				elseif Retail.RIVALS[f.a] and (f.bb == -1 or Retail.RIVALS[f.bb]) then
					feudEnd(s, log, f)
				end
			end
			if bit32.band(f.b, 32) ~= 0 or (f.d0 or 0) < day - 20 then
				r.feud[k] = nil
			end
		elseif type(f) ~= "table" then
			r.feud[k] = nil
		end
	end
	for k, d in pairs(r.cd) do
		if (tonumber(d) or 0) <= day then
			r.cd[k] = nil
		end
	end
	for k, d in pairs(r.nd) do
		if (tonumber(d) or 0) < day - 15 then
			r.nd[k] = nil
		end
	end
end
-- web stHour, stepped once per game day; at most 24 missed steps catch up quietly
function B.StoryStep(s, log, now)
	local st = stS(s)
	now = now or os.time()
	if type(st.t) ~= "number" then
		st.t = now
		return
	end
	local n = 0
	while now - st.t >= DAY and n < 24 do
		st.t += DAY
		n += 1
		local quiet = now - st.t >= DAY
		for _, f in ipairs({ B.StRv, B.YsStep, B.StSeen }) do
			local ok, e = pcall(f, s, quiet, log, now)
			if not ok then
				warn("story", e)
			end
		end
	end
	if now - st.t >= DAY then
		st.t = now
	end
end
local function storyTick(s, log, ctx)
	local st = stS(s)
	B.StoryStep(s, log, ctx and ctx.now)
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
		t -= B.FinLeft(s) -- web ishAssets: open finance debt counts against you
	end
	return t
end
function B.Tick(s, log, ctx)
	aucTick(s, log, ctx.now)
	evTick(s, log, ctx)
	storyTick(s, log, ctx)
	if type(s.ish) == "table" then
		local x = B.Ish(s)
		local _, done = B.FinBill(s, ctx.hours)
		if done > 0 then
			table.insert(log, ("🛒 Item shop: %d finance deal%s paid off"):format(done, done > 1 and "s" or ""))
		end
		local e = B.E(s)
		if e.rp > 0 and ctx.hours then
			s.rp = (s.rp or 0) + e.rp * ctx.hours
		end
		-- vehicle pay bonus on what the contract trucks earned since the last tick
		local le = type(s.logi) == "table" and tonumber(s.logi.earned) or 0
		if x.le and le > x.le and e.pay ~= 0 then
			s.cash += (le - x.le) * e.pay
		end
		x.le = le
	end
end
-- item storage (web ishStorable, ishLoc, ishLo, ishStored, ishMove, ishLocTxt): machines can be stored in a city where you own a
-- Trucking company (record only, no gameplay effect). S.loc[k] = {[city] = units}, S.lo[k] = send order (city ids, oldest first).
-- web ishToPool: Roblox shop trucks always join the contract pool on purchase, so there are no idle shop trucks to move.
function B.Storable(i)
	return i ~= nil and i.cat == "mac"
end
local function hubs(s)
	return require(Shared:WaitForChild("Logistics")).Hubs(s)
end
function B.IshLoc(s, k)
	local S = B.Ish(s)
	S.loc = type(S.loc) == "table" and S.loc or {}
	local o, r, room = type(S.loc[k]) == "table" and S.loc[k] or {}, {}, S.own[k] or 0
	for _, c in ipairs(hubs(s)) do
		local n = math.min(room, math.max(0, math.floor(tonumber(o[tostring(c)]) or 0)))
		if n > 0 then
			r[tostring(c)], room = n, room - n
		end
	end
	return r
end
local function ishLo(S, k)
	S.lo = type(S.lo) == "table" and S.lo or {}
	if type(S.lo[k]) ~= "table" then
		S.lo[k] = {}
	end
	return S.lo[k]
end
function B.IshStored(s, k)
	local t = 0
	for _, n in pairs(B.IshLoc(s, k)) do
		t += n
	end
	return t
end
function B.IshMove(s, k, from, to)
	local i, S = B.ISHC[k], B.Ish(s)
	if not B.Storable(i) or not S.own[k] then
		return "Nothing to move"
	end
	to = tonumber(to)
	if not (to and table.find(hubs(s), to)) then
		return "Buy a Trucking company there first"
	end
	from = tonumber(from)
	local cur = B.IshLoc(s, k)
	if from then
		if not cur[tostring(from)] then
			return "Not stored there"
		end
		if from == to then
			return "Already stored there"
		end
	elseif B.IshStored(s, k) >= S.own[k] then
		return "All units are already stored"
	end
	if from then
		cur[tostring(from)] -= 1
		if cur[tostring(from)] <= 0 then
			cur[tostring(from)] = nil
		end
	end
	cur[tostring(to)] = (cur[tostring(to)] or 0) + 1
	S.loc[k] = cur
	local lo = ishLo(S, k)
	if from then
		for ix = #lo, 1, -1 do
			if lo[ix] == from then
				table.remove(lo, ix)
				break
			end
		end
	end
	table.insert(lo, to)
	while #lo > 200 do
		table.remove(lo, 1)
	end
	return ""
end
-- web ishSell storage step: unstored units are sold first, then the most recently sent city (s.lo order, else the last-filled city)
local function ishSellLoc(s, S, k, n)
	if not (B.Storable(B.ISHC[k]) and type(S.loc) == "table" and S.loc[k]) then
		return
	end
	local m = B.IshLoc(s, k)
	if n - 1 < B.IshStored(s, k) then
		local lo, c = ishLo(S, k), nil
		for ix = #lo, 1, -1 do
			if m[tostring(lo[ix])] then
				c = tostring(lo[ix])
				table.remove(lo, ix)
				break
			end
		end
		if not c then
			for kk in pairs(m) do
				c = kk
			end
		end
		if c then
			m[c] -= 1
			if m[c] <= 0 then
				m[c] = nil
			end
		end
	end
	S.loc[k] = n - 1 > 0 and m or nil
	if n - 1 <= 0 and type(S.lo) == "table" then
		S.lo[k] = nil
	end
end
function B.IshLocTxt(s, k)
	local n, p = B.Ish(s).own[k] or 0, {}
	for c, q in pairs(B.IshLoc(s, k)) do
		table.insert(p, ("%d in %s"):format(q, Data.Cities[tonumber(c)] and Data.Cities[tonumber(c)].name or "?"))
	end
	local u = n - B.IshStored(s, k)
	if u > 0 then
		table.insert(p, u .. " not stored")
	end
	return table.concat(p, ", ")
end
function B.Act(s, ctx, a, x, y, z)
	local now = ctx.now
	if a == "prya" then
		local lg = {}
		local ok, m = B.StPriyaAns(s, x == 1, lg)
		return ok, ok and (lg[#lg] or m) or m
	end
	if a == "bid" and B.ShBid then
		local r = table.pack(B.ShBid(s, ctx, x, y))
		if r[1] ~= nil then
			return r[1], r[2]
		end
	end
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
		local fin = z == true or z == 1 or z == "fin"
		if fin then
			-- web ishBuy fin: 25% down, the rest plus 12% interest over 72 game days
			if #S.fin >= B.MAXFIN then
				return false, "Too many open finance deals"
			end
			local down = math.floor(tot * B.DOWN + 0.5)
			if s.cash < down then
				return false, "Need " .. money(down) .. " down"
			end
			local debt = math.floor((tot - down) * (1 + B.INT) + 0.5)
			s.cash -= down
			if debt > 0 then
				table.insert(S.fin, { k = i.k, n = q, left = debt, pay = debt / B.TERM })
			end
		else
			if s.cash < tot then
				return false, "Needs " .. money(tot)
			end
			s.cash -= tot
		end
		S.own[i.k] = (S.own[i.k] or 0) + q
		S.val[i.k] = (S.val[i.k] or 0) + tot
		S.st[i.k] = (S.st[i.k] or 0) + q
		if i.tr > 0 then
			-- web: shop trucks always join the contract pool (clamped to TRK_CEIL), tracked in s.pl
			local l = require(Shared:WaitForChild("Logistics")).LG(s)
			local a = math.max(0, math.min(i.tr * q, B.CEIL - (l.trucks or 2)))
			l.trucks = (l.trucks or 2) + a
			S.pl += a
		end
		return true, ("Bought %d × %s%s for %s"):format(q, i.n, fin and " on finance" or "", money(tot))
	elseif a == "imove" then
		local m = B.IshMove(s, x, y, z)
		return m == "", m == "" and ("Moved a %s to %s"):format(string.lower(B.ISHC[x].n), Data.Cities[tonumber(z)].name) or m
	elseif a == "isell" then
		local i = B.ISHC[x]
		local S = B.Ish(s)
		local n = i and S.own[i.k] or 0
		if n < 1 then
			return false, "Nothing to sell"
		end
		for _, f in ipairs(S.fin) do
			if f.k == i.k then
				return false, "Pay off the finance deal first"
			end
		end
		-- web ishSell: its trucks leave the pool, never trucks you bought yourself and never busy ones
		-- (Roblox has no idle fleet vehicles, so all of its trucks come from the pool: fewer than i.tr shop trucks there = busy)
		local fromP, l = 0, nil
		if i.tr > 0 then
			l = require(Shared:WaitForChild("Logistics")).LG(s)
			fromP = i.tr
			if fromP > S.pl or (l.trucks or 2) - fromP < math.max(1, #(l.jobs or {})) then
				return false, "Its trucks are busy"
			end
		end
		for _, j in ipairs(B.ISH) do
			if j.prev == i.k and (S.own[j.k] or 0) > 0 and n == 1 then
				return false, ("Sell your %s first"):format(string.lower(j.n))
			end
		end
		ishSellLoc(s, S, i.k, n)
		local v = math.floor((S.val[i.k] or 0) / n * B.SELL)
		S.val[i.k] = (S.val[i.k] or 0) * (n - 1) / n
		S.own[i.k] = n - 1
		s.cash += v
		if fromP > 0 then
			l.trucks = (l.trucks or 2) - fromP
			S.pl -= fromP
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
	local Wk = require(Shared:WaitForChild("Weekly"))
	local sh = Wk.Attr("AUCW")
	sh = type(sh) == "table" and sh.wk == w and type(sh.lots) == "table" and sh or nil
	if sh then
		txt(("Week %d · closes in %s. Three lots, the same in every server: bids are between real players. Your bid is taken from cash and returned if someone outbids you; winners collect when the week ends."):format(w, left(B.WkEnd(w) - now)))
	else
		txt(("Three one-of-a-kind lots a week, bid against the rival companies. Your bid is held until you are outbid or the hammer falls in %s."):format(left(B.WkEnd(w) - now)))
	end
	local me = game:GetService("Players").LocalPlayer
	for i, o in ipairs(B.Lots(w)) do
		local mb = a.bids and a.bids[o.id]
		local mine = mb and mb.amt
		local riv = B.Rival(o, now)
		local v = sh and Wk.Doc(sh.lots[o.id])
		local min = sh and Wk.Min(o, v) or B.MinBid(s, o, now)
		ui.bid[i] = math.max(ui.bid[i] or 0, min)
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s"):format(B.AUCT[o.t][1], o.n), 13, T.ink, kit.BOLD, 1)
		kit.text(r, ("%s · %s"):format(B.AUCT[o.t][2], B.Perk(o)), 12, T.good, kit.SANS, 2)
		if sh then
			local top = v and me and v.u == me.UserId
			kit.text(r, (v and ("High bid %s · %s"):format(kit.money(v.hi), top and "You" or v.n) or ("Opening bid %s"):format(kit.money(o.base))) .. (mb and mb.pend and " · your bid is being confirmed" or (mine and not top) and (" · your %s is held in escrow"):format(kit.money(mine)) or "") .. (" · min %s"):format(kit.money(min)), 12, top and T.accent or T.muted, kit.MONO, 3)
		else
			kit.text(r, mine and ("You lead with %s · %s is at %s"):format(kit.money(mine), o.who, kit.money(riv)) or ("%s leads with %s"):format(o.who, kit.money(math.max(riv, o.base * 0.6))), 12, mine and T.accent or T.muted, kit.MONO, 3)
		end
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
			local v2 = ui.bid[i]
			ui.bid[i] = nil
			kit.act("more", "baz", "bid", i, v2)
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
	local fins = type(s.ish) == "table" and type(s.ish.fin) == "table" and s.ish.fin or {}
	local tr = type(s.logi) == "table" and tonumber(s.logi.trucks) or 2
	txt(("Finance %s/day · %d deal%s · %s left · Fleet %d trucks (%d from the shop) · pay %+d%% · speed %+d%%"):format(kit.money(B.FinHr(s)), #fins, #fins == 1 and "" or "s", kit.money(B.FinLeft(s)), tr, B.Tr(s), math.floor(e.pay * 100 + 0.5), math.floor(e.spd * 100 + 0.5)), T.muted, 12, kit.MONO)
	local fb = kit.buttons(kit.row(body, nx()), 1)
	kit.pill(fb, "Pay cash", ui.fin and "ghost" or "solid", function()
		ui.fin = false
		kit.repaint()
	end)
	kit.pill(fb, ("Finance: %d%% down, %d days, %d%% interest"):format(B.DOWN * 100, B.TERM, B.INT * 100), ui.fin and "solid" or "ghost", function()
		ui.fin = true
		kit.repaint()
	end)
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
				local tot = B.Quote(s, i, 1, now)
				kit.pill(b, ui.fin and (kit.money(math.floor(tot * B.DOWN + 0.5)) .. " down") or ("Buy " .. kit.money(tot)), "solid", function()
					kit.act("more", "baz", "ibuy", i.k, 1, ui.fin == true)
				end)
			end
			local owed = false
			for _, f in ipairs(fins) do
				owed = owed or f.k == i.k
			end
			if n > 0 and not owed then
				kit.pill(b, "Sell", "ghost", function()
					kit.act("more", "baz", "isell", i.k)
				end)
			end
			if n > 0 and B.Storable(i) then
				local hs, loc = hubs(s), B.IshLoc(s, i.k)
				local un = n - B.IshStored(s, i.k)
				local rr = kit.row(body, nx())
				kit.text(rr, "📦 " .. (#hs == 0 and "Buy a Trucking company to store machines" or B.IshLocTxt(s, i.k)), 12, T.muted, kit.SANS, 1)
				local bb = kit.buttons(rr, 2)
				for _, c in ipairs(hs) do
					local from = nil
					if un <= 0 then
						for fc in pairs(loc) do
							from = from or (tonumber(fc) ~= c and tonumber(fc) or nil)
						end
					end
					if un > 0 or from then
						kit.pill(bb, "→ " .. (Data.Cities[c] and Data.Cities[c].name or "?"), "chip", function()
							kit.act("more", "baz", "imove", i.k, from, c)
						end)
					end
				end
			end
		end
	end
	kit.section(body, "Finance deals", nx())
	for _, f in ipairs(fins) do
		local it = B.ISHC[f.k]
		txt(("%d x %s · %s/day · %s left · about %d days"):format(f.n or 1, it and it.n or f.k, kit.money(f.pay or 0), kit.money(f.left or 0), math.ceil((f.left or 0) / math.max(1e-9, f.pay or 1))), T.ink)
	end
	if #fins == 0 then
		txt("No open finance deals.")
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
		local sb = require(Shared:WaitForChild("Weekly")).Attr("EVTB")
		if type(sb) == "table" and sb.w == c.w and type(sb.top) == "table" then
			-- shared board (web wevBoard): real players, the top 10 and the world total; my rank as the server last read it
			local me = game:GetService("Players").LocalPlayer
			local rk = tostring(me and me:GetAttribute("EVRK") or "0:0")
			rows, rank, tot = {}, tonumber(rk:match("^(%d+)")) or 0, (tonumber(sb.tot) or 0)
			for _, x in ipairs(sb.top) do
				table.insert(rows, { n = tostring(x.n), s = tonumber(x.s) or 0, me = me and x.u == me.UserId })
			end
			txt(("Your score %s · %d players on the board"):format(kit.money(math.floor(mine) * 1000), tonumber(sb.n) or 0), T.muted, 12, kit.MONO)
		end
		txt(("%s %s"):format(c.e.i, c.e.n), T.ink, 15, kit.BOLD)
		txt(c.e.how)
		txt("This week: " .. c.e.fx, T.good)
		txt(("Ends in %s · world goal %d%% (%s of %s)"):format(left(c.t1 - now), math.min(100, tot / c.e.goal * 100), kit.money(tot * 1000), kit.money(c.e.goal * 1000)), T.accent, 12, kit.MONO)
		kit.section(body, rank > 0 and ("Standings · you are #%d"):format(rank) or "Standings · you are not on the board yet", nx())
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
	-- web stPriyaHtml: Priya's call waits 3 days for an answer
	local rv = type(st.rv) == "table" and st.rv or {}
	if type(rv.pc) == "table" and (s.days or 0) <= (tonumber(rv.pc.d) or 0) + 3 then
		local r = kit.row(body, nx())
		kit.text(r, "📞 Priya Lindqvist is waiting for an answer · The Ledger story. Do you want to comment?", 12, T.ink, kit.BOLD, 1)
		local b = kit.buttons(r, 2)
		kit.pill(b, "No comment", "ghost", function()
			kit.act("more", "baz", "prya", 0)
		end)
		kit.pill(b, "Talk", "solid", function()
			kit.act("more", "baz", "prya", 1)
		end)
	end
	-- web storyApp journal: the last 30 story lines
	kit.section(body, "Journal", nx())
	local j = type(st.j) == "table" and st.j or {}
	if #j == 0 then
		txt("No story lines yet. They appear as the world moves.")
	end
	for i = 1, math.min(30, #j) do
		local x = j[i]
		if type(x) == "table" and type(x.t) == "string" then
			txt((x.f and (x.f .. ": ") or "") .. x.t .. ("  · Day %d"):format(tonumber(x.d) or 0), T.ink)
		end
	end
end
B.APPS = { auction = { { "auction", "Auctions", "7c2d12", "🔨" }, auctionUI }, ishop = { { "ishop", "Item Shop", "0f766e", "🛒" }, shopUI }, events = { { "events", "Events", "1d4ed8", "🌍" }, eventsUI }, story = { { "story", "Story", "581c87", "📖" }, storyUI } }
return B

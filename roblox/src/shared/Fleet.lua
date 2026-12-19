-- Depots (per-city stock, S.inv, warehouses whCap/whUp/whSell) and vehicles (VEH, depart, runFleet, routeStep, vFuel, legMs),
-- per-vehicle upgrades (FUP, fupLv, fupCostL, fupBuy, fupMax, fupMig) and resale (vSellP, vSellOk), freight systems (FXT, FXW,
-- fuelM, fxTier, fxHire, fxCap, fxCond, fxUp, fxFee, fxWear, fxTon, fxDay, fxService, fxMgr). Not ported: the web lx shipment board
-- (fxCap caps Roblox hired carriers instead).
-- Auto-line (Shared/AutoLine.lua) uses Fleet.Idle and the qmax load cap of Fleet.Depart.
-- Goods live in the city depot where they were made or bought; vehicles move them between cities.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Research = require(script.Parent:WaitForChild("Research"))

local Fleet = {}
Fleet.FUELFIX = 0.4
Fleet.ByKey = {}
for _, v in ipairs(Data.Veh) do
	Fleet.ByKey[v.key] = v
end
Fleet.ISLAND = { ["Reykjavík"] = true, Auckland = true, Tokyo = true, Manila = true, Jakarta = true }

function Fleet.Inv(s, ci)
	s.inv = s.inv or {}
	local k = tostring(ci)
	s.inv[k] = s.inv[k] or {}
	return s.inv[k]
end
function Fleet.Tpu(g)
	local t = Data.Tpu[g]
	return (t and t > 0) and t or 1
end
-- Tonnes stored in a city depot.
function Fleet.Stored(s, ci)
	local t = 0
	for g, n in pairs((s.inv or {})[tostring(ci)] or {}) do
		if n > 0 then
			t += n * Fleet.Tpu(g)
		end
	end
	return t
end
-- Warehouses (whCap, whCost, whUp, whSell, ensureWh): each city's depot must be bought.
-- s.wh[ci] = level; space is 400 t x 2^level. s.whFree[ci] = opened for free (land, deliveries).
function Fleet.HasWh(s, ci)
	return (s.wh or {})[tostring(ci)] ~= nil
end
function Fleet.Cap(s, ci)
	local l = (s.wh or {})[tostring(ci)]
	return l and 400 * 2 ^ l * Research.Wh(s) * require(script.Parent:WaitForChild("Bazaar")).WhMult(s) or 0
end
function Fleet.Room(s, ci)
	return math.max(0, Fleet.Cap(s, ci) - Fleet.Stored(s, ci))
end
local function cprice(ci)
	local E = require(script.Parent.Economy)
	return E.PRICE[Data.Cities[tonumber(ci)].size or 3]
end
function Fleet.WhCost(ci)
	return math.floor(3000 * cprice(ci) + 0.5)
end
function Fleet.WhUp(s, ci)
	return math.floor(4000 * cprice(ci) * 2 ^ ((s.wh or {})[tostring(ci)] or 0) + 0.5)
end
function Fleet.WhSell(s, ci)
	local k = tostring(ci)
	local v = (s.whFree or {})[k] and 0 or Fleet.WhCost(ci)
	for l = 0, ((s.wh or {})[k] or 0) - 1 do
		v += math.floor(4000 * cprice(ci) * 2 ^ l + 0.5)
	end
	return math.floor(v * 0.5 + 0.5)
end
function Fleet.EnsureWh(s, ci, paid)
	s.wh = s.wh or {}
	local k = tostring(ci)
	if s.wh[k] == nil then
		s.wh[k] = 0
		Fleet.Inv(s, ci)
		if not paid then
			s.whFree = s.whFree or {}
			s.whFree[k] = true
		end
	end
end

function Fleet.Km(a, b)
	local r = math.rad
	local dlat, dlon = r(b.lat - a.lat), r(b.lon - a.lon)
	local h = math.sin(dlat / 2) ^ 2 + math.cos(r(a.lat)) * math.cos(r(b.lat)) * math.sin(dlon / 2) ^ 2
	return 2 * 6371 * math.asin(math.min(1, math.sqrt(h)))
end
function Fleet.Landmass(ci)
	local c = Data.Cities[ci]
	if Fleet.ISLAND[c.name] then
		return "i" .. ci
	end
	if c.lon < -30 then
		return "am"
	end
	if c.lat < -10 and c.lon > 110 then
		return "oc"
	end
	return "afeu"
end
function Fleet.CanGo(v, from, to)
	return from ~= to and (Fleet.ByKey[v.type].cls ~= "truck" or Fleet.Landmass(from) == Fleet.Landmass(to))
end
-- Vehicle upgrades, bought per vehicle (web FUP, index.html 1533): Engine tuning +8% speed and Reinforced chassis +12% capacity
-- a level, max 20, cost base x 1.6^level and x1.3 a level past level 10. Every vehicle type can be upgraded (web isTruck).
Fleet.FUP = {
	spd = { n = "Engine tuning", d = "drives faster", per = 0.08, max = 20, base = 25000, g = 1.6 },
	cap = { n = "Reinforced chassis", d = "carries more weight", per = 0.12, max = 20, base = 30000, g = 1.6 },
}
Fleet.FUPK = { "spd", "cap" }
local function rnd(x)
	return math.floor(x + 0.5)
end
-- web fupMig: old fleet-wide levels (s.fup) carry over once to every vehicle owned at the switch that has no levels yet.
-- Levels only; no cash moves, and v.upPaid stays 0 so resale never pays back for levels bought fleet-wide.
function Fleet.Mig(s)
	if s.fupMig then
		return
	end
	s.fupMig = 1
	local o = type(s.fup) == "table" and s.fup or {}
	local sp, ca = tonumber(o.spd) or 0, tonumber(o.cap) or 0
	if sp == 0 and ca == 0 then
		return
	end
	for _, v in ipairs(s.fleet or {}) do
		if Fleet.ByKey[v.type] and not v.up then
			v.up = { spd = math.min(Fleet.FUP.spd.max, sp), cap = math.min(Fleet.FUP.cap.max, ca) }
		end
	end
end
-- web fupLv: whole level 0..max
function Fleet.Lv(v, k)
	local F = Fleet.FUP[k]
	if not (F and v and Fleet.ByKey[v.type]) then
		return 0
	end
	local l = tonumber(type(v.up) == "table" and v.up[k]) or 0
	if l ~= l then
		return 0
	end
	return math.max(0, math.min(F.max, math.floor(l)))
end
-- web fupM
function Fleet.M(v, k)
	return 1 + Fleet.FUP[k].per * Fleet.Lv(v, k)
end
-- web fupCostL
function Fleet.UpCostL(k, l)
	local F = Fleet.FUP[k]
	return rnd(F.base * F.g ^ math.min(l, 10) * 1.3 ^ math.max(0, l - 10))
end
-- web fupCost (0 when maxed)
function Fleet.UpCost(v, k)
	local l = Fleet.Lv(v, k)
	return l >= Fleet.FUP[k].max and 0 or Fleet.UpCostL(k, l)
end
-- web fupMaxCost: every remaining level
function Fleet.UpMaxCost(v, k)
	local t = 0
	for l = Fleet.Lv(v, k), Fleet.FUP[k].max - 1 do
		t += Fleet.UpCostL(k, l)
	end
	return t
end
-- web fupSpent: list price of the levels the vehicle has
function Fleet.UpSpent(v)
	local t = 0
	for _, k in ipairs(Fleet.FUPK) do
		for l = 0, Fleet.Lv(v, k) - 1 do
			t += Fleet.UpCostL(k, l)
		end
	end
	return t
end
local function vname(v)
	return ("%s #%s"):format(Fleet.ByKey[v.type].name, tostring(v.id))
end
local function findV(s, id)
	id = tonumber(id)
	for i, v in ipairs(s.fleet or {}) do
		if v.id == id then
			return v, i
		end
	end
	return nil
end
local function addPaid(v, c)
	v.upPaid = math.max(0, tonumber(v.upPaid) or 0) + c
end
-- web fupBuy: one level. Server computes level and price; the client only names the vehicle and the upgrade.
function Fleet.UpBuy(s, id, k)
	local F, v = Fleet.FUP[k], findV(s, id)
	if not (F and v and Fleet.ByKey[v.type]) then
		return false, "Vehicle not found"
	end
	local l, c = Fleet.Lv(v, k), Fleet.UpCost(v, k)
	if l >= F.max then
		return false, ("%s is maxed out on %s"):format(F.n, vname(v))
	end
	if s.cash < c then
		return false, ("Need $%d for %s"):format(c, F.n)
	end
	s.cash -= c
	v.up = type(v.up) == "table" and v.up or {}
	v.up[k] = l + 1
	addPaid(v, c)
	return true, ("%s: %s level %d, %s +%d%%"):format(vname(v), F.n, l + 1, k == "spd" and "drives" or "carries", rnd(F.per * (l + 1) * 100))
end
-- web fupMax: every remaining level, or as many as the cash covers
function Fleet.UpMax(s, id, k)
	local F, v = Fleet.FUP[k], findV(s, id)
	if not (F and v and Fleet.ByKey[v.type]) then
		return false, "Vehicle not found"
	end
	local l0 = Fleet.Lv(v, k)
	if l0 >= F.max then
		return false, ("%s is maxed out on %s"):format(F.n, vname(v))
	end
	local l, spent = l0, 0
	while l < F.max and s.cash - spent >= Fleet.UpCostL(k, l) do
		spent += Fleet.UpCostL(k, l)
		l += 1
	end
	if l == l0 then
		return false, ("Need $%d for %s"):format(Fleet.UpCostL(k, l0), F.n)
	end
	s.cash -= spent
	v.up = type(v.up) == "table" and v.up or {}
	v.up[k] = l
	addPaid(v, spent)
	return true, ("%s: %s %d→%d%s for $%d, %s +%d%%"):format(vname(v), F.n, l0, l, l < F.max and " (as far as your cash went)" or " (maxed)", spent, k == "spd" and "drives" or "carries", rnd(F.per * l * 100))
end
-- web fxCond: condition 0-100 (100 when unset: old saves)
function Fleet.Cond(v)
	local c = tonumber(v and v.cond)
	return (c and c >= 0 and c <= 100) and c or 100
end
-- ===== Freight systems (web FREIGHT SYSTEMS, index.html 11780-11816): fuel price index, condition and service, reputation =====
-- s.fx = {tons, paid, svc, day}; per vehicle v.cond (100 when unset, so old saves keep working) and v.paid.
-- Roblox: the fuel index is not stored per save. It is a seeded walk of the game day (one real hour, os.time() // 3600), so every
-- server and the client show the same index and history for the same day (web keeps a random walk in S.lx.fx).
Fleet.FXT = {
	{ n = "Local Haulier", t = 0, disc = 0, jobs = 0, sv = 0 },
	{ n = "Regional Carrier", t = 1500, disc = 0.03, jobs = 10, sv = 0.05 },
	{ n = "National Freight", t = 15000, disc = 0.06, jobs = 20, sv = 0.1 },
	{ n = "Global Freight", t = 150000, disc = 0.1, jobs = 40, sv = 0.15 },
}
Fleet.FXW = { truck = 4, ship = 1.5, plane = 2 }
Fleet.FXM, Fleet.FXS = 3e-4, 0.015
Fleet.FXSLOTS = 100 -- web lxc().maxJobs 40 + maxSh 60: base cap on hired shipments in flight (fxCap)
Fleet.FXWIN = 120 -- days walked to reach today's index (0.94^120: the start point no longer matters)
function Fleet.GameDay(t)
	return math.floor((t or os.time()) / 3600)
end
-- deterministic dice for (day, k): integer mixing kept below 2^53
local function dice(day, k)
	local x = (day % 1000003) * 7919 + k * 104729 + 1013904223
	for _ = 1, 3 do
		x = (x * 69069 + 1) % 4294967296
		x = bit32.bxor(x, bit32.rshift(x, 15))
	end
	return x / 4294967296
end
Fleet.Dice = dice
local walkMemo = { day = nil, v = nil }
-- web fxDay walk: mean reversion (log x 0.94 + noise ±5%), 3.5% a day chance of a spike (x1.3-1.55) or crash (x0.7-0.8)
-- that is flagged for 6-11 days, clamped 0.6-2; 24 points of history. Returns {fuel, h, ev}.
function Fleet.FuelWalk(day)
	day = math.floor(tonumber(day) or Fleet.GameDay())
	if walkMemo.day == day then
		return walkMemo.v
	end
	local m, ev, h = 1, nil, {}
	for d = day - Fleet.FXWIN + 1, day do
		if ev then
			ev.left -= 1
			if ev.left <= 0 then
				ev = nil
			end
		end
		m = math.exp(math.log(m) * 0.94 + (dice(d, 1) + dice(d, 2) - 1) * 0.05)
		if dice(d, 3) < 0.035 then
			local up = dice(d, 4) < 0.5
			m *= up and (1.3 + dice(d, 5) * 0.25) or (0.7 + dice(d, 6) * 0.1)
			ev = { up = up, left = 6 + math.floor(dice(d, 7) * 6) }
		end
		m = math.min(2, math.max(0.6, m))
		if d > day - 24 then
			table.insert(h, math.floor(m * 1000 + 0.5) / 1000)
		end
	end
	local v = { fuel = m, h = h, ev = ev and { up = ev.up, left = ev.left } or nil }
	walkMemo.day, walkMemo.v = day, v
	return v
end
-- web fuelM: today's fuel price index (0.6-2) x the world-event factor (web wevFuelF, Bazaar.FuelF: 0.75 Freight Rush, 1.3 Oil Shock;
-- from the shared week, the same on every server)
function Fleet.FuelM(t)
	local ok, B = pcall(require, Shared:WaitForChild("Bazaar"))
	local f = ok and type(B) == "table" and B.FuelF and B.FuelF(t) or 1
	local fu = Fleet.FuelWalk(Fleet.GameDay(t)).fuel
	if Fleet.WW then -- web wwarDay: fuel x1.4 (max 2) when the World War starts and never under 1.3 while it lasts (Shared/WWar.lua)
		fu = math.max(1.3, math.min(2, fu * 1.4))
	end
	return fu * ((type(f) == "number" and f >= 0.75 and f <= 1.3) and f or 1)
end
-- web FX(): defaults every field (old saves have none)
function Fleet.FX(s)
	local f = type(s.fx) == "table" and s.fx or {}
	s.fx = f
	for _, k in ipairs({ "tons", "paid", "svc" }) do
		local n = tonumber(f[k])
		f[k] = (n and n == n and n > 0 and n < math.huge) and n or 0
	end
	f.day = math.floor(tonumber(f.day) or Fleet.GameDay())
	return f
end
-- web fxTier
function Fleet.Tier(s)
	local t = tonumber(type(s.fx) == "table" and s.fx.tons) or 0
	local i = 1
	for k, T in ipairs(Fleet.FXT) do
		if t >= T.t then
			i = k
		end
	end
	local T = Fleet.FXT[i]
	return { i = i, n = T.n, t = T.t, disc = T.disc, jobs = T.jobs, sv = T.sv }
end
-- web fxHire: multiplier on hired-carrier fees
function Fleet.HireM(s)
	return (0.4 + 0.6 * Fleet.FuelM()) * (1 - Fleet.Tier(s).disc)
end
-- web fxCap: hired shipments in flight
function Fleet.SlotCap(s)
	return Fleet.FXSLOTS + Fleet.Tier(s).jobs
end
-- web vPrice
function Fleet.Price(v)
	local p = tonumber(v and v.paid)
	if p and p > 0 then
		return p
	end
	local V = v and Fleet.ByKey[v.type]
	return V and V.cost or 0
end
-- web fxUp: upkeep per game day, up to twice as much when worn out
function Fleet.Upkeep(v)
	return Fleet.Price(v) * Fleet.FXM * (1 + (100 - Fleet.Cond(v)) / 100)
end
-- web fxFee: service back to 100%, less the reputation discount
function Fleet.Fee(s, v)
	return rnd(Fleet.Price(v) * Fleet.FXS * (100 - Fleet.Cond(v)) / 100 * (1 - Fleet.Tier(s).sv))
end
-- web fxWear: condition falls FXW[class] per 1000 km; below 40% a departure may break down (+15-50% on the leg). Cargo is never lost.
function Fleet.Wear(v, km, rand)
	rand = rand or math.random
	local V = Fleet.ByKey[v.type]
	local k = V and Fleet.FXW[V.cls] or 2
	v.cond = math.max(0, Fleet.Cond(v) - (tonumber(km) or 0) / 1000 * k)
	local c = v.cond
	if c < 40 and v.arr and v.dep and rand() < 0.06 + 0.3 * (40 - c) / 40 then
		local x = (v.arr - v.dep) * (0.15 + rand() * 0.35)
		v.arr += x
		v.bd = (tonumber(v.bd) or 0) + 1
		return ("%s broke down (%d%% condition): +%d min delay"):format(vname(v), math.floor(c + 0.5), math.ceil(x / 60))
	end
	return nil
end
-- web fxTon: tonnes your own vehicles deliver build reputation
function Fleet.Ton(s, g, q, log)
	if not (tonumber(q) and q > 0) then
		return
	end
	local f = Fleet.FX(s)
	local a = Fleet.Tier(s).i
	f.tons += q * Fleet.Tpu(g)
	local b = Fleet.Tier(s)
	if b.i > a and log then
		table.insert(log, ("Freight reputation: %s. Hire fees -%d%%, +%d shipment slots"):format(b.n, rnd(b.disc * 100), b.jobs))
	end
end
-- web fxDay upkeep: accrue (index.html ~4374) runs simDay -> fxDay for every game hour crossed, offline too (capped at OFFCAP=720),
-- so missed days are charged here once each. Shared/Offline.lua does not charge fleet upkeep, so nothing is charged twice; the
-- persisted f.day marker (set to the current day for new saves) stops a rejoin from paying the same day again.
-- Each day's pay is capped by the cash on hand, as on the web.
Fleet.OFFCAP = 720
function Fleet.Day(s, now, log)
	local f = Fleet.FX(s)
	local day = Fleet.GameDay(now)
	if f.day <= 0 then -- unset marker (blank fx table): start the clock, nothing to back-charge
		f.day = day
		return 0
	end
	if day <= f.day then
		return 0
	end
	local n = math.min(day - f.day, Fleet.OFFCAP)
	f.day = day
	local tot = 0
	for i = 1, n do
		for _, v in ipairs(s.fleet or {}) do -- web fxDay: fxMgr on every vehicle once a day
			Fleet.Mgr(s, v)
		end
		local d = day - n + i
		-- web fxDay: a fuel spike or crash that starts today is logged ("Fuel prices spike: freight is dearer")
		if i == n and log then -- only the last day is logged, so only walk the fuel price then (cheap rejoin after a long absence)
			local W0 = Fleet.FuelWalk(d - 1)
			local W = Fleet.FuelWalk(d)
			if W.ev and not (W0.ev and W0.ev.up == W.ev.up and W0.ev.left == W.ev.left + 1) then
				table.insert(log, W.ev.up and "Fuel prices spike: freight is dearer" or "Fuel prices crash: freight is cheaper")
			end
		end
		local up = 0
		for _, v in ipairs(s.fleet or {}) do
			up += Fleet.Upkeep(v)
		end
		local pay = math.min(up, math.max(0, tonumber(s.cash) or 0))
		if pay > 0 then
			s.cash -= pay
			f.paid += pay
			tot += pay
		end
	end
	return tot
end
-- web fxService: parked vehicles only; the fee is worked out here from the saved condition, never from the client
function Fleet.Service(s, id)
	local v = findV(s, id)
	if not (v and Fleet.ByKey[v.type]) then
		return false, "Vehicle not found"
	end
	if v.arr then
		return false, "Service it when it is parked"
	end
	local fee = Fleet.Fee(s, v)
	if not (fee > 0) then
		return false, "Already in top condition"
	end
	if s.cash < fee then
		return false, ("Need $%d for the service"):format(fee)
	end
	s.cash -= fee
	Fleet.FX(s).svc += fee
	v.cond = 100
	return true, ("%s serviced for $%d"):format(vname(v), fee)
end
-- web FXMGR / fxMgr: the Depot head services any idle vehicle under 99.5% back to 100%; otherwise the Trucking head services idle
-- trucks under 45%. Normal fee. Runs before each departure and once a day.
Fleet.FXMGR = 45
function Fleet.Mgr(s, v, log)
	if not (v and not v.arr and Fleet.ByKey[v.type]) then
		return false
	end
	local St = require(Shared:WaitForChild("Staff"))
	local who
	if St.Has(s, "depot") and Fleet.Cond(v) < 99.5 then
		who = "Depot"
	elseif Fleet.ByKey[v.type].cls == "truck" and St.Has(s, "truck") and Fleet.Cond(v) < Fleet.FXMGR then
		who = "Trucking"
	else
		return false
	end
	local fee = Fleet.Fee(s, v)
	if not (fee > 0) or s.cash < fee then
		return false
	end
	s.cash -= fee
	local f = Fleet.FX(s)
	f.svc += fee
	v.cond = 100
	if log then
		table.insert(log, ("%s manager serviced %s ($%d)"):format(who, vname(v), fee))
	end
	return true
end
-- web fupMaxAll: max both upgrades on every truck, cheapest levels first while the cash lasts
function Fleet.MaxAll(s)
	local T = {}
	for _, v in ipairs(s.fleet or {}) do
		if Fleet.ByKey[v.type] and Fleet.ByKey[v.type].cls == "truck" then
			table.insert(T, v)
		end
	end
	if #T == 0 then
		return false, "No trucks to upgrade"
	end
	local function left()
		local t = 0
		for _, v in ipairs(T) do
			for _, k in ipairs(Fleet.FUPK) do
				t += Fleet.UpMaxCost(v, k)
			end
		end
		return t
	end
	if left() <= 0 then
		return false, "Every truck is already maxed"
	end
	local n, spent = 0, 0
	while true do
		local b
		for _, v in ipairs(T) do
			for _, k in ipairs(Fleet.FUPK) do
				local l = Fleet.Lv(v, k)
				if l < Fleet.FUP[k].max then
					local c = Fleet.UpCostL(k, l)
					if not b or c < b.c then
						b = { v = v, k = k, c = c }
					end
				end
			end
		end
		if not b or s.cash < b.c then
			break
		end
		s.cash -= b.c
		spent += b.c
		b.v.up = type(b.v.up) == "table" and b.v.up or {}
		b.v.up[b.k] = Fleet.Lv(b.v, b.k) + 1
		addPaid(b.v, b.c)
		n += 1
	end
	if n == 0 then
		return false, "Not enough cash for even one upgrade level"
	end
	local l = left()
	return true, l > 0 and ("Bought %d upgrade levels for $%d, as far as your cash went ($%d more to max everything)"):format(n, spent, l) or ("All trucks maxed: %d levels for $%d"):format(n, spent)
end
-- web vsvcall: every parked vehicle that needs it, while the cash lasts
function Fleet.ServiceAll(s)
	local n, t = 0, 0
	for _, v in ipairs(s.fleet or {}) do
		if not v.arr and Fleet.ByKey[v.type] then
			local fee = Fleet.Fee(s, v)
			if fee > 0 and s.cash >= fee then
				s.cash -= fee
				Fleet.FX(s).svc += fee
				v.cond = 100
				n += 1
				t += fee
			end
		end
	end
	if n == 0 then
		return false, "Nothing to service (or not enough cash)"
	end
	return true, ("Serviced %d vehicle%s for $%d"):format(n, n > 1 and "s" or "", t)
end
-- Item-shop trucks in the contract pool (web ishTr: Bazaar s.ish.pl, never more than the pool) and their speed (web ishSpd)
function Fleet.ShopTrucks(s)
	local ok, B = pcall(require, Shared:WaitForChild("Bazaar"))
	return ok and B.Tr(s) or 0
end
function Fleet.ShopSpd(s)
	local ok, B = pcall(require, Shared:WaitForChild("Bazaar"))
	local v = ok and B.Spd(s) or 1
	return math.clamp(v, 0.7, 1.4)
end
-- Parked and free for Auto-line (web lxIdle / dvIdle): no trip, route, contract job, center order, shop duty, line or recall.
function Fleet.Idle(v)
	return v ~= nil and v.city ~= nil and Data.Cities[v.city] ~= nil and Fleet.ByKey[v.type] ~= nil and not v.arr and not v.route and not v.job and not v.lco and not v.cargo and not v.al and not v.ish and v.hm == nil
end
-- web vSellOk: parked, empty and idle (not on the road, no route, job, line, auction or shop duty)
function Fleet.SellOk(v)
	return v ~= nil and not v.ish and not v.arr and not v.job and not v.lco and not v.route and not v.al and not v.cargo and v.hm == nil and v.city ~= nil
end
-- web vSellP: 60% of the price paid, scaled by condition, plus half of the upgrades. Upgrades count only up to the cash actually
-- paid for them on this vehicle (v.upPaid), so levels carried over by fupMig pay nothing back and resale never tops what was paid.
function Fleet.SellP(v)
	local V = Fleet.ByKey[v.type]
	local paid = math.max(0, tonumber(v.paid) or (V and V.cost) or 0)
	local up = math.min(Fleet.UpSpent(v), math.max(0, tonumber(v.upPaid) or 0))
	return rnd(paid * 0.6 * Fleet.Cond(v) / 100 + up * 0.5)
end
-- Sell in one step: the vehicle leaves the fleet and the cash lands together; a second request finds no vehicle.
function Fleet.Sell(s, id)
	local v, i = findV(s, id)
	if not (v and Fleet.ByKey[v.type]) then
		return false, "Vehicle not found"
	end
	if not Fleet.SellOk(v) then
		return false, "That vehicle is busy and can't be sold right now"
	end
	local p = Fleet.SellP(v)
	table.remove(s.fleet, i)
	s.cash += p
	return true, ("Sold %s for $%d"):format(vname(v), p)
end

-- Units of g one vehicle loads (cap is tonnes), with its own chassis upgrade (web capV).
function Fleet.CapU(v, g, s)
	local V = Fleet.ByKey[v.type]
	return V.cap * (s and Research.VehCap(s, V.cls) or 1) * Fleet.M(v, "cap") / Fleet.Tpu(g)
end
-- Fuel for a leg: full-load cost per km × (40% fixed + 60% by load).
-- web vFuel: x the fuel price index (fuelM)
-- web vFuel: × hqShip(c, d) (0.75 between two countries whose HQs are linked) when the save and both cities are given
function Fleet.Fuel(v, km, tons, s, from, to)
	local V = Fleet.ByKey[v.type]
	local sh = (s and from and to) and require(Shared:WaitForChild("HQ")).Ship(s, from, to) or 1
	return km * V.km * (Fleet.FUELFIX + (1 - Fleet.FUELFIX) * math.clamp(tons / V.cap, 0, 1)) * sh * Fleet.FuelM()
end
-- Travel time in seconds: speed is km per game day (one real hour).
function Fleet.LegSec(v, from, to, s)
	local V = Fleet.ByKey[v.type]
	local k = 1
	for _, x in ipairs(s and s.shops or {}) do
		if x.city == from and ((V.cls == "truck" and x.k == "trucking") or (V.cls == "ship" and x.k == "port")) then
			k = V.cls == "truck" and 0.75 or 0.8
		end
	end
	return Fleet.Km(Data.Cities[from], Data.Cities[to]) / (V.spd * Research.VehSpd(s or {}, V.cls) * Fleet.M(v, "spd")) * 3600 * k
end
-- web embWhy (4406): the destination country has an embargo on goods from the origin country ("" when none)
function Fleet.EmbWhy(s, from, to)
	local c, d = Data.Cities[from], Data.Cities[to]
	if c and d and require(Shared:WaitForChild("Diplomacy")).EmbOn(s, d.country, c.country) then
		return ("%s has an embargo on goods from %s"):format(d.country, c.country)
	end
	return ""
end
-- Send a vehicle; g loads up to capacity from the depot (and at most qmax units when given: Auto-line loads). Returns ok, message.
-- emb: a manual dispatch with goods (web dvGo 13546) is refused by an embargo of the destination on the origin.
function Fleet.Depart(s, v, to, g, qmax, emb)
	local from = v.city
	if not from or v.arr then
		return false, "That vehicle is busy"
	end
	Fleet.Mgr(s, v) -- web depart -> fxMgr: the Depot / Trucking head services it before it leaves
	local ew = emb and g and Fleet.EmbWhy(s, from, to) or ""
	if ew ~= "" then
		return false, ew
	end
	if not Fleet.CanGo(v, from, to) then
		return false, "Trucks can't cross oceans"
	end
	local inv = Fleet.Inv(s, from)
	local q = g and math.min(Fleet.CapU(v, g, s), inv[g] or 0) or 0
	if g and tonumber(qmax) then
		q = math.max(0, math.min(q, math.floor(qmax)))
	end
	local km = Fleet.Km(Data.Cities[from], Data.Cities[to])
	local fuel = Fleet.Fuel(v, km, q * (g and Fleet.Tpu(g) or 0), s, from, to)
	if s.cash < fuel then
		return false, ("Fuel costs $%d"):format(math.ceil(fuel))
	end
	s.cash -= fuel
	if q > 0 then
		inv[g] -= q
		if inv[g] < 1e-6 then
			inv[g] = nil
		end
		v.cargo = { g = g, q = q }
	end
	v.from, v.dest, v.city = from, to, nil
	v.dep = Fleet.NOW or os.time() -- Fleet.NOW: the offline catch-up clock (Shared/Deliv.lua Catch)
	v.arr = v.dep + Fleet.LegSec(v, from, to, s)
	local bd = Fleet.Wear(v, km) -- web depart -> fxWear
	return true, ("%s left %s for %s (%.1f h, fuel $%d)%s"):format(Fleet.ByKey[v.type].name, Data.Cities[from].name, Data.Cities[to].name, (v.arr - v.dep) / 3600, math.floor(fuel), bd and (". " .. bd) or "")
end
-- Routes: shuttle good g from -> to and back (optional return good).
local function unh(s, ci)
	return require(Shared:WaitForChild("Civil")).Unh(s, ci)
end
-- web routeStep / Depot row: a route pauses while either end is uninhabitable
function Fleet.RouteWhy(s, v)
	local r = v and v.route
	if not r then
		return nil
	end
	for _, ci in ipairs({ r.from, r.to }) do
		if unh(s, ci) then
			return ("Paused: %s is uninhabitable"):format(Data.Cities[ci].name)
		end
	end
	return nil
end
local function routeStep(s, v, log)
	local r = v.route
	if not r or v.arr or Fleet.RouteWhy(s, v) then
		return
	end
	if v.city == r.from then
		local have = Fleet.Inv(s, r.from)[r.g] or 0
		local min = math.min(Fleet.CapU(v, r.g, s) * 0.5, ({ truck = 20, ship = 200, plane = 12.5 })[Fleet.ByKey[v.type].cls])
		if have >= min and not Fleet.Depart(s, v, r.to, r.g) then
			v.route = nil
			table.insert(log, ("Route stopped: not enough cash for fuel (#%d)"):format(v.id))
		end
	elseif v.city == r.to then
		if not Fleet.Depart(s, v, r.from, r.back) then
			v.route = nil
			table.insert(log, ("Route stopped: not enough cash for fuel (#%d)"):format(v.id))
		end
	end
end
function Fleet.Run(s)
	local log, now = {}, Fleet.NOW or os.time()
	Fleet.Day(s, now, log)
	for _, v in ipairs(s.fleet or {}) do
		-- web runFleet: a parked vehicle still holding cargo unloads once its city is habitable again
		if not v.arr and v.cargo and v.city and not unh(s, v.city) then
			local left = Fleet.OnDeliver and Fleet.OnDeliver(s, v.city, v.cargo.g, v.cargo.q) or v.cargo.q
			if left > 0 then
				Fleet.EnsureWh(s, v.city)
				local inv = Fleet.Inv(s, v.city)
				inv[v.cargo.g] = (inv[v.cargo.g] or 0) + left
			end
			table.insert(log, ("%s #%d unloaded %d %s in %s"):format(Fleet.ByKey[v.type].name, v.id, math.floor(v.cargo.q), string.lower(Data.Goods[v.cargo.g] and Data.Goods[v.cargo.g].name or v.cargo.g), Data.Cities[v.city].name))
			v.cargo = nil
		end
		if v.arr and now >= v.arr and v.cargo and unh(s, v.dest) then
			-- web runFleet: arriving at an uninhabitable city, the vehicle parks and keeps its cargo
			table.insert(log, ("%s #%d holds %d %s: %s is uninhabitable"):format(Fleet.ByKey[v.type].name, v.id, math.floor(v.cargo.q), string.lower(Data.Goods[v.cargo.g] and Data.Goods[v.cargo.g].name or v.cargo.g), Data.Cities[v.dest].name))
			v.city, v.dest, v.dep, v.arr, v.from = v.dest, nil, nil, nil, nil
		end
		if v.arr and now >= v.arr then
			local d = v.dest
			if v.cargo and v.cargo.lco and Fleet.OnLco then
				Fleet.Ton(s, v.cargo.g, v.cargo.q, log)
				Fleet.OnLco(s, v, d, log) -- web lcoDrop: a center-to-center order load (Shared/LcOps.lua)
			elseif v.cargo and v.cargo.lxj then
				if not v.cargo.rc then
					Fleet.Ton(s, v.cargo.g, v.cargo.q, log)
				end
				require(script.Parent:WaitForChild("Freight")).OnLx(s, v, d, log) -- web lxDeliver: a freight-exchange job load
			elseif v.cargo then
				Fleet.Ton(s, v.cargo.g, v.cargo.q, log)
				local left = Fleet.OnDeliver and Fleet.OnDeliver(s, d, v.cargo.g, v.cargo.q) or v.cargo.q
				if left > 0 then
					Fleet.EnsureWh(s, d)
					local inv = Fleet.Inv(s, d)
					inv[v.cargo.g] = (inv[v.cargo.g] or 0) + left
				end
				table.insert(log, ("%s #%d delivered %d %s to %s"):format(Fleet.ByKey[v.type].name, v.id, math.floor(v.cargo.q), string.lower(Data.Goods[v.cargo.g] and Data.Goods[v.cargo.g].name or v.cargo.g), Data.Cities[d].name))
			end
			v.city, v.dest, v.cargo, v.dep, v.arr, v.from = d, nil, nil, nil, nil, nil
		end
		if not v.arr then
			routeStep(s, v, log)
		end
	end
	return log
end
-- web indAssets: vPrice × 0.6 × (0.6 + 0.4 × condition)
function Fleet.Value(s)
	local a = 0
	for _, v in ipairs(s.fleet or {}) do
		if Fleet.ByKey[v.type] then
			a += Fleet.Price(v) * 0.6 * (0.6 + 0.4 * Fleet.Cond(v) / 100)
		end
	end
	return a
end

return Fleet

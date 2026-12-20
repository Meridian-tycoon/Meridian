-- Freight exchange (web index.html 11640-12104, Logistics desk "Freight": lxc, LX, lxAssets, lxGoodsOf, lxCanSell, lxSellEst, lxStockAvail,
-- lxBlock (= AutoLine.Block), lxIdle, lxVehOK, lxIncoming, lxSpace, lxLegs, lxPlan, lxAuto, lxExec, lxVeh, lxDone, lxFinish, lxDeliver,
-- lxCancel, lxRecall (= Deliv.Back), lxShArrive, lxTick, lxRecord, lxRunOrd, lxDay, lxLoad; pages lxOverview / lxSendTab / lxOrdersTab /
-- lxFleetTab / lxHistTab). Ship warehouse goods or business stock to another city: by your own idle vehicles (a job: they shuttle
-- until everything is moved, fuel paid per leg) or by a hired rival carrier (one shipment; the fee goes to that rival's company,
-- web lxExec: nw += fee x rvk, refunded and taken back if the carrier loses the load). Kinds: wh (into a warehouse), mkt (sold on
-- arrival where you have an HQ), new (opens a warehouse there, 400 t max). Standing orders run once a game day (web lxDay from simDay:
-- 6 shipments a day, 3 per order, rotating).
-- Roblox notes: a game day is one real hour (os.time() / 3600, like Fleet.Day); business stock lives per shop unit (x.stock), so a stock
-- shipment takes from the city's shops of that kind (fullest first) and lands on the destination's shops of that kind (emptiest first).
-- Own-fleet legs use Fleet.Depart; Fleet.Run hands a job load to Freight.OnLx on arrival (Fleet.OnLx hook).
-- Save: s.lx = {jobs, sh, ord, hist, rt, nid, rot, dk}; vehicles on a job carry v.job = job id, loads carry v.cargo.lxj.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local FX = { KEY = "lx", APP = { "freight", "Freight exchange", "0369a1", "📦" } }
-- web lxc()
FX.C = { maxOrd = 24, perDay = 6, perOrd = 3, hist = 60, rt = 40, stkW = 0.05, newMax = 400 }
FX.REG = { am = "Americas", eu = "Europe", af = "Africa", as = "Asia", oc = "Oceania" }
FX.GRP = { ["*mine"] = { "All mined resources", "Mine" }, ["*farm"] = { "All farm products", "Farm" }, ["*fact"] = { "All factory products", "Factory" } }
FX.DAY = 3600

local function city(ci)
	return Data.Cities[tonumber(ci) or 0]
end
local function cname(ci)
	return city(ci) and city(ci).name or "?"
end
local function gname(g)
	if Data.Goods[g] then
		return Data.Goods[g].name
	end
	local b = req("Retail").ByKey[g]
	return b and (b.name .. " stock") or tostring(g)
end
local function lower(g)
	return string.lower(gname(g))
end
local function gq(q)
	q = tonumber(q) or 0
	return q >= 100 and tostring(math.floor(q + 0.5)) or (("%.2f"):format(q):gsub("%.?0+$", ""))
end
local function money(v)
	return req("NpcMkt").money(v)
end
FX.gq, FX.money = gq, money
local function now0()
	return req("Fleet").NOW or os.time()
end
local function log1(s, out, m)
	if out then
		table.insert(out, m)
	end
end

-- web LX(): every field defaulted (old saves load)
function FX.X(s)
	local x = type(s.lx) == "table" and s.lx or {}
	s.lx = x
	for _, k in ipairs({ "jobs", "sh", "ord", "hist" }) do
		if type(x[k]) ~= "table" then
			x[k] = {}
		end
	end
	if type(x.rt) ~= "table" then
		x.rt = {}
	end
	if not (tonumber(x.nid) and x.nid > 0) then
		x.nid = 1
	end
	return x
end
-- web reg(c)
function FX.Reg(c)
	return c.lon < -30 and "am" or (c.lat < -10 and c.lon > 100) and "oc" or (c.lon < 60 and c.lat < 36 and c.lon > -20) and "af" or c.lon < 50 and "eu" or "as"
end
-- web lxGoodsOf: a good, or every output of a category (*mine, *farm incl. Ranch, *fact)
function FX.GoodsOf(sel)
	if type(sel) ~= "string" then
		return {}
	end
	if sel:sub(1, 1) ~= "*" then
		return Data.Goods[sel] and { sel } or {}
	end
	local cat = FX.GRP[sel]
	if not cat then
		return {}
	end
	local set, out = {}, {}
	for _, o in ipairs(Data.Ops) do
		if o.cat == cat[2] or (sel == "*farm" and o.cat == "Ranch") then
			for g in pairs(o.outputs or {}) do
				if g ~= "power" and Data.Goods[g] and not set[g] then
					set[g] = true
					table.insert(out, g)
				end
			end
		end
	end
	table.sort(out)
	return out
end
-- web lxCanSell: an HQ in the destination (government goods: size 4+ and the licence too)
function FX.CanSell(s, ci, g)
	local G = Data.Goods[g]
	if not G or not city(ci) then
		return false
	end
	if G.gov then
		return req("Sites").GovWhy(s, g, ci) == nil
	end
	return req("HQ").Has(s, city(ci))
end
-- web lxStockAvail: business stock units in a city's shops of kind bk
function FX.StockAvail(s, ci, bk)
	if not req("Retail").SUP[bk] then
		return 0
	end
	local t = 0
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and x.k == bk then
			t += math.max(0, tonumber(x.stock) or 0)
		end
	end
	return math.max(0, math.floor(t))
end
local function owns(s, ci, bk)
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and x.k == bk then
			return true
		end
	end
	return false
end
local function stockTake(s, ci, bk, q)
	local xs = {}
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and x.k == bk then
			table.insert(xs, x)
		end
	end
	table.sort(xs, function(a, b)
		return (a.stock or 0) > (b.stock or 0)
	end)
	for _, x in ipairs(xs) do
		if q <= 0 then
			break
		end
		local n = math.min(q, math.max(0, x.stock or 0))
		x.stock = (x.stock or 0) - n
		q -= n
	end
end
local function stockAdd(s, ci, bk, q)
	local xs = {}
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and x.k == bk then
			table.insert(xs, x)
		end
	end
	if #xs == 0 then
		return false
	end
	local per = q / #xs -- spread across the units (web: one stock pool per business type and city)
	for _, x in ipairs(xs) do
		x.stock = (x.stock or 0) + per
	end
	return true
end
-- web lxIdle / lxVehOK
function FX.Idle(s, ci)
	local out = {}
	for _, v in ipairs(s.fleet or {}) do
		if v.city == ci and req("Fleet").Idle(v) then
			table.insert(out, v)
		end
	end
	return out
end
function FX.VehOK(v, c, d)
	return req("Fleet").CanGo(v, c, d)
end
-- web lxIncoming(d, g, wt): units (wt: tonnes) already heading for a warehouse
function FX.Incoming(s, d, g, wt)
	local X, F = FX.X(s), req("Fleet")
	local W = function(x)
		return wt and F.Tpu(x) or 1
	end
	local t = 0
	for _, j in ipairs(X.jobs) do
		if j.to == d and j.kind == "wh" and (not g or j.g == g) then
			t += j.left * W(j.g)
		end
	end
	for _, v in ipairs(s.fleet or {}) do
		local c = v.cargo
		if c and v.arr and v.dest == d and not c.rc and not c.lco and (not g or c.g == g) and Data.Goods[c.g] then
			local j = c.lxj and FX.Job(s, c.lxj)
			if not j or j.kind == "wh" then
				t += c.q * W(c.g)
			end
		end
	end
	for _, x in ipairs(X.sh) do
		if x.k == "g" and x.to == d and x.kind == "wh" and (not g or x.g == g) then
			t += x.q * W(x.g)
		end
	end
	for _, h in ipairs(s.hired or {}) do
		if h.to == d and not h.lost and (not g or h.g == g) then
			t += h.q * W(h.g)
		end
	end
	return t
end
-- web lxSpace: free tonnes incl. inbound
function FX.Space(s, d)
	local F = req("Fleet")
	return F.HasWh(s, d) and math.max(0, F.Cap(s, d) - F.Stored(s, d) - FX.Incoming(s, d, nil, true)) or 0
end
function FX.Job(s, id)
	for _, j in ipairs(FX.X(s).jobs) do
		if j.id == id then
			return j
		end
	end
	return nil
end
-- web lxLegs: vehicles shuttle loads; returns trips, last arrival, first arrival, fuel (all legs), f1 (first loaded legs), capacity
function FX.Legs(s, vs, c, d, q, g)
	local F = req("Fleet")
	local km = F.Km(city(c), city(d))
	local w = g and F.Tpu(g) or 1
	local st = {}
	for _, v in ipairs(vs) do
		table.insert(st, { v = v, t = 0, n = 0, cap = F.CapU(v, g, s), leg = F.LegSec(v, c, d, s), ret = F.Fuel(v, km, 0, s, c, d) })
	end
	local rem, trips, last, fuel, f1, first, guard = q, 0, 0, 0, 0, math.huge, 0
	while rem > 1e-9 and guard < 400 and #st > 0 do
		guard += 1
		local b = st[1]
		for _, x in ipairs(st) do
			if x.t < b.t then
				b = x
			end
		end
		local ld = math.min(b.cap, rem)
		local of = F.Fuel(b.v, km, ld * w, s, c, d)
		rem -= ld
		trips += 1
		fuel += of + (b.n > 0 and b.ret or 0)
		if b.n == 0 then
			f1 += of
		end
		local arr = b.t + b.leg
		last = math.max(last, arr)
		first = math.min(first, arr)
		b.t = arr + b.leg
		b.n += 1
	end
	local cap = 0
	for _, x in ipairs(st) do
		cap += x.cap
	end
	return { trips = trips, last = last, first = first == math.huge and 0 or first, fuel = fuel, f1 = f1, cap = cap }
end

-- web lxPlan(item, c, d, q, kind, spec): item {t = "g", g} | {t = "s", bk}; kind wh | mkt | new; spec "own:all" | "own:<id>" | "hire:<i>"
function FX.Plan(s, item, c, d, q, kind, spec)
	local F, L, R = req("Fleet"), req("Logistics"), req("Retail")
	local P = { ok = false, why = "", mode = "", km = (city(c) and city(d)) and F.Km(city(c), city(d)) or 0, q = q, cap = 0, trips = 1, first = 0, last = 0, total = 0, f1 = 0, extra = 0, vs = {}, i = -1, rel = 1, lab = "" }
	if not city(c) or not city(d) or c == d then
		P.why = "Pick two different cities"
		return P
	end
	local b = req("AutoLine").Block(s, c, d)
	if b ~= "" then
		P.why = b
		return P
	end
	if type(spec) ~= "string" then
		P.why = "No carrier available"
		return P
	end
	local m, x = spec:match("^(%a+):(.+)$")
	if m == "own" then
		if item.t ~= "g" then
			P.why = "Business stock goes by hired carrier"
			return P
		end
		local vs = {}
		for _, v in ipairs(FX.Idle(s, c)) do
			if FX.VehOK(v, c, d) and (x == "all" or v.id == tonumber(x)) then
				table.insert(vs, v)
			end
		end
		if #vs == 0 then
			P.why = #FX.Idle(s, c) > 0 and "Trucks can't cross oceans" or ("No idle vehicle in " .. cname(c))
			return P
		end
		local lg = FX.Legs(s, vs, c, d, q, item.g)
		P.mode, P.vs, P.cap, P.trips, P.first, P.last, P.total, P.f1 = "own", vs, lg.cap, lg.trips, lg.first, lg.last, lg.fuel, lg.f1
		P.lab = #vs > 1 and (#vs .. " vehicles") or (F.ByKey[vs[1].type].name .. " #" .. vs[1].id)
	elseif m == "hire" then
		local i = tonumber(x)
		if not (i and R.RIVALS[i] and R.Rivals(s)[i]) then
			P.why = "Pick a carrier"
			return P
		end
		local Q = L.Quote(s, i, c, d, item.t == "s" and q * FX.C.stkW or q, item.t == "s" and nil or item.g)
		P.mode, P.i, P.cap, P.trips, P.first, P.last, P.total, P.f1, P.rel, P.lab, P.sea = "hire", i, q, 1, Q.sec, Q.sec, Q.price, Q.price, Q.rel, R.RIVALS[i].n, Q.sea
	else
		P.why = "Pick a carrier"
		return P
	end
	if item.t == "g" then
		if kind == "mkt" then
			if not FX.CanSell(s, d, item.g) then
				P.why = not req("HQ").Has(s, city(d)) and ("Selling in bulk needs an HQ in " .. city(d).country) or (cname(d) .. " has no government buyer (needs the licence and a size 4+ city)")
			end
		elseif kind == "new" then
			if F.HasWh(s, d) then
				P.why = "That city already has a warehouse"
			else
				P.extra = F.WhCost(d)
				if q * F.Tpu(item.g) > FX.C.newMax then
					P.why = ("A new warehouse holds 400 t (expand it later); this is %s t"):format(gq(q * F.Tpu(item.g)))
				end
			end
		elseif not F.HasWh(s, d) then
			P.why = "No warehouse there"
		else
			local sp, w = FX.Space(s, d), F.Tpu(item.g)
			if q * w > sp + 1e-6 then
				P.why = ("Warehouse in %s has room for %s t (%s units); this is %s t"):format(cname(d), gq(sp), gq(math.floor(sp / w)), gq(q * w))
			end
		end
	elseif not owns(s, d, item.bk) then
		P.why = "You don't run that business in " .. cname(d)
	end
	if P.why == "" and (s.cash or 0) < P.f1 + P.extra then
		P.why = "Needs " .. money(P.f1 + P.extra) .. " cash now"
	end
	P.ok = P.why == ""
	return P
end
-- web lxAuto: cheapest workable carrier for a standing order; mode auto | own | hire
function FX.Auto(s, item, c, d, q, mode, kind)
	local best, why = nil, ""
	if mode ~= "hire" and item.t == "g" then
		for _, v in ipairs(FX.Idle(s, c)) do
			if FX.VehOK(v, c, d) then
				local P = FX.Plan(s, item, c, d, q, kind, "own:" .. v.id)
				if not P.ok then
					why = P.why
				elseif not best or P.total < best.total then
					best = P
				end
			end
		end
	end
	if not best and mode ~= "own" then
		for i = 1, #req("Retail").Rivals(s) do
			local P = FX.Plan(s, item, c, d, q, kind, "hire:" .. i)
			if not P.ok then
				why = P.why
			elseif not best or P.total < best.total then
				best = P
			end
		end
	end
	if best then
		return best
	end
	return nil, why ~= "" and why or "No carrier available"
end
local function lxPx(s, ci, g)
	return Data.Goods[g] and req("NpcMkt").Px(s, ci, g) or 0
end
-- web lxExec: creates the job (own) or the shipment (hire) from an ok plan. Returns it or nil.
function FX.Exec(s, item, c, d, q, kind, P, ord)
	local X, F, R = FX.X(s), req("Fleet"), req("Retail")
	local now = now0()
	if not P or not P.ok or not (q > 0) then
		return nil
	end
	if #X.jobs + #X.sh >= F.SlotCap(s) then
		return nil
	end
	local fromStock = item.t == "s"
	local inv = F.Inv(s, c)
	if fromStock then
		if FX.StockAvail(s, c, item.bk) < q then
			return nil
		end
	elseif (inv[item.g] or 0) < q - 1e-9 then
		return nil
	end
	q = fromStock and q or math.min(q, inv[item.g])
	if kind == "new" then
		if (s.cash or 0) < F.WhCost(d) or F.HasWh(s, d) then
			return nil
		end
		s.cash -= F.WhCost(d)
		F.EnsureWh(s, d, true)
	end
	if fromStock then
		stockTake(s, c, item.bk, q)
	else
		inv[item.g] -= q
		if inv[item.g] < 1e-6 then
			inv[item.g] = nil
		end
	end
	local k2 = kind == "mkt" and "mkt" or "wh"
	local g = fromStock and item.bk or item.g
	if P.mode == "own" then
		local j = { id = X.nid, g = g, q = q, left = q, got = 0, ret = 0, from = c, to = d, kind = k2, vs = {}, cost = 0, val = 0, p0 = lxPx(s, c, g), t0 = now, ord = ord or 0, why = "" }
		X.nid += 1
		table.insert(X.jobs, j)
		for _, v in ipairs(P.vs) do
			table.insert(j.vs, v.id)
			v.job = j.id
		end
		for _, v in ipairs(P.vs) do
			FX.Veh(s, v, now)
		end
		return j
	end
	s.cash -= P.total
	R.RivalFee(s, P.i, P.total) -- web lxExec 11708: the hire fee goes to that rival's company (center fee)
	local sh = { id = X.nid, k = fromStock and "s" or "g", g = g, q = q, from = c, to = d, kind = k2, ri = P.i, price = P.total, dep = now, arr = now + P.last, lost = math.random() > P.rel, ord = ord or 0, p0 = fromStock and 0 or lxPx(s, c, g) }
	X.nid += 1
	table.insert(X.sh, sh)
	return sh
end

-- ----- own-fleet jobs -----
-- web lxVeh: a job vehicle at the source loads and leaves; anywhere else it drives back empty; done when nothing is left
function FX.Veh(s, v, t, out)
	local j = FX.Job(s, v.job)
	if not j then
		v.job = nil
		return
	end
	if v.arr or v.cargo or v.route or v.city == nil or not city(v.city) then
		return
	end
	local F = req("Fleet")
	j.why = ""
	if j.left > 1e-6 then
		if v.city == j.from then
			local why = req("AutoLine").Block(s, j.from, j.to)
			if why == "" then
				why = F.EmbWhy(s, j.from, j.to)
			end
			if why == "" and not FX.VehOK(v, j.from, j.to) then
				why = "Trucks can't cross oceans"
			end
			if why ~= "" then
				j.why = why
				return
			end
			local q = math.min(F.CapU(v, j.g, s), j.left)
			local inv = F.Inv(s, j.from)
			local had = inv[j.g]
			inv[j.g] = (had or 0) + q -- the job holds the goods (web escrow); Depart loads them from here
			local c0 = s.cash
			local ok = F.Depart(s, v, j.to, j.g, q)
			inv[j.g] = had
			if ok and v.cargo then
				v.cargo.lxj = j.id
				local loaded = v.cargo.q
				j.left = j.left - loaded < 1e-6 and 0 or j.left - loaded
				j.cost += math.max(0, c0 - s.cash)
			else
				j.why = "Not enough cash for fuel"
			end
		else
			local why = req("AutoLine").Block(s, v.city, j.from)
			if why ~= "" then
				j.why = why
				return
			end
			local c0 = s.cash
			if F.Depart(s, v, j.from) then
				j.cost += math.max(0, c0 - s.cash)
			else
				j.why = "Not enough cash for fuel"
			end
		end
	else
		v.job = nil
	end
	FX.Done(s, j, out)
end
function FX.Done(s, j, out)
	if j.left > 1e-6 then
		return
	end
	for _, x in ipairs(s.fleet or {}) do
		if x.cargo and x.cargo.lxj == j.id then
			return
		end
	end
	FX.Finish(s, j, true, "", out)
end
-- web lxFinish: what is left goes back to the source warehouse; the run is recorded
function FX.Finish(s, j, ok, why, out)
	local X = FX.X(s)
	local idx = table.find(X.jobs, j)
	if not idx then
		return
	end
	table.remove(X.jobs, idx)
	for _, v in ipairs(s.fleet or {}) do
		if v.job == j.id then
			v.job = nil
		end
	end
	if j.left > 1e-6 and city(j.from) then
		local F = req("Fleet")
		F.EnsureWh(s, j.from)
		local inv = F.Inv(s, j.from)
		inv[j.g] = (inv[j.g] or 0) + j.left
		j.ret = (j.ret or 0) + j.left
		j.left = 0
	end
	if j.got > 0 or j.cost > 0 then
		FX.Record(s, { g = j.g, q = j.got, from = j.from, to = j.to, k = j.kind, mode = "own", cost = j.cost, val = j.val, base = j.got * (j.p0 or 0), ok = ok, ord = j.ord, why = why ~= "" and why or ((j.ret or 0) > 0 and (gq(j.ret) .. " returned") or "") })
	end
	if ok and j.got > 0 then
		log1(s, out, ("Shipment done: %s %s to %s"):format(gq(j.got), lower(j.g), cname(j.to)))
	end
end
-- sells q of g in ci through the normal city sale (web sellGood): depth, site law, events, shelves
local function sellAt(s, ci, g, q)
	local F = req("Fleet")
	local inv = F.Inv(s, ci)
	local had = inv[g]
	inv[g] = q
	local v = req("Sites").SellGood(s, g, q, ci) or 0
	local left = inv[g] or 0
	inv[g] = had
	if left > 1e-6 then
		inv[g] = (inv[g] or 0) + left
	end
	return v
end
-- web lxDeliver: Fleet.Run calls this (Fleet.OnLx) when a job load arrives at d
function FX.OnLx(s, v, d, out)
	local c = v.cargo
	local F = req("Fleet")
	local j = c and FX.Job(s, c.lxj)
	local g, q = c.g, c.q
	if c.rc or not j then -- recalled (or job gone): back into the warehouse where it stopped
		F.EnsureWh(s, d)
		local inv = F.Inv(s, d)
		inv[g] = (inv[g] or 0) + q
		if j then
			j.ret = (j.ret or 0) + q
		end
		log1(s, out, ("%s #%d brought %s %s back to %s"):format(F.ByKey[v.type].name, v.id, gq(q), lower(g), cname(d)))
		return
	end
	j.got += q
	local note = ""
	if j.kind == "mkt" and FX.CanSell(s, d, g) and not req("Civil").Unh(s, d) then
		local val = sellAt(s, d, g, q)
		s.earned = (s.earned or 0) + val
		j.val += val
		note = " and sold it for " .. money(val)
	else
		F.EnsureWh(s, d)
		local inv = F.Inv(s, d)
		inv[g] = (inv[g] or 0) + q
		j.val += q * lxPx(s, d, g)
		if j.kind == "mkt" then
			note = " (no buyer, held in the warehouse)"
		end
	end
	log1(s, out, ("%s #%d delivered %s %s to %s%s"):format(F.ByKey[v.type].name, v.id, gq(q), lower(g), cname(d), note))
end
-- web lxCancel: loads on the road turn back (lxRecall = Deliv.Back), the rest returns to the source
function FX.Cancel(s, id, out)
	local j = FX.Job(s, tonumber(id))
	if not j then
		return false, "That job is gone"
	end
	local n = 0
	local D = req("Deliv")
	for _, v in ipairs(s.fleet or {}) do
		if v.arr and v.cargo and v.cargo.lxj == j.id and D.Back(v, os.time()) then
			n += 1
		end
	end
	FX.Finish(s, j, false, "Cancelled" .. (n > 0 and (": %d load(s) on the road recalled to %s"):format(n, cname(j.from)) or ""), out)
	return true, "Job cancelled"
end

-- ----- hired shipments -----
-- web lxShArrive: lost = fee refunded (and taken back from the rival), goods back at the source; else delivered (sold for mkt)
function FX.ShArrive(s, sh, out)
	if sh.proc then
		return
	end
	sh.proc = true
	local F, R = req("Fleet"), req("Retail")
	local rn = R.RIVALS[sh.ri] and R.RIVALS[sh.ri].n or "Carrier"
	local ok, val, note = true, 0, ""
	local nm = gname(sh.g)
	local function back()
		if sh.k == "g" then
			F.EnsureWh(s, sh.from)
			local inv = F.Inv(s, sh.from)
			inv[sh.g] = (inv[sh.g] or 0) + sh.q
		elseif not stockAdd(s, sh.from, sh.g, sh.q) then
			-- no branch left at the source either: the stock is sold back at unit cost (never lost)
			local b = R.ByKey[sh.g]
			if b and R.SUP[sh.g] and city(sh.from) then
				s.cash += sh.q * R.UnitCost({ k = sh.g }, city(sh.from))
			end
		end
	end
	if sh.lost then
		s.cash += sh.price
		local r = R.Rivals(s)[sh.ri]
		if r then
			r.nw = math.max(R.RivalSeed(sh.ri) * 0.35, (tonumber(r.nw) or R.RivalSeed(sh.ri)) - sh.price * R.Rvk(sh.ri))
		end
		back()
		ok = false
		note = "carrier failed: fee refunded, goods back at the source"
		log1(s, out, ("%s lost your %s: refunded %s, goods returned"):format(rn, string.lower(nm), money(sh.price)))
	elseif sh.k == "g" then
		if sh.kind == "mkt" and FX.CanSell(s, sh.to, sh.g) and not req("Civil").Unh(s, sh.to) then
			val = sellAt(s, sh.to, sh.g, sh.q)
			s.earned = (s.earned or 0) + val
			note = "sold on arrival"
		else
			F.EnsureWh(s, sh.to)
			local inv = F.Inv(s, sh.to)
			inv[sh.g] = (inv[sh.g] or 0) + sh.q
			val = sh.q * lxPx(s, sh.to, sh.g)
			if sh.kind == "mkt" then
				note = "no buyer, held in the warehouse"
			end
		end
		log1(s, out, ("%s delivered %s %s to %s%s"):format(rn, gq(sh.q), string.lower(nm), cname(sh.to), note == "sold on arrival" and (", sold for " .. money(val)) or ""))
	else
		local b = R.ByKey[sh.g]
		if b and stockAdd(s, sh.to, sh.g, sh.q) then
			val = sh.q * R.UnitCost({ k = sh.g }, city(sh.to))
		else
			back()
			ok = false
			note = "branch gone, stock returned"
		end
		log1(s, out, ("%s delivered %s %s to %s"):format(rn, gq(sh.q), R.SUP[sh.g] and R.SUP[sh.g].u or "units", cname(sh.to)))
	end
	sh.done = 1
	FX.Record(s, { g = sh.g, k = sh.k == "s" and "stk" or sh.kind, q = sh.lost and 0 or sh.q, from = sh.from, to = sh.to, mode = "hire", cost = sh.lost and 0 or sh.price, val = val, base = sh.lost and 0 or sh.q * (sh.p0 or 0), ok = ok, ord = sh.ord, why = note, stk = sh.k == "s" })
end
-- web lxTick: shipments due, then job vehicles
function FX.Tick0(s, now, out)
	local X = FX.X(s)
	if #X.sh > 0 then
		local due, keep = {}, {}
		for _, sh in ipairs(X.sh) do
			table.insert(now >= (tonumber(sh.arr) or 0) and due or keep, sh)
		end
		if #due > 0 then
			table.sort(due, function(a, b)
				return a.arr < b.arr
			end)
			X.sh = keep
			for _, sh in ipairs(due) do
				-- processed once only: ShArrive marks sh.proc before any payout, and a shipment that errors is dropped
				-- (no retry / refund), so a partial payout can never be paid twice
				if not sh.proc then
					local ok, err = pcall(FX.ShArrive, s, sh, out)
					if not ok then
						(warn or print)("[Freight] shipment " .. tostring(sh.id) .. " dropped after error: " .. tostring(err))
					end
				end
			end
		end
	end
	if #X.jobs > 0 then
		local alive = {}
		for _, v in ipairs(s.fleet or {}) do
			if v.job then
				alive[v.job] = true
				if not v.arr then
					FX.Veh(s, v, now, out)
				end
			end
		end
		for _, j in ipairs(table.clone(X.jobs)) do
			if table.find(X.jobs, j) then
				local carrying = false
				for _, v in ipairs(s.fleet or {}) do
					if v.cargo and v.cargo.lxj == j.id then
						carrying = true
					end
				end
				if j.left > 1e-6 and not alive[j.id] and not carrying then
					FX.Finish(s, j, false, "No vehicle left on the job", out)
				else
					FX.Done(s, j, out)
				end
			end
		end
	end
end
-- web lxRecord: history (60) and per-route totals (40), standing-order totals
function FX.Record(s, e)
	local X = FX.X(s)
	local now = os.time()
	e.t, e.day = now, math.floor(now / FX.DAY)
	table.insert(X.hist, 1, e)
	while #X.hist > FX.C.hist do
		table.remove(X.hist)
	end
	if (e.q or 0) > 0 or (e.cost or 0) > 0 then
		local k = e.from .. ">" .. e.to .. ">" .. e.g
		local r = X.rt[k]
		if not r then
			r = { from = e.from, to = e.to, g = e.g, stk = e.stk and true or false, n = 0, q = 0, cost = 0, val = 0, base = 0, t = 0 }
			X.rt[k] = r
		end
		r.n += 1
		r.q += e.q
		r.cost += e.cost
		r.val += e.val
		r.base += e.base or 0
		r.t = now
		local ks = {}
		for kk in pairs(X.rt) do
			table.insert(ks, kk)
		end
		if #ks > FX.C.rt then
			table.sort(ks, function(a, b)
				return X.rt[a].t < X.rt[b].t
			end)
			for i = 1, #ks - FX.C.rt do
				X.rt[ks[i]] = nil
			end
		end
	end
	if (e.ord or 0) > 0 then
		for _, o in ipairs(X.ord) do
			if o.id == e.ord then
				o.q = (o.q or 0) + e.q
				o.cost = (o.cost or 0) + e.cost
				o.val = (o.val or 0) + e.val
				o.last = now
			end
		end
	end
end

-- ----- standing orders -----
-- web lxRunOrd(o, max): sends surplus from source warehouses (nearest first) to a warehouse (refill rules) or to sell
function FX.RunOrd(s, o, max)
	local X, F = FX.X(s), req("Fleet")
	local D = o.to and city(o.to.city)
	local made = 0
	o.why = ""
	if not D then
		o.why, o.on = "Destination gone", false
		return 0
	end
	local di = o.to.city
	if o.to.k == "wh" and not F.HasWh(s, di) then
		o.why = "No warehouse in " .. D.name
		return 0
	end
	local goods = FX.GoodsOf(o.g)
	if #goods == 0 then
		o.why = "Unknown good"
		return 0
	end
	max = math.min(max, FX.C.perOrd)
	local sent, why = 0, ""
	for _, g in ipairs(goods) do
		if made >= max then
			break
		end
		if #X.jobs + #X.sh >= F.SlotCap(s) then
			why = "Too many shipments in flight"
			break
		end
		local item = { t = "g", g = g }
		local need = math.huge
		local skip = false
		local au = type(s.auto) == "table" and (s.auto[tostring(di)] or s.auto[di])
		if o.to.k == "wh" and type(au) == "table" and au[g] and req("HQ").Has(s, D) then
			why, skip = "Auto-sell is on in " .. D.name, true
		elseif o.to.k == "wh" then
			local tot = (F.Inv(s, di)[g] or 0) + FX.Incoming(s, di, g)
			if (o.min or 0) > 0 and tot >= o.min then
				skip = true
			elseif (o.tgt or 0) > 0 then
				need = o.tgt - tot
				skip = need <= 0
			end
		elseif not FX.CanSell(s, di, g) then
			why, skip = ("Can't sell %s in %s"):format(lower(g), D.name), true
		end
		if not skip then
			local src = {}
			for id, inv in pairs(s.inv or {}) do
				local ci = tonumber(id)
				local c = city(ci)
				if c and ci ~= di and type(inv) == "table" and (o.sc.t ~= "city" or ci == tonumber(o.sc.v)) and (o.sc.t ~= "reg" or FX.Reg(c) == o.sc.v) then
					local av = (inv[g] or 0) - math.max(0, o.keep or 0)
					if av >= math.max(1, o.bat or 1) then
						table.insert(src, { ci = ci, av = av, km = F.Km(c, D) })
					end
				end
			end
			table.sort(src, function(a, b)
				return a.km < b.km
			end)
			for _, sc in ipairs(src) do
				if made >= max or need <= 0 then
					break
				end
				local q = math.min(sc.av, need)
				local room = F.Tpu(g) > 0 and FX.Space(s, di) / F.Tpu(g) or 0
				if o.to.k == "wh" then
					q = math.min(q, room)
				end
				q = q >= 1 and math.floor(q) or q
				local bt = math.min(math.max(1, o.bat or 1), need < math.huge and math.max(1, math.floor(need)) or math.huge)
				if q < bt then
					why = (o.to.k == "wh" and room < bt) and ("Warehouse in " .. D.name .. " is full") or "Batch too small"
				else
					local P, w = FX.Auto(s, item, sc.ci, di, q, o.car or "auto", o.to.k)
					if not P then
						why = w
					elseif not FX.Exec(s, item, sc.ci, di, q, o.to.k, P, o.id) then
						why = "Could not start"
					else
						made += 1
						sent += q
						need -= q
					end
				end
			end
		end
	end
	o.why = sent > 0 and ("Sent %s on %d shipment%s"):format(gq(sent), made, made > 1 and "s" or "") or (why ~= "" and why or "Nothing to send")
	if sent > 0 then
		o.last = os.time()
		o.n = (o.n or 0) + made
	end
	return made
end
-- web lxDay: 6 shipments a game day over the enabled orders, starting one further each day
function FX.Day(s)
	local X = FX.X(s)
	if #X.ord == 0 then
		return
	end
	local budget = FX.C.perDay
	local n = #X.ord
	X.rot = ((X.rot or 0) + 1) % n
	for k = 0, n - 1 do
		if budget <= 0 then
			break
		end
		local o = X.ord[((X.rot + k) % n) + 1]
		if o and o.on then
			local ok, made = pcall(FX.RunOrd, s, o, budget)
			if ok then
				budget -= made
			else
				o.why, o.on = "Error: " .. tostring(made), false
			end
		end
	end
end
-- web lxLoad: drop anything that points at a missing city or good, give job goods back
function FX.Load(s)
	local X = FX.X(s)
	local F, R = req("Fleet"), req("Retail")
	local seen = {}
	local function uniq(x)
		if not (tonumber(x.id) and x.id > 0) or seen[x.id] then
			return false
		end
		seen[x.id] = true
		return true
	end
	local keep = {}
	for _, j in ipairs(X.jobs) do
		if type(j) == "table" and city(j.from) and city(j.to) and Data.Goods[j.g] and tonumber(j.left) and uniq(j) then
			table.insert(keep, j)
		elseif type(j) == "table" and city(j.from) and Data.Goods[j.g] and (tonumber(j.left) or 0) > 0 then
			F.EnsureWh(s, j.from)
			local inv = F.Inv(s, j.from)
			inv[j.g] = (inv[j.g] or 0) + j.left
		end
	end
	X.jobs = keep
	keep = {}
	for _, sh in ipairs(X.sh) do
		if type(sh) == "table" and (tonumber(sh.q) or 0) > 0 and tonumber(sh.arr) and city(sh.from) and city(sh.to) and (sh.k == "s" and R.SUP[sh.g] or Data.Goods[sh.g]) and uniq(sh) then
			table.insert(keep, sh)
		end
	end
	X.sh = keep
	keep = {}
	for _, o in ipairs(X.ord) do
		if type(o) == "table" and type(o.sc) == "table" and type(o.to) == "table" and (o.to.k == "wh" or o.to.k == "mkt") and uniq(o) then
			o.bat = math.max(1, tonumber(o.bat) or 1)
			table.insert(keep, o)
		end
	end
	X.ord = keep
	local mx = 0
	for _, t in ipairs({ X.jobs, X.sh, X.ord }) do
		for _, x in ipairs(t) do
			mx = math.max(mx, x.id)
		end
	end
	X.nid = math.max(X.nid, mx + 1)
	-- vehicles pointing at a job that is gone are freed
	for _, v in ipairs(s.fleet or {}) do
		if v.job and not FX.Job(s, v.job) then
			v.job = nil
		end
	end
end
-- web lxAssets: goods in transit count at 90% of the base price
function FX.Worth(s)
	local X = s.lx
	if type(X) ~= "table" then
		return 0
	end
	local a = 0
	for _, j in ipairs(X.jobs or {}) do
		if Data.Goods[j.g] then
			a += (j.left or 0) * Data.Goods[j.g].price * 0.9
		end
	end
	for _, sh in ipairs(X.sh or {}) do
		if sh.k == "g" and Data.Goods[sh.g] then
			a += sh.q * Data.Goods[sh.g].price * 0.9
		end
	end
	return a
end

-- web lxSnap (simDay): one warehouse-level point a game day {d, u tonnes, c capacity, v stock value}, last 30 kept
function FX.Snap(s, day)
	local F = req("Fleet")
	local X = FX.X(s)
	if type(X.sth) ~= "table" then
		X.sth = {}
	end
	local u, c, v = 0, 0, 0
	for ci in pairs(s.wh or {}) do
		if city(ci) then
			c += F.Cap(s, ci)
			u += F.Stored(s, ci)
		end
	end
	for ci, inv in pairs(s.inv or {}) do
		if city(ci) and type(inv) == "table" then
			for g, q in pairs(inv) do
				if type(q) == "number" and q > 0 and Data.Goods[g] then
					v += q * lxPx(s, ci, g)
				end
			end
		end
	end
	local r = { d = day or 0, u = math.round(u * 10) / 10, c = math.round(c), v = math.round(v) }
	local l = X.sth[#X.sth]
	if type(l) == "table" and l.d == r.d then
		X.sth[#X.sth] = r
	else
		table.insert(X.sth, r)
	end
	while #X.sth > 30 do
		table.remove(X.sth, 1)
	end
	return r
end
-- web lxLevels: per-warehouse fill {ci, cp, u, p} sorted fullest first, and the valid history points
function FX.Levels(s)
	local F = req("Fleet")
	local ws = {}
	for ci in pairs(s.wh or {}) do
		if city(ci) then
			local cp, u = F.Cap(s, ci), F.Stored(s, ci)
			table.insert(ws, { ci = ci, cp = cp, u = u, p = cp > 0 and math.min(100, u / cp * 100) or 0 })
		end
	end
	table.sort(ws, function(a, b)
		return a.p > b.p
	end)
	local a = {}
	for _, r in ipairs(type(s.lx) == "table" and type(s.lx.sth) == "table" and s.lx.sth or {}) do
		if type(r) == "table" and type(r.u) == "number" then
			table.insert(a, r)
		end
	end
	return ws, a
end
-- web lxLvl colour band
function FX.Lvl(p)
	return p >= 90 and "dc2626" or p >= 70 and "d97706" or p < 15 and "94a3b8" or "16a34a"
end
-- web lxOverview totals and Stock everywhere rows (by item, by city)
function FX.Overview(s)
	local F, R = req("Fleet"), req("Retail")
	local X = type(s.lx) == "table" and s.lx or {}
	local o = { used = 0, cap = 0, whn = 0, val = 0, trN = 0, trV = 0, items = {}, cities = {} }
	for ci in pairs(s.wh or {}) do
		if city(ci) then
			o.whn += 1
			o.cap += F.Cap(s, ci)
			o.used += F.Stored(s, ci)
		end
	end
	local by = {}
	local function e(g)
		by[g] = by[g] or { g = g, q = 0, v = 0, at = {}, tr = 0 }
		return by[g]
	end
	for ci, inv in pairs(s.inv or {}) do
		if city(ci) and type(inv) == "table" then
			local n, cv, gs = 0, 0, {}
			for g, q in pairs(inv) do
				if type(q) == "number" and q >= 0.05 and Data.Goods[g] then
					local v = q * lxPx(s, ci, g)
					o.val += v
					cv += v
					n += q
					table.insert(gs, { g, q })
					local r = e(g)
					r.q += q
					r.v += v
					table.insert(r.at, { ci, q })
				end
			end
			if #gs > 0 then
				table.sort(gs, function(a, b)
					return a[2] > b[2]
				end)
				table.insert(o.cities, { ci = ci, n = n, cv = cv, gs = gs })
			end
		end
	end
	local function addT(g, q)
		if Data.Goods[g] and type(q) == "number" and q > 0 then
			o.trV += q * Data.Goods[g].price
			e(g).tr += q
		end
	end
	for _, v in ipairs(s.fleet or {}) do
		if type(v) == "table" and type(v.cargo) == "table" and v.arr then
			o.trN += 1
			addT(v.cargo.g, v.cargo.q)
		end
	end
	for _, j in ipairs(X.jobs or {}) do
		if (j.left or 0) > 0 then
			addT(j.g, j.left)
		end
	end
	for _, sh in ipairs(X.sh or {}) do
		o.trN += 1
		if sh.k == "g" then
			addT(sh.g, sh.q)
		else
			o.trV += (sh.q or 0) * ((R.SUP[sh.g] or {}).c or 1)
		end
	end
	for _, r in pairs(by) do
		if r.q >= 0.05 or r.tr > 0 then
			table.sort(r.at, function(a, b)
				return a[2] > b[2]
			end)
			table.insert(o.items, r)
		end
	end
	table.sort(o.items, function(a, b)
		return a.v > b.v
	end)
	table.sort(o.cities, function(a, b)
		return a.cv > b.cv
	end)
	return o
end
-- web lxHistTab route table: routes sorted by net (value - origin price - freight), top 25
function FX.Routes(s)
	local X = type(s.lx) == "table" and s.lx or {}
	local rs = {}
	for _, r in pairs(type(X.rt) == "table" and X.rt or {}) do
		if type(r) == "table" then
			r.net = (r.val or 0) - (r.base or 0) - (r.cost or 0)
			table.insert(rs, r)
		end
	end
	table.sort(rs, function(a, b)
		return a.net > b.net
	end)
	return rs
end
-- More.Tick every 5 s: arrivals and job legs; once a game day the standing orders
function FX.Tick(s, log, ctx)
	local X = s.lx
	if type(X) ~= "table" then
		return
	end
	if not FX.loaded then
		FX.loaded = setmetatable({}, { __mode = "k" })
	end
	if not FX.loaded[s] then
		FX.loaded[s] = true
		pcall(FX.Load, s)
	end
	local now = ctx and ctx.now or os.time()
	FX.Tick0(s, now, log)
	local dk = math.floor(now / FX.DAY)
	if X.dk ~= dk then
		X.dk = dk
		FX.Day(s)
		pcall(FX.Snap, s, dk)
	end
end

-- server actions (every value checked; nothing from the client is trusted)
local function okNum(x, lo, hi)
	x = tonumber(x)
	return x and x == x and x >= lo and x <= hi and x or nil
end
function FX.Act(s, ctx, a, x1, x2, x3, x4, x5, x6, x7)
	local F = req("Fleet")
	FX.X(s)
	if a == "send" then
		-- x1 item kind "g" | "s", x2 good or business key, x3 from, x4 to, x5 q, x6 kind, x7 spec
		local item = x1 == "s" and { t = "s", bk = x2 } or { t = "g", g = x2 }
		if item.t == "g" and not Data.Goods[x2] then
			return false, "Pick a good"
		end
		if item.t == "s" and not req("Retail").SUP[x2] then
			return false, "Pick a business"
		end
		local c, d, q = okNum(x3, 1, #Data.Cities), okNum(x4, 1, #Data.Cities), okNum(x5, 0, 1e12)
		if not (c and d and q) then
			return false, "Pick cities and a quantity"
		end
		if x6 ~= "wh" and x6 ~= "mkt" and x6 ~= "new" then
			return false, "Pick where it goes"
		end
		if item.t == "s" then
			x6 = "wh"
		end
		local av = item.t == "s" and FX.StockAvail(s, c, x2) or (F.Inv(s, c)[x2] or 0)
		q = av < 1 and av or math.max(1, math.min(math.floor(av), math.floor(q + 0.5)))
		if not (q > 0) then
			return false, "Nothing to send"
		end
		local P = FX.Plan(s, item, c, d, q, x6, type(x7) == "string" and x7 or "")
		if not P.ok then
			return false, P.why
		end
		local r = FX.Exec(s, item, c, d, q, x6, P, 0)
		if not r then
			return false, "Could not start: too many shipments in flight or the goods moved"
		end
		return true, P.mode == "own" and ("Job started: %s %s, %s"):format(gq(q), lower(item.g or item.bk), P.lab) or ("%s is shipping it: arrives in %d min · %s"):format(P.lab, math.ceil(P.last / 60), money(P.total))
	elseif a == "jcancel" then
		return FX.Cancel(s, x1)
	elseif a == "onew" then
		-- x1 good or group, x2 dest kind wh|mkt, x3 dest city, x4 source "all" | "city:<id>" | "reg:<k>", x5 car auto|own|hire
		local X = FX.X(s)
		if #X.ord >= FX.C.maxOrd then
			return false, ("At most %d orders"):format(FX.C.maxOrd)
		end
		if #FX.GoodsOf(x1) == 0 then
			return false, "Pick a good"
		end
		if x2 ~= "wh" and x2 ~= "mkt" then
			return false, "Pick where it goes"
		end
		local d = okNum(x3, 1, #Data.Cities)
		if not d then
			return false, "Pick a city"
		end
		local sc = { t = "all" }
		if type(x4) == "string" then
			local t, v = x4:match("^(%a+):(.+)$")
			if t == "city" and okNum(v, 1, #Data.Cities) then
				sc = { t = "city", v = tonumber(v) }
			elseif t == "reg" and FX.REG[v] then
				sc = { t = "reg", v = v }
			end
		end
		local car = (x5 == "own" or x5 == "hire") and x5 or "auto"
		table.insert(X.ord, { id = X.nid, on = true, g = x1, sc = sc, to = { k = x2, city = d }, keep = 0, min = 0, tgt = 0, bat = 1, car = car, n = 0, q = 0, cost = 0, val = 0, last = 0, why = "" })
		X.nid += 1
		return true, "Standing order added: it runs once a game day"
	elseif a == "oset" then
		local X = FX.X(s)
		for i, o in ipairs(X.ord) do
			if o.id == tonumber(x1) then
				if x2 == "on" then
					o.on = not o.on
				elseif x2 == "del" then
					table.remove(X.ord, i)
					return true, "Order deleted"
				elseif x2 == "run" then
					local made = FX.RunOrd(s, o, FX.C.perOrd)
					return made > 0, o.why
				elseif x2 == "keep" or x2 == "min" or x2 == "tgt" or x2 == "bat" then
					local v = okNum(x3, 0, 1e12)
					if not v then
						return false, "Enter a number"
					end
					o[x2] = math.floor(v)
					if x2 == "bat" then
						o.bat = math.max(1, o.bat)
					end
				else
					return false, "Unknown setting"
				end
				return true, "Order updated"
			end
		end
		return false, "That order is gone"
	end
	return false, "Unknown action"
end

-------------------------------------------------------------------------------------------------------------------------------
-- Phone app "Freight exchange" (web lxPage tabs Overview / Send / Orders / Fleet / History). Client side picks only.
local ui = { tab = "ov", ov = "item", it = nil, from = nil, to = nil, kind = "wh", spec = nil, q = "", og = nil, ok = "wh", oc = nil, osc = "all", ocar = "auto" }
local function box(kit, parent, order, ph, val, on)
	local T = kit.T
	local b = kit.make("TextBox", { Text = val, PlaceholderText = ph, ClearTextOnFocus = false, TextSize = 14, Font = kit.SANS, TextColor3 = T.ink, PlaceholderColor3 = T.muted, BackgroundColor3 = T.chip, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = order }, parent)
	kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	kit.make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, b)
	b:GetPropertyChangedSignal("Text"):Connect(function()
		on(b.Text)
	end)
	return b
end
local function picks(kit, parent, order, label, opts, cur, set)
	local r = kit.row(parent, order)
	kit.text(r, label, 12, kit.T.muted, kit.SANS, 1)
	local br = kit.buttons(r, 2)
	for _, o in ipairs(opts) do
		kit.pill(br, o[2], o[1] == cur and "chipOn" or "chip", function()
			set(o[1])
			kit.repaint()
		end)
	end
end
local function sendTab(body, kit, nx)
	local s, T = kit.state, kit.T
	local F, R = req("Fleet"), req("Retail")
	-- items: warehouse goods by city, business stock by city
	local items = {}
	for id, inv in pairs(s.inv or {}) do
		local ci = tonumber(id)
		if city(ci) and type(inv) == "table" then
			for g, q in pairs(inv) do
				if Data.Goods[g] and q >= 0.01 then
					table.insert(items, { k = "g:" .. g .. ":" .. ci, t = "g", g = g, ci = ci, av = q, lab = ("%s · %s (%s)"):format(gname(g), cname(ci), gq(q)) })
				end
			end
		end
	end
	local seenS = {}
	for _, x in ipairs(s.shops or {}) do
		local kk = x.k .. ":" .. tostring(x.city)
		if R.SUP[x.k] and city(x.city) and not seenS[kk] then
			seenS[kk] = true
			local av = FX.StockAvail(s, x.city, x.k)
			if av >= 1 then
				table.insert(items, { k = "s:" .. kk, t = "s", g = x.k, ci = x.city, av = av, lab = ("%s · %s (%s)"):format(gname(x.k), cname(x.city), gq(av)) })
			end
		end
	end
	table.sort(items, function(a, b)
		return a.lab < b.lab
	end)
	if #items == 0 then
		kit.text(body, "Nothing to send yet. Once a warehouse holds goods (or a business holds stock), you can ship it anywhere from here.", 12, T.muted, kit.SANS, nx())
		return
	end
	local it = items[1]
	for _, x in ipairs(items) do
		if x.k == ui.it then
			it = x
		end
	end
	ui.it = it.k
	local opts = {}
	for i, x in ipairs(items) do
		if i <= 40 then
			table.insert(opts, { x.k, x.lab })
		end
	end
	picks(kit, body, nx(), "What", opts, it.k, function(v)
		ui.it, ui.to, ui.spec = v, nil, nil
	end)
	local dests = {}
	for i, c in ipairs(Data.Cities) do
		if i ~= it.ci then
			local ok = it.t == "s" and owns(s, i, it.g) or (ui.kind == "new" and not F.HasWh(s, i)) or (ui.kind == "wh" and F.HasWh(s, i)) or (ui.kind == "mkt" and FX.CanSell(s, i, it.g))
			if ok then
				table.insert(dests, { i, c.name })
			end
		end
	end
	if it.t == "g" then
		picks(kit, body, nx(), "Deliver as", { { "wh", "Into a warehouse" }, { "mkt", "Sell on arrival" }, { "new", "Open a new warehouse" } }, ui.kind, function(v)
			ui.kind, ui.to = v, nil
		end)
	end
	if #dests == 0 then
		kit.text(body, it.t == "s" and "You don't run that business in another city." or "No destination for this choice.", 12, T.muted, kit.SANS, nx())
		return
	end
	local okTo = false
	for _, d in ipairs(dests) do
		okTo = okTo or d[1] == ui.to
	end
	if not okTo then
		ui.to = dests[1][1]
	end
	local dl = {}
	for i, d in ipairs(dests) do
		if i <= 40 then
			table.insert(dl, d)
		end
	end
	picks(kit, body, nx(), "To", dl, ui.to, function(v)
		ui.to = v
	end)
	local cars = {}
	if it.t == "g" and #FX.Idle(s, it.ci) > 0 then
		table.insert(cars, { "own:all", ("Own fleet (%d idle)"):format(#FX.Idle(s, it.ci)) })
	end
	for i, rv in ipairs(R.RIVALS) do
		table.insert(cars, { "hire:" .. i, rv.n })
	end
	local okS = false
	for _, c in ipairs(cars) do
		okS = okS or c[1] == ui.spec
	end
	if not okS then
		ui.spec = cars[1][1]
	end
	picks(kit, body, nx(), "Carrier", cars, ui.spec, function(v)
		ui.spec = v
	end)
	box(kit, body, nx(), ("Quantity (max %s)"):format(gq(math.floor(it.av))), ui.q, function(t)
		ui.q = t
	end)
	local q = tonumber(ui.q) or math.floor(it.av)
	q = it.av < 1 and it.av or math.max(1, math.min(math.floor(it.av), math.floor(q)))
	local kind = it.t == "s" and "wh" or ui.kind
	local P = FX.Plan(s, it.t == "s" and { t = "s", bk = it.g } or { t = "g", g = it.g }, it.ci, ui.to, q, kind, ui.spec)
	local r = kit.row(body, nx())
	kit.text(r, ("%s → %s · %s km"):format(cname(it.ci), cname(ui.to), gq(math.floor(P.km))), 14, T.ink, kit.BOLD, 1)
	local est = ""
	if it.t == "g" and kind == "mkt" and Data.Goods[it.g] then
		est = " · sells for about " .. money(lxPx(s, ui.to, it.g) * q)
	end
	kit.text(r, P.mode == "" and P.why or ("%s · %d trip%s · first in %d min, all in %d min · cost %s%s%s%s"):format(P.lab, P.trips, P.trips == 1 and "" or "s", math.ceil(P.first / 60), math.ceil(P.last / 60), money(P.total), P.extra > 0 and (" + warehouse " .. money(P.extra)) or "", P.mode == "hire" and (" · %d%% reliable"):format(math.floor(P.rel * 100 + 0.5)) or "", est) .. (P.ok and "" or ("\n<font color=\"#f87171\">" .. P.why .. "</font>")), 12, T.muted, kit.SANS, 2)
	kit.pill(kit.buttons(r, 3), "Send", P.ok and "solid" or "ghost", function()
		kit.act("more", FX.KEY, "send", it.t, it.g, it.ci, ui.to, q, kind, ui.spec)
		ui.q = ""
	end)
end
local function ordTab(body, kit, nx)
	local s, T = kit.state, kit.T
	local X = type(s.lx) == "table" and s.lx or {}
	for _, o in ipairs(X.ord or {}) do
		local gl = FX.GRP[o.g] and string.lower(FX.GRP[o.g][1]) or lower(o.g)
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s → %s%s"):format(o.to.k == "mkt" and "Sell" or "Send", gl, cname(o.to.city), o.on and "" or " (paused)"), 14, T.ink, kit.BOLD, 1)
		local rule = o.to.k == "wh" and (((o.min or 0) > 0 and ("refill when under " .. gq(o.min) .. " · ") or "") .. ((o.tgt or 0) > 0 and ("up to " .. gq(o.tgt)) or ((o.min or 0) > 0 and "" or "send all surplus"))) or "sell all surplus"
		kit.text(r, ("From %s · %s · keep %s · batch %s · %s · %d shipments, %s moved, cost %s%s"):format(o.sc.t == "city" and cname(o.sc.v) or o.sc.t == "reg" and FX.REG[o.sc.v] or "any warehouse", rule, gq(o.keep or 0), gq(o.bat or 1), o.car or "auto", o.n or 0, gq(o.q or 0), money(o.cost or 0), (o.why or "") ~= "" and (" · " .. o.why) or ""), 12, T.muted, kit.SANS, 2)
		local br = kit.buttons(r, 3)
		kit.pill(br, o.on and "Pause" or "Resume", "chip", function()
			kit.act("more", FX.KEY, "oset", o.id, "on")
		end)
		kit.pill(br, "Run now", "chip", function()
			kit.act("more", FX.KEY, "oset", o.id, "run")
		end)
		kit.pill(br, "Delete", "ghost", function()
			kit.act("more", FX.KEY, "oset", o.id, "del")
		end)
		for _, k in ipairs({ { "min", "Refill under" }, { "tgt", "Up to" }, { "keep", "Keep at source" }, { "bat", "Batch" } }) do
			if o.to.k == "wh" or k[1] == "keep" or k[1] == "bat" then
				local bx = box(kit, body, nx(), k[2] .. " (now " .. gq(o[k[1]] or 0) .. "), press Enter", "", function() end)
				bx.FocusLost:Connect(function(enter)
					if enter and tonumber(bx.Text) then
						kit.act("more", FX.KEY, "oset", o.id, k[1], tonumber(bx.Text))
					end
				end)
			end
		end
	end
	-- new order
	kit.section(body, "New standing order", nx())
	local gopts = { { "*mine", "All mined" }, { "*farm", "All farm" }, { "*fact", "All factory" } }
	local have = {}
	for _, inv in pairs(s.inv or {}) do
		for g in pairs(type(inv) == "table" and inv or {}) do
			if Data.Goods[g] and not have[g] then
				have[g] = true
				table.insert(gopts, { g, gname(g) })
			end
		end
	end
	ui.og = ui.og or "*mine"
	picks(kit, body, nx(), "Goods", gopts, ui.og, function(v)
		ui.og = v
	end)
	picks(kit, body, nx(), "Destination", { { "wh", "Warehouse" }, { "mkt", "Sell (HQ)" } }, ui.ok, function(v)
		ui.ok, ui.oc = v, nil
	end)
	local dl = {}
	for i, c in ipairs(Data.Cities) do
		if (ui.ok == "wh" and req("Fleet").HasWh(s, i)) or (ui.ok == "mkt" and req("HQ").Has(s, c)) then
			table.insert(dl, { i, c.name })
		end
	end
	if #dl == 0 then
		kit.text(body, ui.ok == "wh" and "You need a warehouse to send to." or "You need an HQ to sell in bulk.", 12, T.muted, kit.SANS, nx())
		return
	end
	local okc = false
	for _, d in ipairs(dl) do
		okc = okc or d[1] == ui.oc
	end
	if not okc then
		ui.oc = dl[1][1]
	end
	picks(kit, body, nx(), "City", dl, ui.oc, function(v)
		ui.oc = v
	end)
	local sco = { { "all", "Any warehouse" } }
	for k, n in pairs(FX.REG) do
		table.insert(sco, { "reg:" .. k, n })
	end
	picks(kit, body, nx(), "Source", sco, ui.osc, function(v)
		ui.osc = v
	end)
	picks(kit, body, nx(), "Carrier", { { "auto", "Cheapest" }, { "own", "Own fleet" }, { "hire", "Hired" } }, ui.ocar, function(v)
		ui.ocar = v
	end)
	kit.pill(kit.buttons(kit.row(body, nx()), 1), "Add order", "solid", function()
		kit.act("more", FX.KEY, "onew", ui.og, ui.ok, ui.oc, ui.osc, ui.ocar)
	end)
end
local function fleetTab(body, kit, nx)
	local s, T = kit.state, kit.T
	local X = type(s.lx) == "table" and s.lx or {}
	local now = os.time()
	local R = req("Retail")
	local any = false
	for _, j in ipairs(X.jobs or {}) do
		any = true
		local r = kit.row(body, nx())
		local onroad = 0
		for _, v in ipairs(s.fleet or {}) do
			if v.job == j.id then
				onroad += 1
			end
		end
		kit.text(r, ("%s %s: %s → %s"):format(gq(j.q), lower(j.g), cname(j.from), cname(j.to)), 14, T.ink, kit.BOLD, 1)
		kit.text(r, ("Own fleet · %d vehicle%s · %s delivered, %s waiting · fuel %s%s"):format(onroad, onroad == 1 and "" or "s", gq(j.got), gq(j.left), money(j.cost), (j.why or "") ~= "" and (" · " .. j.why) or ""), 12, T.muted, kit.SANS, 2)
		kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
			kit.act("more", FX.KEY, "jcancel", j.id)
		end)
	end
	for _, sh in ipairs(X.sh or {}) do
		any = true
		local r = kit.row(body, nx())
		kit.text(r, ("%s %s: %s → %s"):format(gq(sh.q), lower(sh.g), cname(sh.from), cname(sh.to)), 14, T.ink, kit.BOLD, 1)
		kit.text(r, ("%s · %s · arrives in %d min"):format(R.RIVALS[sh.ri] and R.RIVALS[sh.ri].n or "Carrier", money(sh.price), math.max(0, math.ceil((sh.arr - now) / 60))), 12, T.muted, kit.SANS, 2)
	end
	if not any then
		kit.text(body, "Nothing on the road.", 12, T.muted, kit.SANS, nx())
	end
end
-- small frames for the Overview (web lx-bar, lxSpark)
local function inst(c, props, parent)
	local o = Instance.new(c)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function bar(parent, order, pct, hex, h)
	local f = inst("Frame", { BackgroundColor3 = Color3.fromHex("334155"), BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, h or 8), LayoutOrder = order }, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 4) }, f)
	local i = inst("Frame", { BackgroundColor3 = Color3.fromHex(hex), BorderSizePixel = 0, Size = UDim2.new(math.clamp(pct / 100, 0, 1), 0, 1, 0) }, f)
	inst("UICorner", { CornerRadius = UDim.new(0, 4) }, i)
	return f
end
-- web lxSpark: one column per recorded day; for tonnes a grey tick marks capacity (web dashed line)
local function spark(kit, parent, order, a, k, hex)
	if #a < 2 then
		kit.text(parent, ("Chart fills in as game days pass (%d/2 days recorded)."):format(#a), 11, kit.T.muted, kit.SANS, order)
		return
	end
	local mx = 1
	for _, r in ipairs(a) do
		mx = math.max(mx, r[k], k == "u" and (r.c or 0) or 0)
	end
	local f = inst("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 64), LayoutOrder = order }, parent)
	for i, r in ipairs(a) do
		local x, w = (i - 1) / #a, 1 / #a
		inst("Frame", { BackgroundColor3 = Color3.fromHex(hex), BackgroundTransparency = 0.25, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(x, 0, 1, 0), Size = UDim2.new(w, -1, math.max(0.02, r[k] / mx), 0) }, f)
		if k == "u" then
			inst("Frame", { BackgroundColor3 = Color3.fromHex("94a3b8"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(x, 0, 1 - (r.c or 0) / mx, 0), Size = UDim2.new(w, -1, 0, 2) }, f)
		end
	end
	kit.text(parent, ("Day %s → Day %s"):format(tostring(a[1].d), tostring(a[#a].d)), 11, kit.T.muted, kit.SANS, order + 1)
end
local function tn(t)
	return gq(t) .. " t"
end
local function ovTab(body, kit, nx)
	local s, T = kit.state, kit.T
	local X = type(s.lx) == "table" and s.lx or {}
	local o = FX.Overview(s)
	local on = 0
	for _, x in ipairs(X.ord or {}) do
		on += x.on and 1 or 0
	end
	local k = kit.row(body, nx())
	kit.text(k, ("Stored %s of %s · %d warehouse%s"):format(tn(o.used), tn(o.cap), o.whn, o.whn == 1 and "" or "s"), 13, T.ink, kit.BOLD, 1)
	kit.text(k, ("Stock value %s at local prices · In transit %d loads (%s)"):format(money(o.val), o.trN, money(o.trV)), 12, T.muted, kit.SANS, 2)
	kit.text(k, ("Standing orders %d/%d · %d shipments of yours"):format(on, #(X.ord or {}), #(X.jobs or {}) + #(X.sh or {})), 12, T.muted, kit.SANS, 3)
	-- web lxLevels
	local ws, a = FX.Levels(s)
	if #ws > 0 or #a > 0 then
		local c = kit.row(body, nx())
		kit.text(c, "Stock levels  (grey low · green OK · amber 70%+ · red 90%+)", 13, T.ink, kit.BOLD, 1)
		local n = 1
		for i = 1, math.min(12, #ws) do
			local w = ws[i]
			n += 1
			kit.text(c, ("%s  %s / %s · %d%%"):format(cname(w.ci), tn(w.u), tn(w.cp), math.round(w.p)), 12, T.ink, kit.SANS, n)
			n += 1
			bar(c, n, w.p, FX.Lvl(w.p), 10)
		end
		if #ws > 12 then
			n += 1
			kit.text(c, ("+%d more warehouses"):format(#ws - 12), 11, T.muted, kit.SANS, n)
		end
		local l, f = a[#a], a[1]
		local du = (l and #a > 1) and (" · %s%s"):format(l.u >= f.u and "+" or "", tn(l.u - f.u)) or ""
		local dv = (l and #a > 1) and (" · %s%s"):format(l.v >= f.v and "+" or "−", money(math.abs(l.v - f.v))) or ""
		kit.text(c, ("Tonnes stored · last %d day%s%s%s"):format(#a, #a == 1 and "" or "s", du, #a > 1 and " · grey = capacity" or ""), 12, T.muted, kit.SANS, 50)
		spark(kit, c, 51, a, "u", "2563eb")
		kit.text(c, "Stock value" .. dv, 12, T.muted, kit.SANS, 53)
		spark(kit, c, 54, a, "v", "0f766e")
	end
	-- Stock everywhere
	local st = kit.row(body, nx())
	kit.text(st, "Stock everywhere", 13, T.ink, kit.BOLD, 1)
	local br = kit.buttons(st, 2)
	for _, x in ipairs({ { "item", "By item" }, { "city", "By city" } }) do
		kit.pill(br, x[2], (ui.ov or "item") == x[1] and "chipOn" or "chip", function()
			ui.ov = x[1]
			kit.repaint()
		end)
	end
	if ui.ov == "city" then
		if #o.cities == 0 then
			kit.text(body, "No stock in any warehouse yet. Mines, farms and factories deliver into the warehouse of their city.", 12, T.muted, kit.SANS, nx())
		end
		for i = 1, math.min(40, #o.cities) do
			local x = o.cities[i]
			local cp, u = req("Fleet").Cap(s, x.ci), req("Fleet").Stored(s, x.ci)
			local pc = cp > 0 and math.min(100, u / cp * 100) or 0
			local r = kit.row(body, nx())
			kit.text(r, cname(x.ci), 13, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s / %s · %s units · %s"):format(tn(u), tn(cp), gq(x.n), money(x.cv)), 12, T.muted, kit.SANS, 2)
			bar(r, 3, pc, FX.Lvl(pc))
			local gs = {}
			for j = 1, math.min(5, #x.gs) do
				table.insert(gs, gname(x.gs[j][1]) .. " " .. gq(x.gs[j][2]))
			end
			kit.text(r, table.concat(gs, " · ") .. (#x.gs > 5 and (" · +%d more"):format(#x.gs - 5) or ""), 11, T.muted, kit.SANS, 4)
		end
	else
		if #o.items == 0 then
			kit.text(body, "Nothing in stock. Build mines, farms or factories, or buy goods in a city market.", 12, T.muted, kit.SANS, nx())
		end
		for _, it in ipairs(o.items) do
			local r = kit.row(body, nx())
			kit.text(r, gname(it.g), 13, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s units · %s%s"):format(gq(it.q), money(it.v), it.tr > 0 and (" · %s in transit"):format(gq(it.tr)) or ""), 12, T.muted, kit.SANS, 2)
			bar(r, 3, o.val > 0 and math.max(2, it.v / o.val * 100) or 0, "0f766e")
			local at = {}
			for j = 1, math.min(4, #it.at) do
				table.insert(at, cname(it.at[j][1]) .. " " .. gq(it.at[j][2]))
			end
			kit.text(r, (o.val > 0 and (math.round(it.v / o.val * 100) .. "% of stock value · ") or "") .. table.concat(at, " · ") .. (#it.at > 4 and (" · +%d more"):format(#it.at - 4) or ""), 11, T.muted, kit.SANS, 4)
		end
	end
end
local function histTab(body, kit, nx)
	local s, T = kit.state, kit.T
	local X = type(s.lx) == "table" and s.lx or {}
	local rts = FX.Routes(s)
	local tc, tv, tb, tq = 0, 0, 0, 0
	for _, r in ipairs(rts) do
		tc += r.cost or 0
		tv += r.val or 0
		tb += r.base or 0
		tq += r.q or 0
	end
	local net = tv - tb - tc
	local k = kit.row(body, nx())
	kit.text(k, ("Freight spent %s · Value moved %s (%s units)"):format(money(tc), money(tv), gq(tq)), 13, T.ink, kit.BOLD, 1)
	kit.text(k, ("Gain vs origin %s%s · %d routes · %d recent shipments"):format(net < 0 and "-" or "+", money(math.abs(net)), #rts, #(X.hist or {})), 12, net >= 0 and T.good or T.bad, kit.SANS, 2)
	-- web lxHistTab "Route profitability" table: Route | Units | Freight | Net, best first, 25 rows
	kit.text(body, "Route profitability", 13, T.ink, kit.BOLD, nx())
	if #rts == 0 then
		kit.text(body, "Finished shipments are tracked per route here.", 12, T.muted, kit.SANS, nx())
	else
		local function line(p, c1, c2, c3, c4, col, font)
			local f = inst("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, p)
			local x = { { c1, 0, 0.52, Enum.TextXAlignment.Left, T.ink }, { c2, 0.52, 0.14, Enum.TextXAlignment.Right, T.muted }, { c3, 0.66, 0.17, Enum.TextXAlignment.Right, T.muted }, { c4, 0.83, 0.17, Enum.TextXAlignment.Right, col or T.ink } }
			for _, c in ipairs(x) do
				inst("TextLabel", { BackgroundTransparency = 1, Text = c[1], TextWrapped = true, RichText = false, Font = font or kit.SANS, TextSize = 12, TextColor3 = c[5], TextXAlignment = c[4], Position = UDim2.new(c[2], 0, 0, 0), Size = UDim2.new(c[3], -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, f)
			end
		end
		local tb2 = kit.row(body, nx())
		line(tb2, "Route", "Units", "Freight", "Net", T.muted, kit.BOLD)
		for i = 1, math.min(25, #rts) do
			local r = rts[i]
			line(tb2, ("%s\n%s → %s · %d×"):format(gname(r.g), cname(r.from), cname(r.to), r.n or 0), gq(r.q), money(r.cost or 0), (r.net < 0 and "-" or "+") .. money(math.abs(r.net)), r.net >= 0 and T.good or T.bad)
		end
	end
	kit.text(body, "Shipment log", 13, T.ink, kit.BOLD, nx())
	for i = 1, math.min(25, #(X.hist or {})) do
		local e = X.hist[i]
		local r = kit.row(body, nx())
		kit.text(r, ("%s · %s → %s%s"):format(gname(e.g), cname(e.from), cname(e.to), e.ok and "" or (e.mode == "hire" and "  FAILED" or "  STOPPED")), 13, e.ok and T.ink or T.bad, kit.BOLD, 1)
		kit.text(r, ("%s units · %s · freight %s · %s %s"):format(gq(e.q), e.mode == "hire" and "hired" or "own fleet", money(e.cost or 0), e.k == "mkt" and "sold for" or "worth", money(e.val or 0)), 12, T.muted, kit.SANS, 2)
		kit.text(r, ("Day %s%s%s"):format(tostring(e.day or "?"), (e.why or "") ~= "" and (" · " .. e.why) or "", e.ord and " · standing order" or ""), 11, T.muted, kit.SANS, 3)
	end
	if #(X.hist or {}) == 0 then
		kit.text(body, "No shipments finished yet.", 12, T.muted, kit.SANS, nx())
	end
end
function FX.UI(body, kit)
	local n = 0
	local function nx()
		n += 1
		return n
	end
	local s = kit.state
	local X = type(s.lx) == "table" and s.lx or {}
	local on = 0
	for _, o in ipairs(X.ord or {}) do
		on += o.on and 1 or 0
	end
	local br = kit.buttons(kit.row(body, nx()), 1)
	for _, t in ipairs({ { "ov", "Overview" }, { "send", "Send" }, { "ord", ("Orders (%d)"):format(on) }, { "fleet", ("Fleet (%d)"):format(#(X.jobs or {}) + #(X.sh or {})) }, { "hist", "History" } }) do
		kit.pill(br, t[2], ui.tab == t[1] and "chipOn" or "chip", function()
			ui.tab = t[1]
			kit.repaint()
		end)
	end
	if ui.tab == "ord" then
		ordTab(body, kit, nx)
	elseif ui.tab == "fleet" then
		fleetTab(body, kit, nx)
	elseif ui.tab == "hist" then
		histTab(body, kit, nx)
	elseif ui.tab == "ov" then
		ovTab(body, kit, nx)
	else
		sendTab(body, kit, nx)
	end
end

return FX

-- Auto-line: your own vehicles keep every city's businesses supplied (web comment block 13298-13314, AL_LOW/AL_FILL/AL_PAR/AL_CRIT/
-- AL_MINH, alGas, alGasRate, alRates 13318, alHave, alNextH, alOnHand, alNeeds, alPlanned, alTrips, alLog, alOnce, alWorth, alMkt,
-- alLocal, alBuyLocal 13363, alFetch 13374, alTick 13402; index.html). A More.lua module with its own phone app and Tick (every 5 s).
-- Needs, per city you own businesses in: goods your shops draw from the city depot (Retail.USE x level, cities with a depot only)
-- and fuel for gas stations (Retail.UseRate while staffed or self-run). A need fires under AL_LOW hours of stock (depot + station
-- stock + cargo and hired shipments on the way + fetch trips not loaded yet); trips keep going (at most AL_PAR per city and good)
-- while stock + inbound is under AL_FILL hours and free vehicles exist.
-- PUSH: the nearest other depot with spare goods (it keeps AL_FILL hours of its own need) and an idle vehicle parked there sends one
-- load (at most AL_FILL hours of need), then the vehicle drives home empty. FETCH: an idle vehicle elsewhere (one parked in the needy
-- city first, else up to 8 nearest the source) drives empty to the nearest depot with spare stock, loads, delivers and drives home.
-- A trip is only sent when its fuel (every leg) is worth no more than the load and costs less per unit than buying in the city.
-- LOCAL BUY is off, as on the web: S.alNoBuy is forced on at every load (index.html:680-681), so alMkt is false and alBuyLocal never
-- spends cash (AL.NOBUY). The code stays for a future switch. Auto-line itself is off after every load (web S.aline = false).
-- Land plots and factories draw their inputs from the city depot too (web alRates), netted against same-city output; uninhabitable
-- cities have no needs, and every trip checks lxBlock (uninhabitable ends, war level 2+ between the countries, level 4+ at the far end).
-- Everything is charged on the server: fuel through Fleet.Depart, purchases here; trips only move your own stock, nothing is made.
-- s.aline (bool, off by default), s.alPause["ci:g"] = true pauses one line (no new trips; capped at 200 lines), s.alLog (last 30
-- lines), s.alMiss (one message per problem, at most 60 kept). Vehicle state: v.al = {home, to, g} (push) or
-- {home, to, g, fx = 1, src, q, st = "go"|"del"|"back"} (fetch). Roblox: one game day = one real hour, so web hours are real hours.
-- Standing lines (alPlan, s.dvl au lines), custom deliveries (dvStep, dvLines, recall v.hm) and the offline catch-up (alRun) live in
-- Shared/Deliv.lua and run from AL.Run / Offline. Fetch-trip market buys (web alFetch step 2, alLoad a.buy): not needed, because
-- web forces S.alNoBuy = true at every load (index.html 680, Mark 2026-10-30), so alMkt is always false and that branch never runs;
-- the Deliveries handler albuy (parts/dispatch.js 191) has no button that sends it. AL.NOBUY matches (checked wave 19). Not ported: land plots and factories drawing inputs from the depot (sites),
-- the Properties-card miss text.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))

local AL = { KEY = "aline", APP = { "aline", "Auto-line", "0ea5e9", "🚚" } }
AL.LOW, AL.FILL, AL.PAR, AL.CRIT, AL.MINH = 6, 12, 6, 2, 1
AL.NOBUY = true -- web S.alNoBuy (forced on): Auto-line never buys at the market
AL.LOGN, AL.MISSN, AL.PAUSEN, AL.SENDN = 30, 60, 200, 24 -- caps: log lines, miss messages, paused lines, trips sent per tick
local HOUR = 3600

local function mod(n)
	return require(Shared:WaitForChild(n))
end
local function ck(ci)
	return tostring(ci)
end
-- read-only depot stock (never creates a depot entry)
local function inv0(s, ci, g)
	local t = type(s.inv) == "table" and s.inv[tostring(ci)]
	return type(t) == "table" and tonumber(t[g]) or 0
end
local function gname(g)
	local G = Data.Goods[g]
	return string.lower(G and G.name or tostring(g))
end
local function cname(ci)
	local c = Data.Cities[ci]
	return c and c.name or ("city " .. tostring(ci))
end
local function vname(v)
	local V = Fleet.ByKey[v.type]
	return ("%s #%s"):format(V and V.name or "Vehicle", tostring(v.id))
end

-- web alLog: newest first, capped
function AL.Log(s, m)
	s.alLog = type(s.alLog) == "table" and s.alLog or {}
	table.insert(s.alLog, 1, "Auto-line: " .. m)
	while #s.alLog > AL.LOGN do
		table.remove(s.alLog)
	end
end
-- web alOnce: one message per problem until it clears; the table is capped (cleared when full)
function AL.Once(s, k, m)
	s.alMiss = type(s.alMiss) == "table" and s.alMiss or {}
	if s.alMiss[k] then
		return
	end
	local n = 0
	for _ in pairs(s.alMiss) do
		n += 1
	end
	if n >= AL.MISSN then
		s.alMiss = {}
	end
	s.alMiss[k] = m
	AL.Log(s, m)
end
local function unmiss(s, k)
	if type(s.alMiss) == "table" then
		s.alMiss[k] = nil
	end
end

-- web alGasRate: kL/h a gas station pumps (staffed 1, self-run where you live SELF_RATE, else 0)
function AL.GasRate(s, x)
	local R = mod("Retail")
	if x.k ~= "gasstation" or not R.SUP[x.k] then
		return 0
	end
	local op = 1
	if x.nostaff and not R.TENANT[x.k] then
		op = (not s.trip and mod("Travel").Loc(s) == x.city) and R.SELF_RATE or 0 -- web present(c)
	end
	return op > 0 and R.UseRate(x, Data.Cities[x.city]) * op or 0
end
local function unh(s, ci)
	return mod("Civil").Unh(s, ci)
end
-- web lxBlock: why freight from c to d can't run ("" = it can)
function AL.Block(s, c, d)
	for _, ci in ipairs({ c, d }) do
		if unh(s, ci) then
			return cname(ci) .. " is uninhabitable"
		end
	end
	local A, B = Data.Cities[c], Data.Cities[d]
	if A and B and A.country ~= B.country then
		for _, w in ipairs(s.wars or {}) do
			if (w.l or 0) >= 2 and ((w.a == A.country and w.b == B.country) or (w.a == B.country and w.b == A.country)) then
				return ("%s between %s and %s: no trade"):format(mod("War").L[w.l] or "Conflict", A.country, B.country)
			end
		end
		if mod("War").Lvl(s, B.country) >= 4 then
			return B.country .. " is at war: freight there is suspended"
		end
	end
	return ""
end
-- web alRates: units per hour each city's businesses use ({[ci] = {[g] = rate}}); land plots and factories draw their inputs from the
-- depot too, and output made in the same city nets the need. Uninhabitable cities have none.
function AL.Rates(s)
	local R, r = mod("Retail"), {}
	for _, x in ipairs(s.shops or {}) do
		local ci = x.city
		if Data.Cities[ci] and not unh(s, ci) then
			local need
			local U = R.USE[x.k]
			if U and Fleet.HasWh(s, ci) then
				need = r[ci] or {}
				for g, q in pairs(U) do
					need[g] = (need[g] or 0) + q * (x.level or 1)
				end
			end
			local f = AL.GasRate(s, x)
			if f > 0 then
				need = need or r[ci] or {}
				need.fuel = (need.fuel or 0) + f
			end
			if need then
				r[ci] = need
			end
		end
	end
	local E = mod("Economy")
	local function ha(b)
		return E.OutMul(b) * E.SiteMult(b, s)
	end
	for _, b in ipairs(s.biz or {}) do
		local op = b.size and E.OpByKey[b.op]
		if op and next(op.inputs) and Data.Cities[b.city] and not unh(s, b.city) then
			local h = ha(b)
			if h > 0 then
				local need = r[b.city] or {}
				r[b.city] = need
				for g, q in pairs(op.inputs) do
					need[g] = (need[g] or 0) + q * h
				end
			end
		end
	end
	for _, b in ipairs(s.biz or {}) do
		local op = b.size and E.OpByKey[b.op]
		if op and r[b.city] and not unh(s, b.city) then
			local h = ha(b)
			for g, q in pairs(op.outputs) do
				if (r[b.city][g] or 0) > 0 then
					r[b.city][g] = math.max(0, r[b.city][g] - q * h)
				end
			end
		end
	end
	return r
end
-- web alOnHand: depot stock (+ the gas stations' own stock for fuel)
function AL.OnHand(s, ci, g)
	local have = inv0(s, ci, g)
	if g == "fuel" then
		for _, x in ipairs(s.shops or {}) do
			if x.k == "gasstation" and x.city == ci then
				have += tonumber(x.stock) or 0
			end
		end
	end
	return have
end
-- web lxIncoming + alPlanned: cargo on the road (own vehicles and hired carriers) and fetch trips not loaded yet
function AL.Inbound(s, ci, g)
	local t = 0
	for _, v in ipairs(s.fleet or {}) do
		if v.arr and v.cargo and v.dest == ci and v.cargo.g == g then
			t += v.cargo.q or 0
		end
		local a = v.al
		-- a fetch still on its way to the source (not one redirected by hand)
		if type(a) == "table" and a.fx and a.st == "go" and not v.cargo and a.to == ci and a.g == g and (v.arr and v.dest == a.src or (not v.arr and v.city == a.src)) then
			t += a.q or 0
		end
	end
	for _, h in ipairs(s.hired or {}) do
		if type(h) == "table" and h.to == ci and h.g == g then
			t += tonumber(h.q) or 0
		end
	end
	return t
end
function AL.Have(s, ci, g)
	return AL.OnHand(s, ci, g) + AL.Inbound(s, ci, g)
end
-- web alTrips: Auto-line trips running for city ci and good g
function AL.Trips(s, ci, g)
	local n = 0
	for _, v in ipairs(s.fleet or {}) do
		local a = v.al
		if type(a) == "table" and a.to == ci and a.g == g then
			if a.fx then
				n += a.st ~= "back" and 1 or 0
			elseif v.arr and v.cargo then
				n += 1
			end
		end
	end
	return n
end
-- web alNextH: hours until the first vehicle bringing g reaches ci (math.huge when none is coming)
function AL.NextH(s, ci, g, now)
	local t = math.huge
	for _, v in ipairs(s.fleet or {}) do
		local a = v.al
		if v.arr then
			if v.cargo and v.dest == ci and v.cargo.g == g then
				t = math.min(t, v.arr)
			elseif type(a) == "table" and a.fx and a.st == "go" and not v.cargo and a.to == ci and a.g == g and Data.Cities[a.src] and v.dest == a.src then
				t = math.min(t, v.arr + Fleet.LegSec(v, a.src, ci, s))
			end
		end
	end
	return t == math.huge and math.huge or math.max(0, (t - now) / HOUR)
end
local function paused(s, ci, g)
	return type(s.alPause) == "table" and s.alPause[ck(ci) .. ":" .. g] == true
end
AL.Paused = paused
-- web alNeeds
function AL.Needs(s, R)
	local out = {}
	for ci, need in pairs(R) do
		for g, rate in pairs(need) do
			if rate > 0 and not paused(s, ci, g) then
				local have, trips = AL.Have(s, ci, g), AL.Trips(s, ci, g)
				local low = have < rate * AL.LOW
				if low or (trips > 0 and have < rate * AL.FILL) then
					table.insert(out, { ci = ci, g = g, rate = rate, want = rate * AL.FILL - have, have = have, trips = trips, low = low })
				end
			end
		end
	end
	table.sort(out, function(a, b) -- the emptiest line first (deterministic order)
		local ha, hb = a.have / a.rate, b.have / b.rate
		if ha ~= hb then
			return ha < hb
		end
		return a.ci == b.ci and a.g < b.g or a.ci < b.ci
	end)
	return out
end
-- web alMkt: goods Auto-line may buy (no government goods, no uranium)
function AL.Mkt(g)
	local G = Data.Goods[g]
	return G ~= nil and not G.gov and g ~= "uranium"
end
local function gasShops(s, ci)
	local out = {}
	for _, x in ipairs(s.shops or {}) do
		if x.k == "gasstation" and x.city == ci then
			table.insert(out, x)
		end
	end
	return out
end
-- web alLocal: unit price of buying in the needy city itself (fuel: as a manager restock, +10%; goods: the Buy button, +15%)
function AL.Local(s, ci, g)
	if g == "fuel" then
		local x = gasShops(s, ci)[1]
		local R = mod("Retail")
		if x then
			return R.UnitCost(x, Data.Cities[ci]) * R.AUTO_FEE
		end
	end
	return mod("Economy").BuyPrice(g, ci)
end
-- the market price of g in the needy city (web px), for alWorth
local function px(ci, g)
	local G = Data.Goods[g]
	return G and G.price * mod("Economy").CityF(g, Data.Cities[ci]) or 0
end
-- web alWorth: a trip's fuel (all legs) may cost no more than the load is worth in the needy city
function AL.TripWorth(fuel, q, ci, g)
	return fuel <= q * px(ci, g)
end

-- web alBuyLocal: buy up to `want` units of g in the needy city itself (no vehicle). Returns units bought (-1: could not).
function AL.BuyLocal(s, n, want, bridge)
	local ci, g = n.ci, n.g
	local mk = ck(ci) .. ":" .. g
	if not AL.Mkt(g) then
		return 0
	end
	local q = math.floor(math.min(want, n.rate * AL.FILL))
	if not (q >= 1) then
		return 0
	end
	local got, cost, short = 0, 0, false
	if g == "fuel" then
		local p = AL.Local(s, ci, "fuel")
		for _, x in ipairs(gasShops(s, ci)) do
			local r = AL.GasRate(s, x)
			if r > 0 and got < q then
				local qb = math.floor(math.min(q - got, r * AL.FILL - (tonumber(x.stock) or 0)))
				if qb >= 1 then
					if s.cash < qb * p then
						qb = math.floor(math.max(0, s.cash) / p)
						short = true
					end
					if qb < 1 then
						break
					end
					s.cash -= qb * p
					cost += qb * p
					got += qb
					x.stock = (tonumber(x.stock) or 0) + qb
				end
			end
		end
	else
		if not Fleet.HasWh(s, ci) then
			return 0
		end
		q = math.min(q, math.floor(Fleet.Room(s, ci) / Fleet.Tpu(g)))
		if not mod("HQ").Has(s, Data.Cities[ci]) then
			q = math.min(q, 10) -- bulk buying needs an HQ there (the Buy button rule)
		end
		if q < 1 then
			AL.Once(s, mk .. "$r", ("no depot room in %s to buy %s"):format(cname(ci), gname(g)))
			return -1
		end
		local p = mod("Economy").BuyPrice(g, ci)
		if s.cash < q * p then
			short = true
			q = math.floor(math.max(0, s.cash) / p)
		end
		if q >= 1 then
			s.cash -= q * p
			local inv = Fleet.Inv(s, ci)
			inv[g] = (inv[g] or 0) + q
			cost, got = q * p, q
		end
	end
	if got < 1 then
		AL.Once(s, mk .. "$b", ("not enough cash to buy %s in %s"):format(gname(g), cname(ci)))
		return -1
	end
	pcall(function()
		mod("Bazaar").Bought(s, g, cost) -- the weekly-event anti-farm ledger, as the Buy button
	end)
	if short then
		AL.Once(s, mk .. "$b", ("not enough cash to buy all the %s needed in %s"):format(gname(g), cname(ci)))
	else
		unmiss(s, mk .. "$b")
	end
	unmiss(s, mk .. "$r")
	AL.Log(s, bridge and ("bought %d %s in %s to bridge the gap until the next vehicle arrives"):format(got, gname(g), cname(ci)) or ("bought %d %s in %s itself (cheaper than a trip, or no trip possible)"):format(got, gname(g), cname(ci)))
	return got
end

local function spareOf(s, R)
	return function(w, g)
		return inv0(s, w, g) - ((R[w] or {})[g] or 0) * AL.FILL
	end
end
local function depots(s)
	local out = {}
	for k in pairs(s.wh or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] then
			table.insert(out, ci)
		end
	end
	table.sort(out)
	return out
end
local function km(a, b)
	return Fleet.Km(Data.Cities[a], Data.Cities[b])
end

-- PUSH: nearest other depot with spare goods and an idle vehicle parked there (web alTick push loop)
local function push(s, n, spare, lu, idle)
	local best
	for _, w in ipairs(depots(s)) do
		if w ~= n.ci and spare(w, n.g) >= 1 and idle.at[w] and AL.Block(s, w, n.ci) == "" then
			local d = km(w, n.ci)
			for _, v in ipairs(idle.at[w]) do
				if Fleet.Idle(v) and Fleet.CanGo(v, w, n.ci) then
					local q = math.max(1, math.floor(math.min(Fleet.CapU(v, n.g, s), spare(w, n.g), n.want)))
					local f = Fleet.Fuel(v, d, q * Fleet.Tpu(n.g), s, w, n.ci) + Fleet.Fuel(v, d, 0, s, n.ci, w) -- HQ.Ship as Fleet.Depart
					if AL.TripWorth(f, q, n.ci, n.g) and f / q < lu then
						if not best or d < best.d or (d == best.d and f / q < best.u) then
							best = { w = w, v = v, q = q, d = d, u = f / q }
						end
					end
				end
			end
		end
	end
	if not best then
		return nil
	end
	local v, w = best.v, best.w
	local ok = Fleet.Depart(s, v, n.ci, n.g, best.q)
	if not ok then
		return "fuel$"
	end
	local q = v.cargo and v.cargo.q or 0
	v.al = { home = w, to = n.ci, g = n.g }
	AL.Log(s, ("%s taking %d %s %s → %s"):format(vname(v), math.floor(q + 0.5), gname(n.g), cname(w), cname(n.ci)))
	return "", q
end

-- FETCH from your own stock in another city (web alFetch, own-stock sources)
local function fetch(s, n, spare, lu, IL)
	local N, g = n.ci, n.g
	local src = {}
	for _, w in ipairs(depots(s)) do
		if w ~= N and spare(w, g) >= 1 and AL.Block(s, w, N) == "" then
			table.insert(src, { w = w, km = km(w, N) })
		end
	end
	if #src == 0 then
		return "src"
	end
	local idle = {}
	for _, v in ipairs(IL.all) do
		if Fleet.Idle(v) then
			table.insert(idle, v)
		end
	end
	if #idle == 0 then
		return "veh"
	end
	table.sort(src, function(a, b)
		return a.km < b.km
	end)
	local poor, dear, loc = false, false, false
	local function plan(w, v)
		local H = v.city
		local q = math.max(1, math.floor(math.min(Fleet.CapU(v, g, s), n.want, spare(w, g))))
		local fuel = Fleet.Fuel(v, km(H, w), 0, s, H, w) + Fleet.Fuel(v, km(w, N), q * Fleet.Tpu(g), s, w, N) + (H ~= N and Fleet.Fuel(v, km(N, H), 0, s, N, H) or 0)
		return { w = w, v = v, H = H, q = q, fuel = fuel, u = fuel / q }
	end
	local function pick(w, vs)
		local okp
		local any = false
		for _, v in ipairs(vs) do
			local P = plan(w, v)
			any = true
			if AL.TripWorth(P.fuel, P.q, N, g) and (not okp or P.u < okp.u) then
				okp = P
			end
		end
		if any and not okp then
			dear = true
		end
		return okp
	end
	for _, sx in ipairs(src) do
		local w = sx.w
		local here = {}
		for _, v in ipairs(idle) do
			if v.city == N and Fleet.CanGo(v, N, w) and Fleet.CanGo(v, w, N) then
				table.insert(here, v)
			end
		end
		local P = pick(w, here)
		if not P then
			local far = {}
			for _, v in ipairs(idle) do
				if v.city ~= N and v.city ~= w and Fleet.CanGo(v, v.city, w) and Fleet.CanGo(v, w, N) and Fleet.CanGo(v, N, v.city) then
					table.insert(far, v)
				end
			end
			table.sort(far, function(a, b)
				return km(a.city, w) < km(b.city, w)
			end)
			while #far > 8 do
				table.remove(far)
			end
			P = pick(w, far)
		end
		if P and P.u >= lu then
			loc = true
		elseif P then
			if s.cash < P.fuel then
				poor = true
			elseif Fleet.Depart(s, P.v, w, nil) then
				P.v.al = { home = P.H, to = N, g = g, fx = 1, src = w, q = P.q, st = "go" }
				AL.Log(s, ("%s fetching %s from %s for %s"):format(vname(P.v), gname(g), cname(w), cname(N)))
				return "", P.q
			else
				poor = true
			end
		end
	end
	return poor and "cash" or loc and "local" or dear and "dear" or "veh"
end

-- vehicles already on an Auto-line trip: load at the source, drive home, or let go (web alTick first loop)
function AL.Step(s, spare)
	for _, v in ipairs(s.fleet or {}) do
		local a = v.al
		if type(a) == "table" and a.cu and not v.arr then
			mod("Deliv").Step(s, v, Fleet.NOW or os.time(), 0) -- web alTick: custom deliveries (Deliveries dashboard), on or off
		elseif a ~= nil and not v.arr then
			if type(a) ~= "table" or v.route or v.job or v.lco or v.ish or not Data.Cities[a.home] or not Data.Cities[a.to] then
				v.al = nil -- taken over manually, or a broken entry
			elseif v.cargo then
				-- waiting to unload: Fleet.Run handles it
			elseif a.fx then
				local w, N, H = a.src, a.to, a.home
				if not Data.Cities[w] then
					v.al = nil
				elseif a.st == "go" and v.city == w then
					local q = math.floor(math.min(tonumber(a.q) or 0, Fleet.CapU(v, a.g, s), math.max(0, spare(w, a.g))))
					local ok = q >= 1 and Fleet.Depart(s, v, N, a.g, q)
					if ok and v.cargo then
						a.st, a.q = "del", v.cargo.q
						unmiss(s, ck(N) .. ":" .. a.g .. "@" .. ck(w))
					else
						AL.Once(s, ck(N) .. ":" .. a.g .. "@" .. ck(w), q >= 1 and ("not enough cash for fuel to bring %s from %s to %s"):format(gname(a.g), cname(w), cname(N)) or ("%s ran out of spare %s"):format(cname(w), gname(a.g)))
						a.st = "back"
						if v.city == H or not Fleet.Depart(s, v, H, nil) then
							v.al = nil
						end
					end
				elseif v.city == H then
					v.al = nil
				elseif (a.st == "del" and v.city == N) or (a.st == "back") then
					a.st = "back"
					if not Fleet.Depart(s, v, H, nil) then
						v.al = nil
					end
				else
					v.al = nil
				end
			else
				if v.city == a.home then
					v.al = nil
				elseif v.city == a.to then
					if not Fleet.Depart(s, v, a.home, nil) then
						v.al = nil -- no cash for the drive home: it stays parked here
					end
				else
					v.al = nil
				end
			end
		end
	end
end

-- web alTick: send trips for every need (at most AL_PAR per city and good, AL.SENDN in all per tick), else buy locally
function AL.Run(s, now)
	now = now or os.time()
	local R = AL.Rates(s)
	local spare = spareOf(s, R)
	local Dv = mod("Deliv")
	for _, v in ipairs(s.fleet or {}) do -- web alTick: recalled vehicles drive home once parked
		if v.hm ~= nil and not v.arr and not v.al then
			Dv.Home(s, v)
		end
	end
	AL.Step(s, spare)
	pcall(Dv.Lines, s, now) -- repeating custom lines run whether Auto-line is on or off
	if not s.aline then
		local keep, cut = {}, false
		for _, x in ipairs(type(s.dvl) == "table" and s.dvl or {}) do
			if x.au then
				cut = true
			else
				table.insert(keep, x)
			end
		end
		if cut then
			s.dvl = keep -- Auto-line off: its standing lines stop (vehicles finish the leg and drive back)
		end
		return
	end
	pcall(Dv.Plan, s, R, now) -- web alPlan: standing lines
	local sends = 0
	-- idle vehicles, built once per tick (by city for push, all for fetch); each entry is re-checked with Fleet.Idle when used
	local idle = { all = {}, at = {} }
	for _, v in ipairs(s.fleet or {}) do
		if Fleet.Idle(v) and v.city then
			table.insert(idle.all, v)
			idle.at[v.city] = idle.at[v.city] or {}
			table.insert(idle.at[v.city], v)
		end
	end
	for _, n in ipairs(AL.Needs(s, R)) do
		local mk = ck(n.ci) .. ":" .. n.g
		local mkt = not AL.NOBUY and AL.Mkt(n.g)
		local lu = mkt and AL.Local(s, n.ci, n.g) or math.huge
		local min = math.max(1, n.rate * AL.MINH)
		local sent, r = 0, ""
		while n.trips < AL.PAR and sends < AL.SENDN and n.want >= ((sent > 0 or not n.low) and min or 1) do
			local why, q = push(s, n, spare, lu, idle)
			if why == nil then
				why, q = fetch(s, n, spare, lu, idle)
			end
			if why ~= "" then
				r = why
				break
			end
			n.want -= q or 0
			n.trips += 1
			sent += 1
			sends += 1
		end
		if sent > 0 then
			unmiss(s, mk)
			unmiss(s, mk .. "$")
		end
		local done = false
		if mkt and n.want >= 1 then
			if r == "local" or r == "dear" or r == "src" then
				done = AL.BuyLocal(s, n, n.want, false) ~= 0
			elseif r ~= "cash" and r ~= "fuel$" then
				local oh, eta = AL.OnHand(s, n.ci, n.g), AL.NextH(s, n.ci, n.g, now)
				if oh < n.rate * AL.CRIT and oh < n.rate * eta then
					done = AL.BuyLocal(s, n, n.rate * math.min(AL.LOW, eta + 1) - oh, true) ~= 0
				end
			end
		end
		if not done and sent == 0 and r ~= "" then
			local gn, cn = gname(n.g), cname(n.ci)
			if r == "fuel$" or r == "cash" then
				AL.Once(s, mk .. "$", ("not enough cash for fuel to restock %s in %s"):format(gn, cn))
			else
				AL.Once(s, mk, r == "src" and ("no depot of yours holds spare %s for %s"):format(gn, cn) or r == "dear" and ("fetching %s for %s would cost more in fuel than it is worth"):format(gn, cn) or r == "local" and ("%s is cheapest to buy in %s itself; no trip sent"):format(gn, cn) or ("no free vehicle can fetch %s for %s"):format(gn, cn))
			end
		end
	end
end

function AL.Tick(s, log, ctx)
	local busy = mod("Deliv").Busy(s)
	if busy then
		AL.Run(s, ctx and ctx.now or os.time())
	end
end

-- actions: toggle Auto-line, pause / resume one line. The server checks the city and good; nothing else comes from the client.
function AL.Act(s, ctx, a, ci, g)
	if a == "toggle" then
		s.aline = not s.aline and true or nil
		AL.Log(s, s.aline and "turned on" or "turned off (trips on the road finish and drive home)")
		return true, s.aline and "Auto-line on" or "Auto-line off"
	elseif a == "pause" then
		ci = tonumber(ci)
		if not (ci and Data.Cities[ci]) or type(g) ~= "string" or not Data.Goods[g] then
			return false, "Unknown line"
		end
		s.alPause = type(s.alPause) == "table" and s.alPause or {}
		local k = ck(ci) .. ":" .. g
		if s.alPause[k] then
			s.alPause[k] = nil
			return true, ("Line resumed: %s for %s"):format(gname(g), cname(ci))
		end
		local n = 0
		for _ in pairs(s.alPause) do
			n += 1
		end
		if n >= AL.PAUSEN then
			return false, "Too many paused lines"
		end
		s.alPause[k] = true
		return true, ("Line paused: %s for %s"):format(gname(g), cname(ci))
	end
	return false, "Unknown action"
end

-- phone app (web alHtml + the line list of the Deliveries dashboard)
function AL.UI(body, kit)
	local s, T = kit.state, kit.T
	local o = 0
	local function nx()
		o += 1
		return o
	end
	local run, fx, back = 0, 0, 0
	for _, v in ipairs(s.fleet or {}) do
		local a = v.al
		if type(a) == "table" then
			if a.fx then
				if a.st == "back" then
					back += 1
				else
					fx += 1
				end
			elseif v.arr and v.cargo then
				run += 1
			elseif v.arr then
				back += 1
			end
		end
	end
	local r = kit.row(body, nx())
	kit.text(r, "Auto-line " .. (s.aline and "<font color=\"#4ade80\">ON</font>" or "<font color=\"#94a3b8\">OFF</font>"), 14, T.ink, kit.BOLD, 1)
	kit.text(r, ((s.aline or run + fx + back > 0) and ("%d deliver%s running · %d fetch trip%s%s. "):format(run, run == 1 and "y" or "ies", fx, fx == 1 and "" or "s", back > 0 and (" · %d returning"):format(back) or "") or "") .. ("Keeps depot-supplied businesses and gas stations above %d h of supply. A depot with spare goods and a free vehicle sends a load; otherwise a free vehicle (one in the city first) fetches them from your nearest stock. Several trips run at once (up to %d per city and good) until %d h is covered. It never buys at the market. Land plots and factories draw their inputs too. It switches off when you leave the game. Normal fuel costs apply."):format(AL.LOW, AL.PAR, AL.FILL), 12, T.muted, kit.SANS, 2)
	kit.pill(kit.buttons(r, 3), s.aline and "Turn off" or "Turn on", s.aline and "ghost" or "solid", function()
		kit.act("more", AL.KEY, "toggle")
	end)
	local R = AL.Rates(s)
	local lines = {}
	for ci, need in pairs(R) do
		for g, rate in pairs(need) do
			if rate > 0 then
				table.insert(lines, { ci = ci, g = g, rate = rate })
			end
		end
	end
	table.sort(lines, function(a, b)
		return a.ci == b.ci and a.g < b.g or a.ci < b.ci
	end)
	if kit.go then
		-- web alHtml "Deliveries dashboard" row (dvopen): every trip, line pause and custom deliveries
		local dr = kit.row(body, nx())
		kit.text(dr, "Deliveries dashboard", 13, T.ink, kit.BOLD, 1)
		kit.text(dr, "Every delivery on the road with live ETAs: recall, edit or cancel trips, pause Auto-line lines and create custom (repeating) deliveries.", 12, T.muted, kit.SANS, 2)
		kit.pill(kit.buttons(dr, 3), "Dashboard", "solid", function()
			kit.go("desk:deliv")
		end)
	end
	kit.section(body, "Lines", nx())
	if #lines == 0 then
		kit.text(body, "No lines yet: shops that draw goods from a depot (with a depot in their city) and gas stations get one each.", 12, T.muted, kit.SANS, nx())
	end
	for _, l in ipairs(lines) do
		local h = AL.Have(s, l.ci, l.g) / l.rate
		local p = paused(s, l.ci, l.g)
		local lr = kit.row(body, nx())
		kit.text(lr, ("%s → %s"):format(Data.Goods[l.g] and Data.Goods[l.g].name or l.g, cname(l.ci)), 13, T.ink, kit.BOLD, 1)
		kit.text(lr, ("%.1f/h · %s h covered · %d trip%s%s"):format(l.rate, h >= 99 and "99+" or ("%.1f"):format(h), AL.Trips(s, l.ci, l.g), AL.Trips(s, l.ci, l.g) == 1 and "" or "s", p and " · <font color=\"#f87171\">paused</font>" or ""), 12, h < AL.LOW and T.bad or T.muted, kit.SANS, 2)
		kit.pill(kit.buttons(lr, 3), p and "Resume" or "Pause", p and "solid" or "ghost", function()
			kit.act("more", AL.KEY, "pause", l.ci, l.g)
		end)
	end
	kit.section(body, "Log", nx())
	local log = type(s.alLog) == "table" and s.alLog or {}
	local t = {}
	for i = 1, math.min(12, #log) do
		t[i] = tostring(log[i])
	end
	kit.text(body, #t > 0 and table.concat(t, "\n") or "Nothing yet.", 12, T.muted, kit.SANS, nx())
end

return AL

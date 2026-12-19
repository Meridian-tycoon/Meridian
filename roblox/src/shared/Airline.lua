-- Airline (web index.html ALP/AXU/AHU/ALC, AIR(), airEst, airTick, axPlaneBuy, axRouteOpen, axAct). s.air = {pl, rt, up, hub, hh, log, nid, legs, pax, tons, rev, cost, late}.
-- A game day is one real hour, so web DAYMS = 3600 s. Hubs are cities where you own an Airline shop; any size 2+ city has an airport.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))

local A = {}
local DAY = 3600
A.ORD = { "tp", "rj", "nb", "wb", "fr" }
A.P = {
	tp = { n = "Turboprop", m = "Twin turboprop", seats = 70, cargo = 0, rng = 1500, spd = 500, cost = 2500000, burn = 4, fee = 600 },
	rj = { n = "Regional jet", m = "Regional jet", seats = 88, cargo = 0, rng = 3700, spd = 820, cost = 6000000, burn = 6, fee = 900 },
	nb = { n = "Narrowbody", m = "Single aisle", seats = 180, cargo = 0, rng = 6300, spd = 840, cost = 14000000, burn = 9, fee = 1500 },
	wb = { n = "Widebody", m = "Twin aisle", seats = 330, cargo = 0, rng = 14000, spd = 900, cost = 38000000, burn = 14, fee = 3000 },
	fr = { n = "Freighter", m = "Cargo jet", seats = 0, cargo = 100, rng = 9000, spd = 890, cost = 30000000, burn = 20, fee = 2500 },
}
A.UORD = { "lounge", "loyal", "hedge", "mro" }
A.U = {
	lounge = { n = "Airport lounges", d = "+4% load factor on every route per level.", base = 3000000, g = 1.8, max = 5 },
	loyal = { n = "Loyalty programme", d = "+3% fares per level.", base = 4000000, g = 1.8, max = 5 },
	hedge = { n = "Fuel hedging", d = "−6% fuel costs per level.", base = 5000000, g = 1.8, max = 5 },
	mro = { n = "Maintenance base", d = "Fewer delays: −2 points of delay chance per level (base 8%).", base = 2500000, g = 1.9, max = 3 },
}
A.HORD = { "gates", "crew" }
A.HU = {
	gates = { n = "Extra gates", d = "+3 planes can be based at this hub.", base = 1500000, g = 1.7, max = 5 },
	crew = { n = "Crew & ground staff", d = "Turnarounds 15% faster and +2% load factor per level.", base = 1000000, g = 1.8, max = 3 },
}
A.C = { rtFee = 200000, turn = 75, sell = 0.6, hist = 24, log = 40 }

function A.S(s)
	local a = s.air
	if type(a) ~= "table" then
		a = {}
		s.air = a
	end
	a.pl, a.rt, a.up, a.hub, a.hh, a.log = a.pl or {}, a.rt or {}, a.up or {}, a.hub or {}, a.hh or {}, a.log or {}
	for _, k in ipairs({ "nid", "legs", "pax", "tons", "rev", "cost", "late" }) do
		a[k] = tonumber(a[k]) or 0
	end
	return a
end
local function lv(s, k)
	return A.S(s).up[k] or 0
end
A.Lv = lv
function A.HB(s, ci)
	local h = A.S(s).hub
	local k = tostring(ci)
	h[k] = h[k] or {}
	for u in pairs(A.HU) do
		h[k][u] = h[k][u] or 0
	end
	return h[k]
end
function A.UCost(s, k)
	return math.floor(A.U[k].base * A.U[k].g ^ lv(s, k) + 0.5)
end
function A.HCost(s, ci, k)
	return math.floor(A.HU[k].base * A.HU[k].g ^ A.HB(s, ci)[k] + 0.5)
end
local function ownLv(s, ci, key)
	local l = 0
	for _, x in ipairs(s.shops or {}) do
		if x.k == key and x.city == ci then
			l = math.max(l, x.level or 1)
		end
	end
	return l
end
function A.IsHub(s, ci)
	return ownLv(s, ci, "airline") > 0
end
function A.OwnAp(s, ci)
	return ownLv(s, ci, "airport") > 0
end
function A.HasAirport(c)
	return (c.size or 1) >= 2
end
function A.Hubs(s)
	local h = {}
	for ci in ipairs(Data.Cities) do
		if A.IsHub(s, ci) then
			table.insert(h, ci)
		end
	end
	return h
end
function A.Gates(s, ci)
	return 4 + 2 * (math.max(1, ownLv(s, ci, "airline")) - 1) + 3 * A.HB(s, ci).gates
end
function A.Based(s, ci)
	local n = 0
	for _, p in ipairs(A.S(s).pl) do
		if p.hub == ci then
			n += 1
		end
	end
	return n
end
function A.Rt(s, id)
	for _, r in ipairs(A.S(s).rt) do
		if r.id == id then
			return r
		end
	end
end
function A.Price(s, k)
	local n = 0
	for _, p in ipairs(A.S(s).pl) do
		if p.k == k then
			n += 1
		end
	end
	return math.floor(A.P[k].cost * (1 + 0.02 * math.min(30, n)) + 0.5)
end
function A.Km(r)
	return Fleet.Km(Data.Cities[r.a], Data.Cities[r.b])
end
-- one leg's economics for plane type k on route r (web airEst); sec = leg time in real seconds
function A.Est(s, k, r, dir)
	local P, Ca, Cb = A.P[k], Data.Cities[r.a], Data.Cities[r.b]
	local km = Fleet.Km(Ca, Cb)
	local from, to = dir == 1 and r.b or r.a, dir == 1 and r.a or r.b
	local hb, alv = A.HB(s, r.a), math.max(1, ownLv(s, r.a, "airline"))
	local same = 0
	for _, p in ipairs(A.S(s).pl) do
		if p.r == r.id then
			same += 1
		end
	end
	same = math.max(1, same)
	local lf = (0.38 + 0.045 * ((Ca.size or 1) + (Cb.size or 1))) * (1 + 0.04 * lv(s, "lounge") + 0.02 * hb.crew + ((A.OwnAp(s, r.a) or A.OwnAp(s, r.b)) and 0.05 or 0))
	lf = lf * r.p ^ -1.3 / (1 + 0.12 * math.max(0, same - 1))
	lf = math.clamp(lf, 0.15, 0.98)
	local fare = (50 + 0.14 * km) * r.p * (1 + 0.03 * lv(s, "loyal")) * (1 + 0.05 * (alv - 1))
	local pax = math.floor(P.seats * lf + 0.5)
	local tons = P.cargo > 0 and math.floor(P.cargo * math.min(0.95, lf + 0.05) + 0.5) or 0
	local rev = pax * fare + tons * 0.5 * km * r.p
	-- web airEst 12234: an Airline head cuts fuel 20% (Staff.AirK, grows with level, never below 10%)
	local fuel = P.burn * km * (1 - 0.06 * lv(s, "hedge")) * require(script.Parent:WaitForChild("Staff")).AirK(s)
	local fees = (A.OwnAp(s, to) and 0 or P.fee) + (A.OwnAp(s, from) and 0 or P.fee) * 0.5
	local sec = km / P.spd * DAY / 24 + A.C.turn * (1 - 0.15 * hb.crew)
	return { km = km, lf = lf, pax = pax, tons = tons, fare = fare, rev = rev, cost = fuel + fees, fuel = fuel, fees = fees, net = rev - fuel - fees, sec = sec }
end
-- plane types that can fly this route
function A.Fits(r)
	local km, ks = A.Km(r), {}
	for _, k in ipairs(A.ORD) do
		if A.P[k].rng >= km then
			table.insert(ks, k)
		end
	end
	return ks
end
local function hrRow(a, t)
	local h = math.floor(t / DAY)
	if a.hh[1] and a.hh[1].h == h then
		return a.hh[1]
	end
	local e = { h = h, rev = 0, cost = 0, pax = 0, legs = 0 }
	table.insert(a.hh, 1, e)
	table.sort(a.hh, function(x, y)
		return x.h > y.h
	end)
	while #a.hh > A.C.hist do
		table.remove(a.hh)
	end
	for _, x in ipairs(a.hh) do
		if x.h == h then
			return x
		end
	end
	return e
end
-- web airTick: fly every assigned plane's legs; returns cash earned
function A.Tick(s, isDev)
	local a = A.S(s)
	if #a.pl == 0 then
		return 0
	end
	local now, got = os.time(), 0
	for _, p in ipairs(a.pl) do
		local r = p.r and A.Rt(s, p.r)
		if not r or not A.IsHub(s, p.hub) or r.a ~= p.hub then
			p.nx = 0
		elseif not p.nx or p.nx == 0 then
			p.dep = now
			p.nx = now + A.Est(s, p.k, r, p.dir or 0).sec
		else
			if now - p.nx > 2 * DAY then
				p.nx = now - 2 * DAY
			end
			local i = 0
			while p.nx <= now and i < 300 do
				i += 1
				local e = A.Est(s, p.k, r, p.dir or 0)
				local late = math.random() < math.max(0.01, 0.08 - 0.02 * lv(s, "mro"))
				local net, rev = e.net * (late and 0.95 or 1), e.rev * (late and 0.95 or 1)
				if isDev and net < 0 then
					net = 0
				end
				s.cash += net
				got += net
				local St = require(script.Parent:WaitForChild("Staff"))
				local fp = St.P and St.Sav and St.P(s, "air") or 0
				if fp > 0 then -- web ofSav("air", e.fuel / (1 - 0.2 fp) x 0.2 fp) = fuel / k x (1 - k); k = St.AirK (floored at 0.1, so
					-- the saving is what the floored cut really saved, never more than the fuel at full price)
					local k = St.AirK and St.AirK(s) or math.max(0.1, 1 - 0.2 * fp)
					St.Sav(s, "air", e.fuel / k * (1 - k), now)
				end
				a.legs += 1
				a.pax += e.pax
				a.tons += e.tons
				a.rev += rev
				a.cost += rev - net
				if late then
					a.late += 1
				end
				local hr = hrRow(a, p.nx)
				hr.rev += rev
				hr.cost += rev - net
				hr.pax += e.pax
				hr.legs += 1
				local f, t = p.dir == 1 and r.b or r.a, p.dir == 1 and r.a or r.b
				table.insert(a.log, 1, { t = p.nx, f = f, to = t, k = p.k, pax = e.pax, tons = e.tons, net = math.floor(net + 0.5), late = late and 1 or 0 })
				p.dir = p.dir == 1 and 0 or 1
				p.dep = p.nx
				p.nx += e.sec * (late and 1.3 or 1)
			end
		end
	end
	while #a.log > A.C.log do
		table.remove(a.log)
	end
	return got
end
-- last two game days (web airDay)
function A.Day(s)
	local a, c = A.S(s), math.floor(os.time() / DAY)
	local o = { rev = 0, cost = 0, pax = 0, legs = 0 }
	for _, e in ipairs(a.hh) do
		if e.h == c or e.h == c - 1 then
			o.rev += e.rev
			o.cost += e.cost
			o.pax += e.pax
			o.legs += e.legs
		end
	end
	o.net = o.rev - o.cost
	return o
end
function A.FleetVal(s)
	local v = 0
	for _, p in ipairs(A.S(s).pl) do
		v += A.P[p.k].cost * A.C.sell
	end
	return v
end

-- server actions (web axAct): buy k hub | sell id | ropen a b | rclose id | fare id d | up k | hup ci k | assign id rid
function A.Act(s, act, x, y)
	local a = A.S(s)
	if act == "buy" then
		local k, hub = x, tonumber(y)
		if not A.P[k] or not hub or not A.IsHub(s, hub) then
			return false, "Buy an Airline in that city first"
		end
		if A.Based(s, hub) >= A.Gates(s, hub) then
			return false, "That hub has no free gates"
		end
		local pr = A.Price(s, k)
		if s.cash < pr then
			return false, ("A %s costs $%s"):format(A.P[k].n:lower(), pr)
		end
		s.cash -= pr
		a.nid += 1
		table.insert(a.pl, { id = a.nid, k = k, hub = hub, nx = 0, dir = 0 })
		return true, ("Bought a %s for %s. Put it on a route."):format(A.P[k].n:lower(), Data.Cities[hub].name)
	elseif act == "sell" then
		for i, p in ipairs(a.pl) do
			if p.id == x then
				table.remove(a.pl, i)
				local v = A.P[p.k].cost * A.C.sell
				s.cash += v
				return true, ("Sold %s #%d"):format(A.P[p.k].n, p.id)
			end
		end
		return false, "No such plane"
	elseif act == "ropen" then
		local h, b = tonumber(x), tonumber(y)
		if not (h and b and A.IsHub(s, h) and Data.Cities[b] and A.HasAirport(Data.Cities[b]) and h ~= b) then
			return false, "Pick a hub and an airport city"
		end
		for _, r in ipairs(a.rt) do
			if r.a == h and r.b == b then
				return false, "You already fly that route"
			end
		end
		if #A.Fits({ a = h, b = b }) == 0 then
			return false, "Too far for any plane"
		end
		if s.cash < A.C.rtFee then
			return false, "Landing rights cost $200,000"
		end
		s.cash -= A.C.rtFee
		a.nid += 1
		table.insert(a.rt, { id = a.nid, a = h, b = b, p = 1 })
		return true, ("Route %s ⇄ %s opened. Assign planes on the Fleet tab."):format(Data.Cities[h].name, Data.Cities[b].name)
	elseif act == "rclose" then
		local keep = {}
		for _, r in ipairs(a.rt) do
			if r.id ~= x then
				table.insert(keep, r)
			end
		end
		a.rt = keep
		for _, p in ipairs(a.pl) do
			if p.r == x then
				p.r, p.nx = nil, 0
			end
		end
		return true, "Route closed; its planes are idle."
	elseif act == "fare" then
		local r = A.Rt(s, x)
		if not r or type(y) ~= "number" then
			return false, "No such route"
		end
		r.p = math.floor(math.clamp(r.p + 0.1 * math.sign(y), 0.6, 1.6) * 10 + 0.5) / 10
		return true, ("Fares ×%.1f"):format(r.p)
	elseif act == "up" and A.U[x] then
		local cs = A.UCost(s, x)
		if lv(s, x) >= A.U[x].max then
			return false, "Maxed"
		end
		if s.cash < cs then
			return false, "Not enough cash"
		end
		s.cash -= cs
		a.up[x] = lv(s, x) + 1
		return true, ("%s: level %d"):format(A.U[x].n, a.up[x])
	elseif act == "hup" and A.HU[y] then
		local ci = tonumber(x)
		if not ci or not A.IsHub(s, ci) then
			return false, "Not your hub"
		end
		local h, cs = A.HB(s, ci), A.HCost(s, ci, y)
		if h[y] >= A.HU[y].max then
			return false, "Maxed"
		end
		if s.cash < cs then
			return false, "Not enough cash"
		end
		s.cash -= cs
		h[y] += 1
		return true, ("%s: %s level %d"):format(A.HU[y].n, Data.Cities[ci].name, h[y])
	elseif act == "assign" then
		for _, p in ipairs(a.pl) do
			if p.id == x then
				local r = y and A.Rt(s, y)
				p.r = (r and r.a == p.hub) and r.id or nil
				p.nx, p.dir = 0, 0
				return true, p.r and "Plane assigned" or "Plane idle"
			end
		end
		return false, "No such plane"
	end
	return false, "Unknown action"
end
return A

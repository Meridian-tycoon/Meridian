-- Offshore oil rigs (web RIGCFG, rigs, rigDay, rigCapU, rigTick, rigTk*, rigShip, rigSell, rigPermit, rigPlace, rigUp, rigAssets,
-- FXCFG fxTick/fxDeliver export contracts, SCCFG scTick/scSign/scDevDone supply contracts).
-- One web game day (DAYMS) = 1 real hour. Rigs drill crude and refine part of it into fuel on board; output stays on the rig
-- (up to 7 days) until a tanker ships it to one of your depots, you sell it to the market, or a company contract takes it.
-- The online player fuel market (Firestore fuelsell/fuelord) is in Shared/PMarket.lua (kind "fu"). Rig sales and export deliveries score in the
-- Oil Shock weekly event (web wevAdd("oil"), R.EvSale -> Bazaar.Sale, net of market fuel buys). Not ported: the map helicopter/supply-ship animation.
-- s.rigs = {{id, lat, lon, lv, t, at, st={oil,fuel}, n, tk={{id,k,back}}, sh={{g,q,to,arr,tk}}}}
-- s.rigPmt = {ok, next}; s.fx = {of, next, done, cid, so, sc, snext}
-- Outside Roblox (roblox/tools/test_pmarket.luau) only GameData loads; Fleet, Retail and MapImage are Roblox-only (used in functions)
local Shared = script and script.Parent
local Data = Shared and require(Shared:WaitForChild("GameData")) or require("./GameData")
local Fleet = Shared and require(Shared:WaitForChild("Fleet"))
local Retail = Shared and require(Shared:WaitForChild("Retail"))
local MapImage = Shared and require(Shared:WaitForChild("MapImage"))

local R = {}
local DAY = 3600
R.C = {
	max = 10,
	fuelX = 2,
	lv = {
		{ n = "Exploration rig", cost = 400e6, val = 2e6, bbl = 20000, ref = 0.4 },
		{ n = "Production platform", cost = 900e6, val = 6e6, bbl = 60000, ref = 0.55 },
		{ n = "Deepwater platform", cost = 2e9, val = 16e6, bbl = 150000, ref = 0.7 },
		{ n = "Mega platform", cost = 5e9, val = 40e6, bbl = 350000, ref = 0.85 },
		{ n = "Floating refinery complex", cost = 12e9, val = 100e6, bbl = 800000, ref = 1 },
	},
	store = 7,
	asset = 0.7,
	tk = {
		coastal = { n = "Coastal tanker", cap = 20000, cost = 15e6, spd = 1 },
		aframax = { n = "Aframax tanker", cap = 100000, cost = 60e6, spd = 1.1 },
		suezmax = { n = "Suezmax tanker", cap = 160000, cost = 95e6, spd = 1.2 },
		vlcc = { n = "VLCC supertanker", cap = 300000, cost = 150e6, spd = 1.35 },
		ulcc = { n = "ULCC supertanker", cap = 500000, cost = 250e6, spd = 1.5 },
	},
	sell = 0.9,
	permit = { fee = 25e6, p = 0.51, wait = 6 },
}
R.TK = { "coastal", "aframax", "suezmax", "vlcc", "ulcc" }
R.FXC = { max = 4, every = 6, expMin = 2, expMax = 4, premMin = 1.05, premMax = 1.35, qMin = 0.2, qMax = 0.8 }
R.SC = {
	offers = 2,
	act = 3,
	every = 8,
	terms = { { 3, "Short term · 3 days", 1.2 }, { 7, "Weekly · 7 days", 1.15 }, { 30, "Monthly · 30 days", 1.1 } },
	qMin = 0.5,
	qMax = 1,
	pen = 0.5,
	strikes = 3,
	breakDays = 3,
}

local function money(n)
	n = math.floor(n or 0)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" } }) do
		if math.abs(n) >= u[1] then
			return ("$%.2f%s"):format(n / u[1], u[2])
		end
	end
	return "$" .. n
end
local function num(n)
	local out = tostring(math.floor(n + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return out
end
local function rnd(a, b)
	return a + math.random() * (b - a)
end
function R.Dur(sec)
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then
		return ("%dh %dm"):format(sec // 3600, (sec % 3600) // 60)
	elseif sec >= 60 then
		return ("%dm %ds"):format(sec // 60, sec % 60)
	end
	return sec .. "s"
end
R.Money, R.Num = money, num

-- Ocean test from the 2048x1024 globe map (0 ocean, 1 land, 2 border), like the web's wtLand(ll)===null.
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64I = {}
for i = 1, 64 do
	B64I[B64:byte(i)] = i - 1
end
function R.IsSea(lat, lon)
	-- size follows the generated map (rows = height, width = 2 x height), whatever its resolution
	local H = #MapImage
	local y = math.clamp(math.floor((90 - lat) / 180 * H), 0, H - 1)
	local x = math.floor(((lon + 180) % 360) / 360 * (H * 2))
	local line = MapImage[y + 1]
	if not line then
		return false
	end
	local pos = 0
	for i = 1, #line - 1, 2 do
		local v = B64I[line:byte(i)] * 64 + B64I[line:byte(i + 1)]
		local col, len = v // 1024, v % 1024
		if x < pos + len then
			return col == 0
		end
		pos += len
	end
	return false
end
-- nearest open-ocean spot to a city: rings out up to ~8 degrees, the spot must have sea all around it
function R.SpotNear(ci)
	local c = Data.Cities[ci]
	if not c then
		return nil
	end
	for r = 0.6, 8, 0.4 do
		for a = 0, 345, 15 do
			local lat = c.lat + r * math.sin(math.rad(a))
			local lon = c.lon + r * math.cos(math.rad(a)) / math.max(0.3, math.cos(math.rad(c.lat)))
			if R.IsSea(lat, lon) and R.IsSea(lat + 0.3, lon) and R.IsSea(lat - 0.3, lon) and R.IsSea(lat, lon + 0.3) and R.IsSea(lat, lon - 0.3) then
				return lat, lon
			end
		end
	end
	return nil
end

function R.List(s)
	if type(s.rigs) ~= "table" then
		s.rigs = {}
	end
	local out = {}
	for _, r in ipairs(s.rigs) do
		if type(r) == "table" and tonumber(r.lat) and tonumber(r.lon) and (r.lv or 0) >= 1 then
			table.insert(out, r)
		end
	end
	return out
end
function R.Find(s, id)
	for _, r in ipairs(R.List(s)) do
		if r.id == tonumber(id) then
			return r
		end
	end
	return nil
end
function R.Lv(r)
	return R.C.lv[math.clamp(math.floor(r.lv or 1), 1, 5)]
end
function R.Px(g)
	local G = Data.Goods[g]
	return (G and G.price) or (g == "oil" and 25 or 45)
end
function R.Val(r)
	return R.Lv(r).val * R.C.fuelX
end
-- units made per game day (1 real hour)
-- web rigDay 8108: an Energy head pumps 10% more (Staff.NrgK, at most +20%); s is optional (no head without it)
local function nrgK(s)
	if not (s and Shared) then
		return 1
	end
	return require(Shared:WaitForChild("Staff")).NrgK(s)
end
function R.Day(r, s)
	local L = R.Lv(r)
	local m = nrgK(s)
	return { oil = m * L.val * (1 - L.ref) / R.Px("oil"), fuel = m * L.val * L.ref / R.Px("fuel") * R.C.fuelX }
end
function R.CapU(r, s)
	local d = R.Day(r, s)
	return { oil = d.oil * R.C.store, fuel = (d.fuel + d.oil * R.Px("oil") / R.Px("fuel") * R.C.fuelX) * R.C.store }
end
-- web oil-rigs.js full(r): how full the rig's storage is, in whole percent
function R.Full(r, s)
	local cp, st = R.CapU(r, s), type(r.st) == "table" and r.st or nil
	if not st then
		return 0
	end
	return math.floor(math.min(1, ((tonumber(st.oil) or 0) + (tonumber(st.fuel) or 0)) / math.max(1, cp.oil + cp.fuel)) * 100 + 0.5)
end
function R.Tk(r)
	if type(r.tk) ~= "table" then
		r.tk = {}
	end
	local keep = {}
	for _, t in ipairs(r.tk) do
		if type(t) == "table" and R.C.tk[t.k] then
			table.insert(keep, t)
		end
	end
	r.tk = keep
	return keep
end
function R.TkFree(r, now)
	local f = {}
	for _, t in ipairs(R.Tk(r)) do
		if not ((t.back or 0) > now) then
			table.insert(f, t)
		end
	end
	table.sort(f, function(a, b)
		return R.C.tk[a.k].cap > R.C.tk[b.k].cap
	end)
	return f
end
function R.Hub(r)
	local best, bd = nil, math.huge
	for i, c in ipairs(Data.Cities) do
		local d = Fleet.Km(r, c)
		if d < bd then
			best, bd = i, d
		end
	end
	return best, bd
end

-- fuel held in escrow by my open player fuel listings (Shared/PMarket.lua s.pmk.esc, kind "fu"): it left the rigs but comes back
-- on a cancel, an expiry or an unsold rest, so it keeps its room on the rigs (Roblox only: web keeps listed fuel on the rig)
function R.Esc(s)
	local e = 0
	local esc = type(s.pmk) == "table" and type(s.pmk.esc) == "table" and s.pmk.esc or {}
	for _, x in pairs(esc) do
		if type(x) == "table" and x.k == "fu" then
			local q = tonumber(x.q) or 0
			if q == q and q > 0 and q < math.huge then
				e += q
			end
		end
	end
	return e
end
-- total fuel room on my rigs (rigCapU summed)
function R.Room(s)
	local t = 0
	for _, r in ipairs(R.List(s)) do
		t += R.CapU(r, s).fuel
	end
	return t
end
-- escrowed fuel handed back (PMarket ctx.back): onto the rigs in order, never above a rig's room; returns what didn't fit
function R.Back(s, q)
	local left = math.max(0, tonumber(q) or 0)
	for _, r in ipairs(R.List(s)) do
		if left <= 0 then
			break
		end
		r.st = r.st or { oil = 0, fuel = 0 }
		local add = math.max(0, math.min(left, R.CapU(r, s).fuel - (r.st.fuel or 0)))
		r.st.fuel = (r.st.fuel or 0) + add
		left -= add
	end
	return math.max(0, left)
end

-- production and tanker arrivals (rigTick). Refining stops once the rigs' fuel plus my escrowed listing (R.Esc) fills their room,
-- so a listing handed back always fits; fuel already on board is never cut below what it is (only a rig's own room caps it)
function R.Tick(s, log, now)
	now = now or os.time()
	local free = R.Room(s) - R.Esc(s)
	for _, r in ipairs(R.List(s)) do
		-- a rig over its room (its level's room shrank, or the fuel price moved) only takes up its room: what it holds above that
		-- is clipped to the room below, so it must not count against the other rigs' room
		free -= math.max(0, math.min(r.st and r.st.fuel or 0, R.CapU(r, s).fuel))
	end
	for _, r in ipairs(R.List(s)) do
		r.st = r.st or { oil = 0, fuel = 0 }
		if not ((r.at or 0) > 0) then
			r.at = r.t or now
		end
		local dt = math.max(0, now - r.at) / DAY
		r.at = now
		local d, cp = R.Day(r, s), R.CapU(r, s)
		local cv = R.Px("oil") / R.Px("fuel") * R.C.fuelX
		local rate = math.max(d.oil, d.fuel / R.C.fuelX * R.Px("fuel") / R.Px("oil"))
		local n = dt > 0 and math.min(2000, math.ceil(dt * 48)) or 0
		local st = n > 0 and dt / n or 0
		local oil, fuel = r.st.oil or 0, r.st.fuel or 0
		local f0 = fuel
		-- this rig's fuel may grow to its room, less the escrow share still unfilled across all rigs (free)
		local top = math.max(fuel, math.min(cp.fuel, fuel + math.max(0, free)))
		for _ = 1, n do
			oil += d.oil * st
			fuel = math.max(fuel, math.min(top, fuel + d.fuel * st))
			local q = math.max(0, math.min(oil, rate * st, (top - fuel) / cv))
			oil -= q
			fuel += q * cv
			oil = math.min(cp.oil, oil)
		end
		r.st.oil, r.st.fuel = math.min(cp.oil, oil), math.min(cp.fuel, fuel)
		free -= math.max(0, r.st.fuel - math.max(0, f0))
		if type(r.sh) == "table" and #r.sh > 0 then
			local keep = {}
			for _, x in ipairs(r.sh) do
				if x.arr <= now then
					local c = Data.Cities[x.to]
					if c then
						Fleet.EnsureWh(s, x.to)
						local v = Fleet.Inv(s, x.to)
						v[x.g] = (v[x.g] or 0) + x.q
						if log then
							table.insert(log, ("🚢 %s %s from %s arrived in %s"):format(num(x.q), string.lower(Data.Goods[x.g] and Data.Goods[x.g].name or x.g), r.n, c.name))
						end
					end
				else
					table.insert(keep, x)
				end
			end
			r.sh = keep
		end
	end
end
function R.Assets(s)
	local a = 0
	for _, r in ipairs(R.List(s)) do
		for l = 1, r.lv do
			a += R.C.lv[l].cost * R.C.asset
		end
	end
	return a
end
function R.Fuel(s)
	local f = 0
	for _, r in ipairs(R.List(s)) do
		f += math.max(0, r.st and r.st.fuel or 0)
	end
	return f
end
function R.Take(s, q)
	local left = q
	for _, r in ipairs(R.List(s)) do
		if r.st then
			local t = math.min(left, r.st.fuel or 0)
			r.st.fuel -= t
			left -= t
			if left <= 0 then
				break
			end
		end
	end
	return q - left
end
function R.FuelDay(s)
	local f = 0
	for _, r in ipairs(R.List(s)) do
		local d = R.Day(r, s)
		f += d.fuel + d.oil * R.Px("oil") / R.Px("fuel") * R.C.fuelX
	end
	return f
end
-- value of a day's output while there is room on board (web income list "Oil rigs (stored on board until sold)")
function R.StoreHr(s)
	local v = 0
	for _, r in ipairs(R.List(s)) do
		local d, cp, st = R.Day(r, s), R.CapU(r, s), r.st or {}
		if not ((st.fuel or 0) >= cp.fuel - 1e-6 and (st.oil or 0) >= cp.oil - 1e-6) then
			v += d.oil * R.Px("oil") + d.fuel * R.Px("fuel") * R.C.sell
		end
	end
	return v
end

-- Oil Rush weekly event (web wevAdd("oil", v) in rigSell and fxDeliver): rig fuel sold scores, net of what you paid on the
-- market for fuel this week and last (Bazaar.Sale: the same anti-farm ledger as market sales). Tests replace R.EvSale.
function R.EvSale(s, v)
	if not Shared then
		return
	end
	local ok, B = pcall(require, Shared:WaitForChild("Bazaar"))
	if ok and type(B) == "table" and type(B.Sale) == "function" then
		B.Sale(s, "fuel", v)
	end
end
function R.FX(s)
	if type(s.fx) ~= "table" then
		s.fx = {}
	end
	local f = s.fx
	f.of = type(f.of) == "table" and f.of or {}
	f.so = type(f.so) == "table" and f.so or {}
	f.sc = type(f.sc) == "table" and f.sc or {}
	f.next = f.next or 0
	f.snext = f.snext or 0
	f.done = f.done or 0
	return f
end
local function rival()
	return Retail.RIVALS[math.random(#Retail.RIVALS)].n
end
-- export offers and supply contracts (fxTick + scTick); dev = no penalties
function R.Contracts(s, log, dev)
	local f, now, rs = R.FX(s), os.time(), R.List(s)
	local keep = {}
	for _, o in ipairs(f.of) do
		if o.exp > now then
			table.insert(keep, o)
		end
	end
	f.of = keep
	if #rs > 0 and #f.of < R.FXC.max and now >= f.next then
		local day = R.FuelDay(s)
		f.cid = (f.cid or 0) + 1
		table.insert(f.of, {
			id = f.cid,
			co = rival(),
			q = math.max(50, math.floor(day * rnd(R.FXC.qMin, R.FXC.qMax) / 50 + 0.5) * 50),
			px = math.floor(R.Px("fuel") * rnd(R.FXC.premMin, R.FXC.premMax) * 100 + 0.5) / 100,
			exp = now + rnd(R.FXC.expMin, R.FXC.expMax) * DAY,
		})
		f.next = now + R.FXC.every * DAY / 24 * rnd(0.6, 1.4)
	end
	-- supply contracts
	keep = {}
	for _, o in ipairs(f.so) do
		if o.exp > now then
			table.insert(keep, o)
		end
	end
	f.so = keep
	for _, c in ipairs(f.sc) do
		local n = 0
		while c.next <= now and c.left > 0 and n < 60 do
			n += 1
			R.Tick(s, log, math.min(now, c.next))
			local got = R.Take(s, math.min(c.q, R.Fuel(s)))
			local pay = math.floor(got * c.px + 0.5)
			s.cash += pay
			c.paid += pay
			c.left -= 1
			c.next += DAY
			if got < c.q - 1e-6 then
				local pen = dev and 0 or math.floor((c.q - got) * c.px * R.SC.pen + 0.5)
				s.cash -= pen
				c.pen += pen
				c.miss += 1
				table.insert(log, ("⚠️ %s: short %s fuel today, penalty %s"):format(c.co, num(c.q - got), money(pen)))
				if c.miss >= R.SC.strikes then
					local b = dev and 0 or math.floor(c.q * c.px * R.SC.breakDays + 0.5)
					s.cash -= b
					c.pen += b
					c.broken = true
					c.left = 0
					table.insert(log, ("❌ %s cancelled the supply contract: %s break penalty"):format(c.co, money(b)))
				end
			end
		end
		if c.left <= 0 and not c.broken and not c.ok then
			c.ok = true
			table.insert(log, ("✅ Supply contract with %s completed: %s earned"):format(c.co, money(c.paid)))
		end
	end
	keep = {}
	for _, c in ipairs(f.sc) do
		if c.left > 0 or now - c.next < DAY then
			table.insert(keep, c)
		end
	end
	f.sc = keep
	if #rs > 0 and #f.so < R.SC.offers and now >= f.snext then
		local T = R.SC.terms[math.random(#R.SC.terms)]
		f.cid = (f.cid or 0) + 1
		table.insert(f.so, {
			id = f.cid,
			co = rival(),
			d = T[1],
			q = math.max(50, math.floor(R.FuelDay(s) * rnd(R.SC.qMin, R.SC.qMax) / 50 + 0.5) * 50),
			px = math.floor(R.Px("fuel") * T[3] * rnd(0.97, 1.05) * 100 + 0.5) / 100,
			exp = now + rnd(1, 2) * DAY,
		})
		f.snext = now + R.SC.every * DAY / 24 * rnd(0.6, 1.4)
	end
end
local function active(f)
	local n, used = 0, 0
	for _, c in ipairs(f.sc) do
		if c.left > 0 then
			n += 1
			used += c.q
		end
	end
	return n, used
end
R.Active = active

-- actions: permit, build (x = city index the rig goes off), up, tkbuy, tksell, ship, sell, fxdel, scsign, scdev
-- web bigMove on rig build / upgrade / tanker buy (8123, 8148, 8150): Office.BigMove, never fatal to the purchase
function R.Big(s, txt, amt)
	pcall(function()
		require(Shared:WaitForChild("Office")).BigMove(s, txt, amt, false, R.nwOf and R.nwOf(s) or 0)
	end)
end
function R.Act(s, a, x, y, dev)
	local now = os.time()
	R.Tick(s, nil, now)
	local C = R.C
	if a == "permit" then
		local P, pm = C.permit, s.rigPmt or {}
		if pm.ok then
			return false, "You already hold a drilling permit"
		elseif (pm.next or 0) > now then
			return false, "You can apply again in " .. R.Dur(pm.next - now)
		elseif s.cash < P.fee then
			return false, "The application fee is " .. money(P.fee)
		end
		s.cash -= P.fee
		if math.random() < P.p then
			s.rigPmt = { ok = true, t = now }
			return true, "📜 Offshore drilling permit approved: you can build oil rigs"
		end
		s.rigPmt = { ok = false, next = now + P.wait * DAY / 24 }
		return false, "📜 Drilling permit refused. Apply again in " .. R.Dur(P.wait * DAY / 24)
	elseif a == "build" or a == "buildat" then
		-- build: off a chosen coastal city (R.SpotNear); buildat: any open-ocean spot picked on the globe (web rigPlace + wtLand)
		local ci = tonumber(x)
		local L = C.lv[1]
		if not (s.rigPmt and s.rigPmt.ok) then
			return false, "You need an offshore drilling permit first"
		end
		local lat, lon
		if a == "buildat" then
			lat, lon = tonumber(x), tonumber(y)
			if not (lat and lon and lat == lat and lon == lon and math.abs(lat) <= 85 and math.abs(lon) <= 180) then
				return false, "Pick a spot on the globe"
			end
			if not R.IsSea(lat, lon) then
				return false, "That's land: oil rigs go in the ocean"
			end
		end
		if #R.List(s) >= C.max then
			return false, ("At most %d oil rigs"):format(C.max)
		elseif s.cash < L.cost then
			return false, "An oil rig costs " .. money(L.cost)
		end
		if a == "build" then
			lat, lon = R.SpotNear(ci)
		end
		if not lat then
			return false, "No open ocean near that city: pick a coastal city"
		end
		local id = 0
		for _, r in ipairs(s.rigs) do
			id = math.max(id, r.id or 0)
		end
		id += 1
		s.cash -= L.cost
		local r = { id = id, lat = lat, lon = lon, lv = 1, t = now, at = now, st = { oil = 0, fuel = 0 } }
		local hub = R.Hub(r)
		r.n = ("Rig %d%s"):format(id, hub and (" · off " .. Data.Cities[hub].name) or "")
		table.insert(s.rigs, r)
		R.Big(s, ("builds an offshore oil rig (%s)"):format(money(L.cost)), L.cost)
		return true, ("🛢 %s built%s: %s of oil a day"):format(L.n, hub and (" off " .. Data.Cities[hub].name) or "", money(L.val))
	end
	if a == "fxdel" then
		local f = R.FX(s)
		for i, o in ipairs(f.of) do
			if o.id == tonumber(x) then
				local have = R.Fuel(s)
				if have < o.q then
					return false, ("%s wants %s fuel: you have %s on your rigs"):format(o.co, num(o.q), num(have))
				end
				R.Take(s, o.q)
				local v = math.floor(o.q * o.px + 0.5)
				s.cash += v
				R.EvSale(s, v)
				f.done += 1
				table.remove(f.of, i)
				return true, ("🛢 Contract delivered: %s fuel to %s for %s"):format(num(o.q), o.co, money(v))
			end
		end
		return false, "That offer has expired"
	elseif a == "scsign" then
		local f = R.FX(s)
		for i, o in ipairs(f.so) do
			if o.id == tonumber(x) then
				local n, used = active(f)
				if n >= R.SC.act then
					return false, ("At most %d supply contracts at once"):format(R.SC.act)
				end
				local bonus = o.d >= 30 and math.floor(o.q * o.px + 0.5) or 0
				s.cash += bonus
				table.insert(f.sc, { id = o.id, co = o.co, q = o.q, px = o.px, d = o.d, left = o.d, next = now + DAY, paid = bonus, pen = 0, miss = 0 })
				table.remove(f.so, i)
				return true, ("✍️ Signed: %s fuel a day to %s for %d days%s%s"):format(num(o.q), o.co, o.d, bonus > 0 and (" · signing bonus " .. money(bonus)) or "", used + o.q > R.FuelDay(s) and " · careful: your rigs make less than you've promised" or "")
			end
		end
		return false, "That offer has expired"
	elseif a == "scdev" then
		if not dev then
			return false, "Developer only"
		end
		local n, t = 0, 0
		for _, c in ipairs(R.FX(s).sc) do
			if c.left > 0 and not c.broken then
				local pay = math.floor(c.q * c.px * c.left + 0.5)
				s.cash += pay
				c.paid += pay
				t += pay
				c.left = 0
				c.next = now
				c.ok = true
				n += 1
			end
		end
		if n == 0 then
			return false, "No signed supply contracts to complete"
		end
		return true, ("✅ Dev: %d supply contract%s completed · %s paid"):format(n, n > 1 and "s" or "", money(t))
	end
	local r = R.Find(s, x)
	if not r then
		return false, "Pick a rig"
	end
	if a == "up" then
		local L = C.lv[r.lv + 1]
		if not L then
			return false, "This rig is at max level"
		elseif s.cash < L.cost then
			return false, ("%s costs %s"):format(L.n, money(L.cost))
		end
		s.cash -= L.cost
		r.lv += 1
		R.Big(s, ("upgrades an oil rig to %s (%s)"):format(L.n, money(L.cost)), L.cost)
		return true, ("🛢 %s is now a %s: %s of oil a day"):format(r.n, L.n, money(L.val))
	elseif a == "sell" then
		local v = math.floor((r.st.fuel or 0) * R.Px("fuel") * C.sell + 0.5)
		if v < 1 then
			return false, "No refined fuel to sell: crude oil can't be exported"
		end
		r.st.fuel = 0
		s.cash += v
		R.EvSale(s, v)
		return true, ("🛢 Sold the oil on %s for %s"):format(r.n, money(v))
	elseif a == "tkbuy" then
		local T = C.tk[y]
		if not T then
			return false, "Pick a tanker"
		elseif s.cash < T.cost then
			return false, ("A %s costs %s"):format(string.lower(T.n), money(T.cost))
		end
		local n = 0
		for _, q in ipairs(R.List(s)) do
			for _, t in ipairs(R.Tk(q)) do
				n = math.max(n, t.id or 0)
			end
		end
		n += 1
		s.cash -= T.cost
		table.insert(R.Tk(r), { id = n, k = y, back = 0 })
		R.Big(s, ("buys a %s (%s)"):format(string.lower(T.n), money(T.cost)), T.cost)
		return true, ("🛳️ %s #%d joins %s"):format(T.n, n, r.n)
	elseif a == "tksell" then
		local tk = R.Tk(r)
		for i, t in ipairs(tk) do
			if t.id == tonumber(y) then
				if (t.back or 0) > now then
					return false, "That tanker is at sea"
				end
				local v = math.floor(C.tk[t.k].cost * 0.6 + 0.5)
				table.remove(tk, i)
				s.cash += v
				return true, ("Sold %s #%d for %s"):format(C.tk[t.k].n, t.id, money(v))
			end
		end
		return false, "Pick a tanker"
	elseif a == "ship" then
		local to = tonumber(y)
		local c = to and Data.Cities[to]
		if not c then
			return false, "Pick a depot"
		elseif not Fleet.HasWh(s, to) then
			return false, "You have no depot in " .. c.name
		elseif #R.Tk(r) == 0 then
			return false, "Buy a tanker first: oil only leaves the rig by ship"
		end
		local t = R.TkFree(r, now)[1]
		if not t then
			return false, "All of this rig's tankers are at sea"
		end
		local T = C.tk[t.k]
		local room = Fleet.Room(s, to)
		local tpu = Fleet.Tpu("fuel")
		local q = math.floor(math.min(r.st.fuel or 0, room / tpu, T.cap / tpu))
		if q < 1 then
			return false, room < 1 and ("The depot in %s is full"):format(c.name) or ((r.st.oil or 0) >= 1 and "No refined fuel yet: crude oil can't be exported, it stays on the rig until it is refined" or "Nothing on the rig to ship yet")
		end
		r.st.fuel -= q
		local sec = math.max(30, math.min(600, Fleet.Km(r, c) / 25)) * T.spd
		t.back = now + sec * 2
		r.sh = r.sh or {}
		table.insert(r.sh, { g = "fuel", q = q, to = to, t = now, arr = now + sec, tk = t.id })
		return true, ("🛳️ %s #%d carries %s fuel to %s · arrives in %s"):format(T.n, t.id, num(q), c.name, R.Dur(sec))
	end
	return false, "Unknown action"
end
return R

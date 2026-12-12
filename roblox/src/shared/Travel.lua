-- Travel (web hasAirport, CARS, S.loc, cityOptions, startTrip, runTrip, landmass, kmBetween): you are in one city at a time and must be
-- there in person to buy or rent somewhere. Fly (both cities size 2+), train (same landmass, ≤2,500 km), coach (≤4,000 km) or drive your car.
-- s.loc = {city}; s.trip = {mode, n, from, to, dep, arr}; s.car = {k}. Trip times are real minutes, as on the web.
-- Not ported: rides inside a city (walk/bus/taxi/helicopter), Air One and the other government jets, the luxury yacht and private jet,
-- discounts from owning an airline/airport/railway/bus line/taxi company, uninhabitable cities.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local T = {}
T.CARS = {
	{ k = "compact", n = "Used compact", p = 6500, f = 1, fuel = 0.12 },
	{ k = "sedan", n = "Sedan", p = 24000, f = 1.1, fuel = 0.14 },
	{ k = "suv", n = "SUV", p = 38000, f = 1.1, fuel = 0.19 },
	{ k = "sports", n = "Sports car", p = 95000, f = 1.45, fuel = 0.24 },
	{ k = "limo", n = "Luxury limousine", p = 450000, f = 1.6, fuel = 0.3 },
	{ k = "supercar", n = "Supercar", p = 1200000, f = 1.9, fuel = 0.38 },
	{ k = "hypercar", n = "Hypercar", p = 3500000, f = 2.4, fuel = 0.5 },
}
T.CK = {}
for _, c in ipairs(T.CARS) do
	T.CK[c.k] = c
end
local ISLAND = {}
for i, c in ipairs(Data.Cities) do
	if c.name == "Reykjavík" or c.name == "Auckland" or c.name == "Tokyo" or c.name == "Manila" or c.name == "Jakarta" then
		ISLAND[i] = true
	end
end
local function money(n)
	local neg = n < 0
	n = math.floor(math.abs(n) * 100 + 0.5) / 100
	local w = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	local c = math.floor((n % 1) * 100 + 0.5)
	return (neg and "-$" or "$") .. w .. (c > 0 and (".%02d"):format(c) or "")
end
function T.Land(i)
	local c = Data.Cities[i]
	if ISLAND[i] then
		return "i" .. i
	end
	return c.lon < -30 and "am" or (c.lat < -10 and c.lon > 110) and "oc" or "afeu"
end
function T.Km(a, b)
	local A, B = Data.Cities[a], Data.Cities[b]
	local r = math.pi / 180
	local h = math.sin((B.lat - A.lat) * r / 2) ^ 2 + math.cos(A.lat * r) * math.cos(B.lat * r) * math.sin((B.lon - A.lon) * r / 2) ^ 2
	return 2 * 6371 * math.asin(math.min(1, math.sqrt(h)))
end
function T.Airport(i)
	return (Data.Cities[i].size or 1) >= 2
end
function T.Loc(s)
	if not s.loc then
		local id = s.home and s.home.city or (s.shops and s.shops[1] and s.shops[1].city) or (s.biz and s.biz[1] and s.biz[1].city) or 1
		s.loc = { city = id }
	end
	return s.loc.city
end
function T.Options(s, from, to)
	local km = T.Km(from, to)
	local same = T.Land(from) == T.Land(to)
	local o = {}
	if T.Airport(from) and T.Airport(to) then
		table.insert(o, { m = "plane", n = "Flight", price = math.floor(90 + 0.11 * km + 0.5), min = 2 + km / 1000, note = "Economy, airport to airport" })
	end
	if same and km <= 2500 then
		table.insert(o, { m = "train", n = "Train", price = math.floor(15 + 0.09 * km + 0.5), min = 1 + km / 300, note = "City centre to city centre" })
	end
	if same and km <= 4000 then
		table.insert(o, { m = "bus", n = "Coach bus", price = math.floor(8 + 0.05 * km + 0.5), min = 1 + km / 180, note = "Cheapest way overland" })
	end
	if same and s.car and T.CK[s.car.k] then
		local c = T.CK[s.car.k]
		table.insert(o, { m = "car", n = "Drive your " .. string.lower(c.n), price = math.floor(km * c.fuel + 0.5), min = km / (200 * c.f), note = "Fuel only" })
	end
	return km, o
end
-- nil when you can buy here, else the reason
function T.Here(s, ci)
	if s.trip then
		return "You're still travelling. Wait until you arrive."
	end
	if T.Loc(s) ~= ci then
		return ("You're in %s. Travel to %s to buy there."):format(Data.Cities[T.Loc(s)].name, Data.Cities[ci].name)
	end
	return nil
end
function T.Go(s, to, m, jailed, warLvl)
	local from = T.Loc(s)
	if jailed then
		return false, "You can't travel from prison"
	end
	if s.trip then
		return false, "You're already travelling"
	end
	local dc = Data.Cities[to]
	if not dc or to == from then
		return false, "Pick another city"
	end
	if warLvl(dc.country) >= 4 then
		return false, dc.country .. " is at war: transport there is suspended"
	end
	local _, o = T.Options(s, from, to)
	local opt
	for _, x in ipairs(o) do
		if x.m == m then
			opt = x
		end
	end
	if not opt then
		return false, "No such connection"
	end
	if s.cash < opt.price then
		return false, "You need " .. money(opt.price) .. " for that"
	end
	s.cash -= opt.price
	local now = os.time()
	local dur = opt.min * 60
	s.trip = { mode = m, n = opt.n, from = from, to = to, dep = now, arr = now + dur }
	return true, ("%s to %s · %dm · %s"):format(opt.n, dc.name, math.ceil(opt.min), money(opt.price))
end
function T.Tick(s, log)
	local t = s.trip
	if not t or os.time() < t.arr then
		return
	end
	s.loc = { city = t.to }
	s.trip = nil
	table.insert(log, ("%s in %s · Welcome to %s"):format(t.mode == "plane" and "Landed" or "Arrived", Data.Cities[t.to].name, Data.Cities[t.to].name))
end
function T.Car(s, a, k)
	if a == "buy" then
		local c = T.CK[k]
		if not c then
			return false, "Pick a car"
		end
		local trade = s.car and T.CK[s.car.k] and T.CK[s.car.k].p * 0.6 or 0
		if s.cash < c.p then
			return false, c.n .. " costs " .. money(c.p)
		end
		s.cash += trade - c.p
		s.car = { k = k }
		return true, ("You bought a %s%s"):format(string.lower(c.n), trade > 0 and (" (trade-in " .. money(trade) .. ")") or "")
	elseif a == "sell" and s.car and T.CK[s.car.k] then
		local v = T.CK[s.car.k].p * 0.6
		s.cash += v
		s.car = nil
		return true, "Car sold"
	end
	return false, "No car"
end
return T

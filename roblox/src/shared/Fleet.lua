-- Depots (per-city stock, S.inv) and vehicles (VEH, depart, runFleet, routeStep, vFuel, legMs).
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
-- Units of g one vehicle loads (cap is tonnes).
function Fleet.CapU(v, g, s)
	local V = Fleet.ByKey[v.type]
	return V.cap * (s and Research.VehCap(s, V.cls) or 1) / Fleet.Tpu(g)
end
-- Fuel for a leg: full-load cost per km × (40% fixed + 60% by load).
function Fleet.Fuel(v, km, tons)
	local V = Fleet.ByKey[v.type]
	return km * V.km * (Fleet.FUELFIX + (1 - Fleet.FUELFIX) * math.clamp(tons / V.cap, 0, 1))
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
	return Fleet.Km(Data.Cities[from], Data.Cities[to]) / (V.spd * Research.VehSpd(s or {}, V.cls)) * 3600 * k
end
-- Send a vehicle; g loads up to capacity from the depot. Returns ok, message.
function Fleet.Depart(s, v, to, g)
	local from = v.city
	if not from or v.arr then
		return false, "That vehicle is busy"
	end
	if not Fleet.CanGo(v, from, to) then
		return false, "Trucks can't cross oceans"
	end
	local inv = Fleet.Inv(s, from)
	local q = g and math.min(Fleet.CapU(v, g, s), inv[g] or 0) or 0
	local km = Fleet.Km(Data.Cities[from], Data.Cities[to])
	local fuel = Fleet.Fuel(v, km, q * (g and Fleet.Tpu(g) or 0))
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
	v.dep = os.time()
	v.arr = v.dep + Fleet.LegSec(v, from, to, s)
	return true, ("%s left %s for %s (%.1f h, fuel $%d)"):format(Fleet.ByKey[v.type].name, Data.Cities[from].name, Data.Cities[to].name, (v.arr - v.dep) / 3600, math.floor(fuel))
end
-- Routes: shuttle good g from -> to and back (optional return good).
local function routeStep(s, v, log)
	local r = v.route
	if not r or v.arr then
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
	local log, now = {}, os.time()
	for _, v in ipairs(s.fleet or {}) do
		if v.arr and now >= v.arr then
			local d = v.dest
			if v.cargo then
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
function Fleet.Value(s)
	local a = 0
	for _, v in ipairs(s.fleet or {}) do
		a += (v.paid or Fleet.ByKey[v.type].cost) * 0.6
	end
	return a
end

return Fleet

-- Logistics (web: CARR, carrierQuote, S.hired, runHired; trucking contracts LU, makeOffer, acceptOffer, runLogi, trPick).
-- Hired carriers: rival companies move goods between your depots (even overseas) for a fee; lost loads are refunded. The fee follows
-- the freight fuel index and your freight reputation (Fleet.HireM, web fxHire); shipments in flight are capped (Fleet.SlotCap, web fxCap).
-- Contracts: with a Trucking company in a city (a hub), rivals post haulage jobs; your contract trucks deliver them for pay.
-- Dispatch policy (web TPOL, hubPol, trPick): with Dispatch software each hub auto-takes offers by its own policy (Manual only /
-- Best pay / Best pay per hour / Nearest cargo / Quickest trip). The policy only picks WHICH offer; it never changes any pay.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Retail = require(Shared:WaitForChild("Retail"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Research = require(Shared:WaitForChild("Research"))

local L = {}
L.LEGSPD = { truck = 250, ship = 120 } -- km per game day (one real hour)
L.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
L.TGOODS = { "electronics", "steel", "bread", "beef", "fuel", "medicine" }
L.LU = {
	{ k = "trucks", n = "Buy a truck", d = "+1 truck in your contract fleet.", base = 40000, g = 1.35, max = 40 },
	{ k = "trailer", n = "Bigger trailers", d = "+25% cargo per truck, so every contract pays 25% more.", base = 120000, g = 2.2, max = 4 },
	{ k = "engine", n = "Engine tuning", d = "Trucks deliver 15% faster per level.", base = 90000, g = 2, max = 4 },
	{ k = "depot", n = "Depot network", d = "+2 contract offers on every hub's board.", base = 150000, g = 2, max = 4 },
	{ k = "dispatch", n = "Dispatch software", d = "Hubs accept the best-paying offers on their own when trucks are free.", base = 250000, g = 1, max = 1 },
	{ k = "gps", n = "GPS tracking", d = "Fewer late deliveries: -1.5% late chance per level.", base = 110000, g = 2, max = 3 },
	{ k = "broker", n = "Freight broker", d = "Rivals post new contracts 20% more often and offers stay up 25% longer, per level.", base = 140000, g = 2.1, max = 3 },
	{ k = "reefer", n = "Refrigerated trailers", d = "+30% pay on food and medicine contracts per level.", base = 100000, g = 2, max = 3 },
	{ k = "insure", n = "Cargo insurance", d = "When a contract runs late, insurance pays out an extra 25% of its value per level.", base = 80000, g = 1.9, max = 2 },
}
L.HU = {
	{ k = "dep", n = "Hub depot", d = "+1 contract offer on this hub's board.", base = 60000, g = 1.8, max = 15 },
	{ k = "drv", n = "Driver training", d = "+6% pay and 5% quicker trips on contracts from this hub, fewer delays.", base = 80000, g = 2, max = 4 },
	{ k = "dock", n = "Loading docks", d = "+15% cargo (and pay) on new contracts from this hub.", base = 90000, g = 1.9, max = 4 },
	{ k = "fuel", n = "Fuel station", d = "+5% pay on contracts from this hub (cheaper fuel).", base = 70000, g = 1.8, max = 4 },
}
-- web TPOL 6387: hub auto-dispatch policies, in web order
L.TPOL = { { "off", "Manual only" }, { "pay", "Best pay" }, { "rate", "Best pay per hour" }, { "near", "Nearest cargo" }, { "fast", "Quickest trip" } }
L.TPOLK = {}
for _, p in ipairs(L.TPOL) do
	L.TPOLK[p[1]] = p[2]
end
L.LUK = {}
for _, u in ipairs(L.LU) do
	L.LUK[u.k] = u
end

local function hashS(str)
	local a = 7
	for i = 1, #str do
		a = (a * 31 + string.byte(str, i)) % 4294967296
	end
	return a
end

function L.LG(s)
	local l = s.logi
	if type(l) ~= "table" then
		l = { trucks = 2, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = 0, nid = 1, auto = true }
		s.logi = l
	end
	return l
end
function L.HB(s, ci)
	local l = L.LG(s)
	l.hub = l.hub or {}
	local k = tostring(ci)
	l.hub[k] = l.hub[k] or {}
	return l.hub[k]
end
function L.HubCost(s, ci, k)
	for _, u in ipairs(L.HU) do
		if u.k == k then
			return math.floor(u.base * u.g ^ (L.HB(s, ci)[k] or 0) + 0.5), u
		end
	end
	return nil
end
function L.HubUp(s, ci, k)
	local p, u = L.HubCost(s, ci, k)
	if not p then
		return false, "Unknown upgrade"
	end
	local h = L.HB(s, ci)
	if (h[k] or 0) >= u.max then
		return false, "Maxed out"
	end
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	h[k] = (h[k] or 0) + 1
	return true, u.n .. " bought"
end
local function lvl(s, k)
	return L.LG(s).up[k] or 0
end
L.Lvl = lvl

-- carrier traits by rival (rate per tonne-km, speed, reliability)
function L.Carr(i)
	local h = hashS(Retail.RIVALS[i].n)
	return { rate = 0.0093 * (0.8 + (h % 50) / 100), spd = 0.8 + (bit32.rshift(h, 4) % 60) / 100, rel = 0.92 + (bit32.rshift(h, 9) % 8) / 100 }
end
function L.Quote(s, i, from, to, q, g)
	local w = q * math.max(0.25, Fleet.Tpu(g))
	local C = L.Carr(i)
	local c, d = Data.Cities[from], Data.Cities[to]
	local km = Fleet.Km(c, d)
	local sea = Fleet.Landmass(from) ~= Fleet.Landmass(to)
	local base = sea and L.LEGSPD.ship * 1.3 * Research.VehSpd(s, "ship") or L.LEGSPD.truck * Research.VehSpd(s, "truck")
	-- web carrierQuote x fxHire (fuel index and freight reputation discount)
	local price = math.max(300, math.floor(km * w * C.rate * (sea and 0.7 or 1) * (1 - math.min(0.2, (L.LG(s).rep[tostring(i)] or 0) * 0.004)) * Fleet.HireM(s) + 0.5))
	return { km = km, sea = sea, price = price, sec = math.max(300, km / (base * C.spd) * 3600), rel = C.rel }
end
function L.Hire(s, i, from, to, g, q)
	if not Retail.RIVALS[i] then
		return false, "Unknown carrier"
	end
	if from == to or not Fleet.HasWh(s, to) then
		return false, "Pick another city with a depot"
	end
	if #(s.hired or {}) >= Fleet.SlotCap(s) then
		return false, "Too many shipments in flight"
	end
	local inv = Fleet.Inv(s, from)
	q = math.min(q, inv[g] or 0)
	if not (q >= 1) then
		return false, "Nothing to ship"
	end
	local Q = L.Quote(s, i, from, to, q, g)
	if s.cash < Q.price then
		return false, "Not enough cash"
	end
	s.cash -= Q.price
	Retail.RivalFee(s, i, Q.price) -- web hire (6483): what you pay goes to that rival's company
	inv[g] -= q
	if inv[g] < 1e-6 then
		inv[g] = nil
	end
	s.hired = s.hired or {}
	table.insert(s.hired, { ri = i, from = from, to = to, g = g, q = q, price = Q.price, arr = os.time() + Q.sec, lost = math.random() > Q.rel, dep = os.time() })
	return true, ("%s is shipping it: arrives in %d min"):format(Retail.RIVALS[i].n, math.ceil(Q.sec / 60))
end

-- contracts
function L.Hubs(s)
	local h, seen = {}, {}
	for _, x in ipairs(s.shops or {}) do
		if x.k == "trucking" and not seen[x.city] then
			seen[x.city] = true
			table.insert(h, x.city)
		end
	end
	return h
end
local function hubLv(s, ci)
	local lv = 0
	for _, x in ipairs(s.shops or {}) do
		if x.k == "trucking" and x.city == ci then
			lv = math.max(lv, x.level or 1)
		end
	end
	return lv
end
function L.Slots(s, ci)
	return 4 + 2 * lvl(s, "depot") + (ci and L.HB(s, ci).dep or 0)
end
function L.UpCost(s, k)
	local u = L.LUK[k]
	if k == "trucks" then
		local n = math.max(0, L.LG(s).trucks - 2 - Fleet.ShopTrucks(s)) -- web luCost: item-shop trucks don't raise the price
		if #L.Hubs(s) > 0 then
			return math.floor(u.base * (1 + n * 0.03) + 0.5)
		end
		return math.floor(u.base * u.g ^ math.min(n, u.max) * (1 + math.max(0, n - u.max) * 0.05) + 0.5)
	end
	return math.floor(u.base * u.g ^ lvl(s, k) + 0.5)
end
function L.Upgrade(s, k)
	local u = L.LUK[k]
	if not u then
		return false, "Unknown upgrade"
	end
	local l = L.LG(s)
	if k ~= "trucks" and lvl(s, k) >= u.max then
		return false, "Maxed out"
	end
	if k == "trucks" and #L.Hubs(s) == 0 and l.trucks - 2 - Fleet.ShopTrucks(s) >= u.max then
		return false, "Own a trucking company for a bigger fleet"
	end
	local p = L.UpCost(s, k)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	if k == "trucks" then
		l.trucks += 1
	else
		l.up[k] = lvl(s, k) + 1
	end
	return true, u.n .. " bought"
end
local function makeOffer(s, from)
	local l = L.LG(s)
	local c = Data.Cities[from]
	local near = {}
	for ci, d in ipairs(Data.Cities) do
		local km = ci ~= from and Fleet.Km(c, d) or 0
		if km > 150 and km < 3500 then
			table.insert(near, ci)
		end
	end
	if #near == 0 then
		return nil
	end
	local to = near[math.random(#near)]
	local ri = math.random(#Retail.RIVALS)
	local km = Fleet.Km(c, Data.Cities[to])
	local h = L.HB(s, from)
	local tons = math.floor((20 + math.random() * 40) * (1 + 0.15 * (h.dock or 0)) + 0.5)
	local g = L.TGOODS[math.random(#L.TGOODS)]
	local pay = km * tons * 0.05 * (1 + 0.25 * lvl(s, "trailer")) * (1 + (l.rep[tostring(ri)] or 0) * 0.02) * (1 + 0.1 * (hubLv(s, from) - 1)) * (1 + 0.06 * (h.drv or 0)) * (1 + 0.05 * (h.fuel or 0)) * (0.8 + math.random() * 0.5) * L.PRICE[c.size or 3]
	if g == "bread" or g == "beef" or g == "medicine" then
		pay *= 1 + 0.3 * lvl(s, "reefer")
	end
	local id = l.nid
	l.nid += 1
	return { id = id, ri = ri, from = from, to = to, km = km, tons = tons, g = g, pay = math.floor(pay + 0.5), exp = os.time() + (20 + math.random() * 40) * 60 * (1 + 0.25 * lvl(s, "broker")) }
end
function L.JobSec(s, o)
	return math.max(480, o.km / (L.LEGSPD.truck * Research.VehSpd(s, "truck")) * 3600 / 4 / 1.15 ^ lvl(s, "engine") * 0.95 ^ (L.HB(s, o.from).drv or 0) / Fleet.ShopSpd(s))
end
-- web trReserved 6425: trucks reserved by the current hubs (except skip), never above the fleet
function L.Reserved(s, skip)
	local l, r = L.LG(s), 0
	for _, ci in ipairs(L.Hubs(s)) do
		if ci ~= skip then
			r += math.floor(tonumber(L.HB(s, ci).res) or 0)
		end
	end
	return math.min(r, l.trucks)
end
-- web hubRoom 6427: contracts hub ci may still start: its own reserved trucks first, then the shared pool, within its cap
function L.Room(s, ci)
	local l = L.LG(s)
	local hs = L.Hubs(s)
	local by, R, over = {}, 0, 0
	for _, j in ipairs(l.jobs) do
		by[j.from] = (by[j.from] or 0) + 1
	end
	for _, x in ipairs(hs) do
		R += math.floor(tonumber(L.HB(s, x).res) or 0)
	end
	R = math.min(R, l.trucks)
	for k, n in pairs(by) do
		local r = table.find(hs, k) and math.floor(tonumber(L.HB(s, k).res) or 0) or 0
		over += math.max(0, n - r)
	end
	local h = L.HB(s, ci)
	local res, cap = math.min(math.floor(tonumber(h.res) or 0), l.trucks), math.floor(tonumber(h.cap) or 0)
	local b = by[ci] or 0
	local room = math.max(0, res - b) + math.max(0, l.trucks - R - over)
	if cap > 0 then
		room = math.min(room, cap - b)
	end
	return math.max(0, math.min(room, l.trucks - #l.jobs))
end
-- web data-tx res / cap 12185: reserve trucks for a hub (total reserved never above the fleet) and its "most at once" limit
function L.SetRes(s, ci, k, d)
	ci, d = tonumber(ci), tonumber(d)
	if not (ci and table.find(L.Hubs(s), ci)) then
		return false, "Own a Trucking company here first"
	end
	if d ~= 1 and d ~= -1 then
		return false, "Bad step"
	end
	local l, h = L.LG(s), L.HB(s, ci)
	if k == "res" then
		h.res = math.floor(tonumber(h.res) or 0)
		if d > 0 and L.Reserved(s, ci) + h.res + 1 > l.trucks then
			return false, "Every truck is already reserved"
		end
		h.res = math.max(0, h.res + d)
		return true, ("%d truck%s reserved for this hub"):format(h.res, h.res == 1 and "" or "s")
	elseif k == "cap" then
		h.cap = math.clamp(math.floor(tonumber(h.cap) or 0) + d, 0, l.trucks)
		return true, h.cap > 0 and ("Most at once: %d"):format(h.cap) or "No limit (shared pool)"
	end
	return false, "Unknown setting"
end
function L.Accept(s, id)
	local l = L.LG(s)
	if #l.jobs >= l.trucks then
		return false, "All your contract trucks are busy"
	end
	for i, o in ipairs(l.offers) do
		if o.id == id then
			if L.Room(s, o.from) < 1 then -- web acceptOffer: hubRoom
				return false, "This hub has no free truck (reservations or its limit)"
			end
			table.remove(l.offers, i)
			local late = math.random() < math.max(0.01, 0.08 - 0.015 * (L.HB(s, o.from).drv or 0) - 0.015 * lvl(s, "gps"))
			o.dep = os.time()
			o.arr = o.dep + L.JobSec(s, o) * (late and 1.4 or 1)
			o.late = late or nil
			table.insert(l.jobs, o)
			return true, ("Contract accepted: %s → %s"):format(Data.Cities[o.from].name, Data.Cities[o.to].name)
		end
	end
	return false, "That offer is gone"
end

-- run hired shipments and contracts; returns log lines
function L.Run(s)
	local log, now = {}, os.time()
	local keep = {}
	for _, h in ipairs(s.hired or {}) do
		if now >= h.arr then
			local rv = Retail.RIVALS[h.ri].n
			if h.lost then
				s.cash += h.price
				table.insert(log, ("%s lost your %s shipment. Refunded $%d"):format(rv, Data.Goods[h.g] and Data.Goods[h.g].name or h.g, h.price))
				pcall(function() -- web crtCargo: grounds to sue the carrier
					require(Shared:WaitForChild("Civil")).Cargo(s, h, now)
				end)
			else
				local left = Fleet.OnDeliver and Fleet.OnDeliver(s, h.to, h.g, h.q) or h.q
				if left > 0 then
					Fleet.EnsureWh(s, h.to)
					local inv = Fleet.Inv(s, h.to)
					inv[h.g] = (inv[h.g] or 0) + left
				end
				table.insert(log, ("%s delivered %d %s to %s"):format(rv, math.floor(h.q), Data.Goods[h.g] and Data.Goods[h.g].name or h.g, Data.Cities[h.to].name))
			end
		else
			table.insert(keep, h)
		end
	end
	s.hired = keep
	local hubs = L.Hubs(s)
	if not s.logi and #hubs == 0 then
		return log
	end
	local l = L.LG(s)
	local jobs = {}
	for _, j in ipairs(l.jobs) do
		if now >= j.arr then
			if j.late and lvl(s, "insure") > 0 then
				j.pay = math.floor(j.pay * (1 + 0.25 * lvl(s, "insure")) + 0.5)
			end
			s.cash += j.pay
			l.earned += j.pay
			l.done += 1
			local rk = tostring(j.ri)
			l.rep[rk] = math.min(50, (l.rep[rk] or 0) + 1)
			table.insert(log, ("Trucking: delivered %d t of %s for %s, +$%d"):format(j.tons, j.g, Retail.RIVALS[j.ri].n, j.pay))
			if j.late then
				pcall(function() -- web crtLate: the rival may sue over a late delivery
					local c = require(Shared:WaitForChild("Civil")).Late(s, j, now)
					if c then
						table.insert(log, ("⚖️ %s is suing you for $%d"):format(c.n, c.amt))
					end
				end)
			end
		else
			table.insert(jobs, j)
		end
	end
	l.jobs = jobs
	local isHub = {}
	for _, ci in ipairs(hubs) do
		isHub[ci] = true
	end
	local offers = {}
	for _, o in ipairs(l.offers) do
		if o.exp > now and isHub[o.from] then
			table.insert(offers, o)
		end
	end
	l.offers = offers
	for _, ci in ipairs(hubs) do
		local k = tostring(ci)
		local n = 0
		for _, o in ipairs(l.offers) do
			if o.from == ci then
				n += 1
			end
		end
		if now - (l.last[k] or 0) > 90 / (1 + 0.2 * lvl(s, "broker")) and n < L.Slots(s, ci) then
			l.last[k] = now
			local o = makeOffer(s, ci)
			if o then
				table.insert(l.offers, o)
			end
		end
	end
	-- web runLogi: each hub takes offers by its own policy (trPick) while trucks are free; "off" hubs are left to manual
	if lvl(s, "dispatch") > 0 and l.auto ~= false then
		for _, ci in ipairs(hubs) do
			local pol = L.HubPol(s, ci)
			if pol ~= "off" then
				local guard = 0
				while L.Room(s, ci) > 0 and guard < 100 do
					guard += 1
					local o = L.Pick(s, ci, pol)
					if not (o and L.Accept(s, o.id)) then
						break
					end
				end
			end
		end
	end
	return log
end

-- web hubPol: the hub's own policy; unset (or unknown, web hubFix) falls back to Best pay with Dispatch software, else Manual only
function L.HubPol(s, ci)
	local hub = ((L.LG(s).hub or {})[tostring(ci)]) or {}
	local p = hub.pol
	if type(p) == "string" and p ~= "" and L.TPOLK[p] then
		return p
	end
	return lvl(s, "dispatch") > 0 and "pay" or "off"
end
-- web trPick 6445: which offer of hub ci the policy takes first (nil for "off" or no offers). Ties keep board order (stable).
function L.Pick(s, ci, pol)
	local key
	if pol == "pay" then
		key = function(o)
			return -o.pay
		end
	elseif pol == "rate" then
		key = function(o)
			return -o.pay / L.JobSec(s, o)
		end
	elseif pol == "near" then
		key = function(o)
			return o.km
		end
	elseif pol == "fast" then
		key = function(o)
			return L.JobSec(s, o)
		end
	else
		return nil
	end
	local best, bk = nil, nil
	for _, o in ipairs(L.LG(s).offers or {}) do
		if o.from == ci then
			local k = key(o)
			if best == nil or k < bk then
				best, bk = o, k
			end
		end
	end
	return best
end
-- web data-txp change handler 12193: only for a hub you own, only with Dispatch software, only a known policy
function L.SetPol(s, ci, p)
	ci = tonumber(ci)
	if type(p) ~= "string" or not L.TPOLK[p] then
		return false, "Unknown policy"
	end
	if not (ci and table.find(L.Hubs(s), ci)) then
		return false, "Own a Trucking company here first"
	end
	if lvl(s, "dispatch") <= 0 then
		return false, "Buy Dispatch software first"
	end
	L.HB(s, ci).pol = p
	return true, ("Dispatch policy: %s"):format(L.TPOLK[p])
end

return L

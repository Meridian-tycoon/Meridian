-- Retail businesses (the web game's BIZ list: carts, shops, restaurants, hotels...).
-- A Luau copy of index.html cost(), upCost(), uVal(), bonus(), profit() / _profitM() and bizWage(), with menus (MENUS, menuG), city
-- managers, rivals (compMult, buyouts), depot supplies, events (World.EvMult), laws (Gov.Mult), pandemics (Civil.BizMult),
-- marketing campaigns and burnout (Marketing.Mult / Marketing.Burnout, web mktMult / burnout).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local World = require(Shared:WaitForChild("World"))
local WX = require(Shared:WaitForChild("WorldExtras"))
local Gov = require(Shared:WaitForChild("Gov"))
local Research = require(Shared:WaitForChild("Research"))
local Supermarket = require(Shared:WaitForChild("Supermarket"))

local Retail = {}
Retail.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
Retail.DEMAND = { 0.7, 0.85, 1, 1.25, 1.6 }
Retail.MAXLV = 5
Retail.WAGECUT = 0.95
Retail.ONE_PER_CITY = { airport = true, rail = true, port = true }
Retail.CARTS = { cart = true, coffeecart = true, icecream = true, taco = true, pretzel = true, noodle = true, smoothie = true }
Retail.HIDDEN = {}
-- Menus for carts and restaurants: gross x g, supplies x u (MENUS). Switching costs 5% of the price.
Retail.MENUS = {
	cart = {
		{ id = "hot", n = "Classic hot dogs", g = 1, u = 1, d = "Cheap and steady. The default." },
		{ id = "taco", n = "Tacos", g = 1.02, u = 1.1, small = 0.14, d = "Street favourite: +14% sales in small towns (size 1-2)." },
		{ id = "burg", n = "Gourmet burgers", g = 1.06, u = 1.35, big = 0.14, d = "Big tickets: +14% sales in big cities and real booms." },
		{ id = "vegan", n = "Vegan bowls", g = 0.9, u = 0.72, slump = 0.3, d = "Lean on supplies; holds up in slumps (+30%)." },
	},
	rest = {
		{ id = "diner", n = "Diner classics", g = 1, u = 1, d = "Reliable. The default." },
		{ id = "steak", n = "Steakhouse", g = 1.05, u = 1.3, slump = 0.25, d = "Loyal regulars: +5% sales, +25% more in slumps." },
		{ id = "pizza", n = "Pizzeria", g = 0.88, u = 0.75, small = 0.15, d = "Cheap dough; town favourite: +15% sales in small towns (size 1-2)." },
		{ id = "fine", n = "Fine dining", g = 1.04, u = 1.4, big = 0.16, d = "Top prices: +16% sales in big cities and real booms." },
	},
}
Retail.MENU_SW = 0.05
function Retail.MenuOf(x)
	local m = Retail.MENUS[x.k]
	if not m then
		return nil
	end
	for _, o in ipairs(m) do
		if o.id == x.menu then
			return o
		end
	end
	return m[1]
end
function Retail.MenuG(x, c, s)
	local m = Retail.MenuOf(x)
	if not m then
		return 1
	end
	local e = (s and s.events or {})[tostring(x.city)]
	local boom, slump = e and e.m >= 1.5, e and e.m < 1
	return m.g + ((m.small and (c.size or 3) <= 2) and m.small or 0) + ((m.big and ((c.size or 3) >= 5 or boom)) and m.big or 0) + ((m.slump and slump) and m.slump or 0)
end
-- City manager: +20% sales for every shop in the city; incidents cost 40% less.
function Retail.MgrCost(c, perk)
	return math.floor(20000 * Retail.PRICE[c.size or 3] * (perk or 1) + 0.5)
end

-- Supplies (SUP): units used per hour at level 1, cost per unit (× city price).
Retail.SUP = {
	cart = { u = "servings", r = 29, c = 0.91, n = "Sausages, buns and toppings" },
	coffeecart = { u = "cups", r = 35, c = 0.77, n = "Beans, milk and cups" },
	icecream = { u = "scoops", r = 32, c = 0.7, n = "Ice cream tubs and cones" },
	taco = { u = "tacos", r = 46, c = 0.98, n = "Tortillas, meat and salsa" },
	pretzel = { u = "pretzels", r = 26, c = 0.63, n = "Dough, salt and mustard" },
	noodle = { u = "bowls", r = 35, c = 0.91, n = "Noodles, broth and toppings" },
	smoothie = { u = "cups", r = 29, c = 0.84, n = "Fruit, yoghurt and cups" },
	kiosk = { u = "cups", r = 160, c = 1.0, n = "Coffee beans, milk and cups" },
	shop = { u = "stock units", r = 200, c = 2.0, n = "Wholesale groceries" },
	gasstation = { u = "kL of fuel", r = 20, c = 45, n = "Fuel" },
	rest = { u = "meals", r = 120, c = 8, n = "Fresh ingredients" },
}
Retail.TENANT = { apt = true, office = true } -- tenant-run: no staff needed
Retail.SELF_RATE = 0.6
Retail.AUTO_FEE = 1.1
function Retail.UseRate(x, c)
	local S = Retail.SUP[x.k]
	if not S then
		return 0
	end
	local m = Retail.MenuOf(x)
	return S.r * (1 + 0.55 * ((x.level or 1) - 1)) * (m and m.u or 1)
end
-- web unitCost: fuel businesses pay the city's market fuel price px(c, "fuel"); the rest SUP c × city price
function Retail.UnitCost(x, c)
	if x.k == "gasstation" and Data.Goods.fuel then
		return Data.Goods.fuel.price * require(Shared:WaitForChild("Economy")).CityF("fuel", c)
	end
	return Retail.SUP[x.k].c * Retail.PRICE[c.size or 3]
end

-- Rivals (RIVALS / RIVAL_START). Invented names in the same industries as the web's real companies (Mark, 2026-12-12: no real brand names on Roblox).: each rival in a city cuts sales 13% (floor 60%).
Retail.RIVALS = {
	{ n = "Bramble Mart", col = "0071ce", cap = 996 },
	{ n = "Parcelia", col = "ff9900", cap = 2760 },
	{ n = "Kaizo Motors", col = "eb0a1e", cap = 254 },
	{ n = "Harbor Petroleum", col = "e0a800", cap = 278 },
	{ n = "Lumen Devices", col = "3a3a3c", cap = 5080 },
	{ n = "Nordwave Lines", col = "42b0d5", cap = 51 },
	{ n = "Granite Hall Bank", col = "7a5c3a", cap = 836 },
	{ n = "Alpenrose Foods", col = "0b8f8c", cap = 267 },
}
Retail.RIVAL_START = { { 7, 5, 8, 1 }, { 2, 3, 13, 36 }, { 39, 3, 16, 38 }, { 13, 7, 18, 27 }, { 4, 3, 36, 39 }, { 19, 32, 36, 18 }, { 3, 13, 35, 39 }, { 14, 11, 3, 29 } }
Retail.RIVAL_MAXC = 10
-- Web city ids are 0-based; Roblox city indexes are 1-based.
function Retail.Rivals(s)
	if type(s.rivals) ~= "table" or #s.rivals ~= #Retail.RIVALS then
		s.rivals = {}
		for i, r in ipairs(Retail.RIVALS) do
			local cs = {}
			for _, id in ipairs(Retail.RIVAL_START[i]) do
				if Data.Cities[id + 1] then
					table.insert(cs, id + 1)
				end
			end
			s.rivals[i] = { nw = r.cap * 1e9, cities = cs }
		end
	end
	return s.rivals
end
function Retail.RivalsIn(s, ci)
	local n = {}
	for i, r in ipairs(s.rivals or {}) do
		for _, x in ipairs(r.cities) do
			if x == ci then
				table.insert(n, i)
			end
		end
	end
	return n
end
function Retail.CompMult(s, ci)
	-- web compMult: × wfFeudHit (a company feuding with you, Shared/WarFund.lua)
	return math.max(0.6, 1 - 0.13 * #Retail.RivalsIn(s or {}, ci)) * (s and s.wf and require(script.Parent:WaitForChild("WarFund")).FeudHit(s, ci) or 1)
end
function Retail.BuyoutCost(c, s)
	return math.floor(30000 * Retail.PRICE[c.size or 3] * (1 + (s.days or 0) / 40) + 0.5)
end
-- web rivalSeed / rivalOld / rvk (730)
function Retail.RivalSeed(i)
	return math.floor(Retail.RIVALS[i].cap * 1e9 + 0.5)
end
function Retail.Rvk(i)
	return Retail.RivalSeed(i) / math.floor(5000 * math.sqrt(Retail.RIVALS[i].cap) + 0.5)
end
-- web expansion cap (simDay 4078): min(RIVAL_MAXC, 5 + floor(nw / rvk / 120000)) cities
function Retail.RivalCap(r, i)
	return math.min(Retail.RIVAL_MAXC, 5 + math.floor(r.nw / Retail.Rvk(i) / 120000))
end
-- web buyout (1200): the rival's net worth drops by cost × 0.5 × rvk, never under 35% of its seed
function Retail.RivalBuyout(r, i, k)
	r.nw = math.max(Retail.RivalSeed(i) * 0.35, r.nw - k * 0.5 * Retail.Rvk(i))
end
-- web hire (6483) / lxExec (11708): a carrier fee paid to rival i adds fee x rvk to its net worth (cap NWCAP 1e14)
function Retail.RivalFee(s, i, fee)
	local r = Retail.Rivals(s)[i]
	if r and Retail.RIVALS[i] and (tonumber(fee) or 0) > 0 then
		r.nw = math.min(1e14, (tonumber(r.nw) or Retail.RivalSeed(i)) + fee * Retail.Rvk(i))
	end
end
-- Shared world rivals (web wrShared / wrMirror 755): the dev account's server publishes {i, nw, c, cs} to meridia_world_v1 key rivals;
-- every other save mirrors it (Retail.Shared[s] while this server holds the list) and skips its own rival growth (web simDay 4077, wfApply 5158).
-- s.rbo[i] = city ids bought out locally, kept out of the mirror until the master drops that branch.
Retail.Shared = setmetatable({}, { __mode = "k" })
function Retail.Mirror(s, list, quiet)
	if type(list) ~= "table" or #list ~= #Retail.RIVALS then
		return {}
	end
	local log = {}
	local rv = Retail.Rivals(s)
	s.rbo = type(s.rbo) == "table" and s.rbo or {}
	local owned = {}
	for _, x in ipairs(s.shops or {}) do
		owned[x.city] = true
	end
	local any = false
	for _, x in ipairs(list) do
		local i = tonumber(type(x) == "table" and x.i)
		local r = i and rv[i]
		if r and type(x.cs) == "table" then
			any = true
			local nw = tonumber(x.nw)
			if nw and nw == nw and nw >= Retail.RivalSeed(i) * 0.3 then
				r.nw = math.min(1e14, nw)
			end
			local sh, seen = {}, {}
			for _, id in ipairs(x.cs) do
				id = tonumber(id)
				if id and id % 1 == 0 and Data.Cities[id] and not seen[id] and #sh < Retail.RIVAL_MAXC then
					seen[id] = true
					table.insert(sh, id)
				end
			end
			local key = tostring(i)
			local bo, bset = {}, {}
			for _, id in ipairs(type(s.rbo[key]) == "table" and s.rbo[key] or {}) do
				if seen[id] and not bset[id] then
					bset[id] = true
					table.insert(bo, id)
				end
			end
			s.rbo[key] = #bo > 0 and bo or nil
			local had = {}
			for _, id in ipairs(r.cities) do
				had[id] = true
			end
			local nc = {}
			for _, id in ipairs(sh) do
				if not bset[id] then
					table.insert(nc, id)
					if not quiet and not had[id] and owned[id] then
						table.insert(log, ("%s opened in your city %s"):format(Retail.RIVALS[i].n, Data.Cities[id].name))
					end
				end
			end
			r.cities = nc
		end
	end
	if any then
		Retail.Shared[s] = true
	end
	return log
end
-- web buyout 1200: a buy-out under the shared world is remembered in s.rbo
function Retail.RboAdd(s, i, ci)
	if Retail.Shared[s] then
		s.rbo = type(s.rbo) == "table" and s.rbo or {}
		local key = tostring(i)
		s.rbo[key] = type(s.rbo[key]) == "table" and s.rbo[key] or {}
		table.insert(s.rbo[key], ci)
	end
end
function Retail.RivalHour(s)
	local log = {}
	if Retail.Shared[s] then
		return log -- web simDay: no local rival growth while the world rivals are mirrored
	end
	local owned = {}
	for _, x in ipairs(s.shops or {}) do
		owned[x.city] = true
	end
	for i, r in ipairs(Retail.Rivals(s)) do
		r.nw = math.min(1e14, math.floor(r.nw * (1.001 + math.random() * 0.003) + 2000 * Retail.Rvk(i) + 0.5)) -- web simDay 4077
		if math.random() < 0.06 and #r.cities < Retail.RivalCap(r, i) then
			local has = {}
			for _, x in ipairs(r.cities) do
				has[x] = true
			end
			local opts = {}
			for ci in pairs(owned) do
				if not has[ci] then
					table.insert(opts, ci)
				end
			end
			if not (#opts > 0 and math.random() < 0.1) then
				opts = {}
				for ci in ipairs(Data.Cities) do
					if not has[ci] then
						table.insert(opts, ci)
					end
				end
			end
			if #opts > 0 then
				local ci = opts[math.random(#opts)]
				table.insert(r.cities, ci)
				if owned[ci] then
					table.insert(log, ("%s opened in your city %s"):format(Retail.RIVALS[i].n, Data.Cities[ci].name))
				end
			end
		end
	end
	return log
end

-- Run shops for h real hours: staff or self-run, supplies used, auto-restock (shopStep).
-- Goods some shops take from your depot in their city each hour (USE, per level). Stocked: +35%.
Retail.USE = { cart = { burgers = 2 }, coffeecart = { bread = 1 }, icecream = { bread = 1 }, taco = { beef = 1, bread = 1 }, pretzel = { bread = 2 }, noodle = { beef = 1 }, smoothie = { bread = 1 }, kiosk = { bread = 3 }, shop = { bread = 4 }, rest = { burgers = 5, beef = 3 }, hotel = { bread = 8 }, pharmacy = { medicine = 2 }, cardealer = { cars = 1 } }
Retail.GAS_FULL_H, Retail.GAS_FULL_B = 6, 0.8
function Retail.DepotF(x)
	if x.k == "gasstation" then
		return x.full and 1 + Retail.GAS_FULL_B or 1
	end
	if not Retail.USE[x.k] then
		return 1
	end
	return 1 + 0.35 * (x.dsup or 0)
end
local function depotUse(s, x, h)
	local U = Retail.USE[x.k]
	if not U then
		return
	end
	local inv = (s.inv or {})[tostring(x.city)]
	if not inv then
		x.dsup = 0
		return
	end
	local lv = x.level or 1
	local function take(g, q)
		local t = math.min(inv[g] or 0, q)
		if t > 0 then
			inv[g] -= t
			if inv[g] < 1e-6 then
				inv[g] = nil
			end
		end
		return t
	end
	local f = 1
	for g, q in pairs(U) do
		f = math.min(f, (inv[g] or 0) / (q * lv * h))
	end
	for g, q in pairs(U) do
		take(g, q * lv * h * f)
	end
	x.dsup = f
end

-- web ORDER_MIN / MGR_WAIT / shopStep manager restock / stockAlerts (STAL_T, STAL_R, STAL_CD)
Retail.ORDER_S, Retail.MGR_WAIT, Retail.SHORT_CD = 180, 3600, 3 * 3600
Retail.STAL_T, Retail.STAL_R, Retail.STAL_CD = { { 2, "critical" }, { 6, "low" } }, { ok = 0, low = 1, critical = 2, empty = 3 }, 2 * 3600
function Retail.HasMgr(s, ci)
	return type(s.mgr) == "table" and s.mgr[tostring(ci)] ~= nil and s.mgr[tostring(ci)] ~= false
end
-- web stockTier
function Retail.Tier(x, c)
	local have = x.stock or 0
	if have < 1e-6 then
		return "empty", 0
	end
	local r = Retail.UseRate(x, c)
	if r <= 0 then
		return "ok", math.huge
	end
	local hrs = have / r
	for _, t in ipairs(Retail.STAL_T) do
		if hrs <= t[1] then
			return t[2], hrs
		end
	end
	return "ok", hrs
end
-- web stockAlerts: warn only when a business gets worse; the same tier not again within STAL_CD; covered by an order / manager
function Retail.Alerts(s, now, out)
	for _, x in ipairs(s.shops or {}) do
		local c, b = Data.Cities[x.city], Retail.ByKey[x.k]
		if c and b and Retail.SUP[x.k] then
			x.al = type(x.al) == "table" and x.al or { t = "ok", n = {} }
			local a = x.al
			a.n = type(a.n) == "table" and a.n or {}
			if (x.stock or 0) > 0 then
				a.had = 1
			end
			if a.had then
				local tier, hrs = Retail.Tier(x, c)
				if tier == "ok" then
					a.t = "ok"
				elseif Retail.STAL_R[tier] > (Retail.STAL_R[a.t] or 0) then
					local mgrOn = Retail.HasMgr(s, x.city) and x.auto and not x.ms
					local covered = x.ord ~= nil or mgrOn
					if not ((tier ~= "empty" and covered) or (tier == "empty" and x.k == "gasstation" and mgrOn)) then
						a.t = tier
						if tier == "empty" or now - (a.n[tier] or 0) >= Retail.STAL_CD then
							a.n[tier] = now
							local nm = x.cn or b.name
							local dur = hrs < 1 and (math.floor(hrs * 60 + 0.5) .. " min") or ("%.1f h"):format(hrs)
							table.insert(out, tier == "empty" and ("Out of stock: %s in %s has stopped selling%s"):format(nm, c.name, (x.auto and not Retail.HasMgr(s, x.city)) and " (auto-restock needs a city manager: hire one in the city's Staff tab)" or "") or tier == "critical" and ("Stock critical: %s in %s runs out in ~%s"):format(nm, c.name, dur) or ("Low stock: %s in %s has ~%s left"):format(nm, c.name, dur))
						end
					end
				end
			end
		end
	end
end
-- web supplier order: stock arrives after ORDER_MIN real minutes
-- half: own trucks deliver in half the time (web ORDER_MIN*60000*(own?.5:1))
function Retail.Order(x, q, now, half)
	x.ord = type(x.ord) == "table" and x.ord or {}
	table.insert(x.ord, { q = q, arr = now + Retail.ORDER_S * (half and 0.5 or 1) })
end
-- web supMode / supHtml: "hire" (default) = a carrier delivers stock orders for a 6% fee; "own" with your own trucking
-- company in that city = free and half the time (no trucking there falls back to the hired carrier)
Retail.CARRIER_FEE = 1.06
function Retail.OwnSup(s, ci)
	if not (s and s.supMode == "own") then
		return false
	end
	for _, x in ipairs(s.shops or {}) do
		if x.k == "trucking" and x.city == ci then
			return true
		end
	end
	return false
end
function Retail.SupFee(s, ci)
	return Retail.OwnSup(s, ci) and 1 or Retail.CARRIER_FEE
end
-- web shopStep manager half: a city manager AND the business's auto switch; under 2 h of stock buy 6 h as a supplier order
-- (+10% fee, Staff.Fee); gas stations take free depot fuel first and buy at the market only after MGR_WAIT empty;
-- short cash: "Manager couldn't restock ..." at most once per 3 game days
local function mgrRestock(s, x, c, rate, now, msgs)
	if not (Retail.HasMgr(s, x.city) and x.auto) or x.ord then
		x.me = nil
		return 0
	end
	local stk = x.stock or 0
	if stk > 0.5 then
		x.me = nil
	elseif not x.me then
		x.me = now
	end
	if stk >= rate * 2 then
		x.ms = nil
		return 0
	end
	local q = math.floor(rate * 6 + 0.5)
	if q <= 0 then
		return 0
	end
	local fee = require(Shared:WaitForChild("Staff")).Fee(s)
	local dep, inv = 0, nil
	if x.k == "gasstation" then
		inv = (s.inv or {})[tostring(x.city)]
		dep = math.min(q, math.floor(inv and inv.fuel or 0))
		if not x.me or now - x.me < Retail.MGR_WAIT then
			if dep > 0 then
				inv.fuel -= dep
				if inv.fuel < 1e-6 then
					inv.fuel = nil
				end
				x.stock = stk + dep
				x.me = nil
			end
			return 0
		end
	end
	local buy = q - dep
	-- web gxRestock: player lots in this city first (live ticks only; the server sets Retail.GxHook). "busy" = a buy for this
	-- business is still going through; true = one started (its stock lands when it settles)
	if Retail.live and Retail.GxHook and buy >= 1 then
		local r = Retail.GxHook(s, x, c, buy)
		if r == "busy" then
			return 0
		elseif r then
			if dep > 0 then
				inv.fuel -= dep
				if inv.fuel < 1e-6 then
					inv.fuel = nil
				end
				x.stock = stk + dep
			end
			x.ms = nil
			return 0
		end
	end
	local cost = buy * Retail.UnitCost(x, c) * fee
	if s.cash < cost then
		if not x.ms or now - x.ms > Retail.SHORT_CD then
			x.ms = now
			local b = Retail.ByKey[x.k]
			table.insert(msgs, ("Manager couldn't restock %s in %s: needs $%s"):format(x.cn or (b and b.name) or x.k, c.name, cost < 100 and ("%.2f"):format(cost) or tostring(math.floor(cost + 0.5))))
		end
		return 0
	end
	x.ms = nil
	s.cash -= cost
	local St = require(Shared:WaitForChild("Staff"))
	if St.Sav then
		St.Sav(s, "log", cost * (1.1 / fee - 1), now) -- web ofSav("log", cost x (1.1 / mf - 1))
	end
	if dep > 0 then
		inv.fuel -= dep
		if inv.fuel < 1e-6 then
			inv.fuel = nil
		end
		x.stock = stk + dep
	end
	if buy > 0 then
		Retail.Order(x, buy, now)
	end
	return cost
end

-- Roblox migration: auto-restock used to run without a city manager (and gas stations always took depot fuel). Tell each
-- player once per city (s.rsMig[city]) where they have auto on but no manager.
function Retail.MigNote(s, msgs)
	s.rsMig = type(s.rsMig) == "table" and s.rsMig or {}
	local gas = {}
	for _, x in ipairs(s.shops or {}) do
		local k = tostring(x.city)
		if x.auto and Retail.SUP[x.k] and Data.Cities[x.city] and not s.rsMig[k] and not Retail.HasMgr(s, x.city) then
			gas[k] = math.max(gas[k] or 1, x.k == "gasstation" and 2 or 1)
		end
	end
	for k, v in pairs(gas) do
		s.rsMig[k] = true
		table.insert(msgs, ("Auto-restock in %s now needs a city manager (hire one in the city's Staff tab)%s"):format(Data.Cities[tonumber(k)].name, v == 2 and "; gas stations no longer take depot fuel without one" or ""))
	end
end
-- returns cash spent and a list of log lines (manager short of cash, stock alerts)
function Retail.Step(s, h, now)
	Retail.live = now == nil -- web runShops t >= now - 60000: offline catch-up never buys from players
	now = now or os.time()
	local spent, msgs = 0, {}
	Retail.MigNote(s, msgs)
	for _, x in ipairs(s.shops or {}) do
		local c = Data.Cities[x.city]
		local op = 1
		if x.nostaff and not Retail.TENANT[x.k] then
			op = 0
			-- web shopStep: self-run only while you are present (S.loc, not on a trip)
			if not s.trip and require(Shared:WaitForChild("Travel")).Loc(s) == x.city then
				local b = Retail.ByKey[x.k]
				local W = Retail.Wage(b, c, x.level or 1, s, x.city)
				local save = x.opf
				x.opf, x.nostaff = 1, nil
				local G = Retail.Profit(x, s, 1) + W
				x.opf, x.nostaff = save, true
				op = G > 0 and math.max(0, math.min(Retail.SELF_RATE, 0.9 * (1 - 0.75 * W / G))) or 0
			end
		end
		if Retail.SUP[x.k] then
			local rate = Retail.UseRate(x, c)
			x.stock = x.stock or rate * 12
			-- web: supplier deliveries that are due
			if type(x.ord) == "table" then
				local keep = {}
				for _, o in ipairs(x.ord) do
					if type(o) == "table" and now >= (tonumber(o.arr) or 0) then
						x.stock += math.max(0, tonumber(o.q) or 0)
					elseif type(o) == "table" then
						table.insert(keep, o)
					end
				end
				x.ord = #keep > 0 and keep or nil
			end
			spent += mgrRestock(s, x, c, rate, now, msgs)
			local need = rate * op * h
			local f = need > 0 and math.min(1, x.stock / need) or 0
			x.stock = math.max(0, x.stock - need * f)
			x.opf = op * (need > 0 and f or (x.stock > 0 and 1 or 0))
			x.full = (x.k == "gasstation" and rate > 0 and x.stock >= rate * Retail.GAS_FULL_H) or nil
		else
			x.opf = op
		end
		depotUse(s, x, h)
	end
	Retail.Alerts(s, now, msgs)
	return spent, msgs
end

Retail.ByKey = {}
for _, b in ipairs(Data.Biz) do
	Retail.ByKey[b.key] = b
end

function Retail.Cost(b, c)
	return math.floor(b.cost * 1.3 * Retail.PRICE[c.size or 3] + 0.5)
end
function Retail.UpCost(b, c, lv)
	return math.floor(Retail.Cost(b, c) * 0.8 * (Retail.CARTS[b.key] and 1.5 or 1.4) ^ (lv - 1) + 0.5)
end
-- web CITYCAP.biz / bizCount: units of every type (k = nil) or of one type in one city
Retail.CITYCAP = 250
function Retail.Count(s, ci, k)
	local n = 0
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and (k == nil or x.k == k) then
			n += 1
		end
	end
	return n
end
-- web xuCost (XFREE 20): with n units of the type already in the city, the next one costs +3% of the base per unit past 20
Retail.XFREE = 20
function Retail.XCost(b, c, s, ci)
	return math.floor(Retail.Cost(b, c) * (1 + math.max(0, Retail.Count(s, ci, b.key) - Retail.XFREE) * 0.03) + 0.5)
end
-- web renting (index.html ~791): RENT = value / 60 per hour, FIT = 20% fit-out paid up front; transport hubs (tr) pay at most 80%
-- of baseline Lv1 profit. x.ls marks a rented unit (web S.lease[city][k]); one lease per type per city, like the web.
Retail.RENT, Retail.FIT = 1 / 60, 0.2
Retail.TR = { taxico = true, busline = true, trucking = true, rail = true, port = true, airline = true, airport = true } -- web BIZ tr:1
-- web rentBase
function Retail.RentBase(b, c)
	local sz = c.size or 3
	local f = (b.key == "airport" or b.key == "airline") and (sz >= 5 and 1.25 or sz <= 2 and 0.8 or 1) or 1
	return math.floor(b.gross * 0.85 * f * Retail.DEMAND[sz] - b.up * 1.15 * Retail.PRICE[sz] + 0.5)
end
-- web bizRent; potential(b,c,1) = this city's Lv1 profit (Retail.Profit of a fresh unit)
function Retail.Rent(b, c, ci, s)
	local r = math.floor(Retail.Cost(b, c) * Retail.RENT + 0.5)
	if not Retail.TR[b.key] then
		return r
	end
	local pot = Retail.Profit({ k = b.key, city = ci, level = 1 }, s, 1)
	return math.max(0, math.min(r, math.floor(math.min(Retail.RentBase(b, c), pot) * 0.8 + 0.5)))
end
-- web rentTotal (shop half): rented units pay rent, not in an uninhabitable city
function Retail.RentTotal(s)
	local r = 0
	for _, x in ipairs(type(s.shops) == "table" and s.shops or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
		if x.ls and b and c and not (s.unh and require(Shared:WaitForChild("Civil")).Unh(s, x.city)) then
			r += Retail.Rent(b, c, x.city, s)
		end
	end
	return r
end
function Retail.Leased(s, ci, k)
	for _, x in ipairs(type(s.shops) == "table" and s.shops or {}) do
		if x.ls and x.city == ci and x.k == k then
			return x
		end
	end
	return nil
end
-- Resale value: 75% of everything paid in (web uVal: a rented unit counts only its fit-out).
function Retail.Value(b, c, lv, ls)
	local x = Retail.Cost(b, c) * (ls and Retail.FIT or 1)
	for l = 1, lv - 1 do
		x += Retail.UpCost(b, c, l)
	end
	return x * 0.75
end
function Retail.Bonus(b, c, s)
	local k, size = b.key, c.size or 3
	if k == "airport" then
		local airline = false
		for _, x in ipairs(s and s.shops or {}) do
			if x.k == "airline" and Data.Cities[x.city] == c then
				airline = true
			end
		end
		return airline and 1.2 or (size >= 5 and 1.25 or size <= 2 and 0.8 or 1)
	elseif k == "airline" then
		return size >= 5 and 1.25 or size <= 2 and 0.8 or 1
	elseif k == "hotel" and size >= 4 then
		return 1.3
	elseif k == "apt" and size <= 2 then
		return 1.1
	end
	return 1
end
function Retail.Wage(b, c, lv, s, ci, x)
	return (x and x.nostaff and not Retail.TENANT[b.key] and 0.25 or 1) * Retail.WAGECUT * b.up * 1.15 * Retail.PRICE[c.size or 3] * ((s and s.bonus or {})[tostring(ci)] and 1.25 or 1) * (1 + 0.15 * (lv - 1)) * (s and Research.Wage(s) or 1)
end
-- Profit per real hour (one game day on the web). hqMult: HQ network and staff bonus.
function Retail.Profit(x, s, hqMult)
	local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
	if not (b and c) then
		return 0
	end
	local lv = x.level or 1
	if s and s.unh and require(Shared:WaitForChild("Civil")).Unh(s, x.city) then
		return 0
	end
	local mgr = ((s and s.mgr or {})[tostring(x.city)] and 1.2 or 1) * (x.opf or 1) * Retail.CompMult(s, x.city)
	local m = b.gross * (x.gm or 1) * require(Shared:WaitForChild("Civil")).BizMult(s, x.k) * require(Shared:WaitForChild("Bazaar")).ShopMult(s, x.k, x.city) * require(Shared:WaitForChild("Staff")).ShopMult(s, x) * Retail.MenuG(x, c, s) * 0.85 * Retail.Bonus(b, c, s) * Retail.DEMAND[c.size or 3] * World.EvMult(s or {}, x.city) * mgr * Retail.DepotF(x) * (s and Research.Biz(s, x.k) or 1) * (x.k == "smkt" and s and Supermarket.Mult(s, x.city) or 1) * (s and WX.Mult(s, x.city, x.k) * Gov.Mult(s, c, x.k) * (1 + math.min(0.5, (s.sats or 0) * 0.005)) or 1) * (hqMult or 1) * (s and require(Shared:WaitForChild("Council")).Biz(s, x.k) or 1) * (s and require(Shared:WaitForChild("Antitrust")).Mult(s, x.city) or 1)
	-- web mktMult (marketing campaigns) and burnout (mood need under 15)
	if s then
		local MK = require(Shared:WaitForChild("Marketing"))
		m *= MK.Mult(s, x.city) * MK.Burnout(s)
		m *= require(Shared:WaitForChild("GrandOpen")).Mult(x) -- grand opening ceremony boost (Shared/GrandOpen.lua)
	end
	return math.floor(m * (1 + 0.55 * (lv - 1)) - Retail.Wage(b, c, lv, s, x.city, x) * (x.um or 1) * require(Shared:WaitForChild("Staff")).WageMult(x) - (x.k == "smkt" and s and Supermarket.Wage(s, x.city) or 0) + 0.5)
end
-- Why this business can't be opened here ("" if it can).
function Retail.Block(b, c, ci, s)
	if Retail.HIDDEN[b.key] then
		return "Needs a licence (coming to Roblox)"
	end
	if s and Gov.Ban(s, c, b.key) then
		return "Gambling is banned in " .. c.country
	end
	-- web bizBlock: ONE_PER_CITY and CITYCAP.biz (250 units per city) are skipped for the dev account (capDev)
	if s and not s.devp then
		if Retail.ONE_PER_CITY[b.key] and Retail.Count(s, ci, b.key) > 0 then
			return "Only 1 " .. string.lower(b.name) .. " per city"
		end
		if Retail.Count(s, ci) >= Retail.CITYCAP then
			return ("Max %d businesses per city in %s"):format(Retail.CITYCAP, c.name)
		end
	end
	-- web bizBlock: uninhabitable (ICBM fallout) or being rebuilt (Civil.Block). s.nociv skips it (Brands' daily offer pool, which
	-- must come out the same on client and server; the server checks Civil.Block when an offer is signed)
	local why = (s and not s.nociv) and require(Shared:WaitForChild("Civil")).Block(s, ci) or ""
	if why ~= "" then
		return why
	end
	-- web: hasAirport (size >= 2, index.html:17132); seaports need size 3+
	if b.key == "airport" and (c.size or 3) < 2 then
		return c.name .. " has no airport site"
	end
	if b.key == "port" and (c.size or 3) < 3 then
		return "Seaports need a size 3+ city"
	end
	return ""
end

return Retail

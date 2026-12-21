-- Server action handlers for shops (Retail), land sites and logistics centers, moved out of Main.server.lua (size limit).
-- Sites.Install(handlers) adds them to Main's handler table; every handler is (player, s, ...) and validates its own input.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))
local Retail = require(Shared:WaitForChild("Retail"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Research = require(Shared:WaitForChild("Research"))
local LC = require(Shared:WaitForChild("LogiCenter"))
local Travel = require(Shared:WaitForChild("Travel"))

local Sites = {}
local function More()
	return require(Shared:WaitForChild("More"))
end

-- web govOK + action sell: government goods (armored vehicles, engines, satellites, moon goods) sell at their fixed price to
-- government buyers in size 4+ cities, with the Defense contractor licence (govlic) and an HQ there. Launches never sell (noSell).
-- noHq: the logistics center sale (web lcSell) checks govOK only, not the HQ
function Sites.GovWhy(s, good, ci, noHq)
	local g, c = Data.Goods[good], Data.Cities[ci]
	if not (g and g.gov and c) then
		return nil
	end
	if good == "launches" then
		return "Orbital launches can't be sold. Launch them from the Space app"
	end
	if not Research.Has(s, "govlic") then
		return "Research the Defense contractor licence to sell this"
	end
	if (c.size or 3) < 4 then
		return "Government buyers are only in cities of size 4+"
	end
	if not noHq and not require(Shared:WaitForChild("HQ")).Has(s, c) then
		return "Government contracts need a registered company: open an HQ here"
	end
	return nil
end
-- web sellGood: sells qty from the city depot; the tariff/war siteLaw applies to the sale price (not to site output)
-- web depth / S.px / driftPrices: per-player, per-city market depth. Selling q pushes the city's price factor m down
-- (m1 = max(0.4, m0 x e^(-q / depth))) and the sale is paid at the average (m0 + m1) / 2; buying pushes it up (cap 1.6).
-- Once a game day the factor drifts 12% back toward 1 with a ±4% wobble (web simDay -> driftPrices).
function Sites.Depth(c, good)
	local t = Data.Goods[good] and Data.Goods[good].tier
	return (t == "raw" and 3000 or t == "mid" and 800 or 400) * (0.5 + 0.3 * ((c and c.size) or 3))
end
function Sites.Px(s, ci)
	s.px = type(s.px) == "table" and s.px or {}
	local k = tostring(ci)
	s.px[k] = type(s.px[k]) == "table" and s.px[k] or {}
	return s.px[k]
end
-- returns the price factor average and the new factor for selling (sign -1) or buying (+1) q units
function Sites.PxMove(s, ci, good, q, sign)
	local p = Sites.Px(s, ci)
	local m0 = tonumber(p[good]) or 1
	local d = Sites.Depth(Data.Cities[ci], good)
	local m1 = sign < 0 and math.max(0.4, m0 * math.exp(-q / d)) or math.min(1.6, m0 * math.exp(q / d))
	return (m0 + m1) / 2, m1, p
end
function Sites.Drift(s, now, rnd)
	if type(s.px) ~= "table" then
		return
	end
	local h = math.floor((now or os.time()) / 3600)
	if s.pxH == h then
		return
	end
	local n = s.pxH and math.clamp(h - s.pxH, 1, 30) or 1
	s.pxH = h
	rnd = rnd or math.random
	for ck, p in pairs(s.px) do
		if type(p) == "table" then
			for g, m in pairs(p) do
				m = tonumber(m) or 1
				for _ = 1, n do
					m += (1 - m) * 0.12
					m = math.clamp(m * (1 + (rnd() - 0.5) * 0.08), 0.4, 1.6)
				end
				p[g] = math.abs(m - 1) < 0.005 and nil or m
			end
			if next(p) == nil then
				s.px[ck] = nil
			end
		end
	end
end
-- web sellGood: sells qty from the city depot at the depth-averaged price; the tariff/war siteLaw applies to the sale price.
-- street = true (web action sell without an HQ in the city): at most 20 units, paid 70%.
function Sites.SellGood(s, good, qty, ci, street)
	local g = Data.Goods[good]
	if not g or (g.gov and Sites.GovWhy(s, good, ci)) then
		return 0
	end
	local inv = Fleet.Inv(s, ci)
	qty = math.min(qty, inv[good] or 0, street and 20 or math.huge)
	if qty <= 0 then
		return 0
	end
	local c = Data.Cities[ci]
	local money
	if g.gov then
		money = g.price * qty
	else
		local avg, m1, p = Sites.PxMove(s, ci, good, qty, -1)
		p[good] = m1
		money = Economy.SellPrice(good, c, s) * avg * qty * require(Shared:WaitForChild("Gov")).SiteLaw(s, c)
		require(Shared:WaitForChild("NpcMkt")).Fill(s, ci, good, qty) -- web sellGood -> mFill
	end
	if street then
		money *= 0.7
	end
	inv[good] -= qty
	if inv[good] < 1e-6 then
		inv[good] = nil
	end
	s.cash += money
	More().mods.baz.Sale(s, good, money)
	return money, qty
end

-- every 5 s from Main (web: every shop tick / every second): store managers and the Warehouse Manager head
function Sites.Tick(s, log, isDev)
	Sites.Drift(s)
	require(Shared:WaitForChild("LcOps")).Tick(s, log, isDev) -- contracts, docks, center orders (web lcctTick)
	require(Shared:WaitForChild("Supermarket")).MgrPull(s)
	LC.KeepTick(s, log)
	LC.SmUnload(s, log)
end
Sites.JOB_GAP = 20 -- seconds between forklift jobs (server check: the web job is a hands-on minigame that takes time)

function Sites.Install(handlers)
	do
		local Ops = require(Shared:WaitForChild("LcOps"))
		Ops.Install(handlers, function(p)
			return Economy.IsDev(p)
		end)
		Fleet.OnLco = Ops.Drop
	end
	-- web Deliveries dashboard actions (dvCreate / dvRecall / dvCancel / line pause): Shared/Deliv.lua
	function handlers.dv(player, s, a, x, y)
		return require(Shared:WaitForChild("Deliv")).Act(s, a, x, y)
	end
	-- web lcJobDone: "Take a forklift job" at the center's job board; ships a pallet of the fullest product
	function handlers.lcjob(player, s, ci)
		ci = tonumber(ci)
		local L = ci and LC.Get(s, ci)
		if not L then
			return false, "No logistics center here"
		end
		local now = os.time()
		if (L.jt or 0) + Sites.JOB_GAP > now then
			return false, "Finish this job first"
		end
		L.jt = now
		local best, bq = nil, 0
		for g, q in pairs(L.inv) do
			if Data.Goods[g] and not Data.Goods[g].gov and q > bq then
				best, bq = g, q
			end
		end
		local _, msg = LC.JobDone(s, ci, best)
		return true, msg
	end
	-- web lcsell: refunds half of what you paid; the center must be empty first
	function handlers.lcsell(player, s, ci)
		ci = tonumber(ci)
		if not (ci and LC.Get(s, ci)) then
			return false, "No logistics center here"
		end
		if LC.Used(s, ci) >= 0.05 then
			return false, "Empty it first"
		end
		local v = LC.SellV(s, ci)
		s.cash += v
		s.lc[tostring(ci)] = nil
		return true, ("Logistics center sold for $%d"):format(v)
	end
	-- web Warehouse Manager keep-at target (L.keep[g]); 0 clears it
	function handlers.lckeep(player, s, ci, g, v)
		ci, v = tonumber(ci), tonumber(v)
		local L = ci and LC.Get(s, ci)
		if not (L and Data.Goods[g] and v and v == v and v >= 0 and v < 1e9) then
			return false, "Bad target"
		end
		L.keep = L.keep or {}
		L.keep[g] = v > 0 and math.floor(v) or nil
		return true, v > 0 and ("Keeping %d %s in the center"):format(math.floor(v), Data.Goods[g].name) or "Keep-at target cleared"
	end
	-- Retail (buy, upgrade, sell shops; like data-buy / data-up / data-sell on the web Business tab).
	function handlers.buyshop(player, s, key, ci)
		do
			local why = tonumber(ci) and Data.Cities[tonumber(ci)] and Travel.Here(s, tonumber(ci))
			if why then
				return false, why
			end
		end
		local b, c = Retail.ByKey[key], Data.Cities[ci]
		if not (b and c) then
			return false, "Unknown business"
		end
		s.shops = s.shops or {}
		local why = Retail.Block(b, c, ci, s)
		if why ~= "" then
			return false, why
		end
		local p = Retail.XCost(b, c, s, ci) -- web xuCost: +3% per unit past the 20th of a type in a city
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		table.insert(s.shops, { id = s.nextId, k = key, city = ci, level = 1, ot = os.time() })
		s.nextId += 1
		return true, ("Opened %s in %s"):format(b.name, c.name)
	end
	-- web data-rent (index.html:1189): open the first unit of a type here on rented premises, paying the 20% fit-out now and
	-- Retail.Rent every hour (Economy.LandRent); data-own: pay the other 80% to own the premises
	function handlers.rentshop(player, s, key, ci)
		ci = tonumber(ci)
		local b, c = Retail.ByKey[key], ci and Data.Cities[ci]
		if not (b and c) then
			return false, "Unknown business"
		end
		local why = Travel.Here(s, ci) or Retail.Block(b, c, ci, s)
		if why ~= "" then
			return false, why
		end
		if Retail.Count(s, ci, key) > 0 then
			return false, "You already run one here: buy more units instead"
		end
		local p = Retail.Cost(b, c) * Retail.FIT
		if (s.cash or 0) < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		s.shops = s.shops or {}
		table.insert(s.shops, { id = s.nextId, k = key, city = ci, level = 1, ls = true, ot = os.time() })
		s.nextId += 1
		return true, ("Renting premises for %s in %s"):format(b.name, c.name)
	end
	function handlers.ownshop(player, s, key, ci)
		ci = tonumber(ci)
		local b, c = Retail.ByKey[key], ci and Data.Cities[ci]
		local x = b and c and Retail.Leased(s, ci, key)
		if not x then
			return false, "Nothing rented here"
		end
		local p = Retail.Cost(b, c) * (1 - Retail.FIT)
		if (s.cash or 0) < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		x.ls = nil
		return true, ("You now own the %s premises. No more rent."):format(string.lower(b.name))
	end
	-- web buyN (index.html:1275): open 5/10/15/20/25 more of a type you already own here, same price and rules as one at a time
	function handlers.buyshopn(player, s, key, ci, n)
		ci, n = tonumber(ci), tonumber(n)
		local b, c = Retail.ByKey[key], ci and Data.Cities[ci]
		if not (b and c and n and n >= 1) then
			return false, "Unknown business"
		end
		do
			local why = Travel.Here(s, ci)
			if why then
				return false, why
			end
		end
		if Retail.Count(s, ci, key) < 1 then
			return false, "Open the first one yourself"
		end
		n = math.min(25, math.floor(n))
		local d, t = 0, 0
		while d < n do
			local p = Retail.XCost(b, c, s, ci)
			if s.cash < p then
				break
			end
			local why = Retail.Block(b, c, ci, s)
			if why ~= "" then
				if d == 0 then
					return false, why
				end
				break
			end
			s.cash -= p
			t += p
			table.insert(s.shops, { id = s.nextId, k = key, city = ci, level = 1 })
			s.nextId += 1
			d += 1
		end
		if d == 0 then
			return false, "Not enough cash"
		end
		return true, ("Opened %d × %s in %s for $%d"):format(d, b.name, c.name, t)
	end
	-- web sellAll (index.html:1305): every business in the city for its resale value, plus half the city manager's cost
	function handlers.sellcity(player, s, ci)
		ci = tonumber(ci)
		local c = ci and Data.Cities[ci]
		if not c then
			return false, "Unknown city"
		end
		local v, n = 0, 0
		for i = #(s.shops or {}), 1, -1 do
			local x = s.shops[i]
			if x.city == ci and Retail.ByKey[x.k] then
				v += Retail.Value(Retail.ByKey[x.k], c, x.level, x.ls) * (x.cm or 1)
				table.remove(s.shops, i)
				n += 1
			end
		end
		if s.mgr and s.mgr[tostring(ci)] then
			v += Retail.MgrCost(c, require(Shared:WaitForChild("HQ")).Perk(s, c)) * 0.5
			s.mgr[tostring(ci)] = nil
		end
		if n == 0 then
			return false, "You own no businesses here"
		end
		v = math.floor(v + 0.5)
		s.cash += v
		return true, ("Sold %s for $%d"):format(c.name, v)
	end
	function handlers.upshop(player, s, id)
		for _, x in ipairs(s.shops or {}) do
			if x.id == id then
				local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
				if x.level >= Retail.MAXLV then
					return false, "Already max level"
				end
				local p = math.floor(Retail.UpCost(b, c, x.level) * (x.cm or 1) + 0.5)
				if s.cash < p then
					return false, "Not enough cash"
				end
				s.cash -= p
				x.level += 1
				More().mods.baz.Spend(s, p)
				return true, ("%s upgraded to level %d"):format(b.name, x.level)
			end
		end
		return false, "Business not found"
	end
	-- web pickSpot / confirmPlace: put one of your shops on the map (Shared/ShopPos.lua checks ownership and the 40 km radius)
	function handlers.shoppos(player, s, id, lat, lon)
		local SP = require(script.Parent:WaitForChild("ShopPos"))
		SP.Tidy(s)
		return SP.Set(s, id, lat, lon)
	end
	function handlers.sellshop(player, s, id)
		for i, x in ipairs(s.shops or {}) do
			if x.id == id then
				local v = math.floor(Retail.Value(Retail.ByKey[x.k], Data.Cities[x.city], x.level, x.ls) * (x.cm or 1) + 0.5)
				s.cash += v
				table.remove(s.shops, i)
				return true, ("Sold %s for $%d"):format(Retail.ByKey[x.k].name, v)
			end
		end
		return false, "Business not found"
	end

	-- Staff, supplies, rivals, renting land.
	local function shopById(s, id)
		for _, x in ipairs(s.shops or {}) do
			if x.id == id then
				return x
			end
		end
		return nil
	end
	-- web bzdAct hireall: hire staff for every unstaffed business (in one city, or everywhere for 0)
	function handlers.hireall(player, s, ci)
		ci = tonumber(ci) or 0
		local n = 0
		for _, x in ipairs(s.shops or {}) do
			if x.nostaff and (ci == 0 or x.city == ci) then
				x.nostaff = nil
				n += 1
			end
		end
		return n > 0, n > 0 and ("Hired staff for %d business%s. Wages start now."):format(n, n > 1 and "es" or "") or "Everything is staffed"
	end
	function handlers.staff(player, s, id)
		local x = shopById(s, id)
		if not x then
			return false, "Business not found"
		end
		x.nostaff = not x.nostaff or nil
		return true, x.nostaff and "Staff let go. It only opens (up to 60%) while you are in this city." or "Staff hired. Wages start now."
	end
	-- web orderStock: a supplier order that arrives after ORDER_MIN (3 min); gas stations take depot fuel first (no wait)
	function handlers.restock(player, s, id, hours)
		local x = shopById(s, id)
		if not (x and Retail.SUP[x.k]) then
			return false, "Nothing to stock"
		end
		local c = Data.Cities[x.city]
		local q = math.ceil(Retail.UseRate(x, c) * math.clamp(tonumber(hours) or 12, 1, 72))
		local dep, inv = 0, nil
		if x.k == "gasstation" then
			inv = (s.inv or {})[tostring(x.city)]
			dep = math.min(q, math.floor(inv and inv.fuel or 0))
		end
		local own = Retail.OwnSup(s, x.city)
		local cost = (q - dep) * Retail.UnitCost(x, c) * (own and 1 or Retail.CARRIER_FEE) -- web orderStock (own ? 1 : 1.06)
		if s.cash < cost then
			return false, ("That order costs $%d"):format(math.ceil(cost))
		end
		s.cash -= cost
		if dep > 0 then
			inv.fuel -= dep
			if inv.fuel < 1e-6 then
				inv.fuel = nil
			end
			x.stock = (x.stock or 0) + dep
		end
		if q - dep > 0 then
			Retail.Order(x, q - dep, os.time(), own)
		end
		return true, dep >= q and ("Restocked %d %s from your depot"):format(q, Retail.SUP[x.k].u) or ("Ordered %d %s for $%d. %s in %s min."):format(q - dep, Retail.SUP[x.k].u, math.floor(cost), own and "Your trucks deliver" or "Carrier delivers", ("%g"):format(Retail.ORDER_S / 60 * (own and 0.5 or 1)))
	end
	-- web bzdAct (Business dashboard, one row per type in a city): up = upgrade every unit of the type while cash lasts
	-- (lowest level first, each priced like upshop), s1 = sell one (the lowest level), sall = sell all but the best unit;
	-- stock = a restock order for every unit of the type (Roblox: each unit holds its own stock; priced like restock)
	local function ofType(s, key, ci)
		local out = {}
		for _, x in ipairs(s.shops or {}) do
			if x.k == key and x.city == ci then
				table.insert(out, x)
			end
		end
		table.sort(out, function(a, b)
			return (a.level or 1) < (b.level or 1) or ((a.level or 1) == (b.level or 1) and (a.id or 0) > (b.id or 0))
		end)
		return out
	end
	function handlers.bzd(player, s, a, key, ci)
		ci = tonumber(ci)
		local b = Retail.ByKey[key]
		local xs = (b and ci and Data.Cities[ci]) and ofType(s, key, ci) or {}
		if #xs == 0 then
			return false, "Business not found"
		end
		local n, t = 0, 0
		if a == "up" then
			for _, x in ipairs(xs) do
				local c0 = s.cash
				if x.level < Retail.MAXLV and handlers.upshop(player, s, x.id) then
					n += 1
					t += c0 - s.cash
				end
			end
			return n > 0, n > 0 and ("%d × %s upgraded for $%d"):format(n, b.name, math.floor(t + 0.5)) or "Not enough cash to upgrade"
		elseif a == "s1" or a == "sall" then
			local last = a == "s1" and 1 or #xs - 1
			for i = 1, last do
				local c0 = s.cash
				if handlers.sellshop(player, s, xs[i].id) then
					n += 1
					t += s.cash - c0
				end
			end
			return n > 0, n > 0 and ("Sold %d × %s for $%d"):format(n, b.name, math.floor(t + 0.5)) or "Nothing to sell"
		elseif a == "stock" then
			local msg = "Nothing to stock"
			for _, x in ipairs(xs) do
				local ok, m = handlers.restock(player, s, x.id, 12)
				n += ok and 1 or 0
				msg = m
			end
			return n > 0, n > 1 and ("Ordered stock for %d × %s"):format(n, b.name) or msg
		end
		return false, "Unknown action"
	end
	-- web data-supm: switch supplier deliveries between a hired carrier (6% fee) and your own trucking network
	function handlers.supmode(player, s)
		s.supMode = s.supMode == "own" and "hire" or "own"
		return true, s.supMode == "own" and "Using your own logistics network" or "Using a hired carrier"
	end
	function handlers.autostock(player, s, id)
		local x = shopById(s, id)
		if not x then
			return false, "Business not found"
		end
		x.auto = not x.auto or nil
		return true, x.auto and (Retail.HasMgr(s, x.city) and "Auto-restock on: the city manager buys 6 h under 2 h left (+10% fee)" or "Auto-restock on: hire a city manager here so it runs") or "Auto-restock off"
	end
	function handlers.buyout(player, s, ci, idx)
		local c = Data.Cities[ci]
		local r = Retail.Rivals(s)[tonumber(idx)]
		if not (c and r) then
			return false, "Unknown rival"
		end
		local at
		for i, x in ipairs(r.cities) do
			if x == ci then
				at = i
			end
		end
		if not at then
			return false, "They're not in this city"
		end
		local k = Retail.BuyoutCost(c, s)
		if s.cash < k then
			return false, "Not enough cash"
		end
		s.cash -= k
		table.remove(r.cities, at)
		Retail.RboAdd(s, tonumber(idx), ci)
		Retail.RivalBuyout(r, tonumber(idx), k)
		return true, ("Bought out %s in %s"):format(Retail.RIVALS[tonumber(idx)].n, c.name)
	end
	function handlers.leaseland(player, s, cityIndex, zone, size)
		local c = Data.Cities[cityIndex]
		if not (c and Economy.ZONE[zone] and Economy.LAND[size]) then
			return false, "Unknown plot"
		end
		-- web bizBlock: land path too (uninhabitable or being rebuilt city)
		do
			local why = require(Shared:WaitForChild("Civil")).Block(s, cityIndex)
			if why ~= "" then
				return false, why
			end
		end
		s.plots = s.plots or {} -- web: land itself has no cap; built sites are capped per city (Economy.SiteCapWhy)
		table.insert(s.plots, { id = s.nextId, city = cityIndex, zone = zone, size = size, lease = true })
		Fleet.EnsureWh(s, cityIndex)
		s.nextId += 1
		return true, ("Renting %d ha of %s in %s"):format(Economy.LAND[size][2], string.lower(Economy.ZONE[zone].n), c.name)
	end
	function handlers.ownland(player, s, id)
		for _, list in ipairs({ s.plots or {}, s.biz }) do
			for _, p in ipairs(list) do
				if p.id == id and p.lease then
					local price = Economy.PlotPrice(Data.Cities[p.city], p.zone or "farm", p.size)
					if s.cash < price then
						return false, "Not enough cash"
					end
					s.cash -= price
					p.lease = nil
					return true, "Land bought. No more rent."
				end
			end
		end
		return false, "Not rented land"
	end

	-- Stocks and coins (trade()).
	function handlers.crew(player, s, id)
		local b
		for _, x in ipairs(s.biz) do
			if x.id == tonumber(id) then
				b = x
			end
		end
		if not b then
			return false, "Site not found"
		end
		b.nocrew = not b.nocrew or nil
		return true, b.nocrew and "Crew let go. The site only works (40%) while you are in this city." or "Crew hired. Full output."
	end
	-- Land (buy a zoned plot, then build an operation on it).
	function handlers.buyplot(player, s, cityIndex, zone, size)
		do
			local why = tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] and Travel.Here(s, tonumber(cityIndex))
			if why then
				return false, why
			end
		end
		if tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] then
			local why = require(Shared:WaitForChild("Civil")).Block(s, tonumber(cityIndex))
			if why ~= "" then
				return false, why
			end
		end
		local c = Data.Cities[cityIndex]
		if not (c and Economy.ZONE[zone] and Economy.LAND[size]) then
			return false, "Unknown plot"
		end
		s.plots = s.plots or {} -- web: land itself has no cap; built sites are capped per city (Economy.SiteCapWhy)
		local p = Economy.PlotPrice(c, zone, size)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		table.insert(s.plots, { id = s.nextId, city = cityIndex, zone = zone, size = size })
		Fleet.EnsureWh(s, cityIndex)
		s.nextId += 1
		return true, ("Bought %s (%s, %d ha) in %s"):format(Economy.ZONE[zone].n, Economy.LAND[size][1], Economy.LAND[size][2], c.name)
	end
	function handlers.buildsite(player, s, plotId, opKey)
		local op = Economy.OpByKey[opKey]
		for i, pl in ipairs(s.plots or {}) do
			if pl.id == plotId then
				local c = Data.Cities[pl.city]
				do
					local why = require(Shared:WaitForChild("Civil")).Block(s, pl.city)
					if why ~= "" then
						return false, why
					end
				end
				if not (op and Economy.ZONE[pl.zone].cats[op.cat]) then
					return false, "That can't be built on this land"
				end
				if op.tech and not Research.Has(s, op.tech) then
					local t = Research.ByKey[op.tech]
					return false, "Needs research: " .. (t and t.name or op.tech)
				end
				do -- web siteCapLeft: per-city caps by kind (dev exempt)
					local why = Economy.SiteCapWhy(s, pl.city, op)
					if why then
						return false, why
					end
				end
				if pl.zone == "mine" and op.deposit and not Economy.HasDeposit(c, op.deposit) then
					return false, "No " .. op.deposit .. " deposit here"
				end
				do -- web site build: uranium needs the World Council nuclear licence (nlcNeed)
					local why = Economy.NlcWhy(op, s, Economy.IsDev(player))
					if why then
						return false, why
					end
				end
				local cost = math.floor(op.cost * Economy.LAND[pl.size][2] + 0.5)
				if s.cash < cost then
					return false, "Not enough cash"
				end
				s.cash -= cost
				table.remove(s.plots, i)
				table.insert(s.biz, { id = pl.id, op = opKey, city = pl.city, level = 1, size = pl.size, zone = pl.zone, reg = pl.reg, lease = pl.lease })
				return true, ("Built %s on your %s in %s"):format(op.name, string.lower(Economy.LAND[pl.size][1]), c.name)
			end
		end
		return false, "Plot not found"
	end
	function handlers.sellplot(player, s, plotId)
		for i, pl in ipairs(s.plots or {}) do
			if pl.id == plotId then
				local v = pl.lease and 0 or math.floor(Economy.PlotPrice(Data.Cities[pl.city], pl.zone, pl.size) * 0.75)
				s.cash += v
				table.remove(s.plots, i)
				return true, "Land sold for $" .. v
			end
		end
		return false, "Plot not found"
	end

	function handlers.upgrade(player, s, id)
		for _, b in ipairs(s.biz) do
			if b.id == id then
				if (b.level or 1) >= (b.size and Economy.SITE_MAXLV or 10) then
					return false, "Already max level"
				end
				if b.size and not b.reg then -- web action slv
					return false, "Register this land at your HQ to upgrade it"
				end
				local cost = Economy.UpgradeCost(b)
				if s.cash < cost then
					return false, "Not enough cash"
				end
				s.cash -= cost
				b.level = (b.level or 1) + 1
				return true, "Upgraded to level " .. b.level
			end
		end
		return false, "Business not found"
	end

	function handlers.demolish(player, s, id)
		for i, b in ipairs(s.biz) do
			if b.id == id then
				local op = Economy.OpByKey[b.op]
				if b.size and op then
					-- web clear: 30% of the operation's build cost back; the land stays as an empty plot (sold separately for 75%)
					local refund = math.floor(op.cost * Economy.Ha(b) * 0.3 + 0.5)
					s.cash += refund
					table.remove(s.biz, i)
					s.plots = s.plots or {}
					table.insert(s.plots, { id = b.id, city = b.city, zone = b.zone or Economy.ZoneOf(op) or "farm", size = b.size, reg = b.reg, lease = b.lease })
					return true, "Demolished · 30% refunded ($" .. refund .. ")"
				end
				local refund = math.floor(Economy.Value(b) * 0.3)
				s.cash += refund
				table.remove(s.biz, i)
				return true, "Sold for $" .. refund
			end
		end
		return false, "Business not found"
	end
	-- web Pause / Resume (s.paused, crewF 0): a paused site makes nothing and still pays its upkeep
	function handlers.sitepause(player, s, id)
		for _, b in ipairs(s.biz) do
			if b.id == tonumber(id) and b.size then
				b.paused = not b.paused or nil
				return true, b.paused and "Paused" or "Resumed"
			end
		end
		return false, "Site not found"
	end

	function handlers.lcbuy(player, s, ci)
		if not Data.Cities[ci] or LC.Get(s, ci) then
			return false, "Already open"
		end
		local p = LC.Cost(ci)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		s.lc = s.lc or {}
		s.lc[tostring(ci)] = { lv = 1, inv = {}, rx = true, upg = {} }
		Fleet.EnsureWh(s, ci, true)
		return true, "Logistics center open in " .. Data.Cities[ci].name
	end
	function handlers.lcup(player, s, ci)
		local L = LC.Get(s, ci)
		if not L then
			return false, "No logistics center here"
		end
		local p = LC.UpCost(ci, L.lv)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		L.lv += 1
		LC.Log(L, ("Expanded to level %d"):format(L.lv))
		return true, ("Expanded to level %d"):format(L.lv)
	end
	function handlers.lcupg(player, s, ci, k)
		local L, u = LC.Get(s, ci), LC.UPGK[k]
		if not (L and u) then
			return false, "Unknown upgrade"
		end
		local t = L.upg[k] or 0
		if t >= u.max then
			return false, "Fully upgraded"
		end
		local p = LC.UpgCost(ci, k, t)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		L.spent = (L.spent or 0) + p -- web L.spent (counted in lcSellV)
		L.upg[k] = t + 1
		LC.Log(L, ("Installed %s%s"):format(string.lower(u.n), u.max > 1 and (" tier " .. (t + 1)) or ""))
		if k == "brk" and t + 1 >= 10 then -- web lcBuy: tier 10 break room
			L.mor, L.fat = 100, 0
		end
		return true, "Installed " .. string.lower(u.n)
	end
	-- web lcBuy "veh" (LCVEH) and the ride pick: ride-on vehicles for the walk-in center
	function handlers.lcveh(player, s, ci, a, k)
		if (a ~= "buy" and a ~= "ride") or type(k) ~= "string" or not Data.Cities[tonumber(ci) or 0] then
			return false, "Unknown item"
		end
		return LC.Veh(s, ci, a, k)
	end
	-- manager's office furniture (web ofAct): buy, put, sell, rot, mov, pick, sellp
	function handlers.lcoffice(player, s, ci, act, k, x, z)
		local L = LC.Get(s, ci)
		if not L then
			return false, "No logistics center here"
		end
		return require(Shared:WaitForChild("OfficeShop")).Act(s, L, act, k, x, z)
	end
	function handlers.lcflag(player, s, ci, f)
		local L = LC.Get(s, ci)
		if not L or (f ~= "rx" and f ~= "ax") then
			return false, "No logistics center here"
		end
		if f == "rx" then
			L.rx = L.rx == false
		else
			L.ax = not L.ax or nil
		end
		return true, "Updated"
	end
	-- dir "in": depot -> center (all), "out": center -> depot (as much as fits), "sell": sell a share f (web: 25% or all) from the center
	function handlers.lcmove(player, s, ci, g, dir, f)
		local L = LC.Get(s, ci)
		if not L or not Data.Goods[g] then
			return false, "No logistics center here"
		end
		local inv = Fleet.Inv(s, ci)
		if dir == "in" then
			local q = math.min(inv[g] or 0, math.floor(LC.Room(s, ci) / Fleet.Tpu(g)))
			if not (q >= 1) then
				return false, "The logistics center is full"
			end
			inv[g] -= q
			if inv[g] < 1e-6 then
				inv[g] = nil
			end
			L.inv[g] = (L.inv[g] or 0) + q
			return true, ("Moved %d into the logistics center"):format(q)
		elseif dir == "out" then
			local q = math.min(L.inv[g] or 0, math.floor(Fleet.Room(s, ci) / Fleet.Tpu(g)))
			if not (q >= 1) then
				return false, "The depot is full"
			end
			LC.Sub(L, g, q)
			inv[g] = (inv[g] or 0) + q
			return true, ("Moved %d to the depot"):format(q)
		elseif dir == "sell" then
			-- web lcSell (data-f .25 / 1): the server picks the share and the price; goods out and cash in happen together in LC.Sell
			if f ~= nil and f ~= 0.25 and f ~= 1 then
				return false, "Bad amount"
			end
			local v, msg = LC.Sell(s, ci, g, (L.inv[g] or 0) * (f or 1))
			if v > 0 then
				More().mods.baz.Sale(s, g, v)
			end
			return v > 0, msg
		end
		return false, "Bad move"
	end
end

return Sites

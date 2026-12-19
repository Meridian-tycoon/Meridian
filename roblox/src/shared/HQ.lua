-- Headquarters: one HQ per country, registration, the weekly tax year, audits, staff bonus
-- and the HQ network. A Luau copy of index.html (hqCost, hqUpkeep, hqCity, HQNET, regFeeBiz,
-- taxableRates, runTax, taxCap, audits, renderHQ). Registered profit is weighted by the country's tax law (taxRateC / 20%),
-- unregistered by (taxRateC + 20%) / 40% (web taxableRates).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))
local Retail = require(Shared:WaitForChild("Retail"))
local Gov = require(Shared:WaitForChild("Gov"))

local HQ = {}
HQ.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
HQ.TAXDAYS = 7
HQ.TAXP = HQ.TAXDAYS * 24 * 3600
HQ.TAX_REG, HQ.TAX_UNREG = 0.2, 0.4
HQ.NET = { per = 0.03, cap = 0.15, link = 0.5, up = 0.25, ship = 0.75, perk = 0.75 }
HQ.BONUS = 0.08
-- Tax evasion (EVADE): hide 0/25/50/75% of taxable profit. Heat rises while hiding; audits claw it back.
HQ.EVADE = { lv = { 0, 0.25, 0.5, 0.75 }, gain = { 0, 4, 9, 18 }, decay = 3, pen = 1.5, lockD = 3 }
function HQ.Ev(s)
	local t = HQ.State(s).tax
	for _, k in ipairs({ "hide", "heat", "ev", "saved", "fined", "audits", "lock" }) do
		t[k] = tonumber(t[k]) or 0
	end
	return t
end
function HQ.EvLevel(s)
	local t = HQ.Ev(s)
	return os.time() < t.lock and 0 or t.hide
end
local function ownsLawFirm(s)
	for _, x in ipairs(s.shops or {}) do
		if x.k == "lawfirm" then
			return true
		end
	end
	return false
end
HQ.OwnsLawFirm = ownsLawFirm -- sales lift when staff are paid 25% above market

function HQ.State(s)
	s.hq = s.hq or {} -- [tostring(cityIndex)] = true
	s.hqlink = s.hqlink or {} -- ["A|B"] = true (countries sorted)
	s.bonus = s.bonus or {} -- [tostring(cityIndex)] = true
	s.tax = s.tax or { start = os.time(), reg = 0, unreg = 0, paid = 0 }
	return s
end
function HQ.Cost(c)
	return math.floor(35000 * HQ.PRICE[c.size or 3] + 0.5)
end
function HQ.Upkeep(c)
	return math.floor(40 * HQ.PRICE[c.size or 3] + 0.5)
end
-- The city holding your HQ for this country, or nil.
function HQ.City(s, country)
	for id in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(id)]
		if c and c.country == country then
			return c, tonumber(id)
		end
	end
	return nil
end
function HQ.Has(s, c)
	return c ~= nil and HQ.City(s, c.country) ~= nil
end
function HQ.Any(s)
	return next(s.hq or {}) ~= nil
end
function HQ.Countries(s)
	local out = {}
	for id in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(id)]
		if c then
			table.insert(out, c.country)
		end
	end
	table.sort(out)
	return out
end

-- Network ----------------------------------------------------------------------
function HQ.LK(a, b)
	if a > b then
		a, b = b, a
	end
	return a .. "|" .. b
end
function HQ.Linked(s, a, b)
	return a ~= b and (s.hqlink or {})[HQ.LK(a, b)] == true and HQ.City(s, a) ~= nil and HQ.City(s, b) ~= nil
end
function HQ.Links(s)
	local out = {}
	for k in pairs(s.hqlink or {}) do
		local a, b = k:match("^(.-)|(.*)$")
		if a and HQ.City(s, a) and HQ.City(s, b) then
			table.insert(out, { a, b })
		end
	end
	return out
end
function HQ.Deg(s, country)
	local n = 0
	for _, l in ipairs(HQ.Links(s)) do
		if l[1] == country or l[2] == country then
			n += 1
		end
	end
	return n
end
function HQ.NetBonus(s, c)
	return c and math.min(HQ.NET.cap, HQ.NET.per * HQ.Deg(s, c.country)) or 0
end
function HQ.Perk(s, c)
	return c and HQ.Deg(s, c.country) > 0 and HQ.NET.perk or 1
end
function HQ.LinkCost(s, a, b)
	return math.floor((HQ.Cost(HQ.City(s, a)) + HQ.Cost(HQ.City(s, b))) * HQ.NET.link + 0.5)
end
function HQ.LinkUp(s, a, b)
	return math.floor((HQ.Upkeep(HQ.City(s, a)) + HQ.Upkeep(HQ.City(s, b))) * HQ.NET.up + 0.5)
end

-- Sales multiplier for a business in a city (network bonus and staff bonus).
function HQ.Mult(s, cityIndex)
	local c = Data.Cities[cityIndex]
	if not (s and c) then
		return 1
	end
	return (1 + HQ.NetBonus(s, c)) * ((s.bonus or {})[tostring(cityIndex)] and (1 + HQ.BONUS) or 1)
end

-- One shop's profit per real hour, and all shops together.
function HQ.ShopProfit(s, x)
	return Retail.Profit(x, s, HQ.Mult(s, x.city))
end
function HQ.ShopsHr(s)
	local v = 0
	for _, x in ipairs(s.shops or {}) do
		v += HQ.ShopProfit(s, x)
	end
	return v
end
function HQ.AssetValue(s, b)
	if b.k then
		return Retail.Value(Retail.ByKey[b.k], Data.Cities[b.city], b.level or 1) / 0.75
	end
	return Economy.Value(b)
end
function HQ.AssetName(b)
	if b.k then
		return Retail.ByKey[b.k].name
	end
	local op = Economy.OpByKey[b.op]
	return op and op.name or b.op
end

-- web hqShip: freight between two countries whose HQs are linked uses 25% less fuel
function HQ.Ship(s, from, to)
	local c, d = Data.Cities[tonumber(from) or 0], Data.Cities[tonumber(to) or 0]
	if not (c and d) or c.country == d.country or not s.hqlink then
		return 1
	end
	local a, b = c.country, d.country
	if a > b then
		a, b = b, a
	end
	return (s.hqlink[a .. "|" .. b] and HQ.City(s, a) and HQ.City(s, b)) and HQ.NET.ship or 1
end
local function unh(s, ci)
	return require(Shared:WaitForChild("Civil")).Unh(s, ci)
end
-- Hourly upkeep of all HQs and links (web hqTotalUpkeep / hqNetUp: none for an uninhabitable city, or a link touching one).
function HQ.TotalUpkeep(s)
	local u = 0
	for id in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(id)]
		if c and not unh(s, tonumber(id)) then
			u += HQ.Upkeep(c)
		end
	end
	for _, l in ipairs(HQ.Links(s)) do
		local _, ia = HQ.City(s, l[1])
		local _, ib = HQ.City(s, l[2])
		if not (unh(s, ia) or unh(s, ib)) then
			u += HQ.LinkUp(s, l[1], l[2])
		end
	end
	return u
end

-- Registration -----------------------------------------------------------------
function HQ.RegFee(s, b)
	local c = Data.Cities[b.city]
	if not c then
		return 0
	end
	if b.k then
		return math.floor(Retail.Cost(Retail.ByKey[b.k], c) * 0.07 * HQ.Perk(s, c) + 0.5)
	end
	if not Economy.OpByKey[b.op] then
		return 0
	end
	return math.floor(Economy.Value(b) * (b.size and 0.05 or 0.07) * HQ.Perk(s, c) + 0.5)
end
function HQ.Unreg(s, country)
	local out = {}
	for _, list in ipairs({ s.biz or {}, s.shops or {} }) do
		for _, b in ipairs(list) do
			local c = Data.Cities[b.city]
			if c and c.country == country and not b.reg then
				table.insert(out, b)
			end
		end
	end
	table.sort(out, function(x, y)
		return HQ.RegFee(s, x) < HQ.RegFee(s, y)
	end)
	return out
end

-- Taxes ------------------------------------------------------------------------
-- Positive profit per real hour, split into registered and unregistered. shopsOnly: shops only (offline catch-up, Offline.lua).
-- web taxableRates: wr = taxRateC / TAX_REG for registered profit, wu = (taxRateC + 0.2) / TAX_UNREG for unregistered;
-- occupied rental property counts too (askRent × rentLaw × dmgMult), registered when the country has your HQ.
function HQ.Taxable(s, shopsOnly)
	local reg, un = 0, 0
	local function wu(c)
		return (Gov.TaxRate(s, c) + 0.2) / HQ.TAX_UNREG
	end
	for _, b in ipairs(shopsOnly and {} or s.biz or {}) do
		local c = Data.Cities[b.city]
		local p = math.max(0, Economy.Profit(b, s)) * 3600 / Config.DaySeconds
		if b.reg and HQ.Has(s, c) then
			reg += p * Gov.TaxRate(s, c) / HQ.TAX_REG
		elseif c then
			un += p * wu(c)
		end
	end
	for _, x in ipairs(s.shops or {}) do
		local c = Data.Cities[x.city]
		local p = math.max(0, HQ.ShopProfit(s, x))
		if x.reg and HQ.Has(s, c) then
			reg += p * Gov.TaxRate(s, c) / HQ.TAX_REG
		elseif c then
			un += p * wu(c)
		end
	end
	if not shopsOnly and s.props and #s.props > 0 then
		local Pr, Civil = require(Shared:WaitForChild("Props")), require(Shared:WaitForChild("Civil"))
		for _, pr in ipairs(s.props) do
			local c = Data.Cities[pr.city]
			if c and pr.occ and not Civil.Unh(s, pr.city) then
				local v = Pr.AskRent(pr) * Gov.RentLaw(s, c) * Civil.DmgMult(s, pr.city)
				if HQ.Has(s, c) then
					reg += v * Gov.TaxRate(s, c) / HQ.TAX_REG
				else
					un += v * wu(c)
				end
			end
		end
	end
	return reg, un
end
function HQ.Owed(s)
	local t = HQ.State(s).tax
	return math.floor(t.reg * HQ.TAX_REG + t.unreg * HQ.TAX_UNREG + 0.5)
end
-- One bill never exceeds 48 h of income or 25% of net worth (the larger), min $10k.
function HQ.TaxCap(incHr, nw)
	return math.max(10000, 48 * math.max(0, incHr), 0.25 * math.max(0, nw))
end

-- One real hour: upkeep, tax build-up, audits and the tax year. Returns log lines.
function HQ.Hour(s, incHr, nw)
	HQ.State(s)
	local log = {}
	s.cash -= HQ.TotalUpkeep(s)
	local reg, un = HQ.Taxable(s)
	local cfo = require(Shared:WaitForChild("Staff")).TaxK(s) -- a CFO lowers business taxes
	reg, un = reg * cfo, un * cfo
	local t = HQ.Ev(s)
	local lv = HQ.EvLevel(s)
	local h = HQ.EVADE.lv[lv + 1]
	s.tax.reg += reg * (1 - h)
	s.tax.unreg += un * (1 - h)
	if h > 0 then
		local sv = (reg * HQ.TAX_REG + un * HQ.TAX_UNREG) * h
		t.ev += sv
		t.saved += sv
	end
	local law = ownsLawFirm(s) and 0.2 or 1
	t.heat = math.clamp(t.heat + (((h > 0 and reg + un > 0) and HQ.EVADE.gain[lv + 1] or 0) * law - HQ.EVADE.decay), 0, 100)
	if t.ev > 0 and t.heat > 0 and math.random() < 0.12 * (t.heat / 100) ^ 2 then
		local E = math.floor(t.ev + 0.5)
		local due = math.min(E * (1 + HQ.EVADE.pen), math.max(E, math.floor(HQ.TaxCap(incHr, nw))))
		s.cash -= due
		t.fined += due
		t.audits += 1
		t.ev = 0
		t.heat = 25
		t.lock = os.time() + HQ.EVADE.lockD * 3600
		table.insert(log, ("Tax audit: evasion found. Paid $%d in back taxes and fines. Evasion locked for %d days"):format(math.floor(due), HQ.EVADE.lockD))
	end
	-- web audits: each unregistered asset adds 0.2%/hr in its city (× lawRisk); fine 15% of their value (a site counts its plot price);
	-- 3+ unregistered assets in the city also mean an arrest for tax evasion (10 h)
	local per = {}
	for _, b in ipairs(s.biz or {}) do
		if not b.reg then
			local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
			if op and c then
				local e = per[b.city] or { n = 0, v = 0 }
				e.n += 1
				e.v += b.size and Economy.PlotPrice(c, b.zone or Economy.ZoneOf(op) or "farm", b.size) or Economy.Value(b)
				per[b.city] = e
			end
		end
	end
	for _, x in ipairs(s.shops or {}) do
		if not x.reg then
			local e = per[x.city] or { n = 0, v = 0 }
			e.n += 1
			e.v += Retail.Cost(Retail.ByKey[x.k], Data.Cities[x.city])
			per[x.city] = e
		end
	end
	local UG = require(Shared:WaitForChild("Underground"))
	local risk = UG.LawRisk(s)
	for ci, e in pairs(per) do
		if math.random() < 0.002 * e.n * risk then
			local fine = math.min(math.floor(e.v * 0.15 + 0.5), math.floor(HQ.TaxCap(incHr, nw)))
			s.cash -= fine
			table.insert(log, ("Tax audit in %s: fined $%d for %d unregistered asset%s"):format(Data.Cities[ci].name, fine, e.n, e.n > 1 and "s" or ""))
			if e.n >= 3 and not (s.jail and (s.jail["until"] or 0) > os.time()) then
				UG.Arrest(s, "tax evasion", 10, Data.Cities[ci], true, s.devp)
			end
		end
	end
	-- web runTax: one warning once unregistered tax passes max($2k, 24 h of income)
	if not s.tax.warned and s.tax.unreg > 0 and s.tax.unreg * HQ.TAX_UNREG > math.max(2000, 24 * math.max(1, incHr or 0)) then
		s.tax.warned = 1
		table.insert(log, ("Tax warning: $%d unregistered tax building up (40%% rate + audits). Open an HQ in the country to register and pay 20%%"):format(math.floor(s.tax.unreg * HQ.TAX_UNREG)))
	end
	local now = os.time()
	while now >= s.tax.start + HQ.TAXP do
		local full = HQ.Owed(s)
		local due = math.min(full, math.floor(HQ.TaxCap(incHr, nw)))
		s.cash -= due
		s.tax.paid += due
		table.insert(log, ("Tax year closed: paid $%d%s"):format(due, due < full and (" (capped, $" .. (full - due) .. " written off)") or ""))
		if due < full and full > 0 then -- web: a capped bill scales the saved evasion down too
			t.ev *= due / full
			t.saved *= due / full
		end
		s.tax.start += HQ.TAXP
		s.tax.reg, s.tax.unreg, s.tax.warned = 0, 0, nil
	end
	return log
end

return HQ

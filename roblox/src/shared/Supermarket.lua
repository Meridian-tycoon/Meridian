-- Supermarket (web smkt: SM_TIER, SM_MK, SM_ADD, SM_JOB, smS, smParts, smMult, smWage, smHour, smFill).
-- s.smkt[ci] = {tier, mk, ls (goods on sale), sh (shelf stock), st (staff counts), add, ab (auto-buy), loy, mem, sb, pu, pcd, rv, war, wcd, rep}.
-- Runs once per game day (one real hour). No 3D layout on Roblox: every shelf counts as a standard shelf.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Economy = require(Shared:WaitForChild("Economy"))

local SM = {}
SM.TIER = {
	{ n = "Mini-mart", slots = 12, m = 1, cash = 2, stock = 1, up = 0 },
	{ n = "Supermarket", slots = 24, m = 1.6, cash = 5, stock = 3, up = 220000 },
	{ n = "Hypermarket", slots = 35, m = 2.3, cash = 10, stock = 6, up = 650000 },
}
SM.MK = { { n = "Discount", p = 0.85 }, { n = "Low", p = 0.93 }, { n = "Normal", p = 1 }, { n = "High", p = 1.15 }, { n = "Premium", p = 1.3 } }
SM.ADD = {
	{ k = "bakery", n = "Bakery", cost = 40000, g = { "bread", "flour", "sugar", "butter", "eggs" } },
	{ k = "deli", n = "Deli counter", cost = 60000, g = { "cheese", "beef", "pork", "chicken", "cmeat", "butter" } },
	{ k = "freezer", n = "Freezer aisle", cost = 80000, g = { "burgers", "chicken", "beef", "yoghurt", "milk", "butter", "veg" } },
}
SM.JOB = { { k = "cash", n = "Cashiers", w = 130 }, { k = "stock", n = "Stockers", w = 125 }, { k = "sec", n = "Security guards", w = 160 }, { k = "mgr", n = "Store manager", w = 320 } }
SM.G = { "bread", "flour", "sugar", "rice", "pasta", "beef", "pork", "chicken", "burgers", "cheese", "butter", "yoghurt", "milk", "eggs", "fruit", "veg", "canned", "cbeans", "ccorn", "cmeat", "cbeef", "soup", "snacks", "salt", "coffee", "softdrinks", "juice", "water", "wine", "soap", "detergent", "tpaper", "paper", "clothes", "batteries" }
SM.RIV = { "FreshCo", "ValuMart", "Greenbasket", "MegaSave", "Daily Harvest", "PriceRite", "Kwik Grocer", "Urban Pantry" }
SM.PROMO_FEE, SM.SB_FEE, SM.LOY_FEE, SM.CT_FEE, SM.CAP0 = 3000, 25000, 180, 0.05, 100000

local function P(ci)
	return Economy.PRICE[Data.Cities[ci].size or 3]
end
local function rnd(id, k)
	local x = math.sin((id + 1) * 9301 + k * 49297) * 233280
	return x - math.floor(x)
end
function SM.Fav(ci)
	local a = {}
	for k = 0, 59 do
		if #a >= 4 then
			break
		end
		local g = SM.G[math.floor(rnd(ci, k + 7) * #SM.G) + 1]
		if not table.find(a, g) then
			table.insert(a, g)
		end
	end
	return a
end
function SM.Rival(ci)
	local c = Data.Cities[ci]
	return { n = SM.RIV[math.floor(rnd(ci, 3) * #SM.RIV) + 1], base = math.min(0.4, 0.08 + 0.04 * (c.size or 3) + rnd(ci, 5) * 0.12) }
end
function SM.Lv(s, ci)
	local lv = 0
	for _, x in ipairs(s.shops or {}) do
		if x.k == "smkt" and x.city == ci then
			lv = math.max(lv, x.level or 1)
		end
	end
	return lv
end
function SM.Chain(s)
	local seen, n = {}, 0
	for _, x in ipairs(s.shops or {}) do
		if x.k == "smkt" and not seen[x.city] then
			seen[x.city] = true
			n += 1
		end
	end
	return n
end
function SM.S(s, ci)
	s.smkt = s.smkt or {}
	local k = tostring(ci)
	local t = s.smkt[k]
	if not t then
		local ls = {}
		for i = 1, 12 do
			if Data.Goods[SM.G[i]] then
				table.insert(ls, SM.G[i])
			end
		end
		t = { tier = 1, mk = 3, ls = ls, sh = {}, st = { cash = 2, stock = 1, sec = 0, mgr = 0 }, add = {}, ab = {}, loy = false, mem = 0, sb = false, pu = 0, pcd = 0, war = 0, wcd = 0, rv = SM.Rival(ci).base, rep = {} }
		s.smkt[k] = t
	end
	return t
end
function SM.Cap(s, ci, t)
	return math.floor(30 * SM.TIER[t.tier].m * (1 + 0.3 * (math.max(1, SM.Lv(s, ci)) - 1)) + 0.5)
end
local function inS(t)
	local a = {}
	for _, g in ipairs(t.ls) do
		if (t.sh[g] or 0) >= 0.5 then
			table.insert(a, g)
		end
	end
	return a
end
SM.In = inS
local function staffF(t)
	local tr = SM.TIER[t.tier]
	return math.min(1, t.st.cash / tr.cash, t.st.stock / tr.stock)
end
local function cust(t, day)
	return SM.MK[t.mk].p ^ -2.2 * (t.sb and 0.95 or 1) * (day < t.pu and 1.4 or 1)
end
function SM.Parts(s, ci)
	local t, day = SM.S(s, ci), s.hrs or 0
	local tr = SM.TIER[t.tier]
	local on = inS(t)
	local n, p = #on, SM.MK[t.mk].p
	local v = n / tr.slots
	local add = 1
	for _, a in ipairs(SM.ADD) do
		if t.add[a.k] then
			local hit = 0
			for _, g in ipairs(a.g) do
				if table.find(on, g) then
					hit += 1
				end
			end
			add *= 1 + 0.12 * hit / #a.g
		end
	end
	local favN = 0
	for _, g in ipairs(SM.Fav(ci)) do
		if table.find(on, g) then
			favN += 1
		end
	end
	return {
		variety = 0.35 + 0.85 * v + (v >= 1 and 0.25 or 0),
		size = tr.m,
		price = (p - 0.6) / 0.4 * p ^ -2.2,
		staff = 0.35 + 0.65 * staffF(t),
		mgr = t.st.mgr > 0 and 1.08 or 1,
		fav = 1 + 0.05 * favN,
		addons = add,
		promo = day < t.pu and 1.22 or 1,
		brand = 1 + math.min(0.3, 0.06 * (SM.Chain(s) - 1)),
		own = t.sb and 1.08 or 1,
		loyal = 1 + 0.15 * t.mem,
		rival = (1 - t.rv) * (day < t.war and 0.85 or 1),
	}
end
-- sales multiplier on the Supermarket shop's profit
function SM.Mult(s, ci)
	if not (s.smkt and s.smkt[tostring(ci)]) then
		return 0.35 * (1 - SM.Rival(ci).base)
	end
	local m = 1
	for _, f in pairs(SM.Parts(s, ci)) do
		m *= f
	end
	return m
end
function SM.Wage(s, ci)
	local t = s.smkt and s.smkt[tostring(ci)]
	if not t then
		return 0
	end
	local w = 0
	for _, j in ipairs(SM.JOB) do
		w += (t.st[j.k] or 0) * j.w * P(ci)
	end
	return w + (t.loy and SM.LOY_FEE * P(ci) or 0)
end
-- top good g up to shelf max: depot first (free), then the market at +5% when auto-buy is on
local function fill(s, ci, t, g, buy)
	local need = SM.Cap(s, ci, t) - (t.sh[g] or 0)
	if need < 0.01 then
		return 0
	end
	local inv = (s.inv or {})[tostring(ci)]
	if inv and (inv[g] or 0) > 0 then
		local q = math.min(inv[g], need)
		inv[g] -= q
		if inv[g] < 1e-6 then
			inv[g] = nil
		end
		t.sh[g] = (t.sh[g] or 0) + q
		need -= q
	end
	if not buy or not t.ab[g] then
		return 0
	end
	local q = math.floor(need)
	if q < 1 then
		return 0
	end
	local v = Economy.BuyPrice(g) * q * (1 + SM.CT_FEE)
	if s.cash < v then
		return 0
	end
	s.cash -= v
	t.sh[g] = (t.sh[g] or 0) + q
	return v
end
SM.Fill = fill

function SM.Hour(s, log)
	s.hrs = (s.hrs or 0) + 1
	local day = s.hrs
	for k, t in pairs(s.smkt or {}) do
		local ci = tonumber(k)
		local lv = SM.Lv(s, ci)
		if lv > 0 then
			local c = Data.Cities[ci]
			local tr = SM.TIER[t.tier]
			local spent = 0
			for _, g in ipairs(t.ls) do
				spent += fill(s, ci, t, g, true)
			end
			local on = inS(t)
			local fav = SM.Fav(ci)
			local cu = cust(t, day) * (0.35 + 0.65 * staffF(t)) * (1 - t.rv) * (1 + 0.15 * t.mem)
			local q0 = 0.5 * (1 + 0.55 * (lv - 1)) * math.sqrt(tr.m) * cu
			local units = 0
			for _, g in ipairs(on) do
				local q = math.min(t.sh[g], q0 * (table.find(fav, g) and 1.3 or 1))
				t.sh[g] -= q
				units += q
			end
			local pth = 0.05 * (t.st.sec > 0 and 0.4 or 1)
			if #on > 0 and math.random() < pth then
				local g = on[math.random(#on)]
				local q = t.sh[g] * (0.1 + math.random() * 0.15)
				t.sh[g] -= q
				table.insert(log, ("🛒 Shoplifters took %d %s from your supermarket in %s"):format(math.floor(q), string.lower(Data.Goods[g].name), c.name))
			end
			if t.st.stock > 0 then
				for _, g in ipairs(t.ls) do
					fill(s, ci, t, g, false)
				end
			end
			local base = SM.Rival(ci).base
			if t.mk < 3 then
				if day >= t.war and day >= t.wcd and t.rv > 0.03 then
					t.war, t.wcd = day + 3, day + 10
					table.insert(log, ("⚔ %s started a price war in %s"):format(SM.Rival(ci).n, c.name))
				end
				t.rv = math.max(0.02, t.rv - 0.012 * (3 - t.mk))
			else
				t.rv = math.min(base, t.rv + 0.006)
			end
			t.mem = t.loy and math.min(1, t.mem + 0.08 * (t.mk <= 3 and 1 or 0.5)) or math.max(0, t.mem - 0.2)
			for g, q in pairs(t.sh) do
				if q < 0.01 then
					t.sh[g] = nil
				end
			end
			table.insert(t.rep, 1, { u = math.floor(units * 10) / 10, n = #on, ab = math.floor(spent) })
			while #t.rep > 7 do
				table.remove(t.rep)
			end
		end
	end
end

-- player actions: a = tier | mk | staff | add | good | ab | promo | loy | sb
function SM.Act(s, ci, a, x, y)
	if SM.Lv(s, ci) == 0 then
		return false, "Open a supermarket here first"
	end
	local t, p, day = SM.S(s, ci), P(ci), s.hrs or 0
	if a == "tier" then
		local nx = SM.TIER[t.tier + 1]
		if not nx then
			return false, "Already a Hypermarket"
		end
		local cost = math.floor(nx.up * p + 0.5)
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		t.tier += 1
		return true, "Upgraded to " .. nx.n
	elseif a == "mk" then
		t.mk = math.clamp(math.floor(tonumber(x) or 3), 1, 5)
		return true, SM.MK[t.mk].n .. " prices"
	elseif a == "staff" then
		local d = (y == 1) and 1 or -1
		local max = ({ cash = 20, stock = 12, sec = 4, mgr = 1 })[x]
		if not max then
			return false, "Unknown job"
		end
		t.st[x] = math.clamp((t.st[x] or 0) + d, 0, max)
		return true, "Staff updated"
	elseif a == "add" then
		for _, ad in ipairs(SM.ADD) do
			if ad.k == x and not t.add[x] then
				local cost = math.floor(ad.cost * p + 0.5)
				if s.cash < cost then
					return false, "Not enough cash"
				end
				s.cash -= cost
				t.add[x] = true
				return true, ad.n .. " opened"
			end
		end
		return false, "Already built"
	elseif a == "good" then
		if not Data.Goods[x] or not table.find(SM.G, x) then
			return false, "Not sold in supermarkets"
		end
		local i = table.find(t.ls, x)
		if i then
			table.remove(t.ls, i)
			local q = t.sh[x] or 0
			t.sh[x] = nil
			if q > 0 then
				local inv = s.inv[tostring(ci)] or {}
				s.inv[tostring(ci)] = inv
				inv[x] = (inv[x] or 0) + q
			end
			return true, "Taken off the shelves"
		end
		if #t.ls >= SM.TIER[t.tier].slots then
			return false, "No free shelf space. Upgrade the store"
		end
		table.insert(t.ls, x)
		fill(s, ci, t, x, false)
		return true, "On the shelves"
	elseif a == "ab" then
		t.ab[x] = not t.ab[x] or nil
		return true, t.ab[x] and "Auto-buy on (+5%)" or "Auto-buy off"
	elseif a == "promo" then
		local cost = math.floor(SM.PROMO_FEE * p + 0.5)
		if day < t.pcd then
			return false, "Promotion on cooldown"
		end
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		t.pu, t.pcd = day + 1, day + 7
		return true, "Flyers are out: +40% customers for a day"
	elseif a == "loy" then
		t.loy = not t.loy
		return true, t.loy and "Loyalty card started" or "Loyalty card stopped"
	elseif a == "sb" then
		if t.sb then
			t.sb = false
			return true, "Store brand off"
		end
		if SM.Chain(s) < 2 then
			return false, "Own supermarkets in 2+ cities to launch a store brand"
		end
		local cost = math.floor(SM.SB_FEE * p + 0.5)
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		t.sb = true
		return true, "Store-brand range launched"
	end
	return false, "Unknown action"
end

return SM

-- Supermarket (web smkt: SM_TIER, SM_MK, SM_ADD, SM_JOB, SM_FX, SM_COLD, SM_PROD, smS, smAutoLay, smFxAdd, smFxSell, smFree, smGF, smSkFx,
-- smParts, smMult, smWage, smHour, smFill).
-- s.smkt[ci] = {tier, mk, ls (goods on sale, = goods on fixtures), sh (shelf stock), st (staff counts), sl (staff skill levels 1-5), lay (fixtures
-- {i, k, g = goods per slot, pd = cash paid}), fid, add, ab (auto-buy), loy, mem, sb, pu, pcd, rv, war, wcd, rep}.
-- Runs once per game day (one real hour). Fixtures stand on the store floor (web SM_DIM / smFxR / smZones / smFits / smSpot: x, z in metres
-- from the store centre, r = quarter turns); the walk-in store and build mode are drawn by Shared/SmStore.lua (client).
-- Old saves and new stores get their goods on free fixtures (cold goods in fridges/freezers, web smAutoLay). Selling a fixture refunds 50% of
-- its price in this city (web smFxSell: round(smFxCost x SM_FX_REFUND), starter fixtures included, as on the web); a fixture a new counter
-- covers moves, or is refunded in full when no spot is left (web smFixLay). Old Roblox fixtures without a floor spot get one once.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Economy = require(Shared:WaitForChild("Economy"))

local SM = {}
SM.TIER = {
	{ n = "Mini-mart", slots = 12, fx = 10, m = 1, cash = 2, stock = 1, up = 0 },
	{ n = "Supermarket", slots = 24, fx = 18, m = 1.6, cash = 5, stock = 3, up = 220000 },
	{ n = "Hypermarket", slots = 35, fx = 30, m = 2.3, cash = 10, stock = 6, up = 650000 },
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
-- store fixtures (web SM_FX): sl = goods slots, cold = what it keeps cold (f fridge, z freezer)
SM.FX = {
	shelf = { n = "Standard shelf", ic = "🗄", w = 0.9, d = 3, sl = 2, cost = 4000, tip = "2 goods, one per side" },
	fridge = { n = "Fridge", ic = "🥛", w = 0.9, d = 2.4, sl = 2, cost = 12000, cold = "f", tip = "2 goods; dairy needs one" },
	freezer = { n = "Freezer chest", ic = "🧊", w = 1.1, d = 2, sl = 2, cost = 9000, cold = "z", tip = "2 goods; meat and burgers need one" },
	endcap = { n = "End-cap display", ic = "⭐", w = 0.9, d = 1, sl = 1, cost = 3000, tip = "1 good, +15% sales for it" },
	produce = { n = "Produce stand", ic = "🍎", w = 1.6, d = 1.6, sl = 2, cost = 5000, tip = "2 goods; fruit, veg and bread +10%" },
}
SM.FXK = { "shelf", "fridge", "freezer", "endcap", "produce" }
SM.COLD = { milk = "f", cheese = "f", butter = "f", yoghurt = "f", burgers = "z", beef = "z", pork = "z", chicken = "z" }
SM.PROD = { fruit = true, veg = true, bread = true }
SM.FX_REFUND = 0.5
SM.DIM = { { 14, 12 }, { 20, 16 }, { 28, 22 } } -- web SM_DIM: floor width x depth (m) per tier
SM.SLMAX = 5
-- web smSL: a job's skill level 1-5
function SM.SL(t, k)
	return math.clamp(math.floor(tonumber((t.sl or {})[k]) or 1), 1, SM.SLMAX)
end
local JW = { cash = 130, stock = 125, sec = 160, mgr = 320 }
-- web smPay: pay +25% per level
function SM.Pay(t, k, p, l)
	return JW[k] * p * (1 + 0.25 * ((l or SM.SL(t, k)) - 1))
end
-- web smTrainFee: one-off fee per worker = 5 days of base pay x current level
function SM.TrainFee(t, k, p)
	return math.floor(JW[k] * p * 5 * SM.SL(t, k) * math.max(1, tonumber(t.st[k]) or 0) + 0.5)
end
-- web smSkFx: what a level does
function SM.SkFx(k, l)
	if k == "cash" then
		return ("serves like %.2f cashiers, +%d%% sales"):format(1 + 0.15 * (l - 1), 3 * (l - 1))
	elseif k == "stock" then
		return ("works like %.2f stockers, +%d%% sales%s"):format(1 + 0.15 * (l - 1), 3 * (l - 1), l >= 2 and ", 2nd restock after sales" or "")
	elseif k == "sec" then
		return ("theft risk ×%.2f"):format(0.4 * (1 - 0.15 * (l - 1)))
	end
	return ("+%d%% sales"):format(8 + 2 * (l - 1))
end

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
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
	if type(t) ~= "table" then
		local ls = {}
		for i = 1, 12 do
			if Data.Goods[SM.G[i]] then
				table.insert(ls, SM.G[i])
			end
		end
		t = { tier = 1, mk = 3, ls = ls, sh = {}, st = { cash = 2, stock = 1, sec = 0, mgr = 0 }, add = {}, ab = {}, loy = false, mem = 0, sb = false, pu = 0, pcd = 0, war = 0, wcd = 0, rv = SM.Rival(ci).base, rep = {}, keep = {} }
		s.smkt[k] = t
	end
	-- a missing/corrupt tier would crash every SM.TIER[t.tier] lookup (hourly tick): clamp to a valid tier
	local tn = math.floor(tonumber(t.tier) or 1)
	t.tier = math.clamp(tn == tn and tn or 1, 1, #SM.TIER)
	-- web smS: keep-at targets (t.keep), the daily auto-buy limit (t.cap, SM_CAP0 × PRICE) and today's spend (t.abd)
	if type(t.keep) ~= "table" then
		-- old Roblox stores refilled every good to the full shelf: keep that as "keep all at max" (web kmax)
		t.keep = {}
		for _, g in ipairs(t.ls or {}) do
			t.keep[g] = SM.Cap(s, ci, t)
		end
	end
	if not (tonumber(t.cap) and t.cap >= 0) then
		t.cap = math.floor(SM.CAP0 * P(ci) + 0.5)
	end
	local day = s.hrs or 0
	if type(t.abd) ~= "table" or t.abd.d ~= day then
		t.abd = { d = day, v = 0 }
	end
	t.sl = type(t.sl) == "table" and t.sl or {}
	for j in pairs(JW) do
		t.sl[j] = SM.SL(t, j)
	end
	if type(t.lay) ~= "table" then
		SM.AutoLay(s, ci, t)
	end
	local mx = math.max(1, math.floor(tonumber(t.fid) or 1))
	for i = #t.lay, 1, -1 do
		local f = t.lay[i]
		if type(f) ~= "table" or not SM.FX[f.k] then
			table.remove(t.lay, i)
		end
	end
	for _, f in ipairs(t.lay) do
		local sl = SM.FX[f.k].sl
		local g = {}
		for j = 1, sl do
			local x = type(f.g) == "table" and f.g[j] or nil
			g[j] = (type(x) == "string" and Data.Goods[x]) and x or false
		end
		f.g = g
		f.pd = math.max(0, tonumber(f.pd) or 0)
		f.r = math.floor(SM.Num(f.r) or 0) % 4
		f.x, f.z = SM.Num(f.x), SM.Num(f.z) -- nil = an old Roblox fixture with no floor spot yet (placed below)
		f.i = tonumber(f.i) -- a string id from a corrupted save no longer throws on the compare
		if not (f.i and f.i >= 1) then
			f.i = mx
		end
		mx = math.max(mx, f.i + 1)
	end
	t.fid = mx
	-- old Roblox fixtures (a list without floor spots): place each once, like web smFixLay (moved, or refunded in full and dropped)
	for _, f in ipairs(table.clone(t.lay)) do
		if f.x == nil or f.z == nil then
			SM.FixOne(s, ci, t, f)
		end
	end
	SM.Sync(t)
	return t
end
-- a finite number (NaN, inf and non-numbers refused) within ±50 m
function SM.Num(v)
	v = tonumber(v)
	if v == nil or v ~= v or v == math.huge or v == -math.huge or math.abs(v) > 50 then
		return nil
	end
	return v
end
-- web smFxR: the fixture's floor rectangle (odd quarter turns swap width and depth)
function SM.FxR(f)
	local d = SM.FX[f.k]
	local o = (f.r or 0) % 2 == 1
	local hx, hz = (o and d.d or d.w) / 2, (o and d.w or d.d) / 2
	return f.x - hx, f.x + hx, f.z - hz, f.z + hz
end
-- web smZones: floor fixtures may not use (back counters of bought add-ons, office PC corner); front = start of the checkout strip
function SM.Zones(t)
	local dm = SM.DIM[t.tier] or SM.DIM[1]
	local hw, hd = dm[1] / 2, dm[2] / 2
	local z, bx = {}, { -hw / 2, 0, hw / 2 }
	for i, k in ipairs({ "bakery", "deli", "freezer" }) do
		if t.add and t.add[k] then
			table.insert(z, { bx[i] - 1.9, bx[i] + 1.9, -hd, -hd + 1.9 })
		end
	end
	table.insert(z, { hw - 2.3, hw, -hd, -hd + 3.4 })
	return { hw = hw, hd = hd, z = z, front = hd - 4.2 }
end
-- web smFits: inside the walls, out of the zones, clear of other fixtures by gap
function SM.Fits(t, f, gap)
	if f.x == nil or f.z == nil then
		return false
	end
	local x0, x1, z0, z1 = SM.FxR(f)
	local Z, g = SM.Zones(t), gap or 0
	if x0 < -Z.hw + 0.25 or x1 > Z.hw - 0.25 or z0 < -Z.hd + 0.25 or z1 > Z.front then
		return false
	end
	for _, o in ipairs(Z.z) do
		if x0 < o[2] and x1 > o[1] and z0 < o[4] and z1 > o[3] then
			return false
		end
	end
	for _, o in ipairs(t.lay) do
		if o ~= f and o.i ~= f.i and o.x ~= nil and o.z ~= nil and SM.FX[o.k] then
			local a0, a1, b0, b1 = SM.FxR(o)
			if x0 < a1 + g and x1 > a0 - g and z0 < b1 + g and z1 > b0 - g then
				return false
			end
		end
	end
	return true
end
-- web smSpot: first free spot scanning x then z in 0.5 m steps (leaves f at the spot on success)
function SM.Spot(t, f, gap)
	local Z = SM.Zones(t)
	local ox, oz = f.x, f.z
	local i = 0
	while -Z.hw + 0.5 + 0.5 * i < Z.hw do
		local j = 0
		while -Z.hd + 0.5 + 0.5 * j < Z.front do
			f.x, f.z = -Z.hw + 0.5 + 0.5 * i, -Z.hd + 0.5 + 0.5 * j
			if SM.Fits(t, f, gap) then
				return true
			end
			j += 1
		end
		i += 1
	end
	f.x, f.z = ox, oz
	return false
end
-- web smSyncLs: goods on sale = goods on any fixture
function SM.Sync(t)
	local ls = {}
	for _, f in ipairs(t.lay) do
		for _, g in ipairs(f.g) do
			if g and not table.find(ls, g) then
				table.insert(ls, g)
			end
		end
	end
	t.ls = ls
end
function SM.Slots(t)
	local n = 0
	for _, f in ipairs(t.lay or {}) do
		n += SM.FX[f.k] and SM.FX[f.k].sl or 0
	end
	return n
end
-- goods no longer on any fixture go back to the depot (web smDrop)
local function drop(s, ci, t, gs)
	SM.Sync(t)
	local n = 0
	for _, g in ipairs(gs) do
		if g and not table.find(t.ls, g) then
			local q = t.sh[g] or 0
			t.sh[g] = nil
			if q > 0 then
				s.inv = s.inv or {}
				local inv = s.inv[tostring(ci)] or {}
				s.inv[tostring(ci)] = inv
				inv[g] = (inv[g] or 0) + q
				n += q
			end
		end
	end
	return n
end
-- web smAutoLay: the goods already on sale go on free fixtures, cold goods into fridges/freezers, up to the tier's fixture cap;
-- goods that find no fixture go back to the depot with their shelf stock (Roblox: web leaves that stock on the shelf, unsold)
function SM.AutoLay(s, ci, t)
	t.lay, t.fid = {}, math.max(1, math.floor(tonumber(t.fid) or 1))
	local cap = (SM.TIER[t.tier] or SM.TIER[1]).fx
	local need = { fridge = {}, freezer = {}, shelf = {} }
	local old = {}
	for _, g in ipairs(type(t.ls) == "table" and t.ls or {}) do
		if type(g) == "string" and Data.Goods[g] then
			table.insert(old, g)
			local c = SM.COLD[g]
			table.insert(c == "f" and need.fridge or c == "z" and need.freezer or need.shelf, g)
		end
	end
	for _, k in ipairs({ "fridge", "freezer", "shelf" }) do
		local gs, sl = need[k], SM.FX[k].sl
		for i = 1, #gs, sl do
			if #t.lay >= cap then
				break
			end
			local f = { i = t.fid, k = k, g = {}, pd = 0, x = 0, z = 0, r = 0 }
			for j = 1, sl do
				f.g[j] = gs[i + j - 1] or false
			end
			t.fid += 1
			if SM.Spot(t, f, 1.2) or SM.Spot(t, f, 0) then
				table.insert(t.lay, f)
			end
		end
	end
	drop(s, ci, t, old)
end
-- web smFixLay (one fixture): move it to a free spot, or refund it in full (smFxCost) and send its goods back to the depot
function SM.FixOne(s, ci, t, f)
	if SM.Fits(t, f) or SM.Spot(t, f, 0.6) or SM.Spot(t, f, 0) then
		return true
	end
	local i = table.find(t.lay, f)
	if i then
		table.remove(t.lay, i)
		s.cash = (s.cash or 0) + SM.FxCost(ci, f.k)
		drop(s, ci, t, f.g)
	end
	return false
end
function SM.FixLay(s, ci, t)
	for _, f in ipairs(table.clone(t.lay)) do
		SM.FixOne(s, ci, t, f)
	end
end
function SM.FxCost(ci, k)
	return math.floor(SM.FX[k].cost * P(ci) + 0.5)
end
-- web smFree: best free slot for a good (a cold good wants its fridge/freezer, others a plain fixture, end-caps first)
function SM.Free(t, g)
	local cd = SM.COLD[g]
	local best, bi, bs = nil, nil, -1
	for _, f in ipairs(t.lay) do
		local d = SM.FX[f.k]
		for i, x in ipairs(f.g) do
			if not x then
				local sc = (cd and (d.cold == cd and 3 or 0) or (d.cold and 0 or 2)) + (f.k == "endcap" and 1 or 0)
				if sc > bs then
					best, bi, bs = f, i, sc
				end
			end
		end
	end
	return best, bi
end
-- web smGF: how well a good's best placement sells: end-cap +15%, produce stand +10% (fruit, veg, bread), near the entrance +6%,
-- cold goods outside the right fridge/freezer 60%
function SM.GF(t, g)
	local b = 0
	local front = (SM.DIM[t.tier] or SM.DIM[1])[2] / 2 - 4.2
	for _, f in ipairs(t.lay) do
		if table.find(f.g, g) then
			local d, cd = SM.FX[f.k], SM.COLD[g]
			local m = 1
			if f.k == "endcap" then
				m *= 1.15
			end
			if f.k == "produce" and SM.PROD[g] then
				m *= 1.1
			end
			if (f.z or -99) > front - 4 then
				m *= 1.06
			end
			if cd and d.cold ~= cd then
				m *= 0.6
			end
			b = math.max(b, m)
		end
	end
	return b > 0 and b or 1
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
	return math.min(1, t.st.cash * (1 + 0.15 * (SM.SL(t, "cash") - 1)) / tr.cash, t.st.stock * (1 + 0.15 * (SM.SL(t, "stock") - 1)) / tr.stock)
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
	local lay = 0
	for _, g in ipairs(on) do
		lay += SM.GF(t, g)
	end
	return {
		variety = 0.35 + 0.85 * v + (v >= 1 and 0.25 or 0),
		size = tr.m,
		price = (p - 0.6) / 0.4 * p ^ -2.2,
		staff = 0.35 + 0.65 * staffF(t),
		skill = (t.st.cash > 0 and 1 + 0.03 * (SM.SL(t, "cash") - 1) or 1) * (t.st.stock > 0 and 1 + 0.03 * (SM.SL(t, "stock") - 1) or 1),
		mgr = t.st.mgr > 0 and 1.08 + 0.02 * (SM.SL(t, "mgr") - 1) or 1,
		fav = 1 + 0.05 * favN,
		addons = add,
		layout = n > 0 and lay / n or 1,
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
		w += (t.st[j.k] or 0) * SM.Pay(t, j.k, P(ci))
	end
	return w + (t.loy and SM.LOY_FEE * P(ci) or 0)
end
-- top good g up to shelf max: depot first (free), then the market at +5% when auto-buy is on
-- web smKeepT: the keep-at target, never above the shelf cap
function SM.KeepT(s, ci, t, g)
	return math.min(SM.Cap(s, ci, t), math.floor(tonumber((t.keep or {})[g]) or 0))
end
-- web smFill: top good g up to its keep target, depot first (free), then the market at +5% if auto-buy is on, within today's cap
local function fill(s, ci, t, g, buy)
	local need = SM.KeepT(s, ci, t, g) - (t.sh[g] or 0)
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
	local day = s.hrs or 0
	if type(t.abd) ~= "table" or t.abd.d ~= day then
		t.abd = { d = day, v = 0 }
	end
	local left = math.min((tonumber(t.cap) or math.huge) - t.abd.v, s.cash)
	if left <= 0 then
		return 0
	end
	local unit = Economy.BuyPrice(g, ci, s) * (1 + SM.CT_FEE)
	local v = unit * q
	if v > left then
		q = math.floor(q * left / v)
		if q < 1 then
			return 0
		end
		v = unit * q
	end
	s.cash -= v
	t.sh[g] = (t.sh[g] or 0) + q
	t.abd.v += v
	return v
end
SM.Fill = fill
-- web smPull / smMgrPull / smMgrAll: a hired store manager keeps on-sale goods with no keep target topped up to the shelf cap from
-- the depot (free); runs on every shop tick. Returns the units moved.
function SM.MgrPull(s)
	local n = 0
	for k, t in pairs(s.smkt or {}) do
		local ci = tonumber(k)
		if ci and SM.Lv(s, ci) > 0 and type(t) == "table" and t.st and (t.st.mgr or 0) > 0 then
			t = SM.S(s, ci)
			local inv = (s.inv or {})[tostring(ci)]
			for _, g in ipairs(t.ls) do
				if inv and not ((tonumber(t.keep[g]) or 0) > 0) and (inv[g] or 0) > 0 then
					local q = math.min(inv[g], SM.Cap(s, ci, t) - (t.sh[g] or 0))
					if q > 0 then
						inv[g] -= q
						if inv[g] < 1e-6 then
							inv[g] = nil
						end
						t.sh[g] = (t.sh[g] or 0) + q
						n += q
					end
				end
			end
		end
	end
	return n
end
-- web smEmpty / smEmptyLoss: goods on sale with an empty shelf, and the estimated % of sales lost to them
function SM.Empty(t)
	local a = {}
	for _, g in ipairs(t.ls or {}) do
		if not (((t.sh or {})[g] or 0) >= 1) then
			table.insert(a, g)
		end
	end
	return a
end
function SM.EmptyLoss(t)
	local tr, e = SM.TIER[t.tier], #SM.Empty(t)
	if e == 0 then
		return 0
	end
	local n = #inS(t)
	local function vf(k)
		local v = k / tr.slots
		return 0.35 + 0.85 * v + (v >= 1 and 0.25 or 0)
	end
	return math.max(1, math.floor((1 - vf(n) / vf(n + e)) * 100 + 0.5))
end
-- web staff caps (smAct staff): cashiers tier.cash × 2 + 2, stockers tier.stock × 2 + 2, security 6, manager 1
function SM.StaffMax(t, k)
	local tr = SM.TIER[t.tier]
	return ({ cash = tr.cash * 2 + 2, stock = tr.stock * 2 + 2, sec = 6, mgr = 1 })[k]
end

function SM.Hour(s, log)
	s.hrs = (s.hrs or 0) + 1
	local day = s.hrs
	for k, t in pairs(s.smkt or {}) do
		local ci = tonumber(k)
		local lv = SM.Lv(s, ci)
		if lv > 0 then
			t = SM.S(s, ci)
			local c = Data.Cities[ci]
			local tr = SM.TIER[t.tier]
			if t.alc then -- web smHour -> smAutoLco: keep stocked from my logistics centers
				pcall(require(Shared:WaitForChild("LcOps")).SmAuto, s, ci, t, log)
			end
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
				local q = math.min(t.sh[g], q0 * (table.find(fav, g) and 1.3 or 1) * SM.GF(t, g))
				t.sh[g] -= q
				units += q
			end
			local pth = 0.05 * (t.st.sec > 0 and 0.4 * (1 - 0.15 * (SM.SL(t, "sec") - 1)) or 1)
			if #on > 0 and math.random() < pth then
				local g = on[math.random(#on)]
				local q = t.sh[g] * (0.1 + math.random() * 0.15)
				t.sh[g] -= q
				table.insert(log, ("🛒 Shoplifters took %d %s from your supermarket in %s"):format(math.floor(q), string.lower(Data.Goods[g].name), c.name))
			end
			if t.st.stock > 0 and SM.SL(t, "stock") >= 2 then -- web: 2nd restock after sales from stocker level 2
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

-- player actions: a = tier | mk | staff | train | add | good | ab | promo | loy | sb | fxbuy (x = fixture kind) | fxsell (x = fixture id) |
-- slot (x = fixture id, y = slot: take that good off the fixture)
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
	elseif a == "alc" then -- web smAct alc: keep stocked from centers on/off (places orders at once when turned on)
		t.alc = not t.alc or nil
		if t.alc then
			local n = require(Shared:WaitForChild("LcOps")).SmAuto(s, ci, t, {})
			return true, "Keep stocked from centers is on" .. (n > 0 and (": %d order%s placed"):format(n, n > 1 and "s" or "") or "")
		end
		return true, "Keep stocked from centers is off"
	elseif a == "lco" then -- web smAct lco: order good x (y units) from the center in city t2 with its first idle vehicle
		local Ops = require(Shared:WaitForChild("LcOps"))
		local src = tonumber(type(y) == "table" and y[1])
		local q = tonumber(type(y) == "table" and y[2])
		local v = src and Ops.Vehicles(s, src, ci)[1]
		if not v then
			return false, "No idle plane, or truck on the same continent, parked at that center"
		end
		return Ops.LcoNew(s, ci, src, x, q, v.id, true, {})
	elseif a == "lcox" then
		return require(Shared:WaitForChild("LcOps")).LcoCancel(s, x, {})
	elseif a == "mk" then
		t.mk = math.clamp(math.floor(tonumber(x) or 3), 1, 5)
		return true, SM.MK[t.mk].n .. " prices"
	elseif a == "staff" then
		local d = (y == 1) and 1 or -1
		local max = SM.StaffMax(t, x)
		if not max then
			return false, "Unknown job"
		end
		t.st[x] = math.clamp((t.st[x] or 0) + d, 0, max)
		return true, "Staff updated"
	elseif a == "keep" then -- web smAct keep: 0 clears the target
		if not table.find(t.ls, x) then
			return false, "Not on sale here"
		end
		local v = math.clamp(math.floor(tonumber(y) or 0), 0, SM.Cap(s, ci, t))
		t.keep[x] = v > 0 and v or nil
		fill(s, ci, t, x, false)
		return true, v > 0 and ("Keeping %s at %d"):format(Data.Goods[x].name, v) or "Keep-at target cleared"
	elseif a == "kmax" then
		local cp = SM.Cap(s, ci, t)
		for _, g in ipairs(t.ls) do
			t.keep[g] = cp
			fill(s, ci, t, g, false)
		end
		return true, ("Keeping all %d on-sale goods at %d"):format(#t.ls, cp)
	elseif a == "cap" then
		local v = tonumber(x)
		if not v or v ~= v or v < 0 or v > 1e12 then
			return false, "Bad amount"
		end
		t.cap = math.floor(v + 0.5)
		return true, ("Auto-buy limit set to %s a day"):format(money(t.cap))
	elseif a == "add" then
		for _, ad in ipairs(SM.ADD) do
			if ad.k == x and not t.add[x] then
				local cost = math.floor(ad.cost * p + 0.5)
				if s.cash < cost then
					return false, "Not enough cash"
				end
				s.cash -= cost
				t.add[x] = true
				SM.FixLay(s, ci, t) -- web smAct add -> smFixLay
				return true, ad.n .. " opened"
			end
		end
		return false, "Already built"
	elseif a == "good" then
		if not Data.Goods[x] or not table.find(SM.G, x) then
			return false, "Not sold in supermarkets"
		end
		if table.find(t.ls, x) then
			for _, f in ipairs(t.lay) do
				for j, g in ipairs(f.g) do
					if g == x then
						f.g[j] = false
					end
				end
			end
			drop(s, ci, t, { x })
			return true, "Taken off the shelves"
		end
		local f, j = SM.Free(t, x)
		if not f then
			return false, "No free shelf slot. Buy a fixture below"
		end
		f.g[j] = x
		SM.Sync(t)
		fill(s, ci, t, x, false)
		return true, ("%s put on a %s"):format(Data.Goods[x].name, string.lower(SM.FX[f.k].n))
	elseif a == "train" then -- web smAct train
		if not JW[x] then
			return false, "Unknown job"
		end
		local l = SM.SL(t, x)
		if l >= SM.SLMAX then
			return false, "Already fully trained"
		end
		if not ((t.st[x] or 0) > 0) then
			return false, "Hire someone first"
		end
		local fee = SM.TrainFee(t, x, p)
		if s.cash < fee then
			return false, "Not enough cash"
		end
		s.cash -= fee
		t.sl[x] = l + 1
		return true, ("%s trained to level %d for %s. Pay now %s/day each."):format(({ cash = "Cashiers", stock = "Stockers", sec = "Security guards", mgr = "Store manager" })[x], l + 1, money(fee), money(SM.Pay(t, x, p)))
	elseif a == "fxbuy" then -- web smFxAdd(c, k, x, z, r): y = {x, z, r} (build mode) or nil (first free spot, the list UI)
		local d = type(x) == "string" and SM.FX[x]
		if not d then
			return false, "Unknown fixture"
		end
		local tr = SM.TIER[t.tier]
		if #t.lay >= tr.fx then
			return false, ("A %s holds at most %d fixtures. Upgrade the store for more floor space."):format(tr.n, tr.fx)
		end
		local f = { i = t.fid, k = x, g = {}, x = 0, z = 0, r = 0 }
		for j = 1, d.sl do
			f.g[j] = false
		end
		if y ~= nil then
			if type(y) ~= "table" then
				return false, "That spot is blocked"
			end
			f.x, f.z, f.r = SM.Num(y[1]), SM.Num(y[2]), math.floor(SM.Num(y[3]) or 0) % 4
			if not SM.Fits(t, f) then
				return false, "That spot is blocked"
			end
		elseif not (SM.Spot(t, f, 0.6) or SM.Spot(t, f, 0)) then
			return false, "No free floor space. Sell or move a fixture first"
		end
		local v = SM.FxCost(ci, x)
		if s.cash < v then
			return false, "Not enough cash"
		end
		s.cash -= v
		f.pd = v
		t.fid += 1
		table.insert(t.lay, f)
		return true, ("%s bought for %s"):format(d.n, money(v))
	elseif a == "fxmove" then -- web smFxMove(c, i, x, z, r): y = {x, z, r}
		local id = tonumber(x)
		for _, f in ipairs(t.lay) do
			if f.i == id then
				if type(y) ~= "table" then
					return false, "That spot is blocked"
				end
				local n = { i = f.i, k = f.k, x = SM.Num(y[1]), z = SM.Num(y[2]), r = math.floor(SM.Num(y[3]) or 0) % 4 }
				if not SM.Fits(t, n) then
					return false, "That spot is blocked"
				end
				f.x, f.z, f.r = n.x, n.z, n.r
				return true, ""
			end
		end
		return false, "Gone"
	elseif a == "fxsell" then -- web smFxSell: round(smFxCost x SM_FX_REFUND) back, goods to the depot
		local id = tonumber(x)
		for i, f in ipairs(t.lay) do
			if f.i == id then
				table.remove(t.lay, i)
				local v = math.floor(SM.FxCost(ci, f.k) * SM.FX_REFUND + 0.5)
				s.cash += v
				local n = drop(s, ci, t, f.g)
				return true, ("Sold the %s for %s.%s"):format(string.lower(SM.FX[f.k].n), money(v), n > 0 and (" %d units went back to your depot."):format(math.floor(n + 0.5)) or "")
			end
		end
		return false, "Gone"
	elseif a == "slot" then -- web smSlotSet(.., null): empty one slot
		local id, j = tonumber(x), tonumber(y)
		for _, f in ipairs(t.lay) do
			if f.i == id and j and f.g[j] ~= nil then
				local old = f.g[j]
				f.g[j] = false
				drop(s, ci, t, { old })
				return true, "Slot cleared"
			end
		end
		return false, "Gone"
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

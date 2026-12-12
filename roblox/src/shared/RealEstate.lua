-- Real estate developments (web SKY, skyQuote, skyStep, skyTick, skyDay, skyRent, skyVal, skyUpCost, skySettle).
-- s.sky = {acc (game hours to run), l = {{id, city, k, s (stage), p (0..1), f (stage funded), paid, sk (strike game-hours left), u, up, done}}}.
-- Each stage needs labour cash plus building materials from your depot in that city. Finished buildings earn rent.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Economy = require(Shared:WaitForChild("Economy"))

local RE = {}
RE.OCC, RE.SET, RE.SKP, RE.MAT = 0.9, 0.03, 0.05, 0.3
RE.T = {
	{ k = "apt", n = "Apartment block", i = "🏠", fl = 12, cost = 1200000, rent = 260000, d = { 1, 2, 1, 1 }, min = 1 },
	{ k = "res", n = "Residential tower", i = "🏢", fl = 30, cost = 2500000, rent = 540000, d = { 2, 3, 2, 2 }, min = 1 },
	{ k = "retail", n = "Retail park", i = "🏪", fl = 2, cost = 2000000, rent = 450000, d = { 1, 2, 2, 1 }, min = 1, shop = true },
	{ k = "mall", n = "Shopping mall", i = "🛍️", fl = 3, cost = 4000000, rent = 900000, d = { 2, 3, 3, 2 }, min = 2, shop = true },
	{ k = "off", n = "Office tower", i = "🏙️", fl = 55, cost = 6000000, rent = 1260000, d = { 2, 4, 3, 3 }, min = 3 },
	{ k = "hotel", n = "Luxury hotel", i = "🏨", fl = 40, cost = 8000000, rent = 1720000, d = { 2, 4, 3, 3 }, min = 3 },
	{ k = "mixed", n = "Mixed-use tower", i = "🌆", fl = 70, cost = 10000000, rent = 2150000, d = { 3, 4, 3, 3 }, min = 3 },
	{ k = "mega", n = "Mega mall", i = "🏬", fl = 5, cost = 12000000, rent = 2520000, d = { 3, 4, 4, 3 }, min = 4, shop = true },
	{ k = "arena", n = "Arena", i = "🏟️", fl = 4, cost = 15000000, rent = 3150000, d = { 3, 4, 4, 3 }, min = 4, shop = true },
	{ k = "sup", n = "Supertall", i = "🗼", fl = 100, cost = 18000000, rent = 3600000, d = { 3, 5, 4, 4 }, min = 4 },
	{ k = "mtall", n = "Megatall", i = "🌇", fl = 160, cost = 40000000, rent = 7800000, d = { 4, 6, 5, 5 }, min = 5 },
}
RE.TK = {}
for _, t in ipairs(RE.T) do
	RE.TK[t.k] = t
end
RE.ST = { { n = "Foundations", c = 0.2 }, { n = "Steel frame", c = 0.35 }, { n = "Facade", c = 0.25 }, { n = "Fit-out", c = 0.2 } }
RE.ML = { { n = "Site works", c = 0.2 }, { n = "Structure", c = 0.35 }, { n = "Roof and atrium", c = 0.2 }, { n = "Shop fit-out", c = 0.25 } }
RE.MX = { { concrete = 0.75, lumber = 0.25 }, { steel = 0.7, concrete = 0.3 }, { glass = 0.8, steel = 0.2 }, { glass = 0.5, electronics = 0.5 } }
RE.U = { max = 18, c = 0.1, g = 1.22, r = 1.08 }
RE.DEMAND = { 0.75, 0.9, 1, 1.15, 1.3 }

local function city(pj)
	return Data.Cities[pj.city]
end
local function P(c)
	return Economy.PRICE[c.size or 3]
end
function RE.Stages(pj)
	return RE.TK[pj.k].shop and RE.ML or RE.ST
end
function RE.Cost(T, c)
	return math.floor(T.cost * P(c) ^ 1.3 + 0.5)
end
function RE.Mats(pj, st)
	local c, T = city(pj), RE.TK[pj.k]
	st = st or pj.s
	local b = RE.Cost(T, c) * RE.Stages(pj)[st].c * RE.MAT
	local o = {}
	for g, share in pairs(RE.MX[st]) do
		o[g] = math.ceil(b * share / Data.Goods[g].price)
	end
	return o
end
function RE.Quote(s, pj)
	local c = city(pj)
	local v = math.floor(RE.Cost(RE.TK[pj.k], c) * RE.Stages(pj)[pj.s].c * (1 - RE.MAT) + 0.5)
	local need = RE.Mats(pj)
	local inv = (s.inv or {})[tostring(pj.city)] or {}
	local short = {}
	local ok = true
	for g, q in pairs(need) do
		if (inv[g] or 0) < q then
			short[g] = q - math.floor(inv[g] or 0)
			ok = false
		end
	end
	return { v = v, ok = ok, need = need, short = short }
end
function RE.UpCost(pj)
	return math.floor(RE.Cost(RE.TK[pj.k], city(pj)) * RE.U.c * RE.U.g ^ (pj.u or 0) + 0.5)
end
function RE.Settle(pj)
	return math.floor(RE.Cost(RE.TK[pj.k], city(pj)) * RE.SET + 0.5)
end
function RE.Rent(pj)
	if not pj.done then
		return 0
	end
	local T, c = RE.TK[pj.k], city(pj)
	return T.rent * P(c) * RE.DEMAND[c.size or 3] * RE.U.r ^ math.min(RE.U.max, pj.u or 0) * RE.OCC
end
function RE.Income(s)
	local t = 0
	local Gov = require(Shared:WaitForChild("Gov"))
	for _, pj in ipairs((s.sky or {}).l or {}) do
		t += RE.Rent(pj) * Gov.RentLaw(s, city(pj))
	end
	return t
end
function RE.Val(pj)
	return math.floor(pj.done and (RE.Cost(RE.TK[pj.k], city(pj)) * 0.9 + (pj.up or 0) * 0.6) or (pj.paid * 0.6))
end
function RE.Assets(s)
	local t = 0
	for _, pj in ipairs((s.sky or {}).l or {}) do
		t += RE.Val(pj)
	end
	return t
end
function RE.Why(s, pj)
	if pj.done then
		return ""
	end
	if not pj.f then
		return RE.Quote(s, pj).ok and "funds" or "mats"
	end
	if (pj.sk or 0) > 0 then
		return "strike"
	end
	return ""
end

local function step(s, pj, log)
	local T, c = RE.TK[pj.k], city(pj)
	if pj.done then
		return
	end
	if not pj.f then
		local q = RE.Quote(s, pj)
		if q.ok and s.cash >= q.v then
			local inv = s.inv[tostring(pj.city)]
			for g, n in pairs(q.need) do
				inv[g] -= n
				if inv[g] < 1e-6 then
					inv[g] = nil
				end
			end
			s.cash -= q.v
			pj.paid += q.v
			pj.f = true
		else
			return
		end
	end
	if (pj.sk or 0) > 0 then
		pj.sk -= 1
		return
	end
	pj.p += 1 / (T.d[pj.s] * 24)
	if pj.p >= 1 then
		pj.p = 0
		pj.s += 1
		pj.f = false
		if pj.s > #RE.Stages(pj) then
			pj.done, pj.s, pj.p, pj.f = true, #RE.Stages(pj), 1, true
			table.insert(log, ("%s Your %s in %s is finished. Tenants are moving in."):format(T.i, string.lower(T.n), c.name))
		else
			table.insert(log, ("%s %s: %s done, %s next."):format(T.i, c.name, string.lower(RE.Stages(pj)[pj.s - 1].n), string.lower(RE.Stages(pj)[pj.s].n)))
		end
	end
end
-- run game hours (24 per real hour)
function RE.Tick(s, gameHours, log)
	local sk = s.sky
	if not sk or #sk.l == 0 then
		return
	end
	sk.acc = (sk.acc or 0) + gameHours
	while sk.acc >= 1 do
		sk.acc -= 1
		for _, pj in ipairs(sk.l) do
			step(s, pj, log)
		end
	end
end
-- once per game day: crews may strike (5%), 1-3 days unless settled
function RE.Day(s, log)
	for _, pj in ipairs((s.sky or {}).l or {}) do
		if not pj.done and pj.f and (pj.sk or 0) <= 0 and math.random() < RE.SKP then
			local d = math.random(3)
			pj.sk = d * 24
			table.insert(log, ("🪧 Construction crews walked off your %s site in %s. Work stops for about %d day%s unless you settle."):format(string.lower(RE.TK[pj.k].n), city(pj).name, d, d > 1 and "s" or ""))
		end
	end
end

function RE.Act(s, a, x, y)
	s.sky = s.sky or { l = {}, nid = 1 }
	local sk = s.sky
	if a == "start" then
		local T, c = RE.TK[x], Data.Cities[y]
		if not (T and c) then
			return false, "Unknown building"
		end
		if (c.size or 3) < T.min then
			return false, ("Needs a size %d+ city"):format(T.min)
		end
		sk.nid = (sk.nid or 1)
		table.insert(sk.l, { id = sk.nid, city = y, k = x, s = 1, p = 0, f = false, paid = 0, sk = 0, u = 0, up = 0 })
		sk.nid += 1
		return true, ("%s site started in %s. Deliver materials to your depot there."):format(T.n, c.name)
	end
	local pj, idx
	for i, p in ipairs(sk.l) do
		if p.id == x then
			pj, idx = p, i
		end
	end
	if not pj then
		return false, "Gone"
	end
	if a == "upg" then
		if not pj.done or (pj.u or 0) >= RE.U.max then
			return false, "Can't upgrade"
		end
		local k = RE.UpCost(pj)
		if s.cash < k then
			return false, "Not enough cash"
		end
		s.cash -= k
		pj.u = (pj.u or 0) + 1
		pj.up = (pj.up or 0) + k
		return true, ("Upgraded to level %d"):format(pj.u)
	elseif a == "settle" then
		local k = RE.Settle(pj)
		if s.cash < k then
			return false, "Not enough cash"
		end
		s.cash -= k
		pj.sk = 0
		return true, "Strike settled: crews are back on site"
	elseif a == "sell" then
		local v = RE.Val(pj)
		s.cash += v
		table.remove(sk.l, idx)
		return true, ("Sold for $%d"):format(v)
	end
	return false, "Unknown action"
end

return RE

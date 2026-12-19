-- Real estate developments (web SKY, skyQuote, skyWhy, skyStep, skyTick, skyDay, skyHit, skyLeft, skyRent, skyVal, skyUpCost, skySettle).
-- s.sky = {acc (game hours to run), l = {{id, city, k, s (stage), p (0..1), f (stage funded), paid, sk (strike game-hours left), u, up, done,
--   dh = {s = strike hours, w = storm hours, x = war hours lost}}}}.
-- Each stage needs labour cash plus building materials from your depot in that city. Finished buildings earn rent.
-- Work halts in an uninhabitable city ("rad"), outdoor stages stop under a storm (WorldExtras.StormAt), war damage slows work
-- and a strike on the city sets the current stage back (RE.Hit, called from Civil's strike path).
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
-- out = outdoor stage (stopped by storms, web SKY.st / SKY.ml)
RE.ST = { { n = "Foundations", out = true, c = 0.2 }, { n = "Steel frame", out = true, c = 0.35 }, { n = "Facade", out = true, c = 0.25 }, { n = "Fit-out", out = false, c = 0.2 } }
RE.ML = { { n = "Site works", out = true, c = 0.2 }, { n = "Structure", out = true, c = 0.35 }, { n = "Roof and atrium", out = true, c = 0.2 }, { n = "Shop fit-out", out = false, c = 0.25 } }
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
-- web skyRent (2326): with a save s, no rent in an uninhabitable city, × popDem (shop types) × dmgMult (rentLaw is in RE.Income)
function RE.Rent(pj, s)
	if not pj.done then
		return 0
	end
	local T, c = RE.TK[pj.k], city(pj)
	local m = 1
	if s then
		local Civil = require(Shared:WaitForChild("Civil"))
		if Civil.Unh(s, pj.city) then
			return 0
		end
		m = (T.shop and Civil.PopDem(s, c.country) or 1) * Civil.DmgMult(s, pj.city)
	end
	return T.rent * P(c) * RE.DEMAND[c.size or 3] * RE.U.r ^ math.min(RE.U.max, pj.u or 0) * RE.OCC * m
end
-- web skyRent (2326): the rent one building pays you per hour, rent law included (what RE.Income adds up and the UI shows)
function RE.Paid(pj, s)
	return RE.Rent(pj, s) * require(Shared:WaitForChild("Gov")).RentLaw(s, city(pj))
end
function RE.Income(s)
	local t = 0
	for _, pj in ipairs((s.sky or {}).l or {}) do
		t += RE.Paid(pj, s)
	end
	return t
end
-- web skyVal (2328): a finished building × the city's house-price factor flipMk (Props.Mk) when the save is given
function RE.Val(pj, s)
	return math.floor(pj.done and (RE.Cost(RE.TK[pj.k], city(pj)) * 0.9 + (pj.up or 0) * 0.6) * (s and require(Shared:WaitForChild("Props")).Mk(s, pj.city) or 1) or (pj.paid * 0.6))
end
function RE.Assets(s)
	local t = 0
	for _, pj in ipairs((s.sky or {}).l or {}) do
		t += RE.Val(pj, s)
	end
	return t
end
-- old saves: delay tracker
local function dh(pj)
	if type(pj.dh) ~= "table" then
		pj.dh = { s = 0, w = 0, x = 0 }
	end
	pj.dh.s, pj.dh.w, pj.dh.x = pj.dh.s or 0, pj.dh.w or 0, pj.dh.x or 0
	return pj.dh
end
RE.Dh = dh
-- web skyWhy: why a site is not moving at time t ("" = working)
function RE.Why(s, pj, t)
	if pj.done then
		return ""
	end
	t = t or os.time()
	if require(Shared:WaitForChild("Civil")).Unh(s, pj.city, t) then
		return "rad"
	end
	if not pj.f then
		return RE.Quote(s, pj).ok and "funds" or "mats"
	end
	if (pj.sk or 0) > 0 then
		return "strike"
	end
	local st = RE.Stages(pj)[pj.s]
	if st and st.out and require(Shared:WaitForChild("WorldExtras")).StormAt(city(pj), t) then
		return "storm"
	end
	return ""
end
-- web skyHtml WHY texts and the delay line (pj.dh: weather / strikes / war hours)
RE.WHY = { rad = "☢ Halted: the city is uninhabitable", funds = "💰 Waiting for funds", mats = "🧱 Waiting for materials in this depot", strike = "🪧 Crews on strike", storm = "⛈ Storm: outdoor work stopped", [""] = "🏗 Building" }
function RE.Delays(pj)
	local d = dh(pj)
	local a = {}
	if d.w >= 1 then
		table.insert(a, ("weather %d h"):format(math.floor(d.w + 0.5)))
	end
	if d.s >= 1 then
		table.insert(a, ("strikes %d h"):format(math.floor(d.s + 0.5)))
	end
	if d.x >= 1 then
		table.insert(a, ("war %d h"):format(math.floor(d.x + 0.5)))
	end
	return table.concat(a, ", "), d.w + d.s + d.x
end
-- web skyLeft: game days of work left
function RE.Left(pj)
	local T = RE.TK[pj.k]
	local d = (1 - pj.p) * T.d[pj.s]
	for i = pj.s + 1, #RE.Stages(pj) do
		d += T.d[i]
	end
	return d
end
-- web skyHit: a strike on city ci with added damage l sets each unfinished site there back by max(5%, 60% x l) of the stage,
-- never below 0. The dev account loses nothing (dev = s.devp / Economy.IsDev, web GOV_IMMUNE).
function RE.Hit(s, ci, l, dev, log)
	local sk = s.sky
	if dev or type(sk) ~= "table" or type(sk.l) ~= "table" then
		return
	end
	local c = Data.Cities[ci]
	if not c then
		return
	end
	for _, pj in ipairs(sk.l) do
		if pj.city == ci and not pj.done then
			local T = RE.TK[pj.k]
			local lost = math.min(pj.p or 0, math.max(0.05, 0.6 * math.min(1, l or 0)))
			if T and lost > 0 then
				pj.p -= lost
				dh(pj).x += lost * T.d[pj.s] * 24
				if log then
					table.insert(log, ("💥 A strike on %s damaged your %s site: %s set back %d%%."):format(c.name, T.shop and "mall" or "tower", string.lower(RE.Stages(pj)[pj.s].n), math.floor(lost * 100 + 0.5)))
				end
			end
		end
	end
end

-- web skyStep: one game hour of work at time t
local function step(s, pj, log, t)
	local T, c = RE.TK[pj.k], city(pj)
	if pj.done or not (T and c) then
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
	local d = dh(pj)
	local w = RE.Why(s, pj, t)
	if w == "strike" then
		pj.sk -= 1
		d.s += 1
		return
	end
	if w == "storm" then
		d.w += 1
		return
	end
	if w == "rad" and (pj.sk or 0) > 0 then
		pj.sk -= 1 -- web pj.sk is an end time: a strike runs out even while the city is uninhabitable
	end
	if w ~= "" then
		return
	end
	local war = require(Shared:WaitForChild("Civil")).DmgLvl(s, pj.city, t)
	local r = math.max(0.1, 1 - war)
	if war > 0.005 then
		d.x += 1 - r
	end
	pj.p += r / (T.d[pj.s] * 24)
	if pj.p >= 1 then
		pj.p = 0
		pj.s += 1
		pj.f = false
		if pj.s > #RE.Stages(pj) then
			pj.done, pj.s, pj.p, pj.f = true, #RE.Stages(pj), 1, true
			local dl = math.floor(d.w + d.s + d.x + 0.5)
			table.insert(log, ("%s Your %s in %s is finished%s. Tenants are moving in."):format(T.i, string.lower(T.n), c.name, dl >= 1 and (" after %d hours of delays"):format(dl) or ""))
		else
			table.insert(log, ("%s %s: %s done, %s next."):format(T.i, c.name, string.lower(RE.Stages(pj)[pj.s - 1].n), string.lower(RE.Stages(pj)[pj.s].n)))
		end
	end
end
-- run game hours (24 per real hour, so one game hour = 150 s); now = real time at the end of the run, each step is checked
-- (fallout, storm, damage) at its own time like web skyTick
function RE.Tick(s, gameHours, log, now)
	local sk = s.sky
	if not sk or #sk.l == 0 then
		return
	end
	now = now or os.time()
	sk.acc = (sk.acc or 0) + gameHours
	local n = math.floor(sk.acc)
	for i = 1, n do
		sk.acc -= 1
		local t = now - (n - i) * 150
		for _, pj in ipairs(sk.l) do
			step(s, pj, log, t)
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
		table.insert(sk.l, { id = sk.nid, city = y, k = x, s = 1, p = 0, f = false, paid = 0, sk = 0, u = 0, up = 0, dh = { s = 0, w = 0, x = 0 } })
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
		local v = RE.Val(pj, s)
		s.cash += v
		table.remove(sk.l, idx)
		return true, ("Sold for $%d"):format(v)
	end
	return false, "Unknown action"
end

return RE

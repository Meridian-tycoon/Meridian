-- World extras (web GXCFG, dzHit/dzDay/dzMult/dzPrem, ssnIdx/ssnMult, ltScratch/ltBuy/ltDraw, spSeason/spMult, gxDay/gxMult/gxUpk/gxAct)
-- and weather storms (web stormsOfWeek/activeStorms/stormCenter/stormAt/stormMult: GX.StormsOfWeek/Storms/StormCenter/StormAt/StormMult).
-- s.dsx = {act = {[ci] = {k, m, d, left}}, ins = {[ci] = true}, hist}, s.lto = {tk, hist, fd, pd, pn, spent, won}, s.spt = {cl = {[ci] = club}, tr}.
-- Runs once per game day (s.days) from the production loop. Seasons follow the real UTC month like the web game.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local GX = {}
GX.DZ = {
	p = 0.05, own = 0.5, cashCap = 0.25,
	k = {
		quake = { n = "Earthquake", i = "🏚", m = 0.5, d = 5, rep = 0.06, w = 0.03 },
		storm = { n = "Severe storm", i = "🌀", m = 0.65, d = 3, rep = 0.03, w = 0.08 },
		flood = { n = "Flood", i = "🌊", m = 0.6, d = 4, rep = 0.04, w = 0.08 },
	},
	order = { "quake", "storm", "flood" },
	hz = {
		quake = { "Los Angeles", "Mexico City", "Lima", "Santiago", "Istanbul", "Tokyo", "Manila", "Jakarta", "Auckland", "Anchorage", "Reykjavík", "Bogotá", "Seoul", "Taipei" },
		storm = { "Miami", "Houston", "New York", "Manila", "Hong Kong", "Shanghai", "Tokyo", "Mumbai", "Sydney", "Newcastle" },
		flood = { "Bangkok", "Jakarta", "Mumbai", "Lagos", "Amsterdam", "Shanghai", "Houston", "London", "Delhi", "São Paulo", "Buenos Aires", "Cairo" },
	},
	ins = { rate = 0.0005, lossKeep = 0.35, repKeep = 0.2 },
}
local HZ = {}
for k, l in pairs(GX.DZ.hz) do
	HZ[k] = {}
	for _, n in ipairs(l) do
		HZ[k][n] = true
	end
end
GX.SSN = { { "spring", "Spring", "🌸" }, { "summer", "Summer", "☀" }, { "autumn", "Autumn", "🍂" }, { "winter", "Winter", "❄" } }
GX.SFX = {
	spring = { smoothie = 0.05, pretzel = 0.05, cart = 0.03 },
	summer = { hotel = 0.15, airline = 0.12, airport = 0.1, icecream = 0.2, smoothie = 0.15, busline = 0.08, taxico = 0.05, casino = 0.05, gasstation = 0.05, coffeecart = -0.08, noodle = -0.1 },
	autumn = { rest = 0.05, pretzel = 0.08, icecream = -0.05, hotel = -0.03 },
	winter = { gasstation = 0.15, coffeecart = 0.12, kiosk = 0.08, noodle = 0.15, rest = 0.05, icecream = -0.2, smoothie = -0.12, hotel = -0.08, airline = -0.05 },
}
GX.SLEN, GX.TROP = 30, 15
GX.LT = { uMin = 250, uMax = 50000, uInc = 0.4, scr = { { 0.005, 50, "💎" }, { 0.04, 5, "🍀" }, { 0.10, 2, "⭐" }, { 0.25, 1, "🍒" } }, paidMax = 10, maxTk = 10, nums = 20, pick = 3, pay = { [0] = 0, 0.5, 6, 500 }, every = 7 }
GX.SP = {
	tiers = { { n = "Amateur club", c = 150000, u = 600, bo = 0.04 }, { n = "Pro club", c = 2500000, u = 6000, bo = 0.07 }, { n = "Elite franchise", c = 25000000, u = 45000, bo = 0.10 } },
	maxB = 5, bStep = 0.05, p0 = 0.36, games = 30, champ = 0.62, play = 0.5, sell = 0.5,
}
GX.SPNM = { "Rovers", "United", "Mariners", "Comets", "Titans", "Athletic", "Wanderers", "Royals", "Falcons", "Kings" }

local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
function GX.S(s)
	s.dsx = s.dsx or {}
	s.dsx.act = s.dsx.act or {}
	s.dsx.ins = s.dsx.ins or {}
	s.dsx.hist = s.dsx.hist or {}
	s.lto = s.lto or {}
	local t = s.lto
	t.tk, t.hist = t.tk or {}, t.hist or {}
	t.fd, t.pd, t.pn, t.spent, t.won = t.fd or 0, t.pd or 0, t.pn or 0, t.spent or 0, t.won or 0
	s.spt = s.spt or {}
	s.spt.cl = s.spt.cl or {}
	s.spt.tr = s.spt.tr or 0
	return s.dsx
end
local function owns(s, ci)
	for _, b in ipairs(s.biz or {}) do
		if b.city == ci then
			return true
		end
	end
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			return true
		end
	end
	return false
end
GX.Owns = owns

-- Disasters ------------------------------------------------------------------
function GX.Haz(c, k)
	local function f(k2)
		return (HZ[k2][c.name] and 1 or GX.DZ.k[k2].w) * ((k2 == "storm" and math.abs(c.lat) > 55) and 0.5 or 1)
	end
	if k then
		return f(k)
	end
	return f("quake") + f("storm") + f("flood")
end
-- Value of everything you own in a city (web dzVal), with lazy requires to avoid cycles.
function GX.Val(s, ci)
	local Retail = require(Shared:WaitForChild("Retail"))
	local Economy = require(Shared:WaitForChild("Economy"))
	local c, v = Data.Cities[ci], 0
	for _, b in ipairs(s.biz or {}) do
		if b.city == ci then
			v += Economy.Value(b)
		end
	end
	for _, x in ipairs(s.shops or {}) do
		local bz = Retail.ByKey[x.k]
		if x.city == ci and bz then
			v += Retail.Value(bz, c, x.level or 1, x.ls) / 0.75
		end
	end
	return v
end
function GX.Prem(s, ci)
	local c = Data.Cities[ci]
	return c and math.floor(GX.Val(s, ci) * GX.DZ.ins.rate * (0.5 + math.min(1.5, GX.Haz(c))) + 0.5) or 0
end
local function pickW(list, w)
	local t = 0
	for _, x in ipairs(list) do
		t += w(x)
	end
	local r = math.random() * t
	for _, x in ipairs(list) do
		r -= w(x)
		if r <= 0 then
			return x
		end
	end
	return list[#list]
end
function GX.Hit(s, ci, k, log)
	local d, K, C, c = GX.S(s), GX.DZ.k[k], GX.DZ, Data.Cities[ci]
	if not (K and c) or d.act[tostring(ci)] then
		return
	end
	-- God's Scythe shelter / calm blocks natural disasters (a disaster the Scythe itself calls still lands)
	if not (type(s.scy) == "table" and s.scy.reaping) and require(script.Parent:WaitForChild("Deep")).ScyBlocks(s, ci) then
		return
	end
	local sev = 0.6 + math.random() * 0.6
	local ins, own = d.ins[tostring(ci)] and true or false, owns(s, ci)
	local val = own and GX.Val(s, ci) or 0
	local rep = math.floor(val * K.rep * sev * (ins and C.ins.repKeep or 1) + 0.5)
	rep = math.min(rep, math.max(0, math.floor(s.cash * C.cashCap)))
	local m = 1 - (1 - K.m) * math.min(1, sev) * (ins and C.ins.lossKeep or 1)
	m = math.floor(m * 1000 + 0.5) / 1000
	d.act[tostring(ci)] = { k = k, m = m, d = K.d, left = K.d }
	if rep > 0 then
		s.cash -= rep
	end
	table.insert(d.hist, 1, { k = k, c = ci, rep = rep, m = m, d = K.d, ins = ins, own = own, day = s.days or 0 })
	while #d.hist > 12 do
		table.remove(d.hist)
	end
	table.insert(log, ("%s %s hits %s%s"):format(K.i, K.n, c.name, own and (": your businesses there lose %d%% income for %d days%s%s"):format(math.floor((1 - m) * 100 + 0.5), K.d, rep > 0 and (", repairs " .. money(rep)) or "", ins and " (insured)" or "") or ""))
end
function GX.DzDay(s, log)
	local d, C = GX.S(s), GX.DZ
	for id, a in pairs(d.act) do
		a.left -= 1
		if a.left <= 0 then
			d.act[id] = nil
		end
	end
	if math.random() >= C.p then
		return
	end
	local mine, all = {}, {}
	for ci, c in ipairs(Data.Cities) do
		if not d.act[tostring(ci)] then
			table.insert(all, ci)
			if owns(s, ci) then
				table.insert(mine, ci)
			end
		end
	end
	local pool = (#mine > 0 and math.random() < C.own) and mine or all
	if #pool == 0 then
		return
	end
	local ci = pickW(pool, function(x)
		return GX.Haz(Data.Cities[x])
	end)
	local k = pickW(C.order, function(k)
		return GX.Haz(Data.Cities[ci], k)
	end)
	GX.Hit(s, ci, k, log)
end
function GX.DzMult(s, ci)
	local a = s.dsx and s.dsx.act and s.dsx.act[tostring(ci)]
	if not a then
		return 1
	end
	local f = math.clamp(a.left / math.max(1, a.d), 0, 1)
	return 1 - (1 - a.m) * f
end

-- Seasons --------------------------------------------------------------------
function GX.SsnIdx(c)
	local m = tonumber(os.date("!%m")) - 1
	local i = math.floor(((m + 10) % 12) / 3) + 1
	if c and c.lat < 0 then
		i = (i + 1) % 4 + 1
	end
	return i
end
function GX.SsnMult(c, key)
	local fx = GX.SFX[GX.SSN[GX.SsnIdx(c)][1]][key]
	if not fx then
		return 1
	end
	return 1 + math.clamp(fx * (math.abs(c.lat) < GX.TROP and 0.5 or 1), -0.2, 0.2)
end
function GX.SsnLeft()
	local t = os.date("!*t")
	local m = t.month - 1
	local nx = 99
	for _, x in ipairs({ 2, 5, 8, 11 }) do
		local v = x > m and x or x + 12
		nx = math.min(nx, v)
	end
	local tgt = os.time({ year = t.year + (nx > 11 and 1 or 0), month = nx % 12 + 1, day = 1, hour = 0 })
	local now = os.time(os.date("!*t"))
	return math.max(1, math.ceil((tgt - now) / 86400))
end

-- Weather storms (web WEEK, rng, stormsOfWeek, activeStorms, stormCenter, stormAt, stormMult, index.html 3784-3801) --
-- Two drifting storms a week, 4-6 h each, seeded by the week number so every server (and the web game) agrees.
-- Times are in seconds (os.time / GetServerTimeNow); the week number is the same as the web's floor(ms / WEEK).
GX.WEEK = 7 * 24 * 3600
local M32 = 4294967296
-- Math.imul for uint32 values: low 32 bits of a*b, split in 16-bit halves so doubles stay exact
local function imul(a, b)
	local ah, al = bit32.rshift(a, 16), bit32.band(a, 0xffff)
	local bh, bl = bit32.rshift(b, 16), bit32.band(b, 0xffff)
	return (al * bl + bit32.lshift(bit32.band(ah * bl + al * bh, 0xffff), 16)) % M32
end
-- web rng (mulberry32)
function GX.Rng(seed)
	seed = seed % M32
	return function()
		seed = (seed + 0x6D2B79F5) % M32
		local t = imul(bit32.bxor(seed, bit32.rshift(seed, 15)), bit32.bor(1, seed))
		t = bit32.bxor((t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(61, t))) % M32, t)
		return bit32.bxor(t, bit32.rshift(t, 14)) / M32
	end
end
local sow, sowN = {}, 0
-- web stormsOfWeek / _stormsOfWeek (cached per week; returns the shared list, callers must not change it)
function GX.StormsOfWeek(w)
	local o = sow[w]
	if o then
		return o
	end
	local r = GX.Rng(w * 7919 + 13)
	o = {}
	local a = r() * 0.45
	local b = 0.5 + r() * 0.45 -- one in each half of the week
	for _, f in ipairs({ a, b }) do
		local start = w * GX.WEEK + f * GX.WEEK
		local dur = (4 + r() * 2) * 3600
		local lat, lon = -45 + r() * 100, -180 + r() * 360
		local hd, spd = r() * math.pi * 2, 12 + r() * 18 -- drift heading and km/h
		table.insert(o, { id = ("%d-%.3f"):format(w, f), start = start, ["end"] = start + dur, lat = lat, lon = lon, hd = hd, spd = spd, rad = 5 + r() * 4, spin = r() < 0.5 and 1 or -1 })
	end
	if sowN > 8 then
		sow, sowN = {}, 0
	end
	sow[w], sowN = o, sowN + 1
	return o
end
-- web activeStorms: storms of this and last week that are blowing at `now`
function GX.Storms(now)
	local w = math.floor(now / GX.WEEK)
	local out = {}
	for _, wk in ipairs({ w - 1, w }) do
		for _, x in ipairs(GX.StormsOfWeek(wk)) do
			if now >= x.start and now < x["end"] then
				table.insert(out, x)
			end
		end
	end
	return out
end
-- web stormCenter: {lon, lat} after drifting spd km/h along heading hd
function GX.StormCenter(x, now)
	local km = (now - x.start) / 3600 * x.spd
	local lat = x.lat + math.cos(x.hd) * km / 111
	local lon = x.lon + math.sin(x.hd) * km / (111 * math.max(0.2, math.cos(x.lat * math.pi / 180)))
	return ((lon + 540) % 360) - 180, math.max(-80, math.min(80, lat))
end
-- great-circle angle in degrees (replaces d3.geoDistance * 180 / PI)
function GX.GeoDeg(lon1, lat1, lon2, lat2)
	local r = math.pi / 180
	local p1, p2 = lat1 * r, lat2 * r
	local dp, dl = p2 - p1, (lon2 - lon1) * r
	local h = math.sin(dp / 2) ^ 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ^ 2
	return 2 * math.atan2(math.sqrt(h), math.sqrt(math.max(0, 1 - h))) / r
end
-- web stormAt: the storm over city c (a GameData city or {lon, lat}) at `now`, or nil
function GX.StormAt(c, now)
	if not (c and c.lon and c.lat) then
		return nil
	end
	for _, x in ipairs(GX.Storms(now)) do
		local lon, lat = GX.StormCenter(x, now)
		if GX.GeoDeg(lon, lat, c.lon, c.lat) < x.rad then
			return x
		end
	end
	return nil
end
-- web wxNews (3838, every 30 s): one log line per storm when it starts blowing, naming the biggest city within rad + 3 degrees.
-- s.wxs = {storm id = end time}: web keeps the seen ids per device (localStorage); Roblox per save, dropped once the storm is over.
function GX.WxNews(s, log, now)
	s.wxs = type(s.wxs) == "table" and s.wxs or {}
	for id, e in pairs(s.wxs) do
		if (tonumber(e) or 0) < now - 86400 then
			s.wxs[id] = nil
		end
	end
	for _, x in ipairs(GX.Storms(now)) do
		if not s.wxs[x.id] then
			s.wxs[x.id] = x["end"]
			local lon, lat = GX.StormCenter(x, now)
			local near
			for _, c in ipairs(Data.Cities) do
				if GX.GeoDeg(lon, lat, c.lon, c.lat) < x.rad + 3 and (not near or (c.size or 0) > (near.size or 0)) then
					near = c
				end
			end
			table.insert(log, ("Storm system forming%s · %dh"):format(near and (" near " .. near.name) or " over open ocean", math.floor((x["end"] - now) / 3600 + 0.5)))
		end
	end
end
-- web stormMult: a city under a storm earns x0.85
function GX.StormMult(ci, now)
	return GX.StormAt(Data.Cities[tonumber(ci) or 0], now or os.time()) and 0.85 or 1
end
-- web fmtDur (seconds in): "2h 05m" or "12 min"
function GX.FmtDur(sec)
	local m = math.max(0, math.floor(sec / 60 + 0.5))
	return m >= 60 and ("%dh %02dm"):format(m // 60, m % 60) or (m .. " min")
end
-- web Weather phone: the next storm to start after `now` (this week or next)
function GX.NextStorm(now)
	local w, up = math.floor(now / GX.WEEK), nil
	for _, wk in ipairs({ w, w + 1 }) do
		for _, x in ipairs(GX.StormsOfWeek(wk)) do
			if x.start > now and (not up or x.start < up.start) then
				up = x
			end
		end
	end
	return up
end
-- name of the city nearest a storm's centre (web Weather phone `near`)
function GX.StormNear(x, now)
	local lon, lat = GX.StormCenter(x, now)
	local best, bd = nil, math.huge
	for _, c in ipairs(Data.Cities) do
		local d = GX.GeoDeg(lon, lat, c.lon, c.lat)
		if d < bd then
			best, bd = c, d
		end
	end
	return best and best.name or "?"
end

-- Sports clubs ---------------------------------------------------------------
function GX.SpUpk(cl)
	local T = GX.SP.tiers[cl.t]
	return T and math.floor(T.u * (1 + 0.25 * cl.b) + 0.5) or 0
end
function GX.SpP(cl)
	return math.min(0.75, GX.SP.p0 + GX.SP.bStep * cl.b)
end
function GX.SpMult(s, ci)
	local cl = s.spt and s.spt.cl and s.spt.cl[tostring(ci)]
	return (cl and (cl.bu or 0) > (s.days or 0)) and 1 + (cl.bv or 0) or 1
end
function GX.SpLeft(s)
	return GX.SLEN - (math.max(0, (s.days or 1) - 1) % GX.SLEN)
end
function GX.SpSeason(s, log)
	local C = GX.SP
	for id, cl in pairs(s.spt.cl) do
		local c = Data.Cities[tonumber(id)]
		if c then
			local w, p = 0, GX.SpP(cl)
			for _ = 1, C.games do
				if math.random() < p then
					w += 1
				end
			end
			local pct, T = w / C.games, C.tiers[cl.t]
			local r = pct >= C.champ and 2 or pct >= C.play and 1 or 0
			cl.sn = (cl.sn or 0) + 1
			cl.bv = r == 2 and T.bo or r == 1 and T.bo / 2 or 0
			cl.bu = r > 0 and (s.days or 0) + GX.SLEN or 0
			cl.hist = cl.hist or {}
			table.insert(cl.hist, 1, { s = cl.sn, w = w, l = C.games - w, r = r })
			while #cl.hist > 8 do
				table.remove(cl.hist)
			end
			if r == 2 then
				s.spt.tr += 1
			end
			local wl = ("%d-%d"):format(w, C.games - w)
			table.insert(log, r == 2 and ("🏆 %s win the league in %s (%s)! Your businesses there earn +%d%% next season"):format(cl.n, c.name, wl, math.floor(T.bo * 100 + 0.5))
				or r == 1 and ("🏅 %s reach the playoffs (%s): +%d%% income in %s next season"):format(cl.n, wl, math.floor(T.bo * 50 + 0.5), c.name)
				or ("%s finish %s in %s: no playoffs this year"):format(cl.n, wl, c.name))
		end
	end
end

-- Lottery and scratch cards (income = estimated daily income, passed in) --------------------------
function GX.LtU(inc)
	local C = GX.LT
	return math.floor(math.clamp((inc or 0) * C.uInc, C.uMin, C.uMax) + 0.5)
end
function GX.ScrP(inc)
	return math.max(20, math.floor(GX.LtU(inc) / 10 + 0.5))
end
function GX.TkP(inc)
	return math.max(50, math.floor(GX.LtU(inc) / 5 + 0.5))
end
function GX.LtNext(s)
	local e, d = GX.LT.every, math.max(1, s.days or 1)
	return d % e ~= 0 and d + e - d % e or d + e
end
local function pick()
	local set, out = {}, {}
	while #out < GX.LT.pick do
		local n = math.random(1, GX.LT.nums)
		if not set[n] then
			set[n] = true
			table.insert(out, n)
		end
	end
	table.sort(out)
	return out
end
function GX.Scratch(s, free, inc)
	GX.S(s)
	local t, today = s.lto, math.floor(os.time() / 86400)
	if t.pd ~= today then
		t.pd, t.pn = today, 0
	end
	if free then
		if t.fd >= today then
			return false, "Free card already used today"
		end
	elseif t.pn >= GX.LT.paidMax then
		return false, ("Limit %d paid cards a day"):format(GX.LT.paidMax)
	end
	local p = GX.ScrP(inc)
	if not free then
		if s.cash < p then
			return false, "Need " .. money(p)
		end
		s.cash -= p
		t.pn += 1
		t.spent += p
	else
		t.fd = today
	end
	local r, win, sym = math.random(), 0, nil
	for _, e in ipairs(GX.LT.scr) do
		if r < e[1] then
			win, sym = e[2], e[3]
			break
		end
		r -= e[1]
	end
	local all = { "💎", "🍀", "⭐", "🍒", "🍋", "🔔" }
	local cells
	if sym then
		cells = { sym, sym, sym }
	else
		repeat
			cells = { all[math.random(#all)], all[math.random(#all)], all[math.random(#all)] }
		until not (cells[1] == cells[2] and cells[2] == cells[3])
	end
	local v = win * p
	if v > 0 then
		s.cash += v
		t.won += v
	end
	t.card = { s = cells, v = v, p = p, free = free and true or false }
	return true, (table.concat(cells, " ") .. (v > 0 and ("  You won %s!"):format(money(v)) or "  No win"))
end
function GX.BuyTk(s, n, inc)
	GX.S(s)
	local t, C, p = s.lto, GX.LT, GX.TkP(inc)
	n = math.max(0, math.min(n or 1, C.maxTk - #t.tk))
	if n == 0 then
		return false, ("Max %d tickets per draw"):format(C.maxTk)
	end
	if s.cash < p * n then
		return false, "Need " .. money(p * n)
	end
	for _ = 1, n do
		table.insert(t.tk, { n = pick(), p = p })
	end
	s.cash -= p * n
	t.spent += p * n
	return true, ("%d ticket%s bought for the draw on day %d"):format(n, n > 1 and "s" or "", GX.LtNext(s))
end
function GX.Draw(s, log)
	local t, C, nums = s.lto, GX.LT, pick()
	local won, best = 0, 0
	local inN = {}
	for _, x in ipairs(nums) do
		inN[x] = true
	end
	for _, k in ipairs(t.tk) do
		local m = 0
		for _, x in ipairs(k.n) do
			if inN[x] then
				m += 1
			end
		end
		best = math.max(best, m)
		won += math.floor(k.p * C.pay[m] + 0.5)
	end
	local n = #t.tk
	t.tk = {}
	if won > 0 then
		s.cash += won
		t.won += won
	end
	table.insert(t.hist, 1, { day = s.days or 0, nums = nums, n = n, won = won, best = best })
	while #t.hist > 6 do
		table.remove(t.hist)
	end
	local ns = table.concat(nums, "-")
	if n > 0 then
		table.insert(log, best == 3 and ("🎰 JACKPOT! Your ticket matched %s: you win %s"):format(ns, money(won)) or ("🎟 Lottery draw %s: %s"):format(ns, won > 0 and ("you win " .. money(won)) or "no win this week"))
	end
end

-- Daily hook, multipliers, upkeep, actions -----------------------------------
function GX.Day(s, log)
	GX.S(s)
	GX.DzDay(s, log)
	local i = GX.SsnIdx(nil)
	if s.ssnI ~= i then
		if s.ssnI ~= nil then
			local a, o = GX.SSN[i], GX.SSN[(i + 1) % 4 + 1]
			table.insert(log, ("%s %s begins in the north (%s in the south)"):format(a[3], a[2], string.lower(o[2])))
		end
		s.ssnI = i
	end
	local g = math.floor(math.max(0, (s.days or 1) - 1) / GX.SLEN)
	if s.spG ~= g then
		local was = s.spG
		s.spG = g
		if was ~= nil and next(s.spt.cl) then
			GX.SpSeason(s, log)
		end
	end
	if (s.days or 0) % GX.LT.every == 0 then
		GX.Draw(s, log)
	end
end
function GX.Mult(s, ci, key)
	local c = Data.Cities[ci]
	if not (s and c) then
		return 1
	end
	return GX.DzMult(s, ci) * (key and GX.SsnMult(c, key) or 1) * GX.SpMult(s, ci)
end
function GX.Upk(s)
	local u = 0
	for id, on in pairs((s.dsx or {}).ins or {}) do
		if on then
			u += GX.Prem(s, tonumber(id))
		end
	end
	for _, cl in pairs((s.spt or {}).cl or {}) do
		u += GX.SpUpk(cl)
	end
	return u
end
-- Rough daily income from shops (web uses totals().inc) for lottery prices.
function GX.Inc(s)
	local Retail = require(Shared:WaitForChild("Retail"))
	local v = 0
	for _, x in ipairs(s.shops or {}) do
		v += math.max(0, Retail.Profit(x, s, 1))
	end
	return v
end
function GX.Act(s, a, x, y, inc)
	GX.S(s)
	inc = inc or GX.Inc(s)
	if a == "ins" then
		local ci, c = tonumber(x), Data.Cities[tonumber(x) or 0]
		if not c then
			return false, "No city"
		end
		local id = tostring(ci)
		if s.dsx.ins[id] then
			s.dsx.ins[id] = nil
			return true, "Insurance cancelled in " .. c.name
		end
		s.dsx.ins[id] = true
		return true, ("%s insured for %s/day"):format(c.name, money(GX.Prem(s, ci)))
	elseif a == "ltfree" then
		return GX.Scratch(s, true, inc)
	elseif a == "ltscr" then
		return GX.Scratch(s, false, inc)
	elseif a == "ltbuy" then
		return GX.BuyTk(s, tonumber(x) or 1, inc)
	elseif a == "spbuy" then
		local ci, ti = tonumber(x), tonumber(y)
		local c, T = Data.Cities[ci or 0], GX.SP.tiers[ti or 0]
		if not (c and T) then
			return false, "Pick a city"
		end
		if not owns(s, ci) then
			return false, "You need a business in " .. c.name
		end
		if s.spt.cl[tostring(ci)] then
			return false, "You already own a club there"
		end
		if s.cash < T.c then
			return false, "Need " .. money(T.c)
		end
		s.cash -= T.c
		local h = 0
		for i = 1, #c.name do
			h = (h * 31 + string.byte(c.name, i)) % 2147483647
		end
		local nm = c.name .. " " .. GX.SPNM[(h + ti - 1) % #GX.SPNM + 1]
		s.spt.cl[tostring(ci)] = { t = ti, b = 0, n = nm, paid = T.c, sn = 0, bv = 0, bu = 0, hist = {} }
		return true, ("You own the %s! Their season ends in %d days"):format(nm, GX.SpLeft(s))
	elseif a == "spbud" then
		local cl = s.spt.cl[tostring(x)]
		if not cl or cl.b >= GX.SP.maxB then
			return false, "Budget is maxed"
		end
		local p = math.floor(GX.SP.tiers[cl.t].c * 0.2 * (cl.b + 1) + 0.5)
		if s.cash < p then
			return false, "Need " .. money(p)
		end
		s.cash -= p
		cl.paid += p
		cl.b += 1
		return true, ("Budget raised: win chance %d%%"):format(math.floor(GX.SpP(cl) * 100 + 0.5))
	elseif a == "spsell" then
		local cl = s.spt.cl[tostring(x)]
		if not cl then
			return false, "No club"
		end
		local v = math.floor(cl.paid * GX.SP.sell + 0.5)
		s.cash += v
		s.spt.cl[tostring(x)] = nil
		return true, ("%s sold for %s"):format(cl.n, money(v))
	end
	return false, "Unknown action"
end
return GX

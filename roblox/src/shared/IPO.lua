-- Going public (web IPOC, ipoRoad, ipoList, ipoAcc, ipoDay, ipoBuyback, ipoSO, ipoDelist) and the board of directors
-- (web BDQ, BDPOL, BDTG, bdDay, bdVote). Solo listing: AI investors hold the float (web "Solo listing").
-- s.ipo = {st = none|road|live, tk, N, fl, t0, pub, E, E72, bk, sent, sentAt, at, ipx, sg, sq, raised, fees, paid, skips, sk,
--          rep = {t, E}, hist, bb0, bbq, soAt, ban, nws, last}; s.ipoE = {h = hourly income, t}; s.brd = {n, at, miss, lid, pol, tg, pend, log}
-- Other players trading the shares (web Phase 2/3: ipo listing docs, ipoTrade, ipoDiv, ipoSync): Shared/IPOTrade.lua. Once a listing is
-- online (o.key set) buybacks, secondary offerings and delisting go through IPOTrade (the server routes them), o.dps accumulates the
-- dividend per public share (web ipoAcc) and the listing's sentiment replaces the local drift (web ipoDay skips it when o.pubd).
-- Not ported: sector mix (mx = 1), market mood.
local I = { KEY = "ipo", APP = { "ipo", "Go Public", "16a34a", "🔔" } }
local DAY = 3600
local Bank -- Shared/Bank, loaded by the phone screen only (so the rules load in the luau CLI tests)
I.C = { nw = 10e6, inc = 25e3, cities = 5, fee = 1e6, uw = 0.04, fmin = 0.1, fmax = 0.49, cap = 0.5, ban = 168 * DAY, road = DAY, bb = 0.05, bbp = 1.05, so = 0.1, soGap = 168 * DAY, spr = 0.015 }
I.BDQ, I.BDWAIT = 30 * DAY, 3 * DAY
I.POL = {
	low = { 0.5, "Low payout", "50% of the normal dividend: more cash for growth, shareholders grumble", -0.03 },
	normal = { 1, "Normal payout", "the standard public share of every hour of profit", 0 },
	high = { 1.5, "High payout", "150% of the normal dividend: shareholders cheer, less cash for you", 0.03 },
}
I.TG = { inc = { "Profit growth", "grow 24 h average profit by 10%" }, nw = { "Net worth", "grow net worth by 15%" }, city = { "Expansion", "run businesses in one more city" } }
local cl = math.clamp

function I.S(s)
	local o = s.ipo
	if type(o) ~= "table" or (o.st ~= "road" and o.st ~= "live") then
		o = type(o) == "table" and o or {}
		o.st = "none"
		s.ipo = o
	end
	o.nws = o.nws or {}
	o.hist = o.hist or {}
	o.ban = o.ban or 0
	return o
end
local function ES(s)
	local e = s.ipoE
	if type(e) ~= "table" or type(e.h) ~= "table" then
		e = { h = {} }
		s.ipoE = e
	end
	return e
end
local function avg(h, a, b)
	local t, n = 0, 0
	for i = math.max(1, a), math.min(#h, b) do
		t += h[i]
		n += 1
	end
	return n > 0 and t / n or 0, n
end
function I.Earn(s)
	local h = (s.ipoE and s.ipoE.h) or {}
	local E, n = avg(h, #h - 23, #h)
	local E72 = #h >= 96 and math.max(0, (avg(h, 1, 24))) or 0
	return math.max(0, E), E72, n
end
function I.Cities(s)
	local seen, n = {}, 0
	for _, list in ipairs({ s.shops or {}, s.biz or {} }) do
		for _, x in ipairs(list) do
			local c = tostring(x.city)
			if not seen[c] then
				seen[c] = true
				n += 1
			end
		end
	end
	return n
end
function I.M(o)
	local g = (o.E72 or 0) > 0 and cl(o.E / o.E72 - 1, -0.5, 1) or 0
	return cl(250 * (1 + 0.6 * g) * (tonumber(o.mx) or 1), 120, 400) -- web ipoM: x the sector mix
end
-- web ipoMx: profit-weighted sector mix of your businesses (retail 0.85, airline / airport 1.25, transport 1.1, else 1), 0.8..1.3
I.RETAIL = { cart = true, coffeecart = true, icecream = true, taco = true, pretzel = true, noodle = true, smoothie = true, kiosk = true, shop = true, gasstation = true, rest = true }
I.TRN = { taxico = true, busline = true, trucking = true, rail = true, port = true }
function I.MxOf(list) -- list of { k = business key, p = profit }
	local w, t = 0, 0
	for _, x in ipairs(list) do
		local p = math.max(0, tonumber(x.p) or 0)
		if p > 0 then
			t += p
			w += p * (I.RETAIL[x.k] and 0.85 or (x.k == "airline" or x.k == "airport") and 1.25 or I.TRN[x.k] and 1.1 or 1)
		end
	end
	return t > 0 and cl(w / t, 0.8, 1.3) or 1
end
function I.Mx(s)
	if not script then
		return 1
	end
	local ok, v = pcall(function()
		local R = require(script.Parent:WaitForChild("Retail"))
		local list = {}
		for _, x in ipairs(type(s.shops) == "table" and s.shops or {}) do
			table.insert(list, { k = x.k, p = R.Profit(x, s, 1) })
		end
		return I.MxOf(list)
	end)
	return ok and v or 1
end
function I.Fair(o)
	return (o.N or 0) > 0 and math.max((o.E or 0) * I.M(o), 0.5 * (o.bk or 0)) / o.N or 0
end
function I.Sent(o, now)
	return 1 + ((o.sent or 1) - 1) * 0.95 ^ (math.max(0, now - (o.sentAt or now)) / DAY)
end
local function hash(str)
	local h = 7
	for i = 1, #str do
		h = (h * 31 + string.byte(str, i)) % 2147483647
	end
	return (h % 100000) / 100000
end
local function noise(tk, now)
	local x = now / DAY
	local h = math.floor(x)
	local f = x - h
	local u = f * f * (3 - 2 * f)
	local a, b = hash(tk .. ":" .. h), hash(tk .. ":" .. (h + 1))
	return 1 + 0.06 * (a + (b - a) * u - 0.5)
end
I.Noise = noise
function I.Px(o, now)
	return I.Fair(o) * noise(o.tk or "", now) * I.Sent(o, now)
end
function I.Owed(s)
	local o = s.ipo
	if type(o) ~= "table" or o.st ~= "live" or not ((o.pub or 0) > 0) then
		return 0
	end
	return o.pub * I.Fair(o)
end
function I.Worth(s)
	return -I.Owed(s)
end
local function news(s, o, m, log)
	table.insert(o.nws, 1, { t = os.time(), m = m })
	while #o.nws > 6 do
		table.remove(o.nws)
	end
	if log then
		table.insert(log, "Markets: " .. m)
	end
end
local function fp(v)
	return v >= 100 and ("$%d"):format(math.floor(v + 0.5)) or ("$%.2f"):format(v)
end
local function big(v)
	local a = math.abs(v)
	local sgn = v < 0 and "-" or ""
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(sgn, a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(sgn, math.floor(a + 0.5))
end
local function pct(v)
	return ("%.1f%%"):format(v * 100)
end
function I.News(o, m, log)
	o.nws = o.nws or {}
	news(nil, o, m, log)
end
-- {label, ok, value}
function I.Req(s, ctx)
	local o = I.S(s)
	local bk = (ctx.nw or 0) + I.Owed(s)
	local E, _, n = I.Earn(s)
	local hq = 0
	for _ in pairs(s.hq or {}) do
		hq += 1
	end
	local cs = I.Cities(s)
	local jailed = s.jail ~= nil and (s.jail["until"] or 0) > ctx.now
	local ban = o.ban + I.C.ban - ctx.now
	if o.ban == 0 then
		ban = 0
	end
	return {
		{ "Net worth " .. big(I.C.nw) .. "+", bk >= I.C.nw, big(bk) },
		{ "24 h average income " .. big(I.C.inc) .. "/hr+", n >= 24 and E >= I.C.inc, n < 24 and (n .. "/24 h tracked") or big(E) .. "/hr" },
		{ "At least 1 HQ", hq >= 1, hq .. " HQ" },
		{ "Businesses in " .. I.C.cities .. "+ cities", cs >= I.C.cities, cs .. " cities" },
		{ "Not in prison", not jailed, jailed and "in prison" or "ok" },
		{ "No delisting in the last 7 days", ban <= 0, ban > 0 and ("%.1f d left"):format(ban / DAY / 24) or "ok" },
		{ "$1M listing fee in cash", s.cash >= I.C.fee, big(s.cash) },
	}
end
function I.Plan(s, ctx, N, fl)
	local bk = math.max(0, (ctx.nw or 0) + I.Owed(s))
	local E, E72 = I.Earn(s)
	local o = { tk = "X", N = N, E = E, E72 = E72, bk = bk, mx = I.Mx(s) }
	local fair = I.Fair(o)
	local want = math.floor(N * fl / 100)
	local cap = fair > 0 and math.floor(I.C.cap * bk / fair) or 0
	local pub = math.min(want, cap)
	return { o = o, fair = fair, want = want, pub = pub, ok = fair > 0 and pub >= math.ceil(N * I.C.fmin), gross = pub * fair, net = pub * fair * (1 - I.C.uw), div = math.max(0, ctx.inc or 0) * pub / N, M = I.M(o), capped = pub < want }
end
function I.BBLeft(o, now)
	local cap = math.floor(o.N * I.C.bb)
	return now - (o.bb0 or 0) >= 24 * DAY and cap or math.max(0, cap - (o.bbq or 0))
end
local function floorPx(o)
	return ((o.sq or 0) > 0 and (o.sg or 0) > 0) and o.sg / o.sq or (o.ipx or 0)
end
function I.BBPx(o, now)
	return math.max(I.Px(o, now), I.Fair(o), floorPx(o)) * (1 + I.C.spr) * I.C.bbp
end
function I.SOPx(o)
	return I.Fair(o) * 0.95
end
function I.SOMax(o, now)
	if now - (o.soAt or 0) < I.C.soGap then
		return 0
	end
	return math.max(0, math.min(math.floor(o.N * I.C.so), math.floor(o.N * I.C.fmax) - o.pub))
end
function I.DelPx(o, now)
	return math.max(I.Px(o, now), I.Fair(o), floorPx(o)) * 1.1
end
-- board
local function BS(s)
	local b = s.brd
	if type(b) ~= "table" then
		b = {}
		s.brd = b
	end
	b.n, b.at, b.miss, b.lid = b.n or 0, b.at or 0, b.miss or 0, b.lid or 0
	if not I.POL[b.pol] then
		b.pol = "normal"
	end
	b.tg = b.tg or {}
	b.log = b.log or {}
	return b
end
function I.Pay(s)
	local b = s.brd
	return (type(b) == "table" and I.POL[b.pol]) and I.POL[b.pol][1] or 1
end
local function bdNow(s, ctx, k)
	if k == "inc" then
		return math.floor((I.Earn(s)) + 0.5)
	elseif k == "nw" then
		return math.floor((ctx.nw or 0) + I.Owed(s) + 0.5)
	end
	return I.Cities(s)
end
local function newTg(s, ctx)
	local ks = { "inc", "nw", "city" }
	table.remove(ks, math.random(1, 3))
	local out = {}
	for _, k in ipairs(ks) do
		local v = bdNow(s, ctx, k)
		local g = k == "inc" and math.max(1000, math.floor(v * 1.1 + 0.5)) or k == "nw" and math.max(1e6, math.floor(v * 1.15 + 0.5)) or v + 1
		table.insert(out, { k = k, b = v, g = g })
	end
	return out
end
local function bdSent(o, d, now)
	if d ~= 0 then
		o.sent = cl(I.Sent(o, now) + d, 0.8, 1.25)
		o.sentAt = now
	end
end
function I.Odds(s, p, now)
	local o, b = s.ipo, BS(s)
	if not b.pend then
		return 0
	end
	if p == b.pend.p then
		return 1
	end
	local last = b.log[1]
	local hr = 0.5
	if last and #last.res > 0 then
		local k = 0
		for _, r in ipairs(last.res) do
			k += r.ok and 1 or 0
		end
		hr = k / #last.res
	end
	return cl(0.3 + 0.4 * hr + 2 * (I.Sent(o, now) - 1) + (p == "high" and 0.15 or p == "low" and -0.1 or 0), 0.05, 0.95)
end
local function vote(s, ctx, p, auto, log)
	local o, b = s.ipo, BS(s)
	if o.st ~= "live" or not b.pend then
		return false, "No meeting in session."
	end
	local now, pr, won = ctx.now, b.pend.p, true
	if p and I.POL[p] and p ~= pr then
		won = ctx.dev or math.random() < I.Odds(s, p, now)
		if not won then
			bdSent(o, -0.02, now)
		end
	else
		p = pr
	end
	local fin = won and p or pr
	b.pol = fin
	b.tg = b.pend.tg
	b.pend = nil
	bdSent(o, I.POL[fin][4], now)
	local nm = I.POL[fin][2]:lower()
	local m = auto and ("%s: no reply from the CEO, the board's %s passes"):format(o.tk, nm) or p == pr and ("%s: shareholders approve the %s"):format(o.tk, nm) or won and ("%s: shareholders back your %s"):format(o.tk, nm) or ("%s: shareholders reject your counter, the board's %s stands"):format(o.tk, nm)
	news(s, o, m, log)
	return true, m
end
local function bdDay(s, ctx, log)
	local o, b, now = s.ipo, BS(s), ctx.now
	if o.st ~= "live" then
		b.pend = nil
		b.pol = "normal"
		return
	end
	if b.lid ~= o.at then
		b.lid, b.at, b.n, b.miss, b.pol, b.pend, b.tg, b.log = o.at, now, 0, 0, "normal", nil, newTg(s, ctx), {}
		return
	end
	if b.pend and now - b.pend.at >= I.BDWAIT then
		vote(s, ctx, nil, true, log)
		return
	end
	if b.pend or now - b.at < I.BDQ then
		return
	end
	local res, hit = {}, 0
	for _, t in ipairs(b.tg) do
		local v = bdNow(s, ctx, t.k)
		table.insert(res, { k = t.k, g = t.g, v = v, ok = v >= t.g })
		hit += v >= t.g and 1 or 0
	end
	local all = #res > 0 and hit == #res
	local m = ("%s Q%d shareholder meeting: %d of %d targets hit"):format(o.tk, b.n + 1, hit, #res)
	local bon = 0
	if all then
		bon = math.max(1e5, math.floor(math.max(0, o.E) * 12 + 0.5))
		s.cash += bon
		b.miss = 0
		bdSent(o, 0.05, now)
		m ..= (". Shares jump and the board pays you a %s bonus"):format(big(bon))
	else
		if not ctx.dev then
			bdSent(o, -0.04 * (#res - hit), now)
			m ..= ". Shares slip"
		end
		b.miss += 1
		if b.miss >= 2 and not ctx.dev then
			local c = math.max(1e6, math.floor(math.max(0, ctx.nw or 0) * 0.02 + 0.5))
			s.cash -= c
			bdSent(o, -0.05, now)
			b.miss = 0
			m ..= (". Two missed quarters: no-confidence vote! You keep your seat but pay %s in concessions"):format(big(c))
		end
	end
	b.n += 1
	b.at = now
	table.insert(b.log, 1, { t = now, n = b.n, res = res, bon = bon })
	while #b.log > 4 do
		table.remove(b.log)
	end
	local sn = I.Sent(o, now)
	local p = (all and sn >= 1.05) and "high" or (s.cash < math.max(0, o.E) * 24 or sn < 0.95) and "low" or "normal"
	b.pend = { p = p, at = now, tg = newTg(s, ctx) }
	news(s, o, m, log)
end
local function list(s, ctx, log)
	local o = I.S(s)
	local pl = I.Plan(s, ctx, o.N, o.fl)
	local m = pl.o
	if not pl.ok then
		o.st = "none"
		news(s, o, ("%s IPO pulled: under the 50%% net worth cap the float would be under 10%% (the $1M fee is spent)"):format(o.tk), log)
		return
	end
	local g = m.E72 > 0 and cl(m.E / m.E72 - 1, -0.5, 1) or 0
	local dem = cl(1 + 0.05 * g + (math.random() - 0.5) * 0.1, 0.9, 1.1)
	local px = pl.fair * dem
	local pub = math.max(math.ceil(o.N * I.C.fmin), math.min(pl.pub, math.floor(I.C.cap * m.bk / px)))
	local gross = math.min(pub * px, I.C.cap * m.bk)
	local uw = gross * I.C.uw
	local net = gross - uw
	local now = ctx.now
	s.cash += net
	o.st, o.E, o.E72, o.bk, o.pub, o.mx = "live", m.E, m.E72, m.bk, pub, m.mx
	o.sent, o.sentAt, o.at, o.ipx, o.sg, o.sq, o.raised = 1 + math.random() * 0.15, now, now, px, gross, pub, net
	o.fees = (o.fees or 0) + uw
	-- web exListFee: 1% of the money raised goes to the stock exchange owner, out of the underwriting fee (paid by ExStock.ListFee)
	s.exlf = type(s.exlf) == "table" and s.exlf or {}
	if #s.exlf < 8 then
		table.insert(s.exlf, { tk = o.tk, g = gross, t = now })
	end
	o.paid, o.skips, o.sk, o.rep, o.hist, o.bb0, o.bbq, o.soAt = 0, 0, false, { t = now, E = m.E }, { px }, 0, 0, 0
	o.pool, o.dps, o.key, o.pubd, o.perr, o.halt, o.held = pub, 0, nil, nil, nil, nil, nil
	news(s, o, ("%s lists at %s: you raised %s for %s of your company"):format(o.tk, fp(px), big(net), pct(pub / o.N)), log)
end
local function day(s, ctx, log)
	local e = ES(s)
	table.insert(e.h, math.floor((ctx.inc or 0) + 0.5))
	while #e.h > 96 do
		table.remove(e.h, 1)
	end
	local o = I.S(s)
	if o.st ~= "live" then
		return
	end
	local now = ctx.now
	local E, E72 = I.Earn(s)
	o.E = math.min(E, o.E * 1.1 + 1000)
	o.E72 = E72
	o.mx = I.Mx(s)
	o.bk = math.max(0, (ctx.nw or 0) + I.Owed(s))
	if not o.pubd then -- web ipoDay: online, sentiment lives on the listing (moved by trades)
		local sn = I.Sent(o, now)
		local g = o.E72 > 0 and o.E / o.E72 - 1 or 0
		sn += (math.random() - 0.5) * 0.03 + (g > 0.02 and 0.004 or g < -0.02 and -0.004 or 0)
		if o.sk then
			sn *= 0.9
		end
		o.sent, o.sentAt = cl(sn, 0.8, 1.25), now
	end
	if o.sk then
		o.sk = false
		o.skips = (o.skips or 0) + 1
		news(s, o, ("%s skips its dividend (not enough cash): shares fall"):format(o.tk), log)
	end
	if now - ((o.rep and o.rep.t) or 0) >= 24 * DAY then
		local r = (o.rep and o.rep.E > 0) and o.E / o.rep.E - 1 or 0
		if math.abs(r) > 0.1 then
			if not o.pubd then
				o.sent = cl(I.Sent(o, now) + (r > 0 and 0.05 or -0.05), 0.8, 1.25)
			end
			news(s, o, ("%s %s: earnings %s %d%% on the day"):format(o.tk, r > 0 and "beats" or "misses", r > 0 and "up" or "down", math.floor(math.abs(r * 100) + 0.5)), nil)
		end
		o.rep = { t = now, E = o.E }
	end
	table.insert(o.hist, I.Px(o, now))
	while #o.hist > 48 do
		table.remove(o.hist, 1)
	end
	bdDay(s, ctx, log)
end
function I.Tick(s, log, ctx)
	local o, e = I.S(s), ES(s)
	local now = ctx.now
	if o.st == "road" and now - (o.t0 or 0) >= I.C.road then
		list(s, ctx, log)
	end
	-- the mandatory dividend: the public share of every positive hour of profit
	if o.st == "live" and (o.pub or 0) > 0 and (ctx.hours or 0) > 0 and (ctx.inc or 0) > 0 then
		local due = ctx.inc * o.pub / o.N * I.Pay(s) * ctx.hours
		local pay = math.min(due, math.max(0, s.cash))
		s.cash -= pay
		o.paid = (o.paid or 0) + pay
		o.dps = (o.dps or 0) + pay / o.pub -- web ipoAcc: cumulative dividend per public share (published for player holders)
		if pay < due - 0.005 then
			o.sk = true
		end
	end
	e.t = e.t or now
	local n = 0
	while now - e.t >= DAY and n < 48 do
		e.t += DAY
		n += 1
		day(s, ctx, log)
	end
	if now - e.t >= DAY then
		e.t = now
	end
end
function I.Act(s, ctx, a, x, y, z)
	local o, now = I.S(s), ctx.now
	if a == "road" then
		if o.st ~= "none" then
			return false, "Already listed"
		end
		if ctx.dev then
			local e = ES(s)
			while #e.h < 24 do
				table.insert(e.h, math.floor((ctx.inc or 0) + 0.5))
			end
		end
		for _, r in ipairs(I.Req(s, ctx)) do
			if not r[2] and not ctx.dev then
				return false, "Not yet: " .. r[1]
			end
		end
		local tk = tostring(x or ""):upper()
		if not tk:match("^[A-Z][A-Z][A-Z][A-Z]?[A-Z]?$") then
			return false, "Ticker: 3 to 5 capital letters"
		end
		local N, fl = tonumber(y), math.floor(tonumber(z) or 0)
		if not (N == 1e6 or N == 1e7 or N == 1e8) or fl < 10 or fl > 49 then
			return false, "Pick shares and a float of 10 to 49%"
		end
		if s.cash < I.C.fee then
			return false, "Need the $1M listing fee"
		end
		local pl = I.Plan(s, ctx, N, fl)
		if not pl.ok then
			return false, "Under the 50% net worth cap you could float less than 10%. Grow your net worth first."
		end
		s.cash -= I.C.fee
		o.st, o.tk, o.N, o.fl, o.t0, o.fees = "road", tk, N, fl, now, I.C.fee
		news(s, o, ("%s roadshow opens: price range %s to %s a share"):format(tk, fp(pl.fair * 0.9), fp(pl.fair * 1.1)))
		return true, tk .. " roadshow started: lists in 1 hour"
	elseif a == "cancel" then
		if o.st ~= "road" then
			return false, "No roadshow"
		end
		o.st = "none"
		return true, "Roadshow cancelled (fee not refunded)"
	end
	if o.st ~= "live" then
		return false, "Your company is not listed"
	end
	if o.key and (a == "bb" or a == "so" or a == "delist") then
		return false, "Your shares trade online: the player stock market is unavailable here"
	end
	if a == "bb" then
		local f = tonumber(x) or 0
		if not (f > 0 and f <= I.C.bb) then
			return false, "Bad amount"
		end
		local px = I.BBPx(o, now)
		local q = math.min(math.floor(o.N * f), o.pub, I.BBLeft(o, now), math.floor(math.max(0, s.cash) / px))
		if q <= 0 then
			return false, o.pub <= 0 and "No public shares left" or I.BBLeft(o, now) <= 0 and "Buyback limit: 5% of shares per 24 h" or ("Need %s"):format(big(px * math.floor(o.N * f)))
		end
		s.cash -= q * px
		o.pub -= q
		if now - (o.bb0 or 0) >= 24 * DAY then
			o.bb0, o.bbq = now, 0
		end
		o.bbq += q
		news(s, o, ("%s buys back %s of its shares for %s"):format(o.tk, pct(q / o.N), big(q * px)))
		return true, ("Bought back %d shares for %s"):format(q, big(q * px))
	elseif a == "so" then
		local f = tonumber(x) or 0
		if not (f > 0 and f <= I.C.so) then
			return false, "Bad amount"
		end
		local px = I.SOPx(o)
		local q = math.min(math.floor(o.N * f), I.SOMax(o, now), math.floor(I.C.cap * math.max(0, o.bk) / math.max(px, 1e-9)))
		if q <= 0 then
			return false, now - (o.soAt or 0) < I.C.soGap and "One secondary offering per 7 days" or "You must keep 51% of your company"
		end
		local gross = q * px
		local net = gross * (1 - I.C.uw)
		s.cash += net
		o.pub += q
		o.soAt = now
		o.sg, o.sq, o.raised, o.fees = (o.sg or 0) + gross, (o.sq or 0) + q, o.raised + net, (o.fees or 0) + gross - net
		news(s, o, ("%s sells %s more of the company at %s: raised %s"):format(o.tk, pct(q / o.N), fp(px), big(net)))
		return true, "Offering done: +" .. big(net)
	elseif a == "delist" then
		local px = I.DelPx(o, now)
		local cost = o.pub * px
		if s.cash < cost then
			return false, "Delisting costs " .. big(cost)
		end
		s.cash -= cost
		local tk = o.tk
		s.ipo = { st = "none", ban = now, nws = o.nws, hist = {}, last = { tk = tk, outPx = px, at = now } }
		news(s, s.ipo, ("%s delists: every public share bought back at %s (%s)"):format(tk, fp(px), big(cost)))
		return true, tk .. " is private again"
	elseif a == "vote" then
		return vote(s, ctx, x, false, nil)
	end
	return false, "Unknown action"
end
local w = { tk = "", N = 1e7, fl = 30 }
function I.UI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local o = type(s.ipo) == "table" and s.ipo or { st = "none" }
	Bank = Bank or require(script.Parent:WaitForChild("Bank"))
	local ctx = { now = now, nw = kit.nw and kit.nw() or s.cash, inc = Bank.IncomeHr(s), dev = kit.dev }
	local n = 0
	local function line(a, b, col)
		n += 1
		local r = kit.row(body, n)
		kit.text(r, a, 12, T.muted, kit.SANS, 1)
		kit.text(r, b, 13, col or T.ink, kit.MONO, 2)
	end
	local function note(t, col)
		n += 1
		kit.text(body, t, 12, col or T.muted, kit.SANS, n)
	end
	if o.st ~= "live" and o.st ~= "road" then
		note("Take your company public: sell 10 to 49% to investors for cash now. In return shareholders get that share of your profit every hour, for good. You always keep 51%.")
		for _, r in ipairs(I.Req(s, ctx)) do
			line((r[2] and "✓ " or "✗ ") .. r[1], r[3], r[2] and T.good or T.bad)
		end
		if w.tk == "" then
			local nm = (game:GetService("Players").LocalPlayer.Name:upper():gsub("[^A-Z]", "") .. "MRDN"):sub(1, 4)
			w.tk = nm
		end
		n += 1
		kit.section(body, "Ticker: " .. w.tk .. " · shares", n)
		n += 1
		local br = kit.buttons(body, n)
		for _, v in ipairs({ { 1e6, "1M" }, { 1e7, "10M" }, { 1e8, "100M" } }) do
			kit.pill(br, v[2], w.N == v[1] and "solid" or "ghost", function()
				w.N = v[1]
				kit.repaint()
			end)
		end
		n += 1
		kit.section(body, ("Float (sold to investors): %d%%"):format(w.fl), n)
		n += 1
		local fr = kit.buttons(body, n)
		for _, v in ipairs({ 10, 20, 30, 40, 49 }) do
			kit.pill(fr, v .. "%", w.fl == v and "solid" or "ghost", function()
				w.fl = v
				kit.repaint()
			end)
		end
		local pl = I.Plan(s, ctx, w.N, w.fl)
		if pl.fair > 0 then
			line("Company value", kit.money(pl.fair * w.N))
			line("Price range", fp(pl.fair * 0.9) .. " – " .. fp(pl.fair * 1.1))
			line("Selling", pct(pl.pub / w.N) .. (pl.capped and " (50% net worth cap)" or ""), pl.capped and T.accent or nil)
			line("Cash raised (after 4%)", "≈ " .. kit.money(pl.net))
			line("Dividend you pay", "≈ " .. kit.money(pl.div) .. "/hr")
		else
			note("No earnings yet to value. Income is tracked once an hour.")
		end
		n += 1
		kit.pill(kit.buttons(body, n), "Start roadshow · $1M fee", "solid", function()
			kit.act("more", "ipo", "road", w.tk, w.N, w.fl)
		end)
		note("The roadshow takes 1 hour (one game day); then your shares are priced at fair value ×0.9–1.1.")
		if o.last then
			note(("Last listing: %s, delisted at %s."):format(o.last.tk, fp(o.last.outPx)))
		end
	elseif o.st == "road" then
		local pl = I.Plan(s, ctx, o.N, o.fl)
		n += 1
		kit.section(body, o.tk .. " roadshow", n)
		note(("Lists in %d min. Investors are pricing %d%% of your company."):format(math.max(0, math.ceil((o.t0 + I.C.road - now) / 60)), o.fl))
		line("Price range", fp(pl.fair * 0.9) .. " – " .. fp(pl.fair * 1.1))
		line("Expected raise", "≈ " .. kit.money(pl.net))
		n += 1
		kit.pill(kit.buttons(body, n), "Cancel roadshow (fee not refunded)", "ghost", function()
			kit.act("more", "ipo", "cancel")
		end)
	else
		local p = I.Px(o, now)
		local ch = (o.ipx or 0) > 0 and p / o.ipx - 1 or 0
		n += 1
		kit.text(body, fp(p), 26, T.ink, kit.BOLD, n)
		note(("%s · %s%.1f%% since IPO"):format(o.tk, ch >= 0 and "+" or "", ch * 100), ch >= 0 and T.good or T.bad)
		line("Market cap", kit.money(p * o.N))
		line("Your stake", pct(1 - o.pub / o.N) .. " · " .. kit.money(p * (o.N - o.pub)))
		line("Public float", pct(o.pub / o.N))
		if o.pubd and (o.held or 0) > 0 then
			line("Held by players", ("%d sh"):format(o.held))
		end
		line("Owed to shareholders", kit.money(I.Owed(s)), T.accent)
		line("Dividend you pay", kit.money(math.max(0, ctx.inc) * o.pub / o.N * I.Pay(s)) .. "/hr")
		line("Dividends paid", kit.money(o.paid or 0))
		if (o.skips or 0) > 0 then
			line("Skipped dividends", tostring(o.skips), T.bad)
		end
		line("Earnings (24 h avg)", kit.money(o.E or 0) .. "/hr")
		line("Fair price", fp(I.Fair(o)))
		line("Investor mood", ("%+.1f%%"):format(I.Sent(o, now) * 100 - 100))
		line("Raised in total", kit.money(o.raised or 0))
		note(o.pubd and (o.halt and "Trading is halted by the developer." or "Trading online: other players can buy your shares from the public pool (Player Stocks app).") or o.perr and ("⚠ " .. o.perr .. " (rename in the Player Stocks app)") or "Solo listing: AI investors hold the float. It goes online for other players once the player stock market is reachable.", o.perr and not o.pubd and T.accent or nil)
		local bbl, bbp = I.BBLeft(o, now), I.BBPx(o, now)
		n += 1
		kit.section(body, ("Buy back shares at %s · %s left today"):format(fp(bbp), pct(bbl / o.N)), n)
		n += 1
		local br = kit.buttons(body, n)
		for _, f in ipairs({ 0.01, 0.025, 0.05 }) do
			kit.pill(br, ("%s · %s"):format(pct(f), kit.money(math.floor(o.N * f) * bbp)), "chip", function()
				kit.act("more", "ipo", "bb", f)
			end)
		end
		local som = I.SOMax(o, now)
		n += 1
		kit.section(body, ("Secondary offering at %s (fair −5%%)%s"):format(fp(I.SOPx(o)), som > 0 and "" or (now - (o.soAt or 0) < I.C.soGap and " · one per 7 days" or " · 51% reached")), n)
		n += 1
		local sr = kit.buttons(body, n)
		for _, f in ipairs({ 0.05, 0.1 }) do
			kit.pill(sr, "Sell " .. pct(f), "chip", function()
				kit.act("more", "ipo", "so", f)
			end)
		end
		n += 1
		kit.section(body, "Delist: buy every public share at " .. fp(I.DelPx(o, now)), n)
		n += 1
		kit.pill(kit.buttons(body, n), "Delist for " .. kit.money(o.pub * I.DelPx(o, now)), "ghost", function()
			kit.act("more", "ipo", "delist")
		end)
		-- board of directors
		local b = type(s.brd) == "table" and s.brd or {}
		local pol = I.POL[b.pol or "normal"] or I.POL.normal
		n += 1
		kit.section(body, ("Board of directors · Q%d"):format((b.n or 0) + 1), n)
		local function tgTxt(t)
			return t.k == "city" and (t.g .. " cities") or kit.money(t.g) .. (t.k == "inc" and "/hr" or "")
		end
		if b.pend and I.POL[b.pend.p] then
			local pp = b.pend.p
			note(("Shareholder meeting in session. The board proposes a %s (%s). Counter-proposals go to a shareholder vote. Auto-accepted in %.1f h."):format(I.POL[pp][2]:lower(), I.POL[pp][3], math.max(0, (I.BDWAIT - (now - b.pend.at)) / DAY)), T.accent)
			n += 1
			local vr = kit.buttons(body, n)
			kit.pill(vr, "Accept " .. I.POL[pp][2]:lower(), "solid", function()
				kit.act("more", "ipo", "vote", pp)
			end)
			for _, k in ipairs({ "low", "normal", "high" }) do
				if k ~= pp then
					kit.pill(vr, ("Counter: %s · %d%%"):format(I.POL[k][2]:lower(), math.floor(I.Odds(s, k, now) * 100 + 0.5)), "ghost", function()
						kit.act("more", "ipo", "vote", k)
					end)
				end
			end
			local parts = {}
			for _, t in ipairs(b.pend.tg or {}) do
				table.insert(parts, I.TG[t.k][1] .. " " .. tgTxt(t))
			end
			note("Next quarter's targets: " .. table.concat(parts, " · "))
		end
		line("Dividend policy", ("%s (%d%%)"):format(pol[2], pol[1] * 100))
		line("Next meeting", b.pend and "now" or ("%.1f days"):format(math.max(0, I.BDQ - (now - (b.at or now))) / DAY))
		if not b.pend then
			for _, t in ipairs(b.tg or {}) do
				if I.TG[t.k] then
					line(I.TG[t.k][1] .. ": " .. I.TG[t.k][2], "target " .. tgTxt(t))
				end
			end
		end
		if (b.miss or 0) > 0 then
			line("Missed quarters in a row", b.miss .. " (two triggers a no-confidence vote)", T.accent)
		end
		note("Every 30 game days the shareholders meet: hit both targets for a share jump and a bonus of 12 hours of profit (at least $100,000); misses knock the share price.")
	end
	for _, x in ipairs(o.nws or {}) do
		note("• " .. x.m)
	end
end
return I

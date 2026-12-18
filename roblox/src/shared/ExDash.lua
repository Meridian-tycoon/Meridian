-- Stock exchange dashboard data (web parts/exchange.js exDraw, exIndex / exIndexOpen, exAct, exAiVol, exGross, exIncome, exCap,
-- exAiTrades (the "Live trades" feed), exIpoLive, futExCard, EXAIF). Pure builders: no Roblox services, so the rules are
-- stub-tested in roblox/tools/test_exdash.luau. Shared/Dash.lua D.exch draws them (client only).
-- Real Roblox data where it exists: Exchange.Gross / Hr / AiVol / Act / Boost, s.exch.d (today's stats, Exchange.Day / Tick),
-- s.exch.h (14 days), the exchange account s.exch.cap, lfee / lst (listing fees), cl (player commissions), the market prices,
-- opens and 30-tick history (ReplicatedStorage.Market), s.mkt.hold, s.iph, the IPOTrade board and Futures.
-- Live trades: the web draws them with Math.random on every 10 s exTick and keeps the last 12. Here they are worked out from the
-- clock instead (deterministic per 10 s slot of the current exchange day, same split, picks and odds as web exAiTrades), so every
-- client shows the same feed and nothing extra is saved. The AI trades' price nudge (web m.px *= 1 +/- imp) is not ported: Roblox
-- prices are the server's shared market.
local X = script and require(script.Parent:WaitForChild("Exchange")) or require("./Exchange")
local Market = script and require(script.Parent:WaitForChild("Market")) or require("./Market")

local D = {}
D.SLOT = 10 -- web every(10000, exTick)
D.FEED = 12 -- web x.tf keeps 12
D.MINV = 5e5 -- web: only trades of $500K+ show in the feed
D.SPLIT = 2e7 -- web: n = round(ai / 2e7) trades a tick, 1 to 4
-- web EXAIF: the AI funds trading on your exchange
D.EXAIF = { "Atlas Capital", "Northwind Fund", "Blue Harbor", "Kestrel Partners", "Meridian Pension", "Orion Quant", "Silverline AM", "Granite Ridge" }

local function num(v)
	v = tonumber(v)
	return (v and v == v and v > -math.huge and v < math.huge) and v or 0
end
D.num = num

-- web ipoHash: FNV-1a, 0..0.99999
function D.Hash(str)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		local lo, hi = h % 65536, h // 65536
		h = (lo * 16777619 + ((hi * 16777619) % 65536) * 65536) % 4294967296
	end
	return (h % 100000) / 100000
end

local function pxOf(px, a)
	local p = num(px and px[a.s])
	return p > 0 and p or a.p0
end
local function openOf(open, px, a)
	local o = num(open and open[a.s])
	return o > 0 and o or pxOf(px, a)
end

-- web exIndex / exIndexOpen: the Meridian 30 (every listed stock against its start price, x1000)
function D.Index(px, open)
	local s, so, n = 0, 0, 0
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "s" then
			s += pxOf(px, a) / a.p0
			so += openOf(open, px, a) / a.p0
			n += 1
		end
	end
	if n == 0 then
		return 1000, 1000, 0
	end
	local ix, io = s / n * 1000, so / n * 1000
	return ix, io, io > 0 and (ix / io - 1) * 100 or 0
end

-- today's stats as saved (zeros when the saved day is not today; never writes)
function D.Today(s, now)
	local x = X.Own(s) and s.exch or nil
	local d = x and type(x.d) == "table" and x.d or nil
	local day = math.floor(num(now) / X.DAY)
	if not d or num(d.day) ~= day then
		return { day = day, vol = 0, fee = 0, com = 0, n = 0, ai = 0 }
	end
	return { day = day, vol = num(d.vol), fee = num(d.fee), com = num(d.com), n = math.floor(num(d.n)), ai = num(d.ai) }
end

-- the stat cards (web exDraw kp(...) row): c = {now, act, px, open}
function D.Stats(s, c)
	local own = X.Own(s)
	local x = own and s.exch or {}
	local act = num(c.act)
	if act <= 0 then
		act = X.Act(Market.ASSETS, c.px or {}, c.open or {})
	end
	local t = D.Today(s, c.now)
	local ix, io, ich = D.Index(c.px, c.open)
	local hist = {}
	for _, h in ipairs(type(x.h) == "table" and x.h or {}) do
		if type(h) == "table" then
			table.insert(hist, num(h.fee))
		end
	end
	table.insert(hist, t.fee + t.com)
	local ai = X.AiVol(s, act)
	return {
		own = own,
		name = own and tostring(x.name) or "",
		vol = t.vol, -- Volume today
		n = t.n, -- player trades today
		fee = t.fee + t.com, -- Fee income today
		hr = X.Hr(s, act), -- $/hr now (web exIncome)
		gross = X.Gross(s, act),
		tot = num(x.tot), -- all time
		ix = ix,
		io = io,
		ich = ich, -- Meridian 30 today %
		act = act, -- activity x
		acct = math.max(0, num(x.cap)), -- web exCap
		com = t.com, -- Commissions (today, paid into the exchange account)
		ai = t.ai, -- AI investors volume today
		aiVol = ai,
		aiHr = ai * X.C.com, -- AI fees an hour
		mgr = own and x.mgr == 1,
		mgrSal = X.MgrSal(s),
		hist = hist, -- Fee income · 14 days (+ today)
		lfee = num(x.lfee),
		lst = type(x.lst) == "table" and x.lst or {},
		cl = type(x.cl) == "table" and x.cl or {},
	}
end

-- web "Your holdings": game market stocks and coins (s.mkt.hold) plus player companies (s.iph), biggest first, with P/L
function D.Holdings(s, px)
	local out = {}
	for sym, h in pairs((type(s.mkt) == "table" and type(s.mkt.hold) == "table") and s.mkt.hold or {}) do
		local a = Market.ByS[sym]
		local q = type(h) == "table" and num(h.q) or 0
		if a and q > 0 then
			table.insert(out, { n = sym, d = a.n, q = q, v = q * pxOf(px, a), c = q * num(h.avg) })
		end
	end
	for _, h in pairs(type(s.iph) == "table" and s.iph or {}) do
		local q = type(h) == "table" and num(h.q) or 0
		if q > 0 then
			table.insert(out, { n = tostring(h.tk or "Player co."), d = tostring(h.n or "Player company"), q = q, v = q * num(h.px), c = q * num(h.avg), ipo = true })
		end
	end
	table.sort(out, function(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.n < b.n
	end)
	local tv, tc = 0, 0
	for _, r in ipairs(out) do
		tv += r.v
		tc += r.c
	end
	return out, tv, tc
end

-- web Top movers: every asset by today's change; the 5 best, then the 5 worst from the very worst up (web mv.slice(-5).reverse()), each with its last 30 ticks
function D.Movers(px, open, hist)
	local mv = {}
	for _, a in ipairs(Market.ASSETS) do
		local p, o = pxOf(px, a), openOf(open, px, a)
		local h, src = {}, hist and hist[a.s] or {}
		for i = math.max(1, #src - 29), #src do
			table.insert(h, num(src[i]))
		end
		table.insert(mv, { a = a, s = a.s, p = p, c = (p / o - 1) * 100, h = h })
	end
	table.sort(mv, function(p, q)
		if p.c ~= q.c then
			return p.c > q.c
		end
		return p.s < q.s
	end)
	local out = {}
	for i = 1, math.min(5, #mv) do
		table.insert(out, mv[i])
	end
	for i = #mv, math.max(6, #mv - 4), -1 do
		table.insert(out, mv[i])
	end
	return out, mv
end

-- web exIpoLive: player companies AI funds can trade (listed, not delisted or halted), plus my own live listing
-- list = IPOTrade board entries; stat(x, now) -> status
function D.IpoLive(s, list, stat, now)
	local a, seen = {}, {}
	for _, x in ipairs(list or {}) do
		local st = stat and stat(x, now) or x.st
		if type(x) == "table" and type(x.tk) == "string" and st ~= "delisted" and st ~= "halt" and not seen[x.tk] then
			seen[x.tk] = true
			table.insert(a, x.tk)
		end
	end
	local o = type(s.ipo) == "table" and s.ipo or nil
	if o and o.st == "live" and type(o.tk) == "string" and not seen[o.tk] then
		table.insert(a, o.tk)
	end
	return a
end
-- web "Listed player companies": not delisted, biggest market cap first, top 12. pxf(x, now) -> price
function D.Listed(list, pxf, now)
	local out = {}
	for _, x in ipairs(list or {}) do
		if type(x) == "table" and x.st ~= "delisted" and type(x.tk) == "string" then
			local p = num(pxf and pxf(x, now) or 0)
			table.insert(out, { id = x.id, tk = x.tk, name = tostring(x.name or ""), px = p, cap = p * num(x.N) })
		end
	end
	table.sort(out, function(a, b)
		if a.cap ~= b.cap then
			return a.cap > b.cap
		end
		return a.tk < b.tk
	end)
	while #out > 12 do
		table.remove(out)
	end
	return out
end

-- web futExCard: spot and 14-day price per commodity, my open interest and futures volume today. F = Shared/Futures (injected: it needs GameData)
function D.Fut(s, F, now)
	local rows, ex = {}, F.Exps(now)
	for _, k in ipairs(F.ORDER) do
		local C = F.K[k]
		table.insert(rows, { k = k, ico = C.ico, n = C.n, spot = num(F.Spot(s, k)), p14 = num(F.Px(s, k, ex[#ex], now)) })
	end
	local oi, np = 0, 0
	for _, p in ipairs((type(s.fut) == "table" and type(s.fut.pos) == "table") and s.fut.pos or {}) do
		if type(p) == "table" and F.K[p.k] then
			oi += math.abs(num(F.Px(s, p.k, num(p.e), now)) * F.K[p.k].sz * num(p.n))
			np += 1
		end
	end
	-- web futExCard "Your futures volume today" (Futures.VolToday: f.d, web futVol)
	local vol = F.VolToday and num(F.VolToday(s, now)) or 0
	return rows, oi, np, vol
end

-- web exAiTrades, worked out per 10 s slot of today (see the header). c = {now, act, px, open, ipo = {tickers}, fut = {names},
-- exps = {3, 7, 14}, rivals = {names}}. Returns {list (newest first, at most 12), tn (AI trades today), tr (top traders
-- {{f, v}}), ipo (AI volume in player stocks today), vol (AI volume in the feed today)}.
local memo = { key = nil, res = nil }
function D.Forget()
	memo.key = nil
end
function D.Feed(s, c)
	local res = { list = {}, tn = 0, tr = {}, ipo = 0, vol = 0 }
	if not X.Own(s) then
		return res
	end
	local now = math.floor(num(c.now))
	local act = num(c.act)
	if act <= 0 then
		act = X.Act(Market.ASSETS, c.px or {}, c.open or {})
	end
	local slotV = X.AiVol(s, act) * D.SLOT / X.DAY
	if not (slotV > 0) then
		return res
	end
	local st, mine = {}, {}
	local hold = (type(s.mkt) == "table" and type(s.mkt.hold) == "table") and s.mkt.hold or {}
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "s" then
			table.insert(st, a)
			if type(hold[a.s]) == "table" and num(hold[a.s].q) > 0 then
				table.insert(mine, a)
			end
		end
	end
	local ipo, fut, exps, riv = c.ipo or {}, c.fut or {}, c.exps or { 3, 7, 14 }, c.rivals or {}
	local k0 = math.floor(now / X.DAY) * X.DAY // D.SLOT
	k0 = math.max(k0, math.floor(num(s.exch.at) / D.SLOT)) -- nothing before the exchange opened
	local k1 = now // D.SLOT - 1 -- the last finished slot
	local mk = {}
	for _, a in ipairs(mine) do
		table.insert(mk, a.s)
	end
	local key = table.concat({ k0, k1, ("%.4f"):format(slotV), table.concat(ipo, ","), table.concat(fut, ","), table.concat(mk, ","), #riv }, "|")
	if memo.key == key then -- recomputed every 10 s slot (prices' drift is read then)
		return memo.res
	end
	local all, tr = {}, {}
	local function H(k, i, tag)
		return D.Hash("exai:" .. k .. ":" .. i .. ":" .. tag)
	end
	local function pick(list, k, i, tag)
		return list[math.min(#list, 1 + math.floor(H(k, i, tag) * #list))]
	end
	local n = math.clamp(math.floor(slotV / D.SPLIT + 0.5), 1, 4)
	for k = k0, k1 do
		local w, ws = {}, 0
		for i = 1, n do
			w[i] = 0.3 + H(k, i, "w")
			ws += w[i]
		end
		for i = 1, n do
			local v = slotV * w[i] / ws
			local e
			if #ipo > 0 and H(k, i, "i") < 0.2 then
				e = { f = pick(D.EXAIF, k, i, "f"), r = 0, me = 0, ipo = 1, s = pick(ipo, k, i, "t"), sell = H(k, i, "s") < 0.4 and 1 or 0 }
				res.ipo += v
			elseif #fut > 0 and H(k, i, "u") < 0.2 then
				e = { f = pick(D.EXAIF, k, i, "f"), r = 0, me = 0, s = pick(fut, k, i, "k") .. " " .. tostring(pick(exps, k, i, "d")) .. "d futures", sell = H(k, i, "s") < 0.5 and 1 or 0 }
			elseif #st > 0 then
				local own = #mine > 0 and H(k, i, "o") < 0.6
				local a = own and pick(mine, k, i, "a") or pick(st, k, i, "a")
				local rv = #riv > 0 and H(k, i, "r") < 0.35
				local p, o = pxOf(c.px, a), openOf(c.open, c.px, a)
				local drift = o > 0 and p / o - 1 or 0
				-- web: on your stocks they mostly buy until it is ~10% up on the day; elsewhere they lean against big moves
				local sell = own and H(k, i, "s") < math.min(0.65, 0.25 + math.max(0, drift) * 4) or (not own and H(k, i, "s") < 0.5 + math.clamp(drift * 3, -0.2, 0.2))
				e = { f = rv and pick(riv, k, i, "n") or pick(D.EXAIF, k, i, "f"), r = rv and 1 or 0, me = own and 1 or 0, s = a.s, sell = sell and 1 or 0 }
			end
			if e then
				res.tn += 1
				res.vol += v
				tr[e.f] = (tr[e.f] or 0) + v
				if v >= D.MINV then
					e.t = k * D.SLOT
					e.v = math.floor(v + 0.5)
					e.c = math.floor(v * X.C.com + 0.5) -- you earned (web EXC.com, 0.1%)
					table.insert(all, e)
				end
			end
		end
	end
	for i = #all, math.max(1, #all - D.FEED + 1), -1 do
		table.insert(res.list, all[i])
	end
	for f, v in pairs(tr) do
		table.insert(res.tr, { f = f, v = v })
	end
	table.sort(res.tr, function(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.f < b.f
	end)
	while #res.tr > 3 do
		table.remove(res.tr)
	end
	memo.key, memo.res = key, res
	return res
end

return D

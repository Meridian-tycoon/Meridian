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
-- money with cents under $100 (a fund's 0.1% commission on a small volume is cents, never shown as $0); money(v) from $100 up
function D.MoneyC(v, money)
	v = tonumber(v) or 0
	if v ~= v or math.abs(v) >= 100 then
		return money(v ~= v and 0 or v)
	end
	local c = math.floor(math.abs(v) * 100 + 0.5)
	return ("%s$%d.%02d"):format(v < 0 and c > 0 and "-" or "", c // 100, c % 100)
end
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
	local ai = X.AiVol(s, act, c.now)
	return {
		own = own,
		name = own and tostring(x.name) or "",
		vol = t.vol, -- Volume today
		n = t.n, -- player trades today
		fee = t.fee + t.com, -- Fee income today
		hr = X.Hr(s, act, c.now), -- $/hr now (web exIncome)
		gross = X.Gross(s, act, c.now),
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
-- {{f, v}}, at most 3: web "Top traders today"), funds (every AI fund {f, v, c}: its volume today and the commission it paid you,
-- busiest first), ipo (AI volume in player stocks today), vol (AI volume in the feed today)}.
-- Each slot is worked out once and kept for the rest of the day (memo), with the activity and holdings of the moment it is first
-- seen, so trades already shown never change; a new day, or a different exchange, starts over.
local memo = nil
function D.Forget()
	memo = nil
end
local function slotTrades(m, k, n, slotV, ctx)
	local function H(i, tag)
		return D.Hash("exai:" .. k .. ":" .. i .. ":" .. tag)
	end
	local function pick(list, i, tag)
		return list[math.min(#list, 1 + math.floor(H(i, tag) * #list))]
	end
	local w, ws = {}, 0
	for i = 1, n do
		w[i] = 0.3 + H(i, "w")
		ws += w[i]
	end
	for i = 1, n do
		local v = slotV * w[i] / ws
		local e
		if #ctx.ipo > 0 and H(i, "i") < 0.2 then
			e = { f = pick(D.EXAIF, i, "f"), r = 0, me = 0, ipo = 1, s = pick(ctx.ipo, i, "t"), sell = H(i, "s") < 0.4 and 1 or 0 }
			m.ipo += v
		elseif #ctx.fut > 0 and H(i, "u") < 0.2 then
			e = { f = pick(D.EXAIF, i, "f"), r = 0, me = 0, s = pick(ctx.fut, i, "k") .. " " .. tostring(pick(ctx.exps, i, "d")) .. "d futures", sell = H(i, "s") < 0.5 and 1 or 0 }
		elseif #ctx.st > 0 then
			local own = #ctx.mine > 0 and H(i, "o") < 0.6
			local a = own and pick(ctx.mine, i, "a") or pick(ctx.st, i, "a")
			local rv = #ctx.riv > 0 and H(i, "r") < 0.35
			local p, o = pxOf(ctx.px, a), openOf(ctx.open, ctx.px, a)
			local drift = o > 0 and p / o - 1 or 0
			-- web: on your stocks they mostly buy until it is ~10% up on the day; elsewhere they lean against big moves
			local sell = own and H(i, "s") < math.min(0.65, 0.25 + math.max(0, drift) * 4) or (not own and H(i, "s") < 0.5 + math.clamp(drift * 3, -0.2, 0.2))
			e = { f = rv and pick(ctx.riv, i, "n") or pick(D.EXAIF, i, "f"), r = rv and 1 or 0, me = own and 1 or 0, s = a.s, sell = sell and 1 or 0 }
		end
		if e then
			m.tn += 1
			m.vol += v
			m.tr[e.f] = (m.tr[e.f] or 0) + v
			if v >= D.MINV then
				e.t = k * D.SLOT
				e.v = math.floor(v + 0.5)
				e.c = math.floor(v * X.C.com + 0.5) -- you earned (web EXC.com, 0.1%)
				table.insert(m.all, e)
				if #m.all > D.FEED then
					table.remove(m.all, 1)
				end
			end
		end
	end
end
function D.Feed(s, c)
	local res = { list = {}, tn = 0, tr = {}, funds = {}, ipo = 0, vol = 0 }
	if not X.Own(s) then
		return res
	end
	local now = math.floor(num(c.now))
	local act = num(c.act)
	if act <= 0 then
		act = X.Act(Market.ASSETS, c.px or {}, c.open or {})
	end
	local slotV = X.AiVol(s, act, now) * D.SLOT / X.DAY
	if not (slotV > 0) then
		return res
	end
	local ctx = { st = {}, mine = {}, ipo = c.ipo or {}, fut = c.fut or {}, exps = c.exps or { 3, 7, 14 }, riv = c.rivals or {}, px = c.px, open = c.open }
	local hold = (type(s.mkt) == "table" and type(s.mkt.hold) == "table") and s.mkt.hold or {}
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "s" then
			table.insert(ctx.st, a)
			if type(hold[a.s]) == "table" and num(hold[a.s].q) > 0 then
				table.insert(ctx.mine, a)
			end
		end
	end
	local k0 = math.floor(now / X.DAY) * X.DAY // D.SLOT
	k0 = math.max(k0, math.floor(num(s.exch.at) / D.SLOT)) -- nothing before the exchange opened
	local k1 = now // D.SLOT - 1 -- the last finished slot
	local key0 = k0 .. "|" .. tostring(s.exch.at) .. "|" .. tostring(s.exch.name)
	if not memo or memo.key0 ~= key0 or k1 < memo.upto then
		memo = { key0 = key0, upto = k0 - 1, all = {}, tr = {}, tn = 0, ipo = 0, vol = 0 }
	end
	local n = math.clamp(math.floor(slotV / D.SPLIT + 0.5), 1, 4)
	for k = memo.upto + 1, k1 do
		slotTrades(memo, k, n, slotV, ctx)
	end
	memo.upto = math.max(memo.upto, k1)
	res.tn, res.ipo, res.vol = memo.tn, memo.ipo, memo.vol
	for i = #memo.all, 1, -1 do
		table.insert(res.list, memo.all[i])
	end
	for f, v in pairs(memo.tr) do
		table.insert(res.tr, { f = f, v = v })
	end
	local function byV(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.f < b.f
	end
	table.sort(res.tr, byV)
	while #res.tr > 3 do
		table.remove(res.tr)
	end
	-- every AI fund (web EXAIF) with its volume today, the busiest first
	for _, f in ipairs(D.EXAIF) do
		local v = memo.tr[f] or 0
		table.insert(res.funds, { f = f, v = v, c = v * X.C.com })
	end
	table.sort(res.funds, byV)
	return res
end

-- ===== Candle chart (web MKD daily candles: mkdCandles / mkdChart / mkdStats) for the Meridian 30 index and each asset =====
D.RANGES = { 7, 14, 21, 28 }
D.ui = { sel = "M30", rng = 14, ct = "candle" } -- the dashboard chart's pick (client only): "M30" or a ticker
local function candle(x)
	if type(x) ~= "table" then
		return nil
	end
	local o, h, l, c = num(x.o), num(x.h), num(x.l), num(x.c)
	if not (o > 0 and c > 0) then
		return nil
	end
	h = math.max(h > 0 and h or 0, o, c)
	l = l > 0 and math.min(l, o, c) or math.min(o, c)
	return { o = o, h = h, l = l, c = c, now = x.now and true or nil }
end
-- an asset's last n closed days plus today (the list given oldest first; bad candles dropped)
function D.AssetCandles(list, n)
	local ok = {}
	for _, x in ipairs(type(list) == "table" and list or {}) do
		local k = candle(x)
		if k then
			table.insert(ok, k)
		end
	end
	local out = {}
	for i = math.max(1, #ok - math.max(1, math.floor(num(n))) ), #ok do
		table.insert(out, ok[i])
	end
	return out
end
-- web exIndex on daily candles: the Meridian 30 for each day = every stock's open / high / low / close against its start price, x1000
-- (the same formula as the live index). cs = sym -> candles (oldest first, today's live candle last). Days are lined up from the
-- newest; a day only counts when every stock has it. High / low are the average of the stocks' highs / lows (a little wider than
-- the index's own intraday range, which isn't kept).
function D.IdxCandles(cs, n)
	local st = {}
	local m = math.huge
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "s" then
			local l = D.AssetCandles(cs and cs[a.s], n)
			table.insert(st, { a = a, l = l })
			m = math.min(m, #l)
		end
	end
	if #st == 0 or m == math.huge or m == 0 then
		return {}
	end
	local out = {}
	for j = 1, m do
		local o, h, l, c, now = 0, 0, 0, 0, false
		for _, x in ipairs(st) do
			local k = x.l[#x.l - m + j]
			o += k.o / x.a.p0
			h += k.h / x.a.p0
			l += k.l / x.a.p0
			c += k.c / x.a.p0
			now = now or k.now == true
		end
		local q = 1000 / #st
		table.insert(out, { o = o * q, h = h * q, l = l * q, c = c * q, now = now or nil })
	end
	return out
end
-- web mkdStats: start / last / change, average close, high and low (with how many days ago; 0 = today), range, daily swing,
-- up days, best and worst day
function D.CandleStats(K)
	if type(K) ~= "table" or #K < 1 then
		return nil
	end
	local N = #K
	local o, c = K[1].c, K[N].c
	local sum, hi, lo = 0, 1, 1
	for i, k in ipairs(K) do
		sum += k.c
		if k.h > K[hi].h then
			hi = i
		end
		if k.l < K[lo].l then
			lo = i
		end
	end
	local rets, sq, up = {}, 0, 0
	local bd, wd = { x = -1e9, i = 1 }, { x = 1e9, i = 1 }
	for i = 2, N do
		local r = K[i - 1].c > 0 and K[i].c / K[i - 1].c - 1 or 0
		table.insert(rets, r)
		sq += r * r
		if r > 0 then
			up += 1
		end
		if r > bd.x then
			bd = { x = r, i = i }
		end
		if r < wd.x then
			wd = { x = r, i = i }
		end
	end
	return {
		start = o,
		last = c,
		ch = c - o,
		chp = o > 0 and (c / o - 1) * 100 or 0,
		avg = sum / N,
		hi = K[hi].h,
		hiAgo = N - hi,
		lo = K[lo].l,
		loAgo = N - lo,
		range = K[hi].h - K[lo].l,
		rangeP = K[lo].l > 0 and (K[hi].h / K[lo].l - 1) * 100 or 0,
		vol = math.sqrt(sq / math.max(1, #rets)) * 100,
		up = up,
		days = #rets,
		best = #rets > 0 and bd.x * 100 or 0,
		bestAgo = N - bd.i,
		worst = #rets > 0 and wd.x * 100 or 0,
		worstAgo = N - wd.i,
	}
end

return D

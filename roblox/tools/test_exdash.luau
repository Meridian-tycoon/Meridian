-- Stub tests for Shared/ExDash.lua (the stock exchange dashboard data, web parts/exchange.js exDraw) and the day stats it reads
-- (Shared/Exchange.lua Day / Tick / Rec, Shared/ExStock.lua OnTrade "me" / ListFee). No Roblox services are touched. Run from the
-- repo root:
--   /tmp/dl/luau/luau roblox/tools/test_exdash.luau
local D = require("../src/shared/ExDash")
local X = require("../src/shared/Exchange")
local E = require("../src/shared/ExStock")
local Market = require("../src/shared/Market")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function near(a, b, eps)
	return math.abs(a - b) <= (eps or 1e-6) * math.max(1, math.abs(b))
end
local function finite(v)
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end
local function allFinite(t, path, seen)
	seen = seen or {}
	if seen[t] then
		return true
	end
	seen[t] = true
	for k, v in pairs(t) do
		if type(v) == "number" and not finite(v) then
			print("  not finite: " .. path .. "." .. tostring(k))
			return false
		elseif type(v) == "table" and not allFinite(v, path .. "." .. tostring(k), seen) then
			return false
		end
	end
	return true
end

-- a market: every price at start, some moved
local px, open, hist = {}, {}, {}
for i, a in ipairs(Market.ASSETS) do
	open[a.s] = a.p0
	px[a.s] = a.p0 * (1 + ((i % 7) - 3) * 0.01)
	local h = {}
	for j = 1, 40 do
		h[j] = a.p0 * (1 + j * 0.001)
	end
	hist[a.s] = h
end
local NOW = 1_800_000_000 + 1234 -- 1234 s into an exchange day? (computed below)
local day0 = math.floor(NOW / X.DAY) * X.DAY

-- 1. Hash = web ipoHash (values from node: ipoHash("exai:1") etc.)
check("hash exai:1", D.Hash("exai:1") == 0.65791, D.Hash("exai:1"))
check("hash exai:493827", D.Hash("exai:493827") == 0.55795, D.Hash("exai:493827"))
check("hash AAPL", D.Hash("AAPL") == 0.42955, D.Hash("AAPL"))
check("hash exai:12:3:w", D.Hash("exai:12:3:w") == 0.68399, D.Hash("exai:12:3:w"))

-- 2. Index: all at start = 1000; today % from the opens
do
	local ix, io, ch = D.Index(open, open)
	check("index at start 1000", near(ix, 1000) and near(io, 1000) and near(ch, 0), ix)
	local up = {}
	for k, v in pairs(open) do
		up[k] = v * 1.02
	end
	ix, io, ch = D.Index(up, open)
	check("index +2%", near(ix, 1020) and near(ch, 2), ch)
	ix, io, ch = D.Index({}, {})
	check("index with no prices = start", near(ix, 1000) and finite(ch))
end

-- 3. Stats match Exchange.Gross / Hr / AiVol; old save without day fields
local act = X.Act(Market.ASSETS, px, open)
do
	local s = { cash = 0, exch = { name = "Big Board", at = NOW - 5000, mgr = 0, cap = 123, tot = 456 } } -- old save: no d, h, lfee
	local st = D.Stats(s, { now = NOW, act = act, px = px, open = open })
	check("stats own", st.own and st.name == "Big Board")
	check("stats hr = Exchange.Hr", st.hr == X.Hr(s, act, NOW))
	check("stats gross = Exchange.Gross", st.gross == X.Gross(s, act, NOW))
	check("gross = base*act + ai*act*com", near(X.Gross(s, act, NOW), 15e6 * act + 15e9 * act * X.Wob(NOW) * 0.001))
	check("stats aiHr = AiVol x 0.1%", near(st.aiHr, X.AiVol(s, act, NOW) * 0.001) and near(st.aiVol, 15e9 * act * X.Wob(NOW)))
	check("stats old save zero today", st.vol == 0 and st.fee == 0 and st.n == 0 and st.ai == 0 and st.com == 0)
	check("stats account = cap", st.acct == 123 and st.tot == 456)
	check("stats lfee 0, lists empty", st.lfee == 0 and #st.lst == 0 and #st.cl == 0)
	check("stats hist only today", #st.hist == 1 and st.hist[1] == 0)
	check("stats finite", allFinite(st, "st"))
	check("stats left the save alone", s.exch.d == nil and s.exch.h == nil)
	-- Tick fills today's stats like web exTick
	X.Tick(s, 0.5, act, NOW)
	local g, ai = X.Gross(s, act, NOW) * 0.5, X.AiVol(s, act, NOW) * 0.5
	check("tick fee", near(s.exch.d.fee, g), s.exch.d.fee)
	check("tick ai", near(s.exch.d.ai, ai))
	check("tick vol = (g - ai*com)/take + ai", near(s.exch.d.vol, (g - ai * 0.001) / 0.0005 + ai))
	check("tick cap = Hr x hours", near(s.exch.cap, 123 + X.Hr(s, act, NOW) * 0.5))
	st = D.Stats(s, { now = NOW, act = act, px = px, open = open })
	check("stats fee today = tick", near(st.fee, g) and near(st.ai, ai))
	-- a player trade on my own exchange (ExStock OnTrade "me")
	E.S(s)
	s.exVia = "me"
	E.OnTrade(s, { owner = 7, uid = 7, now = NOW }, 1e6)
	check("own trade counted", s.exch.d.n == 1 and near(s.exch.d.com, 4000) and near(s.exch.d.vol, (g - ai * 0.001) / 0.0005 + ai + 1e6))
	st = D.Stats(s, { now = NOW, act = act, px = px, open = open })
	check("fee today includes commissions", near(st.fee, g + 4000) and st.n == 1 and near(st.com, 4000))
	-- next day: yesterday goes to the history
	X.Tick(s, 0.01, act, NOW + X.DAY)
	check("day rollover history", #s.exch.h == 1 and s.exch.h[1].fee == math.floor(g + 4000 + 0.5))
	check("day rollover reset", s.exch.d.n == 0 and s.exch.d.com == 0)
	for i = 1, 20 do
		X.Tick(s, 0.01, act, NOW + X.DAY * (1 + i))
	end
	check("history capped at 14", #s.exch.h == 14)
	st = D.Stats(s, { now = NOW + X.DAY * 21, act = act, px = px, open = open })
	check("stats hist 14 + today", #st.hist == 15)
	-- a stale day in the save shows as zero without writing
	st = D.Stats(s, { now = NOW + X.DAY * 40, act = act, px = px, open = open })
	check("stale day zero", st.fee == 0 and st.vol == 0)
	-- broken fields in a save
	local b = { exch = { name = "X", d = { day = "x", vol = 0 / 0, fee = math.huge }, h = { { fee = 0 / 0 }, "junk" }, cap = 0 / 0, tot = "?" } }
	st = D.Stats(b, { now = NOW, act = act, px = px, open = open })
	check("broken save finite", allFinite(st, "st") and st.acct == 0 and st.tot == 0)
	X.Tick(b, 0.1, act, NOW)
	check("broken save tick finite", allFinite(b.exch, "exch"))
	-- not the owner
	st = D.Stats({ cash = 5 }, { now = NOW, px = px, open = open })
	check("non-owner stats zero", not st.own and st.hr == 0 and st.fee == 0 and allFinite(st, "st"))
end

-- 4. Listing fees (web exListFee 1%): owner credits itself, others send a commission to the owner
do
	local own = { cash = 0, exch = { name = "Big Board", at = NOW - 5000, mgr = 0, cap = 0, tot = 0 }, exlf = { { tk = "ACME", g = 5e8, t = NOW } } }
	E.S(own)
	E.ListFee(own, { owner = 7, uid = 7, now = NOW, id = function()
		return "x"
	end })
	check("lfee owner credited 1%", own.exch.cap == 5e6 and own.exch.lfee == 5e6 and own.exch.lst[1].tk == "ACME" and own.exlf == nil)
	check("lfee in today's commissions", own.exch.d.com == 5e6)
	local p = { cash = 0, exlf = { { tk = "ZED", g = 2e8, t = NOW } } }
	E.S(p)
	p.exlf = { { tk = "ZED", g = 2e8, t = NOW } }
	E.ListFee(p, { owner = 7, uid = 9, name = "Bob", now = NOW, id = function()
		return "id1"
	end })
	local e = p.exo.id1
	check("lfee other player outbox", e and e.k == "c" and e.ipo == 1 and e.amt == 2e6 and e.to == 7 and e.tk == "ZED" and e.u == 1)
	check("lfee lister cash unchanged", p.cash == 0)
	local q = { cash = 0, exlf = { { tk = "Q", g = 1e8, t = NOW } } }
	E.S(q)
	q.exlf = { { tk = "Q", g = 1e8, t = NOW } }
	E.ListFee(q, { owner = nil, uid = 9, now = NOW + 10 })
	check("lfee waits for an owner", q.exlf and #q.exlf == 1)
	E.ListFee(q, { owner = nil, uid = 9, now = NOW + E.LFWAIT + 1 })
	check("lfee lapses with no owner", q.exlf == nil)
	check("Due with a pending listing fee", E.Due({ exlf = { {} } }, nil, 1))
end

-- 4b. the owner's sweep collects a player commission (today's stats, Player commissions list) and a listing fee (lfee, lst)
do
	local box = { q = {
		{ id = "c1", to = 7, k = "c", bn = "Alice", amt = 4000, vol = 1e6, t = NOW },
		{ id = "c2", to = 7, k = "c", ipo = 1, tk = "ZED", bn = "Bob", amt = 2e6, vol = 2e8, t = NOW },
	} }
	local st = {
		get = function()
			return true, nil
		end,
		update = function()
			return true
		end,
		qget = function()
			return true, box
		end,
		qupdate = function(_, fn)
			box = fn(box) or box
			return true
		end,
	}
	local s = { cash = 0, exch = { name = "Big Board", at = NOW - 5000, mgr = 0, cap = 0, tot = 0 } }
	local log = E.Sweep(s, { uid = 7, owner = 7, now = NOW, name = "Owner", save = function()
		return true
	end, id = function()
		return "z"
	end }, st)
	check("sweep credits both", s.exch.cap == 4000 + 2e6 and #log == 2, s.exch.cap)
	check("sweep commission and listing fee in today's stats (web exCollect: vol + n for every doc)", s.exch.d.n == 2 and s.exch.d.vol == 1e6 + 2e8 and s.exch.d.com == 4000 + 2e6)
	check("sweep commission listed", s.exch.cl and s.exch.cl[1].bn == "Alice" and s.exch.cl[1].amt == 4000)
	check("sweep listing fee", s.exch.lfee == 2e6 and s.exch.lst[1].tk == "ZED" and s.exch.lst[1].by == "Bob")
	check("sweep inbox emptied", #box.q == 0)
	local stt = D.Stats(s, { now = NOW, act = act, px = px, open = open })
	check("stats lfee and commissions", stt.lfee == 2e6 and #stt.cl == 1 and #stt.lst == 1)
end

-- 5. Live trades: deterministic, commission 0.1%, at most 12, newest first, only $500K+
local function owner()
	return { cash = 0, exch = { name = "Big Board", at = day0 - 10, mgr = 0, cap = 0, tot = 0 }, mkt = { hold = { [Market.ASSETS[1].s] = { q = 10, avg = 1 } } } }
end
do
	local s = owner()
	local c = { now = day0 + 1800, act = act, px = px, open = open, ipo = { "ACME", "ZED" }, fut = { "Crude oil", "Steel" }, rivals = { "Bramble Mart", "Parcelia" } }
	D.Forget()
	local f1 = D.Feed(s, c)
	D.Forget()
	local f2 = D.Feed(owner(), c)
	check("feed has trades", #f1.list > 0 and #f1.list <= 12, #f1.list)
	local same = #f1.list == #f2.list and f1.tn == f2.tn
	for i, e in ipairs(f1.list) do
		local o = f2.list[i]
		same = same and o and o.f == e.f and o.s == e.s and o.v == e.v and o.sell == e.sell and o.t == e.t
	end
	check("feed deterministic", same)
	local ok, newest, big = true, true, true
	for i, e in ipairs(f1.list) do
		ok = ok and e.c == math.floor(e.v * 0.001 + 0.5)
		big = big and e.v >= 5e5
		if i > 1 then
			newest = newest and e.t <= f1.list[i - 1].t
		end
	end
	check("feed commission = 0.1%", ok)
	check("feed newest first", newest)
	check("feed only $500K+", big)
	check("feed trades today = 180 slots x n", f1.tn == 180 * math.clamp(math.floor(X.AiVol(s, act, NOW) * 10 / 3600 / 2e7 + 0.5), 1, 4), f1.tn)
	check("feed volume = AiVol x 30 min", near(f1.vol, X.AiVol(s, act, NOW) * 0.5, 1e-9), f1.vol)
	check("feed top traders <= 3 sorted", #f1.tr <= 3 and #f1.tr > 0 and (not f1.tr[2] or f1.tr[1].v >= f1.tr[2].v))
	D.Forget()
	c.now = day0 + 3590
	local f3 = D.Feed(s, c)
	check("feed full day", f3.tn > f1.tn and f3.ipo > 0 and f3.ipo < f3.vol)
	-- the whole day, by kind: roughly the web odds (20% IPO, then 20% futures, 60% of stocks on my holding)
	local n, ipo, fut, me = 0, 0, 0, 0
	for k = 0, 359 do
		for i = 1, 4 do
			if D.Hash("exai:" .. k .. ":" .. i .. ":i") < 0.2 then
				ipo += 1
			end
			n += 1
		end
	end
	check("ipo share near 20%", ipo / n > 0.15 and ipo / n < 0.25, ipo / n)
	-- the next slot moves the feed; the same slot does not
	D.Forget()
	c.now = day0 + 1800
	local a = D.Feed(s, c)
	c.now = day0 + 1805
	local b = D.Feed(s, c)
	check("same slot same feed", a.tn == b.tn)
	c.now = day0 + 1810
	local d = D.Feed(s, c)
	check("next slot one slot more", d.tn > a.tn)
	-- no feed before the exchange opened, nor for a non-owner
	local late = owner()
	late.exch.at = day0 + 1790
	D.Forget()
	c.now = day0 + 1800
	local l = D.Feed(late, c)
	check("feed starts at opening", l.tn <= 4 and l.tn >= 1, l.tn)
	D.Forget()
	check("non-owner no feed", #D.Feed({ cash = 0 }, c).list == 0)
	-- no IPOs, no futures, no rivals, no holdings: stocks only
	D.Forget()
	local plain = owner()
	plain.mkt = nil
	local p = D.Feed(plain, { now = day0 + 600, act = act, px = px, open = open })
	local stockOnly = #p.list > 0
	for _, e in ipairs(p.list) do
		stockOnly = stockOnly and Market.ByS[e.s] ~= nil and e.me == 0 and e.r == 0 and e.ipo == nil
	end
	check("plain feed stocks only", stockOnly)
	check("feed finite", allFinite(f1, "feed") and allFinite(p, "feed"))
	-- activity 0 / NaN falls back to the market's activity
	D.Forget()
	local z = D.Feed(owner(), { now = day0 + 600, act = 0 / 0, px = px, open = open })
	check("NaN activity falls back", z.tn > 0 and allFinite(z, "feed"))
end

-- 6. Movers: best 5 then worst 5 (worst last), 30 ticks each
do
	local list, all = D.Movers(px, open, hist)
	check("movers 10 rows", #list == 10)
	local sorted = true
	for i = 2, #all do
		sorted = sorted and all[i - 1].c >= all[i].c
	end
	check("movers sorted by today %", sorted)
	check("movers top = best", list[1] == all[1] and list[5] == all[5])
	check("movers bottom = worst first (web slice(-5).reverse())", list[6] == all[#all] and list[10] == all[#all - 4])
	check("movers 30 ticks", #list[1].h == 30 and list[1].h[30] == hist[list[1].s][40])
	check("movers today %", near(list[1].c, (list[1].p / open[list[1].s] - 1) * 100))
	local l2 = D.Movers({}, {}, nil)
	check("movers with no data", #l2 == 10 and allFinite(l2, "mv") and #l2[1].h == 0)
end

-- 7. Holdings with P/L: stocks and player companies, biggest first; old saves without fields
do
	local a1, a2 = Market.ASSETS[1], Market.ASSETS[2]
	local s = { mkt = { hold = { [a1.s] = { q = 10, avg = 1 }, [a2.s] = { q = 1, avg = 0 / 0 }, BOGUS = { q = 5, avg = 1 } } }, iph = { k1 = { tk = "ACME", n = "Acme Co", q = 100, px = 50, avg = 40 }, k2 = { q = 0 } } }
	local rows, tv, tc = D.Holdings(s, px)
	check("holdings rows", #rows == 3, #rows)
	check("holdings biggest first", rows[1].v >= rows[2].v and rows[2].v >= rows[3].v)
	local acme
	for _, r in ipairs(rows) do
		if r.n == "ACME" then
			acme = r
		end
	end
	check("holdings ipo P/L", acme and acme.v == 5000 and acme.c == 4000 and acme.ipo)
	check("holdings totals", near(tv, rows[1].v + rows[2].v + rows[3].v) and finite(tc))
	local r0, t0 = D.Holdings({}, px)
	check("holdings empty save", #r0 == 0 and t0 == 0)
end

-- 8. Listed player companies and live tickers
do
	local list = {
		{ id = "a", tk = "AAA", name = "A", N = 1000, st = "live" },
		{ id = "b", tk = "BBB", name = "B", N = 5000, st = "live" },
		{ id = "c", tk = "CCC", name = "C", N = 9000, st = "delisted" },
		{ id = "d", tk = "DDD", name = "D", N = 100, st = "halt" },
	}
	local rows = D.Listed(list, function()
		return 2
	end, NOW)
	check("listed skips delisted", #rows == 3)
	check("listed by market cap", rows[1].tk == "BBB" and rows[1].cap == 10000)
	local live = D.IpoLive({ ipo = { st = "live", tk = "MINE" } }, list, nil, NOW)
	check("live tickers", #live == 3 and live[1] == "AAA" and live[3] == "MINE", table.concat(live, ","))
	check("live tickers old save", #D.IpoLive({}, nil, nil, NOW) == 0)
end

-- 9. Futures card with a stub Futures module
do
	local F = { ORDER = { "oil", "grain" }, K = { oil = { n = "Crude oil", ico = "🛢", sz = 1000 }, grain = { n = "Grain", ico = "🌾", sz = 5000 } } }
	function F.Exps(now)
		return { now + 3 * 3600, now + 7 * 3600, now + 14 * 3600 }
	end
	function F.Spot(_, k)
		return k == "oil" and 80 or 6
	end
	function F.Px(_, k, e, now)
		return F.Spot(nil, k) * (1 + (e - now) / 3600 * 0.001)
	end
	local s = { fut = { pos = { { k = "oil", e = NOW + 7200, n = -2 }, { k = "nope" } } } }
	local rows, oi, np = D.Fut(s, F, NOW)
	check("futures rows", #rows == 2 and rows[1].spot == 80 and near(rows[1].p14, 80 * 1.014))
	check("futures open interest", np == 1 and near(oi, 80 * 1.002 * 1000 * 2))
	local _, oi0, np0 = D.Fut({}, F, NOW)
	check("futures old save", oi0 == 0 and np0 == 0)
end

-- 9. Futures commissions through the exchange (web futOpen / futClose exOnTrade, futVol, futExCard "Your futures volume today")
do
	local Fu = require("../src/shared/Futures")
	local T0 = math.floor(NOW / 3600) * 3600 + 100
	local function ectx(uid, ownerId, n)
		return { uid = uid, name = "P" .. uid, owner = ownerId, now = T0, id = function()
			return "fx-" .. n
		end }
	end
	-- my own exchange ("me"): web rate (Mark 2026-12-18): 0.4% of the contract value lands in my exchange account, paid by the game
	-- on top of my unchanged 0.1% futures fee
	local s = { cash = 1e12, exVia = "me", exch = { name = "Big Board", at = NOW - 5000, mgr = 0, cap = 0, tot = 0 } }
	local n = 0
	local fctx = { now = T0, dev = false, exTrade = function(v)
		n += 1
		E.OnTrade(s, ectx(7, 7, n), v, X.C.com, 1)
	end }
	local e = Fu.Exps(T0)[1]
	local px = Fu.Px(s, "oil", e, T0)
	local nv = px * Fu.K.oil.sz * 10
	local c0 = s.cash
	local ok = Fu.Act(s, fctx, "open", "oil", e, 10)
	check("fut open ok", ok)
	check("fut open pays margin + 0.1% fee", near(c0 - s.cash, nv * 0.2 + nv * 0.001))
	check("fut commission 0.4% to my exchange account", near(s.exch.cap, nv * 0.004) and near(s.exch.cap, nv * E.EXFEE))
	check("fut commission in today's stats", s.exch.d.n == 1 and near(s.exch.d.vol, nv) and near(s.exch.d.com, nv * 0.004))
	check("fut volume today", near(Fu.VolToday(s, T0), nv) and s.fut.d.n == 1)
	local _, _, _, fv = D.Fut(s, Fu, T0)
	check("dashboard futures volume today", near(fv, nv))
	local id = s.fut.pos[1].id
	local cap1 = s.exch.cap
	Fu.Act(s, fctx, "close", id)
	check("fut close routed too", n == 2 and near(s.exch.cap - cap1, nv * 0.004, 1e-6) and near(Fu.VolToday(s, T0), 2 * nv))
	check("fut round trip on my own exchange: trader fee unchanged, owner earns web 0.4% each way", near(s.exch.cap, nv * 0.008, 1e-3) and #s.fut.pos == 0)
	-- expiry / margin call are not trades
	Fu.Act(s, fctx, "open", "oil", e, 1)
	local before = n
	Fu.Tick(s, {}, { now = e + 1, dev = false })
	check("fut expiry pays no commission", n == before and #s.fut.pos == 0)
	-- public market: no commission
	local pub = { cash = 1e12 }
	local pn = 0
	Fu.Act(pub, { now = T0, exTrade = function(v)
		pn += 1
		E.OnTrade(pub, ectx(8, 7, 100 + pn), v, X.C.com, 1)
	end }, "open", "grain", e, 2)
	check("fut public route no commission", pn == 1 and (pub.exo == nil or next(pub.exo) == nil))
	-- another player's exchange ("ny"): an outbox commission of 0.4% (max $50M), credited to the owner once
	local tr = { cash = 1e12, exVia = "ny" }
	local tn = 0
	local tctx = { now = T0, exTrade = function(v)
		tn += 1
		E.OnTrade(tr, ectx(8, 7, 200 + tn), v, X.C.com, 1)
	end }
	Fu.Act(tr, tctx, "open", "oil", e, 10)
	local ent = tr.exo["fx-201"]
	check("fut ny commission queued", ent and ent.fu == 1 and ent.k == "c" and ent.to == 7 and ent.amt == math.min(E.COMMAX, math.floor(nv * 0.004)), ent and ent.amt)
	local big = { cash = 0, exVia = "ny" }
	E.OnTrade(big, ectx(8, 7, 300), 1e14, X.C.com, 1)
	check("fut commission capped at $50M", big.exo["fx-300"].amt == E.COMMAX)
	local odd = { cash = 0, exVia = "ny" }
	E.OnTrade(odd, ectx(8, 7, 301), 1e9, 5, 1)
	E.OnTrade(odd, ectx(8, 7, 302), 1e9, 0 / 0, 1)
	check("fut rate is always the 0.4% exchange fee", odd.exo["fx-301"].amt == 4e6 and odd.exo["fx-302"].amt == 4e6)
	local box = { q = { (function()
		local c = table.clone(ent)
		c.u = nil
		return c
	end)() } }
	local st = {
		get = function()
			return true, nil
		end,
		update = function()
			return true
		end,
		qget = function()
			return true, box
		end,
		qupdate = function(_, fn)
			box = fn(box) or box
			return true
		end,
	}
	local own = { cash = 0, exch = { name = "Big Board", at = NOW - 5000, mgr = 0, cap = 0, tot = 0 } }
	local octx = { uid = 7, owner = 7, now = T0, name = "Owner", save = function()
		return true
	end, id = function()
		return "z"
	end }
	E.Sweep(own, octx, st)
	E.Sweep(own, octx, st)
	check("fut commission credited once", own.exch.cap == ent.amt and own.exch.d.n == 1 and own.exch.cl[1].fu == 1)
	-- old saves: no s.fut.d, a stale day
	check("fut old save volume 0", Fu.VolToday({}, T0) == 0 and Fu.VolToday({ fut = { d = { day = 1, vol = 5 } } }, T0) == 0 and Fu.VolToday({ fut = { d = { day = math.floor(T0 / 3600), vol = 0 / 0 } } }, T0) == 0)
	local _, _, _, v0 = D.Fut({}, Fu, T0)
	check("dashboard futures volume old save", v0 == 0)
end

-- 10. Candle chart: Meridian 30 daily candles, an asset's candles, mkdStats; AI funds list; the feed keeps past trades
do
	local function series(a, days, f)
		local l = {}
		for d = 1, days do
			local o, c = a.p0 * f(d - 1), a.p0 * f(d)
			table.insert(l, { o = o, h = math.max(o, c) * 1.01, l = math.min(o, c) * 0.99, c = c })
		end
		l[#l].now = true
		return l
	end
	local cs = {}
	for _, a in ipairs(Market.ASSETS) do
		cs[a.s] = series(a, 40, function()
			return 1
		end)
	end
	local K = D.IdxCandles(cs, 14)
	check("index candles n + today", #K == 15 and K[15].now == true)
	check("flat market index = 1000", near(K[1].o, 1000) and near(K[15].c, 1000) and near(K[3].h, 1010) and near(K[3].l, 990))
	local K2 = D.IdxCandles(cs, 14)
	local same = #K2 == #K
	for i, k in ipairs(K) do
		same = same and k.o == K2[i].o and k.c == K2[i].c and k.h == K2[i].h and k.l == K2[i].l
	end
	check("index candles deterministic", same)
	-- everything up 1% a day: the index closes 1000 x 1.01^40
	for _, a in ipairs(Market.ASSETS) do
		cs[a.s] = series(a, 40, function(d)
			return 1.01 ^ d
		end)
	end
	K = D.IdxCandles(cs, 7)
	check("index follows the stocks", near(K[#K].c, 1000 * 1.01 ^ 40) and K[#K].c > K[1].c)
	-- a stock with a shorter history lines the days up from the newest; bad candles dropped; coins ignored
	local short = Market.ASSETS[1]
	cs[short.s] = { { o = 0 / 0, h = 1, l = 1, c = 1 }, { o = short.p0, h = short.p0, l = short.p0, c = short.p0 }, { o = short.p0, h = 0, l = -5, c = short.p0 * 2 } }
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "c" then
			cs[a.s] = { { o = 1 / 0, h = 0 / 0, l = 0, c = -1 } }
		end
	end
	K = D.IdxCandles(cs, 28)
	check("index candles: shortest history wins", #K == 2)
	check("index candles finite", allFinite(K, "idx"))
	check("bad high/low repaired", K[2].h >= K[2].c and K[2].l <= K[2].o and K[2].l > 0)
	check("no history -> no candles", #D.IdxCandles({}, 14) == 0 and #D.IdxCandles(nil, 14) == 0)
	local A = D.AssetCandles({ { o = 1, h = 2, l = 0.5, c = 1.5 }, "junk", { o = 1.5, h = 1.6, l = 1.4, c = 1.4 }, { o = 1.4, h = 1.5, l = 1, c = 1.2, now = true } }, 1)
	check("asset candles: last n + today", #A == 2 and A[2].now == true and A[1].c == 1.4)
	-- mkdStats
	local st = D.CandleStats({ { o = 10, h = 11, l = 9, c = 10 }, { o = 10, h = 13, l = 10, c = 12 }, { o = 12, h = 12, l = 8, c = 9, now = true } })
	check("stats change", st.start == 10 and st.last == 9 and st.ch == -1 and near(st.chp, -10))
	check("stats high/low and when", st.hi == 13 and st.hiAgo == 1 and st.lo == 8 and st.loAgo == 0 and st.range == 5 and near(st.rangeP, 62.5))
	check("stats up days best worst", st.up == 1 and st.days == 2 and near(st.best, 20) and st.bestAgo == 1 and near(st.worst, -25) and st.worstAgo == 0)
	check("stats avg and swing", near(st.avg, 31 / 3) and near(st.vol, math.sqrt((0.04 + 0.0625) / 2) * 100))
	check("stats one candle / none", D.CandleStats({ { o = 1, h = 1, l = 1, c = 1 } }).days == 0 and D.CandleStats({}) == nil and allFinite(D.CandleStats({ { o = 1, h = 1, l = 1, c = 1 } }), "st1"))
	-- AI funds: every fund with its volume today and commission; past trades kept when activity changes
	local s = owner()
	local c = { now = day0 + 1800, act = act, px = px, open = open, ipo = { "ACME" }, fut = { "Crude oil" }, rivals = { "Bramble Mart" } }
	D.Forget()
	local f = D.Feed(s, c)
	check("funds: all 8 web EXAIF funds", #f.funds == 8)
	local sum, sorted, comOk = 0, true, true
	for i, r in ipairs(f.funds) do
		sum += r.v
		comOk = comOk and near(r.c, r.v * 0.001)
		if i > 1 then
			sorted = sorted and f.funds[i - 1].v >= r.v
		end
	end
	check("funds sorted, commission 0.1%", sorted and comOk)
	check("funds + rivals = AI volume", sum <= f.vol + 1e-6 and sum > 0.5 * f.vol)
	check("funds finite", allFinite(f.funds, "funds"))
	local old = {}
	for i, e in ipairs(f.list) do
		old[i] = { t = e.t, v = e.v, f = e.f }
	end
	c.act = act * 1.4
	c.now = day0 + 1810
	local g = D.Feed(s, c)
	-- every trade shown for an old slot is one of the trades shown before (same fund, amount, time)
	local kept, oldT = true, old[1] and old[1].t or 0
	for _, e in ipairs(g.list) do
		if e.t <= oldT then
			local found = false
			for _, o in ipairs(old) do
				found = found or (o.t == e.t and o.f == e.f and o.v == e.v)
			end
			kept = kept and found
		end
	end
	check("past trades unchanged when activity moves", kept and g.tn > f.tn)
	check("new day starts over", D.Feed(s, { now = day0 + 3600 + 25, act = act, px = px, open = open }).tn <= 8)
	D.Forget()
	local nf = D.Feed({ cash = 0 }, c)
	check("non-owner: no funds", #nf.funds == 0)
	local oldSave = { cash = 0, exch = { name = "Old" } } -- no at / mgr / d fields
	D.Forget()
	check("old save feed", allFinite(D.Feed(oldSave, { now = day0 + 600, act = act, px = px, open = open }), "old"))
	D.Forget()
end

-- per-fund commission shown with cents under $100 (never floored to $0)
do
	local function m(v)
		return "$" .. math.floor(v + 0.5)
	end
	check("MoneyC cents", D.MoneyC(0.37, m) == "$0.37" and D.MoneyC(0.004, m) == "$0.00" and D.MoneyC(12.5, m) == "$12.50" and D.MoneyC(99.994, m) == "$99.99", D.MoneyC(0.37, m))
	check("MoneyC big uses money", D.MoneyC(150.4, m) == "$150" and D.MoneyC(-250, m) == "$-250")
	check("MoneyC negative / junk", D.MoneyC(-0.5, m) == "-$0.50" and D.MoneyC(nil, m) == "$0.00" and D.MoneyC(0 / 0, m) == "$0")
	-- a small fund volume's 0.1% commission is cents, not $0
	check("MoneyC on a fund commission", D.MoneyC(250 * X.C.com, m) == "$0.25")
end

-- web exAiVol wobble: x0.85-1.15, steady within an hour, changes between hours
do
	local lo, hi, diff = 9, 0, false
	for h = 0, 47 do
		local w = X.Wob(h * 3600 + 5)
		lo, hi = math.min(lo, w), math.max(hi, w)
		diff = diff or w ~= X.Wob(5)
		check("wob same within the hour " .. h, w == X.Wob(h * 3600 + 3500))
	end
	check("wob in 0.85..1.15", lo >= 0.85 and hi <= 1.15, lo, hi)
	check("wob changes by hour", diff)
end
print(("test_exdash: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

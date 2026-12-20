-- Stub tests for Shared/IPOTrade.lua (players trading each other's IPO'd companies) with an in-memory map standing in for the
-- MemoryStore sorted map "meridia_ipo_v1". Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_ipotrade.luau
local T = require("../src/shared/IPOTrade")
local I = require("../src/shared/IPO")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra and (" :: " .. tostring(extra)) or ""))
	end
end
local function deep(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = deep(x)
	end
	return o
end
local function near(a, b, eps)
	return math.abs(a - b) <= (eps or 1e-6) * math.max(1, math.abs(a), math.abs(b))
end

-- storage stub: values are deep-copied in and out (the real service serialises them)
local S = { map = {}, down = false, lose = false, writes = 0 }
S.st = {
	get = function(k)
		if S.hook then
			local f = S.hook
			S.hook = nil
			f(k)
		end
		if S.down then
			return false
		end
		return true, deep(S.map[k])
	end,
	update = function(k, fn)
		if S.down then
			return false
		end
		local v = fn(deep(S.map[k]))
		if v == nil then
			return true, nil
		end
		S.map[k] = deep(v)
		S.writes += 1
		if S.lose then
			return false
		end
		return true, deep(v)
	end,
	remove = function(k)
		if S.down then
			return false
		end
		S.map[k] = nil
		return true
	end,
}
local clock = 1e7
local guid = 0
local cache = {}
local full = true
local function refresh()
	cache = {}
	for k, v in pairs(S.map) do
		if k:sub(1, 4) == "ipo:" then
			cache[k] = T.Clean(v, k)
		end
	end
end
local function player(uid, cash)
	local P = { s = { cash = cash }, saveOk = true, saves = 0, syncing = false, dev = false }
	P.ctx = function()
		return {
			uid = uid,
			name = "P" .. uid,
			now = clock,
			dev = P.dev,
			syncing = P.syncing,
			id = function()
				guid += 1
				return ("%d-%08X-0000-4000-8000-%012X"):format(uid, guid, guid)
			end,
			save = function()
				if P.saveOk then
					P.saves += 1
					P.saved = deep(P.s)
				end
				return P.saveOk
			end,
			real = function(tk)
				return tk == "LUMN"
			end,
			all = cache,
			full = full,
		}
	end
	return P
end
local function sweep(P)
	refresh()
	local log = T.Sweep(P.s, P.ctx(), S.st)
	refresh()
	return log
end
local function trade(P, fid, q)
	refresh()
	local ok, m = T.Trade(P.s, P.ctx(), S.st, fid, q)
	refresh()
	return ok, m
end
local function route(P, a, x)
	refresh()
	local h, ok, m = T.Route(P.s, P.ctx(), S.st, a, x)
	refresh()
	return h, ok, m
end
-- a founder with a live solo listing (as IPO.lua leaves it after the roadshow)
local function founderOf(uid, tk)
	local F = player(uid, 5e9)
	F.s.ipo = { st = "live", tk = tk, N = 1e6, fl = 30, pub = 300000, pool = 300000, E = 1e5, E72 = 1e5, bk = 2e9, sent = 1, sentAt = clock, at = clock, t0 = clock, ipx = 25, sg = 7.5e6, sq = 300000, raised = 7e6, fees = 3e5, paid = 0, skips = 0, nws = {}, hist = {}, ban = 0, bb0 = 0, bbq = 0, soAt = 0, dps = 0 }
	return F
end
local function sumHeld(l)
	local n = 0
	for _, e in pairs(l.h) do
		n += e.q
	end
	return n
end

-- 1. publishing a listing
local F = founderOf(1, "ACME")
F.s.ipo.dps = 123 -- paid before going online: not published to holders
sweep(F)
check("dps reset when going online", F.s.ipo.dps == 0 and F.s.ipo.pdps == 0)
local o = F.s.ipo
check("listing key saved", type(o.key) == "string" and T.Founder(o.key) == 1, o.key)
check("listing published", o.pubd == true and S.map[o.key] ~= nil)
check("ticker reserved", S.map["tk:ACME"] and S.map["tk:ACME"].k == o.key)
check("save before publish", F.saves >= 1)
local fid = o.key
local L = T.Clean(S.map[fid], fid)
check("pool = pub", L.pool == 300000 and L.pub == 300000 and L.st == "live")
check("sent in 1..1.15", L.sent >= 1 and L.sent <= 1.15)

-- ticker taken by a second founder; real tickers refused
local G = founderOf(2, "ACME")
sweep(G)
check("taken ticker: not published", G.s.ipo.key == nil and G.s.ipo.perr ~= nil, G.s.ipo.perr)
check("rename to real refused", not T.Rename(G.s, G.ctx(), "LUMN"))
check("rename to taken refused", not T.Rename(G.s, G.ctx(), "ACME"))
check("rename ok", T.Rename(G.s, G.ctx(), "BOLT") and G.s.ipo.tk == "BOLT" and G.s.ipo.perr == nil)
sweep(G)
check("second listing published", G.s.ipo.pubd == true and S.map["tk:BOLT"] ~= nil)
local gid = G.s.ipo.key
local R = player(9, 0)
R.s.ipo = { st = "none", nws = {}, hist = {}, ban = 0 }
local h, ok = route(R, "road", "ACME")
check("roadshow with a taken ticker refused", h == true and ok == false)
h, ok = route(R, "road", "LUMN")
check("roadshow with a real ticker refused", h == true and ok == false)
h = route(R, "road", "ZZZZ")
check("free ticker goes to IPO.lua", h == false)

-- 2. a holder buys
local B = player(10, 1e8)
local c0 = B.s.cash
local ok2, m = trade(B, fid, 1000)
check("buy ok", ok2, m)
L = T.Clean(S.map[fid], fid)
local e = L.h["10"]
check("entry on the listing", e and e.q == 1000, e and e.q)
check("pool reduced", L.pool == 299000)
check("cash = -cost exactly", near(B.s.cash - c0, e.a), B.s.cash - c0)
check("mirror q", B.s.iph[fid] and B.s.iph[fid].q == 1000)
check("no pending left", next(B.s.ipt.p) == nil)
check("sentiment moved up", L.sent > T.Clean(S.map[gid], gid).sent - 1) -- moved by 3q/N
check("worth counts the holding", T.Worth(B.s) > 0)
ok2, m = trade(B, fid, 1000)
check("one trade a minute", not ok2 and m:find("One trade a minute") ~= nil, m)
clock += 61
ok2, m = trade(B, fid, 200000)
check("max 10% per player", not ok2 and m:find("10%%") ~= nil, m)
ok2, m = trade(B, fid, 60000)
check("max 5% per 24 h", not ok2 and m:find("5%%") ~= nil, m)
ok2, m = trade(F, fid, 10)
check("no self-trading", not ok2 and m:find("own company") ~= nil, m)
ok2, m = trade(B, fid, -5000)
check("can't sell more than owned", not ok2, m)
local P2 = player(11, 100)
ok2, m = trade(P2, fid, 1000)
check("needs cash", not ok2 and m:find("Need") ~= nil, m)
P2.s.cash = 1e8
P2.syncing = true
ok2, m = trade(P2, fid, 10)
check("join window refuses", not ok2 and m == T.SYNC, m)
P2.syncing = false
check("bad ids refused", not T.Trade(P2.s, P2.ctx(), S.st, "ipo:x", 10) and not T.Trade(P2.s, P2.ctx(), S.st, fid, 0 / 0))

-- save failure undoes the order
P2.saveOk = false
local cP = P2.s.cash
ok2, m = trade(P2, fid, 10)
check("save failure: refused", not ok2 and P2.s.cash == cP and next(P2.s.ipt.p) == nil and T.Clean(S.map[fid], fid).h["11"] == nil, m)
P2.saveOk = true
-- service down
S.down = true
ok2, m = trade(P2, fid, 10)
check("down: nothing happens", not ok2 and P2.s.cash == cP, m)
S.down = false

-- 3. lost answer: settled once by the sweep
S.lose = true
cP = P2.s.cash
ok2, m = trade(P2, fid, 500)
S.lose = false
check("lost answer: busy", not ok2 and m == T.BUSY, m)
check("lost answer: order kept with cash held", next(P2.s.ipt.p) ~= nil and P2.s.cash < cP)
check("lost answer: landed on the listing", T.Clean(S.map[fid], fid).h["11"].q == 500)
local savedP2 = deep(P2.saved)
sweep(P2)
e = T.Clean(S.map[fid], fid).h["11"]
check("sweep settles it", next(P2.s.ipt.p) == nil and P2.s.iph[fid].q == 500 and near(P2.s.cash - cP, e.a), P2.s.cash - cP)
local c1 = P2.s.cash
sweep(P2)
check("settled only once", P2.s.cash == c1)
check("listing write not repeated", T.Clean(S.map[fid], fid).h["11"].q == 500)
-- the saved copy (still holding the order) settles to the same result once
local P2b = player(11, 0)
P2b.s = savedP2
sweep(P2b)
check("stale save with the order settles the same", near(P2b.s.cash, c1) and P2b.s.iph[fid].q == 500, P2b.s.cash - c1)

-- 4. selling: a quick round trip loses
clock += 61
local cB = B.s.cash
ok2, m = trade(B, fid, -1000)
check("sell ok", ok2, m)
check("round trip loses", B.s.cash > cB and B.s.cash < c0, B.s.cash - c0)
check("sold all", T.Clean(S.map[fid], fid).h["10"].q == 0 and B.s.iph[fid].q == 0)
-- a rolled-back save still showing the shares can't sell them again
local B2 = player(10, 0)
B2.s = { cash = 0, iph = { [fid] = { tk = "ACME", q = 1000, avg = 25, px = 25, at = 0, d0 = 0, dq = 0, dv = 0 } } }
clock += 61
ok2, m = trade(B2, fid, -1000)
check("rollback: listing refuses the sale", not ok2 and B2.s.cash == 0, m)
sweep(B2)
check("rollback: mirror follows the listing", B2.s.iph[fid].q == 0)

-- 5. dividends: published by the founder, collected once per holder
clock += 61
ok2 = trade(B, fid, 2000)
check("rebuy", ok2)
F.s.ipo.dps = 0.5 -- the founder paid $0.50 a public share
clock += 700
sweep(F)
L = T.Clean(S.map[fid], fid)
check("dps published (capped by web's rule)", L.dps > 0 and L.dps <= 0.5, L.dps)
local dps1 = L.dps
local bSaved = deep(B.s)
cB = B.s.cash
sweep(B)
check("dividend collected", near(B.s.cash - cB, 2000 * dps1), B.s.cash - cB)
check("dividends received recorded", near(B.s.iph[fid].dv, 2000 * dps1))
cB = B.s.cash
sweep(B)
check("not collected twice", B.s.cash == cB)
local B3 = player(10, 0)
B3.s = bSaved
local c3 = B3.s.cash
sweep(B3)
check("rolled-back save can't collect again", B3.s.cash == c3, B3.s.cash - c3)
-- the founder's rolled-back dps can't lower the published one
F.s.ipo.dps = 0
clock += 700
sweep(F)
check("dps never falls", T.Clean(S.map[fid], fid).dps == dps1)
F.s.ipo.dps = 1e9
clock += 700
sweep(F)
check("dps capped", T.Clean(S.map[fid], fid).dps < 1)

-- 6. founder actions once online (routed from Go Public)
local o2 = F.s.ipo
local pub0, cF = o2.pub, F.s.cash
local h1, okB, mB = route(F, "bb", 0.01)
L = T.Clean(S.map[fid], fid)
check("buyback via the listing", h1 and okB and o2.pub == pub0 - 10000 and L.pub == pub0 - 10000, mB)
check("buyback paid", near(cF - F.s.cash, 10000 * I.BBPx(o2, clock)), cF - F.s.cash)
check("buyback: shares held by players untouched", L.pub - L.pool == sumHeld(L))
cF = F.s.cash
local h2, okS, mS = route(F, "so", 0.05)
L = T.Clean(S.map[fid], fid)
check("offering via the listing", h2 and okS and L.pub == o2.pub and F.s.cash > cF, mS)
h2, okS = route(F, "so", 0.05)
check("one offering per 7 days", h2 and not okS)
check("solo path refused once online", not I.Act(F.s, { now = clock }, "bb", 0.01))
-- halted by the developer
local D = player(99, 0)
check("non-dev can't halt", not T.Dev(B.ctx(), S.st, fid, "halt"))
D.dev = true
check("dev halts", T.Dev(D.ctx(), S.st, fid, "halt"))
clock += 61
ok2, m = trade(B, fid, 10)
check("halted: no trading", not ok2 and m:find("halted") ~= nil, m)
h1, okB, mB = route(F, "bb", 0.01)
check("halted: no buyback", h1 and not okB, mB)
sweep(F)
check("founder sees the halt", F.s.ipo.halt == true)
check("dev resumes", T.Dev(D.ctx(), S.st, fid, "halt") and T.Clean(S.map[fid], fid).st == "live")
sweep(F)

-- 7. holder caps on the listing: MAXH, and empty entries dropped after HKEEP
local maxh = T.MAXH
T.MAXH = 3
local P3 = player(12, 1e8)
ok2, m = trade(P3, fid, 10)
check("MAXH reached", not ok2 and m:find("most shareholders") ~= nil, m)
T.MAXH = maxh

-- 8. delisting: holders cashed out automatically at the buyout price
clock += 61
local cF2 = F.s.cash
local pubD = F.s.ipo.pub
h1, okB, mB = route(F, "delist")
check("delist ok", h1 and okB, mB)
L = T.Clean(S.map[fid], fid)
check("listing delisted", L.st == "delisted" and L.outPx > 0)
check("delist cost = pub x outPx", near(cF2 - F.s.cash, pubD * L.outPx, 1e-5), (cF2 - F.s.cash) / pubD)
check("company private, key kept for cleanup", F.s.ipo.st == "none" and F.s.ipt.old[fid] ~= nil)
local qB = B.s.iph[fid].q
cB = B.s.cash
clock += 61
sweep(B)
check("auto cash-out at outPx", B.s.iph[fid].q == 0 and near(B.s.cash - cB, qB * L.outPx + T.Due({ q = qB, dps = dps1 }, L)), B.s.cash - cB)
clock += 61
sweep(P2)
L = T.Clean(S.map[fid], fid)
check("everyone cashed out", L.pool == L.pub and sumHeld(L) == 0, L.pub - L.pool)
clock += T.OLDCHK + 1
sweep(F)
check("delisted listing removed", S.map[fid] == nil and S.map["tk:ACME"] == nil and next(F.s.ipt.old) == nil)
clock += 61
sweep(B)
check("empty holding dropped", B.s.iph[fid] == nil)

-- 9. developer delisting: the founder's company goes private, no charge
local cG = G.s.cash
check("dev delists", T.Dev(D.ctx(), S.st, gid, "del"))
sweep(G)
check("founder follows the dev delisting", G.s.ipo.st == "none" and G.s.cash == cG and G.s.ipo.last.tk == "BOLT")

-- 10. expired listing is published again with the saved pool
local H = founderOf(3, "HYPE")
sweep(H)
local hid = H.s.ipo.key
clock += 61
ok2 = trade(B, hid, 100)
check("buy HYPE", ok2)
sweep(H)
check("founder mirrors pool", H.s.ipo.pool == 300000 - 100 and H.s.ipo.held == 100)
S.map[hid] = nil
sweep(H)
check("republished", S.map[hid] ~= nil and T.Clean(S.map[hid], hid).pool == 299900)

-- 11. orphaned listing: holders sell at 90% of fair value; dormant: no buying
L = T.Clean(S.map[hid], hid)
check("dormant after 14 days", T.Stat(L, L.fAt + T.C.dorm) == "dormant" and T.Stat(L, L.fAt + T.C.orph) == "orphan")
check("orphan bid = 90% fair raw", near(T.Bid(L, L.fAt + T.C.orph), T.Fair(L, 0, true) * 0.9))
check("dormant: buying closed", T.Chk(L, nil, 10, L.fAt + T.C.dorm, 50) ~= "")

-- 12. share conservation under random trading (pool + held = pub, pool never negative)
local J = founderOf(4, "JOLT")
sweep(J)
local jid = J.s.ipo.key
local ps = {}
for i = 1, 6 do
	ps[i] = player(100 + i, 5e8)
end
local seed = 7
local function rnd(n)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed % n + 1
end
local okN, conserve, neg = 0, true, false
for _ = 1, 300 do
	clock += 13
	local P = ps[rnd(6)]
	local q = rnd(4000) - 2000
	S.lose = rnd(10) == 1
	local okT = trade(P, jid, q)
	S.lose = false
	okN += okT and 1 or 0
	if rnd(5) == 1 then
		sweep(P)
	end
	local l = T.Clean(S.map[jid], jid)
	if l.pool + sumHeld(l) ~= l.pub then
		conserve = false
	end
	if l.pool < 0 then
		neg = true
	end
end
for _, P in ipairs(ps) do
	sweep(P)
end
local l = T.Clean(S.map[jid], jid)
check("random trading: some trades", okN > 20, okN)
check("random trading: shares conserved", conserve and l.pool + sumHeld(l) == l.pub)
check("random trading: pool never negative", not neg)
local mirrored = true
for _, P in ipairs(ps) do
	local hq = P.s.iph and P.s.iph[jid] and P.s.iph[jid].q or 0
	local eq = l.h[tostring(P.ctx().uid)] and l.h[tostring(P.ctx().uid)].q or 0
	if hq ~= eq or next(P.s.ipt.p) ~= nil then
		mirrored = false
	end
end
check("random trading: saves match the listing, nothing pending", mirrored)

-- 13. a listing published again after it expired: holders restore their entries from their saves (shares only, capped by rq)
local K = founderOf(5, "KILO")
sweep(K)
local kid = K.s.ipo.key
local R1, R2, R3 = player(201, 1e9), player(202, 1e9), player(203, 0)
clock += 61
check("R1 buys", (trade(R1, kid, 1000)))
check("R2 buys", (trade(R2, kid, 500)))
K.s.ipo.dps = 0.4
clock += 700
sweep(K)
check("founder mirrors held", K.s.ipo.held == 1500)
local kdps = T.Clean(S.map[kid], kid).dps
check("dps published before expiry", kdps > 0, kdps)
S.map[kid] = nil -- expired
sweep(K)
L = T.Clean(S.map[kid], kid)
check("republished with rq = held shares, empty h", L and L.rq == 1500 and next(L.h) == nil and L.pool == L.pub - 1500)
check("republished keeps the dividend marker", L.dps == kdps)
local c1 = R1.s.cash
clock += 61
sweep(R1)
L = T.Clean(S.map[kid], kid)
check("R1 restored", R1.s.iph[kid].q == 1000 and L.h["201"] and L.h["201"].q == 1000 and L.rq == 500, R1.s.iph[kid].q)
check("restore moves no cash", R1.s.cash == c1, R1.s.cash - c1)
check("restore starts dividends at the republished marker", L.h["201"].dps == L.dps)
check("nothing pending after the restore", next(R1.s.ipt.p) == nil)
R2.s.iph[kid].q = 900 -- a stale save claiming more than it held: capped by what is left of rq
sweep(R2)
L = T.Clean(S.map[kid], kid)
check("restore capped by rq", R2.s.iph[kid].q == 500 and L.h["202"].q == 500 and L.rq == 0, R2.s.iph[kid].q)
R3.s.iph = { [kid] = { tk = "KILO", q = 100, avg = 0, px = 0, at = 0, d0 = 0, dq = 0, dv = 0, ct = 0, tt = 0 } }
local log3 = sweep(R3)
L = T.Clean(S.map[kid], kid)
check("no rq left: the save follows the listing", R3.s.iph[kid].q == 0 and L.h["203"] == nil and R3.s.cash == 0, #log3)
check("restored shares conserved", L.pool + sumHeld(L) == L.pub)
local c2 = R1.s.cash
clock += 61
sweep(R1)
check("restored entry: nothing paid twice", R1.s.cash == c2, R1.s.cash - c2)
check("restored holder can sell", (trade(R1, kid, -1000)) and R1.s.iph[kid].q == 0 and R1.s.cash > c2)
L = T.Clean(S.map[kid], kid)
check("pool back after the restored sale", L.pool + sumHeld(L) == L.pub)
-- a restore refused because the listing is full (MAXH) keeps the saved shares and is retried later (throttled)
do
	local maxh = T.MAXH
	local L4 = T.Clean(S.map[kid], kid)
	local rq0 = L4.rq
	L4.rq = 50 -- shares still to restore
	S.map[kid] = L4
	local n = 0
	for _ in pairs(L4.h) do
		n += 1
	end
	T.MAXH = n -- the listing is full
	local R4 = player(204, 0)
	R4.s.iph = { [kid] = { tk = "KILO", q = 40, avg = 0, px = 0, at = 0, d0 = 0, dq = 0, dv = 0, ct = 0, tt = 0 } }
	sweep(R4)
	L4 = T.Clean(S.map[kid], kid)
	check("MAXH refusal keeps the saved shares", R4.s.iph[kid].q == 40 and L4.h["204"] == nil and L4.rq == 50, R4.s.iph[kid].q)
	check("MAXH refusal: nothing pending", next(R4.s.ipt.p) == nil)
	T.MAXH = maxh
	clock += 60
	sweep(R4)
	L4 = T.Clean(S.map[kid], kid)
	check("restore retry throttled", R4.s.iph[kid].q == 40 and L4.h["204"] == nil)
	clock += T.RSTGAP
	sweep(R4)
	L4 = T.Clean(S.map[kid], kid)
	check("restore retried once there is room", R4.s.iph[kid].q == 40 and L4.h["204"] and L4.h["204"].q == 40 and L4.rq == 10, R4.s.iph[kid].q)
	check("restore retry clears the throttle", R4.s.iph[kid].rt == nil)
	-- put the listing back as the following checks expect it
	L4.h["204"] = nil
	L4.rq = rq0
	S.map[kid] = L4
end
-- rst on a listing that already holds my entry is a no-op (lost-answer resend)
do
	local l2 = T.Clean(S.map[kid], kid)
	local rq0 = l2.rq
	l2.rq = 10
	local okA = T._apply(l2, 202, { k = "rst", id = "x", q = 10 }, clock)
	check("rst with an entry already there: no change", okA and l2.rq == 10 and l2.h["202"].q == 500)
	l2.rq = rq0
end

-- 14. dividend collection is saved before it is sent
K.s.ipo.dps = 0.8
clock += 700
sweep(K)
L = T.Clean(S.map[kid], kid)
check("dps raised", L.dps > T.Clean(S.map[kid], kid).h["202"].dps)
local due2 = T.Due(L.h["202"], L)
c2 = R2.s.cash
R2.saveOk = false
sweep(R2)
check("save failed: nothing collected, nothing pending", R2.s.cash == c2 and next(R2.s.ipt.p) == nil and T.Clean(S.map[kid], kid).h["202"].dps < L.dps)
R2.saveOk = true
clock += T.COL + 1
local sv0 = R2.saves
S.lose = true
sweep(R2)
S.lose = false
check("collection saved as pending before it was sent", R2.saves == sv0 + 1 and R2.saved.ipt.p[kid] and R2.saved.ipt.p[kid].k == "col")
check("answer lost: cash not credited yet", R2.s.cash == c2 and R2.s.ipt.p[kid] ~= nil)
-- the server crashes: the player comes back with the saved copy, and the next sweep settles the collection once
local R2b = player(202, 0)
R2b.s = deep(R2.saved)
local cb = R2b.s.cash
clock += 61
sweep(R2b)
check("crash after the listing paid: collected from the saved order", near(R2b.s.cash - cb, due2) and next(R2b.s.ipt.p) == nil, R2b.s.cash - cb)
cb = R2b.s.cash
clock += T.COL + 1
sweep(R2b)
check("collected once", R2b.s.cash == cb)

-- 15. Rename runs under the busy lock (a sweep publishing the listing yields with the ticker in hand)
local Q = founderOf(6, "QUUX")
local rOk, rMsg
S.hook = function()
	rOk, rMsg = T.Rename(Q.s, Q.ctx(), "ZEST")
end
sweep(Q)
check("rename refused while a sweep runs", rOk == false and rMsg == "One moment…" and Q.s.ipo.tk == "QUUX", rMsg)

-- 16. the board keeps listings held by players here past the top 200
refresh()
do
	local b0 = T.BOARD
	T.BOARD = 1
	local all = T.Board(cache, clock)
	local small
	for id in pairs(cache) do
		if id ~= all[1].id then
			small = id
		end
	end
	local kept = T.Board(cache, clock, { [small] = true })
	local has = false
	for _, x in ipairs(kept) do
		has = has or x.id == small
	end
	check("board cut to BOARD", #all == 1)
	check("held listing kept off the top", has and #kept == 2)
	T.BOARD = b0
end

-- 17. republish uses the mirrored held count; rq left HKEEP after the republish goes back to the pool, so a stale save from
-- before an empty entry was dropped can't restore shares the holder sold
do
	local G = founderOf(7, "GOLF")
	sweep(G)
	local gid = G.s.ipo.key
	local H1, H2 = player(301, 1e9), player(302, 1e9)
	clock += 61
	check("H1 buys", (trade(H1, gid, 800)))
	check("H2 buys", (trade(H2, gid, 400)))
	clock += 700
	sweep(G)
	check("founder mirrors held 1200", G.s.ipo.held == 1200)
	G.s.ipo.pool = G.s.ipo.pub -- a stale o.pool must not decide rq
	S.map[gid] = nil -- expired
	sweep(G)
	local Lg = T.Clean(S.map[gid], gid)
	check("rq from pub - held, not the stale o.pool", Lg and Lg.rq == 1200 and Lg.pool == Lg.pub - 1200 and Lg.ra == clock, Lg and Lg.rq)
	local stale1 = deep(H1.s) -- H1's save before it restores and sells
	clock += 61
	sweep(H1)
	check("H1 restored", H1.s.iph[gid].q == 800)
	clock += 61
	check("H1 sells everything", (trade(H1, gid, -800)) and H1.s.iph[gid].q == 0)
	-- just before HKEEP: rq still there for H2, H1's empty entry still on the listing (a stale save is refused by it)
	clock = T.Clean(S.map[gid], gid).ra + T.HKEEP - 10
	local H1b = player(301, 0)
	H1b.s = deep(stale1)
	sweep(H1b)
	Lg = T.Clean(S.map[gid], gid)
	check("stale save before HKEEP: the empty entry wins", H1b.s.iph[gid].q == 0 and Lg.h["301"].q == 0 and Lg.rq == 400, H1b.s.iph[gid].q)
	clock += 10 -- HKEEP after the republish
	-- the founder's next write returns what is left of rq to the pool; the next order (another player's buy) drops H1's empty entry
	sweep(G)
	Lg = T.Clean(S.map[gid], gid)
	check("founder write: rq back to the pool after HKEEP", Lg.rq == 0 and Lg.pool + sumHeld(Lg) == Lg.pub, Lg.rq)
	local H3 = player(303, 1e9)
	clock += 200 -- HKEEP after H1's last order (its sale)
	local okH3, mH3 = trade(H3, gid, 10)
	check("H3 buys", okH3, mH3)
	Lg = T.Clean(S.map[gid], gid)
	check("empty entry dropped", Lg.rq == 0 and Lg.h["301"] == nil and Lg.pool + sumHeld(Lg) == Lg.pub, Lg.rq)
	local H1c = player(301, 0)
	H1c.s = deep(stale1)
	clock += 61
	local logc = sweep(H1c)
	Lg = T.Clean(S.map[gid], gid)
	check("stale save after the drop restores nothing", H1c.s.iph[gid].q == 0 and Lg.h["301"] == nil and H1c.s.cash == stale1.cash, #logc)
	local cH2 = H2.s.cash
	local logH2 = sweep(H2)
	Lg = T.Clean(S.map[gid], gid)
	check("late holder: nothing restored", H2.s.iph[gid].q == 0 and Lg.h["302"] == nil and H2.s.cash == cH2, H2.s.iph[gid].q)
	local told = false
	for _, m in ipairs(logH2 or {}) do
		told = told or (m:find("GOLF", 1, true) ~= nil and m:find("400", 1, true) ~= nil and m:find("went back to the pool", 1, true) ~= nil)
	end
	check("late holder told the shares went back to the pool", told, logH2 and logH2[1])
	check("late holder told once", #(sweep(H2) or {}) == 0)
	check("shares conserved", Lg.pool + sumHeld(Lg) == Lg.pub)
	-- rqEnd on its own; a listing republished before ra existed counts from at
	local l3 = T.Clean({ tk = "OLDR", N = 1e6, pub = 1000, pool = 600, rq = 400, at = 100, h = {} }, "ipo:9-x")
	check("old listing: ra from at", l3.ra == 100)
	T._rqEnd(l3, 100 + T.HKEEP - 1)
	check("rq kept before HKEEP", l3.rq == 400 and l3.pool == 600)
	T._rqEnd(l3, 100 + T.HKEEP)
	check("rq ends at HKEEP", l3.rq == 0 and l3.pool == 1000)
	local okR, whyR = T._apply(l3, 9, { k = "rst", id = "y", q = 10 }, 100 + T.HKEEP)
	check("rst after the end refused with NORST", okR == false and whyR == T.NORST)
end

-- market mood (web ipoMood 13923): 1 + 0.3 x clamp(avg stock move vs open, +-10%); coins are ignored
do
	local A = { { s = "AA", t = "s" }, { s = "BB", t = "s" }, { s = "CC", t = "c" } }
	check("mood flat market = 1", T.Mood({ AA = 100, BB = 50, CC = 9 }, { AA = 100, BB = 50, CC = 3 }, A) == 1)
	check("mood +4% avg", math.abs(T.Mood({ AA = 106, BB = 51 }, { AA = 100, BB = 50 }, A) - (1 + 0.3 * 0.04)) < 1e-9)
	check("mood capped at +10%", math.abs(T.Mood({ AA = 200, BB = 100 }, { AA = 100, BB = 50 }, A) - 1.03) < 1e-9)
	check("mood floored at -10%", math.abs(T.Mood({ AA = 10, BB = 5 }, { AA = 100, BB = 50 }, A) - 0.97) < 1e-9)
	check("mood with no open prices = 1", T.Mood({ AA = 10 }, {}, A) == 1)
	check("MoodNow outside Roblox = 1", T.MoodNow(5) == 1)
end


-- wave 17: sector mix (web ipoMx / ipoM mx) and the per-device price history (web ipoMirror / IPO.hist)
do
	check("mx: no businesses = 1", I.MxOf({}) == 1)
	check("mx: retail only = 0.85", math.abs(I.MxOf({ { k = "cart", p = 100 }, { k = "rest", p = 300 } }) - 0.85) < 1e-12)
	check("mx: airline 1.25, transport 1.1", math.abs(I.MxOf({ { k = "airline", p = 100 }, { k = "rail", p = 100 } }) - 1.175) < 1e-12)
	check("mx: losses ignored", I.MxOf({ { k = "airport", p = 100 }, { k = "cart", p = -500 } }) == 1.25)
	local base = { tk = "ABC", N = 1e6, E = 1000, E72 = 1000, bk = 0 }
	local hi = table.clone(base)
	hi.mx = 1.25
	check("ipoM x mx", math.abs(I.M(hi) / I.M(base) - 1.25) < 1e-12)
	local c = T.Clean({ tk = "ABC", N = 1e6, mx = 9 }, "ipo:1-x")
	check("Clean caps mx at 1.3", c and c.mx == 1.3)
	local c2 = T.Clean({ tk = "ABC", N = 1e6 }, "ipo:1-x")
	check("old listing: mx 1", c2 and c2.mx == 1)
	local x = T.Clean({ tk = "ABC", N = 1e6, pub = 1e5, pool = 1e5, E = 5000, E72 = 5000, bk = 1e6, fAt = 1.8e9, sent = 1, sentAt = 1.8e9 }, "ipo:1-x")
	local H = {}
	local p = T.Hist(H, "a", x, 1.8e9)
	check("hist: 30 back-filled + now", #p == 31)
	T.Hist(H, "a", x, 1.8e9 + 10)
	check("hist: no point under 25 s", #H.a.p == 31)
	for k = 1, 100 do
		T.Hist(H, "a", x, 1.8e9 + k * 30)
	end
	check("hist: capped at 90", #H.a.p == 90)
end

print(("test_ipotrade: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

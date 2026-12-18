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

print(("test_ipotrade: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

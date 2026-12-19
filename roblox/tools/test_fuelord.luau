-- Stub tests for Shared/FuelOrd.lua (web foOrder / foFill / foCancel / foSettle order flow) and the escrow-lot migration in
-- Shared/PMarket.lua. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_fuelord.luau
local FO = require("../src/shared/FuelOrd")
local M = require("../src/shared/PMarket")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1; print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local function deep(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in pairs(v) do t[k] = deep(x) end
	return t
end
local clock = 1e6
local B = { books = {}, ads = {}, down = false, lose = false }
local st = {
	bget = function(u) if B.down then return false end return true, deep(B.books[u]) end,
	bupd = function(u, fn)
		if B.down then return false end
		local v = fn(deep(B.books[u]))
		if v == nil then return true, nil end
		B.books[u] = deep(v)
		if B.lose then return false end
		return true, deep(v)
	end,
	put = function(u, r) B.ads[u] = deep(r); return true end,
	list = function() local o = {} for _, r in pairs(B.ads) do table.insert(o, deep(r)) end return true, o end,
}
local guid = 0
local function player(uid, cash, rigs, fuel)
	local P = { s = { cash = cash }, wh = { [1] = {} }, nrig = rigs or 0, rig = fuel or 0, saves = 0, saveOk = true }
	P.ctx = function()
		return {
			uid = uid, name = "P" .. uid, now = clock, syncing = false,
			id = function() guid += 1; return uid .. "-g" .. guid end,
			save = function() if P.saveOk then P.saves += 1 end return P.saveOk end,
			city = function(c) return ({ [1] = { name = "London" }, [2] = { name = "Paris" } })[c] end,
			hasWh = function(c) return P.wh[c] ~= nil end,
			toWh = function(c, g, q) P.wh[c] = P.wh[c] or {}; P.wh[c][g] = (P.wh[c][g] or 0) + q end,
			rigs = function() return P.nrig end,
			rigFuel = function() return P.rig end,
			rigTake = function(q) P.rig -= q end,
			fuelPx = function() return 45 end,
		}
	end
	return P
end
local function sweep(P) return FO.Sweep(P.s, P.ctx(), st) end
local function board(u)
	for _, r in ipairs(FO.Board(select(2, st.list()), clock)) do if r.uid == u then return r end end
end
local function act(P, ...) return FO.Act(P.s, P.ctx(), st, board, ...) end

local S1, BY = player(1, 0, 2, 10000), player(2, 1e6)
sweep(S1)
local ad = board(1)
check("advert: rig fuel and price", ad and ad.fuel == 10000 and ad.px == 45, ad and ad.px)
check("ask set", (act(S1, "fa", 1.1)) and not act(S1, "fa", 1.07))
sweep(S1)
check("advert at 110%", board(1).px == 49.5, board(1).px)
-- order checks (server board, never client numbers)
check("order: no seller", not act(BY, "fo", 99, 100, 1))
check("order: own fuel", not act(S1, "fo", 1, 100, 1))
check("order: under 100", not act(BY, "fo", 1, 99, 1))
check("order: NaN", not act(BY, "fo", 1, 0 / 0, 1))
check("order: no depot", not act(BY, "fo", 1, 100, 2))
check("order: over advert", not act(BY, "fo", 1, 10001, 1))
local ok, msg = act(BY, "fo", 1, 1000, 1)
check("order ok", ok, msg)
check("paid up front round(q*px)", BY.s.cash == 1e6 - 49500, BY.s.cash)
local id = next(BY.s.fx.ord)
check("in seller book open", B.books[1].o[id].st == "open")
-- cap 5
for i = 1, 4 do act(BY, "fo", 1, 100, 1) end
check("5 open", FO.Count(BY.s.fx.ord) == 5)
local okC, msgC = act(BY, "fo", 1, 100, 1)
check("cap 5: 6th refused", not okC and tostring(msgC):find("5") ~= nil, msgC)
local cash5 = BY.s.cash
-- seller sees inbox
sweep(S1)
check("inbox 5", #S1.s.fx.inb == 5)
-- fill
local okF = act(S1, "ff", id)
check("fill ok, paid, fuel off rigs", okF and S1.s.cash == 49500 and S1.rig == 9000, S1.s.cash)
check("fill twice refused", not act(S1, "ff", id) and S1.s.cash == 49500)
check("decline after fill refused", not act(S1, "fd", id))
-- buyer cancel after fill refused
check("cancel filled refused", not act(BY, "fc", id))
-- settle once (two sweeps, and a second server copy of the same answer)
sweep(BY)
check("settled: fuel in depot", BY.wh[1].fuel == 1000 and BY.s.fx.ord[id] == nil, BY.wh[1].fuel)
check("book done", B.books[1].o[id].st == "done")
sweep(BY)
check("settle once", BY.wh[1].fuel == 1000)
-- a stale save copy still holding the entry: done pays nothing
BY.s.fx.ord[id] = { to = 1, tn = "P1", q = 1000, px = 49.5, c = 1, cost = 49500, at = clock }
sweep(BY)
check("stale copy: no double fuel", BY.wh[1].fuel == 1000 and BY.s.fx.ord[id] == nil)
-- decline -> refund once
local id2 = next(BY.s.fx.ord)
check("decline ok", (act(S1, "fd", id2)))
local c0 = BY.s.cash
sweep(BY)
check("decline refunded", BY.s.cash == c0 + 4950, BY.s.cash - c0)
sweep(BY)
check("decline refund once", BY.s.cash == c0 + 4950)
-- seller rig short
local id3 = next(BY.s.fx.ord)
S1.rig = 50
check("fill: not enough fuel", not act(S1, "ff", id3) and B.books[1].o[id3].st == "open")
S1.rig = 9000
-- buyer cancel open
local c1 = BY.s.cash
check("cancel ok", (act(BY, "fc", id3)) and BY.s.cash == c1 + 4950)
check("fill after cancel refused", not act(S1, "ff", id3))
sweep(BY)
check("cancel refund once", BY.s.cash == c1 + 4950)
-- lost write: order never reached the book -> voided then refunded once; seller can't fill a void
B.down = true
local okL = act(BY, "fo", 1, 200, 1)
B.down = false
local lid
for k, e in pairs(BY.s.fx.ord) do if e.lost then lid = k end end
check("lost order kept pending", not okL and lid ~= nil)
local c2 = BY.s.cash
sweep(BY)
check("lost: refunded", BY.s.cash == c2 + 9900 and BY.s.fx.ord[lid] == nil, BY.s.cash - c2)
check("lost: tombstone", B.books[1].o[lid].st == "void" and not act(S1, "ff", lid))
sweep(BY)
check("lost: once", BY.s.cash == c2 + 9900)
-- write landed but answer lost: becomes a normal order, no refund
B.lose = true
act(BY, "fo", 1, 300, 1)
B.lose = false
local wid
for k, e in pairs(BY.s.fx.ord) do if e.lost then wid = k end end
local c3 = BY.s.cash
sweep(BY)
check("landed: no refund, now open", wid and BY.s.cash == c3 and BY.s.fx.ord[wid] and not BY.s.fx.ord[wid].lost)
-- save failure while settling: undone, retried
act(S1, "fd", wid)
BY.saveOk = false
local c4 = BY.s.cash
sweep(BY)
check("save fail: undone", BY.s.cash == c4 and BY.s.fx.ord[wid] ~= nil)
BY.saveOk = true
sweep(BY)
check("save ok: refunded once", BY.s.cash == c4 + 14850, BY.s.cash - c4)
-- client cannot pick price: px comes from the board
check("price from board", B.books[1].o[id].px == 49.5)

-- fix 1: rig fuel taken BEFORE the yielding book write; put back if the write fails / loses; never created
do
	local S9, B9 = player(91, 0, 1, 5000), player(92, 1e6)
	sweep(S9)
	local okO = FO.Act(B9.s, B9.ctx(), st, board, "fo", 91, 1000, 1)
	local oid = next(B9.s.fx.ord)
	check("f1 order", okO and oid)
	-- rigs drained during the yield (another action): the fuel was already reserved, so nothing goes negative
	local real = st.bupd
	local seen
	st.bupd = function(u, fn) seen = S9.rig return real(u, fn) end
	check("f1 fill ok", (act(S9, "ff", oid)))
	st.bupd = real
	check("f1 taken before write", seen == 4000 and S9.rig == 4000, seen)
	-- write fails: fuel back
	local okO2 = FO.Act(B9.s, B9.ctx(), st, board, "fo", 91, 1000, 1)
	local oid2
	for k, e in pairs(B9.s.fx.ord) do if k ~= oid then oid2 = k end end
	B.down = false
	local realG = st.bget
	st.bget = function(u) local a1, a2 = realG(u) B.down = true return a1, a2 end
	local okF = act(S9, "ff", oid2)
	st.bget = realG
	B.down = false
	check("f1 down: refused, fuel back, unpaid", okO2 and not okF and S9.rig == 4000 and S9.s.cash == 45000 and B.books[91].o[oid2].st == "open", S9.rig)
	-- answered elsewhere between the read and the write (declined by another server): fuel back
	st.bget = function(u) local a1, a2 = realG(u) B.books[91].o[oid2].st = "declined" return a1, a2 end
	local okF2 = act(S9, "ff", oid2)
	st.bget = realG
	check("f1 raced: refused, fuel back", not okF2 and S9.rig == 4000 and S9.s.cash == 45000, S9.rig)
	-- buyer gets exactly what left the rigs
	sweep(B9)
	check("f1 conserved", B9.wh[1].fuel == 1000 and S9.rig + B9.wh[1].fuel == 5000, B9.wh[1].fuel)
end
-- fix 2: only open orders count toward FO.BOOK; filled/declined entries never pruned before the buyer settles
do
	local bk = { o = {} }
	for i = 1, FO.BOOK do bk.o["x" .. i] = { by = 5, st = i % 2 == 0 and "filled" or "declined", t = clock - 400 * 86400, q = 100, px = 1 } end
	B.books[93] = bk
	B.ads[93] = { uid = 93, name = "P93", fuel = 1e6, px = 10, at = clock }
	local B3 = player(94, 1e6)
	local okO = FO.Act(B3.s, B3.ctx(), st, board, "fo", 93, 100, 1)
	check("f2 closed entries don't fill the cap", okO and FO.Count(B.books[93].o) == FO.BOOK + 1)
	check("f2 old filled entry kept", B.books[93].o.x2 and B.books[93].o.x2.st == "filled")
	local bk2 = { o = {} }
	for i = 1, FO.BOOK do bk2.o["y" .. i] = { by = 5, st = "open", t = clock, q = 100, px = 1 } end
	B.books[95] = bk2
	B.ads[95] = { uid = 95, name = "P95", fuel = 1e6, px = 10, at = clock }
	local okO2 = FO.Act(B3.s, B3.ctx(), st, board, "fo", 95, 100, 1)
	check("f2 open cap still holds", not okO2)
end
-- fix 3: one player save per sweep for every settled order; a failed save undoes the whole batch
do
	local S7, B7 = player(96, 0, 1, 1e5), player(97, 1e6)
	sweep(S7)
	for i = 1, 3 do FO.Act(B7.s, B7.ctx(), st, board, "fo", 96, 100, 1) end
	local ids = {}
	for k in pairs(B7.s.fx.ord) do table.insert(ids, k) end
	act(S7, "ff", ids[1]); act(S7, "fd", ids[2]); act(S7, "fc", ids[3]) -- fc by seller is refused; cancel it as buyer
	FO.Act(B7.s, B7.ctx(), st, board, "fc", ids[3])
	local c0, w0, dc = B7.s.cash, B7.wh[1].fuel or 0, B7.s.fx.ord[ids[2]].cost
	B7.saveOk = false
	sweep(B7)
	check("f3 batch undone", B7.s.cash == c0 and (B7.wh[1].fuel or 0) == w0 and B7.s.fx.ord[ids[1]] and B7.s.fx.ord[ids[2]], B7.s.cash - c0)
	check("f3 book not marked done", B.books[96].o[ids[1]].st == "filled" and B.books[96].o[ids[2]].st == "declined")
	B7.saveOk = true
	local n0 = B7.saves
	local log = sweep(B7)
	check("f3 one save for the batch", B7.saves == n0 + 1 and #log == 2, B7.saves - n0)
	check("f3 settled", B7.wh[1].fuel == w0 + 100 and B7.s.cash == c0 + dc and next(B7.s.fx.ord) == nil, B7.s.cash - c0)
	check("f3 book done", B.books[96].o[ids[1]].st == "done" and B.books[96].o[ids[2]].st == "done")
	sweep(B7)
	check("f3 once", B7.wh[1].fuel == w0 + 100 and B7.s.cash == c0 + dc)
end

-- MIGRATION: an old escrow fuel lot in a save is cancelled once, fuel back to the rigs
local map = { ["fu:1-old"] = { id = "fu:1-old", k = "fu", uid = 9, name = "Old", g = "fuel", q = 400, px = 45, at = 1, st = "open", sold = {} } }
local pst = {
	get = function(k) return true, deep(map[k]) end,
	update = function(k, fn) local v = fn(deep(map[k])) if v ~= nil then map[k] = deep(v) end return true, deep(v) end,
	remove = function(k) map[k] = nil return true end,
	qget = function() return true, nil end,
	qupdate = function(u, fn) fn(nil) return true end,
}
local rig = 0
local old = { cash = 0, pmk = { esc = { ["fu:1-old"] = { k = "fu", g = "fuel", q = 400, px = 45, at = 1, src = "rig" } }, buy = {}, out = {}, done = {} } }
local pctx = { uid = 9, name = "Old", now = clock, syncing = false, id = function() guid += 1 return "9-m" .. guid end, save = function() return true end,
	good = function() return { name = "Fuel" } end, city = function() return nil end,
	back = function(c, g, q, src) rig += q return "rigs" end }
check("old listing refused", not M.List(old, pctx, pst, "fu", 100, 1))
check("old buy refused", not M.Buy({ cash = 1e6 }, pctx, pst, "fu:1-old", 100, 1))
M.Sweep(old, pctx, pst, { queue = true })
check("migration: fuel back once", rig == 400, rig)
M.Sweep(old, pctx, pst, { queue = true })
M.Sweep(old, pctx, pst, { queue = true })
check("migration: still once", rig == 400 and next(old.pmk.esc) == nil, rig)
-- migration with a partial sale on the lot: sold part paid, rest back
local old2 = { cash = 0, pmk = { esc = { ["fu:2-old"] = { k = "fu", g = "fuel", q = 300, px = 45, at = 1, src = "rig" } }, buy = {}, out = {}, done = {} } }
map["fu:2-old"] = { id = "fu:2-old", k = "fu", uid = 9, name = "Old", g = "fuel", q = 100, px = 45, at = 1, st = "open", sold = { s1 = { q = 200, a = 9000, b = 5, n = "B", t = 1 } } }
rig = 0
M.Sweep(old2, pctx, pst, { queue = true })
M.Sweep(old2, pctx, pst, { queue = true })
check("migration partial: rest back once", rig == 100, rig)
check("migration partial: sale paid once", old2.cash == 9000, old2.cash)
print(("%d passed, %d failed"):format(pass, fail))

-- Stub tests for Shared/ExStock.lua (the exchange owner's stock and players' exchange accounts, web exiDo / exiTx / exiCollect /
-- exiPool / fee / MKT_LIM / prodBlock / exOnTrade), with an in-memory store standing in for DataStore "meridia_exch_v1".
-- No Roblox services or real DataStores are touched. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_exchange.luau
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
	return math.abs(a - b) <= (eps or 1e-6) * math.max(1, math.abs(b))
end

-- DataStore stub. down = every call fails; lose = the write lands but the answer is lost; runs = how often update callbacks ran
local function newStore()
	local S = { kv = {}, box = {}, down = false, lose = false, writes = 0 }
	S.st = {
		get = function(k)
			if S.down then
				return false, "down"
			end
			return true, deep(S.kv[k])
		end,
		update = function(k, fn)
			if S.down then
				return false
			end
			-- UpdateAsync may run the callback more than once: run it twice, keep the second answer
			fn(deep(S.kv[k]))
			local v = fn(deep(S.kv[k]))
			if v ~= nil then
				S.kv[k] = deep(v)
				S.writes += 1
			end
			return not S.lose
		end,
		qget = function(uid)
			if S.down then
				return false, "down"
			end
			return true, deep(S.box[uid])
		end,
		qupdate = function(uid, fn)
			if S.down then
				return false
			end
			local v = fn(deep(S.box[uid]))
			if v ~= nil then
				S.box[uid] = deep(v)
			end
			return not S.lose
		end,
	}
	return S
end
local function inv(S, sym)
	local d = S.kv.inv
	return d and d.inv and d.inv[sym] or 0
end
local function qlen(S, uid)
	return S.box[uid] and #(S.box[uid].q or {}) or 0
end

local clock, seq = 2e9, 0
local PX = {}
for _, a in ipairs(Market.ASSETS) do
	PX[a.s] = a.p0
end
local OWNER, DEV = 1, 999
local world = { owner = OWNER }
local function player(uid, cash, dev)
	local p = { uid = uid, s = { cash = cash }, saved = nil, failSave = false, saves = 0, sync = false }
	p.saved = deep(p.s)
	p.ctx = function()
		return {
			uid = uid, name = "P" .. uid, dev = dev or false, now = clock, owner = world.owner, syncing = p.sync,
			id = function()
				seq += 1
				return uid .. "-" .. seq
			end,
			save = function()
				if p.failSave then
					return false
				end
				p.saves += 1
				p.saved = deep(p.s)
				return true
			end,
			px = function(sym)
				return PX[sym]
			end,
			pxAll = PX,
		}
	end
	p.crash = function()
		p.s = deep(p.saved)
	end
	return p
end
local function owner(cash)
	local o = player(OWNER, cash)
	o.s.exch = { name = "Mark Exchange", at = 1000, mgr = 0, cap = 0, tot = 0 }
	o.saved = deep(o.s)
	return o
end
local function T(p, S, kind, sym, q)
	return E.Trade(p.s, p.ctx(), S.st, kind, sym, q)
end

-- ---------- 1. old saves without the new fields ----------
do
	local s = { cash = 5, exVia = "bogus", exb = { LUMN = 0 / 0, ZZZ = 3, MCRS = 2 }, expool = math.huge }
	E.S(s)
	check("old save: exb table kept, bad entries dropped", s.exb.MCRS == 2 and s.exb.LUMN == nil and s.exb.ZZZ == nil)
	check("old save: pool NaN/inf -> 0", s.expool == 0 and s.exbn == 0)
	check("old save: queues", type(s.exq) == "table" and type(s.exo) == "table" and type(s.exfd) == "table")
	check("old save: bad route -> public", s.exVia == "")
	local s2 = {}
	E.S(s2)
	check("empty save loads", s2.exVia == "" and next(s2.exb) == nil)
	check("public fee 1%", E.Fee(s2, OWNER, 5) == 0.01)
end

-- ---------- 2. owner stock up / move in / unstock: shares conserved, no fee ----------
do
	local S = newStore()
	local o = owner(1e9)
	local p = PX.LUMN
	local ok, msg = T(o, S, "stock", "LUMN", 100)
	check("stock up ok", ok, msg)
	check("stock up pays p*q, no fee", near(o.s.cash, 1e9 - 100 * p), o.s.cash)
	check("stock up: exchange has 100", inv(S, "LUMN") == 100)
	check("stock up saved first", o.saved.cash < 1e9)
	check("doc owner", S.kv.inv.uid == OWNER and S.kv.inv.at == 1000 and S.kv.inv.nm == "Mark Exchange")
	check("stock up message", msg:find("Stocked 100 LUMN", 1, true) ~= nil, msg)
	-- move my shares in
	o.s.mkt = { hold = { MCRS = { q = 50, avg = 400 } }, realized = 0 }
	ok, msg = T(o, S, "movein", "MCRS", 20)
	check("move in ok", ok and inv(S, "MCRS") == 20 and o.s.mkt.hold.MCRS.q == 30, msg)
	ok = T(o, S, "movein", "MCRS", 31)
	check("move in more than owned refused", not ok and inv(S, "MCRS") == 20)
	-- unstock
	ok, msg = T(o, S, "unstock", "LUMN", 40)
	check("unstock ok", ok and inv(S, "LUMN") == 60 and o.s.mkt.hold.LUMN.q == 40, msg)
	check("unstock cost basis = market price", near(o.s.mkt.hold.LUMN.avg, p))
	ok, msg = T(o, S, "unstock", "LUMN", 61)
	check("unstock more than in stock refused", not ok and msg:find("only has 60") ~= nil and inv(S, "LUMN") == 60, msg)
	check("shares conserved (100 bought = 60 in stock + 40 held)", inv(S, "LUMN") + o.s.mkt.hold.LUMN.q == 100)
	ok, msg = T(o, S, "stock", "LUMN", 1e12)
	check("stock up without cash refused", not ok and msg:find("Need") ~= nil, msg)
	ok, msg = T(o, S, "buy", "LUMN", 1)
	check("owner can't buy from own stock", not ok, msg)
	check("nothing pending", next(o.s.exq) == nil)
end

-- ---------- 3. buy through the exchange: 0.4% fee to the owner, price into the pool ----------
local S3, O3, B3
do
	local S = newStore()
	local o = owner(1e10)
	T(o, S, "stock", "LUMN", 1000)
	local b = player(2, 1e7)
	local p = PX.LUMN
	local cash0 = o.s.cash
	local ok, msg = T(b, S, "buy", "LUMN", 10)
	check("buy ok", ok, msg)
	check("buyer pays p*q*1.004", near(b.s.cash, 1e7 - p * 10 * 1.004), b.s.cash)
	check("buyer holds 10", b.s.mkt.hold.LUMN.q == 10 and near(b.s.mkt.hold.LUMN.avg, p))
	check("exchange account (exb) 10", b.s.exb.LUMN == 10)
	check("stock down to 990", inv(S, "LUMN") == 990)
	check("buy counted in the daily limit", near(b.s.mkt.bd.s.LUMN, p * 10))
	check("fill delivered, outbox empty", qlen(S, OWNER) == 1 and next(b.s.exo) == nil)
	check("account published", S.kv.acct and S.kv.acct.a["2"] and S.kv.acct.a["2"].h.LUMN == 10)
	check("owner not paid until sweep", o.s.cash == cash0)
	local log = E.Sweep(o.s, o.ctx(), S.st)
	check("owner gets the 0.4% fee", near(o.s.cash, cash0 + math.floor(p * 10 * 0.004 + 0.5)), o.s.cash - cash0)
	check("pool gets the purchase price", o.s.expool == math.floor(p * 10 + 0.5), o.s.expool)
	check("fill log", #log == 1 and log[1]:find("P2 traded 10 LUMN on your exchange") ~= nil, log[1])
	check("inbox emptied + tombstoned", qlen(S, OWNER) == 0 and S.box[OWNER].done[b.s.mkt and "2-" .. seq or ""] ~= nil)
	local c1 = o.s.cash
	E.Sweep(o.s, o.ctx(), S.st)
	check("second sweep pays nothing", o.s.cash == c1)
	ok, msg = T(b, S, "buy", "LUMN", 2000)
	check("buy more than in stock refused (and refunded)", not ok and msg:find("only has 990") ~= nil and b.s.mkt.hold.LUMN.q == 10, msg)
	check("refused buy refunds cash", near(b.s.cash, 1e7 - p * 10 * 1.004))
	ok, msg = T(b, S, "buy", "MCRS", 1)
	check("buy of an asset not in stock refused", not ok and msg:find("only has 0") ~= nil, msg)
	ok, msg = T(b, S, "stock", "LUMN", 1)
	check("non-owner can't stock up", not ok, msg)
	S3, O3, B3 = S, o, b
end

-- ---------- 4. sell back: only own exchange holdings; pool pays out, game adds the 50% bonus ----------
do
	local S, o, b = S3, O3, B3
	local p = PX.LUMN
	b.s.mkt.hold.MCRS = { q = 5, avg = 400 } -- bought on the game market earlier
	local ok, msg = T(b, S, "sell", "MCRS", 1)
	check("game-market shares can't be sold to the exchange", not ok and msg:find("only sell the exchange shares") ~= nil, msg)
	b.s.mkt.hold.LUMN.q = 15 -- 5 more from elsewhere
	ok, msg = T(b, S, "sell", "LUMN", 11)
	check("sell more than the exchange account refused", not ok and msg:find("only sell back the 10 LUMN") ~= nil, msg)
	local cash0, pool0, fee0 = b.s.cash, o.s.expool, o.s.cash
	ok, msg = T(b, S, "sell", "LUMN", 4)
	check("sell back ok", ok, msg)
	check("seller paid p*q*0.996", near(b.s.cash, cash0 + p * 4 * 0.996))
	check("exchange account down to 6", b.s.exb.LUMN == 6 and b.s.mkt.hold.LUMN.q == 11)
	check("stock back up to 994", inv(S, "LUMN") == 994)
	E.Sweep(o.s, o.ctx(), S.st)
	local pr = math.floor(p * 4 + 0.5)
	check("pool pays out the sale and gets the 50% bonus", o.s.expool == pool0 - pr + math.floor(pr * 0.5 + 0.5), o.s.expool)
	check("bonus total", o.s.exbn == math.floor(pr * 0.5 + 0.5))
	check("owner gets the 0.4% fee on the sale too", o.s.cash == fee0 + math.floor(p * 4 * 0.004 + 0.5))
	ok = T(b, S, "sell", "LUMN", 0 / 0)
	check("NaN amount refused", not ok)
	ok = T(b, S, "sell", "LUMN", math.huge)
	check("inf amount refused", not ok)
	ok = T(b, S, "sell", "LUMN", -3)
	check("negative amount refused", not ok and b.s.exb.LUMN == 6)
	ok = T(b, S, "buy", "NOPE", 1)
	check("unknown asset refused", not ok)
end

-- ---------- 5. pool short or negative: sellers are still paid; withdraw / deposit ----------
do
	local S = newStore()
	local o = owner(1e10)
	T(o, S, "stock", "MCRS", 100)
	local b = player(3, 1e8)
	T(b, S, "buy", "MCRS", 50)
	E.Sweep(o.s, o.ctx(), S.st)
	local ok, msg = E.Pool(o.s, o.ctx(), "wd", o.s.expool) -- owner empties the pool
	check("withdraw whole pool", ok and o.s.expool == 0, msg)
	ok, msg = E.Pool(o.s, o.ctx(), "wd", 1)
	check("withdraw from empty pool refused", not ok and msg:find("only hold") ~= nil, msg)
	PX.MCRS = 800 -- the price rises; the pool is short
	local c0 = b.s.cash
	ok, msg = T(b, S, "sell", "MCRS", 50)
	check("seller paid in full while pool is empty", ok and near(b.s.cash, c0 + 800 * 50 * 0.996), msg)
	E.Sweep(o.s, o.ctx(), S.st)
	check("pool goes negative (minus sale, plus 50% bonus)", o.s.expool == -40000 + 20000, o.s.expool)
	ok = E.Pool(o.s, o.ctx(), "dep", 30000)
	check("deposit tops up", ok and o.s.expool == 10000)
	ok = E.Pool(o.s, o.ctx(), "dep", 1e15)
	check("deposit more than cash refused", not ok)
	ok = E.Pool(o.s, o.ctx(), "dep", 0 / 0)
	check("NaN deposit refused", not ok and o.s.expool == 10000)
	ok = E.Pool(b.s, b.ctx(), "wd", 1)
	check("non-owner pool refused", not ok)
	PX.MCRS = Market.ByS.MCRS.p0
end

-- ---------- 6. buy limits (MKT_LIM) and the per-trade cap; dev exempt ----------
do
	local S = newStore()
	local o = owner(1e15)
	PX.SKYW = 50
	T(o, S, "stock", "SKYW", 1e9)
	local b = player(4, 1e13)
	local ok, msg = T(b, S, "buy", "SKYW", 3e7) -- $1.5B: over the $1B a day
	check("daily limit shrinks the buy", ok and b.s.mkt.hold.SKYW.q == 2e7 and msg:find("per day") ~= nil, msg)
	ok, msg = T(b, S, "buy", "SKYW", 1)
	check("daily limit reached", not ok and msg:find("per day") ~= nil, msg)
	b.s.mkt.bd = nil -- next day
	b.s.mkt.hold.SKYW.q = 9.9e7 -- $4.95B held
	ok, msg = T(b, S, "buy", "SKYW", 1e7)
	check("5B per company caps the buy", ok and b.s.mkt.hold.SKYW.q == 1e8, msg)
	b.s.mkt.bd = nil
	b.s.mkt.hold.MCRS = { q = 1e9 / 480 * 40, avg = 1 } -- ~$40B elsewhere
	ok, msg = T(b, S, "buy", "SKYW", 1)
	check("20B total cap", not ok and msg:find("20B") ~= nil, msg)
	local d = player(DEV, 1e15, true)
	ok, msg = T(d, S, "buy", "SKYW", 1e8)
	check("dev exempt from the limits", ok and d.s.mkt.hold.SKYW.q == 1e8, msg)
	PX.SKYW = 1e6
	local c = player(5, 1e15)
	ok, msg = T(c, S, "buy", "SKYW", 1e6) -- $1T in one trade
	check("800B per-trade cap", not ok and msg:find("Trade limit") ~= nil, msg)
	PX.SKYW = Market.ByS.SKYW.p0
end

-- ---------- 7. cross-server: lost answers, outages, retries, crashes, double delivery ----------
do
	local S = newStore()
	local o = owner(1e10)
	T(o, S, "stock", "LUMN", 100)
	local b = player(6, 1e8)
	-- the write lands, the answer is lost
	S.lose = true
	local ok, msg = T(b, S, "buy", "LUMN", 10)
	S.lose = false
	check("lost answer: trade kept open", ok and next(b.s.exq) ~= nil and msg:find("on its way") ~= nil, msg)
	check("lost answer: stock already down", inv(S, "LUMN") == 90)
	check("lost answer: shares not given yet", not (b.s.mkt and b.s.mkt.hold and b.s.mkt.hold.LUMN))
	local log = E.Sweep(b.s, b.ctx(), S.st)
	check("retry settles it once (dup)", inv(S, "LUMN") == 90 and b.s.mkt.hold.LUMN.q == 10 and next(b.s.exq) == nil, inv(S, "LUMN"))
	check("retry log", #log >= 1 and log[1]:find("Bought 10 LUMN") ~= nil, log[1])
	check("fill delivered after retry", qlen(S, OWNER) == 1)
	-- outage: open trade blocks new trades until settled
	S.down = true
	ok = T(b, S, "buy", "LUMN", 5)
	check("outage: trade open, cash taken", ok and next(b.s.exq) ~= nil)
	ok, msg = T(b, S, "buy", "LUMN", 1)
	check("outage: new trade waits for the open one", not ok and msg:find("still going through") ~= nil, msg)
	S.down = false
	ok, msg = T(b, S, "buy", "LUMN", 1)
	check("after outage: open trade settled, new one runs", ok and b.s.mkt.hold.LUMN.q == 16 and inv(S, "LUMN") == 84, msg)
	-- crash after the stock write and delivery, before the give was saved
	b.failSave = false
	local saved0 = deep(b.s)
	S.lose = true
	T(b, S, "sell", "LUMN", 6) -- pending; saved with shares taken
	S.lose = false
	b.crash()
	check("crash: open sell survived in the save", next(b.s.exq) ~= nil and b.s.exb.LUMN == 10)
	E.Sweep(b.s, b.ctx(), S.st)
	E.Sweep(b.s, b.ctx(), S.st)
	check("crash: sell settled once", inv(S, "LUMN") == 90 and b.s.exb.LUMN == 10 and near(b.s.cash, saved0.cash + PX.LUMN * 6 * 0.996))
	-- the same fill delivered twice is kept once; owner credits once even after a crash before tombstoning
	local e = { id = "dupe-1", to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock }
	E.Deliver(S.st, e)
	E.Deliver(S.st, e)
	check("double delivery kept once (4 fills + 1)", qlen(S, OWNER) == 5, qlen(S, OWNER))
	local c0, p0 = o.s.cash, o.s.expool
	E.Sweep(o.s, o.ctx(), S.st)
	check("owner credited the 5 fills", o.s.expool > p0 and qlen(S, OWNER) == 0)
	E.Deliver(S.st, e)
	local c1 = o.s.cash
	E.Sweep(o.s, o.ctx(), S.st)
	check("tombstoned fill not paid twice", o.s.cash == c1 and qlen(S, OWNER) == 0)
	-- the owner's save fails: fills stay in the inbox, nothing is lost or doubled
	E.Deliver(S.st, { id = "f-2", to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	o.failSave = true
	local saved = deep(o.saved)
	E.Sweep(o.s, o.ctx(), S.st)
	check("failed owner save: entry stays in the inbox", qlen(S, OWNER) == 1)
	o.failSave = false
	o.crash()
	check("crash back to last save", o.s.cash == saved.cash)
	E.Sweep(o.s, o.ctx(), S.st)
	check("retried: paid once", o.s.cash == saved.cash + 1 and qlen(S, OWNER) == 0, o.s.cash - saved.cash)
	-- a forged fill: fee can't exceed 0.4% of the price, wrong recipient pays nothing
	local c2, pool2 = o.s.cash, o.s.expool
	E.Deliver(S.st, { id = "forge", to = OWNER, by = 6, s = "LUMN", q = 1, amt = 1e12, pr = 100, t = clock })
	E.Deliver(S.st, { id = "nan", to = OWNER, by = 6, s = "LUMN", q = 1, amt = 0 / 0, pr = math.huge, t = clock })
	E.Sweep(o.s, o.ctx(), S.st)
	check("fee capped at 0.4% of the price", o.s.cash == c2 + 1, o.s.cash - c2)
	check("NaN / inf fill harmless", E.finite(o.s.expool) and E.finite(o.s.cash) and o.s.expool <= pool2 + 100 + 1e15)
	-- save failure undoes the trade, nothing touches the stock
	local before = inv(S, "LUMN")
	b.failSave = true
	local cb = b.s.cash
	ok, msg = T(b, S, "buy", "LUMN", 1)
	b.failSave = false
	check("save failure: refused and undone", not ok and b.s.cash == cb and inv(S, "LUMN") == before and next(b.s.exq) == nil, msg)
	-- the join window
	b.sync = true
	ok, msg = T(b, S, "buy", "LUMN", 1)
	b.sync = false
	check("join window refused", not ok and msg == E.SYNC)
end

-- ---------- 8. owner change, stale owners, expired trades ----------
do
	local S = newStore()
	local o = owner(1e10)
	T(o, S, "stock", "LUMN", 100)
	-- a new owner (newer exchange) takes over: their stock starts empty
	local n = player(7, 1e10)
	n.s.exch = { name = "New Exchange", at = 5000, mgr = 0, cap = 0, tot = 0 }
	world.owner = 7
	local ok, msg = T(n, S, "stock", "MCRS", 10)
	check("new owner resets the stock", ok and S.kv.inv.uid == 7 and inv(S, "LUMN") == 0 and inv(S, "MCRS") == 10, msg)
	-- the old owner on a stale server still thinks they own it
	world.owner = OWNER
	local c0 = o.s.cash
	ok, msg = T(o, S, "stock", "LUMN", 5)
	check("stale old owner refused and refunded", not ok and msg:find("changed hands") ~= nil and o.s.cash == c0, msg)
	-- a buyer on that stale server
	local b = player(8, 1e8)
	ok, msg = T(b, S, "buy", "MCRS", 1)
	check("stale buyer refused", not ok and msg:find("changed hands") ~= nil and b.s.cash == 1e8, msg)
	world.owner = 7
	ok = T(b, S, "buy", "MCRS", 1)
	check("buyer with the right owner ok", ok and inv(S, "MCRS") == 9)
	-- fills go to the owner who owned the exchange at the trade
	check("fill went to the new owner", qlen(S, 7) == 1 and qlen(S, OWNER) == 0)
	-- an old owner with no exchange any more does not collect
	E.Deliver(S.st, { id = "old", to = OWNER, by = 8, s = "MCRS", q = 1, amt = 1, pr = 480, t = clock })
	o.s.exch = nil
	world.owner = 7
	local oc = o.s.cash
	E.Sweep(o.s, o.ctx(), S.st)
	check("ex-owner leaves fills in the inbox", o.s.cash == oc and qlen(S, OWNER) == 1)
	-- an open trade older than the ledger remembers is settled without touching the stock
	local d = E.Norm(S.kv.inv)
	d.cut = clock
	S.kv.inv = d
	local x = player(9, 1e6)
	local op = { id = "9-old", k = "buy", s = "MCRS", q = 1, p = 480, c = 482, o = 7, by = 9, t = clock - 100 }
	x.s.cash -= op.c
	E.S(x.s)
	x.s.exq[op.id] = op
	local before = inv(S, "MCRS")
	E.Sweep(x.s, x.ctx(), S.st)
	check("expired open buy refunded, stock untouched", x.s.cash == 1e6 and inv(S, "MCRS") == before and next(x.s.exq) == nil)
	world.owner = OWNER
end

-- ---------- 9. game market closed to players, trade routing and commissions ----------
do
	local o = owner(1e9)
	local b = player(10, 1e9)
	E.S(b.s)
	check("player blocked on the game market", E.PubBlock(b.s, OWNER, 10, false, "LUMN") ~= nil)
	check("owner allowed", E.PubBlock(o.s, OWNER, OWNER, false, "LUMN") == nil)
	check("dev allowed", E.PubBlock(b.s, OWNER, 10, true, "LUMN") == nil)
	local ok = E.SetVia(b.s, b.ctx(), "me")
	check("player can't route through 'me'", not ok and b.s.exVia == "")
	ok = E.SetVia(b.s, b.ctx(), "ny", "Mark Exchange")
	check("route through the owner's exchange", ok and E.Fee(b.s, OWNER, 10) == 0.004)
	E.OnTrade(b.s, b.ctx(), 1e9)
	local id, e = next(b.s.exo)
	check("commission 0.4% queued unsaved", e and e.k == "c" and e.amt == 4e6 and e.u == 1 and e.to == OWNER)
	E.OnTrade(b.s, b.ctx(), 1e12)
	local big = 0
	for _, x in pairs(b.s.exo) do
		big = math.max(big, x.amt)
	end
	check("commission capped at $50M", big == 5e7)
	local S = newStore()
	local saves0 = b.saves
	E.Sweep(b.s, b.ctx(), S.st)
	check("unsaved commissions saved before delivery", b.saves > saves0 and qlen(S, OWNER) == 2 and next(b.s.exo) == nil)
	local cap0 = o.s.exch.cap
	E.Sweep(o.s, o.ctx(), S.st)
	check("commissions land in the exchange account", o.s.exch.cap == cap0 + 4e6 + 5e7, o.s.exch.cap)
	E.S(o.s)
	ok = E.SetVia(o.s, o.ctx(), "me")
	check("owner routes through own exchange", ok and E.Fee(o.s, OWNER, OWNER) == 0.004)
	E.OnTrade(o.s, o.ctx(), 1e6)
	check("owner keeps the fee in the exchange account", o.s.exch.cap == cap0 + 4e6 + 5e7 + 4000)
	world.owner = nil
	check("route falls back when nobody owns it", E.Fee(b.s, nil, 10) == 0.01)
	world.owner = OWNER
	-- crypto quantities round down to 6 decimals
	check("coin rounding", E.Round(Market.ByS.MRC, 0.1234567) == 0.123456 and E.Round(Market.ByS.LUMN, 2.9) == 2)
	check("owed back", E.Owed({ { n = "a", h = { LUMN = 2 } } }, { LUMN = 10 }) == 20)
end

-- ---------- 10. review fixes: s.exfd bounded, pool refund on loss, atomic world_nyse, DataStore budget ----------
local function cnt(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end
-- A. collected fill ids leave s.exfd once the inbox tombstone is written
do
	local S = newStore()
	local o = owner(1e10)
	E.S(o.s)
	for i = 1, 50 do
		E.Deliver(S.st, { id = "fa-" .. i, to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	end
	local c0 = o.s.cash
	E.Sweep(o.s, o.ctx(), S.st)
	check("A: 50 fills credited once", o.s.cash == c0 + 50 and qlen(S, OWNER) == 0, o.s.cash - c0)
	check("A: exfd empty after the tombstone write", next(o.s.exfd) == nil, cnt(o.s.exfd))
	check("A: tombstones kept in the inbox", cnt(S.box[OWNER].done) == 50)
	E.Deliver(S.st, { id = "fa-7", to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	E.Sweep(o.s, o.ctx(), S.st)
	check("A: redelivery after exfd dropped it still blocked by the tombstone", o.s.cash == c0 + 50 and qlen(S, OWNER) == 0)
	-- the tombstone write lands but its answer is lost: ids kept until the inbox shows they're gone
	for i = 1, 3 do
		E.Deliver(S.st, { id = "fl-" .. i, to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	end
	S.lose = true
	E.Sweep(o.s, o.ctx(), S.st)
	S.lose = false
	check("A: lost tombstone answer keeps the ids", cnt(o.s.exfd) == 3 and o.s.cash == c0 + 53)
	E.Sweep(o.s, o.ctx(), S.st)
	check("A: next sweep sees them gone and drops them, no double credit", next(o.s.exfd) == nil and o.s.cash == c0 + 53)
	-- the owner's save fails: credited in memory, ids kept while still queued, then tombstoned once
	E.Deliver(S.st, { id = "fs-1", to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	o.failSave = true
	E.Sweep(o.s, o.ctx(), S.st)
	o.failSave = false
	check("A: failed save keeps the queued id", o.s.exfd["fs-1"] ~= nil and qlen(S, OWNER) == 1)
	E.Sweep(o.s, o.ctx(), S.st)
	check("A: then tombstoned once, not paid twice", o.s.cash == c0 + 54 and qlen(S, OWNER) == 0 and next(o.s.exfd) == nil)
	-- an old save that kept 30 days of ids is trimmed
	local big = {}
	for i = 1, 5000 do
		big["old-" .. i] = clock - i
	end
	local s2 = { cash = 0, exfd = big }
	E.S(s2)
	check("A: old exfd capped", cnt(s2.exfd) == E.FDMAX and s2.exfd["old-1"] ~= nil and s2.exfd["old-5000"] == nil)
end
-- B. the owner loses the exchange: the pool comes back once, never more than it held
do
	local s = { cash = 100, expool = 1234.6 }
	local v = E.Lost(s)
	check("B: pool refunded", v == 1234 and s.cash == 1334 and s.expool == 0)
	check("B: only once", E.Lost(s) == 0 and s.cash == 1334)
	local n = { cash = 100, expool = -5000 }
	check("B: negative pool written off, never charged", E.Lost(n) == 0 and n.cash == 100 and n.expool == 0)
	local z = { cash = 7, expool = 0 / 0 }
	check("B: NaN pool refunds nothing", E.Lost(z) == 0 and z.cash == 7 and z.expool == 0)
	-- a buyer of the old owner sells back to the new owner's exchange: paid by the game, stock and fill go to the new owner
	local S = newStore()
	world.owner = OWNER
	local o = owner(1e10)
	T(o, S, "stock", "LUMN", 100)
	local b = player(11, 1e8)
	T(b, S, "buy", "LUMN", 10)
	local nw = player(12, 1e10)
	nw.s.exch = { name = "New", at = 9000, mgr = 0, cap = 0, tot = 0 }
	world.owner = 12
	T(nw, S, "stock", "MCRS", 1)
	local c0 = b.s.cash
	local ok, msg = T(b, S, "sell", "LUMN", 4)
	check("B: old exchange shares sell back to the new owner", ok and near(b.s.cash, c0 + PX.LUMN * 4 * 0.996) and b.s.exb.LUMN == 6, msg)
	check("B: stock and fill go to the new owner", S.kv.inv.uid == 12 and inv(S, "LUMN") == 4 and qlen(S, 12) == 1)
	world.owner = nil
	ok, msg = T(b, S, "sell", "LUMN", 1)
	check("B: no owner -> refused, nothing taken (shares still held to sell on the game market)", not ok and b.s.exb.LUMN == 6 and b.s.mkt.hold.LUMN.q == 6, msg)
	world.owner = OWNER
end
-- C. world_nyse claims: atomic transform, never taken from a different current owner
do
	local v, o = E.NyseClaim(nil, 5)
	check("C: unowned (nil) -> claimed", v == 5 and o == nil)
	v, o = E.NyseClaim(0, 5)
	check("C: unowned (0) -> claimed", v == 5 and o == nil)
	v, o = E.NyseClaim(5, 5)
	check("C: already mine -> kept", v == 5 and o == nil)
	v, o = E.NyseClaim(7, 5)
	check("C: another owner -> no write, owner reported", v == nil and o == 7)
	v, o = E.NyseClaim("garbage", 5)
	check("C: bad stored value counts as unowned", v == 5)
	check("C: release only my own claim", E.NyseRelease(5, 5) == 0 and E.NyseRelease(7, 5) == nil and E.NyseRelease(nil, 5) == nil)
end
-- D. DataStore budget: small ledger, account list and tombstones; a busy ledger never expires a fresh trade
do
	check("D: caps", E.PMAX == 300 and E.ACCTMAX == 1000 and E.DONEMAX == 500)
	local S = newStore()
	world.owner = OWNER
	local o = owner(1e12)
	T(o, S, "stock", "LUMN", 10000)
	local d = E.Norm(S.kv.inv)
	for i = 1, 400 do
		d.p[tostring(1000 + i)] = { t = clock - 100 + i * 0.01, a = { "x-" .. i } }
	end
	S.kv.inv = d
	local acct = { a = {} }
	for i = 1, 1200 do
		acct.a[tostring(5000 + i)] = { n = "P", h = { LUMN = 1 }, t = clock - 1000 + i * 0.1 }
	end
	S.kv.acct = acct
	local b = player(20, 1e9)
	local ok, msg = T(b, S, "buy", "LUMN", 1)
	check("D: buy ok with a full ledger", ok, msg)
	check("D: ledger capped at PMAX, newest kept", cnt(S.kv.inv.p) == E.PMAX and S.kv.inv.p["20"] ~= nil and S.kv.inv.p["1001"] == nil)
	check("D: cut is recent (oldest dropped 100 s ago)", S.kv.inv.cut > clock - 300)
	check("D: account list capped, mine kept", cnt(S.kv.acct.a) == E.ACCTMAX and S.kv.acct.a["20"] ~= nil)
	local c = player(21, 1e9)
	ok, msg = T(c, S, "buy", "LUMN", 1)
	check("D: a fresh trade isn't expired by a recent cut", ok and c.s.mkt ~= nil and c.s.mkt.hold.LUMN.q == 1 and msg:find("Bought") ~= nil, msg)
	-- a retry whose id the ledger dropped is settled by Expire (buy refunded), the stock untouched
	local x = player(22, 1e6)
	E.S(x.s)
	local op = { id = "22-old", k = "buy", s = "LUMN", q = 1, p = PX.LUMN, c = PX.LUMN * 1.004, o = OWNER, by = 22, t = clock - 50 }
	x.s.cash -= op.c
	x.s.exq[op.id] = op
	local before = inv(S, "LUMN")
	E.Sweep(x.s, x.ctx(), S.st)
	check("D: retry older than the cut expires safely", near(x.s.cash, 1e6) and inv(S, "LUMN") == before and next(x.s.exq) == nil)
	-- inbox tombstones capped
	for i = 1, 600 do
		E.Deliver(S.st, { id = "td-" .. i, to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 0, pr = 1, t = clock })
	end
	E.Sweep(o.s, o.ctx(), S.st)
	check("D: tombstones capped", cnt(S.box[OWNER].done) <= E.DONEMAX and qlen(S, OWNER) == 0, cnt(S.box[OWNER].done))
end

-- E. selling the exchange (web exOffer / exUnoffer / exAccept / exPaid): world_nyse offer record, buyer pays save-first and takes it
-- over atomically, seller paid once through the inbox; crash / lost answers / retries never make or lose cash
do
	local function saleStore(S)
		S.kv.nyse = OWNER
		S.st.ny = function(fn)
			if S.down then
				return false
			end
			fn(deep(S.kv.nyse)) -- UpdateAsync may run it twice
			local v = fn(deep(S.kv.nyse))
			if v ~= nil then
				S.kv.nyse = deep(v)
			end
			local o = E.NyseOf(S.kv.nyse)
			world.owner = o > 0 and o or nil
			return not S.lose
		end
		return S.st.ny
	end
	local function offerOf(S)
		local _, of = E.NyseOf(S.kv.nyse)
		return of
	end
	-- old saves and bad fields
	local s0 = { cash = 1, exbuy = { id = 5 }, exoff = "x" }
	E.S(s0)
	check("E: old/bad sale fields dropped", s0.exbuy == nil and s0.exoff == nil)
	local s1 = {}
	E.S(s1)
	check("E: save without sale fields loads", s1.exbuy == nil and s1.exoff == nil and not E.Due(s1, OWNER, 77))
	-- world_nyse parsing: number, table, junk
	check("E: NyseOf number", E.NyseOf(7) == 7 and select(2, E.NyseOf(7)) == nil)
	check("E: NyseOf junk", E.NyseOf("x") == 0 and E.NyseOf({}) == 0 and E.NyseOf(nil) == 0)
	local rec = { u = 7, to = 8, tn = "B", p = 100, id = "o1", t = 1, nm = "X", on = "A" }
	local ow, of = E.NyseOf(rec)
	check("E: NyseOf offer", ow == 7 and of and of.to == 8 and of.p == 100 and of.id == "o1")
	local v, o = E.NyseClaim(rec, 9)
	check("E: claim refused while another owner offers it", v == nil and o == 7)
	check("E: owner's claim keeps the offer", type((E.NyseClaim(rec, 7))) == "table")
	check("E: release from an offer", E.NyseRelease(rec, 7) == 0 and E.NyseRelease(rec, 8) == nil)
	check("E: accept transform", E.NyseAccept(rec, 8, { u = 7, id = "o1", p = 100 }) == 8)
	check("E: accept wrong id / price / buyer / seller", E.NyseAccept(rec, 8, { u = 7, id = "o2", p = 100 }) == nil and E.NyseAccept(rec, 8, { u = 7, id = "o1", p = 99 }) == nil and E.NyseAccept(rec, 9, { u = 7, id = "o1", p = 100 }) == nil and E.NyseAccept(rec, 8, { u = 6, id = "o1", p = 100 }) == nil)
	check("E: accept dup when already mine", select(2, E.NyseAccept(8, 8, { u = 7, id = "o1", p = 100 })) == "dup")
	check("E: accept with no offer", select(2, E.NyseAccept(7, 8, { u = 7, id = "o1", p = 100 })) == "no")

	local S = newStore()
	local ny = saleStore(S)
	world.owner = OWNER
	local sel = owner(1000)
	sel.s.exch.cap = 300
	sel.s.expool = 50
	local buy = player(40, 5e9)
	local poor = player(41, 10)
	-- only the current owner can offer; named player; price > 0; can afford (when known)
	local ok, msg = E.Offer(buy.s, buy.ctx(), ny, 41, "P41", 100)
	check("E: offer by non-owner refused", not ok and S.kv.nyse == OWNER, msg)
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, OWNER, "me", 100)
	check("E: offer to myself refused", not ok, msg)
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, 0, "", 100)
	check("E: offer needs a player", not ok, msg)
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, 40, "P40", 0)
	check("E: offer needs a price", not ok, msg)
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, 41, "P41", 2e9, poor.s.cash)
	check("E: buyer who can't afford it refused", not ok and S.kv.nyse == OWNER, msg)
	S.down = true
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, 40, "P40", 2e9)
	S.down = false
	check("E: offer with DataStore down refused, nothing kept", not ok and sel.s.exoff == nil and S.kv.nyse == OWNER, msg)
	ok, msg = E.Offer(sel.s, sel.ctx(), ny, 40, "P40", 2e9, buy.s.cash)
	local off = offerOf(S)
	check("E: offer written", ok and off and off.to == 40 and off.p == 2e9 and off.u == OWNER and world.owner == OWNER and sel.s.exoff.id == off.id, msg)
	-- withdraw, then the old offer can't be accepted
	ok = E.Unoffer(sel.s, sel.ctx(), ny)
	check("E: withdraw clears the offer", ok and S.kv.nyse == OWNER and sel.s.exoff == nil)
	ok, msg = E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p)
	check("E: withdrawn offer -> refunded, nothing taken", ok == false and buy.s.cash == 5e9 and buy.s.exbuy == nil and not buy.s.exch and world.owner == OWNER, msg)
	-- a new offer: the wrong player, a changed price, too little cash, a failed save
	E.Offer(sel.s, sel.ctx(), ny, 40, "P40", 2e9)
	off = offerOf(S)
	ok, msg = E.Accept(poor.s, poor.ctx(), ny, off, off.id, off.p)
	check("E: someone else can't accept", not ok and poor.s.cash == 10, msg)
	ok, msg = E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p - 1)
	check("E: price changed refused", not ok and buy.s.cash == 5e9, msg)
	local rich = buy.s.cash
	buy.s.cash = 1e9
	ok, msg = E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p)
	check("E: buyer can't afford -> refused", not ok and buy.s.cash == 1e9 and buy.s.exbuy == nil, msg)
	buy.s.cash = rich
	buy.failSave = true
	ok, msg = E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p)
	buy.failSave = false
	check("E: save failed -> undone", not ok and buy.s.cash == 5e9 and buy.s.exbuy == nil and world.owner == OWNER, msg)
	-- the write lands but its answer is lost; the server then crashes (the save has the purchase open)
	local total0 = buy.s.cash + sel.s.cash + sel.s.exch.cap + sel.s.expool
	S.lose = true
	ok, msg = E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p)
	S.lose = false
	check("E: lost answer -> still paying, cash held once", ok and buy.s.cash == 3e9 and buy.s.exbuy ~= nil and world.owner == 40, msg)
	buy.crash()
	check("E: the saved game has the purchase open", buy.s.cash == 3e9 and buy.s.exbuy and buy.s.exbuy.id == off.id)
	check("E: open purchase blocks a second accept", not E.Accept(buy.s, buy.ctx(), ny, off, off.id, off.p))
	check("E: due while open", E.Due(buy.s, world.owner, 40))
	-- retry (sweep): world_nyse already names me -> the exchange is mine, payment queued and delivered
	E.Sweep(buy.s, buy.ctx(), S.st)
	check("E: retry -> owner", buy.s.exbuy == nil and buy.s.exch and buy.s.exch.name == "Mark Exchange" and buy.s.exch.cap == 0 and buy.s.exch.mgr == 0 and buy.s.cash == 3e9)
	check("E: payment delivered to the seller's inbox once", qlen(S, OWNER) == 1 and S.box[OWNER].q[1].k == "sale" and S.box[OWNER].q[1].amt == 2e9 and next(buy.s.exo) == nil)
	-- a crash before that save would resend the same payment id: still one entry
	E.Deliver(S.st, { id = off.id, to = OWNER, k = "sale", by = 40, bn = "P40", amt = 2e9, t = clock })
	check("E: resent payment not queued twice", qlen(S, OWNER) == 1)
	-- seller: too late to withdraw; their server sees the new owner, drops the exchange and collects the payment once
	ok, msg = E.Unoffer(sel.s, sel.ctx(), ny)
	check("E: withdraw after the sale refused, offer kept", not ok and sel.s.exoff ~= nil, msg)
	local back = sel.s.exch.cap
	sel.s.cash += back
	back += E.Lost(sel.s, clock)
	sel.s.exch = nil
	check("E: seller gets account + pool back", back == 350 and sel.s.cash == 1350 and sel.s.exoff ~= nil and E.Due(sel.s, world.owner, OWNER))
	E.Sweep(sel.s, sel.ctx(), S.st)
	check("E: seller paid", sel.s.cash == 1350 + 2e9 and sel.s.exoff == nil and qlen(S, OWNER) == 0)
	sel.s.exoff = { w = clock }
	E.Sweep(sel.s, sel.ctx(), S.st)
	check("E: never paid twice", sel.s.cash == 1350 + 2e9)
	check("E: no cash made or lost", buy.s.cash + sel.s.cash == total0, (buy.s.cash + sel.s.cash) - total0)
	-- the buyer owns it now: the ex-owner can't offer it, the buyer can
	ok = E.Offer(sel.s, sel.ctx(), ny, 40, "P40", 5)
	check("E: ex-owner can't offer", not ok)
	ok, msg = E.Offer(buy.s, buy.ctx(), ny, OWNER, "P1", 7)
	check("E: new owner can offer", ok, msg)
	E.Unoffer(buy.s, buy.ctx(), ny)
	-- the ex-owner's inbox: fills left for them stay queued, only the sale payment is collected
	local S2 = newStore()
	local ny2 = saleStore(S2)
	world.owner = OWNER
	local s3 = owner(0)
	E.Offer(s3.s, s3.ctx(), ny2, 40, "P40", 1000)
	local of2 = offerOf(S2)
	local b2 = player(40, 5000)
	E.Accept(b2.s, b2.ctx(), ny2, of2, of2.id, of2.p)
	E.Deliver(S2.st, { id = "fill-x", to = OWNER, by = 6, bn = "P6", s = "LUMN", q = 1, amt = 1, pr = 230, t = clock })
	E.Sweep(b2.s, b2.ctx(), S2.st) -- delivers the payment
	E.Lost(s3.s, clock)
	s3.s.exch = nil
	local c3 = s3.s.cash
	E.Sweep(s3.s, s3.ctx(), S2.st)
	check("E: ex-owner collects only the sale", s3.s.cash == c3 + 1000 and qlen(S2, OWNER) == 1 and S2.box[OWNER].q[1].id == "fill-x")
	-- the wait for a payment: not on wall clock alone (an old save away 60+ days keeps waiting until it has played EXOFFDAYS days
	-- and read an empty inbox)
	local s4 = { cash = 0, exoff = { w = clock - E.EXOFFWAIT - 1 } }
	local p4 = player(55, 0)
	E.Sweep(s4, p4.ctx(), S2.st)
	check("E: 60 days on the clock alone don't end the wait", s4.exoff ~= nil and s4.exoff.dp == 1 and s4.exoff.ec == 1)
	local c0 = clock
	for d = 1, E.EXOFFDAYS - 2 do
		clock = c0 + d * 86400
		E.Sweep(s4, p4.ctx(), S2.st)
	end
	check("E: still waiting after 59 days played", s4.exoff ~= nil and s4.exoff.dp == E.EXOFFDAYS - 1, s4.exoff and s4.exoff.dp)
	E.Sweep(s4, p4.ctx(), S2.st) -- same day again: not a new day played
	check("E: one day counted once", s4.exoff ~= nil and s4.exoff.dp == E.EXOFFDAYS - 1)
	clock = c0 + (E.EXOFFDAYS - 1) * 86400
	s4.exoff.ec = 0 -- as if no inbox read had ever worked
	S2.down = true
	E.Sweep(s4, p4.ctx(), S2.st)
	check("E: day 60 played but no empty inbox read yet: still waiting", s4.exoff ~= nil and s4.exoff.dp == E.EXOFFDAYS and s4.exoff.ec == 0)
	S2.down = false
	E.Sweep(s4, p4.ctx(), S2.st)
	check("E: wait ends after 60 days played + an empty inbox read", s4.exoff == nil)
	clock = c0
	world.owner = OWNER
end

-- F. the seller leaves right after the sale and comes back after 60+ days: the payment still arrives (collected before any
-- expiry); a buyer whose world_nyse answer was lost and who retries late ("dup") pays exactly once
do
	local S = newStore()
	S.kv.nyse = OWNER
	S.st.ny = function(fn)
		fn(deep(S.kv.nyse))
		local v = fn(deep(S.kv.nyse))
		if v ~= nil then
			S.kv.nyse = deep(v)
		end
		local o = E.NyseOf(S.kv.nyse)
		world.owner = o > 0 and o or nil
		return not S.lose
	end
	world.owner = OWNER
	local c0 = clock
	local sel = owner(0)
	E.Offer(sel.s, sel.ctx(), S.st.ny, 60, "P60", 5000)
	local _, of = E.NyseOf(S.kv.nyse)
	local buy = player(60, 9000)
	-- seller's server sees the new owner and drops the exchange; the seller leaves before any payment is in
	S.lose = true
	local ok = E.Accept(buy.s, buy.ctx(), S.st.ny, of, of.id, of.p)
	S.lose = false
	check("F: lost answer, buyer's cash held", ok and buy.s.cash == 4000 and buy.s.exbuy ~= nil and world.owner == 60)
	buy.crash()
	E.Lost(sel.s, clock)
	sel.s.exch = nil
	E.Sweep(sel.s, sel.ctx(), S.st)
	check("F: no payment yet, still waiting", sel.s.cash == 0 and sel.s.exoff ~= nil and sel.s.exoff.ec == 1)
	-- the buyer comes back 70 days later: the retry finds world_nyse already theirs ("dup") and sends the payment
	clock = c0 + 70 * 86400
	E.Sweep(buy.s, buy.ctx(), S.st)
	check("F: late dup retry -> owner, payment queued once", buy.s.exbuy == nil and buy.s.exch ~= nil and qlen(S, OWNER) == 1 and buy.s.cash == 4000)
	-- a crash before the buyer's save resends the same payment id later: still one entry
	E.Deliver(S.st, { id = of.id, to = OWNER, k = "sale", by = 60, bn = "P60", amt = 5000, t = clock })
	check("F: resent late payment not queued twice", qlen(S, OWNER) == 1)
	-- the seller returns 75 days after the sale (past EXOFFWAIT on the clock): collected, not expired
	clock = c0 + 75 * 86400
	E.Sweep(sel.s, sel.ctx(), S.st)
	check("F: seller back after 60+ days is paid", sel.s.cash == 5000 and sel.s.exoff == nil and qlen(S, OWNER) == 0, sel.s.cash)
	E.Deliver(S.st, { id = of.id, to = OWNER, k = "sale", by = 60, bn = "P60", amt = 5000, t = clock })
	sel.s.exoff = { w = clock }
	E.Sweep(sel.s, sel.ctx(), S.st)
	check("F: a dup payment after collecting is never paid twice", sel.s.cash == 5000)
	check("F: no cash made or lost", sel.s.cash + buy.s.cash == 9000)
	-- the payment lands while the seller's wait would otherwise have ended (60 days played, empty reads): still collected first
	local S2 = newStore()
	local s5 = owner(0)
	E.Lost(s5.s, c0)
	s5.s.exch = nil
	s5.s.exoff.dp, s5.s.exoff.ec, s5.s.exoff.ld = E.EXOFFDAYS + 5, 9, 0
	E.Deliver(S2.st, { id = "late-pay", to = OWNER, k = "sale", by = 61, bn = "P61", amt = 777, t = clock })
	E.Sweep(s5.s, s5.ctx(), S2.st)
	check("F: payment found on the expiry sweep is collected", s5.s.cash == 777 and s5.s.exoff == nil)
	clock = c0
	world.owner = OWNER
end

-- G. LostCheck: a stale world_nyse view can't take the exchange; offer target by name (PickTo)
do
	check("G: first sighting -> note + re-read", E.LostCheck(nil, 100, 3) == "first")
	local l = { t = 100, rn = 3 }
	check("G: under 5 s -> wait", E.LostCheck(l, 104, 9) == "wait")
	check("G: 5 s on, no newer view -> retry once", E.LostCheck(l, 105, 3) == "retry")
	l.re = true
	check("G: retried, still no newer view -> wait", E.LostCheck(l, 120, 3) == "wait")
	check("G: 5 s on with a newer view -> lost", E.LostCheck(l, 106, 4) == "lost")
	check("G: no DataStore -> lost after 5 s", E.LostCheck({ t = 100, rn = 0 }, 105, 0, true) == "lost" and E.LostCheck({ t = 100, rn = 0 }, 101, 0, true) == "wait")
	local here = { { uid = 2, name = "Bob", dn = "Ace", cash = 10 }, { uid = 3, name = "Cat", dn = "Ace", cash = 20 }, { uid = 4, name = "Dan", dn = "Zed", cash = 30 }, { uid = 5, name = "Eve", dn = "Bob", cash = 40 } }
	local looked = 0
	local function look(n)
		looked += 1
		local db = { bob = { 2, "Bob" }, zed = { 77, "Zed" }, far = { 88, "Far" }, cat = { 3, "Cat" } }
		local r = db[string.lower(n)]
		if r then
			return r[1], r[2]
		end
		return nil
	end
	local c = E.PickTo(here, "bob", look)
	check("G: exact user name wins over a display name", c and c.uid == 2 and c.cash == 10 and looked == 0)
	local c2, why = E.PickTo(here, "ace", look)
	check("G: two display names match -> ask for the user name", c2 == nil and why:find("exact user name") ~= nil, why)
	c, why = E.PickTo(here, "Zed", look)
	check("G: display name that is another user's user name -> refused", c == nil and why:find("exact user name") ~= nil, why)
	c = E.PickTo({ { uid = 4, name = "Dan", dn = "Dandy", cash = 30 } }, "dandy", look)
	check("G: unique display name here -> that player", c and c.uid == 4 and c.cash == 30)
	c = E.PickTo(here, "far", look)
	check("G: user name of someone not here -> looked up, no cash", c and c.uid == 88 and c.name == "Far" and c.cash == nil)
	c, why = E.PickTo(here, "nobody", look)
	check("G: unknown name", c == nil and why == "No player called nobody", why)
end


-- H. futures through the exchange at the web rate (Mark chose it 2026-12-18): the owner earns EXFEE (0.4%) of the contract value
-- on top of the trader's unchanged 0.1% futures fee; per-trade cap COMMAX; one outbox entry per trade
do
	local function fx(uid, ownerId, id)
		return { uid = uid, name = "P" .. uid, owner = ownerId, now = clock, id = function()
			return id
		end }
	end
	local me = { cash = 100, exVia = "me", exch = { name = "Mark Exchange", at = 1000, mgr = 0, cap = 0, tot = 0 } }
	E.OnTrade(me, fx(OWNER, OWNER, "h0"), 1e6, 0.001, 1)
	check("H: own exchange: 0.4% of the contract value to the account", near(me.exch.cap, 4000) and near(me.exch.tot, 4000) and me.cash == 100)
	check("H: own exchange: today's stats", me.exch.d and me.exch.d.n == 1 and near(me.exch.d.vol, 1e6) and near(me.exch.d.com, 4000))
	check("H: own exchange: no outbox entry", me.exo == nil or next(me.exo) == nil)
	local tr = { cash = 100, exVia = "ny" }
	E.OnTrade(tr, fx(50, OWNER, "h1"), 1e6, 0.001, 1)
	local e = tr.exo and tr.exo.h1
	check("H: other's exchange: one commission entry of 0.4%", e and e.amt == 4000 and e.fu == 1 and e.k == "c" and e.to == OWNER and e.vol == 1e6 and tr.cash == 100)
	local n = 0
	for _ in pairs(tr.exo) do
		n += 1
	end
	check("H: one entry per trade", n == 1)
	E.OnTrade(tr, fx(50, OWNER, "h2"), 1e15, 0.001, 1)
	check("H: capped like stock commissions", tr.exo.h2.amt == E.COMMAX and tr.exo.h2.vol <= E.AMTMAX)
	E.OnTrade(tr, fx(50, OWNER, "h3"), 1e6, 0 / 0, 1)
	check("H: futures always EXFEE whatever rate is passed", tr.exo.h3.amt == 4000)
	E.OnTrade(tr, fx(50, OWNER, "h4"), 100, 0.001, 1)
	check("H: under $1 commission not queued", tr.exo.h4 == nil)
	local pub = { cash = 100, exVia = "" }
	E.OnTrade(pub, fx(51, OWNER, "h5"), 1e6, 0.001, 1)
	check("H: public market route pays no commission", pub.exo == nil or next(pub.exo) == nil)
	local st = { cash = 100, exVia = "ny" }
	E.OnTrade(st, fx(52, OWNER, "h6"), 1e6, 0.001)
	check("H: stock trades unchanged (rate passed, max EXFEE)", st.exo.h6.amt == 1000 and st.exo.h6.fu == nil)
end

-- I. world_nyse confirmation: only a fresh view STARTED after the first sighting counts (start sequence; cached reads never move rn)
do
	local rn, sq = 0, 0
	local function start()
		sq += 1
		return sq
	end
	local inflight = start() -- a minute read started before the first sighting
	local l = { t = 100, rn = sq } -- first sighting: note the start sequence
	local fresh = start() -- the confirmation re-read (UseCache = false)
	rn = E.NyseSeen(rn, inflight, true) -- the older read lands first
	check("I: a read in flight at the first sighting doesn't confirm", E.LostCheck(l, 106, rn) == "retry")
	local cached = start()
	rn = E.NyseSeen(rn, cached, false)
	check("I: a cached read started later doesn't confirm", rn == inflight and E.LostCheck(l, 106, rn) == "retry")
	rn = E.NyseSeen(rn, fresh, true)
	check("I: the fresh re-read started after confirms", rn == fresh and E.LostCheck(l, 106, rn) == "lost")
	check("I: an older fresh view landing late never moves rn back", E.NyseSeen(rn, 1, true) == fresh)
	check("I: bad values", E.NyseSeen(nil, 0 / 0, true) == 0 and E.NyseSeen(5, math.huge, true) == 5)
end

-- J. a sale payment delivered after the exoff wait ended: collected by the one sale check on join (non-owners), credited once
do
	local S = newStore()
	world.owner = 60
	local sel = player(OWNER, 10)
	sel.s.exfd = {}
	check("J: due on join even with nothing else open", E.Due(sel.s, world.owner, OWNER, true) and not E.Due(sel.s, world.owner, OWNER))
	E.Deliver(S.st, { id = "late-sale", to = OWNER, k = "sale", by = 60, bn = "P60", amt = 5000, t = clock })
	E.Deliver(S.st, { id = "old-com", to = OWNER, k = "c", by = 61, bn = "P61", amt = 50, vol = 1e4, t = clock })
	local ctx = sel.ctx()
	E.Sweep(sel.s, ctx, S.st) -- a sweep that isn't the first since joining: nothing read
	check("J: no exoff, not a join sweep: not collected", sel.s.cash == 10 and qlen(S, OWNER) == 2 and not ctx.jd)
	ctx = sel.ctx()
	ctx.join = true
	E.Sweep(sel.s, ctx, S.st)
	check("J: join sweep collects the late sale payment", sel.s.cash == 5010 and ctx.jd == true, sel.s.cash)
	check("J: only the sale entry leaves the inbox", qlen(S, OWNER) == 1 and S.box[OWNER].q[1].id == "old-com")
	E.Deliver(S.st, { id = "late-sale", to = OWNER, k = "sale", by = 60, bn = "P60", amt = 5000, t = clock })
	ctx = sel.ctx()
	ctx.join = true
	E.Sweep(sel.s, ctx, S.st)
	check("J: a resent payment is never paid twice", sel.s.cash == 5010 and ctx.jd == true)
	S.down = true
	local s2 = player(70, 0)
	ctx = s2.ctx()
	ctx.join = true
	E.Sweep(s2.s, ctx, S.st)
	check("J: inbox unreadable: join check not marked done (retried)", not ctx.jd)
	S.down = false
	sel.sync = true
	ctx = sel.ctx()
	ctx.join = true
	E.Sweep(sel.s, ctx, S.st)
	check("J: join window: nothing read, retried later", not ctx.jd)
	world.owner = OWNER
end

print(("test_exchange: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_exchange failed")
end

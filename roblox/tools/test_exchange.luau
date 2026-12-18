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

print(("test_exchange: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_exchange failed")
end

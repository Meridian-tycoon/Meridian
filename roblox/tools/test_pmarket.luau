-- Stub tests for Shared/PMarket.lua (player goods exchange) with in-memory storage standing in for the MemoryStore sorted map (lots)
-- and the DataStore payout inboxes. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_pmarket.luau
local M = require("../src/shared/PMarket")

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

-- storage stub: values are deep-copied in and out (the real services serialise them)
local function newStore()
	local S = { map = {}, q = {}, down = false, lose = false, qdown = false }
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
			if S.lose then -- the write lands but the answer is lost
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
		qget = function(uid)
			if S.down or S.qdown then
				return false
			end
			return true, deep(S.q[uid])
		end,
		qupdate = function(uid, fn)
			if S.down or S.qdown then
				return false
			end
			local v = fn(deep(S.q[uid]))
			if v ~= nil then
				S.q[uid] = deep(v)
			end
			return true
		end,
	}
	return S
end

local GOODS = { steel = { name = "Steel" }, beef = { name = "Beef" }, armored = { name = "Armored vehicles", gov = true } }
local CITIES = { [1] = { name = "London" }, [2] = { name = "Paris" } }
local clock = 1e6
local guid = 0 -- stands in for HttpService:GenerateGUID (not stored in any save)
-- a player: cash, a logistics center (inv) in city 1 with an HQ, a warehouse in city 1 with room, one idle truck
local function player(uid, cash)
	local P = { s = { cash = cash, fleet = { { id = 7, type = "truck", city = 2 } } }, lc = { [1] = { steel = 500, armored = 5 } }, wh = { [1] = {} }, room = 1e6, saveOk = true, saves = 0, syncing = false }
	P.ctx = function()
		return {
			uid = uid,
			name = "P" .. uid,
			now = clock,
			syncing = P.syncing,
			id = function()
				guid += 1
				return ("%d-%08X-0000-4000-8000-%012X"):format(uid, guid, guid)
			end,
			save = function()
				if P.saveOk then
					P.saves += 1
				end
				return P.saveOk
			end,
			city = function(c)
				return CITIES[c]
			end,
			good = function(g)
				return GOODS[g]
			end,
			hasHQ = function(c)
				return c == 1
			end,
			lcInv = function(c)
				return P.lc[c]
			end,
			lcSub = function(c, g, q)
				P.lc[c][g] -= q
			end,
			back = function(c, g, q, src)
				if src == "lc" and P.lc[c] then
					P.lc[c][g] = (P.lc[c][g] or 0) + q
					return "logistics center"
				end
				P.wh[c] = P.wh[c] or {}
				P.wh[c][g] = (P.wh[c][g] or 0) + q
				return "warehouse"
			end,
			hasWh = function(c)
				return P.wh[c] ~= nil
			end,
			room = function()
				return P.room
			end,
			tpu = function()
				return 1
			end,
			idle = function()
				return M.Idle(P.s)
			end,
			capU = function()
				return 1000
			end,
			vname = function(v)
				return "Truck #" .. v.id
			end,
			fetch = function(v, c, g, q)
				v.cargo, v.dest, v.arr, v.city = { g = g, q = q }, c, clock + 120, nil
				return 120
			end,
			toWh = function(c, g, q)
				P.wh[c][g] = (P.wh[c][g] or 0) + q
			end,
		}
	end
	return P
end

local S = newStore()
local A, B, C = player(1, 0), player(2, 1e6), player(3, 1e6)
local function list(P, ...)
	return M.List(P.s, P.ctx(), S.st, ...)
end
local function buy(P, ...)
	return M.Buy(P.s, P.ctx(), S.st, ...)
end
local function sweep(P, o)
	return M.Sweep(P.s, P.ctx(), S.st, o)
end
local function first(t)
	for k, v in pairs(t) do
		return k, v
	end
end

-- listing validation (web gxList)
check("unknown kind", not list(A, "fu", 1, "steel", 10, 5))
check("no city", not list(A, "gd", 99, "steel", 10, 5))
check("gov good", not list(A, "gd", 1, "armored", 1, 5))
check("unknown good", not list(A, "gd", 1, "gold", 1, 5))
check("no logistics center", not list(A, "gd", 2, "steel", 10, 5))
check("NaN qty", not list(A, "gd", 1, "steel", 0 / 0, 5))
check("negative qty", not list(A, "gd", 1, "steel", -5, 5))
check("inf qty", not list(A, "gd", 1, "steel", math.huge, 5))
check("too many", not list(A, "gd", 1, "steel", 2e9, 5))
check("more than held", not list(A, "gd", 1, "steel", 501, 5))
check("NaN price", not list(A, "gd", 1, "steel", 10, 0 / 0))
check("zero price", not list(A, "gd", 1, "steel", 10, 0))
check("negative price", not list(A, "gd", 1, "steel", 10, -1))
check("inf price", not list(A, "gd", 1, "steel", 10, math.huge))
check("over value cap", not list(A, "gd", 1, "steel", 100, 1e12))
check("nothing taken by refusals", A.lc[1].steel == 500 and next(M.S(A.s).esc) == nil)

-- save failure undoes the listing
A.saveOk = false
local ok = list(A, "gd", 1, "steel", 100, 5)
check("list save fail refused", not ok)
check("list save fail goods back", A.lc[1].steel == 500 and next(A.s.pmk.esc) == nil and next(S.map) == nil)
A.saveOk = true

-- a real listing
ok = list(A, "gd", 1, "steel", 100, 5.555)
local key, e = first(A.s.pmk.esc)
check("listed", ok and key and S.map[key] ~= nil)
check("key by kind", M.Kind(key) == "gd")
check("escrow", A.lc[1].steel == 400 and e.q == 100 and not e.pend)
check("price rounded to cents", S.map[key].px == 5.56)
check("browse shows it", #M.Browse({ { value = S.map[key] } }) == 1)

-- buy validation (web gxBuy)
check("own listing", not buy(A, key, 10))
check("NaN qty buy", not buy(B, key, 0 / 0))
check("negative qty buy", not buy(B, key, -3))
check("too many buy", not buy(B, key, 101))
check("inf qty buy", not buy(B, key, math.huge))
check("bad key", not buy(B, "zz:1", 1))
local poor = player(4, 10)
check("no cash", not M.Buy(poor.s, poor.ctx(), S.st, key, 10))
local nowh = player(5, 1e6)
nowh.wh = {}
check("no warehouse", not M.Buy(nowh.s, nowh.ctx(), S.st, key, 10))
local nov = player(6, 1e6)
nov.s.fleet = {}
check("no free vehicle", not M.Buy(nov.s, nov.ctx(), S.st, key, 10))
local full = player(8, 1e6)
full.room = 5
check("no room", not M.Buy(full.s, full.ctx(), S.st, key, 10))
check("refusals took no cash", B.s.cash == 1e6 and poor.s.cash == 10 and S.map[key].q == 100)

-- buy save failure: undone, lot untouched
B.saveOk = false
check("buy save fail", not buy(B, key, 10))
check("buy save fail undone", B.s.cash == 1e6 and next(M.S(B.s).buy) == nil and S.map[key].q == 100)
B.saveOk = true

-- a real buy: 10 units
ok = buy(B, key, 10, 7)
check("bought", ok)
check("buyer paid", math.abs(B.s.cash - (1e6 - 55.6)) < 1e-6, B.s.cash)
check("lot lowered", S.map[key].q == 90)
check("truck fetching", B.s.fleet[1].cargo and B.s.fleet[1].cargo.q == 10 and B.s.fleet[1].dest == 1)
check("payout delivered to inbox", S.q[1] and #S.q[1].q == 1 and next(B.s.pmk.out) == nil)
check("no pending buy", next(B.s.pmk.buy) == nil)

-- second buy without a free vehicle -> straight into warehouse is only when the vehicle got busy; here no idle -> refused
check("truck busy refused", not buy(B, key, 5))
B.s.fleet[1] = { id = 7, type = "truck", city = 1 }

-- the seller is paid once, though the sale is both on the lot and in the inbox
local log = sweep(A)
local net = M.Net(55.6)
check("seller paid net of 2%", A.s.cash == net and net == 54, A.s.cash)
check("seller log", #log == 1, #log)
check("escrow lowered", A.s.pmk.esc[key].q == 90)
log = sweep(A)
check("not paid twice", A.s.cash == net and #log == 0)
check("inbox cleared to tombstones", #S.q[1].q == 0 and next(S.q[1].done) ~= nil)

-- double-buy race: B and C both read the lot with 90 left and both want 90; only one gets it
local snapshot = deep(S.map[key])
ok = buy(C, key, 90, 7)
check("C bought all", ok and S.map[key].q == 0)
-- B now tries with the stale view: the atomic update refuses and refunds
local cashB = B.s.cash
local getOrig = S.st.get
S.st.get = function(k)
	return true, deep(snapshot)
end
local ok2, msg2 = buy(B, key, 90, 7)
S.st.get = getOrig
check("B refused in the race", not ok2, msg2)
check("B refunded", B.s.cash == cashB and next(B.s.pmk.buy) == nil)
check("lot not oversold", S.map[key].q == 0)

-- sold out: seller is paid for C's buy, then the lot is removed with tombstones
sweep(A)
check("seller paid twice total", A.s.cash == net + M.Net(90 * 5.56), A.s.cash)
check("sold-out lot removed", S.map[key] == nil and A.s.pmk.esc[key] == nil)
check("tombstones for every sale", S.q[1].done and #(function()
	local t = {}
	for k in pairs(S.q[1].done) do
		table.insert(t, k)
	end
	return t
end)() == 2)
check("no goods returned on sold out", A.lc[1].steel == 400)

-- lost answer on a buy: the write lands, the buyer sees nothing; the sweep settles it exactly once
ok = list(A, "gd", 1, "steel", 50, 2)
local key2 = nil
for k in pairs(A.s.pmk.esc) do
	key2 = k
end
check("second lot", ok and S.map[key2])
B.s.fleet[1] = { id = 7, type = "truck", city = 1 }
S.lose = true
local c0 = B.s.cash
ok = buy(B, key2, 20, 7)
S.lose = false
check("lost answer: pending", ok and next(B.s.pmk.buy) ~= nil and B.s.cash == c0 - 40)
check("lost answer: lot lowered", S.map[key2].q == 30)
log = sweep(B)
check("lost answer: settled with goods", next(B.s.pmk.buy) == nil and B.s.fleet[1].cargo and B.s.fleet[1].cargo.q == 20)
check("lost answer: cash taken once", B.s.cash == c0 - 40)
sweep(B)
check("lost answer: not settled twice", B.s.cash == c0 - 40)

-- lost answer that never landed (service down at the update): refunded by the sweep
B.s.fleet[1] = { id = 7, type = "truck", city = 1 }
local upd = S.st.update
S.st.update = function()
	return false
end
c0 = B.s.cash
ok = buy(B, key2, 5, 7)
S.st.update = upd
check("down: pending", ok and next(B.s.pmk.buy) ~= nil)
sweep(B)
check("down: refunded", B.s.cash == c0 and next(B.s.pmk.buy) == nil and S.map[key2].q == 30)

-- cancel: the unsold 30 come back, the 20 sold are still paid
local lc0 = A.lc[1].steel
local cash0 = A.s.cash
ok = M.Cancel(A.s, A.ctx(), S.st, key2)
check("cancelled", ok)
check("unsold back", A.lc[1].steel == lc0 + 30, A.lc[1].steel)
check("cancel pays the sold part", A.s.cash == cash0 + M.Net(40), A.s.cash)
check("cancelled lot removed", S.map[key2] == nil and A.s.pmk.esc[key2] == nil)
check("buy on cancelled lot refused", not buy(C, key2, 1))
check("cancel twice refused", not M.Cancel(A.s, A.ctx(), S.st, key2))
sweep(A)
check("inbox payout of a removed lot not paid again", A.s.cash == cash0 + M.Net(40), A.s.cash)

-- buyer lost answer, lot removed since: decided by the seller's inbox tombstones
ok = list(A, "gd", 1, "steel", 10, 1)
local key3
for k in pairs(A.s.pmk.esc) do
	key3 = k
end
B.s.fleet[1] = { id = 7, type = "truck", city = 1 }
S.lose = true
S.qdown = true -- the payout can't be delivered either
c0 = B.s.cash
buy(B, key3, 10, 7)
S.lose, S.qdown = false, false
-- seller sweeps first: paid from the lot, tombstones, removes the sold-out lot
cash0 = A.s.cash
sweep(A)
check("seller paid from lot", A.s.cash == cash0 + M.Net(10) and S.map[key3] == nil)
sweep(B)
check("buyer settled from tombstone", next(B.s.pmk.buy) == nil and B.s.cash == c0 - 10 and B.s.fleet[1].cargo and B.s.fleet[1].cargo.q == 10)
sweep(A)
check("late inbox payout not paid twice", A.s.cash == cash0 + M.Net(10), A.s.cash)

-- a lot that expired (gone from the MemoryStore): the goods come back
ok = list(A, "gd", 1, "steel", 15, 3)
local key4
for k in pairs(A.s.pmk.esc) do
	key4 = k
end
lc0 = A.lc[1].steel
S.map[key4] = nil
sweep(A)
check("expired lot hands goods back", A.lc[1].steel == lc0 + 15 and A.s.pmk.esc[key4] == nil)

-- listing whose write was lost and never landed: goods back on the sweep
S.st.update = function()
	return false
end
lc0 = A.lc[1].steel
ok = list(A, "gd", 1, "steel", 5, 3)
S.st.update = upd
check("pending listing", ok and A.lc[1].steel == lc0 - 5)
sweep(A)
check("never-landed listing back", A.lc[1].steel == lc0 and next(A.s.pmk.esc) == nil)

-- bad inbox entries are never paid
cash0 = A.s.cash
S.q[1] = { q = { { id = "x1", to = 1, amt = 0 / 0, q = 1, g = "steel" }, { id = "x2", to = 1, amt = -5, q = 1 }, { id = "x3", to = 1, amt = 1e20, q = 1 }, { id = "x4", to = 99, amt = 100, q = 1 } }, done = {} }
sweep(A, { queue = true })
check("bad inbox entries dropped", A.s.cash == cash0, A.s.cash)

-- old saves load: no s.pmk at all
local old = { cash = 5 }
check("old save sweep ok", #M.Sweep(old, A.ctx(), S.st) == 0 and M.Worth(old) == 0)
M.S(old)
check("defaults", type(old.pmk.esc) == "table" and old.pmk.n == nil)
check("gq", M.gq(12345) == "12.3K" and M.gq(1234) == "1,234" and M.gq(5) == "5.0")

-------------------------------------------------------------------------------------------------------------------------------
-- review fixes
local Data = require("../src/shared/GameData")
local function nkeys(t)
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end

-- 1a. open-lot cap per seller (closed lots waiting to be collected count too)
S = newStore()
local Q = player(20, 0)
Q.lc[1].steel = 1e6
for i = 1, M.MAXOPEN do
	clock += 1
	check("cap: lot " .. i, (M.List(Q.s, Q.ctx(), S.st, "gd", 1, "steel", 10, 1)))
end
local lc1 = Q.lc[1].steel
local okX, msgX = M.List(Q.s, Q.ctx(), S.st, "gd", 1, "steel", 10, 1)
check("cap: 11th refused", not okX and tostring(msgX):find(tostring(M.MAXOPEN)) ~= nil, msgX)
check("cap: refusal takes nothing", Q.lc[1].steel == lc1 and nkeys(Q.s.pmk.esc) == M.MAXOPEN and nkeys(S.map) == M.MAXOPEN)
-- a sold-out lot still counts until the seller collects it
local soldKey = M._keys(Q.s.pmk.esc)[1]
local R = player(21, 1e6)
R.s.fleet[1] = { id = 7, type = "truck", city = 1 }
check("cap: buy out one lot", (M.Buy(R.s, R.ctx(), S.st, soldKey, 10, 7)) and S.map[soldKey].q == 0)
check("cap: uncollected lot still counts", not M.List(Q.s, Q.ctx(), S.st, "gd", 1, "steel", 10, 1))
M.Sweep(Q.s, Q.ctx(), S.st)
check("cap: collected lot frees a slot", Q.s.pmk.esc[soldKey] == nil and (M.List(Q.s, Q.ctx(), S.st, "gd", 1, "steel", 10, 1)))

-- 1b. lots and pending purchases read per sweep are capped (READMAX), the rest in turn
local gets = 0
local get0 = S.st.get
S.st.get = function(k)
	gets += 1
	return get0(k)
end
local big = player(22, 0)
big.lc[1].steel = 1e6
M.S(big.s)
for i = 1, M.READMAX + 5 do -- an old save over the cap: still read, READMAX per sweep
	local k = "gd:" .. ("%010d"):format(i) .. "-22-x" .. i
	big.s.pmk.esc[k] = { k = "gd", c = 1, g = "steel", q = 1, px = 1, at = clock, src = "lc" }
	S.map[k] = { id = k, k = "gd", uid = 22, name = "P22", c = 1, g = "steel", q = 1, px = 1, at = clock, st = "open", sold = {} }
end
gets = 0
M.Sweep(big.s, big.ctx(), S.st)
check("sweep reads at most READMAX lots", gets == M.READMAX, gets)
local seen1 = {}
gets = 0
local getL = S.st.get
S.st.get = function(k)
	seen1[k] = true
	return getL(k)
end
M.Sweep(big.s, big.ctx(), S.st)
M.Sweep(big.s, big.ctx(), S.st)
check("lots read in turn: all covered", nkeys(seen1) == M.READMAX + 5, nkeys(seen1))
S.st.get = get0
local pend = player(23, 0)
M.S(pend.s)
for i = 1, M.READMAX + 3 do
	pend.s.pmk.buy["b" .. i] = { key = "gd:none-" .. i, k = "gd", c = 1, g = "steel", q = 1, px = 1, amt = 1, to = 99, sn = "x", v = 7, t = clock }
end
S.st.get = function(k)
	gets += 1
	return get0(k)
end
gets = 0
M.Sweep(pend.s, pend.ctx(), S.st)
S.st.get = get0
check("sweep resolves at most READMAX purchases", gets == M.READMAX and nkeys(pend.s.pmk.buy) == 3 and pend.s.cash == M.READMAX, gets)

-- 1c. the board: newest BOARD open lots; closed lots waiting to be collected don't crowd them out; at most PAGES reads
check("keys sort newest first", M.NewKey("gd", { now = 2000, id = function()
	return "1-a"
end }) < M.NewKey("gd", { now = 1000, id = function()
	return "1-a"
end }))
local BM = {}
for i = 1, 300 do -- 300 closed (sold out / cancelled) lots, the newest of all
	local k = M.NewKey("gd", { now = 5000 + i, id = function()
		return "30-c" .. i
	end })
	BM[k] = { id = k, uid = 30, c = 1, g = "steel", q = 0, px = 1, at = 5000 + i, st = i % 2 == 0 and "x" or "open" }
end
for i = 1, 250 do -- 250 open lots, older
	local k = M.NewKey("gd", { now = 1000 + i, id = function()
		return "31-o" .. i
	end })
	BM[k] = { id = k, uid = 31, c = 1, g = "steel", q = 5, px = 1, at = 1000 + i, st = "open" }
end
local sorted = {}
for k in pairs(BM) do
	table.insert(sorted, k)
end
table.sort(sorted)
local calls = 0
local function range(after)
	calls += 1
	local out = {}
	for _, k in ipairs(sorted) do
		if (after == nil or k > after) and #out < 200 then
			table.insert(out, { key = k, value = BM[k] })
		end
	end
	return true, out
end
local bd = M.Board(range)
check("board: 200 open lots", bd and #bd == M.BOARD, bd and #bd)
check("board: newest first, oldest open ones dropped", bd[1].at == 1250 and bd[#bd].at == 1051, bd[#bd] and bd[#bd].at)
check("board: no closed lots", (function()
	for _, a in ipairs(bd) do
		if a.st ~= "open" or a.q < 1 then
			return false
		end
	end
	return true
end)())
check("board: page cap", calls <= M.PAGES, calls)
calls = 0
for i = 1, 2000 do -- a flood of closed lots: still at most PAGES reads
	local k = M.NewKey("gd", { now = 9000 + i, id = function()
		return "32-z" .. i
	end })
	BM[k] = { id = k, uid = 32, c = 1, g = "steel", q = 0, px = 1, at = 9000 + i, st = "x" }
	table.insert(sorted, k)
end
table.sort(sorted)
bd = M.Board(range)
check("board: flood stays within page cap", calls == M.PAGES and bd and #bd == 0, calls)
check("board: read failure keeps the old board", M.Board(function()
	return false
end) == nil)

-- 2. lot keys and sale ids are GUIDs: a stale save loaded again can't reuse one
S = newStore()
local W = player(24, 1e6)
local stale = deep(W.s)
check("gid: list 1", (M.List(W.s, W.ctx(), S.st, "gd", 1, "steel", 10, 1)))
local k1 = M._keys(W.s.pmk.esc)[1]
W.s = deep(stale) -- the old save comes back (a server hop that lost the last save)
W.lc[1].steel += 10
check("gid: list 2 from the stale save", (M.List(W.s, W.ctx(), S.st, "gd", 1, "steel", 10, 1)))
local k2 = M._keys(W.s.pmk.esc)[1]
check("gid: new key", k1 ~= k2 and S.map[k1] and S.map[k2] and S.map[k1].uid == 24)
check("gid: seller from key", M.Seller(k1) == 24 and M.Seller("gd:1-2") == nil)
local X = player(25, 1e6)
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
local staleB = deep(X.s)
check("gid: buy 1", (M.Buy(X.s, X.ctx(), S.st, k1, 1, 7)))
X.s = deep(staleB)
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
check("gid: buy 2 from the stale save lands too", (M.Buy(X.s, X.ctx(), S.st, k1, 1, 7)) and nkeys(S.map[k1].sold) == 2 and S.map[k1].q == 8)
check("gid: two payouts in the inbox", S.q[24] and #S.q[24].q == 2)

-- 3. join window: actions refused, sweeps skipped
W.syncing, X.syncing = true, true
local okS, msgS = M.List(W.s, W.ctx(), S.st, "gd", 1, "steel", 1, 1)
check("sync: list refused", not okS and msgS == M.SYNC)
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
local cx = X.s.cash
check("sync: buy refused", not M.Buy(X.s, X.ctx(), S.st, k2, 1, 7) and X.s.cash == cx and S.map[k2].q == 10)
check("sync: cancel refused", not M.Cancel(W.s, W.ctx(), S.st, k2) and S.map[k2].st == "open")
local sv, cw = W.saves, W.s.cash
check("sync: sweep skipped", #M.Sweep(W.s, W.ctx(), S.st, { queue = true }) == 0 and W.saves == sv and W.s.cash == cw and #S.q[24].q == 2)
W.syncing, X.syncing = false, false
M.Sweep(W.s, W.ctx(), S.st, { queue = true })
check("sync: swept after the window", W.s.cash == cw + 2 * M.Net(1) and #S.q[24].q == 0, W.s.cash)

-- 4. a buy saves twice (before the lot, then the goods); the delivered payout isn't saved again
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
local sv0 = X.saves
check("saves: buy", (M.Buy(X.s, X.ctx(), S.st, k2, 2, 7)))
check("saves: two per buy", X.saves - sv0 == 2, X.saves - sv0)
check("saves: payout delivered", next(X.s.pmk.out) == nil and #S.q[24].q == 1)
-- a lost answer settled by a sweep: one save for the whole sweep
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
S.lose = true
check("saves: lost buy", (M.Buy(X.s, X.ctx(), S.st, k2, 1, 7)))
S.lose = false
sv0 = X.saves
M.Sweep(X.s, X.ctx(), S.st)
check("saves: one per sweep", X.saves - sv0 == 1 and next(X.s.pmk.buy) == nil and next(X.s.pmk.out) == nil, X.saves - sv0)
-- a delivery that failed stays owed and is retried (and saved) by the next sweep
X.s.fleet[1] = { id = 7, type = "truck", city = 1 }
S.qdown = true
check("saves: buy with inbox down", (M.Buy(X.s, X.ctx(), S.st, k2, 1, 7)) and next(X.s.pmk.out) ~= nil)
S.qdown = false
M.Sweep(X.s, X.ctx(), S.st)
check("saves: owed payout delivered later", next(X.s.pmk.out) == nil and #S.q[24].q == 3, #S.q[24].q)
-- the seller is paid each sale once, though the deliveries were never saved as delivered
local cw0 = W.s.cash
M.Sweep(W.s, W.ctx(), S.st, { queue = true })
X.s.pmk.out = deep({ resend = { id = next(S.q[24].done), to = 24, amt = 1, q = 1, g = "steel" } })
M.Sweep(X.s, X.ctx(), S.st) -- an unsaved delivery delivered again (its id is a tombstone now): ignored
M.Sweep(W.s, W.ctx(), S.st, { queue = true })
check("saves: redelivery not paid twice", W.s.cash == cw0 + M.Net(2) + M.Net(1) + M.Net(1), W.s.cash - cw0)

-- 6. net worth counts escrowed goods (like logistics center stock) and purchases being settled
local wv = { pmk = { esc = { a = { g = "steel", q = 10 }, b = { g = "beef", q = 0 }, c = { g = "nope", q = 5 } }, buy = { x = { amt = 100 }, y = { amt = 0 / 0 } } } }
check("worth: escrow + purchases", math.abs(M.Worth(wv) - (10 * Data.Goods.steel.price * 0.9 + 100)) < 1e-6, M.Worth(wv))
check("worth: escrow counted after listing", M.Worth(W.s) > 0)

-- DONEMAX: paid ids and inbox tombstones are capped, ids on a live lot always kept
local dn, live = {}, {}
for i = 1, M.DONEMAX + 500 do
	dn["d" .. i] = clock - i
end
dn.old = clock - M.KEEP - 1
dn.liveOld = clock - M.KEEP - 10
live.liveOld = true
live.d5400 = true
M._trim(dn, clock, M.KEEP, M.DONEMAX, live)
check("donemax: capped", nkeys(dn) == M.DONEMAX + 2, nkeys(dn))
check("donemax: newest kept, oldest and expired dropped", dn.d1 and not dn["d" .. (M.DONEMAX + 1)] and not dn.old)
check("donemax: live ids kept", dn.liveOld and dn.d5400)
local Y = player(26, 0)
M.S(Y.s)
for i = 1, M.DONEMAX + 100 do
	Y.s.pmk.done["s" .. i] = clock - i
end
Y.s.pmk.out.z = { id = "zz", to = 99, amt = 1 } -- something to sweep
M.Sweep(Y.s, Y.ctx(), S.st)
check("donemax: save's paid list capped by the sweep", nkeys(Y.s.pmk.done) == M.DONEMAX, nkeys(Y.s.pmk.done))
S.q[26] = { q = { { id = "n1", to = 26, amt = 5, q = 1, g = "steel" } }, done = {} }
for i = 1, M.DONEMAX + 100 do
	S.q[26].done["t" .. i] = clock - i
end
M.Sweep(Y.s, Y.ctx(), S.st, { queue = true })
check("donemax: inbox tombstones capped", nkeys(S.q[26].done) == M.DONEMAX and S.q[26].done.n1 ~= nil, nkeys(S.q[26].done))

print(("PMarket stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

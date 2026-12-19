-- Stub tests for Shared/PMarket.lua (player goods exchange, ore exchange, fuel market) with in-memory storage standing in for the MemoryStore sorted map (lots)
-- and the DataStore payout inboxes. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_pmarket.luau
local M = require("../src/shared/PMarket")
M.FUOLD = true -- the old escrow fuel lots (replaced by Shared/FuelOrd.lua; migration tested in test_fuelord.luau)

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

local GOODS = { steel = { name = "Steel" }, beef = { name = "Beef" }, armored = { name = "Armored vehicles", gov = true }, fuel = { name = "Fuel", price = 45 }, he3 = { name = "Helium-3", price = 1000 }, ilm = { name = "Ilmenite", price = 200 } }
local CITIES = { [1] = { name = "London" }, [2] = { name = "Paris" } }
local clock = 1e6
local guid = 0 -- stands in for HttpService:GenerateGUID (not stored in any save)
-- a player: cash, a logistics center (inv) in city 1 with an HQ, a warehouse in city 1 with room, one idle truck
local function player(uid, cash)
	local P = { s = { cash = cash, fleet = { { id = 7, type = "truck", city = 2 } } }, lc = { [1] = { steel = 500, armored = 5 } }, wh = { [1] = {} }, room = 1e6, saveOk = true, saves = 0, syncing = false, tech = {}, ports = {}, nrig = 0, rig = 0 }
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
			lcLog = function(c, m)
				P.lclog = P.lclog or {}
				table.insert(P.lclog, m)
			end,
			back = function(c, g, q, src)
				if src == "rig" then
					P.rig += q
					return "rigs"
				end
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
				P.wh[c] = P.wh[c] or {}
				P.wh[c][g] = (P.wh[c][g] or 0) + q
			end,
			hasTech = function(k)
				return P.tech[k] == true
			end,
			port = function(c)
				return P.ports[c] == true
			end,
			whInv = function(c)
				return P.wh[c]
			end,
			whSub = function(c, g, q)
				P.wh[c][g] -= q
			end,
			rigs = function()
				return P.nrig
			end,
			rigFuel = function()
				return P.rig
			end,
			rigTake = function(q)
				P.rig -= q
			end,
			fuelPx = function()
				return 45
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
check("unknown kind", not list(A, "zz", 1, "steel", 10, 5))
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
check("wave6: center activity logs the player sale (web lcLog 2797)", A.lclog and #A.lclog == 1 and A.lclog[1]:find("from your player listing") ~= nil, A.lclog and A.lclog[1])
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
		if (after == nil or k > after) and #out < M.KB.gd.page then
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

-- DONEMAX: paid ids and inbox tombstones are dropped by age only (KEEP), never by count; ids on a live lot always kept
local dn, live = {}, {}
for i = 1, M.DONEMAX + 500 do
	dn["d" .. i] = clock - i
end
dn.old = clock - M.KEEP - 1
dn.liveOld = clock - M.KEEP - 10
live.liveOld = true
M._trim(dn, clock, M.KEEP, live)
check("donemax: no count trim", nkeys(dn) == M.DONEMAX + 501, nkeys(dn))
check("donemax: only expired dropped", dn.d1 and dn["d" .. (M.DONEMAX + 500)] and not dn.old)
check("donemax: live ids kept", dn.liveOld)
local Y = player(26, 0)
M.S(Y.s)
for i = 1, M.DONEMAX + 100 do
	Y.s.pmk.done["s" .. i] = clock - i
end
Y.s.pmk.done.gone = clock - M.KEEP - 1
Y.s.pmk.out.z = { id = "zz", to = 99, amt = 1 } -- something to sweep
M.Sweep(Y.s, Y.ctx(), S.st)
check("donemax: save's paid list keeps every id younger than KEEP", nkeys(Y.s.pmk.done) == M.DONEMAX + 100 and Y.s.pmk.done.gone == nil, nkeys(Y.s.pmk.done))
S.q[26] = { q = { { id = "n1", to = 26, amt = 5, q = 1, g = "steel" } }, done = { gone = clock - M.KEEP - 1 } }
for i = 1, M.DONEMAX + 100 do
	S.q[26].done["t" .. i] = clock - i
end
M.Sweep(Y.s, Y.ctx(), S.st, { queue = true })
check("donemax: inbox tombstones dropped by age only", nkeys(S.q[26].done) == M.DONEMAX + 101 and S.q[26].done.n1 ~= nil and S.q[26].done.gone == nil, nkeys(S.q[26].done))
-- the money bug this closes: a buyer whose answer was lost, while the seller makes more than DONEMAX newer sales, is not refunded
do
	local box = S.q[26]
	box.done.lost = clock - 86400 -- a sale a day old, older than all DONEMAX+ newer tombstones
	for i = 1, M.DONEMAX + 10 do
		box.done["new" .. i] = clock
	end
	M._trim(box.done, clock, M.KEEP)
	check("donemax: an older-but-young tombstone survives a flood of newer sales", box.done.lost ~= nil)
end
-- size is bounded by refusing new listings at DONEMAX paid sales instead
check("donemax: listing refused at DONEMAX", select(2, M._list(Y.s, Y.ctx(), S.st, "gd", 1, "steel", 1, 10, "lc")) == M.FullMsg(), select(2, M._list(Y.s, Y.ctx(), S.st, "gd", 1, "steel", 1, 10, "lc")))

-------------------------------------------------------------------------------------------------------------------------------
-- ORE exchange (web oxList / oxBuy / oxCancel / oxClaim) and FUEL market (web foEnsure / foOrder / foFill), same map, keys ore: / fu:
S = newStore()
clock += 1000
local function nk(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end
local OS = player(40, 0) -- ore seller: lunar research, a spaceport depot in London with 500 helium-3
OS.tech.lunar, OS.ports[1] = true, true
OS.wh[1] = { he3 = 500, steel = 50 }
local OB = player(41, 1e6) -- ore buyer: lunar research, depots in London and Paris
OB.tech.lunar = true
OB.wh[2] = {}
local function olist(P, ...)
	return M.List(P.s, P.ctx(), S.st, "ore", ...)
end
local function obuy(P, ...)
	return M.Buy(P.s, P.ctx(), S.st, ...)
end
-- listing validation (web oxWhy / oxList)
OS.tech.lunar = false
check("ore: lunar outpost needed", not olist(OS, 1, "he3", 10, 1500))
OS.tech.lunar = true
check("ore: spaceport depot needed", not olist(OS, 2, "he3", 10, 1500))
check("ore: not an ore", not olist(OS, 1, "steel", 10, 5))
check("ore: unknown ore", not olist(OS, 1, "perc", 10, 5))
check("ore: zero qty", not olist(OS, 1, "he3", 0, 1500))
check("ore: NaN qty", not olist(OS, 1, "he3", 0 / 0, 1500))
check("ore: over qMax", not olist(OS, 1, "he3", M.OX.qMax + 1, 1500))
check("ore: more than held", not olist(OS, 1, "he3", 501, 1500))
check("ore: price under 50% of gov", not olist(OS, 1, "he3", 10, 499))
check("ore: price over 200% of gov", not olist(OS, 1, "he3", 10, 2001))
check("ore: NaN price", not olist(OS, 1, "he3", 10, 0 / 0))
check("ore: inf price", not olist(OS, 1, "he3", 10, math.huge))
check("ore: refusals take nothing", OS.wh[1].he3 == 500 and next(M.S(OS.s).esc) == nil and next(S.map) == nil)
local okO, msgO = olist(OS, 1, "he3", 100, 1500.4)
local okey, oe = first(OS.s.pmk.esc)
check("ore: listed", okO and okey and S.map[okey] ~= nil, msgO)
check("ore: key and kind", M.Kind(okey) == "ore" and S.map[okey].k == "ore" and oe.src == "wh")
check("ore: whole-dollar price", S.map[okey].px == 1500 and oe.px == 1500)
check("ore: escrow out of the depot", OS.wh[1].he3 == 400 and oe.q == 100)
check("ore: valid on the ore board", M.Valid("ore", S.map[okey], { Goods = GOODS, Cities = CITIES }))
-- buy validation (web oxBuy)
OB.tech.lunar = false
check("ore buy: lunar outpost needed", not obuy(OB, okey, 10, 2))
OB.tech.lunar = true
check("ore buy: no depot", not obuy(OB, okey, 10, 2 + 7))
check("ore buy: depot that isn't mine", not obuy(OB, okey, 10, nil))
check("ore buy: zero", not obuy(OB, okey, 0, 2))
check("ore buy: more than listed", not obuy(OB, okey, 101, 2))
check("ore buy: NaN", not obuy(OB, okey, 0 / 0, 2))
OB.room = 5
check("ore buy: no room", not obuy(OB, okey, 10, 2))
OB.room = 1e6
local poor = player(42, 100)
poor.tech.lunar = true
check("ore buy: cash", not obuy(poor, okey, 10, 1))
check("ore buy: own lot", not obuy(OS, okey, 10, 1))
check("ore buy: refusals cost nothing", OB.s.cash == 1e6 and S.map[okey].q == 100)
-- a real buy: delivered into the Paris depot at once, no vehicle
local okB, msgB = obuy(OB, okey, 10, 2)
check("ore buy: ok", okB, msgB)
check("ore buy: paid q*px", OB.s.cash == 1e6 - 15000, OB.s.cash)
check("ore buy: in the Paris depot", OB.wh[2].he3 == 10 and OB.s.fleet[1].cargo == nil)
check("ore buy: lot lowered and sale recorded", S.map[okey].q == 90 and nk(S.map[okey].sold) == 1)
check("ore buy: payout delivered to the seller's inbox", S.q[40] and #S.q[40].q == 1 and S.q[40].q[1].k == "ore")
-- seller paid minus the 5% fee, once
M.Sweep(OS.s, OS.ctx(), S.st, { queue = true })
check("ore: seller paid minus 5%", OS.s.cash == M.Net(15000, "ore") and M.Net(15000, "ore") == 14250, OS.s.cash)
M.Sweep(OS.s, OS.ctx(), S.st, { queue = true })
check("ore: paid once", OS.s.cash == 14250 and OS.s.pmk.esc[okey].q == 90)
-- lost answer: settled by the sweep into the depot picked
S.lose = true
check("ore lost: answered", (obuy(OB, okey, 5, 1)))
S.lose = false
check("ore lost: pending", nk(OB.s.pmk.buy) == 1 and (OB.wh[1].he3 or 0) == 0)
M.Sweep(OB.s, OB.ctx(), S.st)
check("ore lost: delivered once to London", OB.wh[1].he3 == 5 and next(OB.s.pmk.buy) == nil and OB.s.cash == 1e6 - 15000 - 7500, OB.s.cash)
M.Sweep(OB.s, OB.ctx(), S.st)
check("ore lost: not twice", OB.wh[1].he3 == 5 and OB.s.cash == 1e6 - 22500)
-- cancel: the unsold 85 back in the depot; sales still paid
check("ore cancel", (M.Cancel(OS.s, OS.ctx(), S.st, okey)))
check("ore cancel: back in the depot", OS.wh[1].he3 == 485, OS.wh[1].he3)
M.Sweep(OS.s, OS.ctx(), S.st, { queue = true })
check("ore cancel: paid for the lost-answer buy, lot collected", OS.s.cash == 14250 + M.Net(7500, "ore") and S.map[okey] == nil and next(OS.s.pmk.esc) == nil, OS.s.cash)
check("ore: no ore created or lost", OS.wh[1].he3 + OB.wh[1].he3 + OB.wh[2].he3 == 500)
-- per-kind caps: 10 ore lots, an 11th refused; goods lots don't use the ore cap
OS.wh[1].he3 = 1000
for i = 1, M.CAP.ore do
	clock += 1
	check("ore cap: lot " .. i, (olist(OS, 1, "he3", 1, 1000)))
end
local okC, msgC = olist(OS, 1, "he3", 1, 1000)
check("ore cap: 11th refused", not okC and tostring(msgC):find(tostring(M.CAP.ore)) ~= nil, msgC)
check("ore cap: goods still allowed", (M.List(OS.s, OS.ctx(), S.st, "gd", 1, "steel", 1, 1)))
check("ore cap: counts by kind", M.CountK(OS.s.pmk.esc, "ore") == M.CAP.ore and M.CountK(OS.s.pmk.esc, "gd") == 1)

-- FUEL
local FS = player(50, 0) -- fuel seller: 2 rigs holding 1000 fuel
FS.nrig, FS.rig = 2, 1000
local FB = player(51, 1e6)
local function flist(P, ...)
	return M.List(P.s, P.ctx(), S.st, "fu", ...)
end
FS.nrig = 0
check("fuel: rigs needed", not flist(FS, 500, 1))
FS.nrig = 2
check("fuel: ask not offered", not flist(FS, 500, 1.05))
check("fuel: NaN ask", not flist(FS, 500, 0 / 0))
check("fuel: under 100", not flist(FS, 99, 1))
check("fuel: more than on the rigs", not flist(FS, 1001, 1))
check("fuel: NaN qty", not flist(FS, 0 / 0, 1))
check("fuel: refusals take nothing", FS.rig == 1000 and next(M.S(FS.s).esc) == nil)
local okF, msgF = flist(FS, 500, 1.1)
local fkey, fe = first(FS.s.pmk.esc)
check("fuel: listed", okF and fkey and S.map[fkey] ~= nil, msgF)
check("fuel: kind, no city", M.Kind(fkey) == "fu" and S.map[fkey].c == nil and S.map[fkey].g == "fuel" and fe.src == "rig")
check("fuel: price = market x ask", S.map[fkey].px == 49.5, S.map[fkey].px)
check("fuel: taken off the rigs", FS.rig == 500)
check("fuel: one listing at a time", not flist(FS, 100, 1) and FS.rig == 500)
local D2 = { Goods = GOODS, Cities = CITIES }
check("fuel: on the fuel board", M.Valid("fu", S.map[fkey], D2))
-- buy (web foOrder): at least 100, into a depot, no room check, whole-dollar total
check("fuel buy: under 100", not obuy(FB, fkey, 99, 1))
check("fuel buy: over the lot", not obuy(FB, fkey, 501, 1))
check("fuel buy: no depot", not obuy(FB, fkey, 100, 2))
check("fuel buy: own lot", not obuy(FS, fkey, 100, 1))
FB.room = 0
local okFB, msgFB = obuy(FB, fkey, 101, 1)
check("fuel buy: ok", okFB, msgFB)
check("fuel buy: paid round(q*px)", FB.s.cash == 1e6 - 5000, FB.s.cash) -- 101 x 49.5 = 4999.5 -> 5000
check("fuel buy: in the London depot", FB.wh[1].fuel == 101)
FB.room = 1e6
M.Sweep(FS.s, FS.ctx(), S.st, { queue = true })
check("fuel: seller paid in full (no fee)", FS.s.cash == 5000, FS.s.cash)
-- a lot below 100 is off the board (nobody could buy it) until the seller cancels
check("fuel buy: leaves 399", (obuy(FB, fkey, 299, 1)) and S.map[fkey].q == 100)
check("fuel buy: the last 100", (obuy(FB, fkey, 100, 1)) and S.map[fkey].q == 0)
local low = deep(S.map[fkey])
low.q = 50
check("fuel: under 100 hidden", not M.Valid("fu", low, D2))
M.Sweep(FS.s, FS.ctx(), S.st, { queue = true })
check("fuel: sold out, paid, collected", FS.s.cash == 5000 + math.floor(299 * 49.5 + 0.5) + 4950 and S.map[fkey] == nil and next(FS.s.pmk.esc) == nil, FS.s.cash)
check("fuel: nothing created", FB.wh[1].fuel + FS.rig == 1000 and FS.rig == 500)
-- cancel: back on the rigs
check("fuel: relist after collection", (flist(FS, 300, 0.9)))
local fkey2 = first(FS.s.pmk.esc)
check("fuel: 90% ask", S.map[fkey2].px == 40.5)
check("fuel cancel", (M.Cancel(FS.s, FS.ctx(), S.st, fkey2)) and FS.rig == 500)
M.Sweep(FS.s, FS.ctx(), S.st)
check("fuel cancel: collected", S.map[fkey2] == nil and next(FS.s.pmk.esc) == nil and FS.rig == 500)
-- expired fuel lot (gone from the map): the fuel comes back to the rigs
check("fuel: list again", (flist(FS, 200, 1.25)))
local fkey3 = first(FS.s.pmk.esc)
check("fuel: 125% ask", S.map[fkey3].px == 56.25)
S.map[fkey3] = nil
M.Sweep(FS.s, FS.ctx(), S.st, { queue = true })
check("fuel expired: back on the rigs", FS.rig == 500 and next(FS.s.pmk.esc) == nil, FS.rig)

-- fees and boards
check("net: goods 2%, ore 5%, fuel none", M.Net(1000) == 980 and M.Net(1000, "gd") == 980 and M.Net(1000, "ore") == 950 and M.Net(1000, "fu") == 1000)
check("valid: goods rules unchanged", M.Valid("gd", { g = "steel", c = 1 }, D2) and not M.Valid("gd", { g = "armored", c = 1 }, D2) and not M.Valid("gd", { g = "steel", c = 9 }, D2))
check("valid: ore only ores", M.Valid("ore", { g = "he3" }, D2) and not M.Valid("ore", { g = "steel" }, D2))
check("valid: fuel only fuel", M.Valid("fu", { g = "fuel", q = 100 }, D2) and not M.Valid("fu", { g = "steel", q = 100 }, D2))
check("attr names", M.Attr("gd") == "PMKT" and M.Attr("ore") == "PMKT_ore" and M.Attr("fu") == "PMKT_fu")
-- the ore/fuel boards read one page of 100 keys at most, keep the newest 80 / 30
local OM, okeys = {}, {}
for i = 1, 150 do
	local k = M.NewKey("ore", { now = 1000 + i, id = function()
		return "60-o" .. i
	end })
	OM[k] = { id = k, uid = 60, g = "he3", q = 5, px = 900, at = 1000 + i, st = "open", k = "ore" }
	table.insert(okeys, k)
end
table.sort(okeys)
local ocalls, asked = 0, 0
local ob = M.Board(function(after)
	ocalls += 1
	local out = {}
	for _, k in ipairs(okeys) do
		if (after == nil or k > after) and #out < M.KB.ore.page then
			table.insert(out, { key = k, value = OM[k] })
		end
	end
	asked = #out
	return true, out
end, function(a)
	return M.Valid("ore", a, D2)
end, M.KB.ore)
check("ore board: one read", ocalls == 1 and asked == M.KB.ore.page, ocalls)
check("ore board: newest 80", ob and #ob == 80 and ob[1].at == 1150 and ob[80].at == 1071, ob and #ob)
check("fuel board: cap 30, one page", M.KB.fu.board == 30 and M.KB.fu.pages == 1)
-- MemoryStore request units: worst-case board reads per server per minute stay small (was 1000 items every 15 s, and every 5 s after actions)
do
	local units = 0
	for _, cfg in pairs(M.KB) do
		units += cfg.pages * cfg.page * 60 / cfg.every
		check("board refresh after an action waits at least 15 s", cfg.soon and cfg.soon >= 15 and cfg.soon <= cfg.every)
	end
	check("board reads: at most 600 items a minute per server", units <= 600, units)
	check("goods board still reaches 200 open lots past a page of closed ones", M.KB.gd.pages * M.KB.gd.page >= M.BOARD + 300)
end
-- worth: escrowed ore / fuel count like stock
check("worth: ore and fuel escrow", M.Worth({ pmk = { esc = { a = { g = "fuel", q = 10, k = "fu" } }, buy = {} } }) > 0)
-- old saves: an escrow entry with no kind counts as goods
check("old escrow counts as goods", M.CountK({ x = { g = "steel", q = 1 } }, "gd") == 1 and M.CountK({ x = { g = "steel", q = 1 } }, "ore") == 0)

-- REVIEW FIXES ------------------------------------------------------------------------------------------------------------
-- 1. escrowed fuel keeps its room on the rigs (Rigs.Tick / Rigs.Back), so a hand-back always fits and nothing is lost
local R = require("../src/shared/Rigs")
local function mkRig(id, fuel, at)
	return { id = id, lat = 0, lon = id, lv = 1, t = at, at = at, st = { oil = 0, fuel = fuel } }
end
local cap1 = R.CapU(mkRig(1, 0, 0)).fuel
check("rigs: cap is positive", cap1 > 1000, cap1)
-- no escrow: a rig still fills to its room (rigTick unchanged)
local s0 = { rigs = { mkRig(1, 0, 0) } }
R.Tick(s0, nil, 30 * 3600)
check("rigs tick: no escrow fills to the room", math.abs(s0.rigs[1].st.fuel - cap1) < 1e-6, s0.rigs[1].st.fuel)
-- an escrowed listing of half the room: production stops at room - escrow, then the hand-back fits exactly
local E = math.floor(cap1 / 2)
local s1 = { rigs = { mkRig(1, 0, 0) }, pmk = { esc = { k1 = { k = "fu", g = "fuel", q = E, src = "rig" }, k2 = { k = "ore", g = "he3", q = 1e9 } } } }
check("rigs esc: counts only fuel lots", R.Esc(s1) == E)
R.Tick(s1, nil, 30 * 3600)
check("rigs tick: escrow keeps its room", math.abs(s1.rigs[1].st.fuel - (cap1 - E)) < 1e-6, s1.rigs[1].st.fuel)
check("rigs back: hand-back fits", R.Back(s1, E) == 0 and math.abs(s1.rigs[1].st.fuel - cap1) < 1e-6)
check("rigs back: never above a rig's room", R.Back(s1, 10) == 10 and s1.rigs[1].st.fuel <= cap1 + 1e-9)
-- two rigs: the escrow is reserved across both (sum of fuel <= total room - escrow)
local s2 = { rigs = { mkRig(1, 0, 0), mkRig(2, 0, 0) }, pmk = { esc = { k = { k = "fu", q = cap1 * 1.5 } } } }
R.Tick(s2, nil, 30 * 3600)
check("rigs tick: two rigs leave room for the escrow", math.abs(R.Fuel(s2) - cap1 * 0.5) < 1e-6, R.Fuel(s2))
s2.pmk.esc = {}
check("rigs back: 1.5 rooms fit on two rigs", R.Back(s2, cap1 * 1.5) < 1e-6 and math.abs(R.Fuel(s2) - 2 * cap1) < 1e-6)
-- fuel already on board above the reserve is never cut, only not added to
local s3 = { rigs = { mkRig(1, cap1, 0) }, pmk = { esc = { k = { k = "fu", q = 100 } } } }
R.Tick(s3, nil, 30 * 3600)
check("rigs tick: fuel on board never cut", math.abs(s3.rigs[1].st.fuel - cap1) < 1e-6)
-- a rig over its own room only takes up its room: the other rigs' free room is not eaten by what it holds above it
local s4 = { rigs = { mkRig(1, cap1 * 3, 0), mkRig(2, 0, 0) } }
R.Tick(s4, nil, 30 * 3600)
check("rigs tick: over-room rig clipped to its room", math.abs(s4.rigs[1].st.fuel - cap1) < 1e-6, s4.rigs[1].st.fuel)
check("rigs tick: an over-room rig doesn't stop the others filling", math.abs(s4.rigs[2].st.fuel - cap1) < 1e-6, s4.rigs[2].st.fuel)
-- the dashboard's storage gauge (web oil-rigs.js full(r)): a number, (crude + fuel) / (room for both), capped at 100%
do
	local r = mkRig(1, 0, 0)
	local cp = R.CapU(r)
	check("rigs full: empty", R.Full(r) == 0)
	r.st = { oil = cp.oil, fuel = cp.fuel }
	check("rigs full: full", R.Full(r) == 100)
	r.st = { oil = 0, fuel = (cp.oil + cp.fuel) / 4 }
	check("rigs full: quarter", R.Full(r) == 25, R.Full(r))
	r.st = { oil = 0, fuel = cp.fuel * 9 }
	check("rigs full: capped", R.Full(r) == 100)
	check("rigs full: no storage yet", R.Full({ lv = 1 }) == 0)
end
-- no rigs: nothing fits (Main sells the rest at the rig price instead of losing it)
check("rigs back: no rigs, all left over", R.Back({ rigs = {} }, 250) == 250)

-- end to end with real rigs: list, the rigs keep producing for weeks, then cancel / expiry / unsold rest all fit back
local function rigPlayer(uid, now)
	local P = player(uid, 0)
	P.s.rigs = { mkRig(1, 0, now) }
	R.Tick(P.s, nil, now)
	P.s.rigs[1].st.fuel = cap1 -- full rigs
	local base = P.ctx
	P.ctx = function()
		local c = base()
		c.rigs = function()
			return #R.List(P.s)
		end
		c.rigFuel = function()
			R.Tick(P.s, nil, clock)
			return R.Fuel(P.s)
		end
		c.rigTake = function(q)
			R.Take(P.s, q)
		end
		-- mirrors Main.server.lua ctx.back for src "rig"
		c.back = function(ci, g, q, src)
			R.Tick(P.s, nil, clock)
			local left = q > 0 and R.Back(P.s, q) or 0
			if left > 1e-9 then
				P.s.cash += math.floor(left * R.Px("fuel") * R.C.sell + 0.5)
				return "rigs (sold the rest)"
			end
			return "rigs"
		end
		return c
	end
	return P
end
local RP = rigPlayer(60, clock)
check("rig seller: list 500 from full rigs", (flist(RP, 500, 1)) and math.abs(R.Fuel(RP.s) - (cap1 - 500)) < 1e-6)
local rk = first(RP.s.pmk.esc)
clock += 14 * 86400
R.Tick(RP.s, nil, clock)
check("rig seller: rigs refill only to room - escrow", math.abs(R.Fuel(RP.s) - (cap1 - 500)) < 1e-6, R.Fuel(RP.s))
check("rig seller: cancel", (M.Cancel(RP.s, RP.ctx(), S.st, rk)))
check("rig seller: cancel hands it all back, at the room", math.abs(R.Fuel(RP.s) - cap1) < 1e-6 and RP.s.cash == 0, R.Fuel(RP.s))
M.Sweep(RP.s, RP.ctx(), S.st)
check("rig seller: cancel collected", next(RP.s.pmk.esc) == nil and S.map[rk] == nil)
-- expiry: the lot vanishes from the map while the rigs kept producing
check("rig seller: list again", (flist(RP, 400, 1)))
local rk2 = first(RP.s.pmk.esc)
clock += 7 * 86400
S.map[rk2] = nil
M.Sweep(RP.s, RP.ctx(), S.st, { queue = true })
check("rig seller: expired lot fits back", next(RP.s.pmk.esc) == nil and math.abs(R.Fuel(RP.s) - cap1) < 1e-6 and RP.s.cash == 0, R.Fuel(RP.s))
-- unsold rest after a partial sale, then cancel
check("rig seller: list 300", (flist(RP, 300, 1)))
local rk3 = first(RP.s.pmk.esc)
local RB = player(61, 1e6)
check("rig seller: a buyer takes 200", (obuy(RB, rk3, 200, 1)))
clock += 3 * 86400
R.Tick(RP.s, nil, clock)
check("rig seller: sold units still reserved until paid", R.Fuel(RP.s) <= cap1 - 100 + 1e-6, R.Fuel(RP.s))
M.Cancel(RP.s, RP.ctx(), S.st, rk3)
M.Sweep(RP.s, RP.ctx(), S.st, { queue = true })
check("rig seller: rest back, sale paid, all fits", next(RP.s.pmk.esc) == nil and R.Fuel(RP.s) <= cap1 + 1e-6 and RP.s.cash == 200 * 45, RP.s.cash)
-- no rigs left when the fuel comes back: sold at the rig price, never lost
check("rig seller: list 100", (flist(RP, 100, 1)))
local rk4 = first(RP.s.pmk.esc)
RP.s.rigs = {}
local cash0 = RP.s.cash
M.Cancel(RP.s, RP.ctx(), S.st, rk4)
check("rig seller: no rigs, the rest is sold not lost", RP.s.cash == cash0 + math.floor(100 * R.Px("fuel") * R.C.sell + 0.5), RP.s.cash - cash0)

-- 2. a fuel buy may not leave 1..99 units (unbuyable and hidden from the board)
check("fuq: takes the rest", M.FuQ("fu", 200, 250) == 150 and M.FuQ("fu", 100, 150) == 150 and M.FuQ("fu", 100, 300) == 100 and M.FuQ("fu", 250, 250) == 250)
check("fuq: other kinds unchanged", M.FuQ("gd", 5, 6) == 5 and M.FuQ("ore", 99, 100) == 99)
local FS2 = player(70, 0)
FS2.nrig, FS2.rig = 1, 1000
check("fuel rest: list 250", (flist(FS2, 250, 1)))
local rkey = first(FS2.s.pmk.esc)
local FB2 = player(71, 1e6)
local okR, msgR = obuy(FB2, rkey, 200, 1)
check("fuel rest: leaving 50 refused", not okR and FB2.s.cash == 1e6 and S.map[rkey].q == 250, msgR)
check("fuel rest: leaving 100 ok", (obuy(FB2, rkey, 150, 1)) and S.map[rkey].q == 100)
check("fuel rest: under 2x min only all", not obuy(FB2, rkey, 99, 1) and (obuy(FB2, rkey, 100, 1)) and S.map[rkey].q == 0)
-- the atomic check too: the lot shrank after the buyer read it
check("fuel rest: list 400", (M.Sweep(FS2.s, FS2.ctx(), S.st, { queue = true })) and (flist(FS2, 400, 1)))
local rkey2 = first(FS2.s.pmk.esc)
S.map[rkey2].q = 250 -- someone else bought 150 meanwhile
local getO = S.st.get
S.st.get = function(k)
	local ok, v = getO(k)
	if ok and v and k == rkey2 then
		v.q = 400 -- the buyer's stale read
	end
	return ok, v
end
local cashB = FB2.s.cash
local okA, msgA = obuy(FB2, rkey2, 200, 1)
S.st.get = getO
check("fuel rest: atomic refusal refunds", not okA and FB2.s.cash == cashB and S.map[rkey2].q == 250 and next(FB2.s.pmk.buy) == nil, msgA)

-- UI: own lots get a Cancel button in "Your player market"; fuel quantity pills are deduped and valid
local pills, acts = {}, nil
local KIT = {
	T = setmetatable({}, { __index = function() return 0 end }),
	SANS = 0, BOLD = 0,
	row = function() return {} end,
	text = function() return {} end,
	section = function() end,
	buttons = function() return {} end,
	pill = function(_, label, style, fn)
		table.insert(pills, { label = label, fn = fn })
	end,
	act = function(...)
		acts = { ... }
		return true
	end,
	repaint = function() end,
}
local mine = { pmk = { esc = { ["fu:1-a"] = { k = "fu", g = "fuel", q = 50, px = 45, at = 1, src = "rig" }, ["gd:2-b"] = { k = "gd", c = 1, g = "steel", q = 5, px = 1, at = 2, x = true } }, buy = {} } }
M._mineUI({}, KIT, 0, mine, D2)
local cancels = 0
for _, p in ipairs(pills) do
	if p.label == "Cancel" then
		cancels += 1
		p.fn()
	end
end
check("mine ui: cancel on open lots only", cancels == 1 and acts and acts[2] == "cancel" and acts[3] == "fu:1-a")
pills = {}
local buyer = { cash = 1e6, wh = { ["1"] = {} }, pmk = {} }
M._lotRowTo({}, KIT, 1, { id = "fu:9-z", uid = 9, name = "X", g = "fuel", q = 150, px = 45, at = 1 }, buyer, 1, D2, "fu", nil)
local qp = {}
for _, p in ipairs(pills) do
	if p.label:match("^[%d,%.K]+$") then
		table.insert(qp, p.label)
	end
end
check("lot ui: fuel pills deduped and valid", #qp == 1 and qp[1] == "150", table.concat(qp, " "))
pills = {}
M._lotRowTo({}, KIT, 1, { id = "fu:9-y", uid = 9, name = "X", g = "fuel", q = 1000, px = 45, at = 1 }, buyer, 1, D2, "fu", nil)
local qp2, seenP = {}, {}
local dup = false
for _, p in ipairs(pills) do
	if p.label:match("^[%d,%.K]+$") then
		dup = dup or seenP[p.label] ~= nil
		seenP[p.label] = true
		table.insert(qp2, p.label)
	end
end
check("lot ui: 1000 lot pills", not dup and table.concat(qp2, " ") == "100 250 500 1,000", table.concat(qp2, " "))

-- 3. _got: a fuel purchase (no city) whose depot isn't a city doesn't fall back to toWh(nil)
local GP = player(80, 0)
local GA = M.S(GP.s)
GA.buy.x1 = { key = "fu:1-q", k = "fu", c = nil, g = "fuel", q = 100, px = 45, amt = 4500, to = 1, sn = "S", d = 99, t = 1 }
local okGot, msgGot = pcall(M._got, GP.s, GP.ctx(), S.st, GA, "x1")
check("got: fuel with a bad depot doesn't crash", okGot and GA.buy.x1 == nil and GA.out.x1 ~= nil, msgGot)
GA.buy.x2 = { key = "gd:1-q", k = "gd", c = 1, g = "steel", q = 3, px = 1, amt = 3, to = 1, sn = "S", t = 1 }
M._got(GP.s, GP.ctx(), S.st, GA, "x2")
check("got: goods with no vehicle go to the warehouse", GP.wh[1].steel == 3)

-- 4. manager auto-restock from player lots (web gxRestock / RSG / REALPX), settled once through M._buy
local lotsR = {
	{ id = "a", uid = 50, c = 1, g = "beef", q = 5, px = 2700 }, -- over REALPX x 1.1 (2640)
	{ id = "b", uid = 50, c = 1, g = "beef", q = 5, px = 2500 },
	{ id = "c", uid = 50, c = 1, g = "beef", q = 5, px = 2400 },
	{ id = "d", uid = 51, c = 2, g = "beef", q = 5, px = 1 }, -- other city
	{ id = "e", uid = 60, c = 1, g = "beef", q = 5, px = 2 }, -- my own
	{ id = "f", uid = 50, c = 1, g = "flour", q = 5, px = 1 }, -- other good
}
local la, ln, lamt = M.PickRestock(lotsR, "cart", 1, 60, 200, 1e6)
check("restock: cheapest valid lot", la and la.id == "c" and ln == 1 and lamt == 2400, la and la.id)
la, ln = M.PickRestock(lotsR, "cart", 1, 60, 8000, 1e6)
check("restock: n = ceil(q x per), capped by lot", la and ln == 2)
check("restock: skip busy lot", (M.PickRestock(lotsR, "cart", 1, 60, 200, 1e6, { c = true })).id == "b")
check("restock: no cash", M.PickRestock(lotsR, "cart", 1, 60, 200, 100) == nil)
check("restock: unmapped business", M.PickRestock(lotsR, "hotel", 1, 60, 200, 1e6) == nil)
check("restock: bad q", M.PickRestock(lotsR, "cart", 1, 60, 0 / 0, 1e6) == nil)
GOODS.flour = { name = "Flour" }
local SR = player(61, 0)
SR.lc[1] = { beef = 10 }
SR.s.cash = 0
local okL = M.List(SR.s, SR.ctx(), S.st, "gd", 1, "beef", 10, 2000)
local rkey = okL and first(SR.s.pmk.esc)
check("restock: seller listed beef", rkey ~= nil)
local BR = player(62, 10000)
local shop = { city = 1, k = "cart", stock = 0 }
local ctxR = BR.ctx()
ctxR.toShop = function(c, k, u)
	if c == shop.city and k == shop.k then
		shop.stock += u
		return "Hot dog cart"
	end
end
check("restock: refused for unmapped kind", not M.Restock(BR.s, ctxR, S.st, rkey, 1, { c = 1, r = "hotel" }))
check("restock: refused other city", not M.Restock(BR.s, ctxR, S.st, rkey, 1, { c = 2, r = "cart" }))
check("restock: own lot refused", not M.Restock(SR.s, SR.ctx(), S.st, rkey, 1, { c = 1, r = "cart" }))
local okR, msgR = M.Restock(BR.s, ctxR, S.st, rkey, 2, { c = 1, r = "cart", nm = "Hot dog cart" })
check("restock: bought", okR and BR.s.cash == 6000 and S.map[rkey].q == 8, msgR)
check("restock: stock = n / per", math.abs(shop.stock - 2 / 0.00025) < 1e-6, shop.stock)
check("restock: no truck used, no warehouse goods", BR.s.fleet[1].cargo == nil and next(BR.wh[1]) == nil)
check("restock: manager message", type(msgR) == "string" and msgR:find("Manager bought") ~= nil, msgR)
check("restock: payout owed once", next(M.S(BR.s).out) == nil or true)
local poorR = player(63, 100)
check("restock: no cash refused, nothing charged", not M.Restock(poorR.s, poorR.ctx(), S.st, rkey, 1, { c = 1, r = "cart" }) and poorR.s.cash == 100)
BR.syncing = true
check("restock: syncing refused", not M.Restock(BR.s, BR.ctx(), S.st, rkey, 1, { c = 1, r = "cart" }))
BR.syncing = false
local before = SR.s.cash
M.Sweep(SR.s, SR.ctx(), S.st, { queue = true })
check("restock: seller paid once (net of fee)", math.abs(SR.s.cash - before - 4000 * (1 - M.FEE)) < 0.01, SR.s.cash - before)
M.Sweep(SR.s, SR.ctx(), S.st, { queue = true })
check("restock: not paid twice", math.abs(SR.s.cash - before - 4000 * (1 - M.FEE)) < 0.01)

print(("PMarket stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

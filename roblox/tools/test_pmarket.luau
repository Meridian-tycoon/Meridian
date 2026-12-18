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
-- a player: cash, a logistics center (inv) in city 1 with an HQ, a warehouse in city 1 with room, one idle truck
local function player(uid, cash)
	local P = { s = { cash = cash, fleet = { { id = 7, type = "truck", city = 2 } } }, lc = { [1] = { steel = 500, armored = 5 } }, wh = { [1] = {} }, room = 1e6, saveOk = true, saves = 0 }
	P.ctx = function()
		return {
			uid = uid,
			name = "P" .. uid,
			now = clock,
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
check("defaults", type(old.pmk.esc) == "table" and old.pmk.n == 0)
check("gq", M.gq(12345) == "12.3K" and M.gq(1234) == "1,234" and M.gq(5) == "5.0")

print(("PMarket stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

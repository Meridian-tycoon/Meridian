-- Stub tests for the Oil Rush (Oil Shock) weekly event credit (web wevAdd("oil") in rigSell, fxDeliver and foFill; wevSale/wevBuy ledger):
-- rig fuel sold (Rigs sell / fxdel) and fuel sold to another player (PMarket fuel lots) score for the seller, net of the seller's market
-- fuel buys; oil and fuel bought from a player go on the buyer's ledger, so a buy-and-resell loop scores nothing.
-- Bazaar.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument and
-- loaded with loadstring + setfenv into a stub environment (stub Retail, controllable os.time). Rigs.lua and PMarket.lua load as plain
-- modules; their Bazaar hooks (R.EvSale, M.EvHook) are pointed at the stubbed Bazaar.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_oilrush.luau -a "$(cat roblox/src/shared/Bazaar.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Bazaar.lua source as an argument (see header)")

local Data = require("../src/shared/GameData")
local R = require("../src/shared/Rigs")
local M = require("../src/shared/PMarket")
M.FUOLD = true -- old escrow fuel lots (credit rules still apply to sales made on them before the migration)

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function near(a, b)
	return math.abs(a - b) < 1e-6
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local Stubs = { GameData = Data, Retail = { RIVALS = {}, RIVAL_START = {}, CARTS = {}, RivalsIn = function()
	return {}
end } }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f = assert(loadstring(src, "=Bazaar"))
setfenv(f, env)
local B = f()

-- the hooks go to the stubbed Bazaar (on Roblox they require Shared/Bazaar)
R.EvSale = function(s, v)
	B.Sale(s, "fuel", v)
end
M.EvHook = function(s, a, g, v)
	B[a](s, g, v)
end

-- find an Oil Shock week, and a week with another event
local oilT, otherT
for h = 0, 24 * 7 * 12 do
	local t = 1.8e9 + h * 3600
	local c = B.EvCur(t)
	if c and c.e.k == "oil" and not oilT then
		oilT = t
	elseif c and c.e.k ~= "oil" and not otherT then
		otherT = t
	end
end
assert(oilT and otherT, "no Oil Shock week found")
clock = oilT
local function score(s)
	local c = B.EvCur(clock)
	return (s.evt and s.evt.s and s.evt.s[tostring(c.w)]) or 0
end

local function mkRig(id, fuel)
	return { id = id, lat = 0, lon = id, lv = 1, t = os.time(), at = os.time(), st = { oil = 0, fuel = fuel }, n = "Rig " .. id }
end

-- ---------- rig sale (web rigSell) ----------
do
	local s = { cash = 0, rigs = { mkRig(1, 1000) } }
	local ok, msg = R.Act(s, "sell", 1)
	check("rig sell ok", ok, msg)
	check("rig sell scores the sale", s.cash > 0 and near(score(s), s.cash / 1000), score(s))
	-- net of market fuel buys this week
	local s2 = { cash = 0, rigs = { mkRig(1, 1000) } }
	B.Bought(s2, "fuel", 10000)
	R.Act(s2, "sell", 1)
	check("rig sell net of market fuel buys", near(score(s2), (s2.cash - 10000) / 1000), score(s2))
	check("rig sell: the buy is used up", (s2.evt.nx.b.fuel or 0) == 0)
	-- empty rig: nothing sold, nothing scored
	local s3 = { cash = 0, rigs = { mkRig(1, 0) } }
	check("rig sell empty refused", not R.Act(s3, "sell", 1) and score(s3) == 0)
end

-- ---------- export contract delivery (web fxDeliver) ----------
do
	local s = { cash = 0, rigs = { mkRig(1, 1000) }, fx = { of = { { id = 7, co = "Petro Co", q = 100, px = 50 } } } }
	local ok, msg = R.Act(s, "fxdel", 7)
	check("fxdel ok", ok, msg)
	check("fxdel scores the delivery", s.cash == 5000 and near(score(s), 5), score(s))
	check("fxdel twice: offer gone, no score", not R.Act(s, "fxdel", 7) and near(score(s), 5))
end

-- ---------- not the Oil Shock week: nothing scores ----------
do
	clock = otherT
	local s = { cash = 0, rigs = { mkRig(1, 1000) } }
	R.Act(s, "sell", 1)
	local c = B.EvCur(clock)
	check("other week: no oil score", not (s.evt and s.evt.s and s.evt.s[tostring(c.w)]))
	clock = oilT
end

-- ---------- player fuel market (web foFill) ----------
local store = { map = {}, q = {} }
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
local st = {
	get = function(k)
		return true, deep(store.map[k])
	end,
	update = function(k, fn)
		local v = fn(deep(store.map[k]))
		if v == nil then
			return true, nil
		end
		store.map[k] = deep(v)
		return true, deep(v)
	end,
	remove = function(k)
		store.map[k] = nil
		return true
	end,
	qget = function(uid)
		return true, deep(store.q[uid])
	end,
	qupdate = function(uid, fn)
		local v = fn(deep(store.q[uid]))
		if v ~= nil then
			store.q[uid] = deep(v)
		end
		return true
	end,
}
local GOODS = { fuel = { name = "Fuel", price = 45 }, oil = { name = "Crude oil", price = 550 } }
local CITIES = { [1] = { name = "London" } }
local guid = 0
local function player(uid, cash, rig)
	local P = { s = { cash = cash }, wh = { [1] = {} }, rig = rig or 0 }
	P.ctx = function()
		return {
			uid = uid,
			name = "P" .. uid,
			now = clock,
			syncing = false,
			id = function()
				guid += 1
				return ("%d-%08X-0000-4000-8000-%012X"):format(uid, guid, guid)
			end,
			save = function()
				return true
			end,
			city = function(c)
				return CITIES[c]
			end,
			good = function(g)
				return GOODS[g]
			end,
			hasHQ = function()
				return true
			end,
			lcInv = function()
				return nil
			end,
			lcSub = function() end,
			back = function(_, _, q)
				P.rig += q
				return "rigs"
			end,
			hasWh = function(c)
				return P.wh[c] ~= nil
			end,
			room = function()
				return 1e9
			end,
			tpu = function()
				return 1
			end,
			idle = function()
				return {}
			end,
			capU = function()
				return 1000
			end,
			vname = function()
				return "Truck"
			end,
			fetch = function()
				return 60
			end,
			toWh = function(c, g, q)
				P.wh[c][g] = (P.wh[c][g] or 0) + q
			end,
			hasTech = function()
				return true
			end,
			port = function()
				return false
			end,
			whInv = function(c)
				return P.wh[c]
			end,
			whSub = function(c, g, q)
				P.wh[c][g] -= q
			end,
			rigs = function()
				return 1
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
do
	local S1 = player(901, 0, 1000) -- seller with rig fuel
	local B1 = player(902, 1e6) -- buyer
	local ok, msg = M.List(S1.s, S1.ctx(), st, "fu", 500, 1)
	check("fuel listed", ok, msg)
	local key
	for k in pairs(S1.s.pmk.esc) do
		key = k
	end
	ok, msg = M.Buy(B1.s, B1.ctx(), st, key, 200, 1)
	check("fuel bought", ok, msg)
	check("buyer's fuel buy on the ledger", B1.s.evt and B1.s.evt.nx and near(B1.s.evt.nx.b.fuel, 200 * 45), B1.s.evt and B1.s.evt.nx and B1.s.evt.nx.b.fuel)
	check("buyer scores nothing for buying", score(B1.s) == 0)
	M.Sweep(S1.s, S1.ctx(), st, { queue = true })
	check("seller paid", S1.s.cash == 200 * 45, S1.s.cash)
	check("seller scores the fuel sale", near(score(S1.s), 200 * 45 / 1000), score(S1.s))
	M.Sweep(S1.s, S1.ctx(), st, { queue = true })
	check("sweep again: no double score", near(score(S1.s), 200 * 45 / 1000), score(S1.s))
	-- the buyer resells the fuel on the market (Main sell path calls Bazaar.Sale): net of the player buy, nothing scores
	B.Sale(B1.s, "fuel", 200 * 45 * 0.9)
	check("buy from a player and resell: no score", score(B1.s) == 0, score(B1.s))
end

print(("oilrush: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_oilrush failed")
end

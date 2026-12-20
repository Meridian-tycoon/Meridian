-- Stub tests for Shared/LcOps.lua (web LCW staff, LCCT contracts, LCSHIP docks, lcAutoTick, lcmlAdd, lco orders, smAutoLco),
-- the LC.Day staff part (Shared/LogiCenter.lua) and hub truck reservations (Shared/Logistics.lua Reserved/Room/SetRes, web hubRoom).
-- Sources are passed as arguments and loaded into a stub environment (see test_autoline.luau).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_lcops.luau -a "$(cat roblox/src/shared/LcOps.lua)" "$(cat roblox/src/shared/LogiCenter.lua)" "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/shared/Logistics.lua)"
local opsSrc, lcSrc, fleetSrc, logiSrc = ...
assert(type(logiSrc) == "string" and #logiSrc > 1000, "pass the four sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
local smLv = {}
local Stubs = {
	GameData = Data,
	Staff = { Has = function() return false end, WhK = function() return 1 end, P = function() return 0 end },
	Civil = { Unh = function(s, ci) return (s.unhT or {})[ci] == true end },
	Research = { VehCap = function() return 1 end, VehSpd = function() return 1 end, Wh = function() return 1 end },
	Bazaar = { WhMult = function() return 1 end },
	Diplomacy = { EmbOn = function() return false end },
	HQ = { Ship = function() return 1 end },
	Economy = {
		PRICE = PRICE,
		SellPrice = function(g) return Data.Goods[g].price end,
		BuyPrice = function(g) return Data.Goods[g].price * 1.15 end,
	},
	Retail = { RIVALS = { { n = "Acme" }, { n = "Bolt" } } },
	Supermarket = {
		Lv = function(_, ci) return smLv[ci] or 0 end,
		S = function(s, ci) return s.smkt[tostring(ci)] end,
		Cap = function() return 100 end,
		Fill = function(s, ci, t, g)
			local inv = s.inv[tostring(ci)]
			t.sh[g] = (t.sh[g] or 0) + (inv[g] or 0)
			inv[g] = nil
			return 0
		end,
	},
}
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
local F = load(fleetSrc, "Fleet")
Stubs.Fleet = F
local LC = load(lcSrc, "LogiCenter")
Stubs.LogiCenter = LC
local O = load(opsSrc, "LcOps")
Stubs.LcOps = O
local LG = load(logiSrc, "Logistics")
local MTL, TOR = 1, 2
local function S()
	local s = { cash = 1e7, days = 10, fleet = {}, shops = {}, wh = { ["1"] = 2, ["2"] = 2 }, inv = { ["1"] = {}, ["2"] = {} }, lc = {} }
	s.lc["1"] = { lv = 3, inv = { steel = 500, wheat = 1000, bread = 300 }, rx = true, upg = {} }
	s.lc["2"] = { lv = 1, inv = {}, rx = true, upg = {} }
	s.fx = { tons = 0, paid = 0, svc = 0, day = F.GameDay() }
	return s
end

-- staff
do
	local s = S()
	local L = s.lc["1"]
	O.Norm(s, L)
	check("old save defaults", L.staff == 0 and L.mor == 70 and L.fat == 0 and L.bon == 0)
	for _ = 1, 3 do
		check("hire", (O.Staff(s, MTL, "hire")))
	end
	local ok, m = O.Staff(s, MTL, "hire")
	check("4th worker needs a manager (max0 3)", not ok and m:find("manager") ~= nil, m)
	O.Staff(s, MTL, "mgr", 1)
	check("manager lifts the cap", (O.Staff(s, MTL, "hire")) and L.staff == 4)
	check("new worker pay $19", O.WkPay(s, L.xp[4]) == 19)
	s.days = 100
	check("pay caps at $29", O.WkPay(s, L.xp[1]) == 29)
	check("level caps at Veteran", O.WkLv(s, L.xp[1]) == 4)
	local w = O.WageC(s, MTL)
	check("wage = workers + manager 3000 x PRICE", math.abs(w - (29 * 4 + 3000 * PRICE[3])) < 1e-6, w)
	local cash = s.cash
	check("train a Veteran refused", not O.Staff(s, MTL, "train", 1) and s.cash == cash)
	check("raise +10 morale", (O.Staff(s, MTL, "raise")) and L.mor == 80 and L.bon == 1)
	check("cut -15 morale", (O.Staff(s, MTL, "cut")) and L.mor == 65 and L.bon == 0)
	check("bad worker index refused", not O.Staff(s, MTL, "fire", 9) and not O.Staff(s, MTL, "lead", 1.5))
	check("lead", (O.Staff(s, MTL, "lead", 2)) and L.lead == 2)
	O.Staff(s, MTL, "fire", 1)
	check("fire shifts lead index", L.lead == 1 and L.staff == 3)
	O.Staff(s, MTL, "mgr", 0)
	check("manager gone trims crew to 3", L.staff == 3 and not L.mgr)
	local sp = O.Speed(s, MTL)
	check("speed capped at 50%", sp > 0 and sp <= 0.5, sp)
	O.Staff(s, MTL, "off")
	check("day off: crew speed 0", O.CrewSp(s, L) == 0)
	check("second day off refused", not O.Staff(s, MTL, "off"))
	-- LC.Day: wages charged, spoilage cut 2% per worker, fatigue
	s.days = 100
	L.off = nil
	local c0 = s.cash
	local log = {}
	LC.Day(s, log, 101)
	check("wages charged in LC.Day", s.cash < c0, c0 - s.cash)
	check("fatigue grows", L.fat > 0, L.fat)
	check("report keeps wage", L.rep.wg and L.rep.wg > 0)
	s.unhT = { [MTL] = true }
	local c1 = s.cash
	LC.Day(s, log, 102)
	check("uninhabitable: no wages", s.cash == c1)
	check("activity log kept and capped", type(L.log) == "table" and #L.log <= 60)
end

-- contracts
do
	local s = S()
	local K = O.CtOf(s, MTL, os.time())
	check("board has offers", #K.of > 0 and #K.of <= O.CTOF, #K.of)
	local o = K.of[1]
	local ok = O.CtAct(s, MTL, "take", o.id)
	check("accept", ok and #K.ac == 1 and K.ac[1].due == os.time() + O.Typ(o.g).d * 3600)
	local L = s.lc["1"]
	local x = O.ShipOf(L, o.id)
	check("truck at dock 1", x and x.dock == 0 and x.st == "load" and x.n >= 1 and x.n <= 8)
	check("give before loaded refused", not O.CtAct(s, MTL, "give", o.id))
	local held = L.inv[o.g]
	local log = {}
	O.ShipTick(s, MTL, L, x.pt + x.pal * x.n + 1, log)
	check("loaded: stock left the racks", x.st == "ready" and math.abs((held - (L.inv[o.g] or 0)) - o.q) < 1e-6)
	local c = s.cash
	check("deliver", (O.CtAct(s, MTL, "give", o.id)) and x.st == "road" and #K.ac == 0)
	O.ShipTick(s, MTL, L, x.dep + x.tr + 1, log)
	check("paid on arrival", s.cash == c + o.pay and #L.ship == 0)
	-- cancel: penalty, pallets go back
	local o2 = K.of[1]
	O.CtAct(s, MTL, "take", o2.id)
	local x2 = O.ShipOf(L, o2.id)
	local h2 = L.inv[o2.g] or 0
	O.ShipTick(s, MTL, L, x2.pt + x2.pal + 0.5, log)
	c = s.cash
	O.CtAct(s, MTL, "drop", o2.id)
	check("cancel penalty", s.cash == c - math.floor(o2.pay * o2.pen + 0.5))
	check("pallets back on the racks", math.abs((L.inv[o2.g] or 0) - h2) < 1e-6)
	-- dev: no penalty on a miss
	local o3 = K.of[1]
	if o3 then
		O.CtAct(s, MTL, "take", o3.id)
		c = s.cash
		O.Tick(s, log, true, os.time() + 4 * 3600)
		check("dev: missed contract no penalty", s.cash == c and #K.ac == 0)
	end
	-- 6 active max
	local s2 = S()
	local K2 = O.CtOf(s2, MTL, os.time())
	s2.lc["1"].ct.ac = { {}, {}, {}, {}, {}, {} }
	for i = 1, 6 do
		s2.lc["1"].ct.ac[i] = { id = 900 + i, g = "steel", q = 1, pay = 1, due = 2e9, pen = 0.05 }
	end
	check("6 active max", not O.CtAct(s2, MTL, "take", K2.of[1].id))
	check("bad action", not O.CtAct(s2, MTL, "zzz", 901))
end

-- manager runs contracts
do
	local s = S()
	local L = s.lc["1"]
	O.Staff(s, MTL, "mgr", 1)
	L.au = true
	O.CtOf(s, MTL, os.time())
	local log = {}
	O.AutoTick(s, MTL, L, os.time() + 100, log)
	check("manager took contracts, 1 slot kept free", #L.ct.ac >= 1 and #L.ct.ac <= O.CTMAX - 1, #L.ct.ac)
	for _, o in ipairs(L.ct.ac) do
		check("manager never takes standing orders", not o.ev)
	end
	check("ml log + totals", type(s.lcml) == "table" and s.lcmlT.acc == #L.ct.ac)
end

-- center-to-center order
do
	local s = S()
	table.insert(s.fleet, { id = 1, type = "truck", city = MTL })
	local ok, m = O.LcoNew(s, TOR, MTL, "steel", 30, 1, false, {})
	check("order placed and truck left", ok and s.fleet[1].arr ~= nil and s.fleet[1].cargo.lco == 1, m)
	check("steel left the center (depot untouched)", s.lc["1"].inv.steel == 470 and s.inv["1"].steel == nil)
	check("busy truck not idle", not F.Idle(s.fleet[1]))
	F.OnLco = O.Drop
	s.fleet[1].arr = os.time() - 1
	F.Run(s)
	check("arrived into Toronto center", math.abs((s.lc["2"].inv.steel or 0) - 30) < 1e-6 and s.lco[1].done == 30)
	O.LcoTick(s, {}, os.time())
	check("order filled, truck drives home", s.lco[1].st == "done" and s.fleet[1].dest == MTL)
	s.fleet[1].arr = os.time() - 1
	F.Run(s)
	O.LcoTick(s, {}, os.time())
	check("truck freed at home", s.fleet[1].lco == nil and F.Idle(s.fleet[1]))
	check("no vehicle refused", not O.LcoNew(s, TOR, MTL, "steel", 5, 99, false, {}))
	check("bad amount refused", not O.LcoNew(s, TOR, MTL, "steel", -5, 1, false, {}))
	check("empty good refused", not O.LcoNew(s, TOR, MTL, "corn", 5, 1, false, {}))
	-- fuel money short: load returns to the center
	s.cash = 0
	local ok2 = O.LcoNew(s, TOR, MTL, "steel", 10, 1, false, {})
	check("waiting for fuel keeps stock", ok2 and s.lco[1].why:find("fuel") ~= nil and s.lc["1"].inv.steel == 470)
	O.LcoCancel(s, s.lco[1].id, {})
	O.LcoTick(s, {}, os.time())
	check("cancel frees vehicle", s.fleet[1].lco == nil)
end

-- supermarket keep stocked from centers
do
	local s = S()
	smLv[TOR] = 1
	s.smkt = { ["2"] = { ls = { "bread" }, sh = {}, keep = {} } }
	table.insert(s.fleet, { id = 1, type = "truck", city = MTL })
	local n = O.SmAuto(s, TOR, s.smkt["2"], {})
	check("one auto order", n == 1 and s.lco[1].sm == 1 and s.lco[1].q == 100)
	check("no duplicate while running", O.SmAuto(s, TOR, s.smkt["2"], {}) == 0)
	F.OnLco = O.Drop
	s.fleet[1].arr = os.time() - 1
	F.Run(s)
	check("supermarket order fills shelves, not the center", (s.smkt["2"].sh.bread or 0) > 0 and (s.lc["2"].inv.bread or 0) == 0)
end

-- hub reservations (web hubRoom)
do
	local s = S()
	s.shops = { { k = "trucking", city = MTL }, { k = "trucking", city = TOR } }
	local l = LG.LG(s)
	l.trucks = 4
	check("res needs a hub", not LG.SetRes(s, 3, "res", 1))
	check("reserve 3 for MTL", LG.SetRes(s, MTL, "res", 1) and LG.SetRes(s, MTL, "res", 1) and LG.SetRes(s, MTL, "res", 1))
	check("total reserved never above the fleet", LG.SetRes(s, TOR, "res", 1) and not LG.SetRes(s, TOR, "res", 1))
	check("Reserved", LG.Reserved(s) == 4 and LG.Reserved(s, MTL) == 1)
	check("TOR room = its 1 reserved", LG.Room(s, TOR) == 1)
	l.jobs = { { from = TOR }, { from = TOR } }
	check("TOR over its reservation eats the pool: MTL room 2", LG.Room(s, MTL) == 2 and LG.Room(s, TOR) == 0)
	l.jobs = {}
	LG.SetRes(s, MTL, "cap", 1)
	check("cap limits a hub", LG.Room(s, MTL) == 1)
	check("bad step refused", not LG.SetRes(s, MTL, "cap", 5))
	l.offers = { { id = 7, from = MTL, to = TOR, km = 500, ri = 1, pay = 100, tons = 20, g = "steel" } }
	l.jobs = { { from = MTL } }
	check("accept refused when the hub has no room", not LG.Accept(s, 7))
end

print(("%d passed, %d failed"):format(pass, fail))

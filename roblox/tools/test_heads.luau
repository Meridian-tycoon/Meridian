-- Stub tests for the head office heads and CFO perks (plan task 26; web OFD 12341-12355, ofP, ofFee, ofCfoCut 5644, cfoCredK 12412,
-- cfoTip, ofHire 12451, exBoost/exMgrSal 14186, rigDay 8108, airEst 12234, lcDay 15454, fxMgr 11814).
-- The modules read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_heads.luau -a "$(cat roblox/src/shared/Staff.lua)" "$(cat roblox/src/shared/Bank.lua)" "$(cat roblox/src/shared/Exchange.lua)" "$(cat roblox/src/shared/Rigs.lua)" "$(cat roblox/src/shared/LogiCenter.lua)" "$(cat roblox/src/shared/Airline.lua)"
local staffSrc, bankSrc, exSrc, rigSrc, lcSrc, airSrc = ...
for i, v in ipairs({ staffSrc, bankSrc, exSrc, rigSrc, lcSrc, airSrc }) do
	assert(type(v) == "string" and #v > 1000, "pass the six module sources as arguments (see header), missing #" .. i)
end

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

local Stubs = { GameData = Data, LcOps = { Log = function() end, Day = function() return 1, 0 end, Install = function() end, Drop = function() end, Tick = function() end }, Civil = { Unh = function() return false end } } -- wave 6 LcOps tested in test_lcops.luau
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local fakeMath = setmetatable({ random = function(a)
	if a then
		return 1
	end
	return 0.015 -- between the halved and the normal theft odds
end }, { __index = math })
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, math = fakeMath }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Stubs[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end

-- Fleet stub: enough for Staff's Depot service, LogiCenter and Airline
local fleetFee = 500
Stubs.Fleet = {
	ByKey = { truck = { n = "Truck" } },
	Cond = function(v)
		return v.cond or 100
	end,
	Fee = function(_, v)
		return (v.cond or 100) < 100 and fleetFee or 0
	end,
	FX = function(s)
		s.fx = s.fx or { svc = 0 }
		return s.fx
	end,
	Km = function()
		return 1000
	end,
}
Stubs.Economy = { PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }, SellPrice = function()
	return 10
end }
Stubs.Config = {}
Stubs.Life = {}
Stubs.Retail = { ByKey = {}, Value = function() return 0 end }
Stubs.HQ = { ShopProfit = function() return 0 end }
Stubs.MapImage = {}

local St = load(staffSrc, "Staff")
Stubs.Staff = St
check("new heads exist", St.BY.log and St.BY.air and St.BY.nrg and St.BY.depot and St.BY.wh and St.BY.log[4] == 1000 and St.BY.air[4] == 5000 and St.BY.nrg[4] == 6000 and St.BY.depot[4] == 4000 and St.BY.wh[4] == 6000)
check("perk helpers exist", type(St.Fee) == "function" and type(St.AirK) == "function" and type(St.NrgK) == "function" and type(St.WhK) == "function" and type(St.CfoCut) == "function" and type(St.CredK) == "function" and type(St.Tip) == "function")
if type(St.Fee) ~= "function" then
	-- wave 12: ofSav tally (today / yesterday per head)
do
	local s = { off = { d = { cfo = { at = os.time(), nm = "X" } } } }
	local d0 = math.floor(os.time() / 3600) * 3600
	St.Sav(s, "cfo", 100, d0 + 10)
	St.Sav(s, "cfo", 50, d0 + 20)
	St.Sav(s, "cfo", -5, d0 + 20)
	St.Sav(s, "air", 999, d0 + 20)
	local t, y = St.SavT(s, "cfo", d0 + 30)
	check("sav today adds, ignores negatives and absent heads", t == 150 and y == 0 and s.off.d.air == nil)
	St.Sav(s, "cfo", 7, d0 + 3600 + 1)
	t, y = St.SavT(s, "cfo", d0 + 3601)
	check("next day: yesterday kept", t == 7 and y == 150)
	t, y = St.SavT(s, "cfo", d0 + 7300)
	check("a day later: today 0, yesterday 7", t == 0 and y == 7)
	check("old head without sv", St.SavT({ off = { d = { log = {} } } }, "log") == 0)
end
print(("heads: %d passed, %d failed"):format(pass, fail))
	error("tests failed")
end

local now = os.time()
local function with(k, lv)
	local s = { cash = 1e9, hq = { [1] = true }, off = { d = {} } }
	if k then
		s.off.d[k] = { nm = "X Y", at = now - (lv - 1) * 24 * 3600 }
	end
	return s
end
local none = { cash = 0 }
-- Logistics
check("no head: +10% restock", St.Fee(none) == 1.1)
check("Logistics head: +5%", math.abs(St.Fee(with("log", 1)) - 1.05) < 1e-9)
check("Logistics level 5: never below cost", St.Fee(with("log", 5)) == 1)
-- Airline
check("Airline head: fuel x0.8", math.abs(St.AirK(with("air", 1)) - 0.8) < 1e-9 and St.AirK(none) == 1)
check("Airline level 5: x0.6, positive", math.abs(St.AirK(with("air", 5)) - 0.6) < 1e-9)
-- Energy
check("Energy head: +10%", math.abs(St.NrgK(with("nrg", 1)) - 1.1) < 1e-9 and St.NrgK(none) == 1)
check("Energy level 5: at most +20%", math.abs(St.NrgK(with("nrg", 5)) - 1.2) < 1e-9)
-- Warehouse
check("Warehouse head halves spoilage", St.WhK(with("wh", 1)) == 0.5 and St.WhK(none) == 1)
-- CFO
check("CFO cut 20%", math.abs(St.CfoCut(with("cfo", 1)) - 0.8) < 1e-9 and St.CfoCut(none) == 1)
check("CFO credit x2", St.CredK(with("cfo", 1)) == 2 and St.CredK(none) == 1)
-- hiring: Energy needs a rig, Warehouse a logistics center; the signing bonus is charged on the server
local h = with(nil)
local ok, why = St.Act(h, { now = now }, "hire", "nrg")
check("Energy head needs a rig", not ok and h.cash == 1e9, why)
h.rigs = { { id = 1 } }
ok = St.Act(h, { now = now }, "hire", "nrg")
check("Energy head hired, bonus charged", ok and h.off.d.nrg and h.cash == 1e9 - 6000 * 5)
ok = St.Act(h, { now = now }, "hire", "nrg")
check("can't hire the same desk twice", not ok and h.cash == 1e9 - 6000 * 5)
ok = St.Act(h, { now = now }, "hire", "wh")
check("Warehouse head needs a logistics center", not ok)
check("new heads draw wages (web ofPay: WAGECUT 0.95)", St.Upkeep(h) == 5700)
local poor = with(nil)
poor.cash = 100
check("no hire without the bonus", not St.Act(poor, { now = now }, "hire", "log") and poor.cash == 100)
-- Depot: services parked vehicles at the normal fee, once a game day, only while cash lasts
local d = with("depot", 1)
d.cash = 700
d.fleet = { { type = "truck", cond = 40 }, { type = "truck", cond = 50 }, { type = "truck", cond = 60, arr = now + 10 }, { type = "truck", cond = 100 } }
local log = {}
St.Tick(d, log, { now = now })
check("Depot head services one parked vehicle with the cash there is", d.fleet[1].cond == 100 and d.fleet[2].cond == 50 and d.cash == 200 and d.fx.svc == 500 and #log == 1, d.cash)
check("moving vehicles are not serviced", d.fleet[3].cond == 60)
d.cash = 1e6
St.Tick(d, log, { now = now })
check("only once per game day", d.fleet[2].cond == 50 and d.cash == 1e6)
St.Tick(d, log, { now = now + 3600 })
check("next game day: next vehicle", d.fleet[2].cond == 100 and d.cash == 1e6 - 500)
local nod = with(nil)
nod.fleet = { { type = "truck", cond = 10 } }
St.Tick(nod, {}, { now = now })
check("no Depot head: nothing serviced", nod.fleet[1].cond == 10 and nod.cash == 1e9)
-- wave 14: web ofSav("truck", pay - p0): the Trucking head's 8% bonus goes into the Office tally
do
	local t = with("truck", 1)
	t.logi = { earned = 1000 }
	St.Tick(t, {}, { now = now })
	t.logi.earned = 2000
	local c0 = t.cash
	St.Tick(t, {}, { now = now + 5 })
	local v = St.SavT(t, "truck", now + 5)
	check("truck bonus paid and tallied", math.abs(t.cash - c0 - 80) < 1e-6 and math.abs(v - 80) < 1e-6, v)
end
-- stock tip
local tip = St.Tip({ { s = "AAA", n = "A", px = 90, h = { 100, 100, 100, 100, 100 } }, { s = "BBB", n = "B", px = 50, h = { 100, 100, 100, 100, 100 } }, { s = "CCC", n = "C", px = 1, h = { 100 } } })
check("stock tip: furthest below average, needs 5 prices", tip and tip.s == "BBB" and tip.off == 50, tip and tip.s)
check("stock tip: nothing without history", St.Tip({}) == nil)

-- Bank: CFO interest cut, floored at the minimum rate; credit twice as fast
local Bank = load(bankSrc, "Bank")
check("Bank.RateNow exists", type(Bank.RateNow) == "function" and type(Bank.MINRATE) == "number")
if type(Bank.RateNow) == "function" then
	local function loanState(cfo, rate)
		local s = with(cfo and "cfo" or nil, 1)
		s.bank = { lates = {}, ontime = 0, inq = {}, loans = { { id = 1, type = "personal", bal = 1000, rate = rate, pay = 0, left = 10, miss = 0 } }, hist = {}, lid = 2, first = 0 }
		return s
	end
	local a, b = loanState(false, 0.002), loanState(true, 0.002)
	Bank.Hour(a)
	Bank.Hour(b)
	check("no CFO: full interest", math.abs(a.bank.loans[1].bal - 1002) < 1e-6, a.bank.loans[1].bal)
	check("CFO: 20% less interest", math.abs(b.bank.loans[1].bal - 1001.6) < 1e-6, b.bank.loans[1].bal)
	local c = loanState(true, Bank.MINRATE)
	Bank.Hour(c)
	check("CFO cut never below the minimum rate", math.abs(c.bank.loans[1].bal - 1000 * (1 + Bank.MINRATE)) < 1e-6)
	check("rate never above the loan's own", Bank.RateNow(none, { rate = 0.0001 }) == 0.0001)
	local p1, p2 = loanState(false, 0.002), loanState(true, 0.002)
	p1.bank.loans[1].pay, p2.bank.loans[1].pay = 10, 10
	Bank.Hour(p1)
	Bank.Hour(p2)
	check("CFO: on-time payment counts twice", p1.bank.ontime == 1 and p2.bank.ontime == 2)
end

-- Exchange: the manager's boost grows with level, only for the owner; salary is the head's pay
local X = load(exSrc, "Exchange")
local ex = { cash = 1e9, exch = { name = "NYSE", mgr = 1, mat = now, cap = 0, tot = 0 } }
check("level 1 manager: +25%", math.abs(X.Boost(ex) - 1.25) < 1e-9)
ex.exch.mat = now - 4 * 24 * 3600
check("level 5 manager: +50%", math.abs(X.Boost(ex) - 1.5) < 1e-9, X.Boost(ex))
check("level 5 salary grows 40%", X.MgrSal(ex) == math.floor(0.95 * 750e3 * 1.4 + 0.5), X.MgrSal(ex))
check("not the owner: no boost, no salary", X.Boost({ cash = 0 }) == 1 and X.MgrSal({ cash = 0 }) == 0)
check("no manager: no boost", X.Boost({ exch = { name = "N", mgr = 0 } }) == 1)
local old = { exch = { name = "N", mgr = 1, cap = 0, tot = 0 } }
X.Tick(old, 1, 1)
check("old save manager starts at level 1", old.exch.mat ~= nil and math.abs(X.Boost(old) - 1.25) < 1e-9)
local nx = { cash = 1e9 }
check("non-owner can't hire the manager", not X.Act2(nx, "mgr") and nx.cash == 1e9)

-- Rigs: Energy head pumps 10% more
local R = load(rigSrc, "Rigs")
local rig = { lv = 1 }
local d0, d1 = R.Day(rig), R.Day(rig, with("nrg", 1))
check("Energy head: rig pumps 10% more", math.abs(d1.oil / d0.oil - 1.1) < 1e-9 and math.abs(d1.fuel / d0.fuel - 1.1) < 1e-9)
check("no head: same output", R.Day(rig, none).oil == d0.oil)

-- LogiCenter: Warehouse head halves spoilage and theft odds
local LC = load(lcSrc, "LogiCenter")
local function lcState(k)
	local s = with(k, 1)
	s.lc = { ["1"] = { lv = 1, inv = { beef = 100 }, upg = {} } }
	return s
end
local l0, l1 = lcState(nil), lcState("wh")
local lg0, lg1 = {}, {}
LC.Day(l0, lg0, 1)
LC.Day(l1, lg1, 1)
local b0, b1 = l0.lc["1"].inv.beef or 0, l1.lc["1"].inv.beef or 0
check("Warehouse head halves spoilage", b1 > b0 and math.abs((100 - b1) * 2 - (100 - 96)) < 0.5, ("%s %s"):format(b0, b1))
check("Warehouse head halves theft odds (roll 0.015: thieves without, none with)", #lg0 == 2 and #lg1 == 1, ("%d %d"):format(#lg0, #lg1))

-- Airline: fuel 20% less with an Airline head
local A = load(airSrc, "Airline")
local k = next(A.P)
local route = { id = 1, a = 1, b = 2, p = 1 }
local okA, e0 = pcall(A.Est, { cash = 0 }, k, route, 0)
local okB, e1 = pcall(A.Est, with("air", 1), k, route, 0)
check("Airline head: fuel x0.8", okA and okB and math.abs(e1.fuel / e0.fuel - 0.8) < 1e-9, okA and okB and (e1.fuel / e0.fuel) or tostring(e0))

-- Wave 4: raise asks and head deals (web ofTick 12428, ofAsk 12432, OFEV 12394, ofEvTick 12399, ofEv 12403, ofP deal +1, ofPay h.sm)
do
	local s = with("log", 1)
	local p0 = St.Pay(s, "log")
	local log = {}
	St.AskTick(s, s.off, log, now, false)
	check("first tick only schedules", s.off.nx and s.off.enx and #log == 0 and not s.off.d.log.ask and not s.off.ev)
	check("raise gap 48 days x0.75..1.25", math.abs(s.off.nx - now - 48 * 3600 * 0.7575) < 1)
	St.AskTick(s, s.off, log, math.max(s.off.nx, s.off.enx) + 1, false)
	check("raise asked + deal offered", s.off.d.log.ask and s.off.ev and s.off.ev.k == "log" and #log == 2, #log)
	check("deal cost max(1000, pay x5 rounded)", s.off.ev.c == math.max(1000, math.floor(p0 * 5 / 1000 + 0.5) * 1000), s.off.ev.c)
	local ok = St.Act(s, { now = now }, "raise", "log", 1)
	check("give raise: salary x1.1", ok and s.off.d.log.sm == 1.1 and math.abs(St.Pay(s, "log") - p0 * 1.1) < 1e-6)
	local pBefore = St.P(s, "log")
	local c0 = s.cash
	ok = St.Act(s, { now = now }, "deal", 1)
	check("deal paid, perk +1", ok and s.cash == c0 - math.max(1000, math.floor(p0 * 5 / 1000 + 0.5) * 1000) and St.P(s, "log") == pBefore + 1 and not s.off.ev)
	check("no second deal answer", not St.Act(s, { now = now }, "deal", 1))
	-- refused raise: 40% quit (stub roll 0.015), HR head protects, dev protects
	s.off.d.log.ask = now
	local _, m = St.Act(s, { now = now }, "raise", "log", 0)
	check("refused raise can make the head quit", s.off.d.log == nil and m:find("quit"), m)
	local s2 = with("log", 1)
	s2.off.d.hr = { nm = "H R", at = now }
	s2.off.d.log.ask = now
	St.Act(s2, { now = now }, "raise", "log", 0)
	check("HR head: nobody quits", s2.off.d.log ~= nil and not s2.off.d.log.ask)
	local s3 = with("log", 1)
	s3.off.d.log.ask = now
	St.Act(s3, { now = now, dev = true }, "raise", "log", 0)
	check("dev: nobody quits", s3.off.d.log ~= nil)
	local s4 = with("log", 1)
	s4.off.nx, s4.off.enx = now + 1e9, now + 1e9
	s4.off.d.log.ask = now - 24 * 3600
	local l4 = {}
	St.AskTick(s4, s4.off, l4, now, false)
	check("ask ignored 24 days = refused late", s4.off.d.log == nil and l4[1] and l4[1]:find("ignored"), l4[1])
	local s5 = with("log", 1)
	s5.off.ev = { k = "log", at = now - 12 * 3600, c = 1000 }
	s5.off.nx, s5.off.enx = now + 1e9, now + 1e9
	St.AskTick(s5, s5.off, {}, now, false)
	check("deal offer lapses after 12 days", s5.off.ev == nil)
	local s6 = with("log", 1)
	s6.cash = 10
	s6.off.ev = { k = "log", at = now, c = 1000 }
	check("deal refused when short", not St.Act(s6, { now = now }, "deal", 1) and s6.off.ev ~= nil)
	check("dev deal free", St.Act(s6, { now = now, dev = true }, "deal", 1) and s6.cash == 10)
end

-- ofEvCost uses ofGain: max(1000, round(max(pay x 5, gain x 3) / 1000) x 1000)
do
	local s = { off = { d = { cfo = { at = os.time(), nm = "X" } } } }
	local d0 = math.floor(os.time() / 3600) * 3600
	local base = St.EvCost(s, "cfo", d0 + 5)
	check("deal cost: no gain -> pay x5", base == math.max(1000, math.floor(St.Pay(s, "cfo") * 5 / 1000 + 0.5) * 1000), base)
	St.Sav(s, "cfo", 5e6, d0 + 10)
	check("deal cost: gain x3 when larger", St.EvCost(s, "cfo", d0 + 20) == 15e6, St.EvCost(s, "cfo", d0 + 20))
	s.off.d.hr = { at = os.time(), nm = "H" }
	local g = St.Gain(s, "hr", d0)
	check("hr gain = 15% of other heads' base wage", math.abs(g - St.Pay(s, "cfo") / 0.85 * 0.15) < 1e-6, g)
	check("no head: gain 0", St.Gain(s, "law", d0) == 0)
end
print(("heads: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

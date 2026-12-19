-- Stub tests for Shared/OBank.lua own-bank extras (web BANKCFG phKeep/atR 5764, OBMAP, OBMAPMIN, obMgrPrice 5960-5965, obMonth 5916,
-- obPH 5998, obat / obmap actions 17045-17048): manager auto-pricing, deposit auto-tracker, payment-history dots (24 kept per customer),
-- and the manager / margin-rate actions no longer sharing the name "mgr".
-- OBank.lua has no requires, so it loads directly.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_obank.luau
local OB = require("../src/shared/OBank")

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
	return type(a) == "number" and math.abs(a - b) < 1e-9
end
local function r4(x)
	return math.floor(x * 1e4 + 0.5) / 1e4
end
local function bank()
	local s = { cash = 1e9, econ = { base = 0.04, ph = 2, left = 18, mult = 1, m = 0 } }
	assert(OB.Act(s, "found", "Test", nil, 1e9))
	return s, s.ob
end

check("config phKeep/atR", OB.C.phKeep == 24 and type(OB.C.atR) == "table" and #OB.C.atR == 4 and OB.C.atR[4] == 0.75)
check("OBMAP", type(OB.MAP) == "table" and OB.MAP[2] == "Match market" and OB.MAPMIN == 0.015)
if type(OB.MgrPrice) ~= "function" or type(OB.PH) ~= "function" then
	check("OB.MgrPrice / OB.PH exist", false)
	print(("obank: %d passed, %d failed"):format(pass, fail))
	return
end

-- 1. obMgrPrice
do
	local s, o = bank()
	o.map, o.lm, o.cm, o.depRate = 1, 0.07, 0.09, 0.001
	OB.MgrPrice(s, o)
	check("no manager: nothing changes", o.lm == 0.07 and o.depRate == 0.001)
	o.mgr = true
	OB.MgrPrice(s, o)
	check("match market: fair margins", o.lm == OB.C.lmFair and o.cm == OB.C.cmFair)
	check("match market: deposit = base x rateRef", near(o.depRate, r4(0.04 * 0.5)), o.depRate)
	o.map, o.lm, o.cm, o.depRate = 2, 0.0, 0.08, 0.001
	OB.MgrPrice(s, o)
	check("keep customers: margin floor +1.5%", near(o.lm, 0.015), o.lm)
	check("keep customers: margin capped at fair", near(o.cm, OB.C.cmFair), o.cm)
	check("keep customers: deposit at least market", near(o.depRate, 0.02), o.depRate)
	o.depRate = 0.05
	OB.MgrPrice(s, o)
	check("keep customers: higher deposit rate kept", near(o.depRate, 0.05))
	o.at, o.depRate = 0.5, 0.001
	OB.MgrPrice(s, o)
	check("tracker on: auto-pricing leaves the deposit rate", o.depRate == 0.001)
end

-- 2. obMonth: auto-pricing and the tracker run at the start of each month (the tracker wins)
do
	local s, o = bank()
	o.mgr, o.map, o.lm = true, 1, 0.07
	OB.Month(s, {})
	check("month applies match market", o.lm == OB.C.lmFair, o.lm)
	local s2, o2 = bank()
	o2.at, o2.depRate = 0.75, 0.15
	OB.Month(s2, {})
	check("month: deposit = base x at", near(o2.depRate, math.clamp(r4(s2.econ.base * 0.75), 0, 0.15)), o2.depRate)
end

-- 3. actions: validated server-side
do
	local s, o = bank()
	check("obat bad ratio", not OB.Act(s, "obat", 0.9))
	check("obat string refused", not OB.Act(s, "obat", "x"))
	local ok = OB.Act(s, "obat", 0.6)
	check("obat 0.6", ok and o.at == 0.6 and near(o.depRate, r4(0.04 * 0.6)), o.depRate)
	check("obat off", OB.Act(s, "obat", 0) and o.at == 0)
	check("obmap out of range", not OB.Act(s, "obmap", 3) and not OB.Act(s, "obmap", 1.5) and not OB.Act(s, "obmap", -1))
	check("obmap 2", OB.Act(s, "obmap", 2) and o.map == 2)
	-- manager and margin rate are different actions
	check("hire manager", OB.Act(s, "mgr") and o.mgr == true)
	local r0 = OB.MgS(o).r
	OB.Act(s, "mgrate")
	check("margin rate cycles without touching the manager", OB.MgS(o).r ~= r0 and o.mgr == true)
	-- old saves
	local old = { cash = 0, econ = s.econ, ob = { name = "Old", tier = 1, run = 0, capital = 1, reserves = 1, deposits = 0, depRate = 0.02, loans = {}, rep = 50, emerg = 0, customers = {}, nc = 0, hist = {}, t = 0, m = 0, div = 0, inj = 0, cid = 0, apps = {}, crit = { cr = 620, rk = 0.5 }, lm = 0.03 } }
	OB.Fix(old.ob)
	check("old save defaults map/at", old.ob.map == 0 and old.ob.at == 0)
end

-- 4. obPH: dots, 24 kept
do
	local c = { id = 1 }
	for i = 1, 30 do
		OB.PH(c, i % 3 == 0 and "late" or "ok")
	end
	OB.PH(c, "def")
	check("history capped at 24", #c.ph.h == 24, #c.ph.h)
	check("newest is the default", c.ph.h[24] == -1)
	check("counts", c.ph.ok == 20 and c.ph.late == 10 and c.ph.def == 1)
	OB.PH(nil, "ok")
	check("missing customer ignored", true)
end

-- 5. loans keep the borrower's cid and the month records payments on that customer
do
	local s, o = bank()
	o.reserves = 1e9
	local cust = { id = 77, n = "A B", ty = "i", cr = 800, inc = 1e5, risk = 0, ph = nil }
	table.insert(o.customers, cust)
	table.insert(o.apps, { id = 500, cid = 77, n = "A B", ty = "i", cr = 800, risk = 0, amt = 10000, term = 12, rate = 0.05, exp = 99 })
	check("approve", OB.Approve(o, 500))
	check("loan has cid", o.loans[1] and o.loans[1].cid == 77)
	OB.Month(s, {})
	check("payment recorded", cust.ph and #cust.ph.h >= 1, cust.ph and #cust.ph.h)
end

-- wave 2: manager fee, profit account controls, founder loan, revoke, auto-cut, default log, health, alerts (web obMgrSet, obPWd,
-- obPBack, obpsw, obPull, obRepay, obRevoke, obRevokeCust, obCloseDep, autoCut, obDefault dlog, obHealth, obNote/OBNF)
do
	local s, o = bank()
	s.cash = 100
	local ok = OB.Act(s, "mgr")
	check("manager refused without the fee", not ok and not o.mgr)
	s.cash = 1e9
	local c0 = s.cash
	check("manager hire charges 3 x pay", OB.Act(s, "mgr") and o.mgr and near(c0 - s.cash, OB.C.mgrPay * 3), c0 - s.cash)
	c0 = s.cash
	check("manager let go is free", OB.Act(s, "mgr") and not o.mgr and s.cash == c0)
	o.pacct = 1000
	OB.Act(s, "pwd", 300)
	check("partial profit withdraw", near(o.pacct, 700))
	local r0 = o.reserves
	OB.Act(s, "pback")
	check("profit back to reserves", o.pacct == 0 and near(o.reserves - r0, 700))
	check("psweep only web shares", not OB.Act(s, "psweep", 0.3) and OB.Act(s, "psweep", 0.25) and o.psweep == 0.25)
	r0, c0 = o.reserves, s.cash
	check("pull from reserves", OB.Act(s, "pull", 5000) and near(r0 - o.reserves, 5000) and near(s.cash - c0, 5000) and o.owed == 5000)
	check("pull over reserves refused", not OB.Act(s, "pull", o.reserves + 1))
	OB.Act(s, "repay")
	check("repay founder loan", o.owed == 0 and near(o.reserves, r0))
	-- revoke: a customer with a loan and a card
	local cu = o.customers[1]
	table.insert(o.loans, { id = 901, cid = cu.id, n = cu.n, risk = 0.3, rate = 0.08, bal = 5000, pay = 200, st = "late", miss = 1 })
	table.insert(o.cards, { id = 902, cid = cu.id, n = cu.n, risk = 0.3, rate = 0.2, bal = 800, lim = 2000, st = "active", miss = 0 })
	local nc0 = o.nc
	local okr = OB.Act(s, "rev", "l", 901)
	local left = 0
	for _, x in ipairs(o.loans) do
		left += x.id == 901 and 1 or 0
	end
	for _, x in ipairs(o.cards) do
		left += x.id == 902 and 1 or 0
	end
	check("revoke closes the whole account", okr and left == 0 and cu.rev == true and cu.cr == 300, left)
	check("revoked balances go to collections", #o.coll >= 2)
	check("default log kept", type(o.dlog) == "table" and #o.dlog >= 2 and o.dlog[1].bal == 5000)
	check("closed deposit drops a customer", o.nc == math.max(0, nc0 - 1))
	-- auto-cut off: a 3rd miss keeps the loan (late), on: revoked at month end
	local s2, o2 = bank()
	o2.autoCut = 0
	local c2 = o2.customers[2]
	table.insert(o2.loans, { id = 950, cid = c2.id, n = c2.n, risk = 1, rate = 0.9, bal = 1e5, pay = 10, st = "late", miss = 9 })
	OB.Month(s2, {})
	local still = false
	for _, x in ipairs(o2.loans) do
		still = still or x.id == 950
	end
	check("auto-cut off keeps missing loans", still)
	OB.Act(s2, "autocut")
	check("auto-cut toggles on", o2.autoCut == 1)
	local guard = 0
	repeat
		OB.Month(s2, {})
		still = false
		for _, x in ipairs(o2.loans) do
			still = still or x.id == 950
		end
		guard += 1
	until not still or guard > 30
	check("auto-cut on revokes after a miss", not still)
	-- health score
	local h = OB.Health(s)
	check("health 0-100 with reasons list", type(h.s) == "number" and h.s >= 0 and h.s <= 100 and type(h.why) == "table")
	o.reserves = -1
	check("negative reserves cap health at 18", OB.Health(s).s <= 18)
	-- alerts: muted types go only to the bank log
	check("unknown alert refused", not OB.Act(s, "nf", "zzz"))
	OB.Act(s, "nf", "eco")
	local lg = {}
	OB.Note(s, lg, "eco", "x")
	OB.Note(s, lg, "def", "y")
	check("muted alert skips the log, kept in bank log", #lg == 1 and lg[1] == "y" and o.blog[#o.blog] == "y" and o.blog[#o.blog - 1] == "x")
end

-- wave 6: Analytics data (web hist d / recov, S.econ.h) and the default log's customer id (detail sheet)
do
	local s, o = bank()
	o.rcv = 123
	OB.Month(s, {})
	local h = o.hist[#o.hist]
	check("hist keeps write-offs and recoveries", h.d ~= nil and h.recov == 123, h.recov)
	check("econ history kept", type(s.econ.h) == "table" and #s.econ.h == 1 and s.econ.h[1].b == s.econ.base)
	for _ = 1, 40 do
		OB.Month(s, {})
	end
	check("econ history capped at 36", #s.econ.h == 36 and #o.hist <= OB.C.histKeep)
end

print(("obank: %d passed, %d failed"):format(pass, fail))

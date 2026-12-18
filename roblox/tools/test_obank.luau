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

print(("obank: %d passed, %d failed"):format(pass, fail))

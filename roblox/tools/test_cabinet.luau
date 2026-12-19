-- Stub tests for Shared/Cabinet.lua (web CAB, cabOthers, cabWeak, cabCheck, CABCFG, cabState, cabPropose, cabVote, cabVeto, cabMove,
-- cabRun, cabApply) and the Office takeover / owned-country rules (web polAnnex, bid*, polLoyal, polRelease, presSwitch, polAtHome),
-- plus CM.TkBuy refusing a country with a pending player purchase (s.csb). Money exactly once: ops applied once per id under lost
-- answers, retries and two servers racing on the same doc.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_cabinet.luau -a "$(cat roblox/src/shared/Cabinet.lua)" "$(cat roblox/src/shared/Office.lua)" "$(cat roblox/src/shared/Commons.lua)"
local srcC, srcO, srcM = ...
assert(type(srcC) == "string" and #srcC > 1000 and type(srcO) == "string" and type(srcM) == "string", "pass sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local roll = 0.5
local fm = setmetatable({ random = function(...)
	if select("#", ...) == 0 then
		return roll
	end
	return math.random(...)
end }, { __index = math })
local SCALE = { Canada = 1, Japan = 2, Brazil = 3, Chile = 1 }
local function cityOf(n)
	for i, c in ipairs(Data.Cities) do
		if c.country == n then
			return i
		end
	end
end
local LAWS = { tax = { n = "Corporate tax", v = { "10%", "15%", "20%", "25%", "30%" } }, rent = { n = "Rent control", v = { "Off", "On" } } }
local GovStub = { SCALE = SCALE, LAWS = LAWS, LORDER = { "tax", "rent" } }
function GovStub.G(s, n)
	s.gov = s.gov or {}
	s.gov[n] = s.gov[n] or { laws = { tax = 2, rent = 0 }, appr = 50 }
	return s.gov[n]
end
local armyLog = {}
local Army = { C = { batch = 5, warMob = 0.04, units = { inf = { n = "Infantry", cost = 120e3 } } }, ORDER = { "inf" } }
function Army.AnnexCost(s, n)
	return 4e6 * (SCALE[n] or 1)
end
function Army.Pfx()
	return 0
end
function Army.EndWar(s, n, kind, log)
	table.insert(armyLog, kind)
	s.pol.mil.wars[n] = nil
	table.insert(log, "ended " .. kind)
end
function Army.Kill(s, f)
	table.insert(armyLog, "kill")
end
function Army.Act(s, a, k)
	table.insert(armyLog, a .. k)
	local c = 600e3
	if s.cash < c then
		return false, "no cash"
	end
	s.cash -= c
	return true, "+5 Infantry"
end
function Army.AtHome(s)
	return true
end
local Staff = { Has = function(s, k)
	return s.off and s.off.d and s.off.d[k] ~= nil
end }
local mods = { GameData = Data, Gov = GovStub, Army = Army, Staff = Staff, War = { SCALE = SCALE, COUNTRIES = { "Brazil", "Canada", "Chile", "Japan" } }, Pres = { Fx = function()
	return 0
end }, Pulse = { Ann = function() end }, WarFund = { Pair = function(a, b)
	return a .. "|" .. b
end }, Diplomacy = { Base = function()
	return 10
end }, Mars = {} }
local function load(src, name)
	local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n)
		return n
	end } }, math = fm, warn = function() end, require = function(n)
		return assert(mods[n], "unstubbed " .. tostring(n))
	end }, { __index = getfenv(1) })
	local f = assert(loadstring(src, "=" .. name))
	setfenv(f, env)
	return f()
end
local Off = load(srcO, "Office")
mods.Office = Off
local CB = load(srcC, "Cabinet")
mods.Cabinet = CB
local CM = load(srcM, "Commons")
local now = 1.8e9

-- ===== seats =====
local dir = {
	[11] = { u = 11, n = "A", c = "Canada", r = 3, w = 500, s = 10 },
	[12] = { u = 12, n = "B", c = "Canada", r = 2, w = 100, s = 10 },
	[13] = { u = 13, n = "C", c = "Canada", r = 2, w = 50, s = 20 },
	[14] = { u = 14, n = "D", c = "Canada", r = 2, w = 900, s = 30 },
	[15] = { u = 15, n = "E", c = "Japan", r = 2, w = 1, s = 1 },
}
check("others", #CB.Others(dir, "Canada", 2, 99) == 3 and #CB.Others(dir, "Canada", 2, 12) == 2)
check("seats", CB.Seats(dir, "Canada", 99, true) == 5 and CB.Seats({}, "Canada", 1, false) == 1)
check("free seat", CB.Seat(dir, "Canada", 1, 99) == nil)
local foe = CB.Seat(dir, "Canada", 2, 99, function()
	return false
end)
check("full seat: challenge the weakest", type(foe) == "table" and foe.u == 13)
check("full seat: dev holders immune", type(CB.Seat(dir, "Canada", 3, 99, function(u)
	return u == 11
end)) == "string")
check("dev runner never blocked", CB.Seat(dir, "Canada", 2, 99, nil, true) == nil)
-- Office run uses the hook
Off.SeatHook = function(s, n, r, isDev)
	return CB.Seat(dir, n, r, 99, function()
		return false
	end, isDev)
end
roll = 0
local runner = { cash = 1e9, pol = { r = 1, c = "Canada", appr = 60, since = 0, cd = 0, taxCd = 0 } }
local ok, msg = Off.Act(runner, "run", nil, 1e9, false)
check("run against a full office names the beaten holder", ok and runner.pol.r == 2 and msg:find("You beat C"), msg)
Off.SeatHook = nil
-- cabCheck: with me + 3 others in Minister seats (cap 3): the newest stays, lowest net worth goes
local log = {}
local me = { cash = 0, pol = { r = 2, c = "Canada", since = 5, appr = 60 } }
check("weakest older holder loses the seat", CB.Check(me, dir, 99, 10e3, nil, log) and me.pol.r == -1 and #log == 1, log[1])
me = { cash = 0, pol = { r = 2, c = "Canada", since = 50, appr = 60 } }
check("newest keeps the seat", not CB.Check(me, dir, 99, 1, nil, {}) and me.pol.r == 2)
me = { cash = 0, devp = true, pol = { r = 2, c = "Canada", since = 5, appr = 60 } }
check("dev account immune", not CB.Check(me, dir, 99, 1, nil, {}) and me.pol.r == 2)
me = { cash = 0, pol = { r = 2, c = "Canada", since = 5, appr = 60 } }
check("rich holder keeps the seat", not CB.Check(me, dir, 99, 60e3, nil, {}) and me.pol.r == 2)

-- ===== bills =====
local L = { cash = 1e12, pol = { r = 3, c = "Canada", appr = 60, ctrl = {}, mil = { wars = { Japan = {} } } } }
check("bill: law clamps value", CB.Bill(L, "law", "tax", 99).val == 4)
check("bill: own country refused", CB.Bill(L, "wto", "Canada") == nil)
check("bill: unemb without embargo refused", CB.Bill(L, "unemb", "Japan") == nil)
check("bill: not in office refused", CB.Bill({ pol = { r = -1 } }, "law", "tax", 1) == nil)
local function mkBill(id, k, seats, extra)
	local d = CB.Bill(L, k, extra and extra[1] or "Japan", extra and extra[2])
	d.id, d.by, d.bn, d.at, d.exp, d.seats, d.yes, d.no, d.st, d.done = id, 1, "P", now, now + CB.C.billHrs, seats, { 1 }, {}, "open", false
	return d
end
local doc = nil
local nd, out = CB.TPropose(doc, mkBill("b1", "law", 3, { "tax", 0 }), now)
doc = nd
check("propose", out == "ok" and #doc.b == 1 and CB.State(doc.b[1], now) == "open")
check("one seat passes at once", CB.State(mkBill("x", "law", 1, { "tax", 0 }), now) == "passed")
check("duplicate id ignored", (CB.TPropose(doc, mkBill("b1", "law", 3, { "tax", 0 }), now)) == nil)
check("expired fails", CB.State(doc.b[1], now + CB.C.billHrs + 1) == "failed")
nd, out = CB.TVote(doc, "b1", 1, true, now)
check("double vote refused", nd == nil and out == "You already voted")
nd, out = CB.TVote(doc, "b1", 2, true, now)
doc = nd
check("majority passes", out == "passed" and CB.State(doc.b[1], now) == "passed")
check("vote on closed bill refused", (CB.TVote(doc, "b1", 3, true, now)) == nil)
for i = 2, 9 do
	doc = CB.TPropose(doc, mkBill("o" .. i, "emb", 5), now) or doc
end
nd, out = CB.TPropose(doc, mkBill("o10", "emb", 5), now)
check("at most 8 open bills", nd == nil and out:find("Too many"), out)
nd, out = CB.TVeto(doc, "o2", now)
doc = nd
check("veto", out == "vetoed" and CB.State(CB.Find(doc, "o2"), now) == "vetoed")
nd, out = CB.TVote(doc, "o3", 2, false, now)
nd, out = CB.TVote(nd, "o3", 3, false, now)
nd, out = CB.TVote(nd, "o3", 4, false, now)
check("can no longer pass -> failed", out == "failed")
for i = 1, 30 do
	doc.b[i] = doc.b[i] or mkBill("f" .. i, "emb", 1)
end
doc = CB.TPropose(doc, mkBill("new", "law", 1, { "rent", 1 }), now) or doc
check("keeps the newest 20", #doc.b <= CB.C.keep and doc.b[1].id == "new")
-- apply passed laws once per member save
local M = { cash = 0, pol = { r = 1, c = "Canada" } }
local d2 = { b = { mkBill("L1", "law", 1, { "tax", 4 }), mkBill("E1", "emb", 1) } }
log = {}
check("apply passed bills", CB.Apply(M, d2, now, log) == 2 and M.gov.Canada.laws.tax == 4 and M.pol.tax == 4 and M.gov.Canada.emb.Japan == now)
check("apply only once", CB.Apply(M, d2, now, {}) == 0)
M.gov.Canada.laws.tax = 1
CB.Apply(M, d2, now, {})
check("re-read does not re-apply", M.gov.Canada.laws.tax == 1)

-- ===== funds: exactly once =====
local store = {}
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
-- UpdateAsync model: fn on a copy; write if non-nil; "lost" = committed but caller sees failure
local function ua(op, uid, lost)
	local nd3, res = CB.TOp(deep(store.v), op, uid, now)
	if nd3 then
		store.v = nd3
	end
	if lost then
		return false
	end
	return true, res
end
local P = { cash = 1e9, pol = { r = 1, c = "Canada" }, cabq = {} }
local op = { id = "d1", c = "Canada", t = "dep", k = "war", amt = 1e8 }
P.cash -= op.amt
P.cabq[op.id] = op
check("lost answer is not settled", not ua(op, 7, true) and P.cabq.d1 == op)
local okR, res = ua(op, 7)
check("retry reads the stored result", okR and res.a == 1e8 and store.v.f.war == 1e8 and store.v.dep["7"].war == 1e8)
local m1 = CB.Settle(P, op, res, {}, {})
check("deposit settles once", m1 and P.cash == 9e8 and P.cabq.d1 == nil and CB.Settle(P, op, res, {}, {}) == nil and P.cash == 9e8)
-- full fund refunds once
store.v.f.arms = CB.C.maxFund
local op2 = { id = "d2", c = "Canada", t = "dep", k = "arms", amt = 5e6 }
P.cash -= op2.amt
P.cabq.d2 = op2
okR, res = ua(op2, 7)
CB.Settle(P, op2, res, {}, {})
local _, res2 = ua(op2, 7)
CB.Settle(P, op2, res2, {}, {})
check("full fund: refunded exactly once", P.cash == 9e8 and store.v.f.arms == CB.C.maxFund)
-- withdraw: member only their own deposit, leader anything; twice the same op pays once
local w1 = { id = "w1", c = "Canada", t = "wd", k = "war", want = 5e8, lead = false }
P.cabq.w1 = w1
okR, res = ua(w1, 8) -- uid 8 has no deposit
check("member without deposit gets nothing", res.a == 0)
CB.Settle(P, w1, res, {}, {})
check("refused withdrawal pays nothing", P.cash == 9e8)
local w2 = { id = "w2", c = "Canada", t = "wd", k = "war", want = 5e8, lead = false }
P.cabq.w2 = w2
ua(w2, 7, true)
okR, res = ua(w2, 7)
CB.Settle(P, w2, res, {}, {})
check("member withdraws own deposit once", P.cash == 1e9 and store.v.f.war == 0 and store.v.dep["7"].war == 0)
-- two servers race the same op: one apply
local w3 = { id = "w3", c = "Canada", t = "wd", k = "arms", want = 1e9, lead = true }
local before = store.v.f.arms
local _, ra = ua(w3, 9)
local _, rb = ua(w3, 9)
check("racing retries pay once", ra.a == rb.a and ra.a == 1e9 and store.v.f.arms == before - 1e9)
-- stale ops: older than opMax with no stored result are refused (deposit refunded); an applied one still reads its result
do
	check("opMax < opKeep", CB.C.opMax < CB.C.opKeep and CB.C.opKeep >= 365 * 86400)
	local fw = store.v.f.war
	local sd = { id = "s1", c = "Canada", t = "dep", k = "war", amt = 1e6, at = now - CB.C.opMax - 1 }
	P.cash -= sd.amt
	P.cabq.s1 = sd
	local c0 = P.cash
	local _, rs = ua(sd, 7)
	check("stale deposit refused", rs.a == 0 and store.v.f.war == fw)
	CB.Settle(P, sd, rs, {}, {})
	check("stale deposit refunded once", P.cash == c0 + 1e6 and P.cabq.s1 == nil)
	local sw = { id = "s2", c = "Canada", t = "wd", k = "war", want = 1e6, lead = true, at = now - CB.C.opMax - 1 }
	local _, rw = ua(sw, 7)
	check("stale withdrawal cancelled", rw.a == 0 and store.v.f.war == fw)
	-- applied long ago (within opKeep): the stored result wins, no refund
	store.v.ops.s3 = { a = 5e5, t = now - CB.C.opMax - 10 }
	local s3 = { id = "s3", c = "Canada", t = "dep", k = "war", amt = 5e5, at = now - CB.C.opMax - 20 }
	local _, r3 = ua(s3, 7)
	check("old applied op keeps its result", r3.a == 5e5)
	local fresh = { id = "s4", c = "Canada", t = "dep", k = "war", amt = 1e3, at = now - 10 }
	local _, r4 = ua(fresh, 7)
	check("fresh op applies", r4.a == 1e3 and store.v.f.war == fw + 1e3)
end
-- leader withdrawal re-checked at apply time on the server's own save
do
	local Lx = { pol = { r = #CB.SEATS, c = "Canada" } }
	local wl = { id = "l1", t = "wd", c = "Canada", k = "war", want = 1e9, lead = true }
	check("leader keeps lead", CB.Recheck(Lx, wl).lead == true)
	check("leader of another country loses lead", CB.Recheck(Lx, { id = "l9", t = "wd", c = "Brazil", k = "war", want = 1e9, lead = true }).lead == false)
	Lx.pol.r = 1
	check("demoted loses lead", CB.Recheck(Lx, wl).lead == false)
	store.v.f.war = 1e9
	local _, rl = ua(wl, 4242) -- no deposit for 4242
	check("demoted leader can't take beyond own deposit", rl.a == 0 and store.v.f.war == 1e9)
end
-- run a passed bill once (war: win roll)
store.v.f.war = 1e9
store.v.b = { mkBill("W", "war", 1) }
local cost = CB.Cost(L, store.v.b[1])
check("war bill cost (annexCost x warMob x warCost)", cost == math.floor(4e6 * 2 * 0.04 * 0.5 + 0.5))
local r1 = { id = "r1", c = "Canada", t = "run", k = "war", bill = "W", amt = cost, b = { k = "war", tg = "Japan" } }
L.cabq = { r1 = r1 }
_, res = ua(r1, 1)
local r1b = { id = "r1b", c = "Canada", t = "run", k = "war", bill = "W", amt = cost, b = { k = "war", tg = "Japan" } }
local _, resb = ua(r1b, 1)
check("bill carried out once", res.a == cost and resb.a == 0 and store.v.f.war == 1e9 - cost and store.v.b[1].done)
log = {}
local msg2 = CB.Settle(L, r1, res, { rnd = function()
	return 0.1
end }, log)
check("war bill wins under 42%", armyLog[#armyLog] == "win" and msg2)
-- arms bill: the fund pays the recruit
store.v.f.arms = 1e9
store.v.b = { mkBill("A", "arms", 1, { "inf" }) }
local ca = CB.Cost(L, store.v.b[1])
local r2 = { id = "r2", c = "Canada", t = "run", k = "arms", bill = "A", amt = ca, b = { k = "arms", key = "inf" } }
L.cabq = { r2 = r2 }
local c0 = L.cash
_, res = ua(r2, 1)
CB.Settle(L, r2, res, {}, {})
check("arms bill paid by the fund, not the Leader", L.cash == c0 and ca == 600e3)

-- ===== takeover elections (polAnnex) =====
local lawCity = cityOf("Japan")
local T = { cash = 1e12, shops = { { k = "lawfirm", city = lawCity } }, off = { d = { camp = {}, mkt = {} } }, pol = { r = 3, c = "Canada", appr = 95, since = 0, cd = 0, taxCd = 0, ctrl = {} } }
check("annex: needs approval", Off.BidWhy({ cash = 0, pol = { r = 3, appr = 50 } }, "Japan") ~= nil)
check("annex: needs a law firm there", Off.BidWhy(T, "Brazil"):find("law firm"))
check("annex: cost = Councillor cost x 10", Off.BidCost(T, "Japan") == math.floor(25e3 * 2 * 10 + 0.5))
roll = 0
for i = 1, 3 do
	ok, msg = Off.Act(T, "annex", "Japan", 1e12, false)
end
check("annex: three races win the country", ok and T.pol.ctrl.Japan and T.pol.ctrl.Japan.loy == 60 and T.pol.bid == nil, msg)
check("annex: influence income", Off.Pay(T) == 6000 * 1 + 3000 * 2)
roll = 0.99
T.shops[1].city = cityOf("Chile")
ok = Off.Act(T, "annex", "Chile", 1e12, false)
check("annex: a loss sets the cooldown and costs approval", not ok and T.pol.acd > 0 and T.pol.appr == 95 - 8)
check("annex: cooldown", not Off.Act(T, "annex", "Chile", 1e12, false))
check("annex: dev skips the rules", Off.BidWhy({ cash = 0, pol = { appr = 0 } }, "Chile", true) == nil and Off.BidCost(T, "Chile", true) == 0)
-- aid + release
T.pol.ctrl.Japan.loy = 50
local cash0 = T.cash
ok = Off.Act(T, "aid", "Japan", 1e12, false)
check("aid package", ok and T.pol.ctrl.Japan.loy == 65 and T.cash == cash0 - math.floor(4e6 * 2 * 0.015 + 0.5))
ok = Off.Act(T, "release", "Japan", 1e12, false)
check("release", ok and T.pol.ctrl.Japan == nil)
-- govern an owned country (presSwitch)
T.pol.mil = { units = { inf = 5 } }
T.pol.own = { Brazil = { since = 1, buy = 9, mil = { units = { inf = 50 } } }, Chile = { hold = "x" } }
ok = Off.Act(T, "govern", "Brazil", 1e12, false)
check("govern swaps country and army", ok and T.pol.c == "Brazil" and T.pol.own.Canada and T.pol.own.Canada.mil.units.inf == 5 and T.pol.mil.units.inf == 50 and not T.pol.own.Brazil)
check("govern refuses a held sale", not Off.Act(T, "govern", "Chile", 1e12, false))
check("govern refuses a country not owned", not Off.Act(T, "govern", "Japan", 1e12, false))

-- ===== CM.TkBuy refuses a country with a pending player purchase =====
local B = { cash = 1e16, pol = { r = 3, c = "Canada" }, csb = { x1 = { c = "Japan", p = 5, at = now } } }
ok, msg = CM.TkBuy(B, "Japan", now, {})
check("tkbuy refused while s.csb holds it", not ok and B.cash == 1e16 and not (B.pol.own and B.pol.own.Japan), msg)
check("tkbuy other country fine", (CM.TkBuy(B, "Chile", now, {})))

-- opCap: a doc already holding CB.C.opCap results refuses new money ops without writing (the save refunds)
do
	local d = deep(store.v)
	d.ops = {}
	for i = 1, CB.C.opCap do
		d.ops["x" .. i] = { a = 1, t = now }
	end
	local nd, res = CB.TOp(d, { id = "cap1", c = "Canada", t = "dep", k = "war", amt = 5000, at = now }, 7, now)
	check("opCap: refused, nothing written", nd == nil and type(res) == "table" and res.a == 0 and (res.why or ""):find("busy") ~= nil, res and res.why)
	d.ops.x1 = nil
	local nd2, res2 = CB.TOp(d, { id = "cap2", c = "Canada", t = "dep", k = "war", amt = 5000, at = now }, 7, now)
	check("opCap: one below the cap applies", nd2 ~= nil and res2.a == 5000, res2 and res2.why)
end
print(("cabinet: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("cabinet tests failed")
end

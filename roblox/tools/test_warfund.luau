-- Stub tests for Shared/WarFund.lua (anonymous war funding, solo world) and its War.lua hooks, plus War.lua living wars (WlInit/WlDay/WlStrike).
-- WarFund.lua and War.lua read `script.Parent` at load, and the luau CLI sandboxes required modules, so their sources are passed in
-- as arguments and loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time and math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_warfund.luau -a "$(cat roblox/src/shared/WarFund.lua)" "$(cat roblox/src/shared/War.lua)"
local wfSrc, warSrc = ...
assert(type(wfSrc) == "string" and #wfSrc > 1000 and type(warSrc) == "string" and #warSrc > 1000, "pass WarFund.lua and War.lua sources as arguments (see header)")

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
local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- ---------- controllable clock and dice ----------
local clock = 1.8e9
local R = { q = {}, seed = 4242 }
local function lcg()
	R.seed = (R.seed * 1103515245 + 12345) % 2147483648
	return R.seed / 2147483648
end
local function force(...)
	R.q = { ... }
end
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #R.q > 0 and table.remove(R.q, 1) or lcg()
		if a == nil then
			return v
		end
		if b == nil then
			a, b = 1, a
		end
		return a + math.floor(v * (b - a + 1) * 0.999999)
	end,
}, { __index = math })
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })

-- ---------- stub modules ----------
local flags = { shield = false, inj = {} }
local claims = {}
local govs = {}
local RIV = {}
for i = 1, 8 do
	RIV[i] = { n = "Rival" .. i, cap = 100 * i }
end
POW = {}
ARMY = { str = 0, killed = 0 }
local Stubs = {
	GameData = Data,
	Gov = {
		G = function(_, n)
			govs[n] = govs[n] or { appr = 50 }
			return govs[n]
		end,
		OwnsIn = function(s, n)
			return (s.owns or {})[n] == true
		end,
	},
	Diplomacy = {
		Day = function() end,
		Power = function(_, n)
			return POW[n] or 100
		end,
		SidePower = function(_, w, sd)
			return POW[w[sd]] or 100
		end,
	},
	Army = {
		Str = function()
			return ARMY.str
		end,
		Kill = function(_, share)
			ARMY.killed += share
		end,
	},
	Retail = { RIVALS = RIV, RIVAL_START = { { 7 }, { 2 }, { 39 }, { 13 }, { 4 }, { 19 }, { 3 }, { 14 } } },
	Civil = {
		Claim = function(_, o)
			table.insert(claims, o)
			return o
		end,
		Inj = function(_, k)
			return flags.inj[k] == true
		end,
	},
	Intel = {
		Shield = function()
			return flags.shield
		end,
	},
	Antitrust = {
		LawRisk = function()
			return 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, os = fakeOs, warn = function() end }, { __index = getfenv(1) })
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
Stubs.War = load(warSrc, "War")
local War = Stubs.War
local WF = load(wfSrc, "WarFund")
Stubs.WarFund = WF
local C = WF.C

local function save(cash)
	return { cash = cash or 1e12, wars = {}, shops = {} }
end
local function wf(s, a, ...)
	return WF.Act(s, { dev = false, now = clock }, a, ...)
end
local function devwf(s, a, ...)
	return WF.Act(s, { dev = true, now = clock }, a, ...)
end

-- ---------- data and helpers ----------
check("config exported", C.min == 100000 and C.ptBase == 1e6 and C.esc == 0.85 and #C.hot == 12 and C.back.max == 3 and C.cr.hit == 0.92)
check("countries shared with War", War.SCALE.USA ~= nil and #War.COUNTRIES > 30 and type(War.Km) == "function")
check("pair is sorted", WF.Pair("USA", "China") == "China|USA" and WF.Pair("China", "USA") == "China|USA")
check("stage", WF.Stage(0)[2] == "Calm" and WF.Stage(49.9)[2] == "Tense" and WF.Stage(50)[2] == "Hostile" and WF.Stage(99)[2] == "Brink of War")
check("pt formula", near(WF.Pt("USA", "China"), 1e6 * math.sqrt(War.SCALE.USA + War.SCALE.China)))
check("tens cost", WF.TensCost("USA", "China") == math.max(1e5, math.floor(WF.Pt("USA", "China") * 6 + 0.5)))
do
	local s = { wf = "junk" }
	local d = WF.S(s)
	check("old save defaults", type(d.tot) == "table" and type(d.tens) == "table" and type(d.feed) == "table" and type(d.off) == "table" and type(d.cr) == "table")
end

-- ---------- send: escalate a rivalry ----------
do
	local s = save(1e9)
	local ok, msg = wf(s, "send", "e", "USA", "Mexico", 5e4)
	check("below minimum refused", not ok and msg:find("Minimum") ~= nil, msg)
	ok, msg = wf(s, "send", "e", "USA", "Mexico", 2e9)
	check("not enough cash refused", not ok and msg == "Not enough cash", msg)
	ok = wf(s, "send", "e", "USA", "USA", 1e6)
	check("same country refused", not ok)
	ok = wf(s, "send", "e", "Atlantis", "USA", 1e6)
	check("unknown country refused", not ok)
	ok = wf(s, "send", "e", "USA", "Mexico", "abc")
	check("non-number amount refused", not ok)
	ok = wf(s, "send", "e", "USA", "Mexico", 0 / 0)
	check("NaN amount refused", not ok)
	ok, msg = wf(s, "send", "e", "USA", "Mexico", 1e7)
	local T = s.wf.tens["Mexico|USA"]
	check("escalation accepted", ok and s.cash == 1e9 - 1e7, msg)
	check("meter rises by amt*esc/pt (no cap for players)", T and near(T.v, 1e7 * C.esc / WF.Pt("USA", "Mexico")), T and T.v)
	check("player-funded flag and funder total", T.pf == 1 and T.f.USA == 1e7)
	check("history record", s.wf.mine[1].amt == 1e7 and s.wf.mine[1].to == "USA" and s.wf.mine[1].k == "e")
	check("feed line", s.wf.feed[1].x:find("Anonymous donor") ~= nil or s.wf.feed[2].x:find("Anonymous donor") ~= nil)
end

-- ---------- a maxed meter breaks into war ----------
do
	local s = save(1e14)
	govs = {}
	wf(s, "send", "e", "Mexico", "USA", 1e7) -- Mexico gets a little
	local big = math.ceil(WF.Pt("USA", "Mexico") * 101 / C.esc)
	local ok = wf(s, "send", "e", "USA", "Mexico", big)
	local w = s.wars[1]
	check("war breaks out", ok and w ~= nil and w.l == 4 and w.a == "USA" and w.b == "Mexico" and w.att == "USA")
	check("meter removed", s.wf.tens["Mexico|USA"] == nil)
	check("war pinned for a day", w.pin == clock + 3600)
	local q = s.wf.q[tostring(w.id)]
	check("funds become war budgets", q and q.a == big and q.b == 1e7 and s.wf.tot[tostring(w.id)].a == big)
	check("approval +10 both sides", govs.USA.appr == 60 and govs.Mexico.appr == 60)
	local ok2, msg2 = wf(s, "send", "e", "USA", "Mexico", 1e6)
	check("at war: escalation refused", not ok2 and msg2:find("already at war") ~= nil, msg2)
	-- fund the war
	local cash = s.cash
	local ok3 = wf(s, "send", "w", w.id, "b", 5e6)
	check("fund a war", ok3 and s.wf.tot[tostring(w.id)].b == 1e7 + 5e6 and s.cash == cash - 5e6)
	check("fund unknown war refused", not wf(s, "send", "w", 999, "a", 5e6))
	-- War.Hour: a pinned war can't de-escalate
	Stubs.Diplomacy.Day = function() end
	force(0.99, 0.99, 0.99, 0.99)
	War.Hour(s, {})
	check("pinned war holds at 4", w.l == 4)
end

-- ---------- tension buttons ----------
do
	local s = save(1e12)
	s.wf = { tens = { ["China|USA"] = { v = 50, f = { USA = 0, China = 3e6 } } } }
	local c = WF.TensAmt(s, "China", "USA")
	local ok = wf(s, "tens", "China|USA", "tpeace")
	check("talks cut tension", ok and near(s.wf.tens["China|USA"].v, 50 - c / WF.Pt("China", "USA")) and s.cash == 1e12 - c)
	check("bad pair key refused", not wf(s, "tens", "USA|China", "tpeace") and not wf(s, "tens", 5, "tpeace"))
	check("cooled pair refused", not wf(s, "tens", "Japan|USA", "tpeace"))
	local cash = s.cash
	force(0.5) -- above 0.12: not caught
	local v0 = s.wf.tens["China|USA"].v
	ok = wf(s, "tens", "China|USA", "tarms")
	check("arms sale profit", ok and s.cash == cash - c + math.floor(c * 1.6 + 0.5))
	check("arms raise tension for the better-funded side", s.wf.tens["China|USA"].v > v0 and s.wf.tens["China|USA"].f.China == 3e6 + c)
	cash = s.cash
	force(0.01)
	ok = wf(s, "tens", "China|USA", "tarms")
	check("non-dev can be caught", not ok and s.cash == cash - c - c * 3)
	cash = s.cash
	force(0.01)
	ok = devwf(s, "tens", "China|USA", "tarms")
	check("dev is never fined", ok and s.cash > cash)
	wf(s, "tx", 25)
	check("click size x25", s.tensX == 25 and WF.TensAmt(s, "China", "USA") == WF.TensCost("China", "USA") * 25)
	wf(s, "tx", 7)
	check("bad click size resets to 1", s.tensX == 1)
end

-- ---------- review fixes: arms on a leftover meter for a pair at war; a war breaking out again clears its troops ----------
do
	local s = save(1e12)
	s.wars = { { id = 1, a = "USA", b = "China", l = 3 } }
	s.wf = { tens = { ["China|USA"] = { v = 50, f = { USA = 0, China = 3e6 } } } }
	local cash = s.cash
	force(0.5) -- not caught
	local ok, msg = wf(s, "tens", "China|USA", "tarms")
	check("arms on a pair at war: refused, nothing paid", not ok and s.cash == cash and msg:find("already at war") ~= nil, msg)
	force(0.5)
	ok = wf(s, "tens", "China|USA", "tpeace")
	check("talks on a leftover meter still work", ok and s.cash < cash)
end
do
	local s = save(1e14)
	s.wars = { { id = 7, a = "USA", b = "Mexico", l = 1, tr = { a = 500, b = 500 }, t0 = { a = 9, b = 9 } } }
	local big = math.ceil(WF.Pt("USA", "Mexico") * 101 / C.esc)
	local ok = wf(s, "send", "e", "USA", "Mexico", big)
	local w = s.wars[1]
	check("old war breaks out again", ok and #s.wars == 1 and w.l == 4 and w.att == "USA")
	-- web wfBreak: delete w.tr, then wlInit: fresh troops, and the better-funded side gets the head start on the front
	check("old war's troops re-raised fresh (web delete w.tr + wlInit)", type(w.tr) == "table" and w.tr.a == War.WlTroops(s, "USA") and w.tr.b == War.WlTroops(s, "Mexico") and w.t0.a == w.tr.a, w.tr and w.tr.a)
	check("better-funded side pushes with a head start", w.pu == "a" and w.fp == 50 + C.headFp, w.fp)
	-- the war budget then buys troops: paid from the budget, capped per day and in all (no troops from nothing, no refunds)
	local id = tostring(w.id)
	local q0, t0 = s.wf.q[id].a, w.tr.a
	force(0.99, 0.99, 0.99, 0.99, 0.99, 0.99)
	WF.Hour(s, true, {})
	local n = s.wf.g[id] and s.wf.g[id].a or 0
	check("budget buys troops after a break", n > 0 and n == math.floor(math.min(q0 / C.troop, w.t0.a * C.relDay / 24, w.t0.a * C.maxBoost)) and w.tr.a == t0 + n and s.wf.q[id].a == q0 - n * C.troop, n)
	local qb = s.wf.q[id].b
	s.wf.q[id].b = 0
	local tb = w.tr.b
	force(0.99, 0.99, 0.99, 0.99, 0.99, 0.99)
	WF.Hour(s, true, {})
	check("empty budget buys nothing", w.tr.b == tb and s.wf.q[id].b == 0, qb)
end

-- ---------- daily step ----------
do
	local s = save()
	s.pol = { r = 3, c = "USA" }
	s.pres = { ally = { Mexico = true } }
	s.wars = { { id = 1, a = "Japan", b = "China", l = 4, tr = { a = 1000, b = 1000 }, t0 = { a = 10000, b = 10000 } } }
	s.wf = { q = { ["1"] = { a = 1e8, b = 0 }, ["9"] = { a = 1, b = 1 } }, tot = { ["9"] = { a = 1, b = 1 } }, g = {}, tens = { ["Mexico|USA"] = { v = 30, f = {} }, ["India|Peru"] = { v = 0.5, f = {} } } }
	for i = 1, 30 do
		s.wf.tens["X" .. string.format("%02d", i) .. "|Y"] = { v = 10 + i, f = {}, pf = 1 }
	end
	force(0.99) -- AI skips
	WF.Hour(s, true, {})
	local n = 0
	for _ in pairs(s.wf.tens) do
		n += 1
	end
	check("allied meter (not player-funded) dropped", s.wf.tens["Mexico|USA"] == nil)
	check("meter cooled to 0 dropped", s.wf.tens["India|Peru"] == nil)
	check("cooling 1 a day", s.wf.tens["X30|Y"] and s.wf.tens["X30|Y"].v == 39)
	check("hotspots floored (none for a pair at war)", s.wf.tens["China|Japan"] == nil and s.wf.tens["Poland|Russia"].v == 42 and s.wf.tens["China|USA"].v == 45)
	check("pairs capped then hotspots added", n <= C.pairs + #C.hot)
	check("dead war budgets cleaned", s.wf.q["9"] == nil and s.wf.tot["9"] == nil)
	local g = s.wf.g["1"]
	local want = math.floor(math.min(1e8 / C.troop, 10000 * C.relDay / 24, 10000 * C.maxBoost))
	check("budget buys troops (living wars)", g and g.a == want and s.wars[1].tr.a == 1000 + want and s.wf.q["1"].a == 1e8 - want * C.troop)
end
do
	local s = save()
	WF.Hot(s)
	check("USA-China hotspot at 45", s.wf.tens["China|USA"].v == 45)
	s.wars = { { id = 1, a = "USA", b = "China", l = 3 } }
	s.wf.tens = {}
	WF.Hot(s)
	check("no hotspot meter for a pair at war", s.wf.tens["China|USA"] == nil)
end

-- ---------- AI donations ----------
do
	local s = save()
	s.rivals = { { nw = 1e12, cities = {} } }
	s.wf = { tens = { ["China|USA"] = { v = 40, f = {} } } }
	force(0.1, 0.5, 0.5, 0.2, 0.0, 0.9, 0.9) -- donate; rival 1; amount; no feud; pick a meter; key; no swap; escalate (not peace)
	local o = WF.AI(s, true, {})
	check("AI donation happens", o ~= nil and o.amt >= C.min, o and o.k)
	if o then
		check("AI rival net worth spent", s.rivals[1].nw == math.max(RIV[1].cap * 1e9 * 0.35, 1e12 - o.amt))
		if o.k == "e" then
			check("AI escalation capped at step", s.wf.tens["China|USA"].v - 40 <= C.step + 1e-9)
		end
	end
end

-- ---------- feuds ----------
do
	local s = save()
	s.shops = { { city = 8, k = "cart" } }
	s.rivals = { { nw = 1e12, cities = { 8, 6 } } }
	for i = 2, 8 do
		s.rivals[i] = { nw = 1e12, cities = {} }
	end
	claims = {}
	force(0.01, 0.0, 0.1, 0.5) -- feud; rival 1; vs you; length
	local x = WF.Feud(s, false, {})
	check("feud against you", x and x.a == 1 and x.b == -1 and x["end"] > clock)
	check("feud files a court claim", #claims == 1 and claims[1].k == "feud" and claims[1].amt == 25000 * 2)
	check("feud hit in shared city", WF.FeudHit(s, 8) == C.cr.hit and WF.FeudHit(s, 1) == 1)
	s.story = { rv = { feud = {}, cd = {}, sk = {} } }
	s.days = 7
	s.rivals[1].nw = 1e12
	for _ = 1, 40 do
		force(0.01, 0.0, 0.5, 0.1, 0.9, 0.9, 0.9)
		WF.AI(s, true, {})
		if s.story.rv.nd and s.story.rv.nd["1"] then
			break
		end
	end
	check("needling donation marks the story (web stNeedle)", s.story.rv.nd and s.story.rv.nd["1"] == 7)
	flags.shield = true
	check("counter-intel shield blocks the hit", WF.FeudHit(s, 8) == 1)
	flags.shield = false
	flags.inj["co:Rival1"] = true
	check("court injunction blocks the hit", WF.FeudHit(s, 8) == 1)
	flags.inj = {}
	clock += 13 * 3600
	check("feud ends", #WF.CR(s) == 0 and WF.FeudHit(s, 8) == 1)
	check("no feud data: hit 1", WF.FeudHit(save(), 8) == 1)
end

-- ---------- backer offers ----------
do
	local s = save(0)
	s.rivals = {}
	for i = 1, 8 do
		s.rivals[i] = { nw = 1e12, cities = {} }
	end
	force(0.01)
	check("no office: no offer", WF.Back(s, true, {}) == nil)
	s.pol = { r = 3, c = "USA" }
	force(0.01, 0.9, 0.5, 0.5, 0.0) -- offer; government; which gov; near pick; amount lowest
	local o = WF.Back(s, true, {})
	check("office holder gets an offer", o ~= nil and o.to == "USA" and o.k == "e" and o.amt >= C.back.lo and o.amt <= C.back.hi, o and o.amt)
	if o then
		local ok, msg = wf(s, "offer", o.id, true)
		check("take the money", ok and s.cash == o.amt and s.wf.tens[WF.Pair("USA", o.vs)] ~= nil, msg)
		check("accepted offer counts as earned", s.earned == o.amt, s.earned)
		check("offer used up", not wf(s, "offer", o.id, true))
	end
	force(0.01, 0.9, 0.5, 0.5, 0.0)
	local o2 = WF.Back(s, true, {})
	clock += 7 * 3600
	check("offer expires", o2 and not wf(s, "offer", o2.id, true))
	s.pol.r = -1
	check("losing office clears offers", #WF.Off(s) == 0)
end

-- ---------- tick ----------
do
	local s = save()
	WF.Tick(s, {}, { now = clock })
	check("first tick stamps the day and shows hotspots", s.wf.t == clock and s.wf.tens["China|USA"] ~= nil)
	local v = s.wf.tens["Poland|Russia"].v
	s.wf.tens["Poland|Russia"].v = 50
	WF.Tick(s, {}, { now = clock + 3599 })
	check("no step before an hour", s.wf.tens["Poland|Russia"].v == 50)
	force(0.99, 0.99, 0.99)
	WF.Tick(s, {}, { now = clock + 3600 })
	check("one step after an hour", s.wf.tens["Poland|Russia"].v == 49 and s.wf.t == clock + 3600, v)
	check("unknown action", not wf(s, "nope"))
end

-- ---------- living wars (War.WlInit / WlDay / WlStrike, web wlInit, wlDay, wlStrike) ----------
local function wlH()
	local L = { said = {}, conq = {} }
	L.H = {
		say = function(x, imp)
			table.insert(L.said, x)
		end,
		rel = function()
			return true
		end,
		conquer = function(w, a, b)
			table.insert(L.conq, { a, b })
			w.l = 0
		end,
	}
	return L
end
local half = function()
	return 0.5
end
do
	POW = { USA = 10000, Mexico = 100 }
	local s = save()
	local w = { id = 1, a = "USA", b = "Mexico", l = 4, att = "USA" }
	s.wars = { w }
	local d = { day = 3, ruler = {} }
	local L = wlH()
	War.WlDay(s, d, L.H, half)
	check("wlTroops = sqrt(power) x 5000", w.t0 and w.t0.a == 500000 and w.t0.b == 50000, w.t0 and w.t0.a)
	check("day 1 losses: a loses min(A*cap, eb*loss), b loses min(B*cap, ea*loss)", w.tr.a == 500000 - 1500 and w.tr.b == 50000 - 4000, w.tr.a .. "/" .. w.tr.b)
	check("losses split into infantry, vehicles, planes", w.ls.b.inf + w.ls.b.veh + w.ls.b.air == 4000 and w.ls.b.veh == 800 and w.ls.b.air == 400)
	check("stronger side pushes the front", w.pu == "a" and w.fp > 60 and w.fp < 62, w.fp)
	local bt = w.bt and Data.Cities[w.bt.c]
	check("battle for an enemy city", bt ~= nil and bt.country == "Mexico" and w.bt.s == "a" and w.bt.hb < 1)
	local got
	for i = 1, 6 do
		d.day += 1
		War.WlDay(s, d, L.H, half)
		if next(w.cc) then
			got = i
			break
		end
	end
	local id, side = next(w.cc)
	check("a city is captured", got ~= nil and side == "a" and Data.Cities[tonumber(id)].country == "Mexico" and w.ev[1] and w.ev[1].s == "a")
	check("capture news", L.said[#L.said] and L.said[#L.said]:find("USA captured") ~= nil, L.said[#L.said])
	check("no conquest yet", #L.conq == 0)
	-- a strike on one of USA's cities kills 1% (missile) of USA's troops and counts as strike losses
	local usa
	for i, c in ipairs(Data.Cities) do
		if c.country == "USA" then
			usa = i
			break
		end
	end
	local before = w.tr.a
	check("missile strike thins troops", War.WlStrike(s, "msl", usa) and w.tr.a == before - math.floor(before * 0.01 + 0.5) and w.ls.a.stk == math.floor(before * 0.01 + 0.5))
	check("weapon without a WLSTK share does nothing", not War.WlStrike(s, "emp", usa) and w.tr.a == before - math.floor(before * 0.01 + 0.5))
	-- falls below level 3: captured cities handed back, troops cleared
	w.l = 2
	War.WlDay(s, d, L.H, half)
	check("cities handed back below level 3", w.cc == nil and w.tr == nil and w.bt == nil and L.said[#L.said]:find("hand back") ~= nil)
	check("no strike effect on a level-2 war", not War.WlStrike(s, "nuke", usa))
	-- back at war: fresh troops on the next day (old save style: no tr at all)
	w.l = 3
	War.WlDay(s, d, L.H, half)
	check("re-raised at level 3", type(w.tr) == "table" and w.t0.a == 500000)
end
do
	-- allies bring 35% of their troops; recovery of 3% a day up to the start strength
	POW = { USA = 10000, Mexico = 10000, Canada = 400 }
	local s = save()
	local w = { id = 2, a = "USA", b = "Mexico", l = 3, al = { Canada = "b" } }
	s.wars = { w }
	War.WlInit(s, w)
	w.tr.a = 300000
	War.WlDay(s, { day = 1, ruler = {} }, wlH().H, half)
	check("ally joins with 35% of its troops", w.at.Canada ~= nil and w.at.Canada <= math.floor(100000 * 0.35 + 0.5) and w.at.Canada > 30000, w.at.Canada)
	check("recovery +3% of base before the battle", w.tr.a < 300000 + 15000 and w.tr.a > 300000, w.tr.a)
	w.al = nil
	War.WlDay(s, { day = 2, ruler = {} }, wlH().H, half)
	check("ally that left is dropped", w.at.Canada == nil)
end
do
	-- collapse: an army down to a handful surrenders (dipConquer), but never the player's own country
	POW = { USA = 10000, Mexico = 100 }
	local s = save()
	local w = { id = 3, a = "USA", b = "Mexico", l = 4 }
	s.wars = { w }
	War.WlInit(s, w)
	w.tr.b = 10
	local L = wlH()
	War.WlDay(s, { day = 1, ruler = {} }, L.H, half)
	check("collapsed army surrenders", #L.conq == 1 and L.conq[1][1] == "USA" and L.conq[1][2] == "Mexico" and L.said[1]:find("collapsed") ~= nil)
	s = save()
	s.pol = { r = 3, c = "Mexico" }
	w = { id = 4, a = "USA", b = "Mexico", l = 4 }
	s.wars = { w }
	War.WlInit(s, w)
	w.tr.b = 10
	L = wlH()
	War.WlDay(s, { day = 1, ruler = {} }, L.H, half)
	check("the player's own country never falls this way", #L.conq == 0)
end
do
	-- the side you govern fights with your army (milStr x 100) and your army shares its losses
	POW = { USA = 100, Mexico = 10000 }
	local s = save()
	s.pol = { r = 3, c = "USA", mil = { units = { inf = 10 } } }
	ARMY.str, ARMY.killed = 1000, 0
	local w = { id = 5, a = "USA", b = "Mexico", l = 4 }
	s.wars = { w }
	War.WlInit(s, w)
	check("governed side adds your army", War.WlSide(s, w, "a") == w.tr.a + 100000)
	War.WlDay(s, { day = 1, ruler = {} }, wlH().H, half)
	check("your army shares the losses (milKill)", ARMY.killed > 0 and ARMY.killed < 0.1, ARMY.killed)
	ARMY.killed = 0
	s.pol.mil = nil
	check("no army: no player troops", War.WlPT(s) == 0)
	ARMY.str = 0
	-- a ruled country's war carries no troops
	local w2 = { id = 6, a = "USA", b = "Mexico", l = 4, tr = { a = 5, b = 5 }, cc = { ["1"] = "a" } }
	s.wars = { w2 }
	War.WlDay(s, { day = 1, ruler = { Mexico = "Peru" } }, wlH().H, half)
	check("ruled country: troops cleared", w2.tr == nil and w2.cc == nil)
	check("wlK formats", War.WlK(950) == "950" and War.WlK(1500) == "1.5k" and War.WlK(25000) == "25k" and War.WlK(2.5e6) == "2.5M")
end

-- ---------- world-war alerts (web wwScore / wwHour) and the Rising tensions list (web tensHtml) ----------
do
	local s = save()
	s.wars = { { id = 1, a = "USA", b = "Mexico", l = 4 }, { id = 2, a = "Russia", b = "Poland", l = 4 }, { id = 3, a = "China", b = "India", l = 3 } }
	s.wf = { tens = { ["Japan|USA"] = { v = 85, f = {} }, ["Egypt|Iraq"] = { v = 40, f = {} } } }
	local r = War.WwScore(s)
	check("ww score counts stage-4 wars and meters at 80+", r.w == 2 and r.t == 1 and r.n == 3, r.n)
	local log = {}
	War.WwHour(s, log)
	check("ww level 1 at 3", s.wwL == 1 and #log == 1 and string.find(log[1], "World on the brink: 2 full-scale wars and 1 tensions", 1, true) ~= nil, log[1])
	War.WwHour(s, log)
	check("ww no repeat at same level", #log == 1)
	s.wf.tens["Egypt|Iraq"].v = 90
	s.pol = { c = "France", r = 1, mil = { wars = { Germany = true } } }
	War.WwHour(s, log)
	check("ww level 2 at 5 (player war counts)", s.wwL == 2 and #log == 2 and string.find(log[2], "WORLD WAR WARNING", 1, true) ~= nil, log[2])
	s.wars, s.pol, s.wf.tens = {}, nil, {}
	War.WwHour(s, log)
	check("ww drop is silent but saved", s.wwL == 0 and #log == 2)
	s.wars = { { id = 1, a = "USA", b = "Mexico", l = 4 }, { id = 2, a = "Russia", b = "Poland", l = 4 } }
	War.WwHour(s, log, true)
	s.wf.tens = { ["Japan|USA"] = { v = 85, f = {} }, ["Egypt|Iraq"] = { v = 90, f = {} }, ["Chad|Mali"] = { v = 80, f = {} } }
	War.WwHour(s, log, true)
	check("ww quiet rise: saved, no line", s.wwL == 2 and #log == 2)
	-- ruled country and your-country-vs-X player war are not double counted
	s.dip = { ruler = { Mexico = "Peru" } }
	s.pol = { c = "Russia", r = 1, mil = { wars = { Poland = true } } }
	check("ww full wars skip ruled and player-war pairs", #War.WwFull(s) == 0 and War.WwCount(s).n == 1)
	s.wwL = nil
	check("old save without wwL loads", War.WwScore(s).n == 4 and (function() War.WwHour(s, {}) return s.wwL == 1 end)())
	-- tensions list
	local t = save()
	t.wars = { { id = 9, a = "China", b = "India", l = 3 } }
	t.wf = { tens = { ["Japan|USA"] = { v = 50, f = {} }, ["Mexico|USA"] = { v = 70, f = {} }, ["China|India"] = { v = 90, f = {} }, ["Canada|USA"] = { v = 0, f = {} } } }
	check("no business: no tensions list", #War.TensList(t, nil, false) == 0)
	check("dev sees the list", #War.TensList(t, nil, true) == 2)
	t.owns = { Peru = true }
	local ks = War.TensList(t, nil, false)
	check("list sorted, skips 0 and pairs at war", #ks == 2 and ks[1] == "Mexico|USA" and ks[2] == "Japan|USA", table.concat(ks, ","))
	local kj = War.TensList(t, "Japan", false)
	check("country filter", #kj == 1 and kj[1] == "Japan|USA")
	t.wf = nil
	check("no wf table: empty list", #War.TensList(t, nil, true) == 0 and War.WwScore(t).t == 0)
end

print(("warfund: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("warfund tests failed")
end

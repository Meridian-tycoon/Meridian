-- Stub tests for Shared/WarFund.lua (anonymous war funding, solo world) and its War.lua hooks.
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
local Stubs = {
	GameData = Data,
	Gov = {
		G = function(_, n)
			govs[n] = govs[n] or { appr = 50 }
			return govs[n]
		end,
	},
	Diplomacy = { Day = function() end },
	Army = {},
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
	check("old war's troops cleared (web delete w.tr)", w.tr == nil)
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

print(("warfund: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("warfund tests failed")
end

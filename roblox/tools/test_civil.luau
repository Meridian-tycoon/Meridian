-- Stub tests for Shared/Civil.lua: court claims from spies (web crtSpyRing, crtPlot, crtExpose, crtEvB) and freight (crtLate, crtCargo),
-- crtKey de-duplication, and the shared ICBM fallout / rebuild jobs (web unhPub / unhListen, rbjPub / rbjDel / rbjOther, rbTick, bizBlock).
-- Civil.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument and
-- loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time and math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_civil.luau -a "$(cat roblox/src/shared/Civil.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Civil.lua source as an argument (see header)")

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
		return a + math.floor(v * (b - a + 1))
	end,
}, { __index = math })
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })

-- ---------- stub modules ----------
local intel = { know = {}, net = {} }
local Stubs = {
	GameData = Data,
	Intel = {
		C = { k = 200000 },
		OP = { humint = { s = "HUMINT", cost = 0.8 }, ci = { s = "COUNTER", cost = 0.6 }, sigint = { s = "SIGINT", cost = 0.5 } },
		Know = function(_, n, k)
			return intel.know[n .. k] == true
		end,
		Net = function(_, n)
			return intel.net[n] or 0
		end,
		AimMult = function()
			return 1
		end,
		Shield = function()
			return false
		end,
	},
	Army = { W = { msl = { n = "Missile" }, nuke = { n = "Nuclear warhead" } } },
	Retail = { RIVALS = { { n = "Apex Logistics" }, { n = "Bolt Freight" } } },
	Staff = {
		LawK = function()
			return 1
		end,
		SecK = function(_, v)
			return v
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Civil")
assert(f, err)
setfenv(f, env)
local C = f()
local DAY = 3600

-- helpers
local function scale(n)
	local t = 0
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			t += c.size or 1
		end
	end
	return t
end
local CI = 1
local CITY = Data.Cities[CI]
local PC = CITY.country
local function cityIn(country, notCi)
	for i, c in ipairs(Data.Cities) do
		if c.country == country and i ~= notCi then
			return i
		end
	end
	for i, c in ipairs(Data.Cities) do
		if c.country ~= country then
			return i
		end
	end
end
local OTHER = Data.Cities[cityIn("__none__")].country ~= PC and Data.Cities[cityIn("__none__")].country or nil
for _, n in ipairs(C.COUNTRIES) do
	if n ~= PC then
		OTHER = n
		break
	end
end
local function newS(cash)
	return { cash = cash or 1e9, pol = { r = 1, c = PC }, shops = {} }
end

-- ---------- crtKey / claim basics ----------
do
	local s = newS()
	check("claim refuses amt 0", C.Claim(s, { k = "x", who = "co", n = "A", amt = 0 }) == nil)
	check("claim refuses NaN", C.Claim(s, { k = "x", who = "co", n = "A", amt = 0 / 0 }) == nil)
	local a = C.Claim(s, { k = "x", who = "co", n = "A", amt = 500, key = "k1" })
	check("claim with key", a ~= nil and a.amt == 500)
	check("same key claimed once", C.Claim(s, { k = "x", who = "co", n = "A", amt = 500, key = "k1" }) == nil)
	check("same key sued once", C.Sued(s, { k = "x", who = "co", n = "A", amt = 500, key = "k1" }) == nil)
	for i = 1, 70 do
		C.Claim(s, { k = "x", who = "co", n = "A", amt = 500, key = "z" .. i })
	end
	check("keys kept at 60", #s.court.keys == 60)
	check("claims kept at maxClaims", #s.court.claims == C.CRT.maxClaims)
	check("pl opponent edge", C.CRT.opp.pl == 0.04 and C.CRT.sueLate == 0.3)
end

-- ---------- spy claims ----------
do
	local s = newS()
	s.wars = { { a = OTHER, b = PC, l = 3 } }
	local n = C.SpyRing(s, PC, clock)
	check("spy ring blames the country most at odds", n == OTHER, n)
	local cl = s.court.claims[1]
	local want = math.floor(math.floor(200000 * 0.6 * math.max(1, scale(PC)) + 0.5) * 1.2 + 0.5)
	check("spy ring amount = intCost(ci, pc) x 1.2", cl and cl.amt == want, cl and cl.amt)
	check("spy ring ev 0.45 gov", cl.ev == 0.45 and cl.who == "gov" and cl.k == "spy")
	check("spy ring text", cl.txt == ("%s's spy ring was caught operating in %s"):format(OTHER, PC), cl.txt)
	-- no tension anywhere: a random foreign country
	local s2 = newS()
	local n2 = C.SpyRing(s2, PC, clock)
	check("spy ring random when calm", n2 ~= nil and n2 ~= PC)

	-- foiled plot
	local p = C.Plot(s, OTHER, "nuke", clock)
	check("plot claim", p ~= nil and p.k == "plot" and p.ev == 0.5)
	check("plot amount", p.amt == math.max(100, math.floor(200000 * 0.3 * math.max(3, scale(PC)) + 0.5)), p.amt)
	check("plot text", p.txt == ("%s planned a nuclear warhead strike on %s"):format(OTHER, PC), p.txt)
	check("plot once a game day per country", C.Plot(s, OTHER, "msl", clock + 10) == nil)
	check("plot again next day", C.Plot(s, OTHER, "msl", clock + DAY) ~= nil)
	check("plot needs an office", C.Plot({ cash = 0 }, OTHER, "msl", clock) == nil)

	-- exposed operation: sued at the International Court
	local c = C.Expose(s, OTHER, "humint", clock)
	check("expose sues", c ~= nil and c.def == true and c.court == "int" and c.who == "gov")
	check("expose amount = intCost(humint, n) x 1.5", c.amt == math.floor(math.floor(200000 * 0.8 * math.max(1, scale(OTHER)) + 0.5) * 1.5 + 0.5), c.amt)
	check("expose ev 0.7", c.ev == 0.7)
	check("expose needs your country", C.Expose({ cash = 0 }, OTHER, "humint", clock) == nil)

	-- intelligence evidence (crtEvB)
	local base = { who = "gov", k = "spy", n = OTHER, ev = 0.45 }
	check("no extra evidence", math.abs(C.Ev(s, base) - 0.45) < 1e-9)
	intel.know[OTHER .. "s"] = true
	intel.net[OTHER] = 2
	check("SIGINT + net 2 evidence", math.abs(C.Ev(s, base) - (0.45 + 0.15 + 0.08)) < 1e-9, C.Ev(s, base))
	check("evidence only vs governments", #C.EvB(s, { who = "co", k = "spy", n = OTHER }) == 0)
	intel.know[OTHER .. "i"] = true
	check("imagery for missile claims", math.abs(C.Ev(s, { who = "gov", k = "msl", n = OTHER, ev = 0.6 }) - 0.7) < 1e-9)
	check("evidence capped at 1", C.Ev(s, { who = "gov", k = "spy", n = OTHER, ev = 0.95 }) == 1)
	-- filing uses the boosted evidence
	local id = s.court.claims[1].id
	local ok = C.Act(s, { now = clock }, "file", id, 1, "dmg")
	check("file spy claim as office holder", ok)
	local filed = s.court.cases[1]
	check("filed case carries intel evidence", filed and filed.ev > 0.45, filed and filed.ev)
	intel.know, intel.net = {}, {}
end

-- ---------- freight claims ----------
do
	local s = newS()
	local j = { id = 7, dep = clock - 100, ri = 1, pay = 10000, tons = 40, g = "Steel" }
	force(0.5)
	check("late delivery: 70% no suit", C.Late(s, j, clock) == nil)
	force(0.1)
	local c = C.Late(s, j, clock)
	check("late delivery: suit", c ~= nil and c.who == "co" and c.n == "Apex Logistics" and c.amt == 8000 and c.ev == 0.55 and c.def == true and c.court == "nat")
	check("late text", c.txt == "your trucks delivered their 40 t of Steel late", c.txt)
	force(0.1)
	check("same contract sued once", C.Late(s, j, clock) == nil)
	force(0.1)
	check("unknown rival never sues", C.Late(s, { id = 8, dep = 1, ri = 99, pay = 100 }, clock) == nil)

	local h = { ri = 2, g = "steel", q = 50, to = CI, dep = clock - 50 }
	local cl = C.Cargo(s, h, clock)
	check("lost cargo claim", cl ~= nil and cl.amt == math.floor(Data.Goods.steel.price * 50 * 1.2 + 0.5) and cl.ev == 0.6 and cl.n == "Bolt Freight", cl and cl.amt)
	check("cargo text", cl.txt == ("lost your 50.0 steel shipment to %s"):format(CITY.name), cl.txt)
	check("same shipment claimed once", C.Cargo(s, h, clock) == nil)
	check("cheap cargo gives no claim", C.Cargo(s, { ri = 2, g = "sand", q = 2, to = CI, dep = 5 }, clock) == nil)
	check("old shipment without dep keys by arrival", C.Cargo(s, { ri = 2, g = "steel", q = 5, to = CI, arr = 77 }, clock) ~= nil)
end

-- ---------- shared fallout / rebuild jobs: writes and reads ----------
do
	local now = clock
	check("unh write", (C.ShWrite({ k = "unh", ci = CI, u = now + C.UNH_DAYS * DAY }, nil, 11, "Ann", now) or {}).u == now + C.UNH_DAYS * DAY)
	check("unh write refuses far future", C.ShWrite({ k = "unh", ci = CI, u = now + 1e9 }, nil, 11, "Ann", now) == false)
	check("unh write refuses past", C.ShWrite({ k = "unh", ci = CI, u = now - 5 }, nil, 11, "Ann", now) == false)
	check("unh write u = 0 ok", (C.ShWrite({ k = "unh", ci = CI, u = 0 }, nil, 11, "Ann", now) or {}).u == 0)
	check("unknown city refused", C.ShWrite({ k = "unh", ci = 99999, u = now + 10 }, nil, 11, "Ann", now) == false)
	check("fractional city refused", C.ShWrite({ k = "rbj", ci = 1.5, till = now + 10 }, nil, 11, "Ann", now) == false)
	local r = C.ShWrite({ k = "rbj", ci = CI, till = now + 5 * DAY }, nil, 11, string.rep("x", 50), now)
	check("rbj write name capped", r and #r.name == C.SH.name and r.by == 11)
	check("rbj refuses past", C.ShWrite({ k = "rbj", ci = CI, till = now - 1 }, nil, 11, "Ann", now) == false)
	check("rbjx removes own", C.ShWrite({ k = "rbjx", ci = CI }, { by = 11 }, 11, "Ann", now) == nil)
	check("rbjx leaves others", C.ShWrite({ k = "rbjx", ci = CI }, { by = 12 }, 11, "Ann", now) == false)
	check("keys", C.ShKey({ k = "unh", ci = 4 }) == "u4" and C.ShKey({ k = "rbjx", ci = 4 }) == "r4")

	local unh, rbj = C.ShRead({
		u1 = { u = now + DAY, by = 5, at = now },
		u2 = { u = now + 1e9, by = 5, at = now }, -- longer than the fallout window
		u3 = { u = now + DAY, by = "5", at = now }, -- bad uid
		u99999 = { u = now + DAY, by = 5, at = now }, -- no such city
		r1 = { by = 5, name = "Bo", till = now + DAY, at = now },
		r2 = { by = 5, name = "Bo", till = now - 1, at = now - 10 }, -- finished
		r3 = { by = 5, name = 7, till = now + DAY, at = now }, -- bad name
		r4 = { by = 5, name = "Bo", till = now + DAY, at = now + 1e6 }, -- written in the future
		junk = { u = 1 },
	}, now)
	local nu, nr = 0, 0
	for _ in pairs(unh) do
		nu += 1
	end
	for _ in pairs(rbj) do
		nr += 1
	end
	check("read keeps only valid fallout", nu == 1 and unh[1] ~= nil, nu)
	check("read keeps only valid jobs", nr == 1 and rbj[1] ~= nil and rbj[1].name == "Bo", nr)
end

-- ---------- outbox ----------
do
	local s = newS()
	for i = 1, 30 do
		C.ShQueue(s, { k = "rbj", ci = i, till = clock + 10 })
	end
	check("outbox capped", #s.civo == C.SH.max)
	C.ShQueue(s, { k = "rbjx", ci = 30 })
	local n30 = 0
	for _, op in ipairs(s.civo) do
		n30 += op.ci == 30 and 1 or 0
	end
	check("newer op for a city replaces older", n30 == 1 and s.civo[#s.civo].k == "rbjx")
end

-- ---------- strikes queue shared fallout ----------
do
	local s = newS()
	s.pol.mil = { strikes = { { city = CI, k = "icbm", t = clock, from = PC } } }
	C.Tick(s, {}, { now = clock })
	check("own ICBM is uninhabitable", C.Unh(s, CI, clock + 1))
	check("own ICBM queued for everyone", s.civo and s.civo[1] and s.civo[1].k == "unh" and s.civo[1].u == clock + C.UNH_DAYS * DAY)
	local s2 = newS()
	local ci2 = cityIn(PC, CI)
	s2.pol.mil = { strikes = { { city = ci2, k = "icbm", t = clock, from = OTHER, foe = true } } }
	C.Tick(s2, {}, { now = clock })
	check("enemy ICBM is not shared", s2.civo == nil or #s2.civo == 0)
	check("enemy ICBM still local fallout", C.Unh(s2, ci2, clock + 1))
end

-- ---------- merge: fallout from another player ----------
do
	local s = newS(1e12)
	s.pol = nil -- not this country's government (it can't bid on its own tenders)
	s.dmg = { [tostring(CI)] = { l0 = 0.5, t = clock - 10, k = "msl" } }
	-- my own job in that city
	force(0)
	local ok = C.Act(s, { now = clock }, "bid", CI, 1)
	check("bid won", ok and s.rb and s.rb[tostring(CI)] ~= nil)
	check("won bid queued a shared job", s.civo[#s.civo].k == "rbj")
	local cash = s.cash
	local unh = { [CI] = { u = clock + 100 * DAY, by = 99, at = clock } }
	check("merge applies fallout", C.ShMerge(s, unh, 11, clock + 5) == true)
	check("fallout makes the city uninhabitable", C.Unh(s, CI, clock + 6) and s.dmg[tostring(CI)].l0 == 1)
	check("merge is idempotent", C.ShMerge(s, unh, 11, clock + 6) == false)
	local log = {}
	C.Tick(s, log, { now = clock + 10 })
	check("fallout cancels my job without pay", s.rb[tostring(CI)] == nil and s.cash == cash)
	check("cancel queued a job delete", s.civo[#s.civo].k == "rbjx")
	check("blocked while uninhabitable", C.Block(s, CI, clock + 20):find("uninhabitable") ~= nil)
	-- a government elsewhere paid to rebuild it early
	check("rebuilt early applies", C.ShMerge(s, { [CI] = { u = 0, by = 98, at = clock + 30 } }, 11, clock + 40) == true and not C.Unh(s, CI, clock + 41))
	check("no money from merges", s.cash == cash)
end

-- ---------- other players' jobs block tenders and new businesses ----------
do
	local s = newS(1e12)
	s.pol = nil
	s.civu = 11
	s.dmg = { [tostring(CI)] = { l0 = 0.5, t = clock - 10, k = "msl" } }
	C.RBJ = { [CI] = { by = 12, name = "Bo", till = clock + DAY } }
	local ok, msg = C.Act(s, { now = clock }, "bid", CI, 1)
	check("no bid while someone else rebuilds", not ok and msg:find("Bo") ~= nil, msg)
	check("no new business there", C.Block(s, CI, clock):find("being rebuilt by Bo") ~= nil)
	C.RBJ = { [CI] = { by = 11, name = "Me", till = clock + DAY } }
	check("my own shared job doesn't block a bid", C.RbjOther(s, CI, clock) == nil)
	C.RBJ = { [CI] = { by = 12, name = "Bo", till = clock - 1 } }
	check("finished job no longer blocks", C.Block(s, CI, clock) == "")
	C.RBJ = {}
	-- republish: my job that the map doesn't show
	force(0)
	local okb, mb = C.Act(s, { now = clock }, "bid", CI, 1)
	check("bid after the other job ended", okb, mb)
	s.civo = {}
	C.ShMerge(s, {}, 11, clock + 1)
	check("own job republished", #s.civo == 1 and s.civo[1].k == "rbj" and s.civo[1].till > clock)
	check("own job blocks new businesses", C.Block(s, CI, clock + 1):find("by you") ~= nil)
	-- the job pays once when the city is rebuilt
	local j = s.rb[tostring(CI)]
	local cash = s.cash
	local log = {}
	C.Tick(s, log, { now = clock + C.DmgLeft(s, CI, clock + 1) + 5 })
	check("job pays once", s.rb[tostring(CI)] == nil and s.cash == cash + j.pay, s.cash - cash)
	C.Tick(s, log, { now = clock + 400 * DAY })
	check("no second pay", s.cash == cash + j.pay)
	check("finish queued delete", s.civo[#s.civo].k == "rbjx")
	-- cancel
	s.dmg[tostring(CI)] = { l0 = 0.5, t = clock + 500 * DAY, k = "msl" }
	force(0)
	C.Act(s, { now = clock + 500 * DAY }, "bid", CI, 1)
	check("rbcancel", (C.Act(s, { now = clock + 500 * DAY }, "rbcancel", CI)) and s.civo[#s.civo].k == "rbjx")
end

print(("civil: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

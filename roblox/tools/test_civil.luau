-- Stub tests for Shared/Civil.lua: court claims from spies (web crtSpyRing, crtPlot, crtExpose, crtEvB) and freight (crtLate, crtCargo),
-- crtKey de-duplication, and the shared ICBM fallout / rebuild jobs (web unhPub / unhListen, rbjPub / rbjDel / rbjOther, rbTick, bizBlock).
-- Civil.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument and
-- loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time and math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_civil.luau -a "$(cat roblox/src/shared/Civil.lua)"
-- Optional extra arguments add source checks of the wiring (handlers.build, the leave drain, the franchise offer pool):
--   ... -a "$(cat roblox/src/shared/Civil.lua)" "$(cat roblox/src/server/Main.server.lua)" "$(cat roblox/src/shared/Brands.lua)" "$(cat roblox/src/shared/Retail.lua)"
local src, serverSrc, brandsSrc, retailSrc = ...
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
-- Intel.Cost as in Shared/Intel.lua: INTCFG.k x op cost x the country's largest city size
local function maxSize(n)
	local sz = 1
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			sz = math.max(sz, c.size or 1)
		end
	end
	return sz
end
local IntelStub
IntelStub = {
		C = { k = 200000 },
		Cost = function(s, k, n)
			return math.floor(IntelStub.C.k * IntelStub.OP[k].cost * math.max(1, maxSize(n or (s.pol and s.pol.c) or "")) + 0.5)
		end,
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
}
local STORM = { on = nil } -- countries with a weather storm, read by the WorldExtras stub
local Stubs = {
	GameData = Data,
	Intel = IntelStub,
	Army = { W = { msl = { n = "Missile" }, nuke = { n = "Nuclear warhead" } } },
	Retail = { RIVALS = { { n = "Apex Logistics" }, { n = "Bolt Freight" } } },
	-- weather storms (WorldExtras.StormAt): the test sets stormOn[country] to put a storm over that country's cities
	WorldExtras = {
		StormAt = function(c)
			return (c and STORM.on and STORM.on[c.country]) and { id = "t" } or nil
		end,
	},
	Staff = {
		LawK = function()
			return 1
		end,
		SecK = function(_, v)
			return v
		end,
		Has = function(s, k)
			return s.ofh ~= nil and s.ofh[k] ~= nil
		end,
		P = function(s, k)
			return s.ofh and s.ofh[k] or 0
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
	local want = math.floor(math.floor(200000 * 0.6 * maxSize(PC) + 0.5) * 1.2 + 0.5)
	check("spy ring amount = Intel.Cost(ci, pc) x 1.2", cl and cl.amt == want, cl and cl.amt)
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
	check("expose amount = Intel.Cost(humint, n) x 1.5", c.amt == math.floor(math.floor(200000 * 0.8 * maxSize(OTHER) + 0.5) * 1.5 + 0.5), c.amt)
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
	local x = C.ShWrite({ k = "rbjx", ci = CI }, { by = 11, name = "Ann", till = now + DAY, at = now }, 11, "Ann", now)
	check("rbjx ends own live job", type(x) == "table" and x.by == 11 and x.till == 0)
	check("rbjx leaves others", C.ShWrite({ k = "rbjx", ci = CI }, { by = 12, name = "Bo", till = now + DAY, at = now }, 11, "Ann", now) == false)
	check("rbjx nothing stored: no write", C.ShWrite({ k = "rbjx", ci = CI }, nil, 11, "Ann", now) == false)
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
	-- wave 5: death-toll line (web deathPop: Killed / Wounded = dead × DEATHCFG.wound / Death rate)
	local s3 = newS()
	s3.pol.mil = { strikes = { { city = CI, k = "nuke", t = clock, from = PC } } }
	local lg = {}
	C.Tick(s3, lg, { now = clock })
	local line
	for _, l in ipairs(lg) do
		line = line or (l:find("killed", 1, true) and l)
	end
	check("death-toll line has wounded and death rate", line and line:find("wounded", 1, true) and line:find("death rate", 1, true), line)
	check("DEATHCFG.wound", C.DEATH.wound.nuke == 2 and C.DEATH.wound.icbm == 1.5)
	check("crtBy: company name at the national court, country at the international court", C.CrtBy({ name = "Acme" }, { court = "nat" }) == "Acme" and C.CrtBy({ pol = { c = "Peru" } }, { court = "int" }) == "Peru" and C.CrtBy({}, { court = "nat" }) == "Meridian Holdings")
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

-- ---------- counterintelligence is never a money machine (claims priced on the op cost Intel charges) ----------
do
	local s = { cash = 1e12, pol = { r = 0, c = "USA" }, shops = {}, wars = { { a = "China", b = "USA", l = 3 } } }
	local cost = IntelStub.Cost(s, "ci", "USA")
	check("USA CI cost uses the largest city", cost == math.floor(200000 * 0.6 * maxSize("USA") + 0.5), cost)
	C.SpyRing(s, "USA", clock)
	local cl = s.court.claims[1]
	check("USA spy ring claim = 1.2 x the op cost", cl and cl.amt == math.floor(cost * 1.2 + 0.5), cl and cl.amt)
	-- best case for the player: the op always succeeds, a spy ring half the time (Intel), full evidence, the best lawyer
	local best = -math.huge
	for tier = 1, 3 do
		local fee = C.CrtFee(cl.amt, "int")
		local spent = fee + C.LwCost(cl.amt, tier)
		local p = C.Odds({ who = "gov", ev = 1, lw = tier, def = false })
		best = math.max(best, p * cl.amt - (1 - p) * (spent + math.max(300, fee * C.CRT.lose.cost)))
	end
	local ev = 0.5 * math.max(0, best) - cost
	check("a USA-Leader CI run is not net profitable", ev < 0, ev)
	check("even winning every claim doesn't pay", 0.5 * cl.amt < cost)
	-- the web's sum-of-sizes price would have been (the reviewer's ~+$1.2M a run)
	local old = math.floor(math.floor(200000 * 0.6 * scale("USA") + 0.5) * 1.2 + 0.5)
	check("old price was profitable (test sanity)", 0.5 * old * 0.9 - cost > 0)
	-- an exposed operation is priced the same way
	local c = C.Expose(s, "China", "humint", clock + 1)
	check("expose priced on the op cost", c and c.amt == math.floor(IntelStub.Cost(s, "humint", "China") * 1.5 + 0.5), c and c.amt)
end

-- ---------- stale fallout writes never undo a newer entry ----------
do
	local now = clock
	local T1 = now - 200 -- strike
	local strike = { k = "unh", ci = CI, u = T1 + C.UNH_DAYS * DAY, at = T1 }
	local clear = { u = 0, by = 77, at = now - 5 } -- a government paid to rebuild after the strike
	check("stale strike refused over a newer paid clear", C.ShWrite(strike, clear, 11, "Ann", now) == false)
	local w = C.ShWrite(strike, nil, 11, "Ann", now)
	check("strike carries its own time", w and w.at == T1 and w.u == strike.u)
	check("op without at: strike time from u", (C.ShWrite({ k = "unh", ci = CI, u = strike.u }, nil, 11, "Ann", now) or {}).at == T1)
	check("op without at refused over a newer clear too", C.ShWrite({ k = "unh", ci = CI, u = strike.u }, clear, 11, "Ann", now) == false)
	local w2 = C.ShWrite({ k = "unh", ci = CI, u = 0, at = now - 5 }, { u = strike.u, by = 11, at = T1 }, 77, "Gov", now)
	check("clear overwrites the older strike", w2 and w2.u == 0 and w2.at == now - 5)
	local T3 = now - 1
	check("a newer strike overwrites the clear", (C.ShWrite({ k = "unh", ci = CI, u = T3 + C.UNH_DAYS * DAY, at = T3 }, clear, 11, "Ann", now) or {}).at == T3)
	check("op time can't be in the future", C.ShWrite({ k = "unh", ci = CI, u = 0, at = now + 1e5 }, nil, 11, "Ann", now) == false)
	-- a strike queued at T1 still written at T1 + 30 s
	check("late but valid strike still written", C.ShWrite(strike, nil, 11, "Ann", now + 30) ~= false)

	-- the government's own save: a stale strike still in the map doesn't undo its paid clear
	local g = newS(1e15)
	g.unh = { [tostring(CI)] = T1 + C.UNH_DAYS * DAY }
	g.dmg = { [tostring(CI)] = { l0 = 1, t = T1, k = "icbm" } }
	local ok = C.Act(g, { now = now - 5 }, "unhbuy", CI)
	check("government pays to rebuild", ok and not C.Unh(g, CI, now))
	check("paid clear queued with its time", g.civo[#g.civo].u == 0 and g.civo[#g.civo].at == now - 5)
	local unhStale = { [CI] = { u = T1 + C.UNH_DAYS * DAY, by = 11, at = T1 } }
	check("merge ignores a strike from before the clear", C.ShMerge(g, unhStale, 77, now) == false and not C.Unh(g, CI, now + 1))
	check("merge applies a strike after the clear", C.ShMerge(g, { [CI] = { u = now + C.UNH_DAYS * DAY, by = 11, at = now } }, 77, now + 1) == true)
	-- another player who got the clear through the map also refuses the stale strike afterwards
	local o = newS(1e12)
	o.unh = { [tostring(CI)] = T1 + C.UNH_DAYS * DAY }
	C.ShMerge(o, { [CI] = { u = 0, by = 77, at = now - 5 } }, 12, now)
	check("clear from the map applied", not C.Unh(o, CI, now + 1))
	check("then the stale strike is ignored", C.ShMerge(o, unhStale, 12, now + 2) == false and not C.Unh(o, CI, now + 3))
	-- strikes queue their time
	local s = newS()
	s.pol.mil = { strikes = { { city = CI, k = "icbm", t = now, from = PC } } }
	C.Tick(s, {}, { now = now })
	check("strike op carries at", s.civo[1].at == now)
end

-- ---------- rebuild jobs: atomic owner checks ----------
do
	local now = clock
	local live = { by = 12, name = "Bo", till = now + DAY, at = now - 10 }
	check("rbj refused over another player's live job", C.ShWrite({ k = "rbj", ci = CI, till = now + DAY }, live, 11, "Ann", now) == false)
	check("rbj over own job ok", C.ShWrite({ k = "rbj", ci = CI, till = now + DAY }, { by = 11, name = "Ann", till = now + 5, at = now }, 11, "Ann", now) ~= false)
	check("rbj over an ended job ok", C.ShWrite({ k = "rbj", ci = CI, till = now + DAY }, { by = 12, name = "Bo", till = now - 1, at = now - 99 }, 11, "Ann", now) ~= false)
	local x = C.ShWrite({ k = "rbjx", ci = CI }, { by = 11, name = "Ann", till = now + DAY, at = now }, 11, "Ann", now)
	check("a new job may follow an ended marker", C.ShWrite({ k = "rbj", ci = CI, till = now + DAY }, x, 12, "Bo", now) ~= false)
	check("rbjx twice: second is a no-op", C.ShWrite({ k = "rbjx", ci = CI }, x, 11, "Ann", now) == false)
	local _, rbj = C.ShRead({ ["r" .. CI] = x }, now)
	check("ended marker reads as no job", rbj[CI] == nil)
	check("ttl: ended marker kept briefly", C.ShTtl(x, now) == 60)
	check("ttl: job until it ends", C.ShTtl({ by = 1, till = now + 500, at = now }, now) == 560)
	check("ttl: strike until the fallout ends", C.ShTtl({ u = now + 1000, by = 1, at = now }, now) == 1060)
	check("ttl: refused write", C.ShTtl(false, now) == 60)
end

-- ---------- wiring checks (optional source arguments, see header) ----------
if type(serverSrc) == "string" and #serverSrc > 1000 then
	local b = serverSrc:match("function handlers%.build%(.-\nend\n")
	check("handlers.build refuses blocked cities", b ~= nil and b:find('WaitForChild%("Civil"%)%)%.Block%(s, cityIndex%)') ~= nil)
	local leave = serverSrc:match("Players%.PlayerRemoving:Connect%(function%(player%)\n\tlocal s0 = states%[player%].-save%(player%)")
	check("leaving drains queued shared ops before the save", leave ~= nil and leave:find("civLeave") ~= nil)
	check("leave drain is set", serverSrc:find("civLeave = function%(player, s%)") ~= nil)
	check("drain uses UpdateAsync only", serverSrc:find("map:UpdateAsync%(key") ~= nil and serverSrc:find("[^%.]map:SetAsync%(key") == nil and serverSrc:find("[^%.]map:RemoveAsync") == nil)
else
	print("civil: server wiring checks skipped (pass Main.server.lua as the 2nd argument)")
end
if type(brandsSrc) == "string" and type(retailSrc) == "string" then
	check("franchise offer pool skips Civil.Block", brandsSrc:find("Retail%.Block%(b, c, ci, { shops = {}, nociv = true }%)") ~= nil)
	check("signing refuses a blocked city", brandsSrc:find('a == "sign".-Civil"%)%)%.Block%(s, o%.c, now%)') ~= nil)
	check("Retail.Block honours nociv", retailSrc:find("%(s and not s%.nociv%) and require") ~= nil)
else
	print("civil: brand pool checks skipped (pass Brands.lua and Retail.lua as the 3rd and 4th arguments)")
end

-- ---------- weather storms in the population tick (web popTick: stormSick .6, stormAcc 2) ----------
do
	local n = "China"
	local function run(on)
		STORM.on = on and { [n] = true } or nil
		local s = { cash = 0 }
		C.PopOf(s, n, clock)
		s.popT = clock - 24 * DAY
		C.Tick(s, {}, { now = clock })
		STORM.on = nil
		return s.popn[n].c
	end
	local calm, wet = run(false), run(true)
	local function near(a, b)
		return math.abs(a - b) <= math.max(2, b * 1e-6)
	end
	check("storm: natural deaths unchanged", calm[1] == wet[1], ("%d vs %d"):format(calm[1], wet[1]))
	check("storm: sickness deaths x1.6", calm[2] > 0 and near(wet[2], calm[2] * 1.6), ("%d vs %d"):format(wet[2], calm[2]))
	check("storm: accident deaths x3", calm[3] > 0 and near(wet[3], calm[3] * 3), ("%d vs %d"):format(wet[3], calm[3]))
	local other = { cash = 0 }
	STORM.on = { [n] = true }
	C.PopOf(other, "Japan", clock)
	other.popT = clock - 24 * DAY
	C.Tick(other, {}, { now = clock })
	STORM.on = nil
	local base = { cash = 0 }
	C.PopOf(base, "Japan", clock)
	base.popT = clock - 24 * DAY
	C.Tick(base, {}, { now = clock })
	check("storm: other countries unaffected", other.popn.Japan.c[3] == base.popn.Japan.c[3])
end

-- web dmgMult (11452) and popDem (2027), used by rent (Props.Income, RealEstate.Rent)
do
	local s = { dmg = { ["5"] = { l0 = 0.5, t = clock + 100 } } }
	check("DmgMult no damage", C.DmgMult(s, 6) == 1)
	check("DmgMult 1 - 0.9 x l", math.abs(C.DmgMult(s, 5) - (1 - 0.9 * 0.5)) < 1e-9, C.DmgMult(s, 5))
	s.dmg["5"].own = true
	check("DmgMult own strike x0.5", math.abs(C.DmgMult(s, 5) - (1 - 0.9 * 0.5 * 0.5)) < 1e-9)
	s.dmg["5"].own, s.ofh = nil, { sec = 2 }
	check("DmgMult Security head level 2", math.abs(C.DmgMult(s, 5) - (1 - 0.9 * 0.5 * 0.4)) < 1e-9, C.DmgMult(s, 5))
	s.dmg["5"].l0, s.ofh = 1, nil
	check("DmgMult floor 0.05", math.abs(C.DmgMult(s, 5) - 0.1) < 1e-9 and C.DmgMult({ dmg = { ["5"] = { l0 = 2, t = clock + 9 } }, ofh = nil }, 5) >= 0.05)
	check("PopDem clamps", C.PopDem({ popn = { X = { p = 50, p0 = 100 } } }, "X") == 0.8 and C.PopDem({ popn = { X = { p = 102, p0 = 100 } } }, "X") == 1.04 and C.PopDem({}, "X") == 1)
end

print(("civil: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

-- Stub tests for Shared/Deep.lua Command Station extras (plan task 27): alien techs (web ALTK, ALTKX, alTech, alSpd, alFu, alShd,
-- alTechGive on victory and alliance), known routes (web RTS, rtKey, rtN, rtMul, rtAdd, rtLbl) and repeat trade runs (web shpRepT, shpRep).
-- Deep.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument and
-- loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time and math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_deep.luau -a "$(cat roblox/src/shared/Deep.lua)" "$(cat roblox/src/shared/Death.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Deep.lua source as an argument (see header)")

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

local clock = 1.8e9
local R = { q = {} }
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #R.q > 0 and table.remove(R.q, 1) or 0.999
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
local Stubs = { GameData = Data, WorldExtras = {} }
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
local f, err = loadstring(src, "=Deep")
assert(f, err)
setfenv(f, env)
local D = f()
Stubs.Deep = D
do -- Death.lua (web bunkPlayer) is what Deep.Tick calls for a strike on your city
	local deathSrc = select(2, ...)
	assert(type(deathSrc) == "string" and #deathSrc > 1000, "pass Death.lua as the 2nd argument (see header)")
	local g, e2 = loadstring(deathSrc, "=Death")
	assert(g, e2)
	setfenv(g, env)
	Stubs.Death = g()
end
local DAY = 3600

check("tech API exists", type(D.TechGive) == "function" and type(D.RtMul) == "function" and type(D.Spd) == "function")
if type(D.TechGive) ~= "function" or type(D.RtMul) ~= "function" or type(D.Spd) ~= "function" then
	-- wave 12: alien fuel market (web alFuelPx / shpFuelBuy) and exotic matter burnt before cash
do
	local s = save(1e14)
	local g = D.S(s)
	check("not met: no fuel price", D.FuelPx(s, 1, clock) == 0)
	g.sp["1"] = { c = true, st = 0 }
	local sp = D.SP[1]
	local exp = math.floor(1e10 * 1.4 * (sp.t == "Traders" and 0.8 or 1) + 0.5)
	check("Neutral price 1.4x (Traders -20%)", D.FuelPx(s, 1, clock) == exp, D.FuelPx(s, 1, clock))
	g.sp["1"].st = 100
	check("Allied price 0.8x", D.FuelPx(s, 1, clock) == math.floor(1e10 * 0.8 * (sp.t == "Traders" and 0.8 or 1) + 0.5))
	g.tech = { fu = 1 }
	check("fuel synthesis -20%", D.FuelPx(s, 1, clock) == math.floor(1e10 * 0.8 * 0.8 * (sp.t == "Traders" and 0.8 or 1) + 0.5))
	g.tech = {}
	g.sp["1"].st = -30
	check("below Neutral: no sale", D.FuelPx(s, 1, clock) == 0 and D.Act(s, ctx(), "fbuy", 1, 10) == false)
	g.sp["1"].st = 0
	check("odd pack refused", D.Act(s, ctx(), "fbuy", 1, 7) == false and (g.fuel or 0) == 0)
	local c0 = s.cash
	local ok = D.Act(s, ctx(), "fbuy", 1, 10)
	check("pack of 10 bought once", ok and g.fuel == 10 and c0 - s.cash == 10 * D.FuelPx(s, 1, clock), c0 - s.cash)
	s.cash = 5
	check("no cash: refused", D.Act(s, ctx(), "fbuy", 1, 50) == false and g.fuel == 10 and s.cash == 5)
	s.cash = 1e14
	table.insert(g.ships, { id = 9, k = "s", n = "S9", loc = 0 })
	local to = sysOf(1)
	local c, _, u = D.Trip("s", 0, to, s)
	c0 = s.cash
	D.Act(s, ctx(), "send", 9, to)
	check("send burns exotic matter, no cash", g.fuel == 10 - u and s.cash == c0, g.fuel)
	g.fuel = 0
	g.ships[#g.ships].to, g.ships[#g.ships].loc = nil, 0
	c0 = s.cash
	D.Act(s, ctx(), "send", 9, to)
	check("no matter: cash fallback", c0 - s.cash == c)
	-- raid strips loaded cargo
	local sh = { id = 10, k = "f", n = "F10", loc = to, cg = { g = "Iron", q = 5, c = 1, v = 2 } }
	sh.cg = nil
	check("old ship without cg loads", D.Buy(s, sh) == true and sh.cg ~= nil)
end
-- wave 12: Scythe dev controls (web scyQAdd / scyQTick / scyRefill)
do
	local s = save(1e14)
	local dctx = { now = clock, dev = true }
	check("non-dev can't queue", D.Act(s, { now = clock }, "sq", { a = "calm", x = "all" }, 0) == false)
	D.Act(s, dctx, "sbuild")
	check("scythe up", D.ScyOn(s, clock))
	check("bad wait refused", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 5) == false)
	check("bad power refused", D.Act(s, dctx, "sq", { a = "boom", x = "all" }, 0) == false)
	check("queue calm in 1h", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 3600) == true and #s.scy.q == 1)
	for _ = 1, 9 do
		D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 86400)
	end
	check("queue caps at 10", D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 0) == false and #s.scy.q == 10)
	check("remove a job", D.Act(s, dctx, "sqx", 10) == true and #s.scy.q == 9)
	local log = {}
	D.ScyQTick(s, { now = clock + 10, dev = true }, log)
	check("not due: nothing fires", #s.scy.q == 9 and #log == 0)
	D.ScyQTick(s, { now = clock + 3601 }, log)
	check("non-dev tick does nothing", #s.scy.q == 9)
	D.ScyQTick(s, { now = clock + 3601, dev = true }, log)
	check("due job fires once", #s.scy.q == 8 and (s.scy.calm or 0) > clock and log[1]:find("Scheduled", 1, true) ~= nil, log[1])
	s.scy.till = clock + 86400 * 10
	D.ScyQTick(s, { now = clock + 86400 * 4, dev = true }, log)
	check("jobs 2 days late are dropped", #s.scy.q == 0, #s.scy.q .. " " .. tostring(s.scy.till - clock))
	-- dev refill: no mirror cooldown
	check("bless", D.Act(s, dctx, "bless", 1) == true)
	check("dev: no cooldown", D.Act(s, dctx, "scorch", 2) == true)
end
-- wave 12: Command Station as a Mars building (web icsReady, icsPlace, icsOre/icsTake with depot ores)
do
	local s = save(1e15)
	s.pol = { r = 1, c = "Chad" }
	s.deep = nil
	s.mb = { crew = true, b = {} }
	for _ = 1, 10 do
		table.insert(s.mb.b, { k = "solar", lv = 1 })
	end
	s.col = { list = { { ore = 10000 } } }
	s.inv = { ["3"] = { he3 = 15000, wood = 99 }, ["4"] = { hem = 10000 } }
	local ok, m = D.Act(s, ctx(), "build")
	check("no habitat: refused (web icsReady)", ok == false and tostring(m):find("habitat", 1, true) ~= nil, m)
	s.mb.b[1].k = "hab"
	check("depot ores count", D.Ore(s) == 35000, D.Ore(s))
	local okb = D.Act(s, ctx(), "build")
	check("build places the station in the Mars base", okb and D.Placed(s) ~= nil and D.Placed(s).lv == 1 and #s.mb.b == 11)
	check("ore taken from depots first", s.inv["3"].he3 == 0 and s.inv["4"].hem == 0 and s.col.list[1].ore == 5000 and s.inv["3"].wood == 99, s.col.list[1].ore)
	s.col.list[1].ore = 20000
	local oku = D.Act(s, ctx(), "up")
	check("upgrade syncs the building level", oku and D.Placed(s).lv == 2, D.Placed(s).lv)
	check("place twice refused", D.Act(s, ctx(), "place") == false)
	table.remove(s.mb.b, 11)
	check("old station off the map: place free", D.Act(s, ctx(), "place") == true and D.Placed(s).lv == 2)
end
print(("deep: %d passed, %d failed"):format(pass, fail))
	error("tests failed")
end

local function save(cash)
	local s = { cash = cash or 1e15, tech = { deepspace = true, spacewar = true }, deep = { lv = 5, gx = 4, ut = clock, dt = clock, sys = {}, sp = {}, ships = {}, op = {}, pr = {}, pc = {}, sid = 0 } }
	for id in pairs(D.BY) do
		s.deep.sys[tostring(id)] = 1
	end
	return s
end
local function sysOf(i)
	return D.SP[i].sys[1]
end
local function ctx()
	return { now = clock }
end

-- which tech each species gives (web: ALTK[x % 3] in the Milky Way by its place there, ALTKX[gi - 1] outside)
do
	local mw = {}
	for i, sp in ipairs(D.SP) do
		if sp.gi == 1 then
			table.insert(mw, D.TechOf(i)[1])
		end
	end
	check("Milky Way species give ALTK in order", mw[1] == "spd" and mw[2] == "sh" and mw[3] == "fu", table.concat(mw, ","))
	for i, sp in ipairs(D.SP) do
		if sp.gi > 1 then
			check("outer galaxy " .. sp.gi .. " tech", D.TechOf(i)[1] == ({ "mf", "wd", "ds" })[sp.gi - 1])
		end
	end
end

-- tech effects (web alSpd, alFu, alShd)
do
	local s = save()
	D.S(s)
	check("no tech: x1", D.Spd(s) == 1 and D.Fu(s) == 1 and D.Shd(s) == 1)
	local a = sysOf(1)
	local c0, t0 = D.Trip("f", 0, a)
	local c1, t1 = D.Trip("f", 0, a, s)
	check("Trip without tech unchanged", c0 == c1 and t0 == t1)
	s.deep.tech = { spd = 1, fu = 1, sh = 5 }
	check("jump drives x1.25 speed", D.Spd(s) == 1.25)
	check("fuel synthesis x0.75", D.Fu(s) == 0.75)
	check("shields x0.5", D.Shd(s) == 0.5)
	local c2, t2 = D.Trip("f", 0, a, s)
	check("jump drives cut trip time", math.abs(t2 - t0 / 1.25) < 1e-6, t2)
	check("fuel synthesis cuts fuel", c2 < c0 and c2 >= c0 * 0.75 - D.FUEL, c2)
	s.deep.tech = { spd = 1, fu = 1, sh = 5, wd = 2, mf = 3, ds = 4 }
	check("rare techs win", D.Spd(s) == 1.5 and D.Fu(s) == 0.5 and D.Shd(s) == 0.25)
end

-- victory takes the tech instead of salvage, once
do
	local s = save()
	local g = D.S(s)
	local i = 1
	g.sp[tostring(i)] = { c = true, st = 0 }
	g.sid = 1
	table.insert(g.ships, { id = 1, k = "w", n = "War 1", loc = sysOf(i) })
	local cash0 = s.cash
	R.q = { 0.1 } -- win
	local ok, msg = D.Act(s, ctx(), "attack", 1)
	check("victory gives tech", ok and g.tech[D.TechOf(i)[1]] == i, msg)
	check("victory with tech: no salvage", s.cash == cash0, s.cash - cash0)
	check("victory message names the tech", msg and msg:find(D.TechOf(i)[2], 1, true) ~= nil, msg)
	R.q = { 0.1 }
	D.Act(s, ctx(), "attack", 1)
	check("second victory: salvage", s.cash == cash0 + D.ALW.salv)
end

-- alliance gives the tech in the tick, once; a lower standing does not
do
	local s = save()
	local g = D.S(s)
	g.sp["2"] = { c = true, st = D.ALW.ally }
	g.sp["3"] = { c = true, st = D.ALW.ally - 1 }
	g.sp["4"] = { st = 90 } -- not contacted
	local log = {}
	D.Tick(s, log, ctx())
	check("allied species gives its tech", g.tech[D.TechOf(2)[1]] == 2)
	check("friendly species keeps it", g.tech[D.TechOf(3)[1]] == nil)
	check("uncontacted species keeps it", g.tech[D.TechOf(4)[1]] == nil)
	local n = 0
	for _, l in ipairs(log) do
		n += l:find("Alliance", 1, true) and 1 or 0
	end
	check("one alliance log line", n == 1, n)
	local log2 = {}
	D.Tick(s, log2, ctx())
	check("no second gift", #log2 == 0 or not log2[1]:find("Alliance", 1, true))
end

-- known routes: arrival counts the route, risk falls 10% a run to 40%, capped at 99 runs
do
	local s = save()
	local g = D.S(s)
	local a = sysOf(1)
	check("unknown route x1", D.RtMul(s, 0, a) == 1 and D.RtLbl(s, 0, a) == "")
	g.sid = 1
	table.insert(g.ships, { id = 1, k = "s", n = "Scout 1", loc = 0 })
	for run = 1, 3 do
		local sh = g.ships[1]
		local ok = D.Act(s, ctx(), "send", 1, sh.loc == 0 and a or 0)
		check("send run " .. run, ok)
		clock = sh.eta + 1
		D.Tick(s, {}, ctx())
	end
	check("3 runs counted both ways", D.RtN(s, 0, a) == 3 and D.RtN(s, a, 0) == 3, D.RtN(s, 0, a))
	check("risk x0.7 after 3 runs", math.abs(D.RtMul(s, a, 0) - 0.7) < 1e-9)
	check("route label", D.RtLbl(s, 0, a) == " · known route ×3 (risk −30%)", D.RtLbl(s, 0, a))
	g.rt[(0 < a) and ("0|" .. a) or (a .. "|0")] = 98
	D.RtAdd(s, 0, a)
	D.RtAdd(s, 0, a)
	check("capped at 99 runs", D.RtN(s, 0, a) == 99)
	check("risk floor 40%", D.RtMul(s, 0, a) == 0.4)
	D.RtAdd(s, a, a)
	D.RtAdd(s, nil, a)
	check("no route to itself or from nowhere", D.RtN(s, a, a) == 0 and D.RtN(s, nil, a) == 0)
end

-- raids: shields and known routes cut the chance (roll 0.2 raids at 25%, not at 12.5% or 25% x 0.7)
do
	local function raided(tech, runs)
		local s = save()
		local g = D.S(s)
		local foe = 1
		g.sp[tostring(foe)] = { c = true, st = -80 }
		g.tech = tech or {}
		local a = sysOf(foe)
		if runs then
			g.rt[(0 < a) and ("0|" .. a) or (a .. "|0")] = runs
		end
		g.sid = 1
		table.insert(g.ships, { id = 1, k = "f", n = "Freighter 1", loc = 0 })
		D.Act(s, ctx(), "send", 1, a)
		clock = g.ships[1].eta + 1
		R.q = { 0.999, 0.2, 0.5 } -- jump roll (no event), raid roll, loss roll
		local log = {}
		D.Tick(s, log, ctx())
		R.q = {}
		return g.ships[1] and g.ships[1].tr == true
	end
	check("raid without shields", raided(nil) == true)
	check("shields halve the raid chance", raided({ sh = 3 }) == false)
	check("known route no longer cuts the raid chance (web shpRaid has no rtMul)", raided(nil, 3) == true)
end

-- wave 5: jump fail/drift/loss rolls (web SHPCFG, shpRisk, shpTick)
do
	local function trip(u, dev, extra)
		local s = save()
		s.cash = 1e15
		local g = D.S(s)
		local a = sysOf(2)
		g.sid = 1
		table.insert(g.ships, { id = 1, k = "f", n = "Freighter 1", loc = 0 })
		D.Act(s, ctx(), "send", 1, a)
		local eta = g.ships[1].eta
		clock = eta + 1
		R.q = { u, 0.5 }
		local log = {}
		local c = ctx()
		c.dev = dev
		local cash0 = s.cash
		D.Tick(s, log, c)
		R.q = {}
		return s, g, log, eta, cash0
	end
	local a2 = sysOf(2)
	local s0 = save()
	local R0 = D.Risk(s0, a2, 0)
	local rk = D.GXT[D.BY[a2].gi].rk
	check("risk unsurveyed = base × galaxy rk", math.abs(R0.fail - 0.06 * rk) < 1e-9 and math.abs(R0.drift - 0.08 * rk) < 1e-9 and math.abs(R0.loss - 0.01 * rk) < 1e-9, R0.fail)
	D.S(s0).sys[tostring(a2)] = 2
	check("surveyed halves the risk", math.abs(D.Risk(s0, a2, 0).fail - 0.03 * rk) < 1e-9)
	D.S(s0).rt[(0 < a2) and ("0|" .. a2) or (a2 .. "|0")] = 3
	check("known route ×3 cuts it 30%", math.abs(D.Risk(s0, a2, 0).fail - 0.03 * rk * 0.7) < 1e-9)
	local s, g, log = trip(0.005)
	check("u < loss: ship lost", #g.ships == 0 and log[1]:find("lost on the jump", 1, true) ~= nil, log[1])
	s, g, log = trip(0.005, true)
	check("dev never loses a ship", #g.ships == 1)
	local eta, c0
	s, g, log, eta, c0 = trip(0.03)
	check("drive failure: late, repairs 2%", g.ships[1].to ~= nil and g.ships[1].eta > eta + 3600 and c0 - s.cash >= math.floor(1e13 * 0.02 + 0.5) and log[1]:find("drive failure", 1, true) ~= nil, log[1])
	s, g, log, eta, c0 = trip(0.1)
	check("drift: late, no repair bill", g.ships[1].to ~= nil and g.ships[1].eta >= eta + 1800 and c0 - s.cash < 1e11 and log[1]:find("drifted", 1, true) ~= nil, log[1])
	clock = g.ships[1].eta + 1
	R.q = { 0.5 }
	D.Tick(s, {}, ctx())
	R.q = {}
	check("arrives after the delay, no second roll", g.ships[1].to == nil and g.ships[1].r == nil)
end

-- repeat trade runs
do
	local s = save()
	local g = D.S(s)
	local i = 1
	local a = sysOf(i)
	g.sp[tostring(i)] = { c = true, st = 30 }
	g.sid = 2
	table.insert(g.ships, { id = 1, k = "f", n = "Freighter 1", loc = a })
	table.insert(g.ships, { id = 2, k = "w", n = "War 2", loc = 0 })
	local ok = D.Act(s, ctx(), "rep", 2)
	check("warships don't repeat", ok == false and not g.ships[2].rp)
	local ok1, m1 = D.Act(s, ctx(), "rep", 1)
	check("repeat on before a trade", ok1 and g.ships[1].rp == true and m1:find("start a trade run first", 1, true) ~= nil, m1)
	local cashB = s.cash
	local okT = D.Act(s, ctx(), "trade", 1)
	local cg = g.ships[1].cg
	check("trade buys cargo and sets the target", okT and g.ships[1].rt == a and type(cg) == "table" and cg.q == 20000 and cashB - s.cash == cg.c, cashB - s.cash)
	check("cargo price = px x price level", cg.c == math.floor(20000 * 2e8 * D.PRM[D.Pr(a)] + 0.5), cg.c)
	check("buying cargo +2 standing", g.sp[tostring(i)].st == 32, g.sp[tostring(i)].st)
	local okT2 = D.Act(s, ctx(), "trade", 1)
	check("can't load twice", okT2 == false)
	-- fly home by hand; on arrival at Sol it sells, then heads back out by itself
	D.Act(s, ctx(), "send", 1, 0)
	local sh = g.ships[1]
	local arr = sh.eta
	clock = arr + 5
	g.ut = clock -- no station upkeep in this tick
	local cash0 = s.cash
	local log = {}
	D.Tick(s, log, ctx())
	local c1, sec1 = D.Trip("f", 0, a, s)
	check("at Sol it heads back out", sh.to == a and sh.from == 0, sh.to)
	check("outbound leg leaves at the arrival time", sh.eta == arr + math.floor(sec1), sh.eta)
	check("sold at Sol once, outbound fuel paid", s.cash - cash0 == cg.v - c1 and sh.cg == nil, s.cash - cash0)
	check("sale value > cost (sm 1.3+)", cg.v > cg.c)
	-- at the target it buys again and flies home
	clock = sh.eta + 1
	cash0 = s.cash
	local c2 = D.Trip("f", a, 0, s)
	g.ut = clock
	D.Tick(s, {}, ctx())
	check("at the target it buys and heads home", sh.to == 0 and type(sh.cg) == "table", sh.to)
	check("cargo cost plus fuel home", cash0 - s.cash == sh.cg.c + c2, cash0 - s.cash)
	-- a standing that drops below Neutral stops the run at Sol
	clock = sh.eta + 1
	g.sp[tostring(i)].st = -30
	local log2 = {}
	D.Tick(s, log2, ctx())
	check("standing too low stops repeating", not sh.rp and sh.to == nil)
	local found = false
	for _, l in ipairs(log2) do
		found = found or l:find("stopped repeating", 1, true) ~= nil
	end
	check("stop is logged", found)
	-- not enough cash for the round trip stops it, nothing charged
	g.sp[tostring(i)].st = 30
	sh.rp = true
	s.cash = 1
	D.Act(s, ctx(), "send", 1, a) -- refused, no fuel
	sh.to, sh.eta = 0, clock - 1
	sh.loc = a
	local before = s.cash
	D.Tick(s, {}, ctx())
	check("no fuel: run stops, nothing charged at Sol", not sh.rp and sh.to == nil and s.cash <= before)
	-- toggle off
	sh.rp = true
	local okOff, mOff = D.Act(s, ctx(), "rep", 1)
	check("repeat off", okOff and not sh.rp and mOff:find("stops repeating", 1, true) ~= nil)
end

-- old saves (no tech / rt / from) keep working
do
	local s = { cash = 1e15, deep = { lv = 2, gx = 1, ut = clock, dt = clock, sys = {}, sp = {}, ships = { { id = 1, k = "s", n = "Old", loc = 0, to = sysOf(1), eta = clock - 1 } }, op = {}, pr = {}, pc = {}, sid = 1 } }
	local ok = pcall(D.Tick, s, {}, ctx())
	check("old save ticks", ok and s.deep.ships[1].loc == sysOf(1) and type(s.deep.tech) == "table" and type(s.deep.rt) == "table")
	check("old in-flight ship without from adds no route", next(s.deep.rt) == nil)
end

-- strike on the city you're in: Air One Evacuation is asked first (web bunkPlayer -> evLand)
do
	local asked = {}
	local evOk = true
	Stubs.Travel = {
		Evac = function(_, k, ci)
			table.insert(asked, { k, ci })
			return evOk
		end,
	}
	local function hit(s, k)
		s.loc = { city = 5 }
		s.pol = { mil = { strikes = { { city = 5, k = k, t = clock, foe = true } } } }
		local log = {}
		D.Tick(s, log, ctx())
		return log
	end
	local s = save(1e9)
	hit(s, "icbm")
	check("evacuated: the strike costs nothing", s.cash >= 1e9 - 1 and #asked == 1 and asked[1][1] == "icbm" and asked[1][2] == 5, s.cash)
	evOk = false
	s = save(1e9)
	hit(s, "icbm")
	check("not evacuated: cash lost as before", s.cash < 1e9 and #asked == 2)
	s = save(1e9)
	s.trip = { ev = true, to = 6 }
	hit(s, "icbm")
	check("already flying out: strike skipped", s.cash >= 1e9 - 1 and #asked == 2)
	s = save(1e9)
	s.bunk = { lv = 4, city = 5, inb = true }
	hit(s, "icbm")
	check("inside a bunker that surely holds: Air One not scrambled", #asked == 2)
	-- enemy nukes (Army retal) ask Air One too; Travel.Evac decides which kinds it evacuates from (T.EV.k)
	evOk = true
	s = save(1e9)
	hit(s, "nuke")
	check("a nuke on your city asks Air One", #asked == 3 and asked[3][1] == "nuke" and s.cash >= 1e9 - 1)
	s = save(1e9)
	s.bunk = { lv = 4, city = 5, inb = true }
	hit(s, "gas")
	check("gas: a doomsday vault holds (as a nuke), Air One not scrambled", #asked == 3)
	Stubs.Travel = nil
end

-- wave 3: ship rules (web shpWhy 16429, alAtk 16710): Deep Space research, Space Warfare for warships and attacks, berths = station level
do
	local s = save()
	s.tech = {}
	local ok, msg = D.Act(s, ctx(), "ship", "s")
	check("ship needs deepspace", not ok and msg == "Needs the Deep Space research", msg)
	s.tech.deepspace = true
	ok, msg = D.Act(s, ctx(), "ship", "w")
	check("warship needs spacewar", not ok and msg == "Needs the Space Warfare research", msg)
	ok = D.Act(s, ctx(), "ship", "s")
	check("scout with deepspace", ok)
	local g = D.S(s)
	for i = #g.ships + 1, g.lv do
		D.Act(s, ctx(), "ship", "f")
	end
	check("berths = station level", #g.ships == g.lv, #g.ships)
	ok, msg = D.Act(s, ctx(), "ship", "s")
	check("berths full", not ok and msg:find("berths full", 1, true) ~= nil, msg)
	g.sp["1"] = { c = true, st = 0 }
	table.insert(g.ships, { id = 99, k = "w", n = "War 99", loc = sysOf(1) })
	ok, msg = D.Act(s, ctx(), "attack", 99)
	check("attack needs spacewar", not ok and msg == "Needs the Space Warfare research", msg)
end
-- gate message shows the real days with the drive tech (TODO.md:144)
do
	local s = save()
	D.S(s).tech = { wd = 2 }
	check("gate days use D.Spd", D.Spd(s) == 1.5)
end

-- wave 12: alien fuel market (web alFuelPx / shpFuelBuy) and exotic matter burnt before cash
do
	local s = save(1e14)
	local g = D.S(s)
	check("not met: no fuel price", D.FuelPx(s, 1, clock) == 0)
	g.sp["1"] = { c = true, st = 0 }
	local sp = D.SP[1]
	local exp = math.floor(1e10 * 1.4 * (sp.t == "Traders" and 0.8 or 1) + 0.5)
	check("Neutral price 1.4x (Traders -20%)", D.FuelPx(s, 1, clock) == exp, D.FuelPx(s, 1, clock))
	g.sp["1"].st = 100
	check("Allied price 0.8x", D.FuelPx(s, 1, clock) == math.floor(1e10 * 0.8 * (sp.t == "Traders" and 0.8 or 1) + 0.5))
	g.tech = { fu = 1 }
	check("fuel synthesis -20%", D.FuelPx(s, 1, clock) == math.floor(1e10 * 0.8 * 0.8 * (sp.t == "Traders" and 0.8 or 1) + 0.5))
	g.tech = {}
	g.sp["1"].st = -30
	check("below Neutral: no sale", D.FuelPx(s, 1, clock) == 0 and D.Act(s, ctx(), "fbuy", 1, 10) == false)
	g.sp["1"].st = 0
	check("odd pack refused", D.Act(s, ctx(), "fbuy", 1, 7) == false and (g.fuel or 0) == 0)
	local c0 = s.cash
	local ok = D.Act(s, ctx(), "fbuy", 1, 10)
	check("pack of 10 bought once", ok and g.fuel == 10 and c0 - s.cash == 10 * D.FuelPx(s, 1, clock), c0 - s.cash)
	s.cash = 5
	check("no cash: refused", D.Act(s, ctx(), "fbuy", 1, 50) == false and g.fuel == 10 and s.cash == 5)
	s.cash = 1e14
	table.insert(g.ships, { id = 9, k = "s", n = "S9", loc = 0 })
	local to = sysOf(1)
	local c, _, u = D.Trip("s", 0, to, s)
	c0 = s.cash
	D.Act(s, ctx(), "send", 9, to)
	check("send burns exotic matter, no cash", g.fuel == 10 - u and s.cash == c0, g.fuel)
	g.fuel = 0
	g.ships[#g.ships].to, g.ships[#g.ships].loc = nil, 0
	c0 = s.cash
	D.Act(s, ctx(), "send", 9, to)
	check("no matter: cash fallback", c0 - s.cash == c)
	-- raid strips loaded cargo
	local sh = { id = 10, k = "f", n = "F10", loc = to, cg = { g = "Iron", q = 5, c = 1, v = 2 } }
	sh.cg = nil
	check("old ship without cg loads", D.Buy(s, sh) == true and sh.cg ~= nil)
end
-- wave 12: Scythe dev controls (web scyQAdd / scyQTick / scyRefill)
do
	local s = save(1e14)
	local dctx = { now = clock, dev = true }
	check("non-dev can't queue", D.Act(s, { now = clock }, "sq", { a = "calm", x = "all" }, 0) == false)
	D.Act(s, dctx, "sbuild")
	check("scythe up", D.ScyOn(s, clock))
	check("bad wait refused", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 5) == false)
	check("bad power refused", D.Act(s, dctx, "sq", { a = "boom", x = "all" }, 0) == false)
	check("queue calm in 1h", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 3600) == true and #s.scy.q == 1)
	for _ = 1, 9 do
		D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 86400)
	end
	check("queue caps at 10", D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 0) == false and #s.scy.q == 10)
	check("remove a job", D.Act(s, dctx, "sqx", 10) == true and #s.scy.q == 9)
	local log = {}
	D.ScyQTick(s, { now = clock + 10, dev = true }, log)
	check("not due: nothing fires", #s.scy.q == 9 and #log == 0)
	D.ScyQTick(s, { now = clock + 3601 }, log)
	check("non-dev tick does nothing", #s.scy.q == 9)
	D.ScyQTick(s, { now = clock + 3601, dev = true }, log)
	check("due job fires once", #s.scy.q == 8 and (s.scy.calm or 0) > clock and log[1]:find("Scheduled", 1, true) ~= nil, log[1])
	s.scy.till = clock + 86400 * 10
	D.ScyQTick(s, { now = clock + 86400 * 4, dev = true }, log)
	check("jobs 2 days late are dropped", #s.scy.q == 0, #s.scy.q .. " " .. tostring(s.scy.till - clock))
	-- dev refill: no mirror cooldown
	check("bless", D.Act(s, dctx, "bless", 1) == true)
	check("dev: no cooldown", D.Act(s, dctx, "scorch", 2) == true)
end
-- wave 12: Command Station as a Mars building (web icsReady, icsPlace, icsOre/icsTake with depot ores)
do
	local s = save(1e15)
	s.pol = { r = 1, c = "Chad" }
	s.deep = nil
	s.mb = { crew = true, b = {} }
	for _ = 1, 10 do
		table.insert(s.mb.b, { k = "solar", lv = 1 })
	end
	s.col = { list = { { ore = 10000 } } }
	s.inv = { ["3"] = { he3 = 15000, wood = 99 }, ["4"] = { hem = 10000 } }
	local ok, m = D.Act(s, ctx(), "build")
	check("no habitat: refused (web icsReady)", ok == false and tostring(m):find("habitat", 1, true) ~= nil, m)
	s.mb.b[1].k = "hab"
	check("depot ores count", D.Ore(s) == 35000, D.Ore(s))
	local okb = D.Act(s, ctx(), "build")
	check("build places the station in the Mars base", okb and D.Placed(s) ~= nil and D.Placed(s).lv == 1 and #s.mb.b == 11)
	check("ore taken from depots first", s.inv["3"].he3 == 0 and s.inv["4"].hem == 0 and s.col.list[1].ore == 5000 and s.inv["3"].wood == 99, s.col.list[1].ore)
	s.col.list[1].ore = 20000
	local oku = D.Act(s, ctx(), "up")
	check("upgrade syncs the building level", oku and D.Placed(s).lv == 2, D.Placed(s).lv)
	check("place twice refused", D.Act(s, ctx(), "place") == false)
	table.remove(s.mb.b, 11)
	check("old station off the map: place free", D.Act(s, ctx(), "place") == true and D.Placed(s).lv == 2)
end
print(("deep: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

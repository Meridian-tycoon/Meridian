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
	-- wave 14: Scythe spy / restock / gear / watch list (web scySpy, scyRestock, scyRestockAll, scyWatchT, scySpyP)
do
	Stubs.WorldExtras.S = function(st)
		st.gx = st.gx or { act = {} }
		return st.gx
	end
	Stubs.WorldExtras.DZ = { k = { quake = { n = "Earthquake" } } }
	local s = save(1e14)
	local dctx = { now = clock, dev = true, players = { { uid = 7, name = "Ann", nw = 5e6, city = 1, govC = nil }, { uid = 8, name = "Bo", nw = 1, city = 2, govC = Data.Cities[1].country } } }
	check("non-dev spy refused", D.Act(s, { now = clock, players = {} }, "spy", 1) == false)
	D.Act(s, dctx, "sbuild")
	s.gx = { act = { ["1"] = { k = "quake", left = 3 } } }
	check("spy city", D.Act(s, dctx, "spy", 1) == true and s.scy.spy.c == Data.Cities[1].name .. ", " .. Data.Cities[1].country)
	check("spy lists the disaster first", s.scy.spy.l[1] == "⚠️ Earthquake here, 3 d left", s.scy.spy.l[1])
	check("spy lists based player and ruler", #s.scy.spy.l == 3 and s.scy.spy.l[2]:find("based here") ~= nil and s.scy.spy.l[3]:find("runs") ~= nil)
	check("spy empty city", D.Act(s, dctx, "spy", 3) == true and s.scy.spy.l[#s.scy.spy.l] == "No players based here")
	check("spy a player's city", D.Act(s, dctx, "spyp", 8) == true and s.scy.spy.c:find(Data.Cities[2].name, 1, true) ~= nil)
	check("spy unknown player refused", D.Act(s, dctx, "spyp", 99) == false)
	local c0 = s.cash
	check("buy stealth L1", D.Act(s, dctx, "restock", "stl") == true and s.scy.stl == 1 and c0 - s.cash == 5e9)
	check("laser once", D.Act(s, dctx, "restock", "laser") == true and D.Act(s, dctx, "restock", "laser") == false)
	check("gear once", D.Act(s, dctx, "restock", "cam") == true and s.scy.cam == 1 and D.Act(s, dctx, "restock", "cam") == false)
	check("unknown item", D.Act(s, dctx, "restock", "boom") == false)
	for _ = 1, 4 do
		D.Act(s, dctx, "restock", "drone")
	end
	check("drones cap 4", s.scy.drones == 4 and D.Act(s, dctx, "restock", "drone") == false)
	c0 = s.cash
	check("restock all buys 3 flares", D.Act(s, dctx, "restockall") == true and s.scy.flare == 3 and c0 - s.cash == 9e9)
	check("restock all when full refused", D.Act(s, dctx, "restockall") == false)
	local poor = save(1)
	D.Scy(poor)
	poor.scy.on, poor.scy.till = true, clock + 999
	check("cash short refused", D.Act(poor, dctx, "restock", "flare") == false and poor.cash == 1)
	check("watch add", D.Act(s, dctx, "watch", 7) == true and s.scy.watch[1] == 7)
	check("watch toggle off", D.Act(s, dctx, "watch", 7) == true and #s.scy.watch == 0)
	for u = 1, 12 do
		D.Act(s, dctx, "watch", u + 100)
	end
	check("watch caps 12", D.Act(s, dctx, "watch", 5) == false and #s.scy.watch == 12)
end
-- wave 14: 150-system galaxy layout (web glxGen parity, values from node on index.html) and the s.deepV 2 save migration
do
	local near = function(a, b)
		return math.abs(a - b) < 1e-3
	end
	check("glx 149 systems a galaxy", #D.GAL[1] == 149 and #D.GAL[2] == 150 and #D.GAL[4] == 150)
	check("glx web 0:1", D.BY[1001].name == "Ricor Minor" and near(D.BY[1001].x, -0.1495), D.BY[1001].name)
	check("glx web 0:149", D.BY[1149].name == "Vava Prime" and near(D.BY[1149].z, -15.2623))
	check("glx web class + res", D.BY[1007].cl == "G" and D.BY[1005].res == "Crystals")
	check("glx web 1:1 trimmed", D.BY[2001].name == "Morqu" and near(D.BY[2001].x, 15.3017))
	check("glx web 1:149 / 3:1", D.BY[2149].name == "Gorgor Prime" and D.BY[4001].name == "Phaka Prime" and near(D.BY[4001].x, 0.1896))
	local M, seen, n = D.OldMap(), {}, 0
	for o, v in pairs(M) do
		n += 1
		check("map same galaxy " .. o, D.BY[v] and D.BY[v].gi == math.floor(o / 100))
		check("map injective " .. o, not seen[v])
		seen[v] = true
	end
	check("map covers 96 old systems", n == 96, n)
	local spOk = true
	for i = 1, D.AL.n do
		for _, id in ipairs(D.SP[i].sys) do
			spOk = spOk and D.BY[id].sp == i
		end
	end
	check("species on new systems", spOk)
	local s = { deep = { lv = 3, sys = { ["101"] = 2, ["102"] = 1, ["305"] = 1 }, op = { ["101"] = { at = 1, paid = 5 }, ["102"] = { at = 2, paid = 0 } }, pr = { { id = 305, due = 9 } },
		ships = { { id = 1, k = "f", n = "A", loc = 101, cg = { q = 7, v = 99 } }, { id = 2, k = "s", n = "B", loc = 0, to = 102, from = 0, eta = 5, rt = 101 } }, rt = { ["0|101"] = 5, ["101|102"] = 3 } } }
	local g = D.S(s)
	check("migrated v2", s.deepV == 2)
	local ops = 0
	for k, o in pairs(g.op) do
		ops += 1
		check("op new id " .. k, D.BY[tonumber(k)] ~= nil and o.at ~= nil)
	end
	check("outposts kept", ops == 2 and g.op[tostring(M[101])].paid == 5)
	check("scans kept", g.sys[tostring(M[101])] == 2 and g.sys[tostring(M[305])] == 1)
	check("ships remapped", g.ships[1].loc == M[101] and g.ships[1].cg.q == 7 and g.ships[2].to == M[102] and g.ships[2].from == 0 and g.ships[2].rt == M[101])
	check("probe remapped", g.pr[1].id == M[305])
	check("routes remapped", D.RtN(s, 0, M[101]) == 5 and D.RtN(s, M[101], M[102]) == 3)
	local snap = g.ships[1].loc
	D.S(s)
	D.S(s)
	check("idempotent", g.ships[1].loc == snap and g.op[tostring(M[101])].paid == 5 and D.RtN(s, 0, M[101]) == 5)
	s.deepV = nil
	D.S(s)
	check("rerun without deepV is a no-op", g.ships[1].loc == snap and g.sys[tostring(M[101])] == 2 and D.RtN(s, M[101], M[102]) == 3)
	local fresh = {}
	D.S(fresh)
	check("new save v2", fresh.deepV == 2)
	check("old save without deep", D.Migrate({}, {}) == true)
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
	check("home with no cargo: docks, repeat kept, no new leg (web shpRep only after a sale)", sh.rp == true and sh.to == nil and sh.loc == 0 and s.cash <= before)
	sh.to, sh.eta, sh.loc = 0, clock - 1, a
	sh.cg = { q = 1, g = "Spice", v = 0, c = 0 }
	D.Tick(s, {}, ctx())
	check("no fuel: run stops, nothing charged at Sol", not sh.rp and sh.to == nil and s.cash <= before)
	-- web shpRep: a route into another galaxy stops at Sol
	do
		local far
		for id, sy in pairs(D.BY) do
			if sy.gi == 2 and sy.sp then
				far = id
				break
			end
		end
		if far then
			s.cash = 1e15
			sh.rp, sh.rt = true, far
			sh.to, sh.eta, sh.loc = 0, clock - 1, a
			sh.cg = { q = 1, g = "Spice", v = 0, c = 0 }
			local lg = {}
			D.Tick(s, lg, ctx())
			check("route into another galaxy: repeat stops", not sh.rp and sh.to == nil and (lg[#lg] or ""):find("another galaxy", 1, true) ~= nil, lg[#lg])
			sh.rt = a
		else
			check("galaxy 2 system with a species", false)
		end
	end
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
	do -- web scyAct park / unpark
		local s2 = save(1e14)
		local cn = Data.Cities[1].country
		check("park needs the Scythe", D.Act(s2, dctx, "park", cn) == false)
		D.Act(s2, dctx, "sbuild")
		check("park refuses non-dev", D.Act(s2, { now = clock }, "park", cn) == false)
		check("park bad country", D.Act(s2, dctx, "park", "Atlantis") == false)
		check("park", D.Act(s2, dctx, "park", cn) == true and s2.scy.pk == cn and D.ScyGuard(cn, s2, clock) == true)
		check("unpark", D.Act(s2, dctx, "unpark") == true and s2.scy.pk == nil and D.ScyGuard(cn, s2, clock) == false)
	end
	D.Act(s, dctx, "sbuild")
	check("scythe up", D.ScyOn(s, clock))
	check("bad wait refused", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 5) == false)
	check("bad power refused", D.Act(s, dctx, "sq", { a = "boom", x = "all" }, 0) == false)
	check("queue calm in 1h", D.Act(s, dctx, "sq", { a = "calm", x = "all" }, 3600) == true and #s.scy.q == 1)
	for _ = 1, 9 do
		D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 86400)
	end
	check("queue caps at 10", D.Act(s, dctx, "sq", { a = "bless", x = 1 }, 0) == false and #s.scy.q == 10)
	check("remove a job", D.Act(s, dctx, "sqx", s.scy.q[10].id) == true and #s.scy.q == 9)
	check("remove by unknown id refused", D.Act(s, dctx, "sqx", -5) == false)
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
-- wave 12: AI scout marks (web aiScout)
do
	local s = { pol = { r = 1, c = "Me" }, mbai = { g = { { c = "Brazil", at = 1795064400 }, { c = "Me", at = 0 } } } }
	local t0 = 1795064400 + 10 * DAY
	check("none before 10 game days", next(D.AiScout(s, t0 - 1)) == nil)
	local m = D.AiScout(s, t0)
	local k, v = next(m)
	check("one system on day 10", k and next(m, k) == nil and v.c == "Brazil" and v.t == t0 and D.BY[k].gi == 1)
	local c = 0
	for _ in pairs(D.AiScout(s, t0 + 5 * DAY)) do
		c += 1
	end
	check("one more each game day, never your own country", c >= 4 and c <= 6, c)
	check("old save: nothing", next(D.AiScout({}, t0)) == nil)
end
-- wave 14: 150-system galaxy layout (web glxGen parity, values from node on index.html) and the s.deepV 2 save migration
do
	local near = function(a, b)
		return math.abs(a - b) < 1e-3
	end
	check("glx 149 systems a galaxy", #D.GAL[1] == 149 and #D.GAL[2] == 150 and #D.GAL[4] == 150)
	check("glx web 0:1", D.BY[1001].name == "Ricor Minor" and near(D.BY[1001].x, -0.1495), D.BY[1001].name)
	check("glx web 0:149", D.BY[1149].name == "Vava Prime" and near(D.BY[1149].z, -15.2623))
	check("glx web class + res", D.BY[1007].cl == "G" and D.BY[1005].res == "Crystals")
	check("glx web 1:1 trimmed", D.BY[2001].name == "Morqu" and near(D.BY[2001].x, 15.3017))
	check("glx web 1:149 / 3:1", D.BY[2149].name == "Gorgor Prime" and D.BY[4001].name == "Phaka Prime" and near(D.BY[4001].x, 0.1896))
	local M, seen, n = D.OldMap(), {}, 0
	for o, v in pairs(M) do
		n += 1
		check("map same galaxy " .. o, D.BY[v] and D.BY[v].gi == math.floor(o / 100))
		check("map injective " .. o, not seen[v])
		seen[v] = true
	end
	check("map covers 96 old systems", n == 96, n)
	local spOk = true
	for i = 1, D.AL.n do
		for _, id in ipairs(D.SP[i].sys) do
			spOk = spOk and D.BY[id].sp == i
		end
	end
	check("species on new systems", spOk)
	local s = { deep = { lv = 3, sys = { ["101"] = 2, ["102"] = 1, ["305"] = 1 }, op = { ["101"] = { at = 1, paid = 5 }, ["102"] = { at = 2, paid = 0 } }, pr = { { id = 305, due = 9 } },
		ships = { { id = 1, k = "f", n = "A", loc = 101, cg = { q = 7, v = 99 } }, { id = 2, k = "s", n = "B", loc = 0, to = 102, from = 0, eta = 5, rt = 101 } }, rt = { ["0|101"] = 5, ["101|102"] = 3 } } }
	local g = D.S(s)
	check("migrated v2", s.deepV == 2)
	local ops = 0
	for k, o in pairs(g.op) do
		ops += 1
		check("op new id " .. k, D.BY[tonumber(k)] ~= nil and o.at ~= nil)
	end
	check("outposts kept", ops == 2 and g.op[tostring(M[101])].paid == 5)
	check("scans kept", g.sys[tostring(M[101])] == 2 and g.sys[tostring(M[305])] == 1)
	check("ships remapped", g.ships[1].loc == M[101] and g.ships[1].cg.q == 7 and g.ships[2].to == M[102] and g.ships[2].from == 0 and g.ships[2].rt == M[101])
	check("probe remapped", g.pr[1].id == M[305])
	check("routes remapped", D.RtN(s, 0, M[101]) == 5 and D.RtN(s, M[101], M[102]) == 3)
	local snap = g.ships[1].loc
	D.S(s)
	D.S(s)
	check("idempotent", g.ships[1].loc == snap and g.op[tostring(M[101])].paid == 5 and D.RtN(s, 0, M[101]) == 5)
	s.deepV = nil
	D.S(s)
	check("rerun without deepV is a no-op", g.ships[1].loc == snap and g.sys[tostring(M[101])] == 2 and D.RtN(s, M[101], M[102]) == 3)
	local fresh = {}
	D.S(fresh)
	check("new save v2", fresh.deepV == 2)
	check("old save without deep", D.Migrate({}, {}) == true)
end
do -- migration is all-or-nothing; in-flight trips keep their remaining fraction at the new distance
	local function ser(v)
		if type(v) ~= "table" then
			return type(v) .. ":" .. tostring(v)
		end
		local ks = {}
		for k in pairs(v) do
			table.insert(ks, k)
		end
		table.sort(ks, function(a, b)
			return tostring(a) < tostring(b)
		end)
		local o = {}
		for _, k in ipairs(ks) do
			table.insert(o, ser(k) .. "=" .. ser(v[k]))
		end
		return "{" .. table.concat(o, ",") .. "}"
	end
	local M, OD = D.OldMap()
	local function old()
		return { cash = 1, deep = { lv = 3, sys = { ["101"] = 2, ["205"] = 1 }, op = { ["101"] = { at = 1, paid = 2 } }, pr = { { id = 305, due = clock + 1000 } },
			ships = { { id = 1, k = "scout", n = 1, loc = 0, to = 102, from = 0, eta = clock + 2000 }, { id = 2, k = "scout", n = 1, loc = 101 } }, rt = { ["0|101"] = 4 } } }
	end
	local s = old()
	local before = ser(s)
	local warned = 0
	local ow = env.warn
	env.warn = function()
		warned += 1
	end
	D._migFault = function()
		error("boom")
	end
	check("fault: migrate returns false", D.Migrate(s, s.deep, clock) == false)
	check("fault: save byte-identical", ser(s) == before)
	check("fault: deepV unset", s.deepV == nil)
	D.Migrate(s, s.deep, clock)
	check("fault: warns once", warned == 1, warned)
	local ok = pcall(D.S, s)
	check("fault: D.S still works", ok and s.deepV == nil and type(s.deep.tech) == "table")
	D._migFault = nil
	env.warn = ow
	s = old()
	local shipRef = s.deep.ships[1]
	check("migrate ok", D.Migrate(s, s.deep, clock) == true and s.deepV == 2)
	check("old ship table untouched (copied)", shipRef.to == 102 and shipRef.eta == clock + 2000)
	local r1 = D.BY[M[305]].d / OD[305]
	check("probe eta rescaled", s.deep.pr[1].id == M[305] and math.abs(s.deep.pr[1].due - (clock + 1000 * r1)) <= 1, s.deep.pr[1].due)
	local r2 = D.BY[M[102]].d / OD[102]
	check("ship eta rescaled", s.deep.ships[1].to == M[102] and math.abs(s.deep.ships[1].eta - (clock + 2000 * r2)) <= 1, s.deep.ships[1].eta)
	check("docked ship has no eta", s.deep.ships[2].eta == nil and s.deep.ships[2].loc == M[101])
	local past = old()
	past.deep.pr[1].due = clock - 5
	D.Migrate(past, past.deep, clock)
	check("arrived probe due kept", past.deep.pr[1].due == clock - 5)
end
-- wave 15: Space manager Scythe switch (web SCYM / scyAutoMgr): dev only, needs an office to launch, keeps the reserve
do
	local logs = {}
	Stubs.Colony = { MgrLog = function(_, txt) table.insert(logs, txt) end }
	local s = { cash = 1e12, col = { mgr = { on = 1, scy = 1, keep = 0 } }, pol = { r = -1 } }
	D.ScyMgr(s, { now = clock, dev = false })
	check("scymgr: non-dev does nothing", s.scy == nil and s.cash == 1e12)
	D.ScyMgr(s, { now = clock, dev = true })
	check("scymgr: no office, no launch", not D.ScyOn(s, clock) and s.cash == 1e12)
	s.pol.r = 1
	s.scy.mt = nil
	D.ScyMgr(s, { now = clock, dev = true })
	local spent = D.SCY.cost + D.SCYG.flare + D.SCYG.drone -- web: one flare and one drone a tick
	check("scymgr: launched and stocked", D.ScyOn(s, clock) and s.scy.flare == 1 and s.scy.drones == 1 and s.cash == 1e12 - spent, s.cash)
	local c0 = s.cash
	D.ScyMgr(s, { now = clock + 10, dev = true })
	check("scymgr: throttled to 60 s", s.cash == c0)
	s.scy.till = clock + 100
	D.ScyMgr(s, { now = clock + 61, dev = true })
	check("scymgr: refuel under 2 days", s.scy.till == clock + 100 + 7 * DAY and s.cash == c0 - D.SCYM.fuel - D.SCYG.flare - D.SCYG.drone, s.scy.till)
	s.scy.till, s.col.mgr.keep, s.scy.mt = clock + 100, s.cash, nil
	D.ScyMgr(s, { now = clock + 200, dev = true })
	check("scymgr: reserve respected", s.scy.till == clock + 100)
	check("scymgr: log lines", #logs >= 3, #logs)
end
print(("deep: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

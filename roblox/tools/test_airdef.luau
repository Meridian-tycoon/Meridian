-- Stub tests for air defence in every strike path (web ADCFG, adCover, adRoll, ironDome, bunkIntercept, BUNKCFG.ad, aimLand):
-- Army.Intercept / ADCover / ADRoll, the bunker's air defence in Deep.lua and the AI missile path in Intel.Tick.
-- Army.lua, Intel.lua and Deep.lua read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in
-- as arguments and loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time and math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_airdef.luau -a "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Intel.lua)" "$(cat roblox/src/shared/Deep.lua)"
local armySrc, intelSrc, deepSrc = ...
assert(type(armySrc) == "string" and #armySrc > 1000 and type(intelSrc) == "string" and #intelSrc > 1000 and type(deepSrc) == "string" and #deepSrc > 1000,
	"pass Army.lua, Intel.lua and Deep.lua sources as arguments (see header)")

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
	return math.abs(a - b) < 1e-9
end

-- ---------- controllable clock and dice ----------
local clock = 1.8e9
local R = { q = {}, seed = 777 }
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
local base = { pat = 0 }
local claims = {}
local Mods = {
	GameData = Data,
	WorldExtras = {},
	Office = {
		BLv = function(_, k)
			return base[k] or 0
		end,
	},
	Civil = {
		Inj = function()
			return false
		end,
		Claim = function(_, c)
			table.insert(claims, c)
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
	local m = Mods[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	Mods[name] = f()
	return Mods[name]
end
local Deep = load(deepSrc, "Deep")
local A = load(armySrc, "Army")
local I = load(intelSrc, "Intel")

-- a home country with at least two cities, and a city abroad
local home, ci, ci2, abroad
for i, c in ipairs(Data.Cities) do
	if not home then
		for j, d in ipairs(Data.Cities) do
			if j ~= i and d.country == c.country then
				home, ci, ci2 = c.country, i, j
				break
			end
		end
	end
end
for i, c in ipairs(Data.Cities) do
	if c.country ~= home then
		abroad = i
		break
	end
end
assert(home and ci and ci2 and abroad, "no test cities")

local function leader(extra)
	local s = { cash = 1e12, pol = { r = 3, c = home, ctrl = {} } }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	A.M(s)
	return s
end

-- 1. adCover: 35% per Patriot level, stacking as independent rolls, capped at 3 levels
do
	local s = leader()
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { pat = 1 }
	check("1 Patriot = 35% vs msl", near(A.ADCover(s, "msl", ci), 0.35))
	check("Patriot covers cluster", near(A.ADCover(s, "clu", ci), 0.35))
	check("Patriot does not cover gas", A.ADCover(s, "gas", ci) == 0)
	m.ad[tostring(ci)] = { pat = 5 }
	check("levels capped at 3", near(A.ADCover(s, "msl", ci), 1 - 0.65 ^ 3))
	check("no batteries, no cover", A.ADCover(s, "msl", ci2) == 0)
	s.pol.r = -1
	check("no office, no cover", A.ADCover(s, "msl", ci) == 0)
end

-- 2. Military-base Patriot Site: +3% per level, only over your own cities (web mbaLv("pat") in adCover)
do
	local s = leader()
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { pat = 1 }
	m.ad[tostring(abroad)] = { pat = 1 }
	base.pat = 4
	check("Patriot Site L4 at home", near(A.ADCover(s, "msl", ci), 1 - 0.65 * (1 - 0.12)), A.ADCover(s, "msl", ci))
	check("Patriot Site not abroad", near(A.ADCover(s, "msl", abroad), 0.35))
	s.pol.ctrl[Data.Cities[abroad].country] = { loy = 50 }
	check("Patriot Site over a controlled country", near(A.ADCover(s, "msl", abroad), 1 - 0.65 * 0.88))
	m.ad[tostring(ci2)] = { thd = 1 }
	check("no Patriot, no Patriot Site bonus", A.ADCover(s, "msl", ci2) == 0)
	base.pat = 0
end

-- 2b. dev-only batteries (web adOk in adCover): THAAD/GMD roll only for the dev account (dev flag or s.devp)
do
	local s = leader()
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { thd = 1, gmd = 2 }
	m.adc = 5
	check("THAAD in a non-dev save: no cover", A.ADCover(s, "nuke", ci) == 0)
	check("GMD in a non-dev save: no cover", A.ADCover(s, "icbm", ci) == 0)
	check("non-dev ADRoll uses no charge", A.ADRoll(s, "icbm", ci, 0) == false and m.adc == 5)
	check("THAAD for the dev flag", near(A.ADCover(s, "nuke", ci, true), 0.3))
	check("GMD for the dev flag", near(A.ADCover(s, "icbm", ci, true), 1 - 0.75 ^ 2))
	check("dev ADRoll hits", A.ADRoll(s, "icbm", ci, 0, true) == true and m.adc == 4)
	s.devp = true
	check("THAAD via s.devp", near(A.ADCover(s, "nuke", ci), 0.3))
end

-- 3. ADRoll: one charge per attempt, stats counted; no charge used when nothing covers the city or none are left
do
	local s = leader()
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { pat = 1 }
	m.adc = 2
	check("roll hit", A.ADRoll(s, "msl", ci, 0.1) == true)
	check("roll miss", A.ADRoll(s, "msl", ci, 0.9) == false)
	check("two charges used", m.adc == 0 and m.ads.n == 2 and m.ads.h == 1, m.adc)
	check("no charges, no roll", A.ADRoll(s, "msl", ci, 0) == false and m.ads.n == 2)
	m.adc = 3
	check("uncovered city keeps charges", A.ADRoll(s, "msl", ci2, 0) == false and m.adc == 3)
	check("uncovered kind keeps charges", A.ADRoll(s, "nuke", ci, 0) == false and m.adc == 3)
end

-- 4. Iron Dome: dev account only, home country only, off with s.dome = 0
do
	local s = leader()
	check("no dome for players", A.IronDome(s, ci, false) == false)
	check("dome for dev", A.IronDome(s, ci, true) == true)
	check("dome via s.devp", A.IronDome(leader({ devp = true }), ci) == true)
	check("dome not abroad", A.IronDome(s, abroad, true) == false)
	s.dome = 0
	check("dome switched off", A.IronDome(s, ci, true) == false)
	check("Intercept dome", A.Intercept(leader({ devp = true }), "icbm", ci) == "dome")
end

-- 5. Bunker air defence (BUNKCFG.ad): Level 2+, missiles only, 70%
do
	check("BUNK.ad config", Deep.BUNK.ad.from == 2 and near(Deep.BUNK.ad.p, 0.7) and Deep.BUNK.ad.k.msl == true and not Deep.BUNK.ad.k.clu)
	check("no bunker, no AD", Deep.BunkAD({}) == false)
	check("Level 1, no AD", Deep.BunkAD({ bunk = { lv = 1 } }) == false)
	check("Level 2, AD", Deep.BunkAD({ bunk = { lv = 2 } }) == true)
	local s = leader({ bunk = { lv = 2 } })
	check("bunker shoots a missile down", A.Intercept(s, "msl", ci, false, 0.5) == "bunk")
	check("bunker misses at 0.7", A.Intercept(s, "msl", ci, false, 0.7) == nil)
	check("interception remembered for the globe ring (m.icpt)", type(s.pol.mil.icpt) == "table" and #s.pol.mil.icpt >= 1 and s.pol.mil.icpt[#s.pol.mil.icpt].city == ci)
	for _ = 1, 12 do
		A.Intercept(s, "msl", ci, false, 0.5)
	end
	check("icpt list capped at 8", #s.pol.mil.icpt == 8, #s.pol.mil.icpt)
	check("bunker ignores cluster", A.Intercept(s, "clu", ci, false, 0.1) == nil)
	-- batteries roll first and use the charge
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { pat = 1 }
	m.adc = 1
	check("batteries roll first", A.Intercept(s, "msl", ci, false, 0.1) == "ad" and m.adc == 0)
end

-- 6. AI missiles (Intel.Tick, web aimLand) roll the batteries before hitting your businesses
local function aiTick(s)
	-- one world-war pair at level 4 with the home country as the target; only the first side fires
	s.wars = { { a = "Atlantis", b = home, l = 4 } }
	s.shops = { { city = ci } }
	s.aim = { h = {}, t = clock - 3600 }
	s.wtest = { l = {}, day = 0, nx = 1e9 }
	local log = {}
	claims = {}
	-- (a -> b) fires: p roll, city pick lands on ci (first home city), then (b -> a) does not fire
	local cs = {}
	for i, c in ipairs(Data.Cities) do
		if c.country == home then
			table.insert(cs, i)
		end
	end
	local idx = table.find(cs, ci)
	force(0.01, (idx - 1) / #cs + 1e-9, 0.1, 0.99, 0.99, 0.99)
	I.Tick(s, log, { now = clock, dev = false, inc = 0 })
	return log
end
do
	local s = leader()
	local m = A.ADSt(s)
	m.ad[tostring(ci)] = { pat = 3 }
	m.adc = 5
	local log = aiTick(s)
	check("AI missile intercepted", #s.aim.h == 0 and #claims == 0, #s.aim.h)
	check("AI intercept uses a charge", m.adc == 4 and m.ads.n == 1 and m.ads.h == 1, m.adc)
	check("AI intercept log line", log[1] ~= nil and log[1]:find("intercepted over " .. Data.Cities[ci].name, 1, true) ~= nil and log[1]:find("your air defense", 1, true) ~= nil, log[1])
	-- no charges: the missile lands
	m.adc = 0
	log = aiTick(s)
	check("AI missile lands without charges", #s.aim.h == 1 and #claims == 1, #s.aim.h)
	-- dev with Iron Dome
	local d = leader({ devp = true })
	log = aiTick(d)
	check("Iron Dome stops AI missiles", #d.aim.h == 0 and log[1] ~= nil and log[1]:find("by Iron Dome", 1, true) ~= nil, log[1])
end

-- 7. wpnLand (enemy strike on your cities) goes through Army.Intercept with the web log line
check("wpnLand calls Intercept", armySrc:find("local by = A%.Intercept%(s, k, ci, A%.hourDev == true%)") ~= nil)
check("A.Hour takes the server dev flag", armySrc:find("function A.Hour(s, log, dev)", 1, true) ~= nil and armySrc:find("A.hourDev = dev == true", 1, true) ~= nil)
check("wpnLand intercept text", armySrc:find('"🛡 %s intercepted over %s%s"', 1, true) ~= nil)

do -- web scyGuard: a parked God's Scythe blocks strikes on that country (own save or another server's directory entry)
	local now = os.time()
	check("no park, no guard", Deep.ScyGuard(home, {}, now, nil) == false)
	local mine = { scy = { on = true, till = now + 999, pk = home } }
	check("own parked Scythe guards", Deep.ScyGuard(home, mine, now) == true and Deep.ScyGuard(Data.Cities[abroad].country, mine, now) == false)
	mine.scy.till = now - 1
	check("Scythe out of orbit: no guard", Deep.ScyGuard(home, mine, now) == false)
	Mods.Commons = { dir = { [5] = { pk = home, pt = clock + 999 } } }
	check("directory Scythe blocks an AI strike", A.Intercept({}, "msl", ci, false, 0.99) == "scy")
	Mods.Commons.dir[5].pt = clock - 1
	check("expired directory park ignored", A.Intercept({}, "msl", ci, false, 0.99) == nil)
	Mods.Commons = nil
end
print(("airdef: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

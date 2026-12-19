-- Stub tests for Army garrisons abroad, missile barrage, batch build and disband all (web AGCFG, agSend, agHome, agHour, agDefend,
-- BARRAGE / wpnBarrage, wpnBuildN, milDisbandAll). Army.lua and Diplomacy.lua read `script.Parent` at load and the luau CLI sandboxes
-- required modules, so their sources are passed in as arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_army.luau -a "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Diplomacy.lua)"
local armySrc, dipSrc = ...
assert(type(armySrc) == "string" and #armySrc > 1000 and type(dipSrc) == "string" and #dipSrc > 1000, "pass Army.lua and Diplomacy.lua sources as arguments (see header)")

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
HITS, HITERR = {}, false
WARNS = 0
warn = function() WARNS += 1 end
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local govs = {}
local Mods = {
	GameData = Data,
	Death = { Present = function() return false end, Hit = function(...) local a = { ... } if HITERR then HITERR = false error("boom") end table.insert(HITS, a) return { here = 0 } end }, -- tested in test_wave5.luau
	Intel = {
		NLCK = { nuke = true, hbomb = true, icbm = true },
		NlcNeed = function(s, dev)
			if dev or s.nlc == "ok" then
				return nil
			end
			return "need licence"
		end,
		Foil = function()
			return false
		end,
	},
	Council = {
		Arms = function()
			return 1
		end,
		NUKES = { nuke = true, hbomb = true, icbm = true },
		On = function()
			return false
		end,
	},
	Pres = {
		S = function(s)
			s.pres = s.pres or {}
			s.pres.rel = s.pres.rel or {}
			s.pres.ally = s.pres.ally or {}
			return s.pres
		end,
	},
	Gov = {
		G = function(_, n)
			govs[n] = govs[n] or { appr = 50, laws = {} }
			return govs[n]
		end,
	},
	War = {
		Lvl = function()
			return 0
		end,
		SCALE = { France = 1, Germany = 1, Canada = 1, Spain = 1 },
	},
	-- Office.BLv stub: levels from s.blvT so the Army side of the base effects can be checked
	Office = {
		BLv = function(s, k)
			return (s.blvT or {})[k] or 0
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
-- dice: 0.99 means no random world events (AI allies joining, AI peace, booms) get in the way
local DICE = {} -- queued rolls for math.random() with no arguments
local fakeMath = setmetatable({
	random = function(a)
		if a ~= nil then
			return a
		end
		if #DICE > 0 then
			return table.remove(DICE, 1)
		end
		return 0.99
	end,
}, { __index = math })
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local A = load(armySrc, "Army")
Mods.Army = A
local D = load(dipSrc, "Diplomacy")

local function leader(cash)
	local s = { cash = cash or 1e12, pol = { r = 3, c = "Canada", appr = 50 }, pres = { ally = { France = 1 }, rel = {} } }
	local m = A.M(s)
	return s, m
end

-- ---------- garrisons abroad (agSend, agHome) ----------
do
	local s, m = leader()
	m.units.inf = 60
	local ok, msg = A.Act(s, "agsend", "France", 1)
	check("agsend ok", ok, msg)
	check("agsend one batch", m.agar.France == 5, m.agar.France)
	check("garrison abroad counts in Gar", A.Gar(s) == 5, A.Gar(s))
	check("garrison abroad stays out of battles (Str)", A.Str(s) == 55 * A.C.units.inf.str, A.Str(s))
	ok = A.Act(s, "agsend", "Germany", 1)
	check("agsend to a non-ally refused", not ok and m.agar.Germany == nil)
	-- wave 15: web allySet includes paAllyC (player pacts, s.pal from Commons)
	s.pal = { x1 = { u = 9, n = "Bo", c = "Spain" }, x2 = { u = 8, c = "Atlantis" }, x3 = { c = "Canada" } }
	ok = A.Act(s, "agsend", "Spain", 1)
	check("agsend to a player-pact ally", ok and m.agar.Spain == 5, m.agar.Spain)
	check("agsend to an unknown country refused", not (A.Act(s, "agsend", "Atlantis", 1)))
	A.Act(s, "aghome", "Spain")
	m.agar.Spain = nil
	s.pal = nil
	ok = A.Act(s, "agsend", { "France" }, 1)
	check("agsend with a table refused", not ok)
	for _ = 1, 20 do
		A.Act(s, "agsend", "France", 1)
	end
	check("agsend capped at 50 per ally", m.agar.France == 50, m.agar.France)
	m.agar.France = 10
	m.units.inf = 12
	ok, msg = A.Act(s, "agsend", "France", 1)
	check("agsend needs 5 free infantry", not ok and msg == "Not enough free infantry", msg)
	ok = A.Act(s, "agsend", "France", -1)
	check("agsend -1 brings a batch home", ok and m.agar.France == 5, m.agar.France)
	ok = A.Act(s, "aghome", "France")
	check("aghome removes the garrison", ok and m.agar.France == nil)
	ok = A.Act(s, "aghome", "France")
	check("aghome twice refused", not ok)
	s.pol.r = 1
	ok, msg = A.Act(s, "agsend", "France", 1)
	check("only a Leader moves garrisons", not ok and msg == "Only a Leader can move garrisons", msg)
end

-- ---------- agHour: fee, relations, alliance ended, losses ----------
do
	local s, m = leader(0)
	m.units.inf = 40
	m.agar.France = 20
	A.AgHour(s, {})
	check("ally pays 50% of garrison upkeep", math.abs(s.cash - 20 * A.C.units.inf.up * 0.5) < 1e-9, s.cash)
	check("relations rise rel x g / batch", math.abs(s.pres.rel.France - 0.5 * 20 / 5) < 1e-9, s.pres.rel.France)
	s.pres.rel.France = 59.5
	A.AgHour(s, {})
	check("relations capped at 60", s.pres.rel.France == 60, s.pres.rel.France)
	-- losses: more garrisoned than infantry left -> garrisons abroad shrink
	m.units.inf = 12
	m.occ.Mexico = { gar = 5, resist = 50 }
	local c0 = s.cash
	A.AgHour(s, {})
	check("losses come out of garrisons abroad", m.agar.France == 7, m.agar.France)
	check("fee paid on what is left", math.abs(s.cash - c0 - 7 * A.C.units.inf.up * 0.5) < 1e-9, s.cash - c0)
	-- alliance ended: garrison comes home, no fee
	s.pres.ally.France = nil
	local log = {}
	c0 = s.cash
	A.AgHour(s, log)
	check("alliance ended: garrison home", m.agar.France == nil)
	check("alliance ended: no fee", s.cash == c0)
	check("alliance ended: logged", log[1] ~= nil and log[1]:find("alliance ended") ~= nil, log[1])
	-- out of office: the ally pays half of the reserve upkeep only (no profit from a reserve garrison)
	s.pres.ally.France = 1
	m.agar.France = 10
	m.units.inf = 40
	s.pol.r = 1
	c0 = s.cash
	A.AgHour(s, {})
	check("reserve garrison fee below its upkeep", math.abs(s.cash - c0 - 10 * A.C.units.inf.up * 0.5 * A.C.reserveUp) < 1e-9, s.cash - c0)
	s.pol.r = 3
	-- old saves: no agar field
	local s2 = { cash = 0, pol = { r = 3, c = "Canada", mil = { units = { inf = 10 } } } }
	A.AgHour(s2, {})
	check("old save: AgHour no-op", s2.cash == 0)
	check("old save: Gar works", A.Gar(s2) == 0)
end

-- ---------- agDefend in Diplomacy.Day ----------
do
	local s, m = leader()
	m.units.inf = 40
	m.agar.France = 10
	s.wars = { { a = "Germany", b = "France", l = 3, id = 1 } }
	local dl = {}
	D.Day(s, dl)
	local w = s.wars[1]
	check("attack on a garrisoned ally pulls your army in", w and w.al and w.al.Canada == "b", w and w.al and w.al.Canada)
	local s2, m2 = leader()
	m2.units.inf = 40
	s2.wars = { { a = "Germany", b = "France", l = 3, id = 1 } }
	D.Day(s2, {})
	check("no garrison: army stays out", not (s2.wars[1].al and s2.wars[1].al.Canada))
	local s3, m3 = leader()
	m3.agar.France = 10
	m3.units.inf = 40
	s3.wars = { { a = "Germany", b = "France", l = 2, id = 1 } }
	D.Day(s3, {})
	check("below border clashes: army stays out", not (s3.wars[1] and s3.wars[1].al and s3.wars[1].al.Canada))
end

-- ---------- wave 5: AI peace deals skip wars where a side is ruled by a conqueror (web peaceAiDay d.ruler) ----------
do
	local function run(ruled)
		local s = leader()
		s.wars = { { a = "Germany", b = "France", l = 3, id = 1 } }
		local d = D.S(s)
		d.ruler = ruled and { France = "Germany" } or {}
		DICE = {}
		for _ = 1, 400 do
			table.insert(DICE, 0)
		end
		D.Day(s, {})
		DICE = {}
		for _, l in ipairs(d.news) do
			if l:find("peace deal", 1, true) then
				return true
			end
		end
		return false
	end
	check("AI peace deal rolls on a normal war", run(false))
	check("no AI peace deal when a side is ruled", not run(true))
end

-- ---------- wave 5: AI WMD (web WMDCFG, wmdMult, wmdDay, wmdStrike) ----------
do
	local s = leader()
	local d = D.S(s)
	d.day = 100
	local fr
	for i, c in ipairs(Data.Cities) do
		if c.country == "France" then
			fr = c
			break
		end
	end
	check("no s.wmd: mult exactly 1", D.WmdMult(s, fr) == 1)
	s.wmd = { t = {}, h = { France = { k = "nuke", d = 100, u = 120, e = 20, c = -1, by = "Germany" } } }
	check("nuke slump ×0.35 on the day", math.abs(D.WmdMult(s, fr) - 0.35) < 1e-9)
	d.day = 110
	check("half recovered after 10 of 20 days", math.abs(D.WmdMult(s, fr) - (1 - 0.65 * 0.5)) < 1e-9)
	d.day = 120
	check("over after eff days", D.WmdMult(s, fr) == 1)
	-- a strike: war pinned at 4, approval hits, sanctions by up to 2 countries, cap per 30 days
	local s2 = leader()
	local d2 = D.S(s2)
	d2.day = 50
	s2.wars = { { id = 1, a = "Germany", b = "France", l = 4, es = 20 } }
	s2.wmd = { t = {}, h = {} }
	local log = {}
	D.WmdStrike(s2, s2.wars[1], "France", "Germany", "nuke", log)
	local w = s2.wars[1]
	check("strike pins the war and records the hit", w.l == 4 and w.wn == 1 and w.wc == 65 and (w.pin or 0) > clock and s2.wmd.h.Germany.k == "nuke" and s2.wmd.h.Germany.u == 70)
	check("up to 2 sanction conflicts on the attacker", #s2.wars == 3 and s2.wars[2].b == "France" and s2.wars[2].l == 2)
	check("strike line is important (log)", log[1] and log[1]:find("nuclear strike on Germany", 1, true) ~= nil, log[1])
	-- player's own war is never a WMD candidate; the global cap holds
	local s3 = leader()
	local d3 = D.S(s3)
	d3.day = 200
	s3.wars = { { id = 1, a = "Canada", b = "France", l = 4, es = 400 } }
	DICE = { 0, 0, 0, 0, 0, 0 }
	D.WmdDay(s3, {})
	DICE = {}
	check("your country's war: no AI WMD", s3.wmd == nil)
	local s4 = leader()
	local d4 = D.S(s4)
	d4.day = 200
	s4.wars = { { id = 1, a = "Germany", b = "France", l = 4, es = 400 } }
	s4.wmd = { t = { 199 }, h = {} }
	DICE = { 0, 0, 0, 0 }
	D.WmdDay(s4, {})
	DICE = {}
	check("global cooldown gcd 4 days", next(s4.wmd.h) == nil)
	s4.wmd.t = {}
	DICE = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
	D.WmdDay(s4, {})
	DICE = {}
	check("past minDays with a 0 roll: strike happens", next(s4.wmd.h) ~= nil)
end

-- ---------- batch build (wpnBuildN) ----------
do
	local s, m = leader()
	m.units.air = 100
	local cost = A.W.msl.cost
	s.cash = cost * 7 + 1
	local ok, msg = A.Act(s, "buildn", "msl", 10)
	check("buildn stops at cash", ok and #m.wq == 7, #m.wq)
	check("buildn charges N x cost at once", math.abs(s.cash - 1) < 1e-6, s.cash)
	check("buildn says where it stopped", msg:find("stopped at 7 of 10") ~= nil, msg)
	s.cash = 1e15
	m.wq = {}
	A.Act(s, "buildn", "msl", 500)
	check("buildn capped at 99", #m.wq == 99, #m.wq)
	m.wq = {}
	A.Act(s, "buildn", "msl", -4)
	check("buildn at least 1", #m.wq == 1, #m.wq)
	m.wq = {}
	A.Act(s, "buildn", "msl", 0 / 0)
	check("buildn NaN = 1", #m.wq == 1, #m.wq)
	m.wq = {}
	local c0 = s.cash
	A.Act(s, "buildn", "msl", "3")
	check("buildn 3 costs 3x", math.abs(c0 - s.cash - 3 * cost) < 1e-6 and #m.wq == 3, c0 - s.cash)
	-- queue limit on nukes
	m.units.air = 100
	s.nlc = "ok"
	m.wq = {}
	c0 = s.cash
	ok, msg = A.Act(s, "buildn", "nuke", 10, nil, true, false)
	check("buildn nukes stop at the queue", ok and #m.wq == A.WC.queue, #m.wq)
	check("buildn nukes charged only for the queued ones", math.abs(c0 - s.cash - A.WC.queue * A.W.nuke.cost) < 1e-6, c0 - s.cash)
	ok = A.Act(s, "buildn", "nuke", 1, nil, true, false)
	check("buildn queue full refused", not ok)
	s.cash = 0
	ok = A.Act(s, "buildn", "msl", 5)
	check("buildn with no cash refused", not ok)
	-- dev: instant
	s.cash = 1e15
	local w0 = m.wpn.msl
	A.Act(s, "buildn", "msl", 4, nil, false, true)
	check("dev buildn instant", m.wpn.msl == w0 + 4, m.wpn.msl)
	-- plain build still works
	m.wq = {}
	ok = A.Act(s, "build", "msl")
	check("build one", ok and #m.wq == 1)
end

-- ---------- barrage ----------
do
	local s, m = leader()
	local ci
	for i, c in ipairs(Data.Cities) do
		if c.country == "Germany" then
			ci = i
			break
		end
	end
	m.wars.Germany = { since = clock, front = 50, enemyStr = 1000, enemyMax = 1000, terrain = "plains", weariness = 0, battles = {}, pcd = 0 }
	m.wpn.msl = 1
	local ok, msg = A.Act(s, "barrage", ci)
	check("barrage needs 2 missiles", not ok and msg == "A barrage needs at least 2 missiles in stock", msg)
	m.wpn.msl = 45
	ok, msg = A.Act(s, "barrage", ci)
	check("barrage ok", ok, msg)
	check("barrage fires at most 30", m.wpn.msl == 15, m.wpn.msl)
	m.wpn.msl = 5
	A.Act(s, "barrage", ci)
	check("barrage fires all when fewer than 30", m.wpn.msl == 0, m.wpn.msl)
	m.wpn.msl = 10
	local fr
	for i, c in ipairs(Data.Cities) do
		if c.country == "France" then
			fr = i
			break
		end
	end
	ok = A.Act(s, "barrage", fr)
	check("peacetime barrage fires (web wmdPeaceOk), no war starts", ok and m.wpn.msl == 0 and m.wars.France == nil)
	m.wpn.msl = 10
	local ca
	for i, c in ipairs(Data.Cities) do
		if c.country == "Canada" then
			ca = i
			break
		end
	end
	ok = A.Act(s, "barrage", ca)
	check("no barrage at your own country", not ok and m.wpn.msl == 10)
	m.occ.France = { gar = 1, resist = 0 }
	ok = A.Act(s, "barrage", fr)
	check("no peacetime barrage at a country you occupy", not ok and m.wpn.msl == 10)
	m.occ.France = nil
	-- web wpnBarrage + govRival: a barrage at a country another player governs starts the launch countdown (A.PreFire countOnly)
	local seen
	A.PreFire = function(_, k, c2, dev, _, n, go, countOnly)
		seen = { k = k, c = c2, n = n, go = go, co = countOnly }
		if go then
			return nil, nil -- web: a due launch (go) skips the countdown
		end
		return "⏱ countdown", nil
	end
	ok, msg = A.Act(s, "barrage", ci)
	check("barrage on a player government waits for the countdown", ok and msg == "⏱ countdown" and m.wpn.msl == 10 and seen.n == 10 and seen.co == true, msg)
	A.go = true
	ok, msg = A.Act(s, "barrage", ci)
	A.go = false
	check("due barrage (A.go) fires", ok and m.wpn.msl == 0, tostring(m.wpn.msl) .. " " .. tostring(ok))
	A.PreFire = nil
	m.wpn.msl = 10
	s.pol.r = 1
	ok = A.Act(s, "barrage", ci)
	check("barrage Leader only", not ok and m.wpn.msl == 10)
end

-- ---------- disband all ----------
do
	local s, m = leader()
	m.units.inf, m.units.arm, m.units.air, m.units.log = 30, 4, 2, 1
	m.agar.France = 10
	m.occ.Mexico = { gar = 5, resist = 50 }
	local ok, msg = A.Act(s, "disall")
	check("disall ok", ok, msg)
	check("disall keeps garrisoned infantry", m.units.inf == 15, m.units.inf)
	check("disall clears the rest", m.units.arm == 0 and m.units.air == 0 and m.units.log == 0)
	check("disall message", msg:find("Disbanded 22 units") ~= nil, msg)
	ok = A.Act(s, "disall")
	check("disall twice: nothing free", not ok)
end

-- ---------- military base effects (web milStr 7481 / milUpkeep 7482 / wpnBuild 7627 through mbaLv) ----------
do
	local s, m = leader()
	m.units.inf = 100
	local str0, up0 = A.Str(s), A.Upkeep(s)
	s.blvT = { bar = 5 }
	check("Barracks L5: +15% strength", math.abs(A.Str(s) - str0 * 1.15) < 1e-6, A.Str(s))
	check("Barracks L5: -10% upkeep", math.abs(A.Upkeep(s) - up0 * 0.9) < 1e-6, A.Upkeep(s))
	s.blvT = { bar = 99 }
	check("Barracks capped at L10", math.abs(A.Str(s) - str0 * 1.3) < 1e-6 and math.abs(A.Upkeep(s) - up0 * 0.8) < 1e-6)
	s.blvT = { bar = -50 }
	check("negative level reads 0", A.Str(s) == str0 and A.Upkeep(s) == up0)
	s.blvT = { bar = 0 / 0 }
	check("NaN level reads 0", A.Str(s) == str0 and A.Upkeep(s) == up0)
	-- Airfield: -4% build time per level
	s.blvT = { air = 5 }
	m.units.air = 10
	local ok = A.Act(s, "build", "msl")
	local q = m.wq[#m.wq]
	check("Airfield L5: -20% build time", ok and q and math.abs((q.done - clock) - A.W.msl.build * 3600 * 0.8) < 1e-6, q and (q.done - clock))
end

-- ---------- WMD hook for the RPL rally (web wpnFire -> xrpBoomGo 7672; plan task 24) ----------
do
	check("A.Wmd exists", type(A.Wmd) == "function")
	local s, m = leader()
	local ci
	for i, c in ipairs(Data.Cities) do
		if c.country == "Germany" then
			ci = i
			break
		end
	end
	m.wars.Germany = { since = clock, front = 10, enemyStr = 1000, enemyMax = 1000, terrain = "plains", weariness = 0, battles = {}, pcd = 0 }
	local calls = {}
	A.OnWmd = function(by)
		table.insert(calls, by)
	end
	m.wpn.msl, m.wpn.gas = 2, 2
	local ok = A.Act(s, "fire", "msl", ci)
	check("missile fire ok", ok)
	check("a plain missile starts no rally", #calls == 0, #calls)
	ok = A.Act(s, "fire", "gas", ci)
	check("gas fire ok", ok)
	check("a WMD calls OnWmd once with the firing country", #calls == 1 and calls[1] == "Canada", calls[1])
	A.OnWmd = function()
		error("boom")
	end
	ok = A.Act(s, "fire", "gas", ci)
	check("a failing hook never fails the strike", ok and m.wpn.gas == 0)
	A.OnWmd = nil
	local ok2 = pcall(A.Wmd, "x")
	check("no hook (client): no error", ok2)
end

-- ---------- NaN quantity must not corrupt cash (adchg) ----------
do
	local s = leader(1e12)
	local nan = 0 / 0
	local ok = A.Act(s, "adchg", nan)
	check("adchg NaN does not leave NaN cash", s.cash == s.cash and s.cash <= 1e12, s.cash)
	local s2 = leader(1e12)
	A.Act(s2, "adchg", 2.5)
	check("adchg fractional buys whole charges", s2.cash == 1e12 - 2 * A.AD.chg.cost, s2.cash)
end

-- ---------- enemy ICBM retaliation (web wpnRetal icbm: only after you fired one, odds 0.3% x strength, 120 h, aim at your city) ----------
do
	local function war(ic)
		local s, m = leader()
		s.loc = { city = nil }
		m.wars.China = { since = clock, front = 50, enemyStr = 100, enemyMax = 100, terrain = "plains", weariness = 0, battles = {}, pcd = 0, ic = ic, nk = ic }
		return s, m, m.wars.China
	end
	local function canCity()
		for i, c in ipairs(Data.Cities) do
			if c.country == "Canada" then
				return i
			end
		end
	end
	local s, m, w = war(false)
	DICE = { 0.001, 0.99, 0.99, 0.99, 0.99 }
	A.Retal(s, "China", w, {})
	check("no ICBM back before you fired one", #m.strikes == 0 or m.strikes[1].k ~= "icbm", m.strikes[1] and m.strikes[1].k)
	s, m, w = war(true)
	DICE = { 0.004 }
	A.Retal(s, "China", w, {})
	check("ICBM odds 0.3% x strength: 0.4% roll misses", #m.strikes == 0 or m.strikes[1].k ~= "icbm")
	s, m, w = war(true)
	local here = canCity()
	s.loc.city = here
	DICE = { 0.002, 0.1 }
	local log = {}
	HITS = {}
	A.Retal(s, "China", w, log)
	check("web wpnRetal: the ICBM is in flight first (180 s warning)", #m.strikes == 0 and m.inc[1] and m.inc[1].k == "icbm" and m.inc[1].at == clock + 180, m.inc[1] and m.inc[1].at)
	check("nothing lands before its time", A.IncTick(s, log, clock + 179) == 0 and #m.inc == 1)
	check("it lands when its time comes", A.IncTick(s, log, clock + 180) == 1 and #m.inc == 0)
	check("landing calls Death.Hit (web bunkPlayer) with the strike id", #HITS == 1 and HITS[1][2] == "icbm" and HITS[1][3] == here and HITS[1][5] == false and HITS[1][10] == here .. ":" .. clock, #HITS)
	check("no double landing", A.IncTick(s, log, clock + 400) == 0 and #HITS == 1)
	check("ICBM fired back after yours", m.strikes[1] and m.strikes[1].k == "icbm" and m.strikes[1].foe == true, m.strikes[1] and m.strikes[1].k)
	check("ICBM aimed at the city you're in (35%)", m.strikes[1] and m.strikes[1].city == here)
	check("ICBM cooldown 120 h", w.rcd == clock + 120 * 3600, w.rcd)
	DICE = { 0.0001 }
	A.Retal(s, "China", w, {})
	check("no second ICBM inside the cooldown", #m.strikes == 1)
	s, m, w = war(true)
	w.enemyMax, w.enemyStr = 50, 50
	DICE = { 0.0001, 0.99, 0.99, 0.99 }
	A.Retal(s, "China", w, {})
	check("weak enemy (under 60) fires no ICBM", #m.strikes == 0 or m.strikes[1].k ~= "icbm")
	s, m = leader()
	m.units.air = 50
	m.wpn.icbm = 1
	s.nlc = "ok"
	local cn
	for i, c in ipairs(Data.Cities) do
		if c.country == "China" then
			cn = i
			break
		end
	end
	m.wars.China = { since = clock, front = 50, enemyStr = 100, enemyMax = 100, terrain = "plains", weariness = 0, battles = {}, pcd = 0 }
	A.Act(s, "fire", "icbm", cn)
	check("firing an ICBM marks the war (w.ic)", m.wars.China and m.wars.China.ic == true)
	-- intercepted strikes never reach the player; one failing landing doesn't drop the next
	HITS = {}
	local s7, m7 = leader()
	local myc
	for i, c in ipairs(Data.Cities) do
		if c.country == s7.pol.c then
			myc = i
			break
		end
	end
	m7.inc = { { n = "China", k = "msl", city = myc, t = clock, at = clock } }
	A.IncTick(s7, {}, clock, true)
	check("Iron Dome intercept (dev): Death.Hit not called", #HITS == 0 and #m7.strikes == 0)
	m7.inc = { { n = "China", k = "msl", city = myc, t = clock, at = clock }, { n = "China", k = "gas", city = myc, t = clock + 1, at = clock } }
	HITERR = true
	check("each landing pcall'd: second lands after the first errors", A.IncTick(s7, {}, clock, false) == 2 and #HITS == 1 and HITS[1][2] == "gas" and WARNS > 0, #HITS)
	DICE = {}
end

-- wave 14: phone Army "Strike without war" picker (web wmdPeaceOk 7661, Army app 8392)
do
	local s = { pol = { c = "Canada", r = 3, ctrl = { Mexico = true }, mil = { wars = { Brazil = {} }, occ = { Chile = {} } } } }
	check("peace: not own", A.PeaceOk(s, "Canada") == false)
	check("peace: not controlled", A.PeaceOk(s, "Mexico") == false)
	check("peace: not occupied", A.PeaceOk(s, "Chile") == false)
	check("peace: not at war (war list)", A.PeaceOk(s, "Brazil") == false)
	check("peace: foreign ok", A.PeaceOk(s, "France") == true)
	check("peace: unknown country", A.PeaceOk(s, "Atlantis") == false and A.PeaceOk(s, nil) == false)
	local l = A.PeaceList(s)
	local sorted, has = true, {}
	for i, n in ipairs(l) do
		has[n] = true
		if i > 1 and l[i - 1] > n then
			sorted = false
		end
	end
	check("peace list sorted, excludes own/ctrl/occ/war", sorted and has.France and not has.Canada and not has.Mexico and not has.Chile and not has.Brazil)
	check("old save: list works", #A.PeaceList({}) > 10)
end
do -- web Army app unit row: upkeep × (1 − presFx upk) as Leader, reserve rate otherwise
	local s = leader()
	local U = A.C.units.inf
	check("unit upkeep, no tools", A.UnitUp(s, "inf") == U.up)
	Mods.Pres.Fx = function(_, k)
		return k == "upk" and 0.2 or 0
	end
	check("unit upkeep with presidential tools", math.abs(A.UnitUp(s, "inf") - U.up * 0.8) < 1e-9)
	Mods.Pres.Fx = nil
	s.pol.r = 1
	check("reserve unit upkeep", math.abs(A.UnitUp(s, "inf") - U.up * A.C.reserveUp) < 1e-9)
	check("unknown unit", A.UnitUp(s, "zzz") == 0)
end
print(("army: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_army failed")
end

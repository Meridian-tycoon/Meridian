-- Stub tests for the Roblox completeness wave 5 rules:
--   Death.lua: web bunkPlayer 7791 (fatal nuke/H-bomb/ICBM -> s.dead, cash loss, wounds, bunker cover, Iron Dome for the dev), showGameOver
--     text 7722, rvTick revive 6234, startNewGame only while dead (keeps money in flight);
--   Army.lua: wpnFire sure check 7664, peacetime strikes (wmdPeaceOk 7661, msl sanction and -2 approval), nukeCap win, own strike hits you;
--   Online.lua: dev revive through the Send Money inbox (rv = 1, no cash).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wave5.luau -a "$(cat roblox/src/shared/Death.lua)" "$(cat roblox/src/shared/Deep.lua)" "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Online.lua)" "$(cat roblox/src/shared/Pres.lua)" "$(cat roblox/src/shared/Office.lua)"
local deathSrc, deepSrc, armySrc, onSrc, presSrc, offSrc = ...
for i, v in ipairs({ deathSrc, deepSrc, armySrc, onSrc, presSrc, offSrc }) do
	assert(type(v) == "string" and #v > 1000, "pass the module sources as arguments (see header), missing #" .. i)
end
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
local EVAC = false
local Mods = {
	GameData = Data,
	WorldExtras = {},
	Travel = { Evac = function() return EVAC end },
	Intel = { NLCK = {}, NlcNeed = function() return nil end },
	Council = { NUKES = { nuke = true, hbomb = true, icbm = true }, On = function() return false end },
	War = { WlStrike = function() end },
	Office = { BLv = function() return 0 end },
	Civil = { Inj = function() return false end, Claim = function() end },
}
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, os = fakeOs, task = { spawn = function() end } }, { __index = getfenv(1) })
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
local Death = load(deathSrc, "Death")
local Deep = load(deepSrc, "Deep")
local A = load(armySrc, "Army")

local home, ci, foe, fci
for i, c in ipairs(Data.Cities) do
	if not home then
		home, ci = c.country, i
	elseif c.country ~= home and not foe then
		foe, fci = c.country, i
	end
end
local function player(extra)
	local s = { cash = 1000, need = { h = 80, f = 100, m = 100 }, loc = { city = ci }, log = {} }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end

-- 1. bunkPlayer: not present -> nothing
do
	local s, log = player({ loc = { city = fci } }), {}
	local r = Death.Hit(s, "icbm", ci, "X", false, false, log)
	check("not here: untouched", r.here == 0 and s.dead == nil and s.cash == 1000 and #log == 0)
	s.loc.city = ci
	s.trip = { to = 1 }
	r = Death.Hit(s, "icbm", ci, "X", false, false, log)
	check("on a trip: not present", r.here == 0 and s.dead == nil)
end
-- 2. fatal weapons kill outside a bunker, cash lost per BUNKCFG.cashLoss
for k, loss in pairs({ nuke = 0.5, hbomb = 0.75, icbm = 1 }) do
	local s, log = player(), {}
	force(0.99)
	local r = Death.Hit(s, k, ci, foe, false, false, log)
	check(k .. " kills", r.dead == 1 and type(s.dead) == "table" and s.dead.k == k and s.dead.city == ci and s.dead.by == foe and s.dead.foe == true)
	check(k .. " cash loss", s.cash == 1000 - math.floor(1000 * loss), s.cash)
	check(k .. " text", Death.Text(s):find(foe, 1, true) ~= nil)
end
-- 3. non-fatal: wounded, hunger to 10, cash loss
do
	local s, log = player(), {}
	Death.Hit(s, "gas", ci, foe, false, false, log)
	check("gas wounds, no death", s.dead == nil and s.need.h == 10 and s.cash == 800, s.cash)
	check("wound line", log[1]:find("badly wounded", 1, true) ~= nil)
	local s2 = player()
	Death.Hit(s2, "emp", ci, foe, false, false, {})
	check("emp 30% loss", s2.cash == 700)
end
-- 4. bunker: survive by the roll; fail = no cash loss (cover), but a nuke still kills
do
	local s, log = player({ bunk = { lv = 2, city = ci, inb = true } }), {}
	force(0.5)
	local r = Death.Hit(s, "nuke", ci, foe, false, false, log)
	check("Lv2 bunker 70% vs nuke: survived at 0.5", r.alive == 1 and s.dead == nil and s.cash == 1000 and log[1]:find("cash is safe", 1, true))
	force(0.8)
	r = Death.Hit(s, "nuke", ci, foe, false, false, {})
	check("bunker failed: killed, cash kept (cover)", r.dead == 1 and s.cash == 1000)
	local s3 = player({ bunk = { lv = 4, city = ci, inb = true } })
	force(0.999)
	Death.Hit(s3, "icbm", ci, foe, false, false, {})
	check("Doomsday vault always holds", s3.dead == nil)
	local s4 = player({ bunk = { lv = 2, city = ci, inb = true } })
	force(0.1)
	Death.Hit(s4, "icbm", ci, foe, false, false, {})
	check("Lv2 bunker 0% vs ICBM", s4.dead ~= nil)
end
-- 5. Iron Dome: dev, not mine, dome on (default) -> shielded; dome off or own strike -> hit
do
	local s = player()
	local r = Death.Hit(s, "icbm", ci, foe, false, true, {})
	check("dev with dome: shielded", r.dome == 1 and s.dead == nil and s.cash == 1000)
	s.dome = 0
	force(0.9)
	Death.Hit(s, "icbm", ci, foe, false, true, {})
	check("dev with dome off: killed (web)", s.dead ~= nil)
	local s2 = player()
	Death.Hit(s2, "nuke", ci, home, true, true, {})
	check("dev's own nuke: no dome", s2.dead ~= nil and s2.dead.foe == false)
end
-- 6. Air One evac skips everything
do
	EVAC = true
	local s = player()
	local r = Death.Hit(s, "icbm", ci, foe, false, false, {})
	EVAC = false
	check("evacuated", r.evac == 1 and s.dead == nil and s.cash == 1000)
end
-- 7. revive / new game
do
	local s = player({ dead = { city = ci, name = "X", country = home, by = foe, t = 1, k = "icbm", foe = true }, need = { h = 5, f = 1, m = 1 }, biz = { 1 }, xfo = { a = 1 }, xfd = { b = 2 } })
	check("allow only death while dead", Death.Allow("death") and not Death.Allow("build") and not Death.Allow("xfer"))
	local log = {}
	check("revive", Death.Revive(s, log) and s.dead == nil and s.need.h == 50 and #s.biz == 1 and log[1]:find("back to life", 1, true))
	check("revive alive: no-op", not Death.Revive(s, {}))
	local ok = Death.NewGame(s, { cash = 5 })
	check("no new game while alive", not ok and #s.biz == 1)
	s.dead = { name = "X", k = "nuke", by = "" }
	ok = Death.NewGame(s, { cash = 5, biz = {} }, 99)
	check("new game wipes, keeps transfers", ok and s.cash == 5 and #s.biz == 0 and s.dead == nil and s.xfo.a == 1 and s.xfd.b == 2 and s.offT == 99)
end
-- 8. Deep.Tick routes a foe strike on your city through Death.Hit
do
	local s = player({ pol = { mil = { strikes = { { city = ci, k = "icbm", t = clock, foe = true, from = foe } } } } })
	force(0.9)
	local log = {}
	Deep.Tick(s, log, { now = clock, dev = false })
	check("Deep.Tick: ICBM on your city kills", s.dead ~= nil and s.dead.by == foe, log[1])
	local s2 = player({ aim = { h = { { city = ci, t = clock, att = foe } } } })
	Deep.Tick(s2, {}, { now = clock, dev = false })
	check("AI missile wounds", s2.dead == nil and s2.need.h == 10 and s2.cash == 900)
end
-- 9. Army fire: sure check, peacetime strike, own strike hits you
do
	local s = player({ cash = 1e12, pol = { r = 3, c = home, ctrl = {}, appr = 60 } })
	local m = A.M(s)
	m.wpn.icbm, m.wpn.msl = 2, 3
	local ok, msg = A.Act(s, "fire", "icbm", fci, nil, true, false)
	check("peacetime ICBM allowed (not here)", ok, msg)
	check("no war started", m.wars[foe] == nil)
	ok, msg = A.Act(s, "fire", "msl", ci, nil, true, false)
	check("own country refused", not ok and msg:find("not at war", 1, true), msg)
	ok, msg = A.Act(s, "fire", "icbm", ci, nil, true, false)
	check("ICBM on the city you stand in: sure first (web order)", not ok and msg:find("would kill you", 1, true), msg)
	local a0 = s.pol.appr
	ok = A.Act(s, "fire", "msl", fci, nil, true, false)
	check("peacetime missile: sanction and -2 approval (+W.appr)", ok and s.pol.appr == a0 - 2 + A.W.msl.appr and (m.sanc.f or 0) > 0, s.pol.appr)
	s.loc.city = fci
	ok, msg = A.Act(s, "fire", "icbm", fci, nil, true, false)
	check("standing in the target: needs sure", not ok and msg:find("would kill you", 1, true), msg)
	force(0.9, 0.9, 0.9, 0.9, 0.9)
	ok, msg = A.Act(s, "fire", "icbm", fci, 1, true, false)
	check("sure: fires and kills you", ok and s.dead ~= nil and s.dead.foe == false and Death.Text(s):find("your orders", 1, true), msg)
end
-- 10. nukeCap wins the war
do
	local s = player({ cash = 1e12, pol = { r = 3, c = home, ctrl = {}, appr = 60 }, loc = { city = ci } })
	local m = A.M(s)
	m.wpn.icbm = 1
	local e = A.Enemy(foe)
	m.wars[foe] = { since = clock, front = 90, enemyStr = e, enemyMax = e, terrain = 1, weariness = 0, battles = {}, pcd = 0 }
	local ok, msg = A.Act(s, "fire", "icbm", fci, nil, true, false)
	check("ICBM to nukeCap wins", ok and m.wars[foe] == nil, msg)
end
-- 11. dev revive through the Send Money inbox (O.Grant "revive" -> O.Sweep -> Death.Revive), no cash moves
do
	local O = load(onSrc, "Online")
	local boxes = {}
	local st = {
		qget = function(uid) return true, boxes[uid] end,
		qupdate = function(uid, fn)
			local r = fn(boxes[uid])
			if r ~= nil then boxes[uid] = r end
			return true
		end,
	}
	local DEV, P = 111, 222
	local devS = { cash = 50 }
	local n = 0
	local dctx = { uid = DEV, dev = true, now = clock, id = function() n += 1 return "g" .. n end, save = function() return true end }
	local ok, msg = O.Grant(devS, dctx, st, P, "Pat", "revive", "")
	check("revive sent", ok and devS.cash == 50 and boxes[P] and boxes[P].q[1].rv == 1 and boxes[P].q[1].v == 0, msg)
	local ps = { cash = 7, dead = { name = "Lagos", k = "icbm" }, need = { h = 0 } }
	local pctx = { uid = P, now = clock, devUid = function(u) return u == DEV end, save = function() return true end }
	local log = O.Sweep(ps, pctx, st)
	check("revived by the sweep, no cash", ps.dead == nil and ps.cash == 7 and ps.need.h == 50 and log[1] and log[1]:find("Lagos", 1, true))
	check("entry claimed", #boxes[P].q == 0)
	-- a forged revive from a non-dev does nothing
	ps.dead = { name = "Lagos", k = "icbm" }
	boxes[P].q = { { id = "f1", f = 999, to = P, v = 0, rv = 1, g = 1 } }
	O.Sweep(ps, pctx, st)
	check("non-dev revive ignored", ps.dead ~= nil and ps.cash == 7)
	ok = O.Grant({ cash = 1 }, { uid = 5, dev = false }, st, P, "Pat", "revive", "")
	check("only the dev can send", not ok)
end
-- 12. presidential office tools (PRES_FX / presFx / presBuy) and their effects; missions; loyalty drift
do
	local SC = setmetatable({}, { __index = function() return 1 end })
	local govs = {}
	Mods.Gov = { SCALE = SC, G = function(_, n) govs[n] = govs[n] or { laws = {}, appr = 50 } return govs[n] end, CanLead = function() return true end, LAWS = { tax = { v = { "a", "b", "c", "d", "e" } } } }
	Mods.Diplomacy = { S = function(s) s.dip = s.dip or { gdp = {} } return s.dip end }
	local Off = load(offSrc, "Office")
	local P = load(presSrc, "Pres")
	local L = #Off.O
	local s = player({ cash = 1e9, pol = { r = L, c = home, appr = 50, ctrl = {} } })
	check("no tools: fx 0", P.Fx(s, "cd") == 0)
	local ok = P.Buy(s, "briefing")
	check("buy briefing", ok and s.cash == 1e9 - 2.4e6 and P.Fx(s, "cd") == 0.04)
	check("bought once", not P.Buy(s, "briefing"))
	P.Buy(s, "hotline")
	P.Buy(s, "ledger")
	P.Buy(s, "budgetseal")
	check("cd 10%", math.abs(P.Fx(s, "cd") - 0.10) < 1e-9)
	check("cost 8%", math.abs(P.Fx(s, "cost") - 0.08) < 1e-9)
	s.pol.r = 1
	check("only while Leader", P.Fx(s, "cd") == 0)
	check("not Leader: can't buy", not P.Buy(s, "pollster"))
	s.pol.r = L
	P.Buy(s, "intel")
	check("intel tool founds the agency", s.intel and s.intel.on == true and P.Owns(s, "intel"))
	local s2 = player({ intel = { on = true }, pol = { r = L, c = home, appr = 50 } })
	check("agency founded earlier counts as the tool", P.Owns(s2, "intel") and not P.Buy(s2, "intel"))
	local g0, c0 = Off.PRq({ r = L, c = home, appr = 50 })
	local g1, c1 = Off.PRq({ r = L, c = home, appr = 50 }, s)
	check("PR cost −8% with tools", math.abs(c1 - c0 * 0.92) <= 1, c1)
	check("PR gain unchanged without pollster", g1 == g0)
	P.Buy(s, "pollster")
	local g2 = Off.PRq({ r = L, c = home, appr = 50 }, s)
	check("PR gain +7%", math.abs(g2 - g0 * 1.07) < 1e-9, g2)
	Mods.Pres = P
	local s3 = player({ cash = 1e12, pol = { r = L, c = home, appr = 50, ctrl = {} } })
	local m3 = A.M(s3)
	m3.units.inf = 1000
	local u0, a0 = A.Upkeep(s3), A.AnnexCost(s3, foe)
	s3.poff = { tools = { quarter = 1, logmap = 1, ledger = 1 } }
	check("upkeep −10%", math.abs(A.Upkeep(s3) - u0 * 0.9) < 1e-6, A.Upkeep(s3) .. " vs " .. u0)
	check("annex cost −5%", math.abs(A.AnnexCost(s3, foe) - a0 * 0.95) <= 1)
	local s4 = player({ pol = { r = L, c = home, appr = 50, ctrl = { [foe] = { loy = 50 } } } })
	force(0.5, 0.5)
	Off.Hour(s4, {})
	check("loyalty −0.4/h as Leader", math.abs(s4.pol.ctrl[foe].loy - 49.6) < 1e-9, s4.pol.ctrl[foe].loy)
	s4.pol.appr = 30
	s4.pol.ctrl[foe].loy = 10
	force(0.1)
	Off.Hour(s4, {})
	check("under 12 with 25% odds: broke away", s4.pol.ctrl[foe] == nil)
	local s5 = player({ pol = { r = -1, c = home, ctrl = { [foe] = { loy = 50 } } } })
	force(0.9)
	Off.Hour(s5, {})
	check("out of office: −1.9/h", math.abs(s5.pol.ctrl[foe].loy - 48.1) < 1e-9, s5.pol.ctrl[foe].loy)
	s5.poff = { tools = { giftcase = 1 } }
	check("gift cabinet only counts as Leader", P.Fx(s5, "loy") == 0)
	local s6 = player({ cash = 1e12, pol = { r = L, c = home, appr = 50, ctrl = {} } })
	local m6 = A.M(s6)
	m6.units.inf = 5000
	local e = A.Enemy(foe)
	m6.wars[foe] = { since = clock, front = 40, enemyStr = e, enemyMax = e, terrain = 1, weariness = 0, battles = {}, pcd = 0 }
	local okm, msg = A.Act(s6, "mis", "recon", foe)
	check("missions locked without milint", not okm and msg:find("Military Intelligence", 1, true), msg)
	s6.poff = { tools = { milint = 1 } }
	local cash0 = s6.cash
	okm, msg = A.MisRun(s6, "recon", foe, function() return 0 end)
	check("recon success +3 front", okm and m6.wars[foe].front == 43 and s6.cash == cash0 - A.MisCost("recon", foe), msg)
	okm, msg = A.MisRun(s6, "recon", foe, function() return 0 end)
	check("recon cooldown 3 min", not okm and msg:find("ready in", 1, true), msg)
	okm = A.MisRun(s6, "sab", foe, function() return 0 end)
	check("sabotage −12% max strength", okm and m6.wars[foe].enemyStr == e - math.floor(e * 0.12 + 0.5))
	local inf0 = m6.units.inf
	okm, msg = A.MisRun(s6, "air", foe, function() return 0.999 end)
	check("failed airstrike: troops and approval lost", okm and m6.units.inf < inf0 and s6.pol.appr == 49 and msg:find("failed", 1, true), msg)
	check("odds clamp", A.MisOdds(s6, "recon", foe) <= 0.95 and A.MisOdds(s6, "air", foe) >= 0.1)
end
print(("%d passed, %d failed"):format(pass, fail))

-- Stub tests for the surprise invasion of the country you govern (web DIPCFG 4833, dipInvade 5510, dipFall 5513, dipInvDay 5516,
-- dipRally 5531, presEo/presDay fort 10116/10133, polFall 7235) and the living-war collapse of the side you govern (War.WlDay).
-- Diplomacy.lua, War.lua, Army.lua, Pres.lua and Office.lua read `script.Parent` at load and the luau CLI sandboxes required modules,
-- so their sources are passed in as arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_invasion.luau -a "$(cat roblox/src/shared/Diplomacy.lua)" "$(cat roblox/src/shared/War.lua)" "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Pres.lua)" "$(cat roblox/src/shared/Office.lua)"
local dipSrc, warSrc, armySrc, presSrc, offSrc = ...
assert(type(dipSrc) == "string" and type(warSrc) == "string" and type(armySrc) == "string" and type(presSrc) == "string" and type(offSrc) == "string" and #offSrc > 1000, "pass Diplomacy, War, Army, Pres and Office sources (see header)")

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
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local DICE = { v = 0.99 }
local fakeMath = setmetatable({
	random = function(a, b)
		if a ~= nil then
			return b or a
		end
		return DICE.v
	end,
}, { __index = math })
local govs = {}
local Mods = {
	GameData = Data,
	Intel = { NLCK = {}, NlcNeed = function() return nil end, Foil = function() return false end },
	Council = { Arms = function() return 1 end, NUKES = {}, On = function() return false end },
	Deep = {},
	Gov = {
		G = function(_, n)
			govs[n] = govs[n] or { appr = 50, laws = {} }
			return govs[n]
		end,
	},
}
local Shared = { WaitForChild = function(_, n) return n end }
local warnings = {}
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath, warn = function(...) table.insert(warnings, table.concat({ tostring((...)) }, " ")) end }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
Mods.Office = load(offSrc, "Office")
Mods.Army = load(armySrc, "Army")
Mods.War = load(warSrc, "War")
Mods.Diplomacy = load(dipSrc, "Diplomacy")
Mods.Pres = load(presSrc, "Pres")
local D, War, A, Pres, Off = Mods.Diplomacy, Mods.War, Mods.Army, Mods.Pres, Mods.Office
check("D.INV config (web DIPCFG)", D.INV and D.INV.levy == 0.05 and D.INV.warn == 3 and D.INV.start == 30 and D.INV.fortMax == 40 and D.INV.rally == 20 and D.INV.stall == 40 and D.INV.truce == 25 and D.INV.repelAppr == 8)

local ME, BY = "Canada", "Mexico"
local function setup(r, cash)
	local s = { cash = cash or 1e9, pol = { r = r or 3, c = ME, appr = 50, ctrl = {} }, pres = {}, wars = {} }
	local w = { id = 7, a = BY, b = ME, l = 3 }
	s.wars[1] = w
	local d = D.S(s)
	d.ruler, d.rsince, d.ccd = {}, {}, 0
	return s, w, d
end
local function day(s, d, n)
	for _ = 1, n or 1 do
		d.day += 1
		D.InvDay(s, d, {})
	end
end

-- ---------- invade, warning, rally, fortification ----------
do
	local s, w, d = setup(1)
	check("Invade starts", D.Invade(s, w, BY, {}) == true and d.inv and d.inv.stage == 1 and d.inv.n == ME and d.inv.by == BY and w.inv == 1)
	check("Invade twice refused", D.Invade(s, w, BY, {}) == false)
	local c0 = s.cash
	local ok, msg = Pres.Act(s, "rally", nil, nil, false)
	local cost = math.floor(War.Cost(w) * 0.5 + 0.5)
	check("rally by a Councillor works (web dipRally has no Leader check)", ok and msg == "Defences strengthened before the attack", msg)
	check("rally costs half a talks fund", c0 - s.cash == cost, c0 - s.cash)
	check("rally +10 fort", d.inv.fort == 10, d.inv.fort)
	ok, msg = D.Rally(s)
	check("rally once a day", not ok and msg == "Defences already rallied today" and d.inv.fort == 10, msg)
	for _ = 1, 6 do
		d.inv.rcd = 0
		D.Rally(s)
	end
	check("fort capped at 40", d.inv.fort == 40, d.inv.fort)
	local poor = setup(1, 10)
	D.Invade(poor, poor.wars[1], BY, {})
	ok = D.Rally(poor)
	check("rally needs the cash", not ok and poor.cash == 10)
	day(s, d, 2)
	check("still a warning on day 2", d.inv.stage == 1)
	day(s, d, 1)
	check("attack on day 3: stage 2, war level 4", d.inv.stage == 2 and w.l == 4, d.inv.stage)
	check("fortified start: prog = max(5, 30 - 40)", d.inv.prog == 5, d.inv.prog)
	d.inv.rcd = 0
	d.inv.prog = 30
	ok, msg = D.Rally(s)
	check("rally in stage 2 pushes the front back 20", ok and d.inv.prog == 10, d.inv.prog)
	d.inv.rcd, d.inv.prog = 0, 15
	D.Rally(s)
	check("rally never below 1", d.inv.prog == 1, d.inv.prog)
end

-- ---------- Pres orders and budget fortify the invasion ----------
do
	local s, w, d = setup(3)
	D.Invade(s, w, BY, {})
	local ok = Pres.Act(s, "sign", "mar", nil, false)
	check("martial law +20 fort", ok and d.inv.fort == 20, d.inv.fort)
	s.pres.bud = { def = 70, hea = 10, inf = 10, intl = 10 }
	for _ = 1, 20 do
		Pres.Day(s, {})
	end
	check("defence budget fort capped at fortMax + 40", d.inv.fort == 80, d.inv.fort)
	check("Pres.Fort reads the invasion", Pres.Fort(s) == 80, Pres.Fort(s))
end

-- ---------- the country falls: levy once, office lost ----------
do
	local realEnemy = A.Enemy
	A.Enemy = function(n)
		return n == BY and 1e6 or 10
	end
	local s, w, d = setup(3, 1e9)
	s.pol.ctrl = { France = { loy = 90 } }
	D.Invade(s, w, BY, {})
	d.inv.stage, d.inv.sd, d.inv.prog = 2, d.day, 99
	day(s, d, 1)
	check("fall: invasion cleared", d.inv == nil)
	check("fall: levy 5% of cash", s.cash == 1e9 - 5e7, s.cash)
	check("fall: office lost", s.pol.r == -1 and s.pol.cd > clock)
	check("fall: Leader's controlled countries drop to loyalty 40", s.pol.ctrl.France.loy == 40)
	check("fall: the invader rules your country", d.ruler[ME] == BY)
	local c1 = s.cash
	day(s, d, 3)
	D.Fall(s, BY, {})
	check("fall applied once (no second levy)", s.cash == c1, s.cash)
	-- negative cash: no levy
	local s2, w2, d2 = setup(1, -5e6)
	D.Invade(s2, w2, BY, {})
	d2.inv.stage, d2.inv.sd, d2.inv.prog = 2, d2.day, 100
	day(s2, d2, 1)
	check("fall with debt: no levy", s2.cash == -5e6 and s2.pol.r == -1, s2.cash)
	-- dev account keeps office but still pays the levy (web: only polFall is immune); can't be invaded again while ruled
	local s3, w3, d3 = setup(3, 1e9)
	s3.devp = true
	D.Invade(s3, w3, BY, {})
	d3.inv.stage, d3.inv.sd, d3.inv.prog = 2, d3.day, 100
	day(s3, d3, 1)
	check("dev: keeps office", s3.pol.r == 3)
	check("dev: levy paid", s3.cash == 1e9 - 5e7, s3.cash)
	table.insert(s3.wars, { id = 9, a = BY, b = ME, l = 4, t4 = 10 })
	DICE.v = 0
	D.Day(s3, {})
	DICE.v = 0.99
	check("dev: a ruled country isn't invaded again", d3.inv == nil and s3.cash == 1e9 - 5e7, d3.inv and d3.inv.by)
	A.Enemy = realEnemy
end

-- ---------- repel and stall ----------
do
	local s, w, d = setup(3, 1e12)
	local m = A.M(s)
	m.units.inf, m.units.arm, m.units.air = 5000, 2000, 1000
	D.Invade(s, w, BY, {})
	d.inv.stage, d.inv.sd, d.inv.prog = 2, d.day, 3
	local inf0 = m.units.inf
	day(s, d, 1)
	check("strong army: front pushed back", d.inv == nil or d.inv.prog < 3)
	for _ = 1, 10 do
		if d.inv then
			day(s, d, 1)
		end
	end
	check("repelled: invasion over, war down to 2", d.inv == nil and w.l == 2 and w.inv == nil, w.l)
	check("repelled: approval +8", s.pol.appr == 58, s.pol.appr)
	check("repelled: 25-day truce", (d.pcd[BY < ME and BY .. "|" .. ME or ME .. "|" .. BY] or 0) == d.day + 25)
	check("fighting costs troops (milKill 1%)", m.units.inf < inf0, m.units.inf)
	-- stall after 40 days
	local s2, w2, d2 = setup(3, 1e12)
	D.Invade(s2, w2, BY, {})
	w2.tr = { a = 1, b = 1 }
	d2.day = 100
	d2.inv.stage, d2.inv.sd, d2.inv.prog = 2, d2.day - 40, 50
	local m2 = A.M(s2)
	m2.units.inf = 0
	day(s2, d2, 1)
	check("stall: falls back to border clashes", d2.inv == nil and w2.l == 3 and w2.inv == nil and w2.tr == nil, tostring(d2.inv and d2.inv.prog) .. " " .. tostring(w2.tr))
	-- you left office: invasion called off quietly
	local s3, w3, d3 = setup(3)
	D.Invade(s3, w3, BY, {})
	s3.pol.r = -1
	day(s3, d3, 1)
	check("left office: invasion dropped", d3.inv == nil and w3.inv == nil)
	-- the war calmed below 3: called off with a truce
	local s4, w4, d4 = setup(3)
	D.Invade(s4, w4, BY, {})
	w4.l = 2
	day(s4, d4, 1)
	check("war below 3: called off", d4.inv == nil and w4.inv == nil)
	-- old saves: junk inv cleared
	local s5 = { dip = { inv = "x" } }
	D.S(s5)
	check("old save junk inv cleared", s5.dip.inv == nil)
end

-- ---------- War.Hour leaves an invasion front's level alone ----------
do
	local s, w, d = setup(3)
	D.Invade(s, w, BY, {})
	w.l = 4
	DICE.v = 0.999
	local realDay, realSup = D.Day, War.SupDay
	D.Day, War.SupDay = function() end, function() end
	for _ = 1, 30 do
		War.Hour(s, {})
	end
	D.Day, War.SupDay = realDay, realSup
	DICE.v = 0.99
	check("War.Hour: invasion front keeps its level", w.l == 4, w.l)
end

-- ---------- Diplomacy.Day: a rival at clashes may invade (rivInvP) ----------
do
	local s, w, d = setup(3)
	DICE.v = 0.01
	D.Day(s, {})
	DICE.v = 0.99
	check("rival at clashes invades (web rivInvP)", d.inv and d.inv.by == BY and w.inv == 1 and d.ccd == d.day + 8, d.inv)
	local s2, w2, d2 = setup(3)
	d2.ccd = d2.day + 5
	DICE.v = 0.01
	D.Day(s2, {})
	DICE.v = 0.99
	check("no invasion during the conquest cooldown", d2.inv == nil)
end

-- ---------- War.WlDay: the collapse of the side you govern ----------
do
	local s, w, d = setup(3)
	w.tr, w.t0, w.fp, w.pu, w.cc, w.ev, w.at = { a = 1e7, b = 1 }, { a = 1e7, b = 1 }, 50, "a", {}, {}, {}
	local got = {}
	local H = {
		say = function() end,
		rel = function() return true end,
		conquer = function(_, a, b) got.conq = { a, b } end,
		invade = function(_, by) got.inv = by; return true end,
		invading = function() return false end,
	}
	War.WlDay(s, d, H, function() return 0.5 end)
	check("collapse of your side: no instant conquest", got.conq == nil)
	check("collapse of your side: the winner invades", got.inv == BY, got.inv)
	-- while another invasion runs, a collapsed front holds still: no battle, no army bleed
	local m = A.M(s)
	m.units.inf = 1
	w.tr = { a = 1e7, b = 0 }
	got = {}
	H.invading = function() return true end
	local tr0 = w.tr.a
	for _ = 1, 10 do
		War.WlDay(s, d, H, function() return 0.5 end)
	end
	check("frozen front: army not bled", m.units.inf == 1, m.units.inf)
	check("frozen front: no battle", w.tr.a == tr0 and got.inv == nil and got.conq == nil)
end

-- ---------- occupation income cut (web dipMult 4851, DIPCFG.occMult .92) ----------
do
	local s, _, d = setup(1)
	local cBy, cMe
	for _, c in ipairs(Data.Cities) do
		cBy = cBy or (c.country == BY and c)
		cMe = cMe or (c.country == ME and c)
	end
	check("OccMult 1 when not ruled", D.OccMult(s, cMe) == 1)
	d.ruler[ME] = BY
	check("OccMult .92 in an AI-ruled country", D.OccMult(s, cMe) == 0.92)
	check("OccMult 1 in the ruler's own country", D.OccMult(s, cBy) == 1)
	check("OccMult with no dip state", D.OccMult({}, cMe) == 1)
	s.wars = {}
	check("War.Mult carries the cut", math.abs(War.Mult(s, cMe) - 0.92 * War.Mult(s, cBy)) < 1e-9, War.Mult(s, cMe))
end

print(("invasion: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

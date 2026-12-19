-- Stub tests for government transport, live part (wave 18): web evStart / evLand / evTick (Travel.EvStart, Travel.Evac with a
-- flight from the alert, Travel.EvFly), the alert rule (GovMove.Alert / Tick marks s.a1.al: no automatic evacuation after the
-- alert), shared records (web evPub / g1Pub: GovMove.Rec / Key / Valid / Step write budget) and the tension lines (web drawTens).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_govmove.luau -a "$(cat roblox/src/shared/Travel.lua)" "$(cat roblox/src/shared/GovMove.lua)"
local tsrc, gsrc = ...
assert(type(tsrc) == "string" and type(gsrc) == "string", "pass Travel.lua and GovMove.lua sources (see header)")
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
local fakeOs = setmetatable({ time = function(t) return t and os.time(t) or clock end }, { __index = os })
local Stubs = { GameData = Data, Civil = { Unh = function() return false end }, Rigs = { IsSea = function() return false end } }
local Shared = { WaitForChild = function(_, n) return n end }
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
	env.require = function(n)
		assert(Stubs[n] ~= nil, "unstubbed " .. tostring(n))
		return Stubs[n]
	end
	local f = assert(loadstring(src, "=" .. name))
	setfenv(f, env)
	return f()
end
local T = load(tsrc, "Travel")
Stubs.Travel = T
local landed = 0
Stubs.Army = { IncTick = function() landed += 1 return 0 end, W = {} }
Stubs.WarFund = { Stage = function(v) return { 0, "Calm", "#3a9" } end }
local GM = load(gsrc, "GovMove")
local function idx(n)
	for i, c in ipairs(Data.Cities) do
		if c.name == n then
			return i
		end
	end
end
local NY = idx("New York")
local function gs(tier)
	local s = { cash = 1e9, loc = { city = NY }, pol = { r = 1, c = "USA", mil = { wars = {}, inc = {} } }, a1 = { own = true, tl = 1, ev = tier or 1 } }
	T.GovSt(s)
	return s
end
local function inc(s, k, at)
	local x = { n = "China", k = k or "icbm", city = NY, t = clock, at = at or clock + 180 }
	table.insert(s.pol.mil.inc, x)
	return x
end

-- alert
do
	local s = gs()
	check("no strike: no alert", GM.Alert(s, clock) == nil)
	local x = inc(s, "msl")
	check("a missile raises no evacuation alert", GM.Alert(s, clock) == nil)
	x.k = "icbm"
	check("an ICBM on your city: alert", GM.Alert(s, clock) == x)
	check("alert id = city:t (web evId)", GM.Id(x) == NY .. ":" .. clock)
	s.trip = { mode = "plane", from = NY, to = 2, dep = clock, arr = clock + 60 }
	check("travelling: no alert", GM.Alert(s, clock) == nil)
	s.trip = nil
	GM.Tick(s, {}, { now = clock })
	check("tick lands due strikes (Army.IncTick)", landed == 1)
	check("tick marks the alert (no automatic evacuation)", s.a1.al and s.a1.al.city == NY and s.a1.al.till == clock + 240)
	local log = {}
	check("alert keeps the strike id", s.a1.al.id == GM.Id(x))
	check("alert shown and ignored: Air One does not take you", not T.Evac(s, "icbm", NY, clock + 180, log, function() return 0 end, GM.Id(x)))
	check("alert ignored: no cooldown spent", s.a1.cd == 0)
	check("a different strike on the same city still gets the automatic evacuation (player safe)", T.Evac(s, "icbm", NY, clock + 180, log, function() return 0 end, NY .. ":" .. (clock + 5)) and s.a1.cd > 0)
end
-- evStart from the alert
do
	local s = gs(1)
	local x = inc(s)
	local safe = T.EvSafeN(s, NY, clock, 6)
	check("6 safe cities offered, nearest first", #safe == 6 and T.Km(NY, safe[1]) <= T.Km(NY, safe[6]))
	local ok, msg = GM.Act(s, { now = clock }, "go", "bad", safe[3])
	check("wrong strike id refused", not ok and s.a1.fl == nil, msg)
	ok, msg = GM.Act(s, { now = clock }, "go", GM.Id(x), safe[3])
	check("evacuate: flight to the picked city", ok and s.a1.fl and s.a1.fl.to == safe[3], msg)
	check("takeoff prep + clear 90 + 45 s; tier 1 is too slow for a 180 s ICBM? (135 s fits)", s.a1.fl.clr == clock + 135 and s.a1.fl.ok == 1)
	check("cooldown 10 game days", s.a1.cd == clock + 10 * 3600)
	ok = GM.Act(s, { now = clock }, "go", GM.Id(x), safe[2])
	check("no second flight", not ok)
	local s2 = gs(1)
	local x2 = inc(s2)
	ok = T.EvStart(s2, x2, 99999, clock)
	check("a city not on the list: nearest safe city", ok and s2.a1.fl.to == safe[1])
	local log = {}
	T.EvFly(s, log, clock + 100)
	check("not clear yet: still on the ground", s.trip == nil)
	T.EvFly(s, log, clock + 135, function() return 0.99 end)
	check("clear of the blast zone: Air One trip", s.trip and s.trip.a1 and s.trip.to == safe[3] and s.a1.fl.up == 1)
	check("record shared while flying (web evPub)", GM.Rec(s, clock + 140).k == "a1")
	-- landing before clear: progress roll
	local s3 = gs(1)
	local x3 = inc(s3, "nuke", clock + 120)
	T.EvStart(s3, x3, nil, clock)
	check("short warning flagged", s3.a1.fl.ok == 0)
	check("impact before clear, bad roll: caught", not T.Evac(s3, "nuke", NY, clock + 120, {}, function() return 0.99 end) and s3.a1.fl == nil)
	local s4 = gs(1)
	T.EvStart(s4, inc(s4, "nuke", clock + 120), nil, clock)
	check("impact before clear, good roll: out", T.Evac(s4, "nuke", NY, clock + 120, {}, function() return 0.1 end) and s4.trip and s4.trip.a1)
	local s5 = gs(0)
	check("no tier: refused", not T.EvStart(s5, inc(s5), nil, clock))
	local old = { cash = 1, a1 = { own = true, fl = "junk" } }
	T.GovSt(old)
	check("old / bad save: flight dropped", old.a1.fl == nil)
end
-- shared records and write budget
do
	local s = { trip = { mode = "g1", from = NY, to = 2, dep = clock, arr = clock + 600, esc = 40 } }
	local r = GM.Rec(s, clock)
	check("Ground One record (web g1Pub), escorts capped at 12", r and r.k == "g1" and r.j == 12 and r.a == clock + 600)
	check("valid", GM.Valid(r, clock) and not GM.Valid(r, clock + 600))
	check("plain trips are not shared", GM.Rec({ trip = { mode = "plane", from = NY, to = 2, dep = clock, arr = clock + 60 } }, clock) == nil)
	local st = {}
	check("first record written", GM.Step(st, 1, r, clock) == "set")
	check("same record: no write", GM.Step(st, 1, r, clock + 30) == nil)
	check("changed within 10 s: waits", GM.Step(st, 1, nil, clock + 5) == nil)
	check("changed after 10 s: removed", GM.Step(st, 1, nil, clock + 11) == "del")
	local n = 0
	for t = 0, 59 do
		if GM.Step(st, 2, { k = "g1", f = NY, t = 2, o = t, j = 0 }, clock + 100 + t) then
			n += 1
		end
	end
	check("at most 6 writes a minute per player even if it changes every second", n <= 6, n)
	check("bad remote record rejected", not GM.Valid({ k = "x", f = NY, t = 2, o = 1, a = clock + 9 }, clock) and not GM.Valid({ k = "g1", f = 0, t = 2, o = 1, a = clock + 9 }, clock))
end
-- tension lines (web drawTens)
do
	local s = { wf = { tens = { ["China|USA"] = { v = 40 }, ["Japan|Korea"] = { v = 0 }, ["France|UK"] = { v = 70 } } }, wars = { { a = "UK", b = "France", l = 2 } } }
	local L = GM.TensLines(s, 8)
	check("tension > 0 and no war: drawn", #L == 1 and L[1].a == "China" and L[1].b == "USA", #L)
	check("old save without wf: nothing", #GM.TensLines({}, 8) == 0)
end
print(("govmove: %d passed, %d failed"):format(pass, fail))

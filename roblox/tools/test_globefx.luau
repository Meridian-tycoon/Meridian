-- Stub tests for wave 13 client visuals (Shared/GlobeFx.lua; web drawStorms / lnFly / drawWarMarks / bunker pill).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_globefx.luau -a "$(cat roblox/src/shared/GlobeFx.lua)"
local src = ...
local V = {}
V.__index = V
local function v3(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, V) end
V.__add = function(a, b) return v3(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
V.__mul = function(a, k) return v3(a.X * k, a.Y * k, a.Z * k) end
V.__div = function(a, k) return v3(a.X / k, a.Y / k, a.Z / k) end
function V.Dot(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end
V.__index = function(t, k)
	if k == "Unit" then local m = math.sqrt(V.Dot(t, t)); return v3(t.X / m, t.Y / m, t.Z / m) end
	if k == "Magnitude" then return math.sqrt(V.Dot(t, t)) end
	return V[k]
end
local f = assert(loadstring(src, "=GlobeFx"))
setfenv(f, setmetatable({ Vector3 = { new = v3, one = v3(1, 1, 1) } }, { __index = getfenv(1) }))
local G = f()
local pass, fail = 0, 0
local function check(n, c) if c then pass += 1 else fail += 1; print("FAIL " .. n) end end
check("low gfx 1-3", G.Low(2) and not G.Low(0) and not G.Low(7))
local a, b = G.Unit(0, 0), G.Unit(0, 90)
check("arc starts on surface+0", math.abs(G.Arc(a, b, 0, 100).Magnitude - 100) < 1e-6)
check("arc raised mid-way", G.Arc(a, b, 0.5, 100).Magnitude > 105)
check("arc ends at target", math.abs(G.Arc(a, b, 1, 100):Dot(b) - 100) < 1e-6)
local Data = { Cities = { { name = "A", country = "X", size = 2, lat = 1, lon = 1 }, { name = "B", country = "X", size = 5, lat = 2, lon = 2 } } }
check("country city = biggest", G.CountryCity(Data, "X").name == "B")
check("unknown country nil", G.CountryCity(Data, "Q") == nil)
local seen = {}
local rows = { { id = "1", t = 100, c = 1, f = "X", i = 1 }, { id = "2", t = 10, c = 1, f = "X" }, { id = "3", t = 99, c = 2, f = "X" } }
local nf = G.NewFlights(rows, seen, 100, 0, 6)
check("recent only", #nf == 2 and nf[1].icpt and not nf[2].icpt)
check("seen once", #G.NewFlights(rows, seen, 100, 0, 6) == 0)
check("cap", #G.NewFlights({ { id = "9", t = 100, c = 1 } }, {}, 100, 6, 6) == 0)
local wm = G.WarMarks({ { a = "X", b = "Y", l = 3 }, { a = "X", b = "Z", l = 4 }, { a = "P", b = "Q", l = 2 } }, 12)
check("war marks lvl3+", wm.X == 4 and wm.Y == 3 and wm.Z == 4 and wm.P == nil)
check("war cap", (function() local n = 0 for _ in pairs(G.WarMarks({ { a = "X", b = "Y", l = 4 } }, 1)) do n += 1 end return n end)() == 1)
check("pill off", G.BunkPill({ bunk = { lv = 2 } }) == nil and G.BunkPill({}) == nil)
check("pill on", G.BunkPill({ bunk = { lv = 2, inb = true } }, true) == "🛡 In bunker · L2 · air defense on")
check("Stop safe", pcall(G.Stop))
-- wave 14: troop links / marches, fronts, tankers, launches, landmark night
do
	local s = { pol = { c = "X", mil = { agar = { Y = 5, Z = 0 } } }, wars = { { a = "P", b = "Q", al = { X = "b" }, l = 3, bt = { c = 2, s = "a" } } } }
	local L = G.TroopLinks(s)
	check("links: garrison + war side, empty garrison skipped", L["X>Y"] and L["X>Q"] and not L["X>Z"])
	check("links: old save", next(G.TroopLinks({})) == nil)
	local d = G.MarchDiff({ ["X>Y"] = true, ["X>W"] = true }, L)
	check("march out on new, home on dropped", #d == 2 and d[1][1] == "W" and d[1][2] == "X" and d[2][1] == "X" and d[2][2] == "Q")
	local f = G.Fronts(s, 3)
	check("front from pushing side to battle city", #f == 1 and f[1].from == "P" and f[1].c == 2)
	local memo = {}
	local rs = { rigs = { { id = 1, lat = 0, lon = 0, tk = { { id = 1, back = 300 } }, sh = { { tk = 1, to = 2, t = 100, arr = 200 } } } } }
	local t = G.Tankers(rs, 150, memo)
	check("tanker half way out", #t == 1 and math.abs(t[1].k - 0.5) < 1e-9 and not t[1].back)
	rs.rigs[1].sh = {}
	t = G.Tankers(rs, 250, memo)
	check("tanker coming back (memo after arrival)", #t == 1 and t[1].back and math.abs(t[1].k - 0.5) < 1e-9 and t[1].to == 2)
	check("tanker home: none", #G.Tankers(rs, 301, memo) == 0)
	local seen = {}
	local ls = { space = { log = { { t = 50, city = 2, ok = true }, { t = 5, city = 1, ok = false } } } }
	local n = G.NewLaunches(ls, 10, seen)
	check("launch since join once", #n == 1 and n[1].city == 2 and #G.NewLaunches(ls, 10, seen) == 0)
	check("night hours", G.IsNight(22) and G.IsNight(3) and not G.IsNight(12) and not G.IsNight(6))
	check("night colours", G.NightHex("C3C6CA") == "7d8186" and G.NightHex("123456") == nil)
end
do -- wave 15: strike scorches (web drawStrikes) and ICBM fallout zones
	local now = 1000
	local s = { pol = { mil = { strikes = { { city = 3, k = "msl", t = 900, till = 1100 }, { city = 4, k = "icbm", t = 990, till = 1990 }, { city = 5, k = "msl", t = 1, till = 999 }, { city = 6, k = "zap", t = 1, till = 2000 } } } }, unh = { ["4"] = 5000, ["9"] = 5000, ["10"] = 10 } }
	local sc = G.Scorches(s, now)
	check("scorch count (live, known weapons, fallout cities)", #sc == 3, #sc)
	check("scorch fade and size", sc[1].ci == 3 and math.abs(sc[1].fade - 0.5) < 1e-9 and math.abs(sc[1].deg - 6 * G.SCR.deg) < 1e-9 and not sc[1].unh)
	check("ICBM strike under fallout", sc[2].ci == 4 and sc[2].unh == true)
	check("fallout-only city", sc[3].ci == 9 and sc[3].unh == true and sc[3].fade == 1)
	check("scorch cap", #G.Scorches(s, now, 1) == 1)
	check("no save", #G.Scorches(nil, now) == 0)
	check("shuttle goes out and back", G.Shuttle(40, 0, 0) == 0 and G.Shuttle(40, 0, 10) == 0.5 and G.Shuttle(40, 0, 20) == 1 and G.Shuttle(40, 0, 30) == 0.5 and G.Shuttle(40, 3, 17) == 1)
	local D = { Cities = { { lat = 0, lon = 0 }, { lat = 10, lon = 10 }, { lat = 50, lon = 50 } } }
	check("rig hub nearest city", G.RigHub(D, { lat = 9, lon = 9 }, {}, 0) == 2)
	check("rig hub skips fallout", G.RigHub(D, { lat = 9, lon = 9 }, { unh = { ["2"] = 99 } }, 0) == 1)
	local la, lo = G.LatLon(G.Unit(37.5, -122.25))
	check("globe pick lat/lon round trip", math.abs(la - 37.5) < 1e-6 and math.abs(lo + 122.25) < 1e-6)
	check("snow above 48 degrees", G.WxKind(55) == "snow" and G.WxKind(-60) == "snow" and G.WxKind(40) == "rain" and G.WxKind(nil) == "rain")
end
do -- wave 15: interception rings (web m.icpt)
	local seen = {}
	local s = { pol = { mil = { icpt = { { city = 3, t = 1000, n = 1 }, { city = 4, t = 900, n = 2 }, { city = "x", t = 1000 } } } } }
	local a = G.NewIcpt(s, 1010, seen, 4, 30)
	check("icpt: new recent ring only", #a == 1 and a[1].ci == 3, #a)
	check("icpt: seen once", #G.NewIcpt(s, 1011, seen, 4, 30) == 0)
	check("icpt: old save without icpt", #G.NewIcpt({}, 1, {}, 4) == 0 and #G.NewIcpt({ pol = { mil = {} } }, 1, {}, 4) == 0)
	s.pol.mil.icpt = { { city = 1, t = 1000, n = 3 }, { city = 2, t = 1000, n = 4 }, { city = 5, t = 1000, n = 5 } }
	check("icpt: capped", #G.NewIcpt(s, 1001, {}, 2, 30) == 2)
end
do -- wave 15: God's Scythe orbit view (web scyWhere / scyPos / scyCtr)
	local Data = { Cities = { { country = "A", lat = 10, lon = 20, size = 1 }, { country = "A", lat = 30, lon = 40, size = 3 } } }
	check("scy: none", G.ScyAt(Data, {}, {}, 100) == nil)
	local p0 = G.ScyPos(0)
	check("scy: orbit starts at -180, equator", p0.lon == -180 and math.abs(p0.lat) < 1e-9)
	local p4 = G.ScyPos(G.SCY.per / 4)
	check("scy: quarter orbit at max lat", math.abs(p4.lat - 51.6) < 1e-9 and math.abs(p4.lon + 90) < 1e-9)
	local at, pk = G.ScyAt(Data, { scy = { on = true, till = 200 } }, nil, 100)
	check("scy: own Scythe in orbit", at and not pk)
	at, pk = G.ScyAt(Data, { scy = { on = true, till = 200, pk = "A" } }, nil, 100)
	check("scy: parked over size-weighted centre", pk and math.abs(at.lat - 25) < 1e-9 and math.abs(at.lon - 35) < 1e-9, at and at.lat)
	check("scy: expired own Scythe hidden", G.ScyAt(Data, { scy = { on = true, till = 50 } }, nil, 100) == nil)
	at, pk = G.ScyAt(Data, {}, { { u = 1, sy = 300, pk = "A", pt = 300 } }, 100)
	check("scy: directory Scythe parked", at and pk)
	at, pk = G.ScyAt(Data, {}, { { u = 1, sy = 300, pk = "A", pt = 50 } }, 100)
	check("scy: directory Scythe park expired, orbiting", at and not pk)
end
print(("%d passed, %d failed"):format(pass, fail))

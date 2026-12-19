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
print(("%d passed, %d failed"):format(pass, fail))

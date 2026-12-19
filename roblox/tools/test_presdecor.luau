-- Stub tests for presidential office decor (web PRES_ITEMS decor, presBuy, presAutoPlace, presSpotOk, ofInvSell) in Shared/PresDecor.lua.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_presdecor.luau -a "$(cat roblox/src/shared/PresDecor.lua)"
local src = ...
assert(type(src) == "string", "pass PresDecor.lua source")
local MD = require("../src/shared/MoreData")
local pass, fail = 0, 0
local function check(n, c, e)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (e ~= nil and (" :: " .. tostring(e)) or "")) end
end
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n) assert(n == "MoreData", n) return MD end
local f = assert(loadstring(src, "=PresDecor"))
setfenv(f, env)
local P = f()
local n = 0
for _ in pairs(P.IT) do n += 1 end
check("23 decor items from web PRES_ITEMS (tools excluded)", n == 23 and P.IT.briefing == nil, n)
local function lead(cash) return { cash = cash or 1e8, pol = { r = 3, c = "USA" } } end
local ctx = {}
do
	local s = { cash = 1e8, pol = { r = 1 } }
	check("not a Leader: no buying", not P.Act(s, ctx, "buy", "plant_s") and s.cash == 1e8)
	s = lead(1000)
	check("short of cash: refused", not P.Act(s, ctx, "buy", "plant_s") and s.cash == 1000)
	s = lead()
	local ok = P.Act(s, ctx, "buy", "plant_s")
	check("bought: paid once, auto-placed at the first spot", ok and s.cash == 1e8 - 25e3 and #s.poff.items == 1 and s.poff.items[1].x == -7.3 and s.poff.items[1].z == 5.1)
	for _ = 1, 4 do P.Act(s, ctx, "buy", "plant_s") end
	check("4 spots full: the 5th goes to storage", #s.poff.items == 4 and s.poff.inv.plant_s == 1)
	local ok2 = P.Act(s, ctx, "place", "plant_s", 0, 3)
	check("place where you stand", ok2 and #s.poff.items == 5 and s.poff.inv.plant_s == nil)
	P.Act(s, ctx, "store", 5)
	check("store back", #s.poff.items == 4 and s.poff.inv.plant_s == 1)
	check("on the desk: no room", not P.Act(s, ctx, "place", "plant_s", 0, -4.15) and s.poff.inv.plant_s == 1)
	local c0 = s.cash
	P.Act(s, ctx, "sell", "plant_s")
	check("sell from storage: 50%", s.cash == c0 + 12500 and s.poff.inv.plant_s == nil)
	check("sell again: nothing", not P.Act(s, ctx, "sell", "plant_s") and s.cash == c0 + 12500)
	P.Act(s, ctx, "buy", "paint_land")
	local pt = s.poff.items[#s.poff.items]
	check("painting on the wall spot", pt.type == "paint_land" and pt.x == -7.93 and pt.rot == 1)
	check("paintings do not turn", not P.Act(s, ctx, "rot", #s.poff.items))
	local mv = P.Act(s, ctx, "move", #s.poff.items, 0.5, 5.8)
	pt = s.poff.items[#s.poff.items]
	check("moved near the front wall: snaps to it", mv and pt.rot == 2 and math.abs(pt.z - (6 - 0.07)) < 1e-6, pt.z)
	check("rugs don't collide with floor items", P.SpotOk({ type = "rug_gold", x = -7.3 + 1.9, z = 5.1 - 1.2, rot = 0 }, s.poff.items))
	check("bad numbers refused", not P.Act(s, ctx, "place", "plant_s", 0 / 0, 0))
end
do
	local old = { poff = { tools = { milint = 1 } } }
	P.St(old)
	check("old save defaults", #old.poff.items == 0 and next(old.poff.inv) == nil and old.poff.tools.milint == 1)
	local bad = { poff = { items = { { type = "nope", x = 1, z = 1 }, "x" }, inv = { nope = 3, sofa = -1 } } }
	P.St(bad)
	check("junk entries dropped", #bad.poff.items == 0 and next(bad.poff.inv) == nil)
end
print(("presdecor: %d passed, %d failed"):format(pass, fail))

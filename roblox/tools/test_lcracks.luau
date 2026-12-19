-- Stub tests for Shared/LcRacks.lua (web lcLayout + buildRacks: rack layout drawn from logistics-center stock).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_lcracks.luau -a "$(cat roblox/src/shared/LcRacks.lua)"
local src = ...
assert(type(src) == "string", "pass LcRacks.lua")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or "")) end
end
local f = loadstring(src, "LcRacks")
setfenv(f, setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) if n == "GameData" then return Data end return {} end }, { __index = getfenv() }))
local R = f()
local tpu = function(g) return g == "steel" and 2 or 1 end
local L = { lv = 1, upg = {}, inv = { wheat = 450, steel = 50, bread = 0 } }
local lay = R.Layout(L, { "wheat", "steel", "bread" }, tpu)
check("wheat 450 t takes 3 bays (200 t each)", #lay.bays == 4 and lay.bays[1].g == "wheat" and lay.bays[3].f == 0.25, #lay.bays)
check("steel next free bay, half full", lay.bays[4].g == "steel" and lay.bays[4].bay == 3 and lay.bays[4].f == 0.5)
check("empty goods take no bay; items one per product", #lay.items == 2 and lay.items[2].bay == 3)
L.upg.rack = 2 -- +50%: 300 t a bay
lay = R.Layout(L, { "wheat", "steel" }, tpu)
check("high-bay racking makes bays bigger", #lay.bays == 3, #lay.bays)
L.inv.wheat = 1e6
lay = R.Layout(L, { "wheat", "steel" }, tpu)
check("never more bays than lv x 10", #lay.bays == 10 and lay.bays[10].g == "wheat")
check("kinds like web kindOf", R.Kind("fuel", tpu) == "drum" and R.Kind("wheat", tpu) == "bag" and R.Kind("steel", tpu) == "crate" and R.Kind("bread", tpu) == "carton")
check("tints like web tintOf", R.Tint("coal") == "3f3f46" and R.Tint("fuel") == "dc2626" and R.Tint("wheat") == "f5f0e1")
local bx = R.Boxes({ bays = { { g = "bread", row = 0, bay = 0, f = 1 }, { g = "fuel", row = 0, bay = 1, f = 0.1 }, { g = "bread", row = 1, bay = 0, f = 1 } } }, tpu)
-- full carton bay: 3 levels x 2 positions x (pallet + carton) = 12; fuel 10%: 1 level, 1 position (part .34 < .5) = pallet + 4 drums = 5; row B not drawn
check("boxes per bay follow the fill", #bx == 17, #bx)
print(("lcracks: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("test_lcracks failed") end

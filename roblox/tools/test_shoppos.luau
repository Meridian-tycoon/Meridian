-- Stub tests for Shared/ShopPos.lua (web S.pos map placement of shops: autoPos, pickSpot 40 km, Mercator streets).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_shoppos.luau -a "$(cat roblox/src/shared/ShopPos.lua)"
local src = ...
assert(type(src) == "string", "pass ShopPos.lua")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or "")) end
end
local function fnv01(str) -- web hash01 (Travel.Hash01)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		h = (bit32.band(h, 0xffff) * 16777619 + (bit32.rshift(h, 16) * 16777619) % 65536 * 65536) % 4294967296
	end
	return (h % 100000) / 100000
end
local Mods = { GameData = Data, Travel = { Hash01 = fnv01 }, Retail = { ByKey = { cart = { name = "Street cart" } } } }
local f = loadstring(src, "ShopPos")
local sigStub = { Connect = function() end }
setfenv(f, setmetatable({ workspace = { GetAttributeChangedSignal = function() return sigStub end }, script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) return Mods[n] end }, { __index = getfenv() }))
local SP = f()
local c = Data.Cities[1]
local s = { shops = { { id = 7, k = "cart", city = 1, level = 2 } } }
local la, lo, placed = SP.Get(s, s.shops[1])
local km = SP.Km(c, la, lo)
check("unplaced shop sits at autoPos 0.3-2.5 km", not placed and km >= 0.29 and km <= 2.51, km)
local la2 = SP.Get(s, s.shops[1])
check("autoPos is stable", la2 == la)
check("refuses a shop you don't own", not SP.Set(s, 8, c.lat, c.lon))
check("refuses NaN", not SP.Set(s, 7, 0 / 0, c.lon))
check("refuses a spot 100 km out", not SP.Set(s, 7, c.lat + 1, c.lon))
local ok = SP.Set(s, 7, c.lat + 0.01, c.lon)
local _, _, pl = SP.Get(s, s.shops[1])
check("places within 40 km", ok and pl and s.spos["7"].lat == math.floor((c.lat + 0.01) * 1e6 + 0.5) / 1e6)
local x, z = SP.XZ(c, c.lat + 0.01, c.lon + 0.01)
local a, b = SP.LL(c, x, z)
check("street metres round-trip to lat/lon", math.abs(a - (c.lat + 0.01)) < 1e-7 and math.abs(b - (c.lon + 0.01)) < 1e-7)
check("north is -z, east is +x, about 1.1 km", z < 0 and x > 0 and math.abs(z) > 900 and math.abs(z) < 1600, z)
check("address: distance and direction from the centre", SP.Addr(c, c.lat + 0.01, c.lon) == ("1.1 km N of %s centre"):format(c.name), SP.Addr(c, c.lat + 0.01, c.lon))
check("address at the centre", SP.Addr(c, c.lat, c.lon) == c.name .. " centre")
s.shops = {}
SP.Tidy(s)
check("sold shops lose their spot", next(s.spos) == nil)
-- logistics center (web lc:<city>, r 2-5 km, lcmove)
do
	local s2 = { shops = {}, lc = { ["1"] = { lv = 3 } } }
	local L = { id = "lc:1", city = 1, lc = true }
	local la3, lo3, pl3 = SP.Get(s2, L)
	local k3 = SP.Km(c, la3, lo3)
	check("lc auto spot 2-5 km", not pl3 and k3 >= 1.99 and k3 <= 5.01, k3)
	check("lc in pin items", #SP.Items(s2) == 1 and SP.Items(s2)[1].level == 3)
	check("refuses a center you don't own", not SP.Set(s2, "lc:2", c.lat, c.lon))
	check("refuses a junk id", not SP.Set(s2, "lc:1x", c.lat, c.lon))
	check("moves your center", (SP.Set(s2, "lc:1", c.lat + 0.01, c.lon)) and s2.spos["lc:1"] ~= nil)
	local _, _, pl4 = SP.Get(s2, L)
	check("moved center is placed", pl4)
	s2.lc = {}
	SP.Tidy(s2)
	check("sold center loses its spot", next(s2.spos) == nil)
end
print(("shoppos: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("test_shoppos failed") end

-- Stub tests for Shared/NpcMkt.lua (web runMarket / mLevel / maxPay / mFill / Post listing / cancel / pmSold) and Economy.PmF (web pmF).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_npcmkt.luau -a "$(cat roblox/src/shared/NpcMkt.lua)" "$(cat roblox/src/shared/Economy.lua)"
local src, ecoSrc = ...
assert(type(src) == "string" and type(ecoSrc) == "string", "pass NpcMkt.lua and Economy.lua")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or "")) end
end
local Mods = { GameData = Data, Config = { SellSpread = 1, BuyMarkup = 1.15 } }
local sharedObj = { WaitForChild = function(_, n) return n end }
local fakeGame = { GetService = function() return { WaitForChild = function() return sharedObj end } end }
local fe = loadstring(ecoSrc, "Economy")
setfenv(fe, setmetatable({ game = fakeGame, require = function(n) return Mods[n] end, script = { Parent = sharedObj } }, { __index = getfenv() }))
local Eco = fe()
Eco.EvGoodF = function() return 1 end
Mods.Economy = Eco
local hq = true
Mods.HQ = { Has = function() return hq end }
local L = { inv = { steel = 500 } }
local lcLog = {}
Mods.LogiCenter = { Get = function(s, ci) return s.hasLc and L or nil end, Sub = function(LL, g, q) LL.inv[g] -= q if LL.inv[g] < 0.01 then LL.inv[g] = nil end end, Log = function(_, m) table.insert(lcLog, m) end }
Mods.Fleet = { EnsureWh = function(s, ci) s.wh = s.wh or {} s.wh[tostring(ci)] = 0 end, Inv = function(s, ci) s.inv = s.inv or {} s.inv[tostring(ci)] = s.inv[tostring(ci)] or {} return s.inv[tostring(ci)] end }
local f = loadstring(src, "NpcMkt")
setfenv(f, setmetatable({ script = { Parent = sharedObj }, require = function(n) return Mods[n] end }, { __index = getfenv() }))
local NM = f()

local g = "steel"
check("steel is a mid good", Data.Goods[g] and Data.Goods[g].tier == "mid")
local ci = 4 -- New York, size 5
local c = Data.Cities[ci]
local s = { cash = 0, hasLc = true }
-- Post
local ok, m = NM.Post(s, ci, g, 100, 1e12)
check("refuses a price over 1e9", not ok)
hq = false
check("needs an HQ", not NM.Post(s, ci, g, 100, 50))
hq = true
check("refuses a gov good / unknown", not NM.Post(s, ci, "nope", 10, 5))
check("refuses NaN", not NM.Post(s, ci, g, 0 / 0, 5))
ok = NM.Post(s, ci, g, 9999, 1)
check("posts min(q, center stock)", ok and s.lst[1].q == 500 and L.inv[g] == nil, s.lst[1] and s.lst[1].q)
-- web formulas
local T = math.max(20, (800 * (0.5 + 0.3 * 5)) / 3)
check("mT = max(20, depth / 3)", math.abs(NM.T(c, g) - T) < 1e-9)
check("mRefill in [0.008, 0.028]", NM.Refill(ci, g) >= 0.008 and NM.Refill(ci, g) <= 0.028)
-- shelves start at 0.7 and drift to eq
local t0 = 1.8e9
local lv = NM.Level(s, ci, g, t0)
check("new shelves at 70%", lv == 0.7)
local kk = NM.Refill(ci, g)
local eq = 1 - NM.Cons(c, g) / kk
local lv2 = NM.Level(s, ci, g, t0 + 600)
check("mLevel exp drift toward eq", math.abs(lv2 - (eq + (0.7 - eq) * math.exp(-kk * 10))) < 1e-9)
-- maxPay never above local price x1.15
local ref = NM.Ref(s, ci, g)
check("maxPay <= px x1.15", NM.MaxPay(s, ci, g, 0) <= ref * 1.15 + 1e-9)
-- runMarket: listing at a cheap price sells while shelves are low; money credited once
s.lst[1].p = ref * 0.9
s.nmk[NM.Key(ci, g)] = { L = 0.2, t = t0 }
s.mlast = t0
local log = NM.Run(s, t0 + 59)
check("no whole minute, no sale", s.cash == 0 and s.lst[1].q == 500)
NM.Run(s, t0 + 60 * 3)
local sold = s.lst[1].sold
check("NPCs bought something", sold > 0, sold)
check("cash = sold x p x 98%", math.abs(s.cash - sold * s.lst[1].p * 0.98) < 1e-6, s.cash)
check("mlast advanced by whole minutes", s.mlast == t0 + 180)
local c1 = s.cash
NM.Run(s, t0 + 180)
check("same clock again pays nothing", s.cash == c1)
check("sale sets city price (pmSold)", s.mpx[NM.Key(ci, g)] and s.mpx[NM.Key(ci, g)].p == s.lst[1].p)
-- pmF: city price follows the sale price, capped 0.5x-2x
local f0 = Eco.CityF(g, c)
local fs = Eco.CityF(g, c, s)
check("pmF moves the price to the sale price", math.abs(Data.Goods[g].price * fs - s.lst[1].p) < 1e-6, fs / f0)
s.mpx[NM.Key(ci, g)].p = 1e9
check("pmF capped at 2x", math.abs(Eco.CityF(g, c, s) / f0 - 2) < 1e-9)
s.mpx[NM.Key(ci, g)].p = ref * 0.9
check("sell price for others (no save) unchanged", Eco.SellPrice(g, c) == Data.Goods[g].price * f0)
-- pmF price-pump loop: pmF never touches buy prices or the NPC buyer cap
do
	local k = NM.Key(ci, g)
	local m0 = s.mpx[k]
	local b0 = Eco.BuyPrice(g, c)
	local cap0 = NM.MaxPay({ px = s.px }, ci, g, 0)
	s.mpx[k] = { p = 0.01, t = t0 }
	check("pump: pmF 0.5 does not cut the buy price", Eco.BuyPrice(g, c, s) == b0 and Eco.BuyPrice(g, ci, s) == b0)
	s.mpx[k] = { p = 1e9, t = t0 }
	check("pump: pmF 2 does not raise the buy price", Eco.BuyPrice(g, c, s) == b0)
	check("pump: maxPay ignores pmF (no ratchet)", math.abs(NM.MaxPay(s, ci, g, 0) - cap0) < 1e-9, NM.MaxPay(s, ci, g, 0))
	-- ratchet: keep selling at the cap and reading the cap back; it must not climb
	local cap = NM.MaxPay(s, ci, g, 0)
	for _ = 1, 20 do
		s.mpx[k] = { p = cap, t = t0 }
		cap = NM.MaxPay(s, ci, g, 0)
	end
	check("pump: cap flat after 20 sales at the cap", math.abs(cap - cap0) < 1e-9, cap / cap0)
	check("pump: sell price still follows pmF", Eco.SellPrice(g, c, s) > Eco.SellPrice(g, c))
	s.mpx[k] = m0
end
-- a listing over maxPay never sells
local s2 = { cash = 0, hasLc = true }
L.inv[g] = 50
NM.Post(s2, ci, g, 50, 1e8)
s2.nmk[NM.Key(ci, g)] = { L = 0.1, t = t0 }
s2.mlast = t0
NM.Run(s2, t0 + 3600)
check("over maxPay: waits", s2.cash == 0 and s2.lst[1].q == 50)
-- offline catch-up capped at 2880 minutes
s2.lst[1].p = 0.01
s2.mlast = t0
NM.Run(s2, t0 + 86400 * 10)
check("catch-up walks at most 2880 min", s2.mlast == t0 + 2880 * 60)
check("cheap listing sold out offline", s2.lst[1].q < 1e-6 and s2.lst[1].doneAt)
-- sold-out listings dropped after a game day
NM.Run(s2, t0 + 86400 * 10 + 3601)
check("sold out dropped after a day", #s2.lst == 0)
-- cancel returns goods to the center
local s3 = { cash = 0, hasLc = true }
L.inv[g] = 30
NM.Post(s3, ci, g, 30, 5)
local ok2, msg = NM.Cancel(s3, s3.lst[1].id)
check("cancel: back in the logistics center", ok2 and L.inv[g] == 30 and #s3.lst == 0, msg)
check("cancel twice refused", not NM.Cancel(s3, 1))
-- mFill: dumping fills shelves
local s4 = {}
NM.Fill(s4, ci, g, NM.T(c, g) * 0.1)
check("mFill raises the shelves", math.abs(s4.nmk[NM.Key(ci, g)].L - 0.8) < 1e-6)
-- old save without fields
local s5 = { cash = 1 }
NM.Run(s5, t0)
check("old save: defaults, nothing breaks", type(s5.lst) == "table" and s5.mlast == t0)
print(("npcmkt: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("test_npcmkt failed") end

-- Stub tests for Shared/ProdDash.lua (web pdHtml stats and pdClick bulk actions).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_proddash.luau -a "$(cat roblox/src/shared/ProdDash.lua)"
local src = ...
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1 print("FAIL " .. name .. " :: " .. tostring(extra)) end
end
local OpByKey = {}
for _, o in ipairs(Data.Ops) do OpByKey[o.key] = o end
local Economy = {
	OpByKey = OpByKey, SITE_MAXLV = 4, RENT = 1 / 60, LAND = { s = { "Small plot", 2 }, m = { "Field", 10 }, l = { "Estate", 40 } },
	PlotPrice = function() return 1000 end, Upkeep = function(op) return op.upkeep end,
	UpMul = function(b) return 2 end, Ha = function(b) return 2 end, Profit = function(b) return b.paused and -10 or 100 end,
	UpgradeCost = function(b) return 100 * (b.level or 1) end, ZoneOf = function() return "farm" end,
}
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } } }, { __index = getfenv(1) })
env.require = function(n) return n == "GameData" and Data or Economy end
local f = assert(loadstring(src, "ProdDash"))
setfenv(f, env)
local M = f()
local s = { cash = 250, biz = {
	{ id = 1, op = "wheat", city = 1, size = "s", level = 1, reg = true },
	{ id = 2, op = "steel", city = 1, size = "s", level = 2, reg = true, nocrew = true },
	{ id = 3, op = "coalmine", city = 1, size = "s", level = 4, reg = true, paused = true, lease = true },
	{ id = 4, op = "wheat", city = 2, size = "s", level = 1, reg = true, nocrew = true },
}, plots = { { id = 5, city = 1, zone = "farm", size = "s" } } }
local d = M.Stats(s, 1)
check("sites", #d.sites == 3, #d.sites)
check("kinds", d.n.farm == 1 and d.n.fact == 1 and d.n.mine == 1)
check("att", d.att == 3, d.att) -- nocrew, paused, empty plot
check("sell", d.sell == 2250, d.sell) -- 2 owned sites + plot, lease excluded
check("staff", M.Staff(s.biz[2], OpByKey.steel) == math.ceil(2 * 3 * 1.2))
local H = {}
M.Install(H)
local ok = H.pd(nil, s, "hireall", 1)
check("hireall city", ok and not s.biz[2].nocrew and s.biz[4].nocrew)
H.pd(nil, s, "hireallw")
check("hireallw", not s.biz[4].nocrew)
H.pd(nil, s, "upallw")
check("upallw cheapest first", s.biz[1].level == 2 and s.biz[4].level == 2 and s.cash == 50, s.cash)
H.pd(nil, s, "resall", 1)
check("resall", not s.biz[3].paused)
H.pd(nil, s, "fireall", 1)
check("fireall", s.biz[1].nocrew and not s.biz[4].nocrew)
local ok2, msg = H.pd(nil, s, "sellall", 1)
check("sellall", ok2 and #s.biz == 1 and #s.plots == 0 and s.cash == 2300, msg)
print(("%d passed, %d failed"):format(pass, fail))

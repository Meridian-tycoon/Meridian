-- Stub tests for Shared/BizDash.lua M.Rows / M.Sort (web bzdRow / bzdRender sort) with stub Retail and HQ.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_bizdash.luau -a "$(cat roblox/src/shared/BizDash.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass BizDash.lua source (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1 print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local War = { Mult = function(s, c) return c == Data.Cities[2] and 0.8 or 1 end }
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } } }, { __index = getfenv(1) })
env.require = function(n) return n == "GameData" and Data or War end
local f = assert(loadstring(src, "BizDash"))
setfenv(f, env)
local M = f()
local Retail = {
	MAXLV = 5, TENANT = {}, SUP = { cart = { u = "servings" } },
	ByKey = { cart = { key = "cart", name = "Cart" }, hotel = { key = "hotel", name = "Hotel" } },
	Value = function(b, c, lv) return 100 * lv end,
	UpCost = function(b, c, lv) return 10 * lv end,
	UseRate = function() return 10 end,
	XCost = function() return 500 end,
}
local HQ = { ShopProfit = function(s, x) return x.k == "cart" and 5 * (x.level or 1) or 50 end }
local s = { cash = 0, shops = {
	{ id = 1, k = "cart", city = 1, level = 1, stock = 0 },
	{ id = 2, k = "cart", city = 1, level = 3, stock = 0, nostaff = true },
	{ id = 3, k = "hotel", city = 2, level = 5 },
} }
local rows = M.Rows(s, Retail, HQ, nil)
check("two types", #rows == 2)
local cart, hotel = rows[1].b.key == "cart" and rows[1] or rows[2], rows[1].b.key == "hotel" and rows[1] or rows[2]
check("cart units / levels", cart.n == 2 and cart.lo == 1 and cart.hi == 3)
check("cart income / value / upgrades", cart.inc == 20 and cart.val == 400 and cart.ups == 40)
check("cart problems: staff + stock", table.find(cart.p, "staff") and table.find(cart.p, "stock"))
check("hotel maxed, war zone 20%", hotel.ups == 0 and hotel.war == 20 and table.find(hotel.p, "war"))
check("next store payback", cart.xc == 500 and cart.one == 5 and cart.pay == 100)
s.shops[1].ord = { { q = 1, arr = 0 } }
check("order on the way: not out of stock", not table.find(M.Rows(s, Retail, HQ, 1)[1].p, "stock"))
check("city filter", #M.Rows(s, Retail, HQ, 2) == 1)
check("sort income", M.Sort(M.Rows(s, Retail, HQ, nil), "inc")[1].b.key == "hotel")
check("sort units", M.Sort(M.Rows(s, Retail, HQ, nil), "units")[1].b.key == "cart")
check("sort name", M.Sort(M.Rows(s, Retail, HQ, nil), "name")[1].b.key == "cart")
check("old save without shops", #M.Rows({}, Retail, HQ, nil) == 0)
print(("BizDash stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("tests failed") end

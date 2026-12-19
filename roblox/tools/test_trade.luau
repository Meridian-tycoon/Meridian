-- Stub tests for the custom trade amount (web mkCQParse / mkCQCap / mkCustom) in Main.server.lua handlers.trade(player, s, sym, amt, "q"):
-- whole shares for stocks, 6 decimals for coins, buys capped to cash, sells capped to the holding (partial sells keep the rest).
-- Only the handler is cut out of Main.server.lua and run with stubs.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_trade.luau -a "$(cat roblox/src/server/Main.server.lua)"
local main = ...
assert(type(main) == "string" and #main > 10000, "pass Main.server.lua (see header)")
local a = string.find(main, "function handlers.trade(", 1, true)
local b = string.find(main, "\nend\n", a, true)
local src = "local handlers = {}\n" .. string.sub(main, a, b + 4) .. "\nreturn handlers"
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local env = setmetatable({
	Market = { ByS = { AAA = { s = "AAA", t = "s" }, BTC = { s = "BTC", t = "c" } }, Room = function() return 1e12 end, CAP = 1e12 },
	MKT = { px = { AAA = 10, BTC = 1000 } },
	Economy = { IsDev = function() return false end },
	NYSE = {},
	HttpService = { GenerateGUID = function() return "g" end },
	Shared = { WaitForChild = function(_, n) return n end },
	require = function()
		return { S = function() end, Fee = function() return 0.01 end, OnTrade = function() end, PubBlock = function() return nil end, Via = function() return "" end }
	end,
}, { __index = getfenv(1) })
local f = assert(loadstring(src, "trade"))
setfenv(f, env)
local H = f()
local P = {}
local s = { cash = 1000 }
local ok, m = H.trade(P, s, "AAA", 7, "q")
check("buy 7 whole shares", ok and s.mkt.hold.AAA.q == 7 and math.abs(s.cash - (1000 - 70 * 1.01)) < 1e-6, m)
check("fractional stock amount floors", (H.trade(P, s, "AAA", 1.9, "q")) and s.mkt.hold.AAA.q == 8)
check("zero refused", not H.trade(P, s, "AAA", 0, "q") and not H.trade(P, s, "AAA", 0 / 0, "q"))
local c0 = s.cash
check("buy capped to cash", not H.trade(P, s, "AAA", 1e6, "q") and s.cash == c0)
check("partial sell keeps the rest", (H.trade(P, s, "AAA", -3, "q")) and s.mkt.hold.AAA.q == 5)
check("sell capped to holding", (H.trade(P, s, "AAA", -50, "q")) and s.mkt.hold.AAA == nil)
local s2 = { cash = 1e6 }
check("coin 6 decimals", (H.trade(P, s2, "BTC", 0.1234567, "q")) and math.abs(s2.mkt.hold.BTC.q - 0.123456) < 1e-9, s2.mkt and s2.mkt.hold.BTC.q)
check("dollar buys unchanged", (H.trade(P, s2, "AAA", 100)) and s2.mkt.hold.AAA.q == 10)
check("sell all unchanged", (H.trade(P, s2, "AAA", -1)) and s2.mkt.hold.AAA == nil)
print(("trade: %d passed, %d failed"):format(pass, fail))

-- Stub tests for royalty offers between players (Shared/Royo.lua, web royOfferPub/royTake/royCancel).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_royo.luau -a "$(cat roblox/src/shared/Royo.lua)"
local src = ...
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c) if c then pass += 1 else fail += 1; print("FAIL " .. n) end end
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function() return Data end }, { __index = _G })
local f = assert(loadstring(src)); setfenv(f, env)
local R = f()
local now = 1e6
local doc = R.Pub({}, 1, { n = "X", amt = 5000.4 }, 10, "Ann", now)
check("pub", doc["1"] and doc["1"].amt == 5000 and doc["1"].by == 10)
check("bad city", R.Pub({}, 999999, { n = "X", amt = 5 }, 10, "A", now)["999999"] == nil)
check("bad amt", R.Pub({}, 1, { n = "X", amt = -5 }, 10, "A", now)["1"] == nil)
local list = R.List(doc)
check("list", #list == 1)
check("own hidden", #R.Open(list, 10, {}) == 0)
local s = { cash = 4000, pol = { r = 1, c = "Y" } }
check("cash", not R.Escrow(s, 1, 20, list, now))
s.cash = 6000
s.pol = nil
check("gov", not R.Escrow(s, 1, 20, list, now))
s.pol = { r = 1, c = "Y" }
check("escrow", R.Escrow(s, 1, 20, list, now) and s.cash == 1000 and s.royq["1"].amt == 5000)
check("no double", not R.Escrow(s, 1, 20, list, now) and s.cash == 1000)
local s2 = { cash = 9000, pol = { r = 0 } }
R.Escrow(s2, 1, 30, list, now)
local d, ok = R.Take(doc, 1, 20, 5000, now)
check("take", ok and d["1"].tk == 20)
local _, ok2 = R.Take(d, 1, 30, 5000, now)
check("second refused", not ok2)
check("won", R.Resolve(d, 1, 20, s.royq["1"]) == "won")
check("lost", R.Resolve(d, 1, 30, s2.royq["1"]) == "lost")
check("settle won", R.Settle(s, 1, "won", now) and s.roy["1"].amt == 5000 and s.cash == 1000)
check("settle once", not R.Settle(s, 1, "won", now))
check("settle lost refunds", R.Settle(s2, 1, "lost", now) and s2.cash == 9000 and not s2.roy)
check("retry no settle", not R.Settle({ royq = { ["1"] = { amt = 1 } } }, 1, "retry", now))
check("taken unlisted", #R.List(d) == 0)
check("price change refused", not select(2, R.Take(R.Pub({}, 1, { n = "X", amt = 7000 }, 10, "A", now), 1, 20, 5000, now)))
R.Prune(d, now + 86401)
check("prune", d["1"] == nil)
print(("%d passed, %d failed"):format(pass, fail))

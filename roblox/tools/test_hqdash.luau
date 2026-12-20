-- Stub tests for Shared/HQDash.lua rules (theme opt-in, HQ rename validation, era, mix, goals) and the hqdash server handler.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_hqdash.luau -a "$(cat roblox/src/shared/HQDash.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass HQDash.lua source (see header)")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1 print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local filt = function(n) return n end
local TS = { FilterStringAsync = function(_, n) return { GetNonChatStringForBroadcastAsync = function() return filt(n) end } end }
local env = setmetatable({ Color3 = { fromHex = function(x) return x end }, script = { Parent = {} }, game = { GetService = function() return TS end } }, { __index = getfenv(1) })
local f = assert(loadstring(src, "HQDash"))
setfenv(f, env)
local M = f()
check("classic default", not M.On({}))
check("clean strips tags", M.Clean("  <b>Vani</b>   HQ ") == "bVani/b HQ", M.Clean("  <b>Vani</b>   HQ "))
check("clean cap", #M.Clean(string.rep("a", 50)) == 24)
check("clean non-string", M.Clean(5) == "")
local h = {}
M.Install(h, { isDev = function() return false end })
local s = {}
check("bad theme", not h.hqdash(nil, s, "theme", "x"))
check("theme on", h.hqdash(nil, s, "theme", "vanz") and M.On(s))
check("theme off", h.hqdash(nil, s, "theme", "classic") and s.hqth == nil)
local p = { UserId = 1 }
check("short name", not h.hqdash(p, s, "name", "a"))
check("rename ok", h.hqdash(p, s, "name", "Vani Holdings") and s.hqn == "Vani Holdings")
check("rate limited", not h.hqdash(p, s, "name", "Other") and s.hqn == "Vani Holdings")
s.hqnT = 0
filt = function(n) return (n:gsub("%a", "#")) end
check("filtered refused", not h.hqdash(p, s, "name", "Badword") and s.hqn == "Vani Holdings")
check("name fallback", M.Name({}, "Co") == "Co" and M.Name(s) == "Vani Holdings")
local techs = { { key = "a", tier = 0 }, { key = "b", tier = 0 }, { key = "c", tier = 1 }, { key = "d", tier = 1 } }
local e = M.Era({ tech = { a = true } }, techs, { "Basic", "Industrial" })
check("era", e.era == 1 and e.name == "Basic" and e.pct == 0, e.pct)
local mix, tot = M.Mix({ { n = "Cart L1", rev = 30 }, { n = "Cart L3", rev = 30 }, { n = "Hotel L2", rev = 40 } })
check("mix", tot == 100 and mix[1][1] == "Cart" and math.abs(mix[1][3] - 0.6) < 1e-9 and #mix == 2)
local g = M.Goals({ shops = { { city = 1 }, { city = 2 } }, tech = { a = true } }, 5e6, 2)
check("goals", g[1][3] == 5 and g[2].money == 1e7 and g[3][2] == 2 and g[4][2] == 1)
print(("%d passed, %d failed"):format(pass, fail))

-- Stub tests for the manager auto-restock hook in Shared/Retail.lua (web shopStep -> gxRestock): live ticks ask Retail.GxHook
-- first, "busy" skips the tick, true skips the supplier order, offline catch-up never asks. Other modules are permissive stubs.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_gxrestock.luau -a "$(cat roblox/src/shared/Retail.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Retail.lua source (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function any(v)
	return setmetatable({}, { __index = function()
		return function()
			return v
		end
	end })
end
local Staff = any(1)
Staff.Sav = nil
local Stubs = { GameData = Data, Staff = Staff, Travel = any(nil) }
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared }, warn = function() end }, { __index = getfenv(1) })
env.require = function(n)
	return Stubs[n] or any(1)
end
local f = assert(loadstring(src, "Retail"))
setfenv(f, env)
local R = f()
-- a cart in city 1 with a manager, auto on, nearly empty
local function save()
	return { cash = 1e6, mgr = { ["1"] = true }, shops = { { k = "cart", city = 1, level = 1, auto = true, stock = 0 } } }
end
local calls = {}
R.GxHook = function(s, x, c, q)
	table.insert(calls, q)
	return R._ans
end
R.UseRate = function()
	return 100
end
R.Alerts = function() end
R.MigNote = function() end
local s = save()
R._ans = true
R.Step(s, 0)
check("live: hook asked with the supplier amount", #calls == 1 and calls[1] == 600, calls[1])
check("live: player buy started, no supplier order, no cash", s.shops[1].ord == nil and s.cash == 1e6)
s = save()
R._ans = "busy"
R.Step(s, 0)
check("busy: nothing ordered", s.shops[1].ord == nil and s.cash == 1e6)
s = save()
R._ans = false
R.Step(s, 0)
check("no lot: supplier order as before", s.shops[1].ord ~= nil and s.cash < 1e6)
calls = {}
s = save()
R._ans = true
R.Step(s, 0, os.time())
check("offline catch-up never asks players", #calls == 0 and s.shops[1].ord ~= nil)
s = save()
s.mgr = {}
calls = {}
R.Step(s, 0)
check("no manager: no hook", #calls == 0)
print(("GxRestock stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

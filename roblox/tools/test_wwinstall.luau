-- Stub test for Shared/WWar.lua WW.Install: the setWW / docOk loop (Market.WW nil = unknown, false = confirmed no war, table = war).
-- A fake DataStore ("wars" doc) and a hand-driven task loop: no read yet -> nil; a failed first read -> still nil (backoff);
-- a good read of no doc -> false; a doc with ww -> {d0, n}; a later failed read keeps the last doc; ww cleared -> false.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wwinstall.luau -a "$(cat roblox/src/shared/WWar.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass WWar.lua")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or "")) end
end
local clock, now = 1000, 1.7e9
local Market, Fleet = {}, {}
local War = { SCALE = { USA = 1 }, Tension = function() return {} end }
local Mods = { GameData = { Cities = {} }, Market = Market, Fleet = Fleet, War = War, Army = {}, Diplomacy = {}, Gov = {}, Intel = {}, WarFund = {} }
local ds = { doc = nil, failGet = false, gets = 0 }
function ds:GetAsync(k)
	self.gets += 1
	if self.failGet then error("DataStore down") end
	return self.doc
end
function ds:SetAsync() end
local attrs = {}
local RS = { SetAttribute = function(_, k, v) attrs[k] = v end }
local loop
local game = { GetService = function(_, n)
	if n == "ReplicatedStorage" then return RS end
	if n == "HttpService" then return { JSONEncode = function() return "x" end } end
	if n == "Players" then return { PlayerRemoving = { Connect = function() end } } end
	if n == "DataStoreService" then return { GetDataStore = function() return ds end } end
	if n == "MemoryStoreService" then error("no MemoryStore in this stub") end
	error("service " .. n)
end }
local env = setmetatable({
	script = { Parent = { WaitForChild = function(_, n) return n end } },
	require = function(n) return Mods[n] end,
	game = game,
	task = { spawn = function(f) loop = coroutine.create(f) end, wait = function() coroutine.yield() end },
	os = { clock = function() return clock end, time = function() return now end, date = os.date },
	warn = function() end,
}, { __index = getfenv() })
local f = loadstring(src, "WWar")
setfenv(f, env)
local WW = f()
WW.Install({ states = {}, dev = function() return false end, report = function() end })
local function step(dt)
	clock += dt
	now += dt
	assert(coroutine.resume(loop))
end
assert(coroutine.resume(loop)) -- runs to the first task.wait
check("before any read: unknown (nil)", Market.WW == nil)
ds.failGet = true
step(5)
check("failed first read: still unknown", Market.WW == nil and ds.gets == 1, ds.gets)
step(5)
check("backoff: no retry within 60 s and gap", ds.gets == 1, ds.gets)
ds.failGet = false
step(130)
check("good read, no doc: confirmed no war (false)", Market.WW == false and Fleet.WW == false, Market.WW)
ds.doc = { t = 1, list = {}, ww = { d0 = 42, n = 3 } }
step(125)
check("doc with ww: table {d0, n}", type(Market.WW) == "table" and Market.WW.d0 == 42 and Market.WW.n == 3 and Fleet.WW == true)
ds.failGet = true
step(125)
check("failed later read keeps the last doc", type(Market.WW) == "table" and Market.WW.d0 == 42)
ds.failGet = false
ds.doc = { t = 2, list = {} }
step(125)
check("ww cleared: false", Market.WW == false and Fleet.WW == false)
check("WWAR attribute published", attrs.WWAR ~= nil)
print(("wwinstall: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("tests failed") end

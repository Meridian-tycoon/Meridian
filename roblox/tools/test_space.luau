-- Stub tests for Shared/Space.lua mission control panel (web spH, spAiAt, spFeed, spRate, spEta, spDur, index.html ~14320-14356).
-- Expected registry values come from the web functions run in node (same seeds), so Roblox servers and the web agree.
-- Space.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (Economy and Config stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_space.luau -a "$(cat roblox/src/shared/Space.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Space.lua source as an argument (see header)")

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

local spOp
for _, o in ipairs(Data.Ops) do
	if o.key == "spaceport" then
		spOp = o
	end
end
local Economy = {
	OpByKey = { spaceport = spOp },
	OutMul = function(b)
		return b.lv or 1
	end,
	SiteMult = function(b)
		return b.sm or 1
	end,
}
local Stubs = { GameData = Data, Economy = Economy, Config = { DaySeconds = 60 } }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local chunk = assert(loadstring(src, "Space"))
setfenv(chunk, env)
local SP = chunk()

-- 1. hash: exact 32-bit FNV-1a like web Math.imul (no float precision loss)
local H = { ["NASA:52560"] = 3901848442, ["Orbitron AI:52561"] = 10889537, ["CSA:99999"] = 3676899195, ["x"] = 4245442695 }
for k, v in pairs(H) do
	check("spH " .. k, SP.H32(k) == v, SP.H32(k))
end

-- 2. registry both directions, same as web spFeed(now, dir, 6)
local now = 1797000000
local PAST = { { "Orbitron AI", 1796998702, "spy", true }, { "CSA", 1796998064, "eo", true }, { "ISRO", 1796997948, "comms", true }, { "JAXA", 1796997535, "comms", true }, { "Orbitron AI", 1796996585, "spy", true }, { "NASA", 1796996100, "spy", true } }
local NEXT = { { "NASA", 1797000638, "nav", true }, { "ESA", 1797001287, "nav", true }, { "CNSA", 1797001307, "spy", true }, { "CNSA", 1797002131, "nav", true }, { "CNSA", 1797002428, "spy", true }, { "NASA", 1797002741, "eo", true } }
local function same(got, want, tag)
	check(tag .. " count", #got == #want, #got)
	for i, w in ipairs(want) do
		local e = got[i]
		check(("%s #%d"):format(tag, i), e and e.a == w[1] and e.t == w[2] and e.ty == w[3] and e.ok == w[4], e and (e.a .. " " .. e.t .. " " .. e.ty))
	end
end
same(SP.Feed(now, 6, -1), PAST, "past")
same(SP.Feed(now, 6), PAST, "past default dir")
local nx = SP.Feed(now, 6, 1)
same(nx, NEXT, "next")
for _, e in ipairs(nx) do
	check("upcoming is in the future", e.t > now)
end
for _, e in ipairs(SP.Feed(now, 6, -1)) do
	check("past is not in the future", e.t <= now)
end
-- deterministic: two calls (two servers) agree
local a, b = SP.Feed(now, 10, 1), SP.Feed(now, 10, 1)
local agree = #a == #b
for i = 1, #a do
	agree = agree and a[i].a == b[i].a and a[i].t == b[i].t
end
check("seeded registry agrees", agree)
check("AI cadence NASA 1.8/day", math.abs(SP.AiRate(SP.AI[1]) - 1.8) < 1e-9)

-- 3. launch rate and ETA (web spPorts / spRate / spEta)
local s = { biz = {}, inv = {} }
check("no spaceport: rate 0", SP.Rate(s) == 0)
check("no spaceport: stalled", SP.Eta(s) == math.huge and SP.Dur(SP.Eta(s)) == "stalled")
-- one full-input spaceport in city 1: 0.1 launches per hour
s.biz = { { op = "spaceport", city = 1 }, { op = "wheat", city = 1 } }
s.inv = { ["1"] = { engines = 10, satellites = 10, fuel = 1000, launches = 0.4 } }
local P = SP.Ports(s)
check("one port city", #P == 1 and P[1].n == 1, #P)
check("full inputs rate 0.1", math.abs(SP.Rate(s) - 0.1) < 1e-9, SP.Rate(s))
check("eta (1-0.4)/0.1 = 6 h", math.abs(SP.Eta(s) - 6) < 1e-9, SP.Eta(s))
check("spDur 6 h", SP.Dur(6) == "6 h 0 min", SP.Dur(6))
check("spDur 0.5 h", SP.Dur(0.5) == "30 min")
-- half the fuel needed for one cycle (20 * 60/3600 = 1/3): rate halves
s.inv["1"].fuel = 1 / 6
check("short inputs halve the rate", math.abs(SP.Rate(s) - 0.05) < 1e-9, SP.Rate(s))
-- no fuel: rate 0, stalled
s.inv["1"].fuel = 0
check("no fuel: stalled", SP.Eta(s) == math.huge)
-- a launch in stock: ready now
s.inv["1"].launches = 2.3
check("ready now", SP.Eta(s) == 0)
-- two spaceports (level 2 + 1) in one city share the depot, a second city adds to the total
s.inv["1"] = { engines = 10, satellites = 10, fuel = 1000, launches = 0 }
s.inv["2"] = { engines = 10, satellites = 10, fuel = 1000, launches = 0.9 }
s.biz = { { op = "spaceport", city = 1, lv = 2 }, { op = "spaceport", city = 1 }, { op = "spaceport", city = 2, sm = 0.5 } }
P = SP.Ports(s)
check("two port cities", #P == 2 and P[1].n == 2 and P[2].n == 1)
check("rate sums cities", math.abs(SP.Rate(s) - (0.3 + 0.05)) < 1e-9, SP.Rate(s))
check("eta is the soonest city", math.abs(SP.Eta(s) - 0.1 / 0.05) < 1e-9, SP.Eta(s))
-- old saves and junk: no biz / inv, bad numbers
check("old save without biz", SP.Rate({}) == 0)
check("NaN stock is ignored", SP.Rate({ biz = { { op = "spaceport", city = 1 } }, inv = { ["1"] = { fuel = 0 / 0, launches = 0 / 0 } } }) == 0)
check("unknown city ignored", #SP.Ports({ biz = { { op = "spaceport", city = 999999 } } }) == 0)

print(("space: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("space tests failed")
end

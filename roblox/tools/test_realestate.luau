-- Stub tests for Shared/RealEstate.lua hits and halts (web skyWhy 2332, skyStep 2333, skyHit 2349, skyLeft 2353; call site dmgStrike 11522).
-- A strike sets the current stage back by max(5%, 60% x damage) (never below 0, none for the dev account), an uninhabitable city
-- halts work ("rad"), a storm stops outdoor stages ("storm"), war damage slows work, and every delay is tracked in pj.dh.
-- RealEstate.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (Civil and WorldExtras stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_realestate.luau -a "$(cat roblox/src/shared/RealEstate.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass RealEstate.lua source as an argument (see header)")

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
local function near(a, b)
	return type(a) == "number" and math.abs(a - b) < 1e-9
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local W = { unh = {}, dmg = {}, storm = {} }
local Mods = {
	GameData = Data,
	Economy = { PRICE = { 0.6, 0.8, 1, 1.35, 1.8 } },
	Gov = {
		RentLaw = function()
			return 1
		end,
	},
	Civil = {
		Unh = function(_, ci)
			return W.unh[ci] == true
		end,
		DmgLvl = function(_, ci)
			return W.dmg[ci] or 0
		end,
		DmgMult = function(_, ci)
			return W.dm and W.dm[ci] or 1
		end,
		PopDem = function()
			return W.pd or 1
		end,
	},
	Props = {
		Mk = function()
			return W.mk or 1
		end,
	},
	WorldExtras = {
		StormAt = function(c)
			return c and W.storm[c.name] and { id = "x" } or nil
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Mods[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=RealEstate")
assert(f, err)
setfenv(f, env)
local RE = f()

local ci = 1
local c = Data.Cities[ci]
local function site(p, st)
	return { id = 1, city = ci, k = "res", s = st or 1, p = p or 0, f = true, paid = 0, sk = 0, u = 0, up = 0 }
end
local function state(pj)
	return { cash = 0, inv = {}, sky = { l = { pj }, nid = 2 } }
end

check("RE.Hit exists", type(RE.Hit) == "function")
check("RE.Left exists", type(RE.Left) == "function")
if type(RE.Hit) ~= "function" then
	-- rent and value rules (web skyRent 2326, skyVal 2328): uninhabitable -> 0, popDem for shop types, dmgMult, value x flipMk
do
	local shopK, offK
	for _, t in ipairs(RE.T) do
		if t.shop and not shopK then
			shopK = t.k
		elseif not t.shop and not offK then
			offK = t.k
		end
	end
	local a = { k = shopK, city = 1, done = true, u = 0 }
	local b = { k = offK, city = 1, done = true, u = 0 }
	local s = { sky = { l = { a, b } } }
	local ra, rb = RE.Rent(a), RE.Rent(b)
	check("no save: plain rent", ra > 0 and RE.Rent(a, s) == ra)
	W.pd = 0.8
	check("popDem on shop types", math.abs(RE.Rent(a, s) - ra * 0.8) < 1e-6 and RE.Rent(b, s) == rb)
	W.pd, W.dm = nil, { [1] = 0.5 }
	check("dmgMult on rent", math.abs(RE.Rent(b, s) - rb * 0.5) < 1e-6)
	W.dm = nil
	W.unh[1] = true
	check("uninhabitable: no rent", RE.Rent(a, s) == 0 and RE.Income(s) == 0)
	W.unh[1] = nil
	local v = RE.Val(b)
	W.mk = 1.2
	check("value x flipMk", RE.Val(b, s) == math.floor(v * 1.2) or math.abs(RE.Val(b, s) - v * 1.2) <= 1, RE.Val(b, s))
	W.mk = nil
end

print(("realestate: %d passed, %d failed"):format(pass, fail))
	return
end

-- 1. skyHit: max(5%, 60% x damage), capped at current progress, tracked in dh.x (game hours)
do
	local pj = site(0.5)
	local s = state(pj)
	local log = {}
	RE.Hit(s, ci, 0.5, false, log)
	check("hit 0.5 -> set back 30%", near(pj.p, 0.2), pj.p)
	check("hit dh.x = 0.3 x 2 days x 24", near(pj.dh.x, 0.3 * 2 * 24), pj.dh and pj.dh.x)
	check("hit logs", #log == 1 and log[1]:find("set back 30%%") ~= nil, log[1])
	RE.Hit(s, ci, 0.01, false, log)
	check("small hit -> minimum 5%", near(pj.p, 0.15), pj.p)
	RE.Hit(s, ci, 1, false, log)
	check("big hit never below 0", near(pj.p, 0), pj.p)
	local n = #log
	RE.Hit(s, ci, 1, false, log)
	check("no progress -> no log", #log == n)
end
do
	local pj = site(0.5)
	RE.Hit(state(pj), ci, 0.5, true, {})
	check("dev account loses nothing", pj.p == 0.5)
	local pj2 = site(0.5)
	pj2.city = 2
	RE.Hit(state(pj2), ci, 0.5, false, {})
	check("other city untouched", pj2.p == 0.5)
	local pj3 = site(1)
	pj3.done = true
	RE.Hit(state(pj3), ci, 0.5, false, {})
	check("finished building untouched", pj3.p == 1)
	RE.Hit({ cash = 0 }, ci, 0.5, false, {})
	check("no sky table: no error", true)
end

-- 2. skyWhy: rad, storm on outdoor stages only
do
	local pj = site(0)
	local s = state(pj)
	check("working", RE.Why(s, pj, clock) == "")
	W.unh[ci] = true
	check("uninhabitable -> rad", RE.Why(s, pj, clock) == "rad")
	local log = {}
	RE.Tick(s, 5, log, clock)
	check("rad: no progress", pj.p == 0)
	local pjs = site(0)
	pjs.sk = 3
	RE.Tick(state(pjs), 2, {}, clock)
	check("rad: strike clock still runs out (web pj.sk end time)", pjs.sk == 1 and pjs.p == 0, pjs.sk)
	W.unh[ci] = nil
	W.storm[c.name] = true
	check("storm on foundations -> storm", RE.Why(s, pj, clock) == "storm")
	RE.Tick(s, 3, log, clock)
	check("storm: no progress", pj.p == 0)
	check("storm hours tracked", pj.dh.w == 3, pj.dh.w)
	local pj4 = site(0, 4)
	check("storm does not stop fit-out (indoor)", RE.Why(state(pj4), pj4, clock) == "")
	W.storm[c.name] = nil
end

-- 3. crew strike tracked in dh.s; war damage slows work by max(0.1, 1 - dmg) and is tracked in dh.x
do
	local pj = site(0)
	pj.sk = 2
	local s = state(pj)
	RE.Tick(s, 3, {}, clock)
	check("strike hours tracked", pj.dh.s == 2, pj.dh.s)
	check("then works one hour", near(pj.p, 1 / (2 * 24)), pj.p)
	local pj2 = site(0)
	W.dmg[ci] = 0.5
	RE.Tick(state(pj2), 1, {}, clock)
	check("war 50% -> half speed", near(pj2.p, 0.5 / 48), pj2.p)
	check("war delay tracked", near(pj2.dh.x, 0.5), pj2.dh.x)
	W.dmg[ci] = 0.99
	local pj3 = site(0)
	RE.Tick(state(pj3), 1, {}, clock)
	check("war floor 10% speed", near(pj3.p, 0.1 / 48), pj3.p)
	W.dmg[ci] = nil
end

-- 4. old saves without dh keep working; finish message reports delays
do
	local pj = site(0.999, 4)
	pj.dh = { w = 3, s = 2 }
	local s = state(pj)
	local log = {}
	RE.Tick(s, 1, log, clock)
	check("finished", pj.done == true)
	check("finish message has delays", log[1] and log[1]:find("after 5 hours of delays") ~= nil, log[1])
	local pj2 = site(0)
	RE.Tick(state(pj2), 1, {}, clock)
	check("old save gets dh default", type(pj2.dh) == "table" and pj2.dh.x == 0)
end

-- 5. skyLeft: game days left
do
	local pj = site(0.5, 2)
	check("left = 0.5 x 3 + 2 + 2", near(RE.Left(pj), 5.5), RE.Left(pj))
end

-- wave 2: skyHtml WHY texts and the delay line
do
	check("WHY texts for every reason", RE.WHY.rad:find("uninhabitable") ~= nil and RE.WHY.storm:find("Storm") ~= nil and RE.WHY.funds ~= nil and RE.WHY.mats ~= nil and RE.WHY.strike ~= nil and RE.WHY[""] ~= nil)
	local pj = { dh = { w = 2.4, s = 0, x = 5 } }
	local t, h = RE.Delays(pj)
	check("delay line", t == "weather 2 h, war 5 h" and near(h, 7.4), t)
	check("no delays: empty", RE.Delays({}) == "")
end

print(("realestate: %d passed, %d failed"):format(pass, fail))

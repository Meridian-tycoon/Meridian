-- Stub tests for Shared/Props.lua property-flip war factor (web flipWar, flipHit): war level x city damage (Civil.DmgLvl) x 0.9 for a live AI missile hit.
-- Props.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (fake script/require, controllable os.time).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_props.luau -a "$(cat roblox/src/shared/Props.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Props.lua source as an argument (see header)")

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
	return math.abs(a - b) < 1e-9
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local W = { lvl = 0 }
local D = { dl = {} }
local Mods = {
	GameData = Data,
	War = {
		Lvl = function()
			return W.lvl
		end,
	},
	Gov = {
		RentLaw = function()
			return 1
		end,
	},
	Civil = {
		DmgLvl = function(_, ci)
			return D.dl[ci] or 0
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
local f, err = loadstring(src, "=Props")
assert(f, err)
setfenv(f, env)
local P = f()

local ci = 1
local c = Data.Cities[ci]

-- 1. war level only
W.lvl = 3
check("war level 3", near(P.WarF({}, c, ci), 0.82))
W.lvl = 0
check("peace", P.WarF({}, c, ci) == 1)

-- 2. city damage: 1 - min(0.6, dmgLvl x 0.8)
D.dl[ci] = 0.25
check("damage 25% -> x0.8", near(P.WarF({}, c, ci), 0.8))
D.dl[ci] = 1
check("damage capped at -60%", near(P.WarF({}, c, ci), 0.4))
W.lvl = 4
check("war x damage", near(P.WarF({}, c, ci), 0.65 * 0.4))
W.lvl, D.dl[ci] = 0, nil

-- 3. live AI missile hit x0.9, expired hit ignored, other city ignored
local s = { aim = { h = { { city = ci, t = clock - 10, ["until"] = clock + 100, dmg = 0.06 } } } }
check("live hit", near(P.WarF(s, c, ci), 0.9))
check("Hit returns it", P.Hit(s, ci) ~= nil)
s.aim.h[1]["until"] = clock - 1
check("expired hit ignored", P.WarF(s, c, ci) == 1)
s.aim.h[1] = { city = ci + 1, t = clock, ["until"] = clock + 100 }
check("other city ignored", P.WarF(s, c, ci) == 1)
check("bad aim data ignored", P.WarF({ aim = { h = { "x", 3 } } }, c, ci) == 1 and P.WarF({ aim = 5 }, c, ci) == 1)

-- 4. it reaches the market index and the Why list
local s2 = { flip = { mk = { [tostring(ci)] = 1 }, sh = {} }, shops = {} }
local clean = P.Mk(s2, ci)
D.dl[ci] = 0.5
local hurt = P.Mk(s2, ci)
check("market index uses damage", near(hurt, math.clamp(clean * 0.6, 0.3, 1.7)), hurt / clean)
local war
for _, x in ipairs(P.Why(s2, ci)) do
	if x[1] == "⚔ War" then
		war = x[2]
	end
end
check("Why shows the damage as war", war ~= nil and near(war, -0.4), war)
D.dl[ci] = nil

print(("props: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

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
		Unh = function(_, ci)
			return D.unh ~= nil and D.unh[ci] == true
		end,
		DmgMult = function(_, ci)
			return D.dm ~= nil and D.dm[ci] or 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local DICE = { v = nil }
local fakeMath = setmetatable({
	random = function(a, b)
		if DICE.v ~= nil and a == nil then
			return DICE.v
		end
		return math.random(a, b)
	end,
}, { __index = math })
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath }, { __index = getfenv(1) })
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

-- 5. rent (web propIncome0 2256): none in an uninhabitable city, x dmgMult
do
	W.lvl = 0
	local pr = { k = "studio", city = ci, occ = true, pct = 100 }
	local s3 = { props = { pr } }
	local base = P.Income(s3)
	check("rent paid", base > 0 and near(base, P.AskRent(pr)), base)
	D.dm = { [ci] = 0.55 }
	check("rent x dmgMult", near(P.Income(s3), base * 0.55), P.Income(s3))
	D.unh = { [ci] = true }
	check("no rent in an uninhabitable city", P.Income(s3) == 0)
	D.unh, D.dm = nil, nil
end

-- 6. flipDay war damage odds (web 2510-2515): +3% at city damage >= 5%, +35% for a new AI missile hit (f.ah tracking)
do
	W.lvl = 0
	local function own()
		return { flip = { own = { { k = "studio", city = ci, c = 1 } }, mk = {}, sh = {}, dz = {}, pv = {}, list = {} } }
	end
	local k = "studio"
	for key in pairs(P.FLIP.T) do
		k = key
		break
	end
	local s4 = own()
	s4.flip.own[1].k = k
	DICE.v = 0.04 -- under 5%, over 3%... rolls a damage only if p > 0.04
	P.FlipDay(s4, {})
	check("peace, no damage: no hit", s4.flip.own[1].c == 1)
	DICE.v = 0.025
	D.dl[ci] = 0.05
	local log = {}
	P.FlipDay(s4, log)
	check("city damage >= 5% adds 3%", s4.flip.own[1].c < 1 and #log >= 1, s4.flip.own[1].c)
	D.dl[ci] = 0.04
	local s5 = own()
	s5.flip.own[1].k = k
	P.FlipDay(s5, {})
	check("city damage under 5%: no extra odds", s5.flip.own[1].c == 1)
	D.dl[ci] = nil
	local s6 = own()
	s6.flip.own[1].k = k
	s6.aim = { h = { { city = ci, t = clock - 5, ["until"] = clock + 100 } } }
	DICE.v = 0.3
	P.FlipDay(s6, {})
	check("new AI missile hit adds 35%", s6.flip.own[1].c < 1, s6.flip.own[1].c)
	check("f.ah tracks the newest hit", s6.flip.ah == clock - 5, s6.flip.ah)
	local c1 = s6.flip.own[1].c
	P.FlipDay(s6, {})
	check("an old hit does not roll again", s6.flip.own[1].c == c1)
	DICE.v = nil
end

print(("props: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

-- Stub tests for Shared/Underground.lua (web UGJ 6496, arrest 6179, lawRisk/lawBribe 6176-6178, jail lawyer/bail 6187/6303, ugHeatTxt 6531).
-- Underground.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (controllable os.time and math.random; Life, Gov and Staff stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_underground.luau -a "$(cat roblox/src/shared/Underground.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Underground.lua source as an argument (see header)")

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

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local DICE = { q = {}, v = 0.5 }
local fakeMath = setmetatable({
	random = function(a, b)
		if a ~= nil then
			return a
		end
		if #DICE.q > 0 then
			return table.remove(DICE.q, 1)
		end
		return DICE.v
	end,
}, { __index = math })
local HEADS = {}
local Stubs = {
	GameData = Data,
	Life = {
		Income = function()
			return 0
		end,
		PRICE = { 0.6, 0.8, 1, 1.35, 1.8 },
		COL = function()
			return 1
		end,
	},
	Gov = {
		Law = function()
			return 1 -- normal police
		end,
	},
	Staff = {
		Has = function(_, k)
			return HEADS[k] ~= nil
		end,
		P = function(_, k)
			return HEADS[k] or 0
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Underground")
assert(f, err)
setfenv(f, env)
local UG = f()
local c = Data.Cities[1]

-- 1. hustles: the two renamed ones keep their keys and numbers (Mark, 2026-12-19: no gambling names)
do
	local a, b = UG.BY.cards, UG.BY.casino
	check("cards renamed", a and a.n == "Run a pop-up stall" and a.p == 120 and a.heat == 6 and a.ok == 0.85 and a.cd == 75 and a.sev == 8 and a.rep == 2)
	check("casino renamed", b and b.n == "Run an after-hours lounge" and b.p == 3000 and b.heat == 28 and b.ok == 0.65 and b.cd == 720 and b.sev == 36 and b.gang == 6)
	local bad = false
	for _, j in ipairs(UG.J) do
		local t = (j.n .. " " .. j.d .. " " .. j.reason):lower()
		if t:find("casino") or t:find("gambl") or t:find("card game") or t:find("dice") then
			bad = true
		end
	end
	check("no gambling words left in hustles", not bad)
	check("9 hustles", #UG.J == 9)
end

-- 2. lawRisk / lawBribe (web 6176-6178)
do
	check("lawRisk none", UG.LawRisk({ shops = {} }) == 1)
	check("lawRisk law firm x0.2", UG.LawRisk({ shops = { { k = "lawfirm" } } }) == 0.2)
	HEADS.law = 2
	check("lawRisk Legal head L2 x0.5", math.abs(UG.LawRisk({ shops = {} }) - 0.5) < 1e-9)
	HEADS.law = 5
	check("lawRisk floor 0.1", math.abs(UG.LawRisk({ shops = { { k = "lawfirm" } } }) - 0.02) < 1e-9)
	HEADS.law = nil
	check("lawBribe law firm 0.5", UG.LawBribe({ shops = { { k = "lawfirm" } } }) == 0.5 and UG.LawBribe({}) == 1)
end

-- 3. arrest: catch roll x lawRisk (not when pre), dev immunity in office, trip cancelled
do
	local s = { cash = 0, shops = { { k = "lawfirm" } } }
	DICE.q = { 0.2 } -- 0.2 > 0.55 x 0.2 = 0.11: not caught
	check("law firm cuts the catch chance", UG.Arrest(s, "x", 10, c) == false and s.jail == nil)
	DICE.q = { 0.2 }
	check("pre: lawRisk not applied", UG.Arrest(s, "x", 10, c, true) == true and s.jail ~= nil)
	check("law firm halves the sentence", s.jail and math.abs((s.jail["until"] - clock) / 3600 - 5) < 0.01)
	local t = { cash = 0, shops = {}, trip = { arr = clock + 600 } }
	DICE.q = { 0 }
	check("arrest cancels a trip", UG.Arrest(t, "x", 10, c) == true and t.trip == nil and t.jail.lawyer == 0)
	local d = { cash = 0, shops = {}, devp = true, pol = { r = 3, c = c.country } }
	DICE.q = { 0 }
	check("dev in office is immune (s.devp)", UG.Arrest(d, "x", 10, c, true) == false and d.jail == nil)
	local e = { cash = 0, shops = {}, pol = { r = 3, c = c.country } }
	DICE.q = { 0 }
	check("dev flag in office is immune", UG.Arrest(e, "x", 10, c, true, true) == false)
	local g = { cash = 0, shops = {}, devp = true, pol = { r = -1 } }
	DICE.q = { 0 }
	check("dev out of office can be arrested", UG.Arrest(g, "x", 10, c) == true)
end

-- 4. bail and lawyer appeal with lawBribe (web jailHtml 6187, handler 6303)
do
	local function jailed(extra)
		local s = { cash = 1e6, shops = {}, jail = { ["until"] = clock + 10 * 3600, city = c.name, reason = "x", bail = 10000, lawyer = 0 } }
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		return s
	end
	local s = jailed({ shops = { { k = "lawfirm" } } })
	local bl, lc = UG.Fees(s)
	check("fees with a law firm", bl == 5000 and lc == 2000, bl .. " " .. lc)
	check("bail charges the discounted fee", UG.Act(s, "bail") == true and s.cash == 1e6 - 5000 and s.jail == nil)
	local a = jailed()
	DICE.q = { 0.5 }
	local ok, msg = UG.Act(a, "lawyer")
	check("appeal won", ok == true and msg == "Your lawyer got the sentence cut", msg)
	check("appeal cuts time to 40% and halves bail", math.abs((a.jail["until"] - clock) - 0.4 * 36000) < 1 and a.jail.bail == 5000 and a.cash == 1e6 - 4000)
	ok, msg = UG.Act(a, "lawyer")
	check("one appeal per sentence", ok == false and a.cash == 1e6 - 4000, msg)
	local b = jailed()
	DICE.q = { 0.6 }
	ok, msg = UG.Act(b, "lawyer")
	check("appeal denied still pays and uses the try", ok == true and msg:find("^Appeal denied") ~= nil and b.jail.lawyer == 1 and b.jail.bail == 10000 and b.cash == 1e6 - 4000, msg)
	local p = jailed({ cash = 100 })
	check("lawyer needs the cash", UG.Act(p, "lawyer") == false and p.jail.lawyer == 0)
end

-- 5. heat countdown (web ugHeatTxt)
do
	check("heat clear", (UG.HeatTxt({ heat = 0.2, t = clock }, clock)) == "Heat 0% · all clear")
	local t = UG.HeatTxt({ heat = 50, t = clock }, clock)
	check("heat 50: clear in 1h 0m", t == "Heat 50% · clear in 1h 0m 00s · arrest risk eases in 20m 24s · the higher it is, the likelier an arrest", t)
	local t2 = UG.HeatTxt({ heat = 100, t = clock - 1800 }, clock)
	check("heat cools while away", t2:find("^Heat 75%% · clear in 1h 30m 00s · high arrest risk drops in 10m 48s") ~= nil, t2)
end

-- 6. hustle city = where you stand (web ugCity)
do
	check("city from s.loc", select(2, UG.City({ loc = { city = 3 }, home = { city = 2 } })) == 3)
	check("no loc: home city", select(2, UG.City({ home = { city = 2 } })) == 2)
end

-- wave 5: Justice log lines (web logCrime 6183-6184)
do
	local s = { cash = 0, shops = {}, job = { k = "x", city = 1 }, log = { "a", "b", "c" } }
	DICE.q = { 0 }
	UG.Arrest(s, "arms trafficking", 36, c, true)
	check("Justice: arrest line", s.log[1]:find("^Justice: Arrested in " .. c.name .. " for arms trafficking") ~= nil, s.log[1])
	check("Justice: lost job line (sentence > 24 h)", s.log[2] == "Justice: You lost your job while in prison" and s.job == nil and #s.log == 3)
	local s2 = { cash = 0, shops = {}, job = { k = "x", city = 1 } }
	DICE.q = { 0 }
	UG.Arrest(s2, "x", 5, c, true)
	check("short sentence keeps the job, one line", s2.job ~= nil and #s2.log == 1)
end
-- 6. UG.Act catches heat/jail up first (web ugTick in ugAct, PR #1094)
do
	local s = { cash = 1e6, shops = {}, ug = { heat = 80, rep = 0, cd = {}, turf = {}, t = clock - 3600, earned = 0 }, jail = { ["until"] = clock - 10, city = "x", reason = "x", bail = 1, lawyer = 0 } }
	local ok = UG.Act(s, "bail")
	check("act cools heat to now", math.abs(s.ug.heat - 30) < 0.01 and s.ug.t == clock, s.ug.heat)
	check("act releases a served sentence first", ok == false and s.jail == nil)
	check("release line queued for next tick", s.ug.pend and s.ug.pend[1]:find("served") ~= nil)
	local log = {}
	UG.Tick(s, log)
	check("queued line comes out once", #log == 1 and s.ug.pend == nil)
end
print(("underground: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

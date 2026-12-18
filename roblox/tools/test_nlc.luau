-- Stub tests for the nuclear licence gate on uranium (web OP uramine gate:"uranium", runIndustry, site build, nlcNeed):
-- the Uranium mine and plants that burn uranium make nothing and cannot be built without the World Council licence.
-- Economy.lua and Intel.lua read game/script at load and the luau CLI sandboxes required modules, so their sources are
-- passed in as arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_nlc.luau -a "$(cat roblox/src/shared/Economy.lua)" "$(cat roblox/src/shared/Intel.lua)"
local ecoSrc, intelSrc = ...
assert(type(ecoSrc) == "string" and #ecoSrc > 1000, "pass Economy.lua source as the first argument (see header)")
assert(type(intelSrc) == "string" and #intelSrc > 1000, "pass Intel.lua source as the second argument (see header)")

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

local Mods = {
	GameData = Data,
	Config = { DaySeconds = 60, NoDepositOutput = 0.5 },
	Council = {
		Up = function()
			return 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local fakeGame = {
	GetService = function()
		return {
			WaitForChild = function()
				return Shared
			end,
		}
	end,
}
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, game = fakeGame }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
Mods.Intel = load(intelSrc, "Intel")
local E = load(ecoSrc, "Economy")
Mods.Economy = E

-- the gate field is exported from the web OP table
local um, nuc, coal = E.OpByKey.uramine, E.OpByKey.nuclear, E.OpByKey.powerplant
check("uramine exported", um ~= nil)
check("uramine gate exported", um and um.gate == "uranium", um and um.gate)
check("NeedsNlc uramine", E.NeedsNlc(um))
check("NeedsNlc nuclear plant (burns uranium)", E.NeedsNlc(nuc))
check("NeedsNlc coal plant false", not E.NeedsNlc(coal))

-- a city with a uranium deposit (any city works: no deposit = half output)
local ci = 1
for i, c in ipairs(Data.Cities) do
	if table.find(c.deposits, "uranium") then
		ci = i
		break
	end
end

-- no licence: nothing made, nothing used, why-text set, upkeep still due
do
	local s = {}
	local b = { op = "uramine", city = ci, level = 1 }
	local stock = {}
	local made, up = E.RunDay(b, stock, 1, nil, s)
	check("no licence: uramine makes nothing", (stock.uranium or 0) == 0 and next(made) == nil, stock.uranium)
	check("no licence: why text", b.why == "Needs a nuclear licence", b.why)
	check("no licence: upkeep still due", up > 0, up)
	check("no licence: build refused", E.NlcWhy(um, s, false) ~= nil)
	local p = { op = "nuclear", city = ci, level = 1 }
	local st = { uranium = 100 }
	E.RunDay(p, st, 1, nil, s)
	check("no licence: nuclear plant burns no uranium", st.uranium == 100, st.uranium)
	check("no licence: nuclear plant makes no power", (st.power or 0) == 0, st.power)
	check("no licence: nuclear plant why", p.why == "Needs a nuclear licence", p.why)
	-- other sites unaffected
	local cb = { op = "powerplant", city = ci, level = 1 }
	local cs = { coal = 1000 }
	E.RunDay(cb, cs, 1, nil, s)
	check("coal plant still runs", (cs.power or 0) > 0, cs.power)
	check("coal plant no why", cb.why == nil, cb.why)
	check("coal plant build allowed", E.NlcWhy(coal, s, false) == nil)
end

-- licence ok (s.nlc), World Council Leader, dev account: production runs and the why clears
for _, case in ipairs({
	{ "licence", { nlc = "ok" }, false },
	{ "council leader", { wcl = { at = 1 } }, false },
	{ "dev flag s.devp", { devp = true }, false },
	{ "dev account", {}, true },
}) do
	local name, s, dev = case[1], case[2], case[3]
	local b = { op = "uramine", city = ci, level = 1, why = "Needs a nuclear licence" }
	local stock = {}
	E.RunDay(b, stock, 1, nil, s, dev)
	check(name .. ": uramine produces", (stock.uranium or 0) > 0, stock.uranium)
	check(name .. ": why cleared", b.why == nil, b.why)
	check(name .. ": build allowed", E.NlcWhy(um, s, dev) == nil)
end

-- old saves with no nlc field and no state at all keep working
check("nil state: no gate", E.NlcWhy(um, nil, false) == nil)

print(("nlc: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_nlc failed")
end

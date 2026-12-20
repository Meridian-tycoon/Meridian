-- Stub tests for Shared/Research.lua government techs (web canResearch 1530, colGov 14567, spDev 14321, shpTechWhy 16415, glxNeed 16091).
-- Research.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (Gov stubbed). Main.server.lua (optional 2nd argument) is checked for
-- the dev flag on the research remote.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_research.luau -a "$(cat roblox/src/shared/Research.lua)" "$(cat roblox/src/server/Main.server.lua)"
local src, serverSrc = ...
assert(type(src) == "string" and #src > 1000, "pass Research.lua source as an argument (see header)")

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

local Stubs = { GameData = Data, Gov = { RPermit = function() return true end } }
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
local f, err = loadstring(src, "=Research")
assert(f, err)
setfenv(f, env)
local R = f()
local K = R.ByKey

local function save(techs, extra)
	local s = { cash = 1e15, rp = 1e8, tech = {} }
	for _, k in ipairs(techs) do
		s.tech[k] = true
	end
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end
local GOV = { r = 2, c = "Canada" }

-- 1. marsciv: government only, no extra need
do
	local s = save({ "spaceport", "lunar" })
	check("marsciv without office: gov", R.State(s, K.marsciv) == "gov")
	check("marsciv refused message", select(2, R.Buy(s, "marsciv")) == "Needs a government: hold an office first")
	check("no 'coming to Roblox' text", not src:find("coming to Roblox"))
	s.pol = { r = -1 }
	check("lost office: still gov", R.State(s, K.marsciv) == "gov")
	s.pol = GOV
	check("in office: open", R.State(s, K.marsciv) == "open")
	local ok, msg = R.Buy(s, "marsciv")
	check("in office: researched", ok == true and s.tech.marsciv == true and msg == "Mars Civilization researched. Humanity is multi-planetary.", msg)
	local d = save({ "spaceport", "lunar" })
	check("dev flag: open without office", R.State(d, K.marsciv, true) == "open" and (R.Buy(d, "marsciv", true)))
	check("s.devp: open without office", R.State(save({ "spaceport", "lunar" }, { devp = true }), K.marsciv) == "open")
	check("asteroid (no gov) after marsciv", R.State(save({ "marsciv", "deepmine" }), K.asteroid) == "open")
end

-- 2. deepspace: Command Station level 3+ and 3 surveyed systems (web shpTechWhy)
do
	local s = save({ "marsciv" }, { pol = GOV })
	check("deepspace no station", R.State(s, K.deepspace) == "need" and R.Need(s, "deepspace") == "Command Station level 3+")
	s.deep = { lv = 3, sys = { ["1"] = 2, ["2"] = 1 } }
	check("deepspace 1 surveyed", R.Need(s, "deepspace") == "3 surveyed systems (1 so far)", R.Need(s, "deepspace"))
	check("deepspace why text", select(2, R.Buy(s, "deepspace")) == "Needs 3 surveyed systems (1 so far)")
	s.deep.sys["2"], s.deep.sys["3"] = 2, 2
	check("deepspace open", R.State(s, K.deepspace) == "open")
	check("deepspace gov first", R.State(save({ "marsciv" }, { deep = s.deep }), K.deepspace) == "gov")
end

-- 3. spacewar: gov only; gate techs: station level 6 / 8 / 10 (web glxNeed)
do
	local s = save({ "marsciv", "deepspace" }, { pol = GOV, deep = { lv = 5 } })
	check("spacewar open in office", R.State(s, K.spacewar) == "open")
	s.tech.spacewar = true
	check("gatedrive needs level 6", R.State(s, K.gatedrive) == "need" and R.Need(s, "gatedrive") == "Command Station level 6+")
	s.deep.lv = 6
	check("gatedrive open at 6", R.State(s, K.gatedrive) == "open")
	s.tech.gatedrive = true
	check("deepgate needs 8", R.Need(s, "deepgate") == "Command Station level 8+")
	s.deep.lv, s.tech.deepgate = 10, true
	check("fargate open at 10", R.State(s, K.fargate) == "open")
	check("locked before the earlier steps", R.State(save({}, { pol = GOV }), K.fargate) == "locked")
end

if type(serverSrc) == "string" then
	check("server passes the dev flag", serverSrc:find("Research.Buy%(s, k, Economy.IsDev%(player%)%)") ~= nil)
	check("Mars crew ship still gated on marsciv", serverSrc:find('Research.Has%(s, "marsciv"%)') ~= nil)
end

print(("research: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

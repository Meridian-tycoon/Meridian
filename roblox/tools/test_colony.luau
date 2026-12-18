-- Stub tests for Shared/Colony.lua Mars colony sites (web COLP.mars, TFCFG.site, tfPct, tfMs, tfOpen, tfCheck, index.html ~14550-14726).
-- Colony.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (Mars stubbed with its TF.goal).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_colony.luau -a "$(cat roblox/src/shared/Colony.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Colony.lua source as an argument (see header)")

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

local Stubs = { GameData = Data, Mars = { TF = { goal = 5e14, min = 1e10, ms = { 25, 50, 75, 100 } } } }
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
local f, err = loadstring(src, "=Colony")
assert(f, err)
setfenv(f, env)
local CO = f()

check("Mars sites API exists", type(CO.MARS) == "table" and type(CO.TfCheck) == "function" and type(CO.MarsOpen) == "function")
if type(CO.TfCheck) == "function" then
	check("16 Mars sites with ores (web COLP.mars)", #CO.MARS.sites == 16 and CO.MARS.sites[1][1] == "Olympus Mons" and CO.MARS.sites[1][2] == "mbas" and CO.MARS.sites[16][1] == "Amazonis Planitia")
	local goal = 5e14
	local s = { cash = 0 }
	local log = {}
	check("no terraforming: nothing, no save fields made", CO.TfCheck(s, log) == 0 and #log == 0 and s.col == nil and s.mb == nil)
	check("sites 1-12 open from the start", CO.MarsOpen(s, 1) and CO.MarsOpen(s, 12))
	check("sites 13-16 closed at 0%", not CO.MarsOpen(s, 13) and not CO.MarsOpen(s, 16))
	check("unknown site closed", not CO.MarsOpen(s, 17) and not CO.MarsOpen(s, 0))
	s.mb = { tf = goal * 0.3 }
	check("30%: one milestone", CO.TfMs(s) == 1 and math.abs(CO.TfPct(s) - 30) < 1e-9)
	check("30%: Acidalia open, Chryse closed", CO.MarsOpen(s, 13) and not CO.MarsOpen(s, 14))
	local n = CO.TfCheck(s, log)
	check("news line for 25%", n == 1 and log[1] == "🌱 Mars terraforming hit 25%: Acidalia Planitia is open for colonies", log[1])
	check("announced once", CO.TfCheck(s, log) == 0 and #log == 1 and s.col.tfs == 1)
	s.mb.tf = goal * 2
	n = CO.TfCheck(s, log)
	check("jump to 100%: three more lines, in order", n == 3 and log[2]:find("50%%: Chryse Planitia") ~= nil and log[3]:find("75%%: Isidis Planitia") ~= nil and log[4]:find("100%%: Amazonis Planitia") ~= nil, log[4])
	check("all sites open at 100%", CO.MarsOpen(s, 16) and CO.TfPct(s) == 100)
	local bad = { col = { tfs = "junk", ms = {}, list = {} }, mb = { tf = 0 / 0 } }
	check("corrupted values are safe", CO.TfCheck(bad, {}) == 0 and CO.TfPct(bad) == 0)
	local t = { col = { ms = {}, list = {}, seq = 0 }, mb = { tf = goal * 0.5 } }
	local tl = {}
	CO.Tick(t, tl, function()
		return {}
	end)
	check("the colony tick checks milestones", #tl == 2 and t.col.tfs == 2)
end

print(("colony: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

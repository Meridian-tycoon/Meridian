-- Stub tests for Shared/MissionCtl.lua (web spDraw Overview KPIs and the Fleet orbit table, wave 14).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_missionctl.luau -a "$(cat roblox/src/shared/MissionCtl.lua)"
local src = ...
local f = assert(loadstring(src, "=MissionCtl"))
setfenv(f, setmetatable({ script = { Parent = {} } }, { __index = getfenv(1) }))
local M = f()
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1; print("FAIL " .. n .. " :: " .. tostring(x)) end
end
local SP = {
	Ports = function() return { { c = 3, n = 1, st = { launches = 2.6 } }, { c = 4, n = 2, st = { launches = 1.2 } } } end,
	Hp = function(x) return x.hp end,
	Rate = function() return 1.5 end,
	Eta = function() return 0.4 end,
	Fail = function() return 0.03 end,
}
local s = { sats = 7, space = { fl = { { id = 1, hp = 0 }, { id = 2, hp = 50 } }, log = { { ok = true }, { ok = false }, { ok = true } }, inc = 99 } }
local K = M.Kpis(s, SP, 1000)
check("ready floors per port", K.ready == 3, K.ready)
check("worn count", K.worn == 1)
check("bonus 0.5 each", K.bon == 3.5)
check("log ok/total", K.ok == 2 and K.logN == 3)
check("bonus cap 50", M.Kpis({ sats = 500 }, SP, 0).bon == 50)
check("old save", M.Kpis({}, SP, 0).sats == 0)
local r = M.FleetRow({ id = 5, t = "eo", o = 4, at = 1000 - 7200, hp = 33.4 }, SP, 1000)
check("orbit from SATORB (o mod 3)", r.orbit == "28.5° · 110 min", r.orbit)
check("age in game days", r.age == "2.0", r.age)
check("health rounded", r.hp == 33)
check("UI exists", type(M.UI) == "function")
do -- web spDraw Player space programs
	local L = M.PlayerProgs(1, { { u = 1, n = "Me", sa = 9 }, { u = 2, n = "Ann", sa = 2 }, { u = 3, n = "Bo", sa = 0 }, { u = 4, n = "Cy", sa = 5 }, { u = 2, n = "Ann", sa = 4 }, { n = "x", sa = 3 } })
	check("player programs: not me, no zero, merged, sorted", #L == 2 and L[1].u == 4 and L[2].u == 2 and L[2].sa == 4)
	local many = {}
	for i = 1, 40 do
		many[i] = { u = 100 + i, n = "P", sa = i }
	end
	check("player programs: at most 30", #M.PlayerProgs(0, many) == 30 and M.PlayerProgs(0, many)[1].sa == 40)
	check("player programs: empty", #M.PlayerProgs(0, nil) == 0)
end
print(("missionctl: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

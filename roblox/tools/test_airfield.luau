-- Stub tests for Shared/Airfield.lua (web AIRF, afBuy, afStrike, afSpy, afLift, afDrop): dev-only Aurora airfield.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_airfield.luau -a "$(cat roblox/src/shared/Airfield.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Airfield.lua source as an argument (see header)")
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
local NOW = 1.8e9
local posted = {}
local Stubs = {
	GameData = Data,
	Army = {
		M = function(s)
			s.pol = s.pol or { r = -1 }
			s.pol.mil = s.pol.mil or { strikes = {}, wars = {} }
			return s.pol.mil
		end,
		W = { msl = { i = "🚀", days = 2, city = 0.15 }, nuke = { i = "☢", days = 5, city = 0.85 }, hbomb = { i = "💥", days = 10, city = 1 } },
		WC = { ownHit = 0.5 },
		Enemy = function()
			return 1234
		end,
	},
	Civil = {
		DmgLvl = function(s, ci)
			local e = s.dmg and s.dmg[tostring(ci)]
			return e and e.l0 or 0
		end,
		Unh = function(s, ci)
			return ci == 7
		end,
	},
	Pulse = { Strike = function(_, k, f, ci, _, nm) table.insert(posted, { k = k, f = f, ci = ci, nm = nm }) return true end },
	Underground = { Jailed = function(s) return s.jail == true end },
}
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n)
	return assert(Stubs[n], "unstubbed " .. tostring(n))
end
local f = assert(loadstring(src, "=Airfield"))
setfenv(f, env)
local F = f()
local function ctx(dev, dt)
	return { dev = dev, now = NOW + (dt or 0) }
end
local ci = 1
local cn = Data.Cities[ci]
local s = { cash = 1e12 }
check("non-dev refused", F.Act(s, ctx(false), "buy", "pl", "b2") == false and s.cash == 1e12 and s.ant == nil)
check("bad item refused", F.Act(s, ctx(true), "buy", "pl", "zz") == false and s.cash == 1e12)
check("b2 before buying refused", F.Act(s, ctx(true), "b2", ci, "conv") == false)
check("buy B-2 once", F.Act(s, ctx(true), "buy", "pl", "b2") and s.cash == 1e12 - 80e9 and s.ant.af.pl.b2 == 1)
check("already owned", F.Act(s, ctx(true), "buy", "pl", "b2") == false and s.cash == 1e12 - 80e9)
check("no warhead refused", F.Act(s, ctx(true), "b2", ci, "conv") == false)
F.Act(s, ctx(true), "buy", "wh", "conv")
F.Act(s, ctx(true), "buy", "wh", "conv")
check("warheads stack", s.ant.af.wh.conv == 2 and s.cash == 1e12 - 80e9 - 100e6)
local ok = F.Act(s, ctx(true), "b2", ci, "conv", 3)
local st = s.pol.mil.strikes
check("no coating: 1 warhead per sortie", ok and s.ant.af.wh.conv == 1 and #st == 1 and st[1].from == "an unknown origin" and st[1].foe == nil)
check("shared feed shows Unknown", posted[1] and posted[1].nm == "Unknown" and posted[1].f == "an unknown origin")
check("cooldown 10 min", F.Act(s, ctx(true, 599), "b2", ci, "conv") == false and F.Act(s, ctx(true, 600), "b2", ci, "conv") == true)
s.cash = 1e12
F.Act(s, ctx(true), "buy", "wh", "nuke")
s.loc = { city = ci }
check("nuke on the city you're in refused", F.Act(s, ctx(true, 5000), "b2", ci, "nuke") == false and s.ant.af.wh.nuke == 1)
s.bunk = { inb = true, city = ci }
check("inside the bunker it's allowed", F.Act(s, ctx(true, 5000), "b2", ci, "nuke") == true)
-- crew halves cooldowns
F.Act(s, ctx(true), "buy", "up", "crew")
F.Act(s, ctx(true), "buy", "pl", "sr71")
check("spy needs a country", F.Act(s, ctx(true), "spy", "Nowhere-land") == false)
check("spy report", F.Act(s, ctx(true), "spy", cn.country) and s.ant.af.spy.str == 1234 and s.ant.af.spy.cities >= 1)
check("spy cooldown halved (150 s)", F.Act(s, ctx(true, 149), "spy", cn.country) == false and F.Act(s, ctx(true, 150), "spy", cn.country) == true)
-- C-130
s.cash = 1e12
F.Act(s, ctx(true), "buy", "pl", "c130")
check("uninhabitable refused", F.Act(s, ctx(true), "lift", 7) == false)
s.jail = true
check("jail refused", F.Act(s, ctx(true), "lift", 2) == false)
s.jail = nil
check("lift takes 20 s", F.Act(s, ctx(true), "lift", 2) and s.loc.city == ci)
F.Tick(s, {}, ctx(true, 10))
check("not landed at 10 s", s.loc.city == ci)
local log = {}
F.Tick(s, log, ctx(true, 20))
check("landed at 20 s", s.loc.city == 2 and #log == 1 and s.ant.af.lift == nil)
F.Act(s, ctx(true), "buy", "up", "tank")
check("tanker: instant", F.Act(s, ctx(true), "lift", 3) and s.loc.city == 3)
check("drop needs damage", F.Act(s, ctx(true), "drop", 4) == false)
s.dmg = { ["4"] = { l0 = 0.5, t = 0 } }
check("drop rebuilds 65%", F.Act(s, ctx(true), "drop", 4) and math.abs(s.dmg["4"].l0 - 0.175) < 1e-9 and s.dmg["4"].t == NOW)
check("drop cooldown halved (450 s)", F.Act(s, ctx(true, 449), "drop", 4) == false)
check("old save without ant ticks", pcall(F.Tick, { cash = 0 }, {}, ctx(true)))
print(("airfield: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

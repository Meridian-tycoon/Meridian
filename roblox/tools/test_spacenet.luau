-- Stub tests for Shared/SpaceNet.lua (Moon PvP registry, web colWhy/colArrive assault rules, colAlerts; shared Mars list record) with the
-- real Shared/Colony.lua: founding claims a free site once, a held site refuses, assault needs war, win takes level and upgrades, a
-- repelled assault halves the defender's garrison exactly once (lost answers re-run the transform), the defender loses the site from
-- its own save, alerts once, landings wait for the shared outcome.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_spacenet.luau -a "$(cat roblox/src/shared/SpaceNet.lua)" "$(cat roblox/src/shared/Colony.lua)"
local srcN, srcC = ...
assert(type(srcN) == "string" and type(srcC) == "string" and #srcC > 1000, "pass sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local mods = { GameData = Data, Mars = { TF = { goal = 5e14 }, K = {}, ORDER = {} } }
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) return assert(mods[n], n) end }, { __index = _G })
local fC = assert(loadstring(srcC))
setfenv(fC, env)
mods.Colony = fC()
local fN = assert(loadstring(srcN))
setfenv(fN, env)
local N = fN()
local CO = mods.Colony
local now = os.time()
-- a site with no AI agency ever
local free
for i = 1, #CO.SITES do
	if not CO.AiAt(i) then
		free = i
		break
	end
end
assert(free, "no AI-free site")
local function gov(c, uid)
	local s = { cash = 0, pol = { r = 2, c = c }, col = { ms = {}, list = {}, seq = 0, tourists = 0 }, wars = {} }
	return s
end
local uids = {}
CO.UidOf = function(s)
	return uids[s]
end
local A, B = gov("France"), gov("Japan")
uids[A], uids[B] = 1, 2
local d = N.Norm(nil)
-- A founds the free site
table.insert(A.col.ms, { id = 1, site = free, t = "found", at = now - 20000, eta = now - 1, c = "France", u = "armored", n = 0, atk = 0 })
local out = N.Pass(d, A, 1, "Ann", now, false)
check("found ok", out[1] and out[1].k == "ok" and d.s[tostring(free)].u == 1)
-- lost answer: re-run on the same doc gives the same outcome, no second claim
local again = N.Settle(d, A.col.ms[1], 1, "Ann", now, false)
check("found idempotent", again.k == "ok")
-- landing waits while live and unresolved, then lands from m.res
CO.Live = true
local m1 = A.col.ms[1]
local saved = m1.res
CO.Tick(A, {}, function() return {} end)
check("waits unresolved", #A.col.list == 0)
m1.res = out[1]
local log = {}
CO.Tick(A, log, function() return {} end)
check("founded from res", #A.col.list == 1 and A.cash == CO.C.grant)
-- B can't found it; sees it held
CO.Reg = d.s
check("held for B", CO.Held(B, free) ~= nil and CO.Held(A, free) == nil)
check("B found refused", CO.Why(B, free, "found", { launches = 9, robots = 9, electronics = 99, fuel = 999 }, true):find("already held") ~= nil)
local inv = { launches = 9, armored = 99, drones = 99 }
check("assault needs war", CO.Why(B, free, "assault", inv, true, "armored", 1):find("Declare war") ~= nil)
B.wars = { { a = "France", b = "Japan", l = 4 } }
check("assault at war ok", CO.Why(B, free, "assault", inv, true, "armored", 1) == "")
-- A publishes a garrison
local x = A.col.list[1]
x.gar.armored = 10
N.Pass(d, A, 1, "Ann", now, false)
local def = d.s[tostring(free)].def
check("published def", def == CO.DefFull(x))
-- B assault (weak): repelled, garrison halved once even when the transform re-runs
local mB = { id = 1, site = free, t = "assault", at = now - 20000, eta = now - 1, c = "Japan", u = "drones", n = 2, atk = 10 }
B.col.ms = { mB }
local o1 = N.Pass(d, B, 2, "Bo", now, false)
check("repelled", o1[1].k == "lost" and o1[1].pvp and d.s[tostring(free)].hv == 1 and d.s[tostring(free)].g.armored == 5)
local o2 = N.Pass(d, B, 2, "Bo", now, false)
check("repel once", o2[1].k == "lost" and d.s[tostring(free)].hv == 1 and d.s[tostring(free)].g.armored == 5)
-- A's pass before applying keeps the halved entry; apply halves the save once
N.Pass(d, A, 1, "Ann", now, false)
check("entry kept halved", d.s[tostring(free)].g.armored == 5)
log = {}
check("apply halves", N.Apply(A, d.s, 1, now, log) and x.gar.armored == 5 and #log == 1)
check("apply once", not N.Apply(A, d.s, 1, now, {}) and x.gar.armored == 5)
-- B strong assault: wins with level and upgrades
x.up.turret = 2
N.Pass(d, A, 1, "Ann", now, false)
local mB2 = { id = 2, site = free, t = "assault", at = now - 20000, eta = now - 1, c = "Japan", u = "armored", n = 16, atk = 240 }
B.col.ms = { mB2 }
local o3 = N.Pass(d, B, 2, "Bo", now, false)
check("win", o3[2].k == "ok" and d.s[tostring(free)].u == 2 and o3[2].up.turret == 2)
check("win idempotent", N.Settle(d, mB2, 2, "Bo", now, false).k == "ok")
CO.Reg = d.s
uids[B] = 2
mB2.res = o3[2]
CO.Tick(B, {}, function() return {} end)
check("B owns", #B.col.list == 1 and B.col.list[1].up.turret == 2 and B.col.list[1].gar.armored == 16)
log = {}
check("A loses from its own save", N.Apply(A, d.s, 1, now, log) and #A.col.list == 0 and log[1]:find("fell to Japan") ~= nil)
-- A's later pass never steals B's entry
N.Pass(d, A, 1, "Ann", now, false)
check("no steal", d.s[tostring(free)].u == 2)
-- dev colony protected
d.s[tostring(free)].d = 1
uids[A] = 1
A.wars = { { a = "France", b = "Japan", l = 4 } }
check("dev protected", CO.Why(A, free, "assault", inv, true, "armored", 1):find("protected") ~= nil)
-- alerts once
local as = { { id = "1:9", c = "France", u = 1, site = free, eta = now + 600, atk = 50 } }
log = {}
N.Alerts(B, d.s, as, 2, now, log)
N.Alerts(B, d.s, as, 2, now, log)
check("alert once", #log == 1)
-- assault flight posted
A.col.ms = { { id = 9, site = free, t = "assault", at = now, eta = now + 600, c = "France", u = "armored", n = 4, atk = 60 } }
check("due", N.Due(A, now))
N.Pass(d, A, 1, "Ann", now, false)
check("posted", #d.as >= 1 and d.as[#d.as].id == "1:9")
-- Mars record
check("mars none", N.MarsRec({ mb = { b = {} } }, 1, "x") == nil)
local r = N.MarsRec({ pol = { r = 2, c = "Chile" }, mb = { crew = {}, b = { { k = "hab" }, { k = "hab" }, { k = "solar" } } } }, 5, "Zed")
check("mars rec", r and r.c == "Chile" and r.k.hab == 2 and r.nb == 3 and N.MarsSig(r) == "Chile|hab2,solar1")
print(("spacenet: %d passed, %d failed"):format(pass, fail))

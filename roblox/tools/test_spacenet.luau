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
-- wave 10 fixes: war re-check at landing
do
	local d2 = N.Norm(nil)
	d2.s[tostring(free)] = { c = "France", u = 1, n = "Ann", lv = 2, def = 5, g = { armored = 4, drones = 0 }, up = {}, hv = 0 }
	local base = { site = free, t = "assault", at = now - 20000, eta = now - 1, c = "Japan", u = "armored", n = 16, atk = 240 }
	local function ms(id, wl, c)
		local m = table.clone(base)
		m.id, m.wl, m.c = id, wl, c or "Japan"
		return m
	end
	local r1 = N.Settle(d2, ms(31, { "Germany" }), 2, "Bo", now, false)
	check("peace -> held", r1.k == "held" and r1.why == "peace" and d2.s[tostring(free)].u == 1 and d2.s[tostring(free)].g.armored == 4)
	local r2 = N.Settle(d2, ms(32, { "France" }, "France"), 2, "Bo", now, false)
	check("own country -> held", r2.k == "held" and r2.why == "own" and d2.s[tostring(free)].u == 1)
	d2.s[tostring(free)].d = 1
	local r3 = N.Settle(d2, ms(33, { "France" }), 2, "Bo", now, false)
	check("dev -> held", r3.k == "held" and r3.why == "dev" and d2.s[tostring(free)].u == 1)
	d2.s[tostring(free)].d = nil
	local r4 = N.Settle(d2, ms(34, { "France" }), 2, "Bo", now, false)
	check("still at war -> fight", r4.k == "ok" and d2.s[tostring(free)].u == 2)
	-- the held assault lands as a failed landing: no colony, ship heads home
	local P = gov("Japan")
	uids[P] = 2
	local mh = ms(35, { "Germany" })
	mh.res = r1
	P.col.ms = { mh }
	local lg = {}
	CO.Tick(P, lg, function() return {} end)
	check("held assault returns home", #P.col.list == 0 and #P.col.ms == 1 and P.col.ms[1].ret and lg[1]:find("heads home") ~= nil, lg[1])
	-- CO.Send carries the war list
	local W = gov("Japan")
	W.wars = { { a = "Japan", b = "France", l = 4 }, { a = "Japan", b = "Peru", l = 1 } }
	local wl = CO.WarList(W)
	check("war list", table.find(wl, "France") ~= nil and table.find(wl, "Peru") == nil and table.find(wl, "Japan") == nil)
end
-- all repelled assaults remembered by mission id
do
	local d3 = N.Norm(nil)
	d3.s[tostring(free)] = { c = "France", u = 1, n = "Ann", lv = 2, def = 500, g = { armored = 40, drones = 0 }, up = {}, hv = 0 }
	local function ma(id)
		return { id = id, site = free, t = "assault", at = now - 20000, eta = now - 1, c = "Japan", u = "drones", n = 1, atk = 5, wl = { "France" } }
	end
	N.Settle(d3, ma(41), 2, "Bo", now, false)
	N.Settle(d3, ma(42), 2, "Bo", now, false)
	local e = d3.s[tostring(free)]
	check("two repels", e.hv == 2 and e.g.armored == 10)
	local again1 = N.Settle(d3, ma(41), 2, "Bo", now, false)
	check("older repel retry not twice", again1.k == "lost" and e.hv == 2 and e.g.armored == 10)
	for i = 50, 80 do
		N.Settle(d3, ma(i), 3, "Cy", now, false)
	end
	check("repel set capped", #e.hms == N.HMMAX)
end
-- sharded registry: per-site transform, merge, todo, legacy split
do
	local S = gov("France")
	S.col.list = { { s = free, c = "France", lv = 1, sup = 10, supAt = now, ore = 0, gar = { armored = 2, drones = 0 }, up = {}, hv = 0 } }
	local other = free % #CO.SITES + 1
	S.col.ms = { { id = 5, site = other, t = "assault", at = now, eta = now + 600, c = "France", u = "armored", n = 1, atk = 15, wl = {} } }
	local todo = N.Todo(S, now, {}, false)
	check("todo sites", #todo == 2 and table.find(todo, tostring(free)) and table.find(todo, tostring(other)))
	local sh, out = N.ShardPass(nil, tostring(free), S, 1, "Ann", now, false)
	check("shard own site only", sh.e and sh.e.u == 1 and #sh.as == 0)
	local sh2 = N.ShardPass(nil, tostring(other), S, 1, "Ann", now, false)
	check("shard flight only at its site", sh2.e == nil and #sh2.as == 1 and sh2.as[1].site == other)
	local sig = { [tostring(free)] = N.SiteSig(S.col.list[1], now) }
	S.col.ms = {}
	check("todo unchanged none", #N.Todo(S, now, sig, false) == 0)
	check("todo force", #N.Todo(S, now, sig, true) == 1)
	local doc = N.Norm(nil)
	N.Merge(doc, tostring(free), sh)
	N.Merge(doc, tostring(other), sh2)
	N.Merge(doc, tostring(other), sh2)
	check("merge", doc.s[tostring(free)].u == 1 and #doc.as == 1)
	local legacy = { s = { [tostring(free)] = { c = "France", u = 1 } }, as = { { id = "2:1", site = other, eta = now + 5 } } }
	local sp = N.Split(legacy)
	check("legacy split", sp[tostring(free)].e.u == 1 and #sp[tostring(other)].as == 1 and sp[tostring(other)].e == nil)
	check("legacy split nil", next(N.Split(nil)) == nil)
end
-- no founding grant before the registry is read (CO.Net, not CO.Live)
do
	CO.Live, CO.Net = false, true
	local F = gov("Chile")
	uids[F] = 7
	F.col.ms = { { id = 1, site = free, t = "found", at = now - 20000, eta = now - 1, c = "Chile", u = "armored", n = 0, atk = 0 } }
	CO.Tick(F, {}, function() return {} end)
	check("hold until live", #F.col.list == 0 and F.cash == 0 and #F.col.ms == 1)
	CO.Net = false
end
-- Mars record
check("mars none", N.MarsRec({ mb = { b = {} } }, 1, "x") == nil)
local r = N.MarsRec({ pol = { r = 2, c = "Chile" }, mb = { crew = {}, b = { { k = "hab" }, { k = "hab" }, { k = "solar" } } } }, 5, "Zed")
check("mars rec", r and r.c == "Chile" and r.k.hab == 2 and r.nb == 3 and N.MarsSig(r) == "Chile|hab2,solar1|0")
-- web mbPub b "k|lng|lat": positions ride in the record, and a read keeps only known kinds with sane numbers
r = N.MarsRec({ mb = { crew = {}, b = { { k = "hab", lng = 10.1234, lat = -5.5 }, { k = "solar" } } } }, 6, "Ann")
check("mars rec positions", #r.p == 1 and r.p[1] == "hab|10.12|-5.50" and N.MarsSig(r):sub(-2) == "|1", r.p[1])
mods.Mars.K.hab = { "Habitat dome" }
local ps = N.MarsPos({ "hab|10.12|-5.50", "evil|1|1", "hab|999|0", "hab|x|1", 5, "ics|-20|30" })
check("mars pos sanitised", #ps == 2 and ps[1].lng == 10.12 and ps[1].lat == -5.5 and ps[2].k == "ics", #ps)
local many = {}
for i = 1, 100 do many[i] = "hab|1|1" end
check("mars pos capped", #N.MarsPos(many) == N.MBPOS)
-- MARSP: clients get a compact capped copy, shared fairly between bases
local big = {}
for i = 1, 200 do
	local p = {}
	for j = 1, 60 do p[j] = { k = "hab", lng = j / 10, lat = -i / 10 } end
	big[i] = { u = i, c = "C;|x", n = "N\tm", p = p }
end
local packed = N.MarsPack(big)
local un = N.MarsUnpack(packed)
local tot = 0
for _, r in ipairs(un) do tot += #r.p end
check("marsp capped", tot == N.MBCLI and #un == 200 and #packed < 40000, tot .. " " .. #packed)
check("marsp roundtrip", un[3].u == 3 and un[3].c == "Cx" and un[3].n == "Nm" and un[3].p[2].lng == 0.2 and un[3].p[2].lat == -0.3)
un = N.MarsUnpack(N.MarsPack({ { u = 1, c = "A", n = "a", p = { big[1].p[1] } }, { u = 2, c = "B", n = "b", p = big[2].p } }, 20))
check("marsp leftovers go to big bases", #un[1].p == 1 and #un[2].p == 19)
check("marsp junk", #N.MarsUnpack("x\ty\n5\tA\tb\tevil|1|1") == 1 and #N.MarsUnpack(nil) == 0)
print(("spacenet: %d passed, %d failed"):format(pass, fail))

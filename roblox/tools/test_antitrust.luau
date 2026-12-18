-- Stub tests for Shared/Antitrust.lua (City Market Leader + antitrust probes) for a NON-dev account, plus the dev immunity.
-- Antitrust.lua and Gov.lua read `script.Parent` at load, and the luau CLI sandboxes required modules (frozen globals),
-- so their sources are passed in as arguments and loaded with loadstring + setfenv into a stub environment
-- (fake script/require, controllable os.time and math.random). GameData is a plain table and is required directly.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_antitrust.luau -a "$(cat roblox/src/shared/Antitrust.lua)" "$(cat roblox/src/shared/Gov.lua)"
local atSrc, govSrc = ...
assert(type(atSrc) == "string" and #atSrc > 1000 and type(govSrc) == "string" and #govSrc > 1000, "pass Antitrust.lua and Gov.lua sources as arguments (see header)")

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

-- ---------- controllable clock and dice ----------
local clock = 1.8e9
local R = { q = {}, seed = 12345 }
local function lcg()
	R.seed = (R.seed * 1103515245 + 12345) % 2147483648
	return R.seed / 2147483648
end
local function force(...)
	R.q = { ... }
end
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #R.q > 0 and table.remove(R.q, 1) or lcg()
		if a == nil then
			return v
		end
		if b == nil then
			a, b = 1, a
		end
		return a + math.floor(v * (b - a + 1))
	end,
}, { __index = math })
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })

-- ---------- stub modules ----------
local Biz = {}
for _, b in ipairs(Data.Biz) do
	Biz[b.key] = b
end
local flags = { law = false, leader = false }
local arrests = {}
local Stubs = {
	GameData = Data,
	Staff = {
		Has = function(_, k)
			return k == "law" and flags.law
		end,
		P = function()
			return 1
		end,
	},
	HQ = {
		Has = function()
			return false
		end,
		ShopProfit = function(_, x)
			return x.p or 100
		end,
	},
	Retail = {
		ByKey = Biz,
		Value = function(b, _, lv)
			return b.cost * (lv or 1)
		end,
	},
	Office = {
		P = function(s)
			s.polp = s.polp or { appr = 50 }
			return s.polp
		end,
		Leader = function()
			return flags.leader
		end,
	},
	Underground = {
		Arrest = function(s, why, sev, c, sure)
			table.insert(arrests, { why = why, sev = sev, city = c and c.name, sure = sure })
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
Stubs.Gov = load(govSrc, "Gov")
local Gov = Stubs.Gov
local AT = load(atSrc, "Antitrust")
local D = AT.D

-- ---------- helpers ----------
local CI = 1 -- Montréal, Canada
local C = Data.Cities[CI]
-- a non-dev player who owns every open (non company-only) business type in city CI: share = 100%
local function player(cash, party)
	local s = { cash = cash, shops = {}, nextId = 1 }
	for _, b in ipairs(Data.Biz) do
		if not b.co then
			table.insert(s.shops, { id = s.nextId, k = b.key, city = CI, level = 1, p = 100 })
			s.nextId += 1
		end
	end
	local g = Gov.G(s, C.country)
	g.party = party or "lab"
	g.favor = 0
	return s
end
local function expectedFine(s)
	local t = 0
	for _, x in ipairs(s.shops) do
		if x.city == CI then
			t += x.p or 100
		end
	end
	return math.floor(math.min(D.fineCap, math.max(AT.FINE_MIN, D.fineH * t)) + 0.5)
end
local function has(log, pat)
	for _, l in ipairs(log) do
		if string.find(l, pat, 1, true) then
			return true
		end
	end
	return false
end
-- open a probe through AT.Hour with forced dice: hourly odds roll, then the AI open roll
local function openProbe(s, dev)
	local log = {}
	force(0, 0)
	AT.Hour(s, log, dev)
	return log
end

-- ---------- 1. share and probe opened by AT.Hour ----------
do
	local s = player(1e7)
	check("share 100% with every open type", AT.Share(s, CI) == 1, AT.Share(s, CI))
	check("share >= D.probe", AT.Share(s, CI) >= D.probe)
	check("market leader + bonus", AT.Lead(s, CI) and AT.Mult(s, CI) == D.bonus)
	local log = openProbe(s, false)
	local m = s.ml
	check("probe opened (forced dice)", m and m.pr ~= nil)
	if m and m.pr then
		check("pr.city", m.pr.city == CI, m.pr.city)
		check("pr.n country", m.pr.n == C.country, m.pr.n)
		check("pr.at = now", m.pr.at == clock)
		check("pr.fine = 24 h of city income", m.pr.fine == expectedFine(s), m.pr.fine)
		check("pr.src default government", m.pr.src == "The " .. C.country .. " government", m.pr.src)
	end
	check("log note on open", has(log, "Antitrust: The " .. C.country .. " government opened an antitrust probe into you in " .. C.name), log[1])
	check("no second probe while one is open", (function()
		local pr = m.pr
		force(0, 0)
		AT.Hour(s, {}, false)
		return s.ml.pr == pr
	end)())

	-- seeded random: loop real hours until a probe opens (odds 6%/h * open 90%), waved-through sets a cooldown
	local s2 = player(1e7)
	R.q, R.seed = {}, 777
	local hours, waved = 0, 0
	local save = clock
	while not (s2.ml and s2.ml.pr) and hours < 2000 do
		local l = {}
		AT.Hour(s2, l, false)
		if has(l, "waved through") then
			waved += 1
		end
		clock += 3600
		hours += 1
	end
	check("seeded loop opens a probe", s2.ml and s2.ml.pr ~= nil, hours)
	print(("  seeded loop: probe after %d h (%d waved through)"):format(hours, waved))
	clock = save

	-- below D.probe: never opened
	local s3 = player(1e7)
	local n = 0
	for i = #s3.shops, 1, -1 do
		if n < math.ceil(#s3.shops * 0.5) then
			table.remove(s3.shops, i)
			n += 1
		end
	end
	check("share below D.probe", AT.Share(s3, CI) < D.probe, AT.Share(s3, CI))
	for _ = 1, 20 do
		force(0, 0)
		AT.Hour(s3, {}, false)
	end
	check("no probe below D.probe", s3.ml.pr == nil)

	-- AI waves it through: cooldown, no probe
	local s4 = player(1e7)
	local l4 = {}
	force(0, 0.99)
	AT.Hour(s4, l4, false)
	check("waved through: no probe", s4.ml.pr == nil)
	check("waved through: cooldown", s4.ml.cd[tostring(CI)] == clock + D.cd)
	check("waved through: log", has(l4, "waved through your dominance of " .. C.name))

	-- odds roll fails: nothing happens
	local s5 = player(1e7)
	force(0.99)
	AT.Hour(s5, {}, false)
	check("odds miss: no probe, no cooldown", s5.ml.pr == nil and next(s5.ml.cd) == nil)
end

-- ---------- 2. AT.Act "sell" ----------
do
	local s = player(1e6)
	s.shops[3].p = 1 -- weakest type
	local wk = s.shops[3].k
	local wn, other = 0, 0
	-- a second shop of the weakest type (sum still lowest)
	table.insert(s.shops, { id = 999, k = wk, city = CI, level = 2, p = 1 })
	-- same type in another city must not be sold
	table.insert(s.shops, { id = 1000, k = wk, city = 2, level = 1, p = 1 })
	for _, x in ipairs(s.shops) do
		if x.k == wk and x.city == CI then
			wn += 1
		end
	end
	openProbe(s, false)
	local k, label, cnt = AT.Weakest(s, CI)
	check("weakest picks the low-profit type", k == wk and cnt == wn, k)
	local cash0, n0 = s.cash, #s.shops
	local log = {}
	local ok, msg = AT.Act(s, "sell", false, log)
	check("sell ok", ok, msg)
	check("sell msg", msg == ("Probe closed: you sold your %s in %s"):format(label, C.name), msg)
	check("sold all shops of that type in the city", #s.shops == n0 - wn, #s.shops)
	for _, x in ipairs(s.shops) do
		if x.k == wk then
			other += 1
			check("other city's shop kept", x.city == 2)
		end
	end
	check("one shop of that type left (other city)", other == 1)
	check("sale cash = Retail.Value", s.cash - cash0 == Biz[wk].cost * 1 + Biz[wk].cost * 2, s.cash - cash0)
	check("probe closed", s.ml.pr == nil)
	check("cooldown after sell", s.ml.cd[tostring(CI)] == clock + D.cd)
	check("sell log note", has(log, "Antitrust: Probe closed: you sold"))
	check("act with no probe refused", select(2, AT.Act(s, "sell", false, {})) == "No antitrust probe open")
	-- brand shop is its own type and can be the weakest
	local b = player(1e6)
	table.insert(b.shops, { id = 500, k = "kiosk", cn = "Bean Co", city = CI, level = 1, p = 0 })
	local bk, bl = AT.Weakest(b, CI)
	check("brand is its own type for weakest", bk == "cb:Bean Co" and bl == "Bean Co", bk)
	check("unknown action refused", (function()
		openProbe(b, false)
		local ok2, m2 = AT.Act(b, "bogus", false, {})
		return not ok2 and m2 == "Unknown action" and b.ml.pr ~= nil
	end)())
end

-- ---------- 3. AT.Act "fine" ----------
do
	local s = player(1e7)
	openProbe(s, false)
	local f = s.ml.pr.fine
	local cash0 = s.cash
	local log = {}
	local ok, msg = AT.Act(s, "fine", false, log)
	check("fine ok", ok, msg)
	check("fine paid", s.cash == cash0 - f, cash0 - s.cash)
	check("fine recorded on gov atF", Gov.G(s, C.country).atF == f)
	check("fine msg", msg == ("antitrust fine of %s for your dominance of %s"):format(Gov.Money(f), C.name), msg)
	check("fine closes probe + cooldown", s.ml.pr == nil and s.ml.cd[tostring(CI)] == clock + D.cd)
	check("fine log note", has(log, "Antitrust: antitrust fine of"))

	local p = player(1e7)
	openProbe(p, false)
	local pf = p.ml.pr.fine
	p.cash = pf - 1
	local ok2, msg2 = AT.Act(p, "fine", false, {})
	check("fine refused when cash < fine", not ok2 and msg2 == "Need " .. Gov.Money(pf) .. " to pay the fine", msg2)
	check("refused fine: cash unchanged", p.cash == pf - 1)
	check("refused fine: probe still open", p.ml.pr ~= nil)
	check("refused fine: no cooldown", p.ml.cd[tostring(CI)] == nil)
end

-- ---------- 4. AT.Act "lobby" ----------
do
	-- dropped: no scandal (0.99), drop roll succeeds (0)
	local s = player(1e7)
	openProbe(s, false)
	local cost = Gov.LobbyCost(s, C.country)
	local cash0 = s.cash
	local log = {}
	force(0.99, 0)
	local ok, msg = AT.Act(s, "lobby", false, log)
	check("lobby dropped ok", ok, msg)
	check("lobby dropped msg", msg == ("Your lobbyists got the probe in %s dropped"):format(C.name), msg)
	check("lobby dropped: only lobby cost paid", s.cash == cash0 - cost, cash0 - s.cash)
	check("lobby counter", s.lobbied == 1)
	check("lobby dropped: probe closed + cooldown", s.ml.pr == nil and s.ml.cd[tostring(CI)] == clock + D.cd)
	check("lobby cost rises after lobbying", Gov.LobbyCost(s, C.country) > cost)

	-- backfire: scandal roll 0 < LobbyScan
	local b = player(1e7)
	openProbe(b, false)
	local bf = b.ml.pr.fine
	local bcost = Gov.LobbyCost(b, C.country)
	local scan = AT.LobbyScan(b, C.country)
	-- no HQ: 0.15, times LawRisk 0.2 because the player owns a law firm here
	check("LobbyScan no HQ, law firm = 0.15*0.2", math.abs(scan - 0.03) < 1e-9, scan)
	local g = Gov.G(b, C.country)
	g.appr = 50
	local bcash0 = b.cash
	arrests = {}
	local blog = {}
	force(0)
	local okb, msgb = AT.Act(b, "lobby", false, blog)
	local want = bcost * 2 + bf
	check("backfire ok", okb, msgb)
	check("backfire fine = 2*cost + probe fine", b.cash == bcash0 - bcost - want, bcash0 - b.cash)
	check("backfire msg", msgb == ("Lobbying the probe backfired: fined %s"):format(Gov.Money(want)), msgb)
	check("backfire approval -6", g.appr == 44, g.appr)
	check("backfire arrest", #arrests == 1 and arrests[1].why == "bribing officials" and arrests[1].sev == 12)
	check("backfire politics log", has(blog, "Politics: lobbying scandal in " .. C.country))
	check("backfire probe closed", b.ml.pr == nil)
	check("backfire atF", g.atF == want)

	-- failed: no scandal, drop roll fails -> pays probe fine (auto, capped at cash)
	local f = player(1e7)
	openProbe(f, false)
	local ff = f.ml.pr.fine
	local fcost = Gov.LobbyCost(f, C.country)
	local fc0 = f.cash
	force(0.99, 0.99)
	local okf, msgf = AT.Act(f, "lobby", false, {})
	check("lobby failed ok", okf, msgf)
	check("lobby failed: cost + fine", f.cash == fc0 - fcost - ff, fc0 - f.cash)

	-- can't afford the lobby
	local p = player(0)
	openProbe(p, false)
	p.cash = 10
	local okp, msgp = AT.Act(p, "lobby", false, {})
	check("lobby refused without cash", not okp and msgp == ("Need %s to lobby"):format(Gov.Money(Gov.LobbyCost(p, C.country))), msgp)
	check("lobby refused: probe still open", p.ml.pr ~= nil and p.cash == 10)

	-- backfire with little cash never goes below 0
	local q = player(1e7)
	openProbe(q, false)
	q.cash = Gov.LobbyCost(q, C.country) + 5
	force(0)
	local ql = {}
	AT.Act(q, "lobby", false, ql)
	check("backfire capped at cash", q.cash == 0, q.cash)
	check("backfire partial-take log", has(ql, "could be taken (not enough cash)"))
end

-- ---------- 5. 24 h deadline auto-fine ----------
do
	local s = player(1e7)
	openProbe(s, false)
	local f = s.ml.pr.fine
	local t0 = clock
	clock = t0 + D.wait -- exactly 24 h: not yet (strict >)
	force(0.99)
	AT.Hour(s, {}, false)
	check("no auto-fine at exactly 24 h", s.ml.pr ~= nil and s.cash == 1e7)
	clock = t0 + D.wait + 1
	local log = {}
	force(0.99)
	AT.Hour(s, log, false)
	check("auto-fine after 24 h", s.cash == 1e7 - f, 1e7 - s.cash)
	check("auto-fine closes probe + cooldown", s.ml.pr == nil and s.ml.cd[tostring(CI)] == clock + D.cd)
	check("auto-fine log", has(log, "Antitrust: No answer in 24 h: antitrust fine of " .. Gov.Money(f)), log[1])
	-- broke player: takes what there is, never negative
	local b = player(1e7)
	openProbe(b, false)
	b.cash = 1234
	clock += D.wait + 1
	local bl = {}
	AT.Hour(b, bl, false)
	check("auto-fine broke: cash 0", b.cash == 0, b.cash)
	check("auto-fine broke: partial log", has(bl, "only $1,234 of"))
	check("auto-fine broke: closed", b.ml.pr == nil)
	-- negative cash: nothing taken
	local n = player(1e7)
	openProbe(n, false)
	n.cash = -500
	clock += D.wait + 1
	AT.Hour(n, {}, false)
	check("auto-fine negative cash untouched", n.cash == -500 and n.ml.pr == nil)
end

-- ---------- 6. cooldown after a probe ----------
do
	local s = player(1e7)
	openProbe(s, false)
	AT.Act(s, "fine", false, {})
	local until_ = s.ml.cd[tostring(CI)]
	check("cooldown = now + D.cd", until_ == clock + D.cd)
	local t0 = clock
	local opened = false
	for h = 1, math.floor(D.cd / 3600) - 1 do
		clock = t0 + h * 3600
		force(0, 0)
		AT.Hour(s, {}, false)
		opened = opened or s.ml.pr ~= nil
	end
	check("no probe during cooldown", not opened)
	clock = until_
	force(0, 0)
	AT.Hour(s, {}, false)
	check("probe can reopen when cooldown ends", s.ml.pr ~= nil)
	check("cooldown shown by Dur", AT.Dur(D.cd) == "3h 00m", AT.Dur(D.cd))
end

-- ---------- 7. dev=true pays nothing ----------
do
	local s = player(1e7)
	local log = openProbe(s, true)
	check("dev: Hour never opens a probe", s.ml.pr == nil and #log == 0)
	check("dev: just a cooldown", s.ml.cd[tostring(CI)] == clock + D.cd)
	-- a probe opened before (e.g. account made dev later): every answer is free
	local d = player(1e7)
	openProbe(d, false)
	d.cash = 0
	local ok, msg = AT.Act(d, "fine", true, {})
	check("dev fine allowed without cash", ok, msg)
	check("dev fine paid nothing", d.cash == 0)
	openProbe(d, false)
	local n0 = #d.shops
	AT.Act(d, "sell", true, {})
	check("dev sell closes without selling", d.ml.pr == nil and #d.shops == n0)
	d.ml.cd = {}
	openProbe(d, false)
	clock += D.wait + 1
	d.cash = 5e6
	AT.Hour(d, {}, true)
	check("dev auto-fine pays nothing", d.cash == 5e6 and d.ml.pr == nil)
	check("dev AT.Fine = 0", AT.Fine(d, 1e6, C.country, false, true, {}) == 0 and d.cash == 5e6)
	d.ml.cd = {}
	openProbe(d, false)
	local lc = Gov.LobbyCost(d, C.country)
	force(0, 0.99) -- scandal roll skipped for dev; drop fails -> fine is 0
	AT.Act(d, "lobby", true, {})
	check("dev lobby: no scandal, only the lobby cost", d.cash == 5e6 - lc, 5e6 - d.cash)
end

-- ---------- 8. courts when you lead the country ----------
do
	flags.leader = true
	local s = player(1e7)
	s.pol = { c = C.country }
	local f = expectedFine(s)
	local log = {}
	force(0, 0) -- odds, then court rules against
	AT.Hour(s, log, false)
	check("court: no probe, fined 1.5x", s.ml.pr == nil and s.cash == 1e7 - math.floor(f * 1.5 + 0.5), 1e7 - s.cash)
	check("court: approval -5", s.polp.appr == 45)
	check("court log", has(log, "The courts ruled against your monopoly in " .. C.name))
	flags.leader = false
end

-- ---------- 9. old saves ----------
do
	-- no s.ml, no s.gov, shops of any shape
	local s = { cash = 1e6, shops = { { k = "cart", city = CI }, { k = "kiosk" }, { k = "shop", city = 9999 } } }
	local ok, err = pcall(AT.Hour, s, {}, false)
	check("old save: Hour without s.ml/s.gov", ok, err)
	check("old save: ml created", type(s.ml) == "table" and type(s.ml.cd) == "table")
	local ok2, err2 = pcall(AT.Act, s, "fine", false)
	check("old save: Act with no probe, no log arg", ok2 and err2 == false)
	-- junk ml from a bad save
	local j = player(1e6)
	j.ml = "junk"
	check("junk ml reset", pcall(AT.Hour, j, {}, false) and type(j.ml) == "table")
	local k = player(1e6)
	k.ml = { pr = { city = 9999, fine = 5 } }
	AT.S(k)
	check("probe in unknown city dropped, cd added", k.ml.pr == nil and type(k.ml.cd) == "table")
	-- probe saved without n (older format): country from the city
	local o = player(1e7)
	o.ml = { cd = {}, pr = { city = CI, fine = 5000, at = clock } }
	local ok3, msg3 = AT.Act(o, "fine", false, {})
	check("probe without n: fine works", ok3 and o.cash == 1e7 - 5000, msg3)
	check("probe without n: atF recorded via city country", Gov.G(o, C.country).atF == 5000)
	-- no shops at all
	check("no shops", pcall(AT.Hour, { cash = 0 }, {}, false))
	check("Share nil state", AT.Share(nil, CI) == 0)
end

print(("antitrust: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("antitrust tests failed")
end

-- Stub tests for the Roblox completeness wave 3 rules (size S gaps):
--   Gov.lua: exposure arrest + 24 h Leader cooldown (web exposed 4585, govHour 4499 × lawRisk, ldC 4510, polHour 7417), lobbying scandal
--     arrest (lobby 4520), research licence of the country you are in (rsHere/rsPermit 4474), uranAiOdds office bonus (4441), police law text;
--   Office.lua: landslide (ELCFG.land/landWin 7186/7229), apprJail (polHour 7414), no campaigning from prison (7220), base builds finish
--     out of office (mbaTick);
--   War.lua: arms dealing × lawRisk + arrest (warAct 4636);
--   Civil.lua: pandMult only for RETAIL kinds (12600), shared pandemic roll (pandShared), ICBM fallout cancels a trip there (unhListen 7693);
--   Retail.lua: rival growth +2000 × rvk, expansion cap, buy-out net-worth cut (simDay 4077-4078, buyout 1200);
--   Space.lua: fleet matches s.sats (SP() 14322), marsCut (spFail 14329), Replace (spDeorbit(id, 1) 14347);
--   Mars.lua: terraforming tiers, 100% stop, companies fund without a crew (tfFund 14719);
--   PMarket.lua: ore trade feed (oxLog 14814).
-- The modules read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wave3.luau -a "$(cat roblox/src/shared/Gov.lua)" "$(cat roblox/src/shared/Office.lua)" "$(cat roblox/src/shared/War.lua)" "$(cat roblox/src/shared/Underground.lua)" "$(cat roblox/src/shared/Civil.lua)" "$(cat roblox/src/shared/Retail.lua)" "$(cat roblox/src/shared/Space.lua)" "$(cat roblox/src/shared/Mars.lua)"
local govSrc, offSrc, warSrc, ugSrc, civSrc, retSrc, spSrc, marsSrc = ...
for i, v in ipairs({ govSrc, offSrc, warSrc, ugSrc, civSrc, retSrc, spSrc, marsSrc }) do
	assert(type(v) == "string" and #v > 1000, "pass the module sources as arguments (see header), missing #" .. i)
end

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

-- controllable math.random: the next values in R.q, else 0.5
local R = { q = {} }
local fakeMath = setmetatable({
	random = function(a, b)
		if a == nil then
			if #R.q > 0 then
				return table.remove(R.q, 1)
			end
			return 0.5
		end
		if b == nil then
			return math.random(a)
		end
		return math.random(a, b)
	end,
}, { __index = math })

local Mods = {}
local Stubs = {
	GameData = Data,
	Staff = { Has = function() return false end, P = function() return 0 end, SecK = function(_, v) return v end },
	Life = { Income = function() return 0 end, PRICE = { 0.6, 0.8, 1, 1.3, 1.6 }, COL = function() return 1 end },
	Antitrust = { LawRisk = function() return 1 end, LobbyScan = function() return 0 end, Fine = function(s, v) s.cash -= v return v end },
	World = {}, WorldExtras = {}, Supermarket = {}, Research = { Has = function(s, k) return (s.tech or {})[k] == true end },
	Economy = {}, Config = {}, Bazaar = {},
}
local Shared = { WaitForChild = function(_, n) return n end }
local function load(name, src)
	local env = setmetatable({ script = { Parent = Shared }, math = fakeMath }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n] or Stubs[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	Mods[name] = f()
	return Mods[name]
end
local Gov = load("Gov", govSrc)
local UG = load("Underground", ugSrc)
local Off = load("Office", offSrc)
local War = load("War", warSrc)
local Civil = load("Civil", civSrc)
local Retail = load("Retail", retSrc)
local SP = load("Space", spSrc)
local Mars = load("Mars", marsSrc)

local canadaCi, japanCi
for i, c in ipairs(Data.Cities) do
	if c.country == "Canada" and not canadaCi then
		canadaCi = i
	end
	if c.country == "Japan" and not japanCi then
		japanCi = i
	end
end

-- ---------- Gov ----------
do
	check("police law text (web LAWS.police)", Gov.LAWS.police.e[1]:find("35% arrest chance", 1, true) ~= nil and Gov.LAWS.police.e[3]:find("×1.6", 1, true) ~= nil)
	local cap = Gov.Cap("Canada")
	check("Gov.Cap = biggest city", cap and cap.name == "Toronto", cap and cap.name)
	-- exposure: fine, control lost, exCd for the office holder, corruption arrest (pre-rolled: only the POLCATCH roll)
	local s = { cash = 1e9, pol = { r = 3, c = "Canada", appr = 60 } }
	local g = Gov.G(s, "Canada")
	g.ctrl, g.contract = true, true
	R.q = { 0.1 } -- police catch
	local log = {}
	Gov.Exposed(s, "Canada", log)
	check("exposed: control lost", g.ctrl == false and g.contract == false)
	check("exposed: exCd 24 h", s.pol.exCd and math.abs(s.pol.exCd - (os.time() + 24 * 3600)) <= 2, s.pol.exCd)
	check("exposed: arrested for corruption", s.jail ~= nil and s.jail.reason == "corruption", s.jail and s.jail.reason)
	check("exposed: Justice log", log[2] and log[2]:find("arrested for corruption", 1, true) ~= nil, log[2])
	check("Leader can't regain control during exCd", Gov.CanLead(s) == false)
	s.pol.exCd = os.time() - 1
	check("Leader can lead after exCd", Gov.CanLead(s) == true)
	-- dev account in office is never jailed
	local d = { cash = 1e9, devp = true, pol = { r = 3, c = "Canada", appr = 100 } }
	R.q = { 0.1 }
	Gov.Exposed(d, "Canada", {})
	check("dev in office: no arrest", d.jail == nil)
	-- election: Leader takes control only after exCd
	local e = { cash = 1e9, pol = { r = 3, c = "Japan", appr = 60, exCd = os.time() + 3600 } }
	local ge = Gov.G(e, "Japan")
	ge.next = 0
	Gov.Election(e, "Japan", {})
	check("election during exCd: no Leader control", not ge.ctrl)
	e.pol.exCd = 0
	Gov.Election(e, "Japan", {})
	check("election after exCd: Leader control", ge.ctrl == true)
	-- AI odds: +0.1 + (appr-50)/200 while in office there
	local a = { cash = 0, pol = { r = -1 } }
	local ga = Gov.G(a, "Japan")
	ga.party, ga.favor, ga.ctrl = "cen", 0, false
	local base = Gov.AiOdds(a, "Japan")
	a.pol = { r = 1, c = "Japan", appr = 90 }
	check("AiOdds office bonus", math.abs(Gov.AiOdds(a, "Japan") - math.min(0.95, base + 0.1 + 40 / 200)) < 1e-9, Gov.AiOdds(a, "Japan"))
	-- research licence follows your location; dev always approved
	local r = { gov = {}, loc = { city = canadaCi } }
	Gov.G(r, "Japan").rPermit = true
	check("licence elsewhere doesn't count", Gov.RPermit(r) == false)
	r.loc.city = japanCi
	check("licence of the country you are in", Gov.RPermit(r) == true)
	check("dev always licensed", Gov.RPermit({ gov = {} }, true) == true)
	-- lobbying scandal: fine and an arrest for bribing officials
	Stubs.Antitrust.LobbyScan = function() return 1 end
	local l = { cash = 1e12, pol = { r = -1 } }
	R.q = { 0.1, 0.1 } -- scandal roll, police catch
	local ok, msg = Gov.Act(l, "lobby", "Canada", "tax", 1, false)
	check("lobby scandal refused", ok == false and msg:find("Lobbying scandal", 1, true) ~= nil, msg)
	check("lobby scandal arrest", l.jail ~= nil and l.jail.reason == "bribing officials" and msg:find("Arrested", 1, true) ~= nil, msg)
	Stubs.Antitrust.LobbyScan = function() return 0 end
end

-- ---------- Office ----------
do
	local function S(extra)
		local s = { cash = 1e15, loc = { city = canadaCi }, pol = { r = -1, appr = 60, cd = 0, since = 0 } }
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		return s
	end
	-- landslide: support >= 80 wins at least 85%
	local s = S()
	s.pol.camp = { c = "Canada", r = 1, sup = 90, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 }
	R.q = { 0.8 } -- under 0.85
	local ok = Off.Act(s, "run", "Canada", 1e12, false)
	check("landslide wins at 0.8 roll", ok == true and s.pol.r == 1)
	local t = S()
	t.pol.camp = { c = "Canada", r = 1, sup = 90, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 }
	R.q = { 0.99 }
	ok = Off.Act(t, "run", "Canada", 1e12, false)
	check("landslide loss keeps half the support, no cooldown", ok == false and t.pol.camp.sup == 45 and (t.pol.cd or 0) <= os.time(), t.pol.camp.sup)
	local u = S()
	u.pol.camp = { c = "Canada", r = 1, sup = 30, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 }
	R.q = { 0.99 }
	Off.Act(u, "run", "Canada", 1e12, false)
	check("normal loss: support 0 and cooldown", u.pol.camp.sup == 0 and u.pol.cd > os.time())
	-- prison
	local j = S({ jail = { ["until"] = os.time() + 3600, reason = "x", bail = 1 } })
	local okj, mj = Off.Act(j, "run", "Canada", 1e12, false)
	check("no run from prison", okj == false and mj == "You can't campaign from prison", mj)
	local okc, mc = Off.Campaign(j, "ad", 1e12)
	check("no campaign from prison", okc == false and mc == "You can't campaign from prison", mc)
	-- apprJail -3 an hour (no noise with roll 0.5)
	local h = S({ jail = { ["until"] = os.time() + 3600, reason = "x", bail = 1 } })
	h.pol = { r = 1, c = "Canada", appr = 60, cd = 0, since = 0 }
	R.q = { 0.5 }
	Off.Hour(h, {})
	check("apprJail -3 + drift", math.abs(h.pol.appr - (60 - 0.2 - 3)) < 1e-9, h.pol.appr)
	-- Leader does not regain control during exCd
	local L = S()
	L.pol = { r = 3, c = "Canada", appr = 60, cd = 0, since = 0, exCd = os.time() + 3600 }
	Off.Hour(L, {})
	check("Office.Hour: no control during exCd", not Gov.G(L, "Canada").ctrl)
	L.pol.exCd = 0
	Off.Hour(L, {})
	check("Office.Hour: control after exCd", Gov.G(L, "Canada").ctrl == true)
	-- base build finishes out of office
	local b = S()
	b.mbase = { cty = "Canada", b = { bar = { lv = 1, to = os.time() - 1 } }, cap = 8, pl = 8, sz = "Medium" }
	local log = {}
	Off.Hour(b, log)
	check("base build finishes out of office", b.mbase.b.bar.lv == 2 and b.mbase.b.bar.to == nil, b.mbase.b.bar.lv)
end

-- ---------- War: arms dealing ----------
do
	local s = { cash = 1e12, wars = { { id = 1, a = "Canada", b = "Japan", l = 2 } } }
	R.q = { 0.05, 0.1 } -- caught (< 0.12), police catch
	local ok, msg = War.Act(s, "arms", 1, nil, false)
	check("arms dealing caught: arrest", ok == false and s.jail ~= nil and s.jail.reason == "arms trafficking", msg)
	Stubs.Staff.Has = function() return false end
end

-- ---------- Civil ----------
do
	local s = { pand = { cur = { k = "flu", left = 3 } } }
	local P
	for _, d in ipairs(Civil.PANDS) do
		if d.k == "flu" then
			P = d
		end
	end
	if P then
		check("pandMult: retail kind gets P.ret", Civil.BizMult(s, "kiosk") == math.clamp(P.ret, 0.7, 1.2))
		check("pandMult: a factory gets 1", Civil.BizMult(s, "steelmill") == 1)
	else
		s.pand.cur.k = Civil.PANDS[1].k
		check("pandMult: non-retail kind gets 1", Civil.BizMult(s, "steelmill") == 1)
	end
	check("PandRoll deterministic", Civil.PandRoll(500000, 1) == Civil.PandRoll(500000, 1))
	check("PandRoll in [0,1)", Civil.PandRoll(1, 2) >= 0 and Civil.PandRoll(1, 2) < 1)
	check("PandRoll varies by day", Civil.PandRoll(500000, 1) ~= Civil.PandRoll(500001, 1))
	local now = os.time()
	local t = { trip = { to = canadaCi, from = japanCi }, unh = {} }
	Civil.ShMerge(t, { [canadaCi] = { u = now + 86400, at = now } }, "me", now)
	check("ICBM fallout cancels the trip into that city", t.trip == nil)
	local t2 = { trip = { to = japanCi, from = canadaCi }, unh = {} }
	Civil.ShMerge(t2, { [canadaCi] = { u = now + 86400, at = now } }, "me", now)
	check("other trips go on", t2.trip ~= nil)
end

-- ---------- Retail rivals ----------
do
	local s = {}
	local rv = Retail.Rivals(s)
	local i = 4
	local seed = Retail.RivalSeed(i)
	local rvk = seed / math.floor(5000 * math.sqrt(Retail.RIVALS[i].cap) + 0.5)
	check("rvk", math.abs(Retail.Rvk(i) - rvk) < 1e-6, Retail.Rvk(i) .. " " .. rvk .. " " .. Retail.RIVALS[i].n)
	check("expansion cap from net worth", Retail.RivalCap(rv[i], i) == math.min(10, 5 + math.floor(rv[i].nw / rvk / 120000)))
	local nw0 = rv[i].nw
	R.q = {}
	for _ = 1, 12 do
		table.insert(R.q, 0) -- growth roll 0 (×1.001), then no expansion (0 < .06 but capped), ...
	end
	Retail.RivalHour(s)
	check("growth adds 2000 × rvk", rv[1].nw > 0 and math.abs(rv[i].nw - math.floor(nw0 * 1.001 + 2000 * rvk + 0.5)) <= 1, rv[i].nw - nw0)
	local r = rv[i]
	r.nw = seed
	Retail.RivalBuyout(r, i, 1e4)
	check("buy-out cuts net worth", math.abs(r.nw - (seed - 1e4 * 0.5 * rvk)) < 1, r.nw)
	Retail.RivalBuyout(r, i, 1e30)
	check("buy-out floor 35% of seed", math.abs(r.nw - seed * 0.35) < 1, r.nw)
end

-- ---------- Space ----------
do
	local s = { sats = 3 }
	local sp = SP.S(s)
	check("fleet padded to s.sats", #sp.fl == 3 and sp.fl[1].t == "comms" and sp.fl[1].old == 1)
	s.sats = 1
	SP.S(s)
	check("fleet cut back to s.sats", #sp.fl == 1)
	local f0 = SP.Fail(s)
	s.tech = { marsciv = true }
	check("marsCut -1%", math.abs(SP.Fail(s) - (f0 - 0.01)) < 1e-12, SP.Fail(s))
	-- Replace with no spaceport
	Stubs.Economy.OpByKey = { spaceport = { inputs = {}, outputs = { launches = 1 } } }
	Stubs.Economy.OutMul = function() return 1 end
	Stubs.Economy.SiteMult = function() return 1 end
	s.biz = {}
	local ok, msg = SP.Deorbit(s, sp.fl[1].id, true, true, false)
	check("replace: no launch ready", ok == false and msg == "No spaceport has a launch ready to replace it", msg)
	s.biz = { { op = "spaceport", city = canadaCi } }
	s.inv = { [tostring(canadaCi)] = { launches = 2 } }
	s.cash = 0
	R.q = { 0.9 } -- launch succeeds
	local id = sp.fl[1].id
	ok, msg = SP.Deorbit(s, id, true, true, false)
	check("replace: relaunched", ok == true and #sp.fl == 1 and sp.fl[1].id ~= id and s.sats == 1 and s.inv[tostring(canadaCi)].launches == 1, msg)
	ok = SP.Deorbit(s, sp.fl[1].id)
	check("plain deorbit", ok and #SP.S(s).fl == 0 and s.sats == 0)
end

-- ---------- Mars terraforming ----------
do
	local s = { cash = 2e11 }
	local ok, msg = Mars.Act(s, "tf", 5e10, nil, false, false)
	check("tf: tiers only", ok == false and msg == "Pick a funding tier", msg)
	ok, msg = Mars.Act(s, "tf", 1e11, nil, false, false)
	check("tf: a company funds without a crew", ok == true and s.cash == 1e11 and Mars.S(s).tf == 1e11, msg)
	ok, msg = Mars.Act(s, "tf", 1e12, nil, false, false)
	check("tf: cash check on the tier", ok == false and msg:find("Not enough cash", 1, true) ~= nil, msg)
	Mars.S(s).tf = Mars.TF.goal
	s.cash = 1e15
	ok, msg = Mars.Act(s, "tf", 1e10, nil, false, false)
	check("tf: refused at 100%", ok == false and msg == "Mars is fully terraformed", msg)
end

print(("wave3: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

-- Intelligence Agency (web INTCFG, intRun, intEffect, intExpose, intFoil), corporate spies (web SPYCFG, spyHire, spySend, spyResolve),
-- the nuclear licence (web NLC, nlcOk, nlcApply), weapon tests (web WTCFG, wtPlayer, wtDay) and AI missile strikes in world wars (web AIMCFG, aimHour, aimHit).
-- s.intel = {on, net, nu, cd, intel = {country = {o, s, i = until}}, log, ci, n, ok}; s.cspy = {ag = {{n, sk, xp, op}}, log, n, ok, caught, sh};
-- s.nlc = "ok"; s.wtest = {l, nx, ld}; s.aim = {h = {{city, t, until, dmg}}, t}. AI missiles roll Army.Intercept (Iron Dome, batteries, bunker) before they hit (web aimLand).
-- Roblox: tension between two countries is the s.wars level (War.lua), so a false flag raises that level and back-channel talks lower it.
-- Weapon tests: open sea from this screen, or a site picked on the globe (I.WtPlayer, wave 18). Not ported: test rings on the globe.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local I = { KEY = "intel" }
local DAY = 3600
I.C = { k = 200000, price = 25e6, keep = 12, maxNet = 5, netOdds = 0.06, hard = 0.15, decay = 3, dur = 1, ciFoil = 0.4, ciDmg = 0.5, heist = 1.8, expose = { appr = 3 } }
I.OP = {
	humint = { s = "HUMINT", n = "Recruit an asset", cost = 0.8, base = 0.6, cd = 8, exp = 0.5, d = "Turn an official into a paid source: spy network +1 level" },
	sigint = { s = "SIGINT", n = "Intercept comms", cost = 0.5, base = 0.7, cd = 5, exp = 0.25, d = "Tap cables and radio: war status and planned strikes" },
	imint = { s = "IMINT", n = "Satellite recon", cost = 0.4, base = 0.85, cd = 4, exp = 0.1, d = "Spy-satellite passes: army strength and war status" },
	osint = { s = "OSINT", n = "Open sources", cost = 0.05, base = 0.95, cd = 1, exp = 0, d = "Analysts read press and trade data. Never exposed" },
	cyber = { s = "CYBER", n = "Cyber attack", cost = 0.9, base = 0.5, cd = 10, exp = 0.4, d = "Malware on grids and banks: GDP −2%" },
	heist = { s = "CYBER", n = "Cyber heist", cost = 0.6, base = 0.42, cd = 20, exp = 0.5, d = "Drain state-bank reserves into a black account" },
	ci = { s = "COUNTER", n = "Counterintelligence", cost = 0.6, base = 0.75, cd = 30, exp = 0, self = true, d = "Hunt foreign spies at home: 40% of enemy strikes foiled, AI missile damage halved for a day" },
	stir = { s = "COVERT", n = "False flag", cost = 1, base = 0.5, cd = 15, exp = 0.55, two = true, d = "Stage an incident so the target blames the second country: their conflict goes up a level" },
	calm = { s = "COVERT", n = "Back-channel talks", cost = 0.5, base = 0.65, cd = 10, exp = 0.15, two = true, d = "Secret envoys cool a crisis: a conflict below war may drop a level" },
	sab = { s = "COVERT", n = "Covert sabotage", cost = 1.1, base = 0.5, cd = 15, exp = 0.5, war = true, d = "Blow up depots of a country at war: GDP −3%, enemy strength −8% if you are fighting it" },
}
I.OPS = { "osint", "imint", "sigint", "humint", "ci", "cyber", "heist", "stir", "calm", "sab" }
I.SPY = { max = 5, keep = 8, op = {
	tech = { n = "Steal rival tech", base = 0.55, catch = 0.45, d = 2, rv = true, txt = "Copy a rival's lab files: gain research points" },
	sab = { n = "Sabotage a rival", base = 0.5, catch = 0.55, d = 2, rv = true, txt = "Hit a rival's operations: their net worth drops" },
	plot = { n = "Uncover a price-fixing plot", base = 0.6, catch = 0.3, d = 3, rv = false, txt = "Expose a price-fixing ring: police bounty and 3 days safe from rival lawsuits" },
} }
I.SPYOPS = { "tech", "sab", "plot" }
I.SPYNM = { "Viper", "Raven", "Ghost", "Falcon", "Jackal", "Lynx", "Cobra", "Shadow", "Echo", "Wolf", "Sparrow", "Onyx" }
I.NLCK = { nuke = true, hbomb = true, icbm = true }
I.WT = { fail = { msl = 0.08, clu = 0.08, gas = 0.10, emp = 0.10, nuke = 0.08, hbomb = 0.10, icbm = 0.05 }, fizzle = 0.6, aiGap = { 20, 40 }, keep = 8, ai = { "USA", "China", "Russia", "UK", "France", "India", "Japan", "Germany", "South Korea", "Türkiye", "Brazil", "Saudi Arabia", "Egypt" } }
I.AIM = { p = { [3] = 0.12, [4] = 0.30 }, hit = 0.06, hitDays = 1 }
local COUNTRIES, CC, seen = {}, {}, {}
for i, c in ipairs(Data.Cities) do
	if not seen[c.country] then
		seen[c.country] = true
		table.insert(COUNTRIES, c.country)
		CC[c.country] = {}
	end
	table.insert(CC[c.country], i)
end
table.sort(COUNTRIES)
I.COUNTRIES = COUNTRIES
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
local function leader(s)
	return s.pol ~= nil and s.pol.r == 3 and s.pol.c ~= nil
end
function I.S(s)
	local x = type(s.intel) == "table" and s.intel or {}
	s.intel = x
	x.net, x.nu, x.cd, x.intel, x.log = x.net or {}, x.nu or {}, x.cd or {}, x.intel or {}, x.log or {}
	x.ci, x.n, x.ok = x.ci or 0, x.n or 0, x.ok or 0
	return x
end
function I.Net(s, n)
	local x = s.intel
	return (x and x.net and x.net[n]) and math.min(I.C.maxNet, x.net[n]) or 0
end
function I.Know(s, n, k)
	local v = s.intel and s.intel.intel and s.intel.intel[n]
	return v ~= nil and (v[k] or 0) > os.time()
end
function I.CiOn(s)
	return leader(s) and s.intel ~= nil and (s.intel.ci or 0) > os.time()
end
local function scale(n)
	local sz = 1
	for _, ci in ipairs(CC[n] or {}) do
		sz = math.max(sz, Data.Cities[ci].size or 1)
	end
	return sz
end
function I.Cost(s, k, n)
	return math.floor(I.C.k * I.OP[k].cost * math.max(1, scale(n or (s.pol and s.pol.c) or "")) + 0.5)
end
local function rank(s, n)
	local D = require(Shared:WaitForChild("Diplomacy"))
	local me = D.Power(s, n)
	local r = 0
	for _, c in ipairs(COUNTRIES) do
		if c ~= n and D.Power(s, c) > me then
			r += 1
		end
	end
	return r
end
function I.Odds(s, k, n, dev)
	local T = I.OP[k]
	if dev then
		return 1
	end
	if T.self then
		return T.base
	end
	local ok, r = pcall(rank, s, n)
	local hard = ok and I.C.hard * (1 - r / math.max(1, #COUNTRIES - 1)) or 0
	return math.clamp(T.base + I.C.netOdds * I.Net(s, n) - hard + (I.Know(s, n, "o") and 0.03 or 0), 0.05, 0.95)
end
local function warOf(s, a, b)
	for _, w in ipairs(s.wars or {}) do
		if (w.a == a and w.b == b) or (w.a == b and w.b == a) then
			return w
		end
	end
	return nil
end
local function atWar(s, n)
	if s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[n] then
		return true
	end
	for _, w in ipairs(s.wars or {}) do
		if w.l >= 4 and (w.a == n or w.b == n) then
			return true
		end
	end
	return false
end
local function gdpCut(s, n, f)
	local d = s.dip
	if d and d.gdp and (d.gdp[n] or 0) > 0 then
		d.gdp[n] *= f
	end
end
local function expose(s, n, T, log)
	local x = I.S(s)
	local out = {}
	local lv = I.Net(s, n)
	if lv > 0 then
		x.net[n] = lv > 1 and lv - 1 or nil
		table.insert(out, "asset lost")
	end
	local g = s.pol and s.pol.c and s.gov and s.gov[s.pol.c]
	if g and g.appr then
		g.appr = math.max(0, g.appr - I.C.expose.appr)
		table.insert(out, "approval −" .. I.C.expose.appr)
	end
	-- web crtExpose (Civil.Expose): n sues you at the International Court
	local opk = "humint"
	for k, v in pairs(I.OP) do
		if v == T then
			opk = k
		end
	end
	local ok = pcall(function()
		require(Shared:WaitForChild("Civil")).Expose(s, n, opk)
	end)
	if ok then
		table.insert(out, n .. " sues at the International Court")
	end
	return "EXPOSED: " .. table.concat(out, ", ")
end
local INCIDENTS = { "a border shooting", "a sunk fishing boat", "a hacked ministry", "a bombed embassy car", "leaked war plans" }
local function effect(s, k, n, b, x, now)
	local function K(v)
		x.intel[n] = x.intel[n] or {}
		x.intel[n][v] = now + I.C.dur * DAY
	end
	if k == "humint" then
		local lv = math.min(I.C.maxNet, I.Net(s, n) + 1)
		x.net[n], x.nu[n] = lv, now
		K("o")
		return ("asset recruited · network level %d/%d"):format(lv, I.C.maxNet)
	elseif k == "sigint" then
		K("s")
		local nw = 0
		for _, w in ipairs(s.wars or {}) do
			nw += (w.a == n or w.b == n) and 1 or 0
		end
		return ("comms intercepted: %d conflict%s involving %s"):format(nw, nw == 1 and "" or "s", n)
	elseif k == "imint" then
		K("i")
		local A = require(Shared:WaitForChild("Army"))
		return ("satellite imagery in: army ≈ %d strength"):format(math.floor(A.Enemy(n)))
	elseif k == "osint" then
		K("o")
		return "open-source profile updated"
	elseif k == "cyber" then
		gdpCut(s, n, 0.98)
		return ("%s's grid and banks hit, GDP −2%%"):format(n)
	elseif k == "heist" then
		local amt = math.floor(I.Cost(s, k, n) * I.C.heist * (0.8 + 0.4 * math.random()) + 0.5)
		s.cash += amt
		gdpCut(s, n, 0.995)
		return ("%s siphoned into a black account"):format(money(amt))
	elseif k == "ci" then
		x.ci = math.min(now + 2 * DAY, math.max(x.ci, now) + DAY)
		local r = ("home shielded for %.1f h"):format((x.ci - now) / DAY * 24)
		if math.random() < 0.5 then
			local g = s.gov and s.gov[s.pol.c]
			if g and g.appr then
				g.appr = math.min(100, g.appr + 2)
			end
			-- web crtSpyRing (Civil.SpyRing): the country most at odds with you is blamed
			local okR, sn = pcall(function()
				return require(Shared:WaitForChild("Civil")).SpyRing(s, s.pol.c, now)
			end)
			sn = okR and sn or nil
			r ..= (" · %sspy ring arrested, approval +2%s"):format(sn and sn .. " " or "", sn and ", grounds to sue" or "")
		end
		return r
	elseif k == "stir" then
		s.wars = s.wars or {}
		local w = warOf(s, n, b)
		if w then
			w.l = math.min(3, w.l + 1)
		else
			s.wid = (s.wid or 0) + 1
			w = { id = s.wid, a = n, b = b, l = 1 }
			table.insert(s.wars, w)
		end
		local W = require(Shared:WaitForChild("War"))
		return ("%s now blames %s for %s · %s"):format(n, b, INCIDENTS[math.random(#INCIDENTS)], W.L[w.l])
	elseif k == "calm" then
		local w = warOf(s, n, b)
		if w and w.l <= 3 and math.random() < 0.5 then
			w.l -= 1
			if w.l < 1 then
				for i, v in ipairs(s.wars) do
					if v == w then
						table.remove(s.wars, i)
						break
					end
				end
				return "crisis ended"
			end
			return "rivalry cooled a level"
		end
		return "talks held, no breakthrough yet"
	elseif k == "sab" then
		gdpCut(s, n, 0.97)
		local r = { "GDP −3%" }
		local mw = s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[n]
		if mw then
			local v = math.floor(mw.enemyMax * 0.08 + 0.5)
			mw.enemyStr = math.max(0, mw.enemyStr - v)
			table.insert(r, "enemy strength −" .. v)
		end
		return "depots destroyed: " .. table.concat(r, ", ")
	end
	return ""
end
-- counterintelligence: a planned enemy strike on you is foiled (called from Army's retaliation)
function I.Foil(s, n, k, log)
	if not I.CiOn(s) then
		return false
	end
	local inj = false
	local ok, Civil = pcall(require, Shared:WaitForChild("Civil"))
	if ok then
		inj = Civil.Inj(s, "gov:" .. n)
	end
	if math.random() >= I.C.ciFoil * (inj and 2 or 1) then
		return false
	end
	if ok then
		pcall(Civil.Plot, s, n, k) -- web crtPlot
	end
	if log then
		table.insert(log, ("🛡 Counterintelligence foiled a planned strike by %s"):format(n))
	end
	return true
end
-- nuclear licence: nil when allowed, else why not
function I.NlcNeed(s, dev)
	if dev or s.devp or s.nlc == "ok" or (s.wcl and s.wcl.at) then
		return nil
	end
	return "☢️ You need a nuclear licence from the World Council first (Intelligence app → Nuclear licence)"
end
-- AI missile hits on cities where you run businesses (fades after a day); used by Civil.CityMult
function I.AimMult(s, ci)
	local a = s.aim
	if not (a and a.h and #a.h > 0) then
		return 1
	end
	local now = os.time()
	local f = 0
	for _, h in ipairs(a.h) do
		if h.city == ci and now < h["until"] then
			f += h.dmg * (h["until"] - now) / (h["until"] - h.t)
		end
	end
	return 1 - math.min(0.2, f)
end

-- corporate spies ------------------------------------------------------------------------------
function I.Spy(s)
	local x = type(s.cspy) == "table" and s.cspy or {}
	s.cspy = x
	x.ag, x.log = x.ag or {}, x.log or {}
	x.n, x.ok, x.caught, x.sh = x.n or 0, x.ok or 0, x.caught or 0, x.sh or 0
	return x
end
function I.HireP(s, inc)
	return math.floor(math.max(5000, inc * 3) * (1 + 0.5 * #(s.cspy and s.cspy.ag or {})) + 0.5)
end
function I.OpP(k, inc)
	return math.floor(math.max(2000, inc * (k == "plot" and 1 or 1.5)) + 0.5)
end
function I.SpyOdds(a, k, dev)
	return dev and 1 or math.min(0.95, I.SPY.op[k].base + 0.07 * (a.sk - 1))
end
function I.Shield(s)
	return s.cspy ~= nil and (s.cspy.sh or 0) > os.time()
end
local function spyLog(x, t, ok, log)
	table.insert(x.log, 1, { t = t, ok = ok, at = os.time() })
	while #x.log > I.SPY.keep do
		table.remove(x.log)
	end
	if log then
		table.insert(log, "🕵️ " .. t)
	end
end
local function rivalName(i)
	local R = require(Shared:WaitForChild("Retail")).RIVALS
	return R[i] and R[i].n or nil
end
local function resolve(s, a, ctx, log)
	local o, x = a.op, I.Spy(s)
	local O = I.SPY.op[o.k]
	local rn = o.ri and rivalName(o.ri)
	local r = o.ri and s.rivals and s.rivals[o.ri]
	a.op = nil
	x.n += 1
	if O.rv and not (r and rn) then
		return spyLog(x, ("%s came home: the target company is gone"):format(a.n), false, log)
	end
	if math.random() < I.SpyOdds(a, o.k, ctx.dev) then
		x.ok += 1
		a.xp = (a.xp or 0) + 1
		if a.xp >= 3 and a.sk < 5 then
			a.sk += 1
			a.xp = 0
		end
		if o.k == "tech" then
			local g = math.floor(30 * (1 + 0.4 * a.sk) + 0.5)
			s.rp = (s.rp or 0) + g
			return spyLog(x, ("%s stole lab files from %s: +%d research points"):format(a.n, rn, g), true, log)
		elseif o.k == "sab" then
			local l = math.floor(r.nw * (0.03 + 0.01 * a.sk) + 0.5)
			r.nw = math.max(1e9, r.nw - l)
			return spyLog(x, ("%s sabotaged %s: their net worth fell %s"):format(a.n, rn, money(l)), true, log)
		end
		local b = math.floor(o.p * (2 + 0.5 * a.sk) + 0.5)
		s.cash += b
		x.sh = math.max(x.sh, ctx.now) + 3 * DAY
		return spyLog(x, ("%s exposed a price-fixing plot: %s police bounty, safe from rival lawsuits for 3 days"):format(a.n, money(b)), true, log)
	end
	local law = 1
	for _, sh in ipairs(s.shops or {}) do
		if sh.k == "lawfirm" then
			law = 0.2
		end
	end
	if ctx.dev or math.random() >= O.catch * law then
		return spyLog(x, ("%s's mission %sfailed, but the agent got away"):format(a.n, rn and ("against " .. rn .. " ") or ""), false, log)
	end
	x.caught += 1
	for i, y in ipairs(x.ag) do
		if y == a then
			table.remove(x.ag, i)
			break
		end
	end
	local fine = math.min(o.p * 3, math.max(0, s.cash))
	s.cash -= fine
	spyLog(x, ("%s was caught %s: agent lost, fined %s"):format(a.n, rn and ("spying on " .. rn) or "by the ring", money(fine)), false, log)
end

function I.Tick(s, log, ctx)
	local now = ctx.now
	-- spy networks decay
	local x = s.intel
	if type(x) == "table" and x.net then
		for c, lv in pairs(x.net) do
			if now - (x.nu[c] or now) > I.C.decay * DAY then
				x.nu[c] = now
				x.net[c] = lv > 1 and lv - 1 or nil
			end
		end
	end
	local sp = s.cspy
	if type(sp) == "table" and sp.ag then
		for i = #sp.ag, 1, -1 do
			local a = sp.ag[i]
			if a.op and now >= a.op["end"] then
				resolve(s, a, ctx, log)
			end
		end
	end
	-- once an hour: AI missile exchanges in world wars, AI weapon tests
	local a = type(s.aim) == "table" and s.aim or { h = {} }
	s.aim = a
	a.t = a.t or now
	local n = 0
	while now - a.t >= DAY and n < 24 do
		a.t += DAY
		n += 1
		for i = #a.h, 1, -1 do
			if a.h[i]["until"] <= now then
				table.remove(a.h, i)
			end
		end
		for _, w in ipairs(s.wars or {}) do
			local p = I.AIM.p[math.min(4, w.l)]
			if p then
				for _, pair in ipairs({ { w.a, w.b }, { w.b, w.a } }) do
					local att, def = pair[1], pair[2]
					if not (s.pol and s.pol.c == att) and math.random() < p then
						local cs = CC[def]
						local ci = cs and cs[math.random(#cs)]
						local mine = 0
						for _, sh in ipairs(s.shops or {}) do
							mine += sh.city == ci and 1 or 0
						end
						-- web aimLand: a missile at a city where you have businesses rolls Iron Dome, your batteries and the bunker first
						local by = ci and mine > 0 and require(Shared:WaitForChild("Army")).Intercept(s, "msl", ci, ctx.dev)
						if by then
							table.insert(log, ("🛡 %s's missile intercepted over %s by %s"):format(att, Data.Cities[ci].name, by == "dome" and "Iron Dome" or "your air defense"))
						elseif ci and mine > 0 then
							local ok, Civil = pcall(require, Shared:WaitForChild("Civil"))
							local inj = ok and Civil.Inj(s, "gov:" .. att)
							local dm = I.AIM.hit * (I.CiOn(s) and I.C.ciDmg or 1) * (inj and 0.5 or 1)
							table.insert(a.h, { city = ci, t = now, ["until"] = now + I.AIM.hitDays * DAY, dmg = dm, att = att })
							-- web crtMsl 13664: none while you are at war with the attacker; 30k × city size × your businesses there; one per attacker a day
							local mw = s.pol and s.pol.mil and s.pol.mil.wars
							if ok and not (type(mw) == "table" and mw[att]) then
								Civil.Claim(s, { k = "msl", who = "gov", n = att, amt = 30000 * math.max(1, Data.Cities[ci].size or 1) * math.max(1, mine), ev = 0.6, txt = ("%s's missile hit your businesses in %s"):format(att, Data.Cities[ci].name), key = "ms" .. att .. math.floor(now / 3600) })
							end
							table.insert(log, ("🚀 %s's missile hit %s: your businesses there lose %d%% demand for a day"):format(att, Data.Cities[ci].name, math.floor(dm * 100 + 0.5)))
						end
						if ci and not by then
							-- web aimLand -> dmgStrike -> wlStrike: a landed missile thins the troops of the struck country in a living war
							pcall(function()
								require(Shared:WaitForChild("War")).WlStrike(s, "msl", ci)
							end)
						end
					end
				end
			end
		end
		local W = type(s.wtest) == "table" and s.wtest or { l = {} }
		s.wtest = W
		W.day = (W.day or 0) + 1
		if not W.nx then
			W.nx = W.day + math.random(I.WT.aiGap[1], I.WT.aiGap[2])
		elseif W.day >= W.nx then
			W.nx = W.day + math.random(I.WT.aiGap[1], I.WT.aiGap[2])
			local by = I.WT.ai[math.random(#I.WT.ai)]
			if not (s.pol and s.pol.c == by) then
				local k = ({ "msl", "gas", "nuke", "icbm" })[math.random(4)]
				local fail = math.random() < (I.WT.fail[k] or 0.08)
				local A = require(Shared:WaitForChild("Army"))
				local t = fail and ("%s's %s test failed over the open sea"):format(by, A.W[k].n:lower()) or ("%s tested a %s over the open sea"):format(by, A.W[k].n:lower())
				table.insert(W.l, 1, { k = k, by = by, t = now, fail = fail or nil, txt = t, ai = 1 })
				while #W.l > I.WT.keep do
					table.remove(W.l)
				end
				table.insert(log, (fail and "⚠ " or "☢ ") .. t)
			end
		end
	end
	if now - a.t >= DAY then
		a.t = now
	end
end
-- client: web wtStart / wtBar: close the phone, tap the globe (Esc cancels), the server rolls the test
function I.PickTest(k, toast, act)
	local Config = require(Shared:WaitForChild("Config"))
	require(Shared:WaitForChild("GlobeFx")).Pick(Config, function(la, lo)
		act("more", "intel", "test", k, la, lo)
	end)
	toast("Close the phone and tap anywhere on the globe to test it (open ocean has no effect). Esc cancels.")
end
-- ===== weapon tests on a picked site (web wtLand, wtVeer, wtName, wtRoll, wtCityNear, wtHitCity, wtOwn, wtWar, wtMine, wtPlayer) =====
-- Roblox has no country outlines: wtLand reads the globe map's ocean test (Rigs.IsSea) and gives the land to the country of the nearest
-- city within WT.landKm, else "remote land" (no government). The confirm dialogs (foreign land = war, your own city in range, the city
-- you stand in) are a second identical request within 20 s (the server remembers the first, nothing is spent before).
I.WT.veerKm, I.WT.wear, I.WT.landKm = { 200, 600 }, 60, 700
I.WT.rangeKm = { msl = 40, clu = 40, gas = 80, emp = 200, nuke = 150, hbomb = 250, icbm = 300 }
local function km(la1, lo1, la2, lo2)
	local r = math.rad
	local a = math.sin(r(la2 - la1) / 2) ^ 2 + math.cos(r(la1)) * math.cos(r(la2)) * math.sin(r(lo2 - lo1) / 2) ^ 2
	return 6371 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
end
I.Km = km
function I.WtLand(la, lo, isSea)
	if isSea(la, lo) then
		return nil
	end
	local best, bd = "", I.WT.landKm
	for _, c in ipairs(Data.Cities) do
		local d = km(la, lo, c.lat, c.lon)
		if d < bd then
			best, bd = c.country, d
		end
	end
	return best
end
function I.WtVeer(la, lo, rnd)
	local d = (I.WT.veerKm[1] + rnd() * (I.WT.veerKm[2] - I.WT.veerKm[1])) / 6371
	local br = rnd() * math.pi * 2
	local a, o = math.rad(la), math.rad(lo)
	local a2 = math.asin(math.sin(a) * math.cos(d) + math.cos(a) * math.sin(d) * math.cos(br))
	local o2 = o + math.atan2(math.sin(br) * math.sin(d) * math.cos(a), math.cos(d) - math.sin(a) * math.sin(a2))
	return math.deg(a2), (math.deg(o2) + 540) % 360 - 180
end
function I.WtName(la, lo, n)
	if n and n ~= "" then
		return n
	elseif n == "" then
		return "remote land"
	end
	return la < -50 and "Southern Ocean" or la > 66 and "Arctic Ocean" or (lo > -70 and lo < 20) and (la > 0 and "North Atlantic" or "South Atlantic") or (lo >= 20 and lo < 120 and la < 25) and "Indian Ocean" or la > 0 and "North Pacific" or "South Pacific"
end
function I.WtRoll(k, la, lo, rnd, isSea)
	local r = { fail = 0, la = la, lo = lo }
	if rnd() < (I.WT.fail[k] or 0.08) then
		if rnd() < I.WT.fizzle then
			r.fail = 1
		else
			r.fail, r.ia = 2, { la, lo }
			r.la, r.lo = I.WtVeer(la, lo, rnd)
		end
	end
	r.n = I.WtLand(r.la, r.lo, isSea)
	return r
end
function I.WtCityNear(n, la, lo, k)
	local best, bd
	for _, ci in ipairs(CC[n] or {}) do
		local c = Data.Cities[ci]
		local d = km(la, lo, c.lat, c.lon)
		if not bd or d < bd then
			best, bd = ci, d
		end
	end
	return best and bd <= (I.WT.rangeKm[k] or 0) and best or nil
end
local function wtMine(s, n)
	local p, m = s.pol or {}, (s.pol or {}).mil or {}
	return n == p.c or (p.ctrl and p.ctrl[n] ~= nil) or (m.occ and m.occ[n] ~= nil)
end
I.WtMine = wtMine
I.wtPend = setmetatable({}, { __mode = "k" })
-- web wtHitCity: your own warhead on city ci (half damage as your own strike), then bunkPlayer on yourself
local function wtHit(s, ctx, k, ci, log, now)
	local A = require(Shared:WaitForChild("Army"))
	local m, p = A.M(s)
	local W = A.W[k]
	for i = #m.strikes, 1, -1 do
		if m.strikes[i].city == ci and m.strikes[i].k == k then
			table.remove(m.strikes, i)
		end
	end
	table.insert(m.strikes, { city = ci, k = k, t = now, till = now + W.days * DAY, dmg = W.city * A.WC.ownHit, from = p.c })
	A.WlStrike(s, k, ci)
	pcall(function()
		require(Shared:WaitForChild("Death")).Hit(s, k, ci, p.c, true, ctx.dev, log, nil, now)
	end)
end
function I.WtPlayer(s, ctx, k, la, lo, now, rnd, isSea)
	rnd = rnd or math.random
	isSea = isSea or require(Shared:WaitForChild("Rigs")).IsSea
	local A = require(Shared:WaitForChild("Army"))
	local W = A.W[k]
	if not W or not I.WT.fail[k] or la ~= la or lo ~= lo or math.abs(la) > 90 or math.abs(lo) > 180 then
		return false, "Pick a weapon and a site"
	end
	if not leader(s) then
		return false, "Only a Leader can order weapon tests"
	end
	local m, p = A.M(s)
	if (m.wpn[k] or 0) < 1 then
		return false, ("No %s in stock"):format(W.n:lower())
	end
	-- web wtPlayer confirms (asked again within 20 s at the same spot = sure)
	local pd = I.wtPend[s]
	local sure = pd and pd.k == k and now - pd.t <= 20 and math.abs(pd.la - la) < 1 and math.abs(pd.lo - lo) < 1
	I.wtPend[s] = nil
	if not sure then
		local n0 = I.WtLand(la, lo, isSea)
		local c0 = n0 and n0 ~= "" and I.WtCityNear(n0, la, lo, k)
		local why
		if n0 and n0 ~= "" and not wtMine(s, n0) then
			why = ("This is %s territory: testing here starts a war. Your army: %s."):format(n0, A.Str(s) > 0 and ("strength " .. math.floor(A.Str(s) + 0.5)) or "none, you will likely lose")
		elseif c0 and wtMine(s, n0) then
			why = ("%s is in the blast range: this test will hit your own city."):format(Data.Cities[c0].name)
		end
		local b = type(s.bunk) == "table" and s.bunk or {}
		if c0 and (k == "nuke" or k == "hbomb" or k == "icbm") and s.trip == nil and s.loc and s.loc.city == c0 and not (b.inb and b.city == c0 and (b.lv or 0) > 0) then
			why = (why and why .. " " or "") .. ("You are in %s: this test would kill you."):format(Data.Cities[c0].name)
		end
		if why then
			I.wtPend[s] = { k = k, la = la, lo = lo, t = now }
			return false, why .. " Pick the same spot again within 20 s to launch anyway."
		end
	end
	m.wpn[k] -= 1
	local r = I.WtRoll(k, la, lo, rnd, isSea)
	local Wt = type(s.wtest) == "table" and s.wtest or {}
	s.wtest = Wt
	Wt.l = type(Wt.l) == "table" and Wt.l or {}
	local site = I.WtName(r.ia and r.ia[1] or r.la, r.ia and r.ia[2] or r.lo, r.ia and I.WtLand(r.ia[1], r.ia[2], isSea) or r.n)
	local wn = k == "icbm" and "ICBM" or W.n:lower()
	local WTN = { msl = "MISSILE TEST", clu = "CLUSTER TEST", gas = "CHEMICAL TEST", emp = "EMP TEST", nuke = "NUCLEAR TEST", hbomb = "H-BOMB TEST", icbm = "ICBM TEST" }
	local t = r.fail == 1 and ("TEST FAILED: %s's %s fizzled over the %s"):format(p.c, wn, site)
		or r.fail == 2 and ("TEST FAILED: %s's %s veered %s"):format(p.c, wn, r.n and r.n ~= "" and ("into " .. r.n) or ("off course into the " .. I.WtName(r.la, r.lo, r.n)))
		or ("%s: %s → %s"):format(WTN[k], p.c, site)
	local log = {}
	if r.fail ~= 1 and r.n and r.n ~= "" then
		local ci = I.WtCityNear(r.n, r.la, r.lo, k)
		if wtMine(s, r.n) then -- web wtOwn
			if ci then
				wtHit(s, ctx, k, ci, log, now)
				if not ctx.dev then
					p.appr = math.max(0, math.min(95, (p.appr or 50) + W.appr))
				end
				t ..= (" · it struck your own city %s"):format(Data.Cities[ci].name)
			end
		else -- web wtWar: full war with that country
			local w = m.wars[r.n]
			if not w then
				local e = A.Enemy(r.n)
				w = { since = now, front = A.C.frontStart, enemyStr = e, enemyMax = e, terrain = A.Terrain(r.n), weariness = 0, battles = {}, pcd = 0 }
				m.wars[r.n] = w
			end
			w.weariness, w.rcd = math.max(w.weariness or 0, I.WT.wear), 0
			if k ~= "msl" then
				w.wmd = true
				if k == "nuke" or k == "hbomb" or k == "icbm" then
					w.nk = true
				end
				if k == "icbm" then
					w.ic = true
				end
				A.Sanction(m, k)
			end
			if not ctx.dev then
				p.appr = math.max(0, math.min(95, (p.appr or 50) + W.appr))
				for _, cx in pairs(p.ctrl or {}) do
					cx.loy = math.max(0, cx.loy + W.loy)
				end
				for _, o in pairs(m.occ) do
					o.resist = math.min(100, o.resist + W.resist)
				end
			end
			if ci then
				wtHit(s, ctx, k, ci, log, now)
			end
			t ..= (" · your %s test hit %s%s: %s is now at full war with you"):format(W.n:lower(), r.n, ci and (" (" .. Data.Cities[ci].name .. ")") or "", r.n)
		end
	end
	table.insert(Wt.l, 1, { k = k, by = p.c, t = now, fail = r.fail > 0 or nil, lat = math.floor(r.la * 1000 + 0.5) / 1000, lon = math.floor(r.lo * 1000 + 0.5) / 1000, hit = r.n ~= "" and r.n or nil, txt = t })
	while #Wt.l > I.WT.keep do
		table.remove(Wt.l)
	end
	if log[1] then
		t ..= " · " .. tostring(log[1]):gsub("^Government: ", "")
	end
	return r.fail == 0, t
end
function I.Act(s, ctx, a, x, y, z)
	local now = ctx.now
	if a == "buy" then
		local st = I.S(s)
		if st.on then
			return false, "You already run the agency"
		end
		if not leader(s) then
			return false, "Only a Leader can found the Intelligence Agency"
		end
		if s.cash < I.C.price then
			return false, "Need " .. money(I.C.price)
		end
		s.cash -= I.C.price
		st.on = true
		return true, "Intelligence Agency founded"
	elseif a == "op" then
		-- x = op key, y = target country, z = second country
		local T, st = I.OP[x], I.S(s)
		if not T then
			return false, "Unknown operation"
		end
		if not st.on then
			return false, "Found the Intelligence Agency first"
		end
		if not leader(s) then
			return false, "Only a Leader can order operations"
		end
		local pc = s.pol.c
		local n, b = y, z
		if T.self then
			n = pc
		elseif not (type(n) == "string" and CC[n]) or n == pc then
			return false, "Pick a foreign target"
		end
		if x == "calm" and not b then
			b = pc
		end
		if T.two and (not (type(b) == "string" and CC[b]) or b == n or (x == "stir" and b == pc)) then
			return false, "Pick a second country"
		end
		if x == "stir" then
			local w = warOf(s, n, b)
			if w and w.l >= 3 then
				return false, ("%s and %s are already at the brink"):format(n, b)
			end
		elseif x == "calm" then
			local w = warOf(s, n, b)
			if not w or w.l > 3 then
				return false, ("No crisis between %s and %s to defuse"):format(n, b)
			end
		elseif x == "sab" and not atWar(s, n) then
			return false, n .. " isn't at war: sabotage needs a country at war"
		end
		if not ctx.dev and (st.cd[x] or 0) > now then
			return false, ("%s ready in %d min"):format(T.n, math.ceil((st.cd[x] - now) / 60))
		end
		local c = I.Cost(s, x, n)
		if s.cash < c then
			return false, "Need " .. money(c)
		end
		s.cash -= c
		st.cd[x] = now + T.cd * 60
		st.n += 1
		if not T.self and st.net[n] then
			st.nu[n] = now
		end
		local ok = math.random() < I.Odds(s, x, n, ctx.dev)
		local res
		if ok then
			st.ok += 1
			res = effect(s, x, n, b, st, now)
		else
			res = "operation failed"
			if T.exp > 0 and not ctx.dev and math.random() < T.exp * (1 - 0.1 * I.Net(s, n)) then
				res ..= " · " .. expose(s, n, T)
			end
		end
		local tx = ("%s %s%s: %s"):format(T.s, T.n, T.self and "" or (" · " .. n .. (T.two and (" / " .. b) or "")), res)
		table.insert(st.log, 1, { t = now, k = x, ok = ok, res = tx })
		while #st.log > I.C.keep do
			table.remove(st.log)
		end
		return ok, (ok and "✅ " or "❌ ") .. tx
	elseif a == "nlc" then
		if not I.NlcNeed(s, ctx.dev) then
			return false, "You already hold a nuclear licence"
		end
		if not (s.pol and (s.pol.r or -1) >= 0 and s.pol.c) then
			return false, "Join a government first"
		end
		s.nlc = "ok"
		return true, "☢️ The World Council approved your nuclear licence"
	elseif a == "test" and type(y) == "number" and type(z) == "number" then
		return I.WtPlayer(s, ctx, x, y, z, now)
	elseif a == "test" then
		local A = require(Shared:WaitForChild("Army"))
		local W = A.W[x]
		if not W or not I.WT.fail[x] then
			return false, "Pick a weapon"
		end
		if not leader(s) then
			return false, "Only a Leader can order weapon tests"
		end
		local m = A.M(s)
		if (m.wpn[x] or 0) < 1 then
			return false, ("No %s in stock"):format(W.n:lower())
		end
		m.wpn[x] -= 1
		local Wt = type(s.wtest) == "table" and s.wtest or { l = {} }
		s.wtest = Wt
		local txt
		local fail = not ctx.dev and math.random() < I.WT.fail[x]
		if not fail then
			txt = ("%s test over the open sea: clean detonation"):format(W.n)
		elseif math.random() < I.WT.fizzle then
			txt = ("%s test failed: the weapon fizzled into the sea"):format(W.n)
		else
			-- veered off course and came down on one of your own cities
			local cs = CC[s.pol.c] or {}
			local ci = cs[math.random(math.max(1, #cs))]
			if ci then
				table.insert(m.strikes, { city = ci, k = x, t = now, till = now + W.days * DAY, dmg = W.city * A.WC.ownHit, from = s.pol.c })
				txt = ("%s test veered off course and hit %s"):format(W.n, Data.Cities[ci].name)
			else
				txt = ("%s test failed"):format(W.n)
			end
		end
		table.insert(Wt.l, 1, { k = x, by = s.pol.c, t = now, fail = fail or nil, txt = txt })
		while #Wt.l > I.WT.keep do
			table.remove(Wt.l)
		end
		return not fail, txt
	elseif a == "hire" then
		local sp = I.Spy(s)
		local p = I.HireP(s, ctx.inc or 0)
		if #sp.ag >= I.SPY.max then
			return false, ("Max %d agents"):format(I.SPY.max)
		end
		if s.cash < p then
			return false, "Need " .. money(p)
		end
		s.cash -= p
		local used = {}
		for _, ag in ipairs(sp.ag) do
			used[ag.n] = true
		end
		local free = {}
		for _, nm in ipairs(I.SPYNM) do
			if not used[nm] then
				table.insert(free, nm)
			end
		end
		local nm = #free > 0 and free[math.random(#free)] or ("Agent " .. (#sp.ag + 1))
		local sk = math.random(1, 3)
		table.insert(sp.ag, { n = nm, sk = sk, xp = 0 })
		return true, ("Agent %s hired (skill %d)"):format(nm, sk)
	elseif a == "send" then
		-- x = agent index, y = op, z = rival index
		local sp = I.Spy(s)
		local ag, O = sp.ag[tonumber(x) or 0], I.SPY.op[y]
		if not ag or not O or ag.op then
			return false, "That agent is busy"
		end
		local ri = tonumber(z)
		if O.rv and not (ri and s.rivals and s.rivals[ri] and rivalName(ri)) then
			return false, "Pick a rival"
		end
		if s.jail and (s.jail["until"] or 0) > now then
			return false, "You can't run agents from prison"
		end
		local p = I.OpP(y, ctx.inc or 0)
		if s.cash < p then
			return false, "Need " .. money(p)
		end
		s.cash -= p
		ag.op = { k = y, ri = O.rv and ri or nil, ["end"] = now + O.d * DAY * (ctx.dev and 0.05 or 1), p = p }
		return true, ("%s is on the mission"):format(ag.n)
	end
	return false, "Unknown action"
end

-- screens ------------------------------------------------------------------------------------
local ui = { n = nil, b = nil, pg = 1, pick = "n" }
local function agencyUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local x = type(s.intel) == "table" and s.intel or {}
	local o = 0
	local function txt(t, col, size, font)
		o += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, o)
	end
	local need = I.NlcNeed(s, kit.dev)
	o += 1
	kit.section(body, "☢️ Nuclear licence", o)
	if need then
		txt("Every government needs the World Council's approval to build or launch nukes, hydrogen bombs and ICBMs.")
		o += 1
		kit.pill(kit.buttons(body, o), "Apply to the World Council", "solid", function()
			kit.act("more", "intel", "nlc")
		end)
	else
		txt("Approved. You may build and launch nukes, hydrogen bombs and ICBMs.", T.good)
	end
	local ld = leader(s)
	if ld then
		local A = require(Shared:WaitForChild("Army"))
		local m = s.pol.mil or {}
		local any = false
		for _, k in ipairs(A.WORDER) do
			if ((m.wpn or {})[k] or 0) > 0 and I.WT.fail[k] then
				if not any then
					any = true
					o += 1
					kit.section(body, "Weapon tests", o)
					o += 1
				end
				local br = kit.buttons(body, o)
				kit.pill(br, ("Test %s (%d in stock, %d%% fail)"):format(A.W[k].n, m.wpn[k], I.WT.fail[k] * 100), "chip", function()
					kit.act("more", "intel", "test", k)
				end)
				kit.pill(br, "📍 Pick a site", "ghost", function() -- web wtStart: tap the globe
					I.PickTest(k, kit.toast or function() end, function(...) kit.act(...) end)
				end)
				o += 1
			end
		end
	end
	for i, l in ipairs((s.wtest and s.wtest.l) or {}) do
		if i <= 4 then
			txt("• " .. (l.txt or ""))
		end
	end
	o += 1
	kit.section(body, "🕵️ Intelligence Agency", o)
	if not x.on then
		txt(ld and "Found the agency to run spy networks, cyber attacks, false flags and counterintelligence." or "Only the Leader of a country can found an Intelligence Agency.")
		if ld then
			o += 1
			kit.pill(kit.buttons(body, o), "Found the agency · " .. kit.money(I.C.price), "solid", function()
				kit.act("more", "intel", "buy")
			end)
		end
		return
	end
	txt(("Operations: %d run, %d succeeded%s"):format(x.n or 0, x.ok or 0, (x.ci or 0) > now and (" · home shielded %.1f h"):format((x.ci - now) / DAY * 24) or ""), T.ink, 13, kit.MONO)
	txt(("Target: %s%s  (tap a country below, then an operation)"):format(ui.n or "none", ui.b and (" / second: " .. ui.b) or ""), T.accent, 13, kit.BOLD)
	o += 1
	local pr = kit.buttons(body, o)
	kit.pill(pr, "Pick target", ui.pick == "n" and "solid" or "ghost", function()
		ui.pick = "n"
		kit.repaint()
	end)
	kit.pill(pr, "Pick second country", ui.pick == "b" and "solid" or "ghost", function()
		ui.pick = "b"
		kit.repaint()
	end)
	o += 1
	local cr = kit.buttons(body, o)
	for _, n in ipairs(COUNTRIES) do
		local lv = I.Net(s, n)
		kit.pill(cr, n .. (lv > 0 and (" ·" .. lv) or ""), (ui.n == n or ui.b == n) and "solid" or "ghost", function()
			if ui.pick == "n" then
				ui.n = n
			else
				ui.b = n
			end
			kit.repaint()
		end)
	end
	for _, k in ipairs(I.OPS) do
		local Tp = I.OP[k]
		o += 1
		local r = kit.row(body, o)
		local cd = (x.cd and x.cd[k] or 0) - now
		kit.text(r, ("%s · %s"):format(Tp.s, Tp.n), 13, T.ink, kit.BOLD, 1)
		kit.text(r, Tp.d, 12, T.muted, kit.SANS, 2)
		local tgt = Tp.self and s.pol and s.pol.c or ui.n
		if cd > 0 and not kit.dev then
			kit.text(r, ("Ready in %d min"):format(math.ceil(cd / 60)), 12, T.muted, kit.MONO, 3)
		elseif tgt then
			kit.pill(kit.buttons(r, 3), ("Run · %s · %d%%"):format(kit.money(I.Cost(s, k, tgt)), math.floor(I.Odds(s, k, tgt, kit.dev) * 100 + 0.5)), "chip", function()
				kit.act("more", "intel", "op", k, ui.n, ui.b)
			end)
		end
	end
	for _, l in ipairs(x.log or {}) do
		txt((l.ok and "✅ " or "❌ ") .. l.res, l.ok and T.ink or T.bad)
	end
end
local spick = { ri = nil }
local function spyUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local x = type(s.cspy) == "table" and s.cspy or {}
	local inc = require(Shared:WaitForChild("Bank")).IncomeHr(s)
	local Retail = require(Shared:WaitForChild("Retail"))
	local o = 0
	local function txt(t, col, size, font)
		o += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, o)
	end
	txt("Hire agents and send them against rival companies. A caught agent is lost and you pay a fine; a law firm of your own makes that much rarer.")
	txt(("Missions: %d · succeeded %d · caught %d%s"):format(x.n or 0, x.ok or 0, x.caught or 0, (x.sh or 0) > now and " · shielded from rival lawsuits" or ""), T.ink, 13, kit.MONO)
	o += 1
	kit.pill(kit.buttons(body, o), ("Hire an agent · %s (%d/%d)"):format(kit.money(I.HireP(s, inc)), #(x.ag or {}), I.SPY.max), "solid", function()
		kit.act("more", "intel", "hire")
	end)
	o += 1
	kit.section(body, "Target rival", o)
	o += 1
	local rr = kit.buttons(body, o)
	for i, r in ipairs(Retail.RIVALS) do
		if s.rivals and s.rivals[i] then
			kit.pill(rr, r.n, spick.ri == i and "solid" or "ghost", function()
				spick.ri = i
				kit.repaint()
			end)
		end
	end
	for i, a in ipairs(x.ag or {}) do
		o += 1
		local r = kit.row(body, o)
		kit.text(r, ("Agent %s · skill %d/5"):format(a.n, a.sk), 13, T.ink, kit.BOLD, 1)
		if a.op then
			kit.text(r, ("On mission: %s · back in %.1f h"):format(I.SPY.op[a.op.k].n, math.max(0, (a.op["end"] - now) / DAY * 24)), 12, T.muted, kit.SANS, 2)
		else
			local br = kit.buttons(r, 2)
			for _, k in ipairs(I.SPYOPS) do
				local O = I.SPY.op[k]
				kit.pill(br, ("%s · %s · %d%%"):format(O.n, kit.money(I.OpP(k, inc)), math.floor(I.SpyOdds(a, k, kit.dev) * 100 + 0.5)), "chip", function()
					kit.act("more", "intel", "send", i, k, spick.ri)
				end)
			end
		end
	end
	for _, l in ipairs(x.log or {}) do
		txt((l.ok and "✔ " or "✗ ") .. l.t, l.ok and T.ink or T.bad)
	end
end
I.APPS = { intel = { { "intel", "Intelligence", "334155", "🛰" }, agencyUI }, spy = { { "spy", "Spies", "1e293b", "🕵️" }, spyUI } }
return I

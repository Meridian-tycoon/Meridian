-- Aurora airfield (web AIRF, AF, afBuy, afStrike, afSpy, afLift, afDrop, AF_DROP; index.html ~17342-17380). Cleared accounts only:
-- on Roblox that is the dev account (ctx.dev), the same gate as Station Aurora itself. Every other player gets a refusal.
--   SR-71 (Jetfire): spy flight over any country (enemy strength, cities, damaged cities, its player government), 5 min cooldown.
--   C-130: hidden airlift to any city (20 s, instant with the tanker) and relief airdrops that rebuild 65% of a city's damage (15 min).
--   B-2: stealth strike with Aurora warheads on any city: no war, no sanctions, no approval cost, posted to the shared feed as
--        "Unknown" from "an unknown origin" (Pulse.Strike); damage through Army's strike list like a normal strike (Civil reads it).
--   Hangar crew halves every cooldown, radar-absorbent coating lets the B-2 carry 3 warheads, the tanker makes the airlift instant.
-- Roblox: Station Aurora is an interior you enter from the phone, so the B-2 does not ask you to be at the station first;
-- the SR-71's faster Aurora flight has no Roblox counterpart (no Aurora trip).
-- s.ant.af = {pl = {k = 1}, wh = {k = n}, up = {k = 1}, cd = {k = until}, spy = report, lift = {to, at}}
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local F = { KEY = "af" }
F.PL = { sr71 = { n = "SR-71 (Jetfire)", i = "🛩", cost = 25e9 }, c130 = { n = "C-130 Hercules", i = "✈", cost = 5e9 }, b2 = { n = "B-2 Spirit", i = "🦇", cost = 80e9 } }
F.WH = { conv = { n = "Stealth bunker buster", k = "msl", cost = 50e6 }, nuke = { n = "Untraceable nuclear warhead", k = "nuke", cost = 2e9 }, hbomb = { n = "Untraceable thermonuclear warhead", k = "hbomb", cost = 150e9 } }
F.UP = { crew = { n = "Hangar crew", cost = 3e9 }, coat = { n = "Radar-absorbent coating", cost = 10e9 }, tank = { n = "Aerial refuelling tanker", cost = 4e9 } }
F.CD = { b2 = 600, spy = 300, drop = 900 } -- seconds (web AIRF.cd ms)
F.DROP, F.LIFT = 0.65, 20
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
function F.S(s)
	s.ant = type(s.ant) == "table" and s.ant or {}
	local f = type(s.ant.af) == "table" and s.ant.af or {}
	s.ant.af = f
	for _, k in ipairs({ "pl", "wh", "up", "cd" }) do
		f[k] = type(f[k]) == "table" and f[k] or {}
	end
	return f
end
function F.Cd(s, k, now)
	return math.max(0, (tonumber(F.S(s).cd[k]) or 0) - now)
end
local function set(f, k, now)
	f.cd[k] = now + F.CD[k] * (f.up.crew and 0.5 or 1)
end
local function wait(t)
	return t >= 60 and ("%d min"):format(math.ceil(t / 60)) or ("%d s"):format(math.ceil(t))
end
local function land(s, f)
	local c = Data.Cities[f.lift.to]
	s.loc = { city = f.lift.to }
	f.lift = nil
	return ("✈ C-130 landed in %s. No flight was tracked."):format(c and c.name or "?")
end
function F.Tick(s, log, ctx)
	local f = type(s.ant) == "table" and type(s.ant.af) == "table" and s.ant.af
	if f and type(f.lift) == "table" and ctx.now >= (tonumber(f.lift.at) or 0) then
		if s.trip or not Data.Cities[tonumber(f.lift.to) or 0] then
			f.lift = nil
		else
			table.insert(log, land(s, f))
		end
	end
end
function F.Act(s, ctx, a, x, y, z)
	local now = ctx.now
	if not ctx.dev then
		return false, "Station Aurora's airfield is for cleared accounts only"
	end
	local f = F.S(s)
	if a == "buy" then -- web afBuy(kind, k)
		local T = (x == "pl" and F.PL or x == "up" and F.UP or x == "wh" and F.WH or {})[y]
		if not T then
			return false, "Pick something to buy"
		end
		if x ~= "wh" and f[x][y] then
			return false, "Already owned"
		end
		if s.cash < T.cost then
			return false, ("%s costs %s"):format(T.n, money(T.cost))
		end
		s.cash -= T.cost
		if x == "wh" then
			f.wh[y] = (tonumber(f.wh[y]) or 0) + 1
		else
			f[x][y] = 1
		end
		return true, ("%s %s %s"):format(x == "pl" and T.i or "✅", T.n, x == "wh" and "added to the Aurora armory" or "is ready at Station Aurora")
	elseif a == "b2" then -- web afStrike
		local ci, W = tonumber(x), F.WH[y]
		local c = ci and Data.Cities[ci]
		if not f.pl.b2 then
			return false, "Buy the B-2 first"
		end
		if not (c and W) then
			return false, "Pick a target city"
		end
		local cd = F.Cd(s, "b2", now)
		if cd > 0 then
			return false, "B-2 is refuelling · ready in " .. wait(cd)
		end
		local have = math.floor(tonumber(f.wh[y]) or 0)
		if have < 1 then
			return false, ("No %s in the armory"):format(W.n:lower())
		end
		local n = math.max(1, math.min(f.up.coat and 3 or 1, math.floor(tonumber(z) or 1), have))
		local k = W.k
		local b = type(s.bunk) == "table" and s.bunk
		if (k == "nuke" or k == "hbomb") and s.loc and s.loc.city == ci and not (b and b.inb and tonumber(b.city) == ci) then
			return false, ("You are in %s: that would kill you"):format(c.name)
		end
		local Army = require(Shared:WaitForChild("Army"))
		local m, AW = Army.M(s), Army.W[k]
		m.strikes = m.strikes or {}
		f.wh[y] = have - n
		set(f, "b2", now)
		for _ = 1, n do -- web dmgStrike per warhead; Civil applies each entry once
			table.insert(m.strikes, { city = ci, k = k, t = now, till = now + AW.days * 3600, dmg = AW.city * Army.WC.ownHit, from = "an unknown origin" })
		end
		pcall(function()
			require(Shared:WaitForChild("Pulse")).Strike(s, k, "an unknown origin", ci, false, "Unknown", false, now)
		end)
		return true, ("🦇 B-2 %s%s %s on %s, %s · untraceable"):format(n > 1 and (n .. "× ") or "", AW.i, W.n, c.name, c.country)
	elseif a == "spy" then -- web afSpy
		if not f.pl.sr71 then
			return false, "Buy the SR-71 (Jetfire) first"
		end
		local cd = F.Cd(s, "spy", now)
		if cd > 0 then
			return false, "Jetfire is refuelling · ready in " .. wait(cd)
		end
		if type(x) ~= "string" or x == "" then
			return false, "Pick a country"
		end
		local Army = require(Shared:WaitForChild("Army"))
		local C = require(Shared:WaitForChild("Civil"))
		local cs, dm = 0, {}
		for i, c in ipairs(Data.Cities) do
			if c.country == x then
				cs += 1
				local l = C.DmgLvl(s, i, now)
				if l > 0.01 and #dm < 6 then
					table.insert(dm, ("%s %d%%"):format(c.name, math.floor(l * 100 + 0.5)))
				end
			end
		end
		if cs == 0 then
			return false, "Pick a country"
		end
		set(f, "spy", now)
		local w = s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[x]
		local ok, str = pcall(Army.Enemy, x)
		f.spy = { c = x, t = now, str = math.floor(type(w) == "table" and (w.enemyStr or 0) or ok and str or 0), cities = cs, dm = dm }
		return true, ("🛩 Jetfire overflight of %s complete"):format(x)
	elseif a == "lift" then -- web afLift
		local ci = tonumber(x)
		local c = ci and Data.Cities[ci]
		if not f.pl.c130 then
			return false, "Buy the C-130 first"
		end
		if s.trip or f.lift then
			return false, "Finish your trip first"
		end
		if require(Shared:WaitForChild("Underground")).Jailed(s) then
			return false, "You can't fly from prison"
		end
		if not c then
			return false, "Pick a city"
		end
		if require(Shared:WaitForChild("Civil")).Unh(s, ci, now) then
			return false, c.name .. " is uninhabitable"
		end
		f.lift = { to = ci, at = now + (f.up.tank and 0 or F.LIFT) }
		if f.up.tank then
			return true, land(s, f)
		end
		return true, ("✈ C-130 airborne to %s · %d s, no flight line"):format(c.name, F.LIFT)
	elseif a == "drop" then -- web afDrop: rebuild AF_DROP of the damage now
		local ci = tonumber(x)
		local c = ci and Data.Cities[ci]
		if not f.pl.c130 then
			return false, "Buy the C-130 first"
		end
		local cd = F.Cd(s, "drop", now)
		if cd > 0 then
			return false, "C-130 is loading · ready in " .. wait(cd)
		end
		if not c then
			return false, "Pick a city"
		end
		local C = require(Shared:WaitForChild("Civil"))
		local o = s.dmg and s.dmg[tostring(ci)]
		local l = C.DmgLvl(s, ci, now)
		if type(o) ~= "table" or not (l > 0.01) then
			return false, c.name .. " has no damage to repair"
		end
		set(f, "drop", now)
		o.l0, o.t = math.floor(l * (1 - F.DROP) * 1e4 + 0.5) / 1e4, now
		return true, ("📦 Relief airdrop over %s: %d%% of the damage rebuilt"):format(c.name, math.floor(F.DROP * 100 + 0.5))
	end
	return false, "Unknown action"
end

-- phone: Station Aurora › Airfield (dev only)
local ui = { city = 1, wh = "conv", n = 1 }
function F.UI(body, kit)
	if not kit.dev then
		return
	end
	local s, T = kit.state, kit.T
	local f = type(s.ant) == "table" and type(s.ant.af) == "table" and s.ant.af or { pl = {}, wh = {}, up = {}, cd = {} }
	local now = os.time()
	local n = 20
	local function act(...)
		kit.act("more", "af", ...)
	end
	local function row(t)
		n += 1
		local r = kit.row(body, n)
		kit.text(r, t, 12, T.ink, kit.SANS, 1)
		return kit.buttons(r, 2)
	end
	kit.section(body, "🛩 Aurora airfield (no flight paths are ever drawn)", n)
	for _, k in ipairs({ "sr71", "c130", "b2" }) do
		local P = F.PL[k]
		local b = row(("%s %s · %s"):format(P.i, P.n, (f.pl or {})[k] and "in the hangar" or money(P.cost)))
		if not (f.pl or {})[k] then
			kit.pill(b, "Buy", "solid", function()
				act("buy", "pl", k)
			end)
		end
	end
	for _, k in ipairs({ "crew", "coat", "tank" }) do
		local U = F.UP[k]
		local b = row(("%s · %s"):format(U.n, (f.up or {})[k] and "owned" or money(U.cost)))
		if not (f.up or {})[k] then
			kit.pill(b, "Buy", "chip", function()
				act("buy", "up", k)
			end)
		end
	end
	local c = Data.Cities[ui.city] or Data.Cities[1]
	local bc = row(("Target: %s, %s"):format(c.name, c.country))
	kit.pill(bc, "◀", "ghost", function()
		ui.city = (ui.city - 2) % #Data.Cities + 1
		kit.repaint()
	end)
	kit.pill(bc, "▶", "ghost", function()
		ui.city = ui.city % #Data.Cities + 1
		kit.repaint()
	end)
	kit.pill(bc, "Where I am", "chip", function()
		ui.city = s.loc and s.loc.city or ui.city
		kit.repaint()
	end)
	for _, k in ipairs({ "conv", "nuke", "hbomb" }) do
		local W = F.WH[k]
		local b = row(("%s × %d · %s each"):format(W.n, math.floor(tonumber((f.wh or {})[k]) or 0), money(W.cost)))
		kit.pill(b, "Buy 1", "chip", function()
			act("buy", "wh", k)
		end)
		kit.pill(b, "🦇 B-2 strike", "solid", function()
			act("b2", ui.city, k, f.up and f.up.coat and 3 or 1)
		end)
	end
	local cd = function(k)
		local t = math.max(0, (tonumber((f.cd or {})[k]) or 0) - now)
		return t > 0 and (" · ready in " .. wait(t)) or ""
	end
	local b2 = row("C-130 and SR-71" .. cd("drop") .. cd("spy"))
	kit.pill(b2, "✈ Airlift here", "chip", function()
		act("lift", ui.city)
	end)
	kit.pill(b2, "📦 Relief airdrop", "chip", function()
		act("drop", ui.city)
	end)
	kit.pill(b2, "🛩 Spy " .. c.country, "chip", function()
		act("spy", c.country)
	end)
	local sp = f.spy
	if type(sp) == "table" then
		n += 1
		kit.text(body, ("🛩 %s: enemy strength %d · %d cities%s"):format(tostring(sp.c), sp.str or 0, sp.cities or 0, #(sp.dm or {}) > 0 and (" · damaged: " .. table.concat(sp.dm, ", ")) or " · no damage"), 12, T.muted, kit.MONO, n)
	end
end
return F

-- Mission control screen (web spOpen / spDraw, index.html ~14390): Overview KPIs and the spaceport table, the Fleet orbit table
-- (SATORB orbit, age, health, Replace / Deorbit) and the Launch log. Client-only view, lazily required from the phone Space app
-- (Main.client.lua) inside a pcall; every button sends the existing "space" remote actions, which the server validates.
-- The Moon colony, Mars base, Command station, Ore exchange and World registry tabs live in their own phone cards on Roblox.
local Shared = script.Parent
local M = {}
M.TABS = { { "ov", "Overview" }, { "fl", "Fleet" }, { "lg", "Launch log" } }
M.SATORB = { { 51.6, -40, 0, 90 }, { 28.5, 70, 2.1, 110 }, { 97.4, 160, 4.2, 100 } } -- web SATORB [inclination, node lon, phase, minutes per orbit]
M.tab = "ov"

local function f1(v)
	return ("%.1f"):format(math.floor(v * 10 + 0.5) / 10)
end
-- web spDraw ov: the KPI numbers (pure, stub-tested)
function M.Kpis(s, SP, now)
	local sp = type(s.space) == "table" and s.space or { fl = {}, log = {} }
	local P = SP.Ports(s)
	local ready, worn, ok = 0, 0, 0
	for _, p in ipairs(P) do
		ready += math.floor(p.st.launches or 0)
	end
	for _, x in ipairs(sp.fl or {}) do
		if SP.Hp(x, now) <= 0 then
			worn += 1
		end
	end
	for _, x in ipairs(sp.log or {}) do
		if x.ok then
			ok += 1
		end
	end
	local sats = math.floor(tonumber(s.sats) or 0)
	return { sats = sats, worn = worn, bon = math.min(50, sats * 0.5), ready = ready, rate = SP.Rate(s, P), eta = SP.Eta(s, P), ports = P, ok = ok, logN = #(sp.log or {}), fail = SP.Fail(s), inc = sp.inc or 0 }
end
-- web Fleet tab row: orbit text, age in game days (1 day = 1 real hour), health
function M.FleetRow(x, SP, now)
	local o = M.SATORB[((tonumber(x.o) or 0) % 3) + 1]
	return { id = x.id, t = x.t, orbit = ("%s° · %d min"):format(tostring(o[1]), o[4]), age = f1((now - (x.at or now)) / 3600), hp = math.floor(SP.Hp(x, now) + 0.5), old = x.old }
end

-- k = { body, n, text, row, section, buttons, pill, act, money, T, SANS, BOLD, MONO, render, Data }
function M.UI(state, k)
	local SP = require(Shared:WaitForChild("Space"))
	local now = os.time()
	local n, T = k.n, k.T
	n += 1
	k.section(k.body, "🛰 Mission control", n)
	n += 1
	local tr = k.buttons(k.body, n)
	for _, t in ipairs(M.TABS) do
		k.pill(tr, t[2], M.tab == t[1] and "chipOn" or "chip", function()
			M.tab = t[1]
			k.render()
		end)
	end
	local K = M.Kpis(state, SP, now)
	local function line(t, col, font)
		n += 1
		k.text(k.body, t, 12, col or T.muted, font or k.SANS, n)
	end
	if M.tab == "ov" then
		line(("🛰️ Satellites in orbit %d (%d worn out) · 📈 demand +%.1f%% of +50%%"):format(K.sats, K.worn, K.bon), T.ink, k.MONO)
		line(("🚀 Launches ready %d (%s) · ⏱️ %s/day · %d spaceport%s"):format(K.ready, K.ready > 0 and "in spaceport stock" or #K.ports > 0 and ("next in " .. SP.Dur(K.eta)) or "no spaceport yet", f1(K.rate), #K.ports, #K.ports == 1 and "" or "s"), T.ink, k.MONO)
		line(("📋 Launch log %d/%d successful · 💥 failure %.1f%% · 📡 data fees %s · 🏛 %s per launch"):format(K.ok, K.logN, K.fail * 100, k.money(K.inc), k.money(SP.Pay())), T.ink, k.MONO)
		for _, p in ipairs(K.ports) do
			local inv = type(state.inv) == "table" and state.inv[tostring(p.c)] or {}
			local c = k.Data.Cities[p.c] or { name = "?" }
			line(("%s%s · engines %s · satellites %s · fuel %d · launches %s · %s"):format(c.name, (p.n or 1) > 1 and (" ×" .. p.n) or "", f1(tonumber(inv.engines) or 0), f1(tonumber(inv.satellites) or 0), math.floor(tonumber(inv.fuel) or 0), f1(p.st.launches or 0), (p.k or 1) < 1 and "Short of inputs" or "Running"))
		end
		if #K.ports == 0 then
			line("No spaceport yet. Build one on an industrial site (needs rocket engines, satellites and fuel).")
		end
	elseif M.tab == "fl" then
		local fl = type(state.space) == "table" and state.space.fl or {}
		line(("Your satellites · %d"):format(#fl), T.ink, k.BOLD)
		for i = #fl, 1, -1 do
			local x = M.FleetRow(fl[i], SP, now)
			n += 1
			local r = k.row(k.body, n)
			local ty = SP.T[x.t] or { "?", "?" }
			k.text(r, ("#%d %s %s · %s · %s days · health %d%%%s"):format(x.id, ty[2], ty[1], x.orbit, x.age, x.hp, x.old and " · launch sold earlier" or ""), 12, x.hp > 60 and T.good or x.hp > 25 and T.ink or T.bad, k.SANS, 1)
			local br = k.buttons(r, 2)
			k.pill(br, "Replace", "ghost", function()
				k.act("space", "deorbit", x.id, "rep")
			end)
			k.pill(br, "Deorbit", "ghost", function()
				k.act("space", "deorbit", x.id)
			end)
		end
		if #fl == 0 then
			line("No satellites in orbit yet. Launch one from a spaceport above.")
		end
		line(("Health falls from 100%% to 0%% over %d game days. Worn-out satellites still count for demand but lose their type effect."):format(SP.C.life))
	else
		local lg = type(state.space) == "table" and state.space.log or {}
		for _, x in ipairs(lg) do
			local ty = SP.T[x.ty] or { "?", "?" }
			local c = k.Data.Cities[tonumber(x.city) or 0]
			line(("%s · %s · %s %s · %s · %s"):format(os.date("%b %d %H:%M", x.t or now), SP.Ago(x.t or now, now), ty[2], ty[1], c and c.name or "?", x.ok and ("Success · " .. k.money(x.pay or 0)) or "Failed"), x.ok and T.good or T.bad)
		end
		if #lg == 0 then
			line("No launches yet.")
		end
	end
	return n
end
return M

-- Presidential computer government apps (web PRESCFG, pres, presEo, presInvest, presBud, presDay, presRel, presDip, presRed, polPR).
-- A government "day" here is one real hour (Diplomacy.Day and Office.Hour run hourly). s.pres = {eo, eoCd, rel, deal, ally, rcd, bud, ah, invCd, invT, fort (old saves, unused), ci}.
-- Orders and a defence budget fortify an invasion of your country (s.dip.inv.fort, Diplomacy.InvDay); Act "rally" is web dipRally.
local Shared = script.Parent
local Pres = {}
local DAY = 3600
Pres.DAY = DAY
Pres.C = {
	eo = {
		tax = { n = "Tax cut", ic = "💸", d = "Lower taxes for 5 days: approval +6, GDP −1%", days = 5, appr = 6, gdp = -0.01, cd = 10 },
		cur = { n = "Curfew", ic = "🌙", d = "Night curfew for 3 days: approval −4, enemy spies exposed more often (counterintelligence +1 day)", days = 3, appr = -4, ci = 1, cd = 6 },
		mar = { n = "Martial law", ic = "🪖", d = "Army takes the streets for 4 days: approval −10, invasion defence +20", days = 4, appr = -10, fort = 20, cd = 12 },
		emg = { n = "State of emergency", ic = "🚨", d = "Emergency powers for 3 days: approval +3, costs 2% of GDP-sized funds, invasion defence +10", days = 3, appr = 3, fort = 10, cost = 0.02, cd = 8 },
	},
	eoOrder = { "tax", "cur", "mar", "emg" },
	bud = { def = 30, hea = 25, inf = 25, intl = 20 },
	budOrder = { "def", "hea", "inf", "intl" },
	budL = {
		def = { "🪖 Defence", "Above 30%: invasion defence grows every day" },
		hea = { "🏥 Health", "Above 25%: approval rises every day; below, it falls" },
		inf = { "🏗 Infrastructure", "Above 25%: GDP grows faster" },
		intl = { "🕵️ Intelligence", "Above 25%: more counterintelligence cover" },
	},
	envoy = 25e6,
	deal = { min = 20, days = 30, gdp = 0.01 },
	ally = { min = 50, fort = 10 },
	recall = { rel = -25, appr = 2 },
	red = { mult = 2, p = 0.6, cut = 12, min = 1e6 },
	inv = { tiers = { 0.005, 0.01, 0.02 }, cost = 5e-3, cd = 1, max = 6 },
}
local function Off()
	return require(Shared:WaitForChild("Office"))
end
local function Dip()
	return require(Shared:WaitForChild("Diplomacy"))
end
local function money(n)
	n = math.floor(n + 0.5)
	local a = math.abs(n)
	local u = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
	for _, x in ipairs(u) do
		if a >= x[1] then
			return (n < 0 and "-$" or "$") .. ("%.2f%s"):format(a / x[1], x[2])
		end
	end
	return (n < 0 and "-$" or "$") .. a
end
Pres.Money = money
function Pres.S(s)
	s.pres = type(s.pres) == "table" and s.pres or {}
	local x = s.pres
	for _, k in ipairs({ "eo", "eoCd", "rel", "deal", "ally", "rcd" }) do
		x[k] = type(x[k]) == "table" and x[k] or {}
	end
	if type(x.bud) ~= "table" then
		x.bud = table.clone(Pres.C.bud)
	end
	x.ah = type(x.ah) == "table" and x.ah or {}
	x.fort, x.ci, x.invT, x.invCd = x.fort or 0, x.ci or 0, x.invT or 0, x.invCd or 0
	return x
end
-- Presidential office shop: government tools (web PRES_FX 9802, PRES_ITEMS tools 9812, presFx 9889, presBuy 10404). s.poff = {tools = {k = 1}}.
-- Bought once by a Leader; the bonuses count only while you are Leader and are capped per kind. "intel" is the Intelligence Agency
-- (the same $25M purchase as Intel.lua "Found the agency": buying either marks both); "milint" unlocks the Missions page.
-- Not ported: decor items placed in the 3D office (wave 7: needs the room placement UI).
Pres.FX = {
	cd = { sg = "-", n = "government cooldowns", cap = 0.12 },
	cost = { sg = "-", n = "government action costs", cap = 0.10 },
	pr = { sg = "+", n = "approval from PR campaigns", cap = 0.12 },
	drift = { sg = "-", n = "approval decay", cap = 0.15 },
	loy = { sg = "-", n = "loyalty decay in controlled countries", cap = 0.12 },
	upk = { sg = "-", n = "army upkeep", cap = 0.10 },
}
Pres.FXORDER = { "cd", "cost", "pr", "drift", "loy", "upk" }
Pres.TOOLS = {
	briefing = { n = "Daily briefing binder", i = "📋", price = 2.4e6, fx = { cd = 0.04 }, d = "Staff pre-brief every decision." },
	hotline = { n = "Red hotline phone", i = "☎️", price = 3.9e6, fx = { cd = 0.06 }, d = "Skip the switchboard on every call." },
	ledger = { n = "Treasury ledger", i = "📒", price = 4.5e6, fx = { cost = 0.05 }, d = "Tighter books on every government bill." },
	budgetseal = { n = "Budget committee seal", i = "🖋️", price = 2.8e6, fx = { cost = 0.03 }, d = "Stamp out the padding." },
	pollster = { n = "Polling tablet", i = "📈", price = 3.6e6, fx = { pr = 0.07 }, d = "Aim PR where voters listen." },
	prompter = { n = "Teleprompter", i = "🎙️", price = 2.2e6, fx = { pr = 0.05 }, d = "Every speech lands." },
	approvalwall = { n = "Approval wall display", i = "📊", price = 6.5e6, fx = { drift = 0.10 }, d = "Catch slumps early." },
	giftcase = { n = "Diplomatic gift cabinet", i = "🎁", price = 3.2e6, fx = { loy = 0.08 }, d = "Allies stay friendly longer." },
	quarter = { n = "Quartermaster's ledger", i = "🗂️", price = 4.2e6, fx = { upk = 0.06 }, d = "Cut waste in the barracks." },
	logmap = { n = "Logistics map table", i = "🗺️", price = 3e6, fx = { upk = 0.04 }, d = "Fewer idle convoys." },
	milint = { n = "Military Intelligence", i = "🛰️", price = 8.5e6, fx = {}, unlock = "Unlocks the Missions page in the Military dashboard", d = "Satellite feeds, field agents and a war room." },
	intel = { n = "Intelligence Agency", i = "🕵️", price = 25e6, fx = {}, unlock = "Unlocks the Intelligence page (spies, satellites, cyber ops, false flags) in the Military dashboard", d = "HUMINT, SIGINT, IMINT, OSINT, cyber and covert action against any country." },
}
Pres.TORDER = { "briefing", "hotline", "ledger", "budgetseal", "pollster", "prompter", "approvalwall", "giftcase", "quarter", "logmap", "milint", "intel" }
function Pres.Tools(s)
	s.poff = type(s.poff) == "table" and s.poff or {}
	s.poff.tools = type(s.poff.tools) == "table" and s.poff.tools or {}
	if type(s.intel) == "table" and s.intel.on then
		s.poff.tools.intel = 1 -- founded from the Intel screen before the shop existed
	end
	return s.poff.tools
end
function Pres.Owns(s, k)
	return type(s.poff) == "table" and type(s.poff.tools) == "table" and s.poff.tools[k] == 1 or (k == "intel" and type(s.intel) == "table" and s.intel.on == true)
end
-- web presFx(kind): the sum of owned tools' bonuses of that kind, capped; 0 unless you are Leader
function Pres.Fx(s, kind)
	local F = Pres.FX[kind]
	if not F or type(s.poff) ~= "table" or type(s.poff.tools) ~= "table" or not Off().Leader(s) then
		return 0
	end
	local v = 0
	for k, on in pairs(s.poff.tools) do
		local it = Pres.TOOLS[k]
		if on == 1 and it and it.fx[kind] then
			v += it.fx[kind]
		end
	end
	return math.min(F.cap, v)
end
function Pres.FxText(it)
	if it.unlock then
		return it.unlock
	end
	local o = {}
	for _, k in ipairs(Pres.FXORDER) do
		if it.fx[k] then
			table.insert(o, ("%s%d%% %s"):format(Pres.FX[k].sg, math.floor(it.fx[k] * 100 + 0.5), Pres.FX[k].n))
		end
	end
	return table.concat(o, ", ")
end
-- web presBuy (tools)
function Pres.Buy(s, k)
	local it = Pres.TOOLS[k]
	if not it then
		return false, "Unknown item"
	end
	if not Off().Leader(s) then
		return false, "Only a Leader can shop for the office"
	end
	if Pres.Owns(s, k) then
		return false, "You already own that"
	end
	if s.cash < it.price then
		return false, ("Need %s for that"):format(money(it.price))
	end
	s.cash -= it.price
	Pres.Tools(s)[k] = 1
	if k == "intel" then
		s.intel = type(s.intel) == "table" and s.intel or {}
		s.intel.on = true
	end
	return true, ("%s installed: %s"):format(it.n, Pres.FxText(it))
end
function Pres.EoOn(s, k)
	return (Pres.S(s).eo[k] or 0) > os.time()
end
local function lead(s)
	return Off().Leader(s)
end
local function pc(s)
	return s.pol and s.pol.c
end
-- tension 0..100 between the player's country and n (Roblox wars carry levels 0..4)
function Pres.Tens(s, n)
	local c = pc(s)
	for _, w in ipairs(s.wars or {}) do
		if (w.a == c and w.b == n) or (w.a == n and w.b == c) then
			return math.min(100, (w.l or 0) * 25 + 10)
		end
	end
	return 0
end
function Pres.War(s, n)
	local m = s.pol and s.pol.mil
	if m and m.wars and m.wars[n] then
		return true
	end
	local c = pc(s)
	for _, w in ipairs(s.wars or {}) do
		if ((w.a == c and w.b == n) or (w.a == n and w.b == c)) and (w.l or 0) >= 4 then
			return true
		end
	end
	return false
end
function Pres.Rel(s, n)
	local x = Pres.S(s)
	if Pres.War(s, n) then
		return -100
	end
	local r = 50 - Pres.Tens(s, n) * 1.2 + (x.rel[n] or 0) + (x.ally[n] and 25 or 0) + (x.deal[n] and 10 or 0)
	return math.clamp(math.floor(r + 0.5), -100, 100)
end
function Pres.InvCost(s, c, f)
	return math.floor((Dip().S(s).gdp[c] or 100) * 1e9 * f * Pres.C.inv.cost + 0.5)
end
function Pres.RedCost(s, n)
	local c = pc(s)
	for _, w in ipairs(s.wars or {}) do
		if (w.a == c and w.b == n) or (w.a == n and w.b == c) then
			return math.max(Pres.C.red.min, require(Shared:WaitForChild("War")).Cost(w) * Pres.C.red.mult)
		end
	end
	return Pres.C.red.min
end
-- budget: set one share, the others keep their proportions, whole numbers 0..70, total exactly 100
local function setBud(b, k, v)
	v = math.clamp(math.floor((tonumber(v) or 0) + 0.5), 0, 70)
	local others, w, sum = {}, {}, 0
	for _, z in ipairs(Pres.C.budOrder) do
		if z ~= k then
			table.insert(others, z)
			w[z] = math.max(0, b[z] or 0)
			sum += w[z]
		end
	end
	if sum <= 0 then
		for _, z in ipairs(others) do
			w[z] = 1
		end
		sum = #others
	end
	local rest, want = 100 - v, {}
	for _, z in ipairs(others) do
		want[z] = w[z] / sum * rest
		b[z] = math.min(70, math.floor(want[z]))
	end
	b[k] = v
	local left = rest
	for _, z in ipairs(others) do
		left -= b[z]
	end
	for _ = 1, 500 do
		if left <= 0 then
			break
		end
		local best
		for _, z in ipairs(others) do
			if b[z] < 70 and (not best or want[z] - b[z] > want[best] - b[best]) then
				best = z
			end
		end
		if not best then
			break
		end
		b[best] += 1
		left -= 1
	end
end
-- one government day (real hour): approval history, budget effects, trade deals, order expiry
function Pres.Day(s, log)
	local p = s.pol
	if not p or (p.r or -1) < 0 then
		return
	end
	local x = Pres.S(s)
	table.insert(x.ah, math.floor((p.appr or 0) + 0.5))
	while #x.ah > 30 do
		table.remove(x.ah, 1)
	end
	if not lead(s) then
		return
	end
	local b, c, d = x.bud, p.c, Dip().S(s)
	local hea, inf, dv = (b.hea - 25) * 0.06, (b.inf - 25) * 0.0002, b.def - 30
	if not s.devp or hea > 0 then
		p.appr = math.clamp((p.appr or 0) + hea, 0, 100)
	end
	if d.gdp[c] then
		d.gdp[c] *= 1 + inf
	end
	-- web presDay: a defence budget above 30% fortifies an invasion of your country (Diplomacy s.dip.inv)
	local v = d.inv
	if type(v) == "table" and v.n == c and dv > 0 then
		v.fort = math.min(Dip().INV.fortMax + 40, (tonumber(v.fort) or 0) + dv * 0.2)
	end
	if b.intl > 25 and math.random() < (b.intl - 25) / 60 then
		x.ci = math.max(x.ci, os.time()) + DAY / 2
	end
	local now = os.time()
	for n, t in pairs(x.deal) do
		if t < now then
			x.deal[n] = nil
		else
			if d.gdp[c] then
				d.gdp[c] *= 1 + Pres.C.deal.gdp / 30
			end
			if d.gdp[n] then
				d.gdp[n] *= 1 + Pres.C.deal.gdp / 30
			end
		end
	end
end
-- fortification of the invasion of your country (orders and budget add to it, web presEo/presDay); 0 when no invasion
function Pres.Fort(s)
	local v = s.dip and s.dip.inv
	local p = s.pol
	return (type(v) == "table" and p and v.n == p.c) and (tonumber(v.fort) or 0) or 0
end
function Pres.Act(s, a, k, v, isDev)
	local x, p, now = Pres.S(s), s.pol, os.time()
	if a == "ad" then
		return Off().Act(s, "pr", nil, 0, isDev)
	end
	if a == "tool" then
		return Pres.Buy(s, k)
	end
	if a == "rally" then
		-- web dipRally: any office holder of the invaded country
		return Dip().Rally(s)
	end
	if not lead(s) then
		return false, "Only a Leader can do that"
	end
	local c = p.c
	local d = Dip().S(s)
	if a == "sign" then
		local C = Pres.C.eo[k]
		if not C then
			return false, "Unknown order"
		end
		if Pres.EoOn(s, k) then
			return false, C.n .. " is already in force"
		end
		if (x.eoCd[k] or 0) > now and not isDev then
			return false, C.n .. " is cooling down"
		end
		local cost = C.cost and math.floor((d.gdp[c] or 100) * 1e9 * C.cost / 1000 + 0.5) or 0
		if s.cash < cost then
			return false, "Needs " .. money(cost)
		end
		s.cash -= cost
		x.eo[k] = now + C.days * DAY
		x.eoCd[k] = now + C.cd * DAY
		if not s.devp or C.appr > 0 then
			p.appr = math.clamp((p.appr or 0) + C.appr, 0, 100)
		end
		if C.gdp and d.gdp[c] then
			d.gdp[c] *= 1 + C.gdp
		end
		if C.fort and type(d.inv) == "table" and d.inv.n == c then
			d.inv.fort = math.min(Dip().INV.fortMax + 40, (tonumber(d.inv.fort) or 0) + C.fort)
		end
		if C.ci then
			x.ci = math.max(x.ci, now) + C.ci * DAY
		end
		return true, C.ic .. " " .. C.n .. " signed"
	elseif a == "inv" then
		local f = tonumber(k)
		if not table.find(Pres.C.inv.tiers, f) then
			return false, "Pick an amount"
		end
		if not isDev and x.invCd > now then
			return false, "One investment per day"
		end
		local cap = Dip().Base(c) * Pres.C.inv.max
		if (d.gdp[c] or 0) >= cap then
			return false, c .. "'s economy is at its ceiling"
		end
		local cost = Pres.InvCost(s, c, f)
		if s.cash < cost then
			return false, "Needs " .. money(cost)
		end
		s.cash -= cost
		d.gdp[c] = math.min(cap, d.gdp[c] * (1 + f))
		if not isDev then
			x.invCd = now + Pres.C.inv.cd * DAY
		end
		x.invT += cost
		return true, ("🏗 %s invested: %s GDP +%.1f%%"):format(money(cost), c, f * 100)
	elseif a == "bud" then
		if not x.bud[k] then
			return false, "Unknown budget line"
		end
		setBud(x.bud, k, v)
		return true, "Budget updated"
	end
	local n = k
	if a == "envoy" or a == "deal" or a == "ally" or a == "recall" or a == "red" then
		if type(n) ~= "string" or n == c or not table.find(Dip().COUNTRIES, n) then
			return false, "Pick a country"
		end
	end
	if a == "envoy" then
		if s.cash < Pres.C.envoy then
			return false, "An envoy costs " .. money(Pres.C.envoy)
		end
		if not isDev and (x.rcd[n] or 0) > now then
			return false, "Wait a day before another envoy"
		end
		s.cash -= Pres.C.envoy
		x.rel[n] = math.min(60, (x.rel[n] or 0) + 10)
		x.rcd[n] = now + DAY
		return true, "🕊 Envoy sent to " .. n .. ": relations +10"
	elseif a == "deal" then
		if Pres.Rel(s, n) < Pres.C.deal.min then
			return false, "Relations must be at least " .. Pres.C.deal.min
		end
		if x.deal[n] then
			return false, "A trade deal is already running"
		end
		x.deal[n] = now + Pres.C.deal.days * DAY
		return true, "🤝 Trade deal with " .. n .. " for 30 days"
	elseif a == "ally" then
		if x.ally[n] then
			x.ally[n] = nil
			return true, "Alliance with " .. n .. " ended"
		end
		if Pres.War(s, n) then
			return false, "You are at war with " .. n
		end
		if Pres.Rel(s, n) < Pres.C.ally.min then
			return false, "Relations must be at least " .. Pres.C.ally.min
		end
		x.ally[n] = 1
		return true, "🛡 Alliance with " .. n .. ": invasion defence +" .. Pres.C.ally.fort
	elseif a == "recall" then
		x.rel[n] = math.max(-60, (x.rel[n] or 0) + Pres.C.recall.rel)
		x.ally[n], x.deal[n] = nil, nil
		p.appr = math.min(100, (p.appr or 0) + Pres.C.recall.appr)
		return true, "Ambassador recalled from " .. n
	elseif a == "red" then
		if Pres.Tens(s, n) <= 0 then
			return false, "No tension with " .. n
		end
		local cost = Pres.RedCost(s, n)
		if s.cash < cost then
			return false, "The call costs " .. money(cost)
		end
		s.cash -= cost
		if isDev or math.random() < Pres.C.red.p then
			for _, w in ipairs(s.wars or {}) do
				if ((w.a == c and w.b == n) or (w.a == n and w.b == c)) and (w.l or 0) > 0 and (w.l or 0) < 4 then
					w.l -= 1
				end
			end
			x.rel[n] = math.min(60, (x.rel[n] or 0) + 8)
			return true, "☎️ " .. n .. "'s leader agrees to stand down"
		end
		return true, "☎️ " .. n .. "'s leader hangs up. No deal."
	end
	return false, "Unknown action"
end
return Pres

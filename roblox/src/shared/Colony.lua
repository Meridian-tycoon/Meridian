-- Moon colonies and asteroid mining (web COLCFG, COLT, UPK, COLP.moon, colAi, colRate, colSup, colDefFull, colCost, colWhy, colSend,
-- colProd, colArrive, colHome; ASTCFG, AST, astFail, astLaunch, astLand). Needs a player office and the Lunar outpost research.
-- s.col = {ms = missions, list = colonies, seq, tourists}; s.ast = {ms, log, seq, ok, fail, ore}. One web DAYMS = one real hour.
-- Roblox has no other players' colonies, so sites are free or held by AI space agencies (same seeded clock as the web).
-- The player ore exchange (web oxList/oxBuy, Firestore oreask/oresale) is in Shared/PMarket.lua (kind "ore").
-- Mars colony sites (web COLP.mars, TFCFG.site, tfOpen, tfCheck): CO.MARS lists the 16 sites and their ores; sites 13-16 open with the
-- Mars terraforming meter (Shared/Mars.lua) and CO.TfCheck writes a news line for each milestone. Like the web (colWhy), colonies are not
-- founded on Mars: Mars runs from the Mars base, so there are no Mars colonies to move (colMarsMove) and no Mars ore from colonies.
-- Not ported: player-vs-player assaults, the space manager.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local CO = {}
CO.C = {
	ln = { found = 2, supply = 1, expand = 2, garrison = 1, assault = 2, build = 1, crew = 1, tour = 1 },
	cargo = { found = { robots = 5, electronics = 10, fuel = 200 }, supply = { bread = 20, medicine = 10, fuel = 100 }, expand = { steel = 20, electronics = 10, fuel = 200 }, garrison = {}, assault = {}, build = {}, crew = { medicine = 20, bread = 40, fuel = 150 }, tour = { medicine = 20, bread = 40, fuel = 150 } },
	bcargo = { dome = { steel = 40, electronics = 20, fuel = 200 }, driver = { steel = 40, electronics = 30, fuel = 200 }, lab = { electronics = 40, robots = 10, fuel = 200 }, turret = { steel = 40, armored = 2, fuel = 200 } },
	upMax = 3, dome = 0.3, driver = 0.5, lab = 1, turret = 20, crewX = 1.5, crewDays = 180, tourPay = 5e6, tourN = 10, tourLv = 2, asMax = 4,
	ai = { r = { 20, 160 }, share = 50, lvDays = 60, lvMax = 4, defLv = 10, def0 = 20 }, broker = 0.85,
	unit = { garrison = { armored = 2, drones = 5 }, assault = { armored = 4, drones = 10 } }, grant = 5e7, sup0 = 30, supAdd = 30, supCap = 120, lvMax = 5, ore = 2, rp = 2,
	str = { armored = 15, drones = 5 }, defLv = 10, oreCap = 100000, days = 3,
}
CO.T = { found = { "Found colony", "🏗" }, supply = { "Supply run", "📦" }, expand = { "Expand", "🏙" }, garrison = { "Garrison", "🛡" }, assault = { "Assault", "⚔" }, build = { "Build upgrade", "🔧" }, crew = { "Crew rotation", "👩‍🚀" }, tour = { "Tourist flight", "🎢" } }
CO.TORDER = { "found", "supply", "expand", "garrison", "build", "crew", "tour", "assault" }
CO.UP = { dome = { "Habitat dome", "🫧", "−30% supply use per level" }, driver = { "Mass driver", "🧲", "+50% ore per return ship per level" }, lab = { "Research lab", "🔬", "+100% research per level" }, turret = { "Defence turret", "🗼", "+20 defence per level" } }
CO.UORDER = { "dome", "driver", "lab", "turret" }
CO.SITES = { { "Shackleton Crater", "lice" }, { "Mare Tranquillitatis", "ilm" }, { "Oceanus Procellarum", "kreep" }, { "Tycho", "anor" }, { "Copernicus", "rglass" }, { "Mare Imbrium", "kreep" }, { "Aristarchus", "he3" }, { "South Pole–Aitken", "lice" }, { "Mare Serenitatis", "he3" }, { "Mare Crisium", "ilm" }, { "Grimaldi", "rglass" }, { "Clavius", "anor" } }
-- web COLP.mars: Mars colony sites {name, ore}. Sites 13-16 (web 12-15) open with terraforming (web TFCFG.site, 0-based there).
-- The web refuses colony missions to Mars (colWhy: "Mars now runs from the Mars base tab"), so on Roblox too these sites only open and
-- make the news; Mars itself runs from Shared/Mars.lua.
CO.MARS = {
	n = "Mars", days = 45, win = { every = 15, open = 3 },
	sites = { { "Olympus Mons", "mbas" }, { "Valles Marineris", "hem" }, { "Hellas Basin", "dice" }, { "Jezero Crater", "oliv" }, { "Gale Crater", "jar" }, { "Utopia Planitia", "dice" },
		{ "Elysium", "mbas" }, { "Arcadia Planitia", "perc" }, { "Tharsis", "hem" }, { "Syrtis Major", "oliv" }, { "Argyre", "jar" }, { "Noctis Labyrinthus", "perc" },
		{ "Acidalia Planitia", "dice" }, { "Chryse Planitia", "hem" }, { "Isidis Planitia", "oliv" }, { "Amazonis Planitia", "mbas" } },
}
CO.TF = { site = { [13] = 25, [14] = 50, [15] = 75, [16] = 100 }, ms = { 25, 50, 75, 100 } } -- web TFCFG.site / TFCFG.ms (1-based sites here)
CO.AGENCIES = { "NASA", "CNSA", "Roscosmos", "ESA", "ISRO", "JAXA", "CSA", "Orbitron AI" }
CO.AI0 = 1761609600 -- 2026-10-28 UTC
CO.AST = {
	{ k = "bennu", n = "Bennu", i = "🪨", d = "Near-Earth rubble pile", days = 5, fail = 10, ln = 3, fuel = 300, cash = 2e7, g = "ilm", q = 1500 },
	{ k = "ryugu", n = "Ryugu", i = "🌑", d = "Carbon-rich, helium-3 in the dust", days = 12, fail = 20, ln = 5, fuel = 600, cash = 6e7, g = "he3", q = 1800 },
	{ k = "psyche", n = "16 Psyche", i = "⚙", d = "Metal core, rare earths", days = 20, fail = 30, ln = 6, fuel = 800, cash = 1e8, g = "kreep", q = 6000 },
	{ k = "ceres", n = "Ceres", i = "🧊", d = "Dwarf planet, deuterium ice", days = 30, fail = 40, ln = 8, fuel = 1200, cash = 2e8, g = "dice", q = 3300 },
}
CO.ASTK = {}
for _, a in ipairs(CO.AST) do
	CO.ASTK[a.k] = a
end
local H = 3600
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function h32(str)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end
local function gname(g)
	return Data.Goods[g] and Data.Goods[g].name or g
end

function CO.S(s)
	s.col = s.col or { ms = {}, list = {}, seq = 0, tourists = 0 }
	return s.col
end
function CO.Gov(s)
	return s.pol and (s.pol.r or -1) >= 1 and s.pol.c or nil
end
function CO.Get(s, i)
	for _, x in ipairs(CO.S(s).list) do
		if x.s == i then
			return x
		end
	end
	return nil
end
function CO.Up(x, k)
	return x and x.up and (x.up[k] or 0) or 0
end
function CO.Rate(x)
	return math.max(0.1, 1 - CO.C.dome * CO.Up(x, "dome"))
end
function CO.Sup(x, now)
	return math.max(0, x.sup - ((now or os.time()) - x.supAt) / H * CO.Rate(x))
end
function CO.DefFull(x)
	return CO.C.defLv * x.lv + CO.C.turret * CO.Up(x, "turret") + CO.C.str.armored * x.gar.armored + CO.C.str.drones * x.gar.drones
end
function CO.AiAt(i)
	local h = h32("colai:moon:" .. (i - 1))
	if h % 100 >= CO.C.ai.share then
		return nil
	end
	local r = CO.C.ai.r
	return { a = CO.AGENCIES[h32("colaia:" .. (i - 1) .. ":moon") % #CO.AGENCIES + 1], at = CO.AI0 + (r[1] + (bit32.rshift(h, 7) % (r[2] - r[1] + 1))) * H }
end
function CO.Ai(s, i, now)
	now = now or os.time()
	if CO.Get(s, i) then
		return nil
	end
	local c = CO.AiAt(i)
	if not c or now < c.at then
		return nil
	end
	local lv = math.min(CO.C.ai.lvMax, 1 + (now - c.at) // (CO.C.ai.lvDays * H))
	return { a = c.a, lv = lv, def = CO.C.ai.defLv * lv + CO.C.ai.def0 }
end
function CO.Cost(t, u, b)
	local cargo = {}
	for k, v in pairs(t == "build" and (CO.C.bcargo[b] or {}) or (CO.C.cargo[t] or {})) do
		cargo[k] = v
	end
	if CO.C.unit[t] then
		local k = u == "drones" and "drones" or "armored"
		local m = t == "assault" and math.clamp(math.floor(tonumber(b) or 1), 1, CO.C.asMax) or 1
		cargo[k] = CO.C.unit[t][k] * m
	end
	return CO.C.ln[t], cargo
end
local function inFlight(s, i)
	local out = {}
	for _, m in ipairs(CO.S(s).ms) do
		if not m.ret and m.site == i then
			table.insert(out, m)
		end
	end
	return out
end
function CO.Why(s, i, t, inv, hasLunar, u, b)
	local g = CO.Gov(s)
	if not g then
		return "Only a player who holds office can run a national space colony (Gov tab)"
	end
	if not hasLunar then
		return "Research Lunar outpost first"
	end
	local site = CO.SITES[i]
	if not site or not CO.T[t] then
		return "Pick a site and a mission"
	end
	local x, st = CO.Get(s, i), inFlight(s, i)
	local ai = if x then nil else CO.Ai(s, i)
	if t == "found" then
		if x then
			return site[1] .. " is already held by " .. x.c
		end
		if ai then
			return ("%s is held by %s (level %d): take it with an assault"):format(site[1], ai.a, ai.lv)
		end
		for _, m in ipairs(st) do
			if m.t == "found" then
				return "A founding mission is already on its way there"
			end
		end
	elseif t == "assault" then
		if x then
			return "That's your own colony"
		end
		if not ai then
			return "Nobody holds this site: found a colony instead"
		end
	else
		if not x then
			return "Not your colony"
		end
		local pend = function(tt, bb)
			local n = 0
			for _, m in ipairs(st) do
				if m.t == tt and (not bb or m.b == bb) then
					n += 1
				end
			end
			return n
		end
		if t == "expand" and x.lv + pend("expand") >= CO.C.lvMax then
			return "Already at the top level"
		end
		if t == "build" then
			if not CO.UP[b] then
				return "Pick an upgrade"
			end
			local lv = CO.Up(x, b) + pend("build", b)
			if lv >= CO.C.upMax then
				return ("%s is already at level %d"):format(CO.UP[b][1], CO.C.upMax)
			end
			if x.lv < lv + 1 then
				return ("%s level %d needs a level %d colony"):format(CO.UP[b][1], lv + 1, lv + 1)
			end
		end
		if t == "tour" then
			if x.lv < CO.C.tourLv then
				return ("Tourist flights need a level %d colony"):format(CO.C.tourLv)
			end
			if CO.Up(x, "dome") < 1 then
				return "Tourist flights need a habitat dome (Build upgrade)"
			end
		end
	end
	if not inv then
		return "Pick one of your spaceports"
	end
	local ln, cargo = CO.Cost(t, u, b)
	if (inv.launches or 0) < ln then
		return ("Not enough orbital launches (%d/%d)"):format(math.floor(inv.launches or 0), ln)
	end
	for k, v in pairs(cargo) do
		if (inv[k] or 0) < v then
			return ("Not enough %s (%d/%d)"):format(string.lower(gname(k)), math.floor(inv[k] or 0), v)
		end
	end
	return ""
end
function CO.Send(s, i, t, from, inv, hasLunar, u, b)
	local why = CO.Why(s, i, t, inv, hasLunar, u, b)
	if why ~= "" then
		return false, why
	end
	local c0 = CO.S(s)
	local ln, cargo = CO.Cost(t, u, b)
	inv.launches -= ln
	for k, v in pairs(cargo) do
		inv[k] -= v
	end
	local now = os.time()
	local uk = u == "drones" and "drones" or "armored"
	local n = CO.C.unit[t] and cargo[uk] or 0
	c0.seq += 1
	table.insert(c0.ms, { id = c0.seq, site = i, t = t, at = now, eta = now + CO.C.days * H, from = from, c = CO.Gov(s), u = uk, n = n, atk = t == "assault" and CO.C.str[uk] * n or 0, b = t == "build" and b or nil })
	return true, ("%s %s to %s (Moon) launched: arrives in %d h"):format(CO.T[t][2], CO.T[t][1], CO.SITES[i][1], CO.C.days)
end
function CO.Prod(x, now)
	local el = math.max(0, (now - x.supAt) / H)
	local r = CO.Rate(x)
	local eff = math.min(el, x.sup / r)
	if eff > 0 then
		local cx = math.max(0, math.min(x.supAt + eff * H, x.crewTo or 0) - x.supAt) / H
		x.ore = math.min(CO.C.oreCap, x.ore + CO.C.ore * x.lv * (eff + (CO.C.crewX - 1) * cx))
		x.rpAcc = (x.rpAcc or 0) + CO.C.rp * x.lv * (1 + CO.C.lab * CO.Up(x, "lab")) * (eff + (CO.C.crewX - 1) * cx)
	end
	x.sup = math.max(0, x.sup - el * r)
	x.supAt = now
end
local function newCol(i, c, lv, at, gar)
	return { s = i, c = c, lv = lv, sup = CO.C.sup0, supAt = at, ore = 0, gar = gar or { armored = 0, drones = 0 }, up = { dome = 0, driver = 0, lab = 0, turret = 0 }, tour = 0, crewTo = 0 }
end
local function arrive(s, m, now, log)
	local c0 = CO.S(s)
	local site = CO.SITES[m.site]
	local x = CO.Get(s, m.site)
	local msg, x2 = "", nil
	if m.t == "found" then
		local ai = if x then nil else CO.Ai(s, m.site, m.eta)
		if x or ai then
			msg = ("🏚 %s was claimed by %s before your ship landed. The crew heads home"):format(site[1], x and x.c or ai.a)
		else
			x2 = newCol(m.site, m.c, 1, m.eta)
			table.insert(c0.list, x2)
			s.cash += CO.C.grant
			msg = ("🌙 %s founded a colony at %s! Government grant %s"):format(m.c, site[1], money(CO.C.grant))
		end
	elseif m.t == "assault" then
		local ai = if x then nil else CO.Ai(s, m.site, now)
		if x then
			msg, x2 = "⚔ " .. site[1] .. " is already yours", x
		elseif not ai then
			msg = "⚔ " .. site[1] .. " was empty when your assault force landed"
		elseif m.atk > ai.def then
			x2 = newCol(m.site, m.c, ai.lv, now, { armored = m.u == "armored" and m.n or 0, drones = m.u == "drones" and m.n or 0 })
			table.insert(c0.list, x2)
			msg = ("⚔ Victory! %s taken from %s (%d vs %d): a level %d colony"):format(site[1], ai.a, m.atk, ai.def, ai.lv)
		else
			msg = ("💥 %s repelled your assault on %s (%d vs %d)"):format(ai.a, site[1], m.atk, ai.def)
		end
	else
		if not x then
			msg = ("📦 %s is no longer yours: the %s cargo was lost"):format(site[1], string.lower(CO.T[m.t][1]))
		else
			CO.Prod(x, now)
			if m.t == "supply" then
				x.sup = math.min(CO.C.supCap, x.sup + CO.C.supAdd)
				msg = ("📦 Supplies landed at %s: %d days in store"):format(site[1], math.floor(x.sup))
			elseif m.t == "expand" then
				x.lv = math.min(CO.C.lvMax, x.lv + 1)
				msg = ("🏙 %s grew to level %d"):format(site[1], x.lv)
			elseif m.t == "build" then
				local b = CO.UP[m.b] and m.b or "dome"
				x.up[b] = math.min(CO.C.upMax, CO.Up(x, b) + 1)
				msg = ("🔧 %s at %s is now level %d"):format(CO.UP[b][1], site[1], x.up[b])
			elseif m.t == "crew" then
				x.crewTo = now + CO.C.crewDays * H
				msg = ("👩‍🚀 A fresh crew landed at %s: ×%.1f ore and research for %d h"):format(site[1], CO.C.crewX, CO.C.crewDays)
			elseif m.t == "tour" then
				local pay, n = x.lv * CO.C.tourPay, x.lv * CO.C.tourN
				s.cash += pay
				c0.tourists = (c0.tourists or 0) + n
				x.tour = (x.tour or 0) + n
				msg = ("🎢 %d space tourists visited %s: %s in ticket sales"):format(n, site[1], money(pay))
			else
				x.gar[m.u] = (x.gar[m.u] or 0) + m.n
				msg = ("🛡 %d %s now guard %s"):format(m.n, m.u, site[1])
			end
			x2 = x
		end
	end
	local ore = nil
	if x2 then
		local q = math.floor(x2.ore)
		if q > 0 then
			x2.ore -= q
			ore = { g = site[2], q = math.floor(q * (1 + CO.C.driver * CO.Up(x2, "driver"))) }
		end
	end
	c0.seq += 1
	table.insert(c0.ms, { id = c0.seq, site = m.site, t = m.t, at = now, eta = now + CO.C.days * H, from = m.from, c = m.c, ret = true, ore = ore })
	table.insert(log, msg .. (ore and (" · ship returning with %d %s"):format(ore.q, string.lower(gname(ore.g))) or ""))
end
-- web tfPct / tfMs: Mars terraforming (Shared/Mars.lua s.mb.tf, this save's own meter); read only, no s.mb is created here
function CO.TfPct(s)
	local tf = type(s.mb) == "table" and tonumber(s.mb.tf) or 0
	if not (tf > 0) then
		return 0
	end
	return math.min(100, tf / require(Shared:WaitForChild("Mars")).TF.goal * 100)
end
function CO.TfMs(s)
	local p, n = CO.TfPct(s), 0
	for _, m in ipairs(CO.TF.ms) do
		if p >= m then
			n += 1
		end
	end
	return n
end
-- web tfOpen("mars", i): is Mars site i open (no terraforming need, or the meter has reached it)
function CO.MarsOpen(s, i)
	local need = CO.TF.site[i]
	return CO.MARS.sites[i] ~= nil and (not need or CO.TfPct(s) >= need)
end
-- web tfCheck: one news line for each milestone reached since the last check; s.col.tfs = milestones already announced (web S.tf.seen)
function CO.TfCheck(s, log)
	local m = CO.TfMs(s)
	local c0 = type(s.col) == "table" and s.col or nil
	local seen = c0 and math.clamp(math.floor(tonumber(c0.tfs) or 0), 0, #CO.TF.ms) or 0
	if seen ~= seen then
		seen = 0
	end
	if m <= seen then
		return 0
	end
	c0 = CO.S(s)
	for i = seen + 1, m do
		local site
		for si, v in pairs(CO.TF.site) do
			if v == CO.TF.ms[i] then
				site = si
			end
		end
		table.insert(log, ("🌱 Mars terraforming hit %d%%: %s is open for colonies"):format(CO.TF.ms[i], CO.MARS.sites[site][1]))
	end
	c0.tfs = m
	return m - seen
end
-- every 5 s: production, research, arrivals, ships home, asteroid missions, terraforming milestones
function CO.Tick(s, log, invOf)
	local now = os.time()
	CO.TfCheck(s, log)
	if s.col then
		local c0 = s.col
		for _, x in ipairs(c0.list) do
			CO.Prod(x, now)
			if (x.rpAcc or 0) >= 1 then
				local r = math.floor(x.rpAcc)
				s.rp = (s.rp or 0) + r
				x.rpAcc -= r
			end
		end
		for _ = 1, 10 do
			local j
			for k, m in ipairs(c0.ms) do
				if m.eta <= now then
					j = k
					break
				end
			end
			if not j then
				break
			end
			local m = table.remove(c0.ms, j)
			if m.ret then
				if m.ore and m.ore.q > 0 then
					local inv = invOf(m.from)
					inv[m.ore.g] = (inv[m.ore.g] or 0) + m.ore.q
					table.insert(log, ("🌙 Ship home in %s with %d %s (worth %s to a government buyer)"):format(Data.Cities[m.from].name, m.ore.q, string.lower(gname(m.ore.g)), money(m.ore.q * (Data.Goods[m.ore.g] and Data.Goods[m.ore.g].price or 0) * CO.C.broker)))
				end
			else
				arrive(s, m, now, log)
			end
		end
	end
	if s.ast then
		local a = s.ast
		for _ = 1, 10 do
			local j
			for k, m in ipairs(a.ms) do
				if m.eta <= now then
					j = k
					break
				end
			end
			if not j then
				break
			end
			local m = table.remove(a.ms, j)
			local t = CO.ASTK[m.k]
			if math.random() * 100 < m.fail then
				a.fail += 1
				table.insert(log, ("💥 The mining mission to %s was lost. %s and the rocket are gone"):format(t.n, money(m.cash)))
			else
				local q = math.floor(t.q * (0.8 + math.random() * 0.4) + 0.5)
				local inv = invOf(m.from)
				inv[t.g] = (inv[t.g] or 0) + q
				a.ok += 1
				a.ore += q
				table.insert(log, ("%s Mining ship back from %s: %d %s unloaded in %s"):format(t.i, t.n, q, string.lower(gname(t.g)), Data.Cities[m.from].name))
			end
		end
	end
end
-- asteroid mining
function CO.AstS(s)
	s.ast = s.ast or { ms = {}, log = {}, seq = 0, ok = 0, fail = 0, ore = 0 }
	return s.ast
end
function CO.AstFail(s, k, isDev)
	local t = CO.ASTK[k]
	if not t then
		return 100
	end
	if isDev then
		return 0
	end
	return math.max(math.ceil(t.fail / 2), t.fail - math.min(10, CO.AstS(s).ok * 2))
end
function CO.AstLaunch(s, k, from, inv, hasSpace, isDev)
	local t = CO.ASTK[k]
	if not t then
		return false, "Pick a target"
	end
	if not hasSpace then
		return false, "Research Launch complex first"
	end
	if not inv or (inv.launches or 0) < t.ln or (inv.fuel or 0) < t.fuel then
		return false, ("That spaceport needs %d orbital launches and %d fuel"):format(t.ln, t.fuel)
	end
	if s.cash < t.cash then
		return false, "Mission costs " .. money(t.cash)
	end
	local a = CO.AstS(s)
	inv.launches -= t.ln
	inv.fuel -= t.fuel
	s.cash -= t.cash
	a.seq += 1
	local f = CO.AstFail(s, k, isDev)
	table.insert(a.ms, { id = a.seq, k = k, from = from, at = os.time(), eta = os.time() + t.days * H, fail = f, cash = t.cash })
	return true, ("%s Mining mission to %s launched: %d%% failure risk, back in %d h"):format(t.i, t.n, f, t.days)
end
-- sell lunar/asteroid ore to a government buyer (broker 85%)
function CO.SellOre(s, inv, g)
	local q = math.floor(inv and inv[g] or 0)
	local G = Data.Goods[g]
	if q <= 0 or not G then
		return false, "Nothing to sell"
	end
	inv[g] -= q
	local v = q * G.price * CO.C.broker
	s.cash += v
	return true, ("Sold %d %s to a government buyer for %s"):format(q, string.lower(G.name), money(v))
end
return CO

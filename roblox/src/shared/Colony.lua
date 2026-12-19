-- Moon colonies and asteroid mining (web COLCFG, COLT, UPK, COLP.moon, colAi, colRate, colSup, colDefFull, colCost, colWhy, colSend,
-- colProd, colArrive, colHome; ASTCFG, AST, astFail, astLaunch, astLand). Needs a player office and the Lunar outpost research.
-- s.col = {ms = missions, list = colonies, seq, tourists}; s.ast = {ms, log, seq, ok, fail, ore}. One web DAYMS = one real hour.
-- Roblox has no other players' colonies, so sites are free or held by AI space agencies (same seeded clock as the web).
-- The player ore exchange (web oxList/oxBuy, Firestore oreask/oresale) is in Shared/PMarket.lua (kind "ore").
-- Mars colony sites (web COLP.mars, TFCFG.site, tfOpen, tfCheck): CO.MARS lists the 16 sites and their ores; sites 13-16 open with the
-- Mars terraforming meter (Shared/Mars.lua) and CO.TfCheck writes a news line for each milestone. Like the web (colWhy), colonies are not
-- founded on Mars: Mars runs from the Mars base, so there are no Mars colonies to move (colMarsMove) and no Mars ore from colonies.
-- Space manager (web colMgr, COLCFG.mgr; plan task 29b): CO.Mgr runs from CO.Tick every 20 s while s.col.mgr.on. It sells ore stacks over 20
-- from spaceport depots at the broker price, stocks crew/supply cargo at the market price +10% (+25% space freight from the nearest
-- depot city; +5% / +15% with a Space head, Staff.SpFee), never below the cash reserve, and sends at most 6 crew/supply runs a tick.
-- Settings come through the colony remote as action "send" with mission "mgr" (CO.MgrAct), so Main.server.lua needs no change.
-- Moon PvP (wave 10, web colonies/{p}_{s} + cmission, colWhy assault rules, colArrive assault branch, colAlerts): Shared/SpaceNet.lua keeps
-- one shared Moon registry for every server (CO.Reg, CO.Live). With it live, founding and assault landings wait (m.res == nil) until
-- SpaceNet has claimed or attacked the site in one UpdateAsync and written the outcome into m.res; arrive() then follows m.res.
-- Another player's site (CO.Held) can be assaulted only at war with its country (web intAtWar) and never a dev account's (colImm).
-- The God's Scythe switch (dev-only web scyAutoMgr) is Deep.ScyMgr (wave 15). The Office "saved" tally (ofSav space) is in (wave 14).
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
		-- web Math.imul(h, 16777619) (spH): split so no product passes 2^53 (same as Space.lua)
		h = (h * 403 + ((h * 256) % 65536) * 65536) % 4294967296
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
-- the shared Moon registry: CO.Reg = {["<site>"] = {c, u, n, lv, def, d, ...}} on the server, attribute MOONR on the client
CO.Live = false
CO.Net = false -- set by Shared/SpaceNet.lua when the shared registry is expected (DataStore available)
function CO.RegOf()
	if CO.Reg then
		return CO.Reg
	end
	if game and game:GetService("RunService"):IsClient() then
		local ok, v = pcall(function()
			return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute("MOONR") or "null")
		end)
		return ok and type(v) == "table" and v or nil
	end
	return nil
end
function CO.MyUid(s)
	if CO.UidOf then
		return CO.UidOf(s)
	end
	local p = game and game:GetService("Players").LocalPlayer
	return p and p.UserId or nil
end
-- another player's colony on site i (web colGet on the shared list), or nil
function CO.Held(s, i)
	local R = CO.RegOf()
	local e = R and R[tostring(i)]
	if type(e) ~= "table" or not e.u or e.u == CO.MyUid(s) then
		return nil
	end
	return { a = ("%s (%s)"):format(tostring(e.c), tostring(e.n or "player")), c = e.c, u = e.u, lv = tonumber(e.lv) or 1, def = math.floor(tonumber(e.def) or 0), d = e.d, pvp = true }
end
-- web intAtWar: my government is at war with country n
function CO.AtWar(s, n)
	if s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[n] then
		return true
	end
	for _, w in ipairs(s.wars or {}) do
		if type(w) == "table" and (w.a == n or w.b == n) and ((w.l or 0) >= 3) then
			return true
		end
	end
	return false
end
-- the countries my government is at war with (CO.AtWar's sources), carried on an assault mission (m.wl) so the shared registry
-- can re-check the war at landing (Shared/SpaceNet.lua N.Settle). Server-computed in CO.Send, never from the client.
function CO.WarList(s)
	local t = {}
	local function add(n)
		if type(n) == "string" and n ~= CO.Gov(s) and not table.find(t, n) and #t < 40 then
			table.insert(t, n)
		end
	end
	if s.pol and s.pol.mil and type(s.pol.mil.wars) == "table" then
		for n, v in pairs(s.pol.mil.wars) do
			if v then
				add(n)
			end
		end
	end
	for _, w in ipairs(s.wars or {}) do
		if type(w) == "table" and (w.l or 0) >= 3 then
			add(w.a)
			add(w.b)
		end
	end
	return t
end
function CO.Ai(s, i, now)
	now = now or os.time()
	if CO.Get(s, i) or CO.Held(s, i) then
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
	local hd = if x then nil else CO.Held(s, i)
	if t == "found" then
		if x then
			return site[1] .. " is already held by " .. x.c
		end
		if hd then
			return site[1] .. " is already held by " .. hd.a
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
		if hd then
			if hd.c == g then
				return "That colony belongs to your own country"
			end
			if hd.d then
				return "That colony is protected"
			end
			if not CO.AtWar(s, hd.c) then
				return ("Declare war on %s first"):format(tostring(hd.c))
			end
		elseif not ai then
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
	if t == "mgr" then -- Space manager settings ride on the colony remote: u = setting, b = value
		return CO.MgrAct(s, u, b)
	end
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
	table.insert(c0.ms, { id = c0.seq, site = i, t = t, at = now, eta = now + CO.C.days * H, from = from, c = CO.Gov(s), u = uk, n = n, atk = t == "assault" and CO.C.str[uk] * n or 0, b = t == "build" and b or nil, wl = t == "assault" and CO.WarList(s) or nil })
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
	local res = type(m.res) == "table" and m.res or nil
	if res and (m.t == "found" or m.t == "assault") and not x then
		-- shared outcome from Shared/SpaceNet.lua (claimed / attacked in the Moon registry)
		if res.k == "ok" then
			x2 = newCol(m.site, m.c, math.max(1, tonumber(res.lv) or 1), m.t == "found" and m.eta or now, m.t == "assault" and { armored = m.u == "armored" and m.n or 0, drones = m.u == "drones" and m.n or 0 } or nil)
			if type(res.up) == "table" then
				for k in pairs(x2.up) do
					x2.up[k] = math.clamp(math.floor(tonumber(res.up[k]) or 0), 0, CO.C.upMax)
				end
			end
			x2.hv = 0
			table.insert(c0.list, x2)
			if m.t == "found" then
				s.cash += CO.C.grant
				msg = ("🌙 %s founded a colony at %s! Government grant %s"):format(m.c, site[1], money(CO.C.grant))
			else
				msg = ("⚔ Victory! %s taken from %s (%d vs %d): a level %d colony"):format(site[1], tostring(res.was), m.atk, math.floor(tonumber(res.d) or 0), x2.lv)
			end
		elseif res.k == "held" and m.t == "assault" then
			msg = ("🕊 %s at %s %s. The assault force heads home"):format(tostring(res.by), site[1], res.why == "dev" and "is protected" or res.why == "own" and "is your own country's base" or "is no longer a country you are at war with")
		elseif res.k == "held" then
			msg = ("🏚 %s was claimed by %s before your ship landed. The crew heads home"):format(site[1], tostring(res.by))
		elseif res.k == "empty" then
			msg = "⚔ " .. site[1] .. " was empty when your assault force landed"
		else
			msg = ("💥 %s repelled your assault on %s (%d vs %d)%s"):format(tostring(res.by), site[1], m.atk, math.floor(tonumber(res.d) or 0), res.pvp and ". Their garrison was halved" or "")
		end
	elseif m.t == "found" then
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
	local okM, Mars = pcall(require, Shared:WaitForChild("Mars"))
	tf = okM and type(Mars) == "table" and Mars.Tot and Mars.Tot(tf) or tf -- the shared meter when online (Commons.lua)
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
				-- with the shared registry live, founding and assault landings wait for SpaceNet's outcome (m.res)
				-- (CO.Net: the registry is expected but not read yet: hold too, so no founding grant is paid before CO.Live)
				if m.eta <= now and not ((CO.Live or CO.Net) and not m.ret and (m.t == "found" or m.t == "assault") and m.res == nil) then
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
		-- web colTick: the Space manager every COLCFG.mgr.every
		local mg = c0.mgr
		local last = type(mg) == "table" and tonumber(mg.last) or 0
		if type(mg) == "table" and (mg.on == 1 or mg.on == true) and (last ~= last or now - last >= CO.MGR.every or last > now) then
			mg.last = now
			local ok, err = pcall(CO.Mgr, s, now, invOf, log)
			if not ok and warn then
				warn("colMgr", err)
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
	return true, ("Sold %d %s to a government buyer for %s"):format(q, string.lower(G.name), money(v)), v
end
-- ===== Space manager (web colMgr 14759, colMgrLog 14753, colMgrRep 14755, colMgrPorts 14756, colMgrBuyAt 14757, colMgrReport 14782,
-- COLCFG.mgr 14518, colClick "colmgr" 14699, colPick mkeep/mhub). s.col.mgr = {on, crew, supply, stock, sell, keep, hub, last, st, log, rep, prev}.
-- Crews, supply runs, depot stock and ore sales run themselves; founding, expanding, upgrades, assaults and tourist flights stay manual.
-- every is in seconds (web 20000 ms); autoBelow = web COLCFG.autoBelow (supply days).
CO.MGR = { every = 20, minGoodsMissions = 2, fee = 0.1, far = 0.25, sellAt = 20, keep = 10000000, maxPerTick = 6, autoBelow = 15 }
CO.ORE = { "lice", "ilm", "he3", "kreep", "anor", "rglass", "dice" } -- web COLORE (the ores in GameData)
CO.MGRK = { on = true, crew = true, supply = true, stock = true, sell = true, scy = true } -- scy: dev-only Scythe switch (Deep.ScyMgr)
local function mod(n)
	return require(Shared:WaitForChild(n))
end
local function fin(v)
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end
local REPK = { "crew", "sup", "spent", "sold", "ore" }
local function cleanRep(r)
	if type(r) ~= "table" or not fin(r.t) then
		return nil
	end
	local o = { t = r.t }
	for _, k in ipairs(REPK) do
		o[k] = fin(r[k]) and math.max(0, r[k]) or 0
	end
	return o
end
-- web COLS() mgr defaults: crew, supply and stock start on, auto-sell off, cash reserve $10M; log kept to 20 lines
function CO.MgrS(s)
	local c0 = CO.S(s)
	local m = type(c0.mgr) == "table" and c0.mgr or {}
	c0.mgr = m
	m.on = (m.on == 1 or m.on == true) and 1 or 0
	for _, k in ipairs({ "crew", "supply", "stock" }) do
		m[k] = (m[k] == 0 or m[k] == false) and 0 or 1
	end
	m.sell = (m.sell == 1 or m.sell == true) and 1 or 0
	m.scy = (m.scy == 1 or m.scy == true) and 1 or 0
	m.keep = fin(m.keep) and m.keep >= 0 and math.min(1e15, m.keep) or CO.MGR.keep
	local hub = tonumber(m.hub)
	m.hub = hub and Data.Cities[hub] and hub or nil
	m.last = fin(m.last) and m.last or 0
	m.st = type(m.st) == "string" and m.st:sub(1, 80) or ""
	local log = {}
	for _, e in ipairs(type(m.log) == "table" and m.log or {}) do
		if #log < 20 and type(e) == "table" and type(e.txt) == "string" and fin(e.t) then
			table.insert(log, { t = e.t, txt = e.txt:sub(1, 200) })
		end
	end
	m.log = log
	m.rep, m.prev = cleanRep(m.rep), cleanRep(m.prev)
	return m
end
-- web colMgrLog: the same line within a game day only refreshes its time; newest first, 20 lines
function CO.MgrLog(m, txt, now)
	now = now or os.time()
	for _, e in ipairs(m.log) do
		if e.txt == txt and now - e.t < H then
			e.t = now
			return
		end
	end
	table.insert(m.log, 1, { t = now, txt = txt })
	while #m.log > 20 do
		table.remove(m.log)
	end
end
-- web colMgrRep: counters for the current 24 real hours (rep) and the finished period before it (prev)
function CO.MgrRep(m, k, n, now)
	now = now or os.time()
	local r = m.rep
	if not r or now - r.t >= 86400 then
		if r and (r.crew > 0 or r.sup > 0 or r.spent > 0 or r.sold > 0) then
			m.prev = r
		end
		m.rep = { t = now, crew = 0, sup = 0, spent = 0, sold = 0, ore = 0 }
	end
	if k then
		m.rep[k] = (m.rep[k] or 0) + n
	end
end
-- web colMgrReport, read-only for the phone: {today, before} without changing the save
function CO.MgrReport(m, now)
	now = now or os.time()
	local r, p = cleanRep(m and m.rep), cleanRep(m and m.prev)
	if r and now - r.t >= 86400 then
		if r.crew > 0 or r.sup > 0 or r.spent > 0 or r.sold > 0 then
			p = r
		end
		r = nil
	end
	return r or { t = now, crew = 0, sup = 0, spent = 0, sold = 0, ore = 0 }, p
end
-- web ofSpFee: the Space head cuts the cargo surcharges (+10% -> +5%, +25% -> +15% at level 1)
function CO.MgrFees(s)
	local St = mod("Staff")
	return St.SpFee(s, CO.MGR.fee), St.SpFee(s, CO.MGR.far)
end
-- web spPorts / colMgrPorts: my spaceport cities, the hub first, then the most launches ready
function CO.MgrPorts(s, m)
	local seen, out = {}, {}
	for _, b in ipairs(type(s.biz) == "table" and s.biz or {}) do
		local c = type(b) == "table" and b.op == "spaceport" and tonumber(b.city) or nil
		if c and Data.Cities[c] and not seen[c] then
			seen[c] = true
			local inv = type(s.inv) == "table" and s.inv[tostring(c)] or nil
			local l = type(inv) == "table" and tonumber(inv.launches) or 0
			table.insert(out, { c = c, l = fin(l) and math.max(0, math.floor(l)) or 0 })
		end
	end
	local hub = m and m.hub
	table.sort(out, function(a, b)
		if (a.c == hub) ~= (b.c == hub) then
			return a.c == hub
		end
		if a.l ~= b.l then
			return a.l > b.l
		end
		return a.c < b.c
	end)
	return out
end
-- web px(c, g): the city's market price (server prices only)
local function px(ci, g)
	local G = Data.Goods[g]
	return G and G.price * mod("Economy").CityF(g, Data.Cities[ci]) or 0
end
local function distKm(a, b)
	local A, B = Data.Cities[a], Data.Cities[b]
	local r = math.pi / 180
	local h = math.sin((B.lat - A.lat) * r / 2) ^ 2 + math.cos(A.lat * r) * math.cos(B.lat * r) * math.sin((B.lon - A.lon) * r / 2) ^ 2
	return 12742 * math.asin(math.min(1, math.sqrt(h)))
end
-- web colMgrBuyAt: buy in the depot city at its market price +fee; if it can't sell the good (uninhabitable), at the nearest other
-- depot city's price +far (space freight). Roblox guard: the freight price never goes below this city's own price, so stock the
-- manager buys can't be sold back here at a profit.
function CO.MgrBuyAt(s, c, g, now)
	local G = Data.Goods[g]
	if not G or G.gov or g == "uranium" then -- web alMkt
		return nil
	end
	local Cv = mod("Civil")
	local function ok(w)
		return Data.Cities[w] ~= nil and not Cv.Unh(s, w, now) and px(w, g) > 0
	end
	local fee, far = CO.MgrFees(s)
	-- Roblox guard: the unit price never goes below 0.95 x the Buy button (Economy.BuyPrice) or below the best sell price in any
	-- city, so a manager buy then a sale anywhere can never make a profit (the Space head only trims the fee down to that floor).
	local E = mod("Economy")
	local lo = E.BuyPrice(g, c) * 0.95
	for _, city in ipairs(Data.Cities) do
		lo = math.max(lo, E.SellPrice(g, city))
	end
	-- full = the price without the Space head's cut (web b.full, used for ofSav("space"))
	if ok(c) then
		return { w = c, u = math.max(px(c, g) * (1 + fee), lo), full = math.max(px(c, g) * (1 + CO.MGR.fee), lo) }
	end
	local best, bd
	for k in pairs(type(s.wh) == "table" and s.wh or {}) do
		local w = tonumber(k)
		if w and w ~= c and ok(w) then
			local d = distKm(w, c)
			if not best or d < bd or (d == bd and w < best) then
				best, bd = w, d
			end
		end
	end
	if not best then
		return nil
	end
	local base = math.max(px(best, g), px(c, g))
	return { w = best, u = math.max(base * (1 + far), lo), full = math.max(base * (1 + CO.MGR.far), lo) }
end
-- web colMgr: 1 sell ore stacks over sellAt to the broker (if sell), 2 stock the launch depots, 3 send crews and supply runs (max maxPerTick)
function CO.Mgr(s, now, invOf, out)
	now = now or os.time()
	invOf = invOf or function(ci)
		return mod("Fleet").Inv(s, ci)
	end
	local c0, m, K = CO.S(s), CO.MgrS(s), CO.MGR
	if m.on ~= 1 then
		m.st = "Off"
		return
	end
	if not mod("Research").Has(s, "lunar") then
		m.st = "Off · research Lunar outpost"
		return
	end
	local g = CO.Gov(s)
	if not g then
		m.st = "Paused · you don't hold office"
		return
	end
	local mine = {}
	for _, x in ipairs(c0.list) do
		if x.c == g then
			table.insert(mine, x)
		end
	end
	local P = CO.MgrPorts(s, m)
	local ready = 0
	for _, p in ipairs(P) do
		ready += p.l
	end
	if ready == 0 then
		m.st = "Waiting for launches (0 ready)"
		CO.MgrLog(m, "Waiting: no launches ready · make sure your spaceports are producing launches", now)
		return
	end
	local poor, sent, short = false, 0, false
	-- 1 auto-sell: only ore held in my spaceport depots, at the broker price (CO.SellOre)
	if m.sell == 1 then
		for _, p in ipairs(P) do
			local inv = type(s.inv) == "table" and s.inv[tostring(p.c)] or nil
			if type(inv) == "table" then
				for _, og in ipairs(CO.ORE) do
					local q = math.floor(tonumber(inv[og]) or 0)
					if q > K.sellAt then
						local ok, _, v = CO.SellOre(s, inv, og)
						if ok then
							CO.MgrRep(m, "sold", v, now)
							CO.MgrRep(m, "ore", q, now)
							CO.MgrLog(m, ("Sold %d %s for %s"):format(q, gname(og), money(v)), now)
						end
					end
				end
			end
		end
	end
	-- 2 stock: cargo for the next minGoodsMissions crew and supply runs per colony (capped at maxPerTick colonies)
	local types = {}
	if m.crew == 1 then
		table.insert(types, "crew")
	end
	if m.supply == 1 then
		table.insert(types, "supply")
	end
	if m.stock == 1 and #types > 0 and #mine > 0 then
		local nM = K.minGoodsMissions * math.min(#mine, K.maxPerTick)
		local need, keys = {}, {}
		for _, t in ipairs(types) do
			for k, v in pairs(CO.C.cargo[t]) do
				if not need[k] then
					table.insert(keys, k)
				end
				need[k] = (need[k] or 0) + v * nM
			end
		end
		table.sort(keys)
		local dep = {}
		for _, p in ipairs(P) do
			if p.c == m.hub then
				dep = { p }
				break
			end
			if p.l >= 1 then
				table.insert(dep, p)
			end
		end
		for _, p in ipairs(dep) do
			local c = p.c
			local inv = invOf(c)
			for _, k in ipairs(keys) do
				local want = math.ceil(need[k] - (tonumber(inv[k]) or 0))
				if want >= 1 then
					local b = CO.MgrBuyAt(s, c, k, now)
					if not b then
						CO.MgrLog(m, ("Can't buy %s for %s: no market sells it"):format(string.lower(gname(k)), Data.Cities[c].name), now)
					elseif fin(b.u) and b.u > 0 then
						-- like the Buy button: never more than the depot has room for (Fleet.Room, tonnes / Fleet.Tpu)
						local F = mod("Fleet")
						local room = math.floor(math.max(0, F.Room(s, c)) / F.Tpu(k) + 1e-9)
						local cq = math.floor(math.max(0, s.cash - m.keep) / b.u)
						local q = math.min(want, cq, room)
						if cq < math.min(want, room) then
							poor = true
						end
						if room < want then
							CO.MgrLog(m, ("Depot full in %s: can't stock %s"):format(Data.Cities[c].name, string.lower(gname(k))), now)
						end
						if q >= 1 then
							local v = q * b.u
							s.cash -= v
							inv[k] = (tonumber(inv[k]) or 0) + q
							CO.MgrRep(m, "spent", v, now)
							if (b.full or 0) > b.u then -- web ofSav("space", q x (full - u))
								pcall(function()
									mod("Staff").Sav(s, "space", q * (b.full - b.u), now)
								end)
							end
							CO.MgrLog(m, ("Bought %d %s %s for %s"):format(q, string.lower(gname(k)), b.w == c and "in " .. Data.Cities[c].name or ("in %s (space freight to %s)"):format(Data.Cities[b.w].name, Data.Cities[c].name), money(v)), now)
						end
					end
				end
			end
		end
	end
	-- 3 crews and supply runs, from the hub first, through the normal mission rules (CO.Why / CO.Send take the launches and cargo)
	local function go(x, t)
		if sent >= K.maxPerTick then
			return false
		end
		for _, q in ipairs(c0.ms) do
			if not q.ret and q.t == t and q.site == x.s then
				return false
			end
		end
		local why = ""
		for _, p in ipairs(CO.MgrPorts(s, m)) do
			local inv = invOf(p.c)
			why = CO.Why(s, x.s, t, inv, true, "armored")
			if why == "" then
				local ok, msg = CO.Send(s, x.s, t, p.c, inv, true, "armored")
				if ok then
					sent += 1
					CO.MgrRep(m, t == "crew" and "crew" or "sup", 1, now)
					CO.MgrLog(m, ("Sent %s to %s"):format(t == "crew" and "crew" or "a supply run", CO.SITES[x.s][1]), now)
					if out then
						table.insert(out, "🤖 Space manager: " .. msg)
					end
					return true
				end
			end
		end
		if why ~= "" then
			short = short or why:find("launches") ~= nil
			CO.MgrLog(m, ("Waiting: %s to %s · %s"):format(string.lower(CO.T[t][1]), CO.SITES[x.s][1], why), now)
		end
		return false
	end
	for _, x in ipairs(mine) do
		if CO.SITES[x.s] then
			if m.crew == 1 and (x.crewTo or 0) - now < (CO.C.days + 1) * H then
				go(x, "crew")
			end
			if m.supply == 1 and CO.Sup(x, now) < K.autoBelow then
				go(x, "supply")
			end
		end
	end
	local left = 0
	for _, p in ipairs(CO.MgrPorts(s, m)) do
		left += p.l
	end
	m.st = poor and "Out of cash reserve" or short and ("Waiting for launches (%d ready)"):format(left) or "Running"
	if poor then
		CO.MgrLog(m, "Out of cash reserve: keeping " .. money(m.keep), now)
	end
end
-- web colClick "colmgr" / colPick mkeep, mhub: v sets a switch (true/1 on, false/0 off; nil flips it), a cash reserve or a hub city
function CO.MgrAct(s, k, v)
	if type(k) ~= "string" then
		return false, "Unknown setting"
	end
	if CO.MGRK[k] then
		local m = CO.MgrS(s)
		local want
		if v == nil then
			want = m[k] == 1 and 0 or 1
		else
			want = (v == true or v == 1) and 1 or 0
		end
		m[k] = want
		if k == "on" then
			local now = os.time()
			m.st = want == 1 and "Starting…" or "Off"
			-- keep m.last: switching off and on again never runs it more often than every CO.MGR.every s (the tick runs it when due)
			local last = tonumber(m.last) or 0
			if want == 1 and (last ~= last or now - last >= CO.MGR.every or last > now) then
				m.last = now
				local ok, err = pcall(CO.Mgr, s, now)
				if not ok and warn then
					warn("colMgr", err)
				end
			end
			return true, "🤖 Space manager " .. (want == 1 and "on" or "off")
		end
		local nm = { crew = "Crew", supply = "Supply", stock = "Stock", sell = "Auto-sell", scy = "Scythe" }
		return true, ("%s %s"):format(nm[k], want == 1 and "on" or "off")
	elseif k == "keep" then
		local n = tonumber(v)
		if not fin(n) or n < 0 then
			return false, "Enter a cash amount"
		end
		local m = CO.MgrS(s)
		m.keep = math.min(1e15, math.floor(n))
		return true, "Cash reserve: never spends below " .. money(m.keep)
	elseif k == "hub" then
		local m = CO.MgrS(s)
		if v == nil or v == "" or v == 0 then
			m.hub = nil
			return true, "Preferred hub: any spaceport"
		end
		local c = tonumber(v)
		if not (c and Data.Cities[c]) then
			return false, "Pick a city"
		end
		m.hub = c
		return true, "Preferred hub: " .. Data.Cities[c].name
	end
	return false, "Unknown setting"
end
return CO

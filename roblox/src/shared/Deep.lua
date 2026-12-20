-- Deep space (web ICSCFG command station, glxGen galaxies, PRBCFG probes, ALCFG species, SHP ships, ALWCFG raids and tribute, OPCFG outposts, GXT/GATECFG gates),
-- God's Scythe (web SCY, developer satellite) and the personal bunker with its vault (web BUNKCFG, VAULT_CAP).
-- s.deep = {lv, ut, sys = {id = 1 scouted | 2 surveyed}, pr = {{id, due}}, pc = {species}, sp = {i = {c, st, gd, calm}}, ships = {{id, k, n, loc, to, eta, tr}},
--           op = {id = {at, t, paid}}, gx, gate = {to, eta}, sid, dt, tech = {k = species}, rt = {"a|b" = runs}}; ship fields from, rp, rt; s.scy = {on, till, cd, shel, calm, fx, bs, log}; s.bunk = {lv, city, inb, vault, nx, bt}.
-- Roblox: the galaxy is a list (web glxGen's 150 systems a galaxy, no 3D map); ship fuel is paid in cash at launch; a raid or battle is one roll.
-- The Scythe hits enemy armies and calls disasters from this screen (no orbit view, no player targets). A strike on the city you stand in
-- goes through Death.Hit (web bunkPlayer): cash loss and wounds, or GAME OVER for a nuke, H-bomb or ICBM.
-- Before the bunker roll, an ICBM on the city you're in asks Travel.Evac (Air One Evacuation, web evLand in bunkPlayer): if Air One gets
-- you out, the strike costs you nothing. The bunker's air defence (Level 2+) shoots at missiles on your cities through Army.Intercept, before they land.
-- Alien techs (web ALTK/ALTKX, alTechGive): a species gives up its tech on defeat or once Allied (tribute and gifts get you there);
-- jump drives/warp drives speed ships up, fuel synthesis/matter forge cut fuel, shields/deflectors cut raid chance and raid losses.
-- Known routes (web RTS/rtMul): every completed jump on a route cuts its jump risk 10% (to 40% of base, counted up to 99 runs); jump
-- fail/drift/loss rolls (web SHPCFG, shpRisk, shpTick) happen when a ship first reaches its target (D.Risk). Repeat runs (web shpRepT/shpRep): a cargo ship with repeat on
-- sells at its trade target and flies Sol <-> target by itself, paying fuel each leg, until something stops it.
-- Alien cargo (web shpArrive/shpTrade): a cargo ship docked at a species buys their export with your cash (+2 standing) and sells it when it docks at Sol;
-- exotic matter (web alFuelPx/shpFuelBuy) is bought from species in packs of 10/50 and burnt before cash (Roblox keeps cash fuel as the fallback).
-- Not ported: the 3D galaxy map and hangar,
-- the Scythe orbit view and player-targeted powers (spy, restock, gear and the watch list are in, wave 14), the bunker HUD.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local GX = require(Shared:WaitForChild("WorldExtras"))
local D = { KEY = "deep" }
local DAY = 3600
local HR = DAY / 24
D.ICS = { lvMax = 10, full = 6.75e12, ore = 30000, upk = 2e9, upMul = 0.5, oreUp = 10000, needB = 10, away = 7 }
D.GLXN = { "Andromeda Reach", "Cygnus Veil", "Hydra Wheel", "Orion Drift" } -- web GLXN
D.GXT = { { cv = 1, rk = 1 }, { cv = 1.5, rk = 1.25, lv = 6, t = "gatedrive" }, { cv = 2, rk = 1.5, lv = 8, t = "deepgate" }, { cv = 3, rk = 2, lv = 10, t = "fargate" } }
-- web SHPCFG jump rolls (fail/drift/loss on arrival, rep = repair cost share of the ship price)
D.JUMP = { fail = 0.06, drift = 0.08, loss = 0.01, rep = 0.02 }
D.GATE = { fu = 100, days = 4 }
D.PRB = { mul = 0.06, hMin = 2, hMax = 30, dMax = 200, loss = 0.1 }
D.AL = { n = 10, giftMul = 2, greet = 15, gift = 30, force = -25, dGift = 5, dMul = 0.5 }
D.ALT = { "Traders", "Scholars", "Miners", "Builders", "Wanderers", "Artists", "Farmers", "Mystics" }
D.SPN = { "Velari", "Oskuun", "Thren", "Maelith", "Zorvax", "Ilyari", "Krenn", "Sutavi", "Aurelid", "Noxx" }
D.SHP = { s = { n = "Scout", c = 3.4e12, spd = 2, cap = 1500, fu = 0.5 }, f = { n = "Freighter", c = 1e13, spd = 0.7, cap = 20000, fu = 1.5 }, w = { n = "Warship", c = 3e13, spd = 1.1, cap = 0, fu = 3 } }
D.SHPK = { "s", "f", "w" }
D.SHN = { "Aurora", "Meridian", "Pioneer", "Horizon", "Vanguard", "Odyssey", "Solstice", "Tempest", "Halcyon", "Zenith", "Corsair", "Nomad" }
D.ALW = { raid = 0.25, esc = 0.1, rl = 0.1, atk = -40, trib = 5e12, tribSt = 25, calm = 7, drift = 2, salv = 2e12, wl = 0.3, ally = 60, win = 0.55 }
-- web ALTK / ALTKX: {key, name, effect}; ALTK by the species' place in the Milky Way, one ALTKX tech per outer galaxy
D.ALTK = { { "spd", "Alien jump drives", "ships fly 25% faster" }, { "sh", "Alien shields", "raid chance and raid ship losses halved" }, { "fu", "Exotic fuel synthesis", "jump fuel use −25%" } }
D.ALTKX = { { "mf", "Matter forge", "jump and gate fuel use −50%" }, { "wd", "Warp drives", "ships fly 50% faster" }, { "ds", "Deflector shields", "raid chance and raid ship losses −75%" } }
D.RT = { cut = 0.1, min = 0.4, max = 99 } -- web RTCFG (+ the 99-run cap of rtAdd)
D.OP = { cost = 4e12, day = 1e11, per = 2, rv = { Iron = 1, ["Water ice"] = 1.1, ["Helium-3"] = 1.6, ["Rare earths"] = 1.4, Deuterium = 1.3, Crystals = 1.8 } }
D.RES = { "Iron", "Water ice", "Helium-3", "Rare earths", "Deuterium", "Crystals" }
D.FUEL = 2e8 -- cash per fuel unit
D.UNIT = 1.5e6 -- cargo value per unit at a trade
D.NSYS = 149 -- systems a galaxy besides Sol (web glxGen makes 150; Sol is id 0)
D.SCY = { cost = 50e9, days = 14, nuke = 8e9, plague = 4e9, bs = 20e9, nukeCd = 2, plagueCd = 3, reapCd = 1, sunCd = 1, shel = 2, calm = 0.5, bless = 1.25, scorch = 0.5 }
-- web SCY.stlCost / laser / flare / drone / gear (scyRestock): bought with cash, kept on s.scy
D.SCYG = { stl = { 5e9, 8e9, 12e9, 18e9, 25e9 }, laser = 6e9, flare = 3e9, drone = 2e9, gear = { cam = 4e9, shield = 6e9, mirror = 5e9, thr = 7e9 } }
D.SCYGN = { stl = "Stealth level", laser = "Laser", flare = "Flare", drone = "Drone", cam = "Camera", shield = "Shield", mirror = "Mirror", thr = "Thrusters", bplague = "Plague bay", bbs = "Black sun bay" }
-- players this server knows (web ON.players): {uid, name, nw, city, govC}; ctx.players overrides (tests)
function D.ScyPlayers(ctx)
	if type(ctx) == "table" and type(ctx.players) == "table" then
		return ctx.players
	end
	local out = {}
	pcall(function()
		for _, p in ipairs(game:GetService("Players"):GetPlayers()) do
			local st = ctx and ctx.peer and ctx.peer(p.UserId)
			if type(st) == "table" then
				local gc = type(st.pol) == "table" and (st.pol.r or 0) >= 4 and st.pol.c or nil
				table.insert(out, { uid = p.UserId, name = p.Name, nw = tonumber(st.cash) or 0, city = type(st.loc) == "table" and st.loc.city or nil, govC = gc })
			end
		end
	end)
	return out
end
-- web scySpy(c): disaster in the city, then up to 6 players based there or governing its country
function D.ScySpy(s, ci, players, now)
	local c = Data.Cities[tonumber(ci) or 0]
	if not c then
		return nil
	end
	local l = {}
	local d = GX.S(s).act[tostring(ci)]
	if d then
		table.insert(l, ("⚠️ %s here, %d d left"):format((GX.DZ.k[d.k] or {}).n or "Disaster", tonumber(d.left) or 0))
	end
	local k = 0
	for _, x in ipairs(players or {}) do
		if k < 6 and (x.city == c.id or tonumber(x.city) == tonumber(ci) or x.govC == c.country) then
			k += 1
			table.insert(l, ("%s: %s%s%s"):format(tostring(x.name or "Player"):sub(1, 30), money(tonumber(x.nw) or 0), x.govC == c.country and (" · runs " .. c.country) or "", tonumber(x.city) == tonumber(ci) and " · based here" or ""))
		end
	end
	if k == 0 then
		table.insert(l, "No players based here")
	end
	return { at = now, c = c.name .. ", " .. c.country, l = l }
end
D.BUNK = {
	lv = { { n = "Reinforced shelter", cost = 25e6, build = 2 }, { n = "Hardened bunker", cost = 200e6, build = 6 }, { n = "Deep command bunker", cost = 900e6, build = 12 }, { n = "Doomsday vault", cost = 4e9, build = 24 } },
	surv = { { msl = 0.6, clu = 0.5, emp = 1, nuke = 0, hbomb = 0, icbm = 0 }, { msl = 1, clu = 1, emp = 1, nuke = 0.7, hbomb = 0.5, icbm = 0 }, { msl = 1, clu = 1, emp = 1, nuke = 0.8, hbomb = 0.7, icbm = 0.9 }, { msl = 1, clu = 1, emp = 1, nuke = 1, hbomb = 1, icbm = 1 } },
	loss = { msl = 0.1, clu = 0.15, gas = 0.2, emp = 0.3, nuke = 0.5, hbomb = 0.75, icbm = 1 },
	ad = { from = 2, p = 0.7, k = { msl = true } }, -- web BUNKCFG.ad: air defence from Level 2, 70% per regular missile, missiles only
	cap = 150e12,
}
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
local function rng(seed)
	local x = seed % 2147483647
	if x <= 0 then
		x += 2147483646
	end
	return function()
		x = x * 16807 % 2147483647
		return (x - 1) / 2147483646
	end
end
-- Galaxy layout (web glxGen, 1:1): 150 systems a galaxy from the web mulberry32 seed (glxRnd), spiral arms,
-- web names and star classes. Roblox galaxy gi = web gi + 1; web "0:0" is Sol (id 0). Ids: gi*1000 + web index.
local U32 = 4294967296
local function imul(a, b)
	local al, ah = a % 65536, math.floor(a / 65536) % 65536
	return (al * b + ((ah * b) % 65536) * 65536) % U32
end
local function mb32(seed) -- web glxRnd
	local a = seed % U32
	return function()
		a = (a + 0x6D2B79F5) % U32
		local t = imul(bit32.bxor(a, bit32.rshift(a, 15)), bit32.bor(1, a))
		t = bit32.bxor((t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(61, t))) % U32, t)
		return bit32.bxor(t, bit32.rshift(t, 14)) / U32
	end
end
D.GLXSY = { "ka", "ri", "on", "tel", "va", "xe", "mor", "dra", "sol", "qu", "ae", "zin", "pha", "lo", "ty", "bel", "cor", "nym", "gor", "is" }
D.GLXCL = { { "O", 2 }, { "B", 5 }, { "A", 9 }, { "F", 14 }, { "G", 20 }, { "K", 24 }, { "M", 26 } }
D.GLXSF = { "Prime", "Major", "Minor", "IV", "VII", "Nova", "" }
D.SOL = { 55, 1, -20 }
local GAL, BY = {}, {}
local function gen()
	for gi = 1, #D.GLXN do
		local w = gi - 1
		local r, arms, list = mb32(7700417 + w * 1013), 2 + w % 3, {}
		local function pos(core)
			local d = core and r() * 0.25 or r() ^ 0.7
			local arm = math.floor(r() * arms)
			local a = arm * 2 * math.pi / arms + d * 4.2 + (r() - 0.5) * (core and 6 or 0.5)
			local rr = d * 100 + (r() - 0.5) * 5
			return rr * math.cos(a), (r() - 0.5) * (14 * (1 - d) + 3), rr * math.sin(a)
		end
		local o = gi == 1 and D.SOL or { 0, 0, 0 }
		for i = 0, 149 do
			local sol = w == 0 and i == 0
			local x, h, z = 55, 1, -20
			if not sol then
				x, h, z = pos(i < 12)
			end
			local c, k = r() * 100, 1
			while c > D.GLXCL[k][2] and k < 7 do
				c -= D.GLXCL[k][2]
				k += 1
			end
			local name = "Sol"
			if not sol then
				local s = ""
				for _ = 1, 2 + (r() < 0.4 and 1 or 0) do
					s ..= D.GLXSY[1 + math.floor(r() * #D.GLXSY)]
				end
				name = (s:sub(1, 1):upper() .. s:sub(2) .. " " .. D.GLXSF[1 + math.floor(r() * 7)]):gsub("%s+$", "")
			end
			local res
			for _ = 1, 3 + math.floor(r() * 3) do
				local _t = r()
				local rs = D.RES[1 + math.floor(r() * #D.RES)]
				res = res or rs
			end
			if not sol then
				local sy = { id = gi * 1000 + i, gi = gi, name = name, cl = D.GLXCL[k][1], x = x, h = h, z = z, res = res }
				sy.d = math.floor(math.sqrt((x - o[1]) ^ 2 + (h - o[2]) ^ 2 + (z - o[3]) ^ 2) + 0.5)
				table.insert(list, sy)
				BY[sy.id] = sy
			end
		end
		table.sort(list, function(a, b)
			return a.d < b.d or (a.d == b.d and a.id < b.id)
		end)
		GAL[gi] = list
	end
	-- ten species, spread over the galaxies, two systems each
	D.SP = {}
	local r = rng(424243)
	for i = 1, D.AL.n do
		local gi = (i - 1) % #D.GLXN + 1
		local sp = { i = i, n = D.SPN[i], t = D.ALT[(i - 1) % #D.ALT + 1], gi = gi, d0 = math.floor(r() * 50) - 35, sys = {} }
		local tries = 0
		while #sp.sys < 2 and tries < 200 do
			tries += 1
			local sy = GAL[gi][1 + math.floor(r() * #GAL[gi])]
			if not sy.sp then
				sy.sp = i
				table.insert(sp.sys, sy.id)
			end
		end
		D.SP[i] = sp
	end
end
gen()
D.GAL, D.BY = GAL, BY
-- Save migration (s.deepV 2): the old 24-system list (ids gi*100+j) maps onto the new layout. Species systems go to
-- the same species' systems; the rest keep their distance rank (rank r of 24 -> the matching rank of 149/150),
-- moved to the next free system on a clash, so no two old systems share a new id (no outpost or scan is lost).
D.DEEPV = 2
local OLDMAP, OLDD
function D.OldMap()
	if OLDMAP then
		return OLDMAP, OLDD
	end
	OLDMAP, OLDD = {}, {}
	local SYL = { "ar", "be", "ca", "dor", "el", "fen", "gal", "hy", "is", "jo", "kor", "lu", "mi", "nor", "os", "pra", "qu", "ri", "sol", "tu", "ur", "vel", "xa", "ze" }
	local OG = {}
	for gi = 1, #D.GLXN do
		local r, l = rng(7700417 + gi * 1013), {}
		for j = 1, 24 do
			local _, d = r(), 12 + r() * 188
			r()
			r()
			if r() < 0.5 then
				r()
			end
			if r() < 0.4 then
				r()
			end
			r()
			table.insert(l, { id = gi * 100 + j, d = d })
			OLDD[gi * 100 + j] = d
		end
		table.sort(l, function(a, b)
			return a.d < b.d
		end)
		OG[gi] = l
	end
	local r, osp = rng(424243), {}
	for i = 1, D.AL.n do
		local gi = (i - 1) % #D.GLXN + 1
		r()
		local got, tries = 0, 0
		while got < 2 and tries < 200 do
			tries += 1
			local sy = OG[gi][1 + math.floor(r() * 24)]
			if not osp[sy.id] then
				got += 1
				osp[sy.id] = { i, got }
			end
		end
	end
	for gi = 1, #D.GLXN do
		local L, taken = GAL[gi], {}
		for _, o in ipairs(OG[gi]) do
			local q = osp[o.id]
			local nid = q and D.SP[q[1]].sys[q[2]]
			if nid and not taken[nid] then
				OLDMAP[o.id], taken[nid] = nid, true
			end
		end
		for rk, o in ipairs(OG[gi]) do
			if not OLDMAP[o.id] then
				local ix = math.clamp(math.floor((rk - 0.5) * #L / 24) + 1, 1, #L)
				while taken[L[ix].id] do
					ix = ix % #L + 1
				end
				OLDMAP[o.id], taken[L[ix].id] = L[ix].id, true
			end
		end
	end
	return OLDMAP, OLDD
end
-- All-or-nothing: new tables are built from shallow copies inside pcall; only on success are they assigned and deepV set
-- (last). On failure the save is left untouched, one warning is logged and D.S keeps working (no migration this load).
-- In-flight probes/ships keep the remaining fraction of their trip, rescaled to the new distance.
local migWarned = false
function D.Migrate(s, x, now)
	if (tonumber(s.deepV) or 0) >= D.DEEPV then
		return false
	end
	now = now or os.time()
	local ok, res = pcall(function()
		local M, OD = D.OldMap()
		local function m(v)
			local n = tonumber(v)
			return n and M[n] or v
		end
		local function keys(t, merge)
			if type(t) ~= "table" then
				return t
			end
			local o = {}
			for k, v in pairs(t) do
				local nk = tostring(m(k))
				o[nk] = (o[nk] ~= nil and merge) and merge(o[nk], v) or v
			end
			return o
		end
		local function ratio(...)
			for _, v in ipairs({ ... }) do
				local n = tonumber(v)
				if n and n ~= 0 and OD[n] and M[n] and BY[M[n]] then
					return BY[M[n]].d / OD[n]
				end
			end
			return 1
		end
		local function rescale(t, r)
			t = tonumber(t)
			if not t or t <= now then
				return t
			end
			return now + math.floor((t - now) * r + 0.5)
		end
		local out = { sys = keys(x.sys, math.max), op = keys(x.op) }
		if type(x.pr) == "table" then
			out.pr = {}
			for i, p in ipairs(x.pr) do
				if type(p) == "table" then
					local c = table.clone(p)
					c.id, c.due = m(p.id), rescale(p.due, ratio(p.id)) or p.due
					p = c
				end
				out.pr[i] = p
			end
		end
		if type(x.ships) == "table" then
			out.ships = {}
			for i, sh in ipairs(x.ships) do
				if type(sh) == "table" then
					local c = table.clone(sh)
					c.loc, c.to, c.from, c.rt = m(sh.loc), m(sh.to), m(sh.from), m(sh.rt)
					if sh.to and sh.eta then
						c.eta = rescale(sh.eta, ratio(sh.to, sh.from)) or sh.eta
					end
					sh = c
				end
				out.ships[i] = sh
			end
		end
		if type(x.rt) == "table" then
			local o = {}
			for k, v in pairs(x.rt) do
				local a, b = tostring(k):match("^(%-?%d+)|(%-?%d+)$")
				local nk = k
				if a then
					a, b = m(tonumber(a)), m(tonumber(b))
					nk = a < b and (a .. "|" .. b) or (b .. "|" .. a)
				end
				o[nk] = math.min(D.RT.max, (tonumber(o[nk]) or 0) + (tonumber(v) or 0))
			end
			out.rt = o
		end
		if D._migFault then
			D._migFault()
		end
		return out
	end)
	if not ok then
		if not migWarned then
			migWarned = true
			warn("[Deep] save migration failed, skipped this load: " .. tostring(res))
		end
		return false
	end
	x.sys, x.op = res.sys, res.op
	if res.pr then
		x.pr = res.pr
	end
	if res.ships then
		x.ships = res.ships
	end
	if res.rt then
		x.rt = res.rt
	end
	s.deepV = D.DEEPV
	return true
end
function D.S(s)
	local x = type(s.deep) == "table" and s.deep or {}
	s.deep = x
	D.Migrate(s, x)
	x.lv = x.lv or 0
	x.sys = x.sys or {}
	x.pr = x.pr or {}
	x.pc = x.pc or {}
	x.sp = x.sp or {}
	x.ships = x.ships or {}
	x.op = x.op or {}
	x.gx = x.gx or 1
	x.sid = x.sid or 0
	if type(x.tech) ~= "table" then
		x.tech = {}
	end
	if type(x.rt) ~= "table" then
		x.rt = {}
	end
	return x
end
local function gov(s)
	return s.pol ~= nil and (s.pol.r or -1) >= 0 and s.pol.c ~= nil
end
D.ICSDEP = { "he3", "ilm", "lice", "kreep", "anor", "rglass", "hem", "jar", "oliv", "dice", "perc", "mbas" } -- web ICSDEP: ores in your depots count
-- web icsOre: colony ore + Moon/Mars ores held in any depot (icsDepOre); Roblox has no Mars base ore store (icsMbOre)
function D.Ore(s)
	local t = 0
	for _, c in ipairs(s.col and s.col.list or {}) do
		t += c.ore or 0
	end
	for _, v in pairs(type(s.inv) == "table" and s.inv or {}) do
		for _, k in ipairs(D.ICSDEP) do
			t += type(v) == "table" and math.max(0, tonumber(v[k]) or 0) or 0
		end
	end
	return t
end
-- web icsTake: depot ores first, then colony ore
local function takeOre(s, q)
	for _, v in pairs(type(s.inv) == "table" and s.inv or {}) do
		for _, k in ipairs(D.ICSDEP) do
			local h = type(v) == "table" and math.max(0, tonumber(v[k]) or 0) or 0
			if q > 0 and h > 0 then
				local u = math.min(q, h)
				v[k] = h - u
				q -= u
			end
		end
	end
	for _, c in ipairs(s.col and s.col.list or {}) do
		local u = math.min(q, c.ore or 0)
		c.ore = (c.ore or 0) - u
		q -= u
	end
end
function D.Cost(lv)
	if lv > 0 then
		return math.floor(D.ICS.full * D.ICS.upMul * lv + 0.5), D.ICS.oreUp * lv
	end
	return D.ICS.full, D.ICS.ore
end
function D.PrbCost()
	return math.floor(D.ICS.full * D.PRB.mul + 0.5)
end
function D.Why(s)
	if not gov(s) then
		return "Only a government office holder can run a command station"
	end
	local m = type(s.mb) == "table" and s.mb
	local hab = false
	for _, b in ipairs(m and type(m.b) == "table" and m.b or {}) do
		hab = hab or (type(b) == "table" and b.k == "hab")
	end
	if not (m and m.crew and #m.b >= D.ICS.needB and hab) then -- web icsReady (Roblox has no level-max Mars colonies, so only the base route)
		return ("Needs a Mars base with %d+ buildings and a habitat"):format(D.ICS.needB)
	end
	return nil
end
-- web icsPlaced / icsPlace: the station is a building in your Mars base (s.mb.b, k = "ics"); Roblox has no Mars map, so it takes the next free slot
function D.Placed(s)
	for _, b in ipairs(type(s.mb) == "table" and type(s.mb.b) == "table" and s.mb.b or {}) do
		if type(b) == "table" and b.k == "ics" then
			return b
		end
	end
	return nil
end
local function place(s, lv, now)
	local m = type(s.mb) == "table" and s.mb
	if not (m and m.crew and type(m.b) == "table") then
		return false, "Land a crew on Mars first"
	end
	local b = D.Placed(s)
	if b then
		b.lv = lv
		return true
	end
	if #m.b >= 500 then -- Mars.C.max
		return false, "Mars base is full"
	end
	table.insert(m.b, { k = "ics", lv = lv, at = now })
	return true
end
function D.St(s, i)
	local x = D.S(s).sp[tostring(i)]
	return x and x.c and math.clamp(x.st or 0, -100, 100) or nil
end
local function bump(s, i, v)
	local x = D.S(s).sp[tostring(i)]
	if x then
		x.st = math.clamp((x.st or 0) + v, -100, 100)
	end
end
function D.Word(v)
	return v >= D.ALW.ally and "Allied" or v >= 20 and "Friendly" or v > -20 and "Neutral" or v > D.ALW.atk and "Wary" or "Hostile"
end
local function dist(a, b)
	if a == 0 then
		return b == 0 and 0 or BY[b].d
	end
	if b == 0 then
		return BY[a].d
	end
	local p, q = BY[a], BY[b]
	if p.gi ~= q.gi then
		return p.d + q.d
	end
	return math.sqrt((p.x - q.x) ^ 2 + (p.h - q.h) ^ 2 + (p.z - q.z) ^ 2)
end
local function gxOf(id)
	return id == 0 and 1 or BY[id].gi
end
function D.SysName(id)
	return id == 0 and "Sol" or BY[id] and BY[id].name or "?"
end
function D.OpDay(id)
	local sy = BY[id]
	return sy and math.floor(D.OP.day * (D.OP.rv[sy.res] or 1) * D.GXT[sy.gi].cv + 0.5) or 0
end
function D.OpHr(s)
	local t = 0
	for id in pairs(D.S(s).op) do
		t += D.OpDay(tonumber(id))
	end
	return t
end
-- alien tech (web alTech, alSpd, alFu, alShd)
function D.Tech(s, k)
	local t = type(s.deep) == "table" and s.deep.tech
	return type(t) == "table" and t[k] ~= nil
end
function D.Spd(s)
	return D.Tech(s, "wd") and 1.5 or D.Tech(s, "spd") and 1.25 or 1
end
function D.Fu(s)
	return D.Tech(s, "mf") and 0.5 or D.Tech(s, "fu") and 0.75 or 1
end
function D.Shd(s)
	return D.Tech(s, "ds") and 0.25 or D.Tech(s, "sh") and 0.5 or 1
end
-- the tech species i gives up (web alTechGive: ALTKX[gi-1] in an outer galaxy, else ALTK[x % 3] by its place in the Milky Way)
function D.TechOf(i)
	local sp = D.SP[i]
	if not sp then
		return nil
	end
	if sp.gi > 1 then
		return D.ALTKX[sp.gi - 1]
	end
	local x = 0
	for j = 1, i - 1 do
		if D.SP[j].gi == sp.gi then
			x += 1
		end
	end
	return D.ALTK[x % 3 + 1]
end
-- web alTechGive: once per tech; returns the log line or nil
function D.TechGive(s, i, why)
	local k = D.TechOf(i)
	local T = D.S(s).tech
	if not k or T[k[1]] ~= nil then
		return nil
	end
	T[k[1]] = i
	return ("👽 %s: the %s gave up %s (%s)"):format(why, D.SP[i].n, k[2], k[3])
end
-- known routes (web rtKey, rtN, rtMul, rtAdd, rtLbl)
local function rtKey(a, b)
	return a < b and (a .. "|" .. b) or (b .. "|" .. a)
end
function D.RtN(s, a, b)
	local r = type(s.deep) == "table" and s.deep.rt
	if type(a) ~= "number" or type(b) ~= "number" or type(r) ~= "table" then
		return 0
	end
	return math.max(0, math.floor(tonumber(r[rtKey(a, b)]) or 0))
end
function D.RtMul(s, a, b)
	return math.max(D.RT.min, 1 - D.RT.cut * D.RtN(s, a, b))
end
-- web shpRisk(s, from): surveyed systems halve the risk, far galaxies raise it (GXT.rk), known routes cut it (rtMul)
function D.Risk(s, to, from)
	local g = D.S(s)
	local lv = to == 0 and 2 or (tonumber(g.sys[tostring(to)]) or tonumber(g.sys[to]) or 0)
	local k = (lv >= 2 and 0.5 or 1) * D.GXT[gxOf(to)].rk * D.RtMul(s, from, to)
	return { fail = D.JUMP.fail * k, drift = D.JUMP.drift * k, loss = D.JUMP.loss * k }
end
function D.RtAdd(s, a, b)
	if type(a) ~= "number" or type(b) ~= "number" or a == b then
		return
	end
	local r, k = D.S(s).rt, rtKey(a, b)
	r[k] = math.min(D.RT.max, math.floor(tonumber(r[k]) or 0) + 1)
end
function D.RtLbl(s, a, b)
	local n = D.RtN(s, a, b)
	return n > 0 and (" · known route ×%d (risk −%d%%)"):format(n, math.floor((1 - D.RtMul(s, a, b)) * 100 + 0.5)) or ""
end
-- fuel cost and travel time; with s, alien tech cuts fuel (web shpFuel/shpGateFuel x alFu) and speeds the jump (shpDays / alSpd)
function D.Trip(k, a, b, s)
	local sh, d = D.SHP[k], dist(a, b)
	local cross = gxOf(a) ~= gxOf(b)
	local fm, sm = s and D.Fu(s) or 1, s and D.Spd(s) or 1
	local fu = math.max(1, math.ceil(d * sh.fu * fm)) + (cross and math.ceil(D.GATE.fu * fm) or 0)
	local sec = (math.max(1, d / (15 * sh.spd)) * HR + (cross and D.GATE.days * DAY or 0)) / sm
	return fu * D.FUEL, sec, math.max(1, math.ceil(d / 10 * sh.fu * fm)) + (cross and math.ceil(D.GATE.fu * fm) or 0) -- 3rd: exotic matter units (web shpFuel)
end
local repLeg
local function hostile(s, gi, now)
	for i, sp in ipairs(D.SP) do
		local x = D.S(s).sp[tostring(i)]
		if sp.gi == gi and x and x.c and (x.st or 0) <= D.ALW.atk and (x.calm or 0) < now then
			return i
		end
	end
	return nil
end
local function hasWar(s)
	for _, sh in ipairs(D.S(s).ships) do
		if sh.k == "w" then
			return true
		end
	end
	return false
end
-- web AISCFG / aiSt / aiScout: AI Mars governments (s.mbai.g, Mars.AiTick) scout Milky Way systems, one a game day from 10 game days
-- after landing (40 max; Roblox has 24 systems a galaxy). Display only: returns {system id = {c, t}} (the earliest AI to reach it).
D.AISC = { st = 10, max = 40, gap = 1, from = 1795064400 }
local function h32(u) -- FNV-1a 32-bit (web spH), split multiply so it stays exact
	local h = 2166136261
	for i = 1, #u do
		h = bit32.bxor(h, string.byte(u, i))
		h = (bit32.band(h, 0xffff) * 16777619 + bit32.rshift(h, 16) * 16777619 % 65536 * 65536) % 4294967296
	end
	return h
end
function D.AiScout(s, now)
	local m = {}
	local me = s.pol and (s.pol.r or -1) >= 1 and s.pol.c
	for _, g in ipairs(type(s.mbai) == "table" and type(s.mbai.g) == "table" and s.mbai.g or {}) do
		if type(g) == "table" and type(g.c) == "string" and g.c ~= me then
			local t0 = math.max(D.AISC.from, (tonumber(g.at) or 0) + D.AISC.st * DAY)
			if now >= t0 then
				local n = math.min(D.AISC.max, D.NSYS, 1 + math.floor((now - t0) / (D.AISC.gap * DAY)))
				local got = {}
				for i = 0, n * 3 - 1 do
					if #got >= n then
						break
					end
					local id = GAL[1][1 + h32(g.c .. ":sc:" .. i) % #GAL[1]].id
					if not table.find(got, id) then
						local t = t0 + #got * D.AISC.gap * DAY
						table.insert(got, id)
						if not m[id] or m[id].t > t then
							m[id] = { c = g.c, t = t }
						end
					end
				end
			end
		end
	end
	return m
end
-- web SHPCFG trade and fuel market: sm sale base, st standing per cargo, px cargo price per t, fuel price per unit, packs
D.SHPC = { sm = 1.3, st = 2, px = 2e8, fuel = 1e10, pack = { 10, 50 } }
D.PRM = { Low = 0.8, Normal = 1, High = 1.2 }
function D.Pr(id) -- web prbEcon(id).pr: a fixed price level per system
	return ({ "Low", "Normal", "High" })[(id * 7919 + 13) % 3 + 1]
end
-- web alFuelPx: 0 when not met, below Neutral or hostile; fuel synthesis −20%, Traders −20%, cheaper as standing rises
function D.FuelPx(s, i, now)
	local sp, v = D.SP[i], D.St(s, i)
	if not sp or not v or v < -20 or hostile(s, sp.gi, now or os.time()) == i then
		return 0
	end
	return math.floor(D.SHPC.fuel * (D.Tech(s, "fu") and 0.8 or 1) * (1.4 - 0.6 * v / 100) * (sp.t == "Traders" and 0.8 or 1) + 0.5)
end
-- jump fuel: exotic matter units first (web g.fuel), else cash at D.FUEL per Roblox unit; returns ok, seconds, label
local function payFuel(s, g, k, a, b)
	local c, sec, u = D.Trip(k, a, b, s)
	if (g.fuel or 0) >= u then
		g.fuel -= u
		return true, sec, ("%d exotic matter"):format(u)
	end
	if s.cash < c then
		return false, sec, money(c)
	end
	s.cash -= c
	return true, sec, money(c) .. " fuel"
end
-- web shpArrive (trade branch): buy their export with cash, q = min(cap, cash / px); the sale value is fixed now from distance and standing
function D.Buy(s, sh)
	local sy = BY[sh.loc]
	local v = sy and sy.sp and D.St(s, sy.sp)
	if not v or v < -20 then
		return false, "They won't trade until standing is Neutral or better"
	end
	if sh.cg then
		return false, sh.n .. " is already loaded"
	end
	local px = D.SHPC.px * D.PRM[D.Pr(sy.id)]
	local q = math.min(D.SHP[sh.k].cap, math.floor(math.max(0, s.cash) / px))
	if q < 1 then
		return false, ("%s reached the %s but you can't afford any cargo"):format(sh.n, D.SP[sy.sp].n)
	end
	local c = math.floor(q * px + 0.5)
	local dn = math.min(1, dist(sh.loc, 0) / D.PRB.dMax)
	s.cash -= c
	bump(s, sy.sp, D.SHPC.st)
	sh.cg = { g = sy.res, q = q, c = c, v = math.floor(c * (D.SHPC.sm + 0.4 * dn + 0.2 * v / 100) * D.GXT[sy.gi].cv + 0.5) }
	sh.rt = sh.loc -- web sh.rt: the last trade target, for repeat runs
	return true, ("👽 %s bought %d t of %s from the %s for %s · standing +%d"):format(sh.n, q, sy.res:lower(), D.SP[sy.sp].n, money(c), D.SHPC.st)
end
-- web shpArrive: cargo is sold once, when the ship docks at Sol
local function sell(s, g, sh, log)
	local cg = sh.cg
	if type(cg) ~= "table" or sh.loc ~= 0 then
		return
	end
	sh.cg = nil
	local v = math.max(0, math.floor(tonumber(cg.v) or 0))
	s.cash += v
	g.earn = (g.earn or 0) + v
	table.insert(log, ("💱 %s sold %d t of alien %s on Earth for %s (profit %s)"):format(sh.n, tonumber(cg.q) or 0, tostring(cg.g or "goods"):lower(), money(v), money(v - (tonumber(cg.c) or 0))))
end

-- repeat trade runs (web shpRep): at the trade target sell and fly home, at Sol fly back out; anything that stops the run turns repeat off.
-- dep is when the new leg leaves (the arrival time, no older than the away cap, like the web's max(now, Date.now() - away)).
-- sold: the ship just sold cargo at Sol (web shpArrive calls shpRep only after a sale at the home port, so a ship sent home by
-- hand with no cargo just docks and keeps the flag).
repLeg = function(s, g, sh, dep, now, log, sold)
	local K, rt = D.SHP[sh.k], tonumber(sh.rt)
	local sy = rt and BY[rt]
	local function stop(w)
		sh.rp = nil
		table.insert(log, ("🔁 %s stopped repeating: %s"):format(sh.n, w))
	end
	if not (K and K.cap > 0) then
		return stop("it carries no cargo")
	end
	if not (sy and sy.sp) then
		return -- no trade run yet: repeat stays on until the first sale sets the target (web keeps rp too)
	end
	if sh.loc ~= rt and sh.loc ~= 0 then
		return -- sent somewhere else by hand: carries on after its next sale at Sol
	end
	if sh.loc == 0 and not sold then
		return
	end
	if sy.gi ~= gxOf(0) then -- web shpRep: gxOf(rt) !== gxOf(loc) (home port Sol is in the first galaxy)
		return stop("the route is in another galaxy")
	end
	local st = D.St(s, sy.sp)
	if not st or st < -20 or hostile(s, sy.gi, now) == sy.sp then
		return stop(("the %s won't trade"):format(D.SP[sy.sp].n))
	end
	if sh.loc == rt then
		local ok, m = D.Buy(s, sh)
		if not ok then
			return stop(m)
		end
		table.insert(log, m)
		local okf, sec, lbl = payFuel(s, g, sh.k, rt, 0)
		if not okf then
			return stop(("needs %s to fly home"):format(lbl))
		end
		sh.from, sh.to, sh.eta = rt, 0, dep + math.floor(sec)
		table.insert(log, ("🔁 %s heads home to Sol (%s)"):format(sh.n, lbl))
		return
	end
	-- web shpRep: fuel for the round trip and at least 1,000 t worth of cash for cargo
	local c1, sec, u1 = D.Trip(sh.k, 0, rt, s)
	local c2, _, u2 = D.Trip(sh.k, rt, 0, s)
	local units = (g.fuel or 0) >= u1 + u2
	if not units and s.cash < c1 + c2 then
		return stop(("needs %s fuel for the round trip"):format(money(c1 + c2)))
	end
	if s.cash < D.SHPC.px * 1e3 + (units and 0 or c1 + c2) then
		return stop(("needs at least %s cash for cargo"):format(money(D.SHPC.px * 1e3)))
	end
	local _, _, lbl = payFuel(s, g, sh.k, 0, rt)
	sh.from, sh.to, sh.eta = 0, rt, dep + math.floor(sec)
	table.insert(log, ("🔁 %s heads back to %s (%.1f days, %s)"):format(sh.n, sy.name, sec / DAY, lbl))
end

-- God's Scythe
D.SCYQW = { [0] = 0, [600] = 600, [3600] = 3600, [21600] = 21600, [86400] = 86400 } -- web scyQw waits (seconds)
D.SCYQA = { reap = "Disaster", nuke = "Orbital strike", plague = "Plague", bs = "Black sun", bless = "Bless", scorch = "Scorch", shel = "Shelter", calm = "Calm" }
local scyAct
-- web scyQTick: fire due jobs, drop jobs more than 2 days past their time; dev only
function D.ScyQTick(s, ctx, log)
	local z = type(s.scy) == "table" and s.scy
	if not (ctx.dev and z and type(z.q) == "table" and #z.q > 0 and D.ScyOn(s, ctx.now)) then
		return
	end
	local keep = {}
	for _, j in ipairs(z.q) do
		if type(j) ~= "table" or ctx.now > (tonumber(j.at) or 0) + 172800 then -- web 2*DAY ms = 48 real hours
			continue
		end
		if ctx.now < (tonumber(j.at) or 0) then
			table.insert(keep, j)
			continue
		end
		local ok = scyAct(s, ctx, j.a, j.x, j.y)
		if ok then
			table.insert(log, ("⏰ Scheduled %s fired"):format(D.SCYQA[j.a] or tostring(j.a)))
		else
			table.insert(keep, j)
		end
	end
	z.q = keep
end
function D.Scy(s)
	local x = type(s.scy) == "table" and s.scy or {}
	s.scy = x
	x.cd = x.cd or {}
	x.shel = x.shel or {}
	x.fx = x.fx or {}
	x.log = x.log or {}
	return x
end
function D.ScyOn(s, now)
	return type(s.scy) == "table" and s.scy.on == true and (s.scy.till or 0) > (now or os.time())
end
-- web scyPark / scyGuard: a parked Scythe (s.scy.pk) hovers over one country and blocks every strike on it. Your own (dev) Scythe,
-- else any directory entry (Commons pdir, field pk with pt = when the Scythe leaves orbit) from another server.
function D.ScyPark(s, now, dir)
	now = now or os.time()
	if D.ScyOn(s, now) and type(s.scy.pk) == "string" then
		return s.scy.pk
	end
	for _, e in pairs(type(dir) == "table" and dir or {}) do
		if type(e) == "table" and type(e.pk) == "string" and (tonumber(e.pt) or 0) > now then
			return e.pk
		end
	end
	return nil
end
function D.ScyGuard(n, s, now, dir)
	return type(n) == "string" and D.ScyPark(s, now, dir) == n
end
function D.ScyBlocks(s, ci)
	local now = os.time()
	if not D.ScyOn(s, now) then
		return false
	end
	local c = Data.Cities[tonumber(ci)]
	return (s.scy.calm or 0) > now or (c ~= nil and ((s.scy.shel or {})[c.country] or 0) > now)
end
function D.ScyMult(s, ci)
	if type(s.scy) ~= "table" or type(s.scy.fx) ~= "table" then
		return 1
	end
	local f = s.scy.fx[tostring(ci)]
	return f and (f.till or 0) > os.time() and f.m or 1
end

-- bunker
function D.Bunk(s)
	local b = type(s.bunk) == "table" and s.bunk or {}
	s.bunk = b
	b.lv = math.clamp(math.floor(b.lv or 0), 0, 4)
	b.vault = math.max(0, b.vault or 0)
	return b
end
-- web bunkAD: the bunker's air defence is online from Level 2 (rolled in Army.Intercept, web bunkIntercept)
function D.BunkAD(s)
	return type(s.bunk) == "table" and (tonumber(s.bunk.lv) or 0) >= D.BUNK.ad.from
end
function D.Worth(s)
	local t = type(s.bunk) == "table" and (s.bunk.vault or 0) or 0
	if type(s.deep) == "table" then
		for _, sh in ipairs(s.deep.ships or {}) do
			t += D.SHP[sh.k].c * 0.5
		end
	end
	return t
end

-- web SCYM / scyAutoMgr (17666): the Space manager's dev-only "Scythe" switch (s.col.mgr.scy). Every 60 s while the manager is on:
-- launch the Scythe when it is not in orbit (only while you hold an office), refuel it (+7 days for $5B) under 2 days left, and keep
-- 2 flares and 4 drones; never spends below the manager's cash reserve. The bays need no buying on Roblox: the dev Scythe refills them
-- (web scyInf). Log lines go to the Space manager log (Colony.MgrLog). Roblox has no "landed" Scythe (it burns up at the end).
D.SCYM = { fuel = 5e9, fuelDays = 7, refuelBelow = 2 * DAY, every = 60 }
function D.ScyMgr(s, ctx)
	if not ctx.dev then
		return
	end
	local m = type(s.col) == "table" and type(s.col.mgr) == "table" and s.col.mgr
	if not (m and m.on == 1 and m.scy == 1) then
		return
	end
	local now, z, M = ctx.now, D.Scy(s), D.SCYM
	if now - (tonumber(z.mt) or 0) < M.every and (tonumber(z.mt) or 0) <= now then
		return
	end
	z.mt = now
	local keep = tonumber(m.keep) or 0
	local CO = require(Shared:WaitForChild("Colony"))
	local function buy(x, f, txt)
		if s.cash - x < keep then
			return false
		end
		s.cash -= x
		f()
		CO.MgrLog(m, "🛰 Scythe: " .. txt .. " for " .. money(x), now)
		return true
	end
	if not D.ScyOn(s, now) then
		if (tonumber(type(s.pol) == "table" and s.pol.r) or -1) < 1 then -- Roblox offices are 1..3, -1 = none
			return
		end
		if s.cash - D.SCY.cost < keep then
			CO.MgrLog(m, "🛰 Scythe: waiting for cash to launch", now)
			return
		end
		local ok = scyAct(s, ctx, "sbuild")
		if not ok then
			return
		end
		CO.MgrLog(m, "🛰 Scythe: launched for " .. money(D.SCY.cost), now)
	end
	if (z.till or 0) - now < M.refuelBelow then
		buy(M.fuel, function()
			z.till = (z.till or now) + M.fuelDays * DAY
		end, "refuelled (+7 days)")
	end
	if (tonumber(z.flare) or 0) < 2 then
		buy(D.SCYG.flare, function()
			z.flare = (tonumber(z.flare) or 0) + 1
		end, "restocked flares")
	end
	if (tonumber(z.drones) or 0) < 4 then
		buy(D.SCYG.drone, function()
			z.drones = (tonumber(z.drones) or 0) + 1
		end, "replaced a drone")
	end
end
function D.Tick(s, log, ctx)
	local now = ctx.now
	-- bunker: construction, then strikes on the city you are in
	if type(s.bunk) == "table" then
		local b = D.Bunk(s)
		if b.nx and now >= (b.bt or 0) then
			b.lv, b.nx, b.bt = b.nx, nil, nil
			table.insert(log, ("🛡 Your %s is finished"):format(D.BUNK.lv[b.lv].n))
		end
	end
	local here = s.loc and s.loc.city
	local function struck(k, ci, x, by)
		if x.bk then
			return
		end
		x.bk = true
		if ci ~= here or (type(s.trip) == "table" and s.trip.ev) then
			return -- not in that city, or already flying out on an Air One evacuation
		end
		-- web bunkPlayer (Shared/Death.lua): Iron Dome for the dev, Air One, the bunker roll, then cash loss and wounds, or GAME OVER
		require(Shared:WaitForChild("Death")).Hit(s, k, ci, by, false, ctx.dev, log, nil, now)
	end
	for _, x in ipairs(s.pol and s.pol.mil and s.pol.mil.strikes or {}) do
		if type(x) == "table" and x.foe and (now - (x.t or now)) < DAY then
			struck(x.k or "msl", tonumber(x.city), x, x.from)
		else
			if type(x) == "table" then
				x.bk = true
			end
		end
	end
	for _, x in ipairs(s.aim and s.aim.h or {}) do
		if type(x) == "table" and (now - (x.t or now)) < DAY then
			struck("msl", tonumber(x.city), x, x.att)
		end
	end
	pcall(D.ScyMgr, s, ctx)
	D.ScyQTick(s, ctx, log)
	if type(s.scy) == "table" and s.scy.on and (s.scy.till or 0) <= now then
		s.scy.on = false
		table.insert(log, "🛰 The Scythe's service life is over: it burns up on re-entry")
	end
	if type(s.deep) ~= "table" or (s.deep.lv or 0) < 1 then
		return
	end
	local g = D.S(s)
	-- upkeep and outposts, per game day, up to a week away
	g.ut = g.ut or now
	local dt = math.min(D.ICS.away * DAY, now - g.ut)
	if dt >= 60 then
		g.ut = now
		s.cash -= D.ICS.upk * g.lv * dt / DAY
		if gov(s) or ctx.dev then
			local pay = math.floor(D.OpHr(s) * dt / DAY)
			s.cash += pay
			for id, o in pairs(g.op) do
				o.paid = (o.paid or 0) + math.floor(D.OpDay(tonumber(id)) * dt / DAY)
			end
		end
	end
	-- probes
	for i = #g.pr, 1, -1 do
		local p = g.pr[i]
		if now >= p.due then
			table.remove(g.pr, i)
			local sy = BY[p.id]
			if math.random() < D.PRB.loss then
				table.insert(log, ("🛰 Probe lost on the way to %s"):format(sy.name))
			else
				local k = tostring(p.id)
				g.sys[k] = math.min(2, (g.sys[k] or 0) + 1)
				table.insert(log, g.sys[k] == 1 and ("🛰 Probe reached %s: %s%s"):format(sy.name, sy.res, sy.sp and " · signs of life" or "") or ("🛰 Survey of %s done: an outpost here would pay %s a day"):format(sy.name, money(D.OpDay(p.id))))
				if sy.sp and not (g.sp[tostring(sy.sp)] and g.sp[tostring(sy.sp)].c) and not table.find(g.pc, sy.sp) then
					table.insert(g.pc, sy.sp)
					table.insert(log, ("👽 First contact: the %s (%s) answer your probe. Decide how to greet them"):format(D.SP[sy.sp].n, D.SP[sy.sp].t))
				end
			end
		end
	end
	-- gate
	if g.gate and now >= g.gate.eta then
		g.gx = math.max(g.gx, g.gate.to)
		table.insert(log, ("🌀 The gate opens: %s is within reach"):format(D.GLXN[g.gate.to]))
		g.gate = nil
	end
	-- ships
	for i = #g.ships, 1, -1 do
		local sh = g.ships[i]
		local jumped = false
		if sh.to and now >= (sh.eta or 0) and not sh.r then
			-- web shpTick: the first time a ship reaches its jump point it rolls loss (never for the dev), drive failure (1-3 days late,
			-- repairs 2% of the ship price, paid from cash as far as it goes) or drift (0.5-2 days late). Roblox rolls the raid on the
			-- final arrival (web rolls it first, at the same moment).
			sh.r = true
			local R, u = D.Risk(s, sh.to, sh.from), math.random()
			local nm = D.SysName(sh.to)
			if u < R.loss and not ctx.dev then
				table.remove(g.ships, i)
				table.insert(log, ("☠ %s was lost on the jump to %s"):format(sh.n, nm))
				jumped = true
			elseif u < R.loss + R.fail then
				local dl = 1 + math.random() * 2
				local c = math.min(math.floor(D.SHP[sh.k].c * D.JUMP.rep + 0.5), math.max(0, math.floor(s.cash)))
				s.cash -= c
				sh.eta = (sh.eta or now) + dl * DAY
				table.insert(log, ("🛠 %s: drive failure near %s, %.1f days late, repairs %s"):format(sh.n, nm, dl, money(c)))
				jumped = true
			elseif u < R.loss + R.fail + R.drift then
				local dl = 0.5 + math.random() * 1.5
				sh.eta = (sh.eta or now) + dl * DAY
				table.insert(log, ("🧭 %s drifted off course, %.1f days late to %s"):format(sh.n, dl, nm))
				jumped = true
			end
		end
		if not jumped and sh.to and now >= (sh.eta or 0) then
			sh.r = nil
			local arr, from = sh.eta or now, sh.from
			sh.loc, sh.to, sh.eta, sh.tr, sh.from = sh.to, nil, nil, nil, nil
			local gi = gxOf(sh.loc)
			local foe = sh.loc ~= 0 and hostile(s, gi, now)
			-- raid chance: shields (alShd) and known routes (rtMul) cut it; losses are cut by shields too
			local lost = false
			if foe and sh.k ~= "w" and math.random() < (hasWar(s) and D.ALW.esc or D.ALW.raid) * D.Shd(s) then
				if math.random() < D.ALW.rl * D.Shd(s) then
					table.remove(g.ships, i)
					lost = true
					table.insert(log, ("☠ %s raiders destroyed %s near %s"):format(D.SP[foe].n, sh.n, D.SysName(sh.loc)))
				else
					sh.tr, sh.cg = true, nil
					table.insert(log, ("⚠ %s raiders stripped the cargo of %s near %s"):format(D.SP[foe].n, sh.n, D.SysName(sh.loc)))
				end
			else
				table.insert(log, ("🚀 %s docked at %s"):format(sh.n, D.SysName(sh.loc)))
			end
			D.RtAdd(s, from, sh.loc) -- web shpArrive: rtAdd(sh.from, s.id)
			local sold = not lost and sh.loc == 0 and type(sh.cg) == "table"
			if not lost then
				sell(s, g, sh, log)
			end
			if not lost and sh.rp then
				repLeg(s, g, sh, math.max(arr, now - D.ICS.away * DAY), now, log, sold)
			end
		end
	end
	-- standing drifts toward each species' temper once a day
	g.dt = g.dt or now
	if now - g.dt >= DAY then
		local days = math.min(D.ICS.away, math.floor((now - g.dt) / DAY))
		g.dt += days * DAY
		if now - g.dt > DAY then
			g.dt = now
		end
		for i, sp in ipairs(D.SP) do
			local x = g.sp[tostring(i)]
			if x and x.c then
				local st = x.st or 0
				local step = math.min(math.abs(sp.d0 - st), D.ALW.drift * days)
				x.st = st + (sp.d0 > st and step or -step)
			end
		end
	end
	-- web alwTick: an Allied species that is not hostile gives up its tech
	for i in ipairs(D.SP) do
		local st = D.St(s, i)
		if st and st >= D.ALW.ally and hostile(s, D.SP[i].gi, now) ~= i then
			local t = D.TechGive(s, i, "Alliance")
			if t then
				table.insert(log, t)
			end
		end
	end
end

scyAct = function(s, ctx, a, x, y)
	local now = ctx.now
	if not ctx.dev then
		return false, "The Scythe answers only to the developer"
	end
	local z, C = D.Scy(s), D.SCY
	if a == "sbuild" then
		if D.ScyOn(s, now) then
			return false, "The Scythe is already in orbit"
		end
		if s.cash < C.cost then
			return false, "Needs " .. money(C.cost)
		end
		s.cash -= C.cost
		z.on, z.till, z.cd, z.bs = true, now + C.days * DAY, {}, nil
		return true, ("🛰 God's Scythe is in orbit for %d days"):format(C.days)
	end
	if not D.ScyOn(s, now) then
		return false, "Launch the Scythe first"
	end
	-- web scyQAdd / queue remove: dev scheduler, at most 10 jobs, fire as soon as ready after the wait (D.ScyQTick)
	if a == "sq" then
		local j = type(x) == "table" and x or {}
		local w = tonumber(y)
		if not (w and D.SCYQW[w]) then
			return false, "Pick a wait"
		end
		if not D.SCYQA[j.a] or type(j.x) ~= "string" and type(j.x) ~= "number" or (j.y ~= nil and type(j.y) ~= "string") then
			return false, "Pick a power and a target"
		end
		z.q = type(z.q) == "table" and z.q or {}
		if #z.q >= 10 then
			return false, "Queue is full (10)"
		end
		table.insert(z.q, { a = j.a, x = j.x, y = j.y, at = now + D.SCYQW[w], id = now * 100 + #z.q })
		return true, ("⏰ Queued %s"):format(D.SCYQA[j.a])
	elseif a == "sqx" then
		-- web scyQDel: remove by job id (an index can point at the wrong job after the queue fired one)
		local id, i = tonumber(x), nil
		for k, j in ipairs(type(z.q) == "table" and z.q or {}) do
			if j.id == id then
				i = k
			end
		end
		if not i then
			return false, "No such job"
		end
		table.remove(z.q, i)
		return true, "⏰ Job removed"
	end
	-- web scyRestock / scyRestockAll: gear and stealth bought with cash (dev only, like the whole Scythe)
	if a == "restock" then
		local k = tostring(x)
		local G = D.SCYG
		local cost
		if k == "stl" then
			local L = tonumber(z.stl) or 0
			if L >= 5 then
				return false, "Stealth is at the top level"
			end
			cost = G.stl[L + 1]
		elseif k == "laser" then
			if z.laser then
				return false, "Already fitted"
			end
			cost = G.laser
		elseif k == "flare" then
			cost = G.flare
		elseif k == "drone" then
			if (tonumber(z.drones) or 0) >= 4 then
				return false, "Drone bay is full (4)"
			end
			cost = G.drone
		elseif G.gear[k] then
			if z[k] then
				return false, "Already fitted"
			end
			cost = G.gear[k]
		else
			return false, "Unknown item"
		end
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		if k == "stl" then
			z.stl = (tonumber(z.stl) or 0) + 1
		elseif k == "flare" then
			z.flare = (tonumber(z.flare) or 0) + 1
		elseif k == "drone" then
			z.drones = (tonumber(z.drones) or 0) + 1
		else
			z[k] = 1
		end
		return true, ("🛰 %s fitted for %s"):format(D.SCYGN[k], money(cost))
	elseif a == "restockall" then
		local need = math.max(0, 3 - (tonumber(z.flare) or 0)) * D.SCYG.flare + math.max(0, 4 - (tonumber(z.drones) or 0)) * D.SCYG.drone
		if need <= 0 then
			return false, "The Scythe is already fully stocked"
		end
		if s.cash < need then
			return false, "Not enough cash"
		end
		s.cash -= need
		z.flare, z.drones = math.max(3, tonumber(z.flare) or 0), 4
		return true, "🛰 REAPER: Fully armed and ready."
	elseif a == "watch" then -- web scyWatchT: toggle a player on the watch list (12 max)
		local uid = tonumber(x)
		if not uid then
			return false, "Pick a player"
		end
		z.watch = type(z.watch) == "table" and z.watch or {}
		for i, u in ipairs(z.watch) do
			if u == uid then
				table.remove(z.watch, i)
				return true, "👁 Removed from the watch list"
			end
		end
		if #z.watch >= 12 then
			return false, "Watch list is full (12)"
		end
		table.insert(z.watch, uid)
		return true, "👁 Added to the watch list"
	elseif a == "spy" or a == "spyp" then -- web scySpy / scySpyP: a snapshot of a city (or a player's city)
		local pl = D.ScyPlayers(ctx)
		local ci = tonumber(x)
		if a == "spyp" then
			ci = nil
			for _, p in ipairs(pl) do
				if p.uid == tonumber(x) then
					ci = tonumber(p.city)
				end
			end
			if not ci then
				return false, "No city known for that player"
			end
		end
		local r = D.ScySpy(s, ci, pl, now)
		if not r then
			return false, "Pick a city"
		end
		z.spy = r
		return true, "📷 Spy pass over " .. r.c
	end
	-- web scyInf / scyRefill: on the dev Scythe the bays refill and there are no cooldowns (Mark's request 2026-11-04)
	z.cd, z.bs = {}, nil
	local function note(t)
		table.insert(z.log, 1, { t = t, at = now })
		while #z.log > 12 do
			table.remove(z.log)
		end
		return true, "🛰 REAPER: " .. t
	end
	local function war(n)
		local w = s.pol and s.pol.mil and s.pol.mil.wars and s.pol.mil.wars[n]
		return type(w) == "table" and w or nil
	end
	if a == "reap" then
		local ci = tonumber(x)
		local c = ci and Data.Cities[ci]
		if not (c and GX.DZ.k[y]) then
			return false, "Pick a city and a disaster"
		end
		if GX.S(s).act[tostring(ci)] then
			return false, c.name .. " is already in a disaster"
		end
		local lg = {}
		z.reaping = true
		GX.Hit(s, ci, y, lg)
		z.reaping = nil
		return note(("%s called down on %s"):format(GX.DZ.k[y].n, c.name))
	elseif a == "nuke" or a == "plague" or a == "bs" then
		local w = war(x)
		if not w then
			return false, "Pick a country your army is at war with"
		end
		if a == "bs" and z.bs then
			return false, "Black sun fires once per satellite"
		end
		if a ~= "bs" and (z.cd[a] or 0) > now then
			return false, "The bay is reloading"
		end
		if s.cash < C[a] then
			return false, "Needs " .. money(C[a])
		end
		s.cash -= C[a]
		local cut = a == "nuke" and 0.25 or a == "plague" and 0.1 or 0.4
		w.enemyStr = math.floor((w.enemyStr or 0) * (1 - cut))
		if a == "bs" then
			z.bs = true
		else
			z.cd[a] = now + C[a .. "Cd"] * DAY
		end
		return note(("%s over %s: enemy strength −%d%%"):format(a == "nuke" and "Orbital strike" or a == "plague" and "Plague" or "Black sun", x, cut * 100))
	elseif a == "bless" or a == "scorch" then
		local ci = tonumber(x)
		local c = ci and Data.Cities[ci]
		if not c then
			return false, "Pick a city"
		end
		if (z.cd.sun or 0) > now then
			return false, "The mirror is cooling down"
		end
		z.cd.sun = now + C.sunCd * DAY
		z.fx[tostring(ci)] = { m = C[a], till = now + DAY }
		return note(a == "bless" and ("Fair skies over %s: business +25%% for a day"):format(c.name) or ("The mirror burns %s: business −50%% for a day"):format(c.name))
	elseif a == "shel" then
		if type(x) ~= "string" then
			return false, "Pick a country"
		end
		z.shel[x] = now + C.shel * DAY
		return note(("%s is sheltered from disasters for %d days"):format(x, C.shel))
	elseif a == "calm" then
		z.calm = now + C.calm * DAY
		return note("The world is calm: no disasters for 12 hours")
	elseif a == "park" then -- web scyAct park / unpark
		local okc = false
		for _, c in ipairs(type(x) == "string" and Data.Cities or {}) do
			okc = okc or c.country == x
		end
		if not okc then
			return false, "Pick a country"
		end
		z.pk = x
		note(("Holding position over %s. Nothing gets through."):format(x))
		return true, "🛰 The God's Scythe is now guarding " .. x
	elseif a == "unpark" then
		z.pk = nil
		return note("Back to orbit.")
	end
	return false, "Unknown action"
end

local function bunkAct(s, ctx, a, x)
	local now = ctx.now
	local b = D.Bunk(s)
	if a == "bbuy" then
		if not (gov(s) or ctx.dev) then
			return false, "Bunkers are for government players: win an office first"
		end
		if b.nx then
			return false, "Construction is under way"
		end
		local L = D.BUNK.lv[b.lv + 1]
		if not L then
			return false, "Your bunker is at the top level"
		end
		local here = s.loc and s.loc.city
		if b.lv > 0 and b.city ~= here then
			return false, ("Your bunker is in %s: travel there first"):format(Data.Cities[b.city].name)
		end
		if not here then
			return false, "Land in a city first"
		end
		if s.cash < L.cost then
			return false, "Needs " .. money(L.cost)
		end
		s.cash -= L.cost
		b.city, b.nx, b.bt = here, b.lv + 1, now + L.build * DAY
		return true, ("🛡 Building a %s in %s: %d days"):format(L.n, Data.Cities[here].name, L.build)
	elseif a == "benter" or a == "bexit" then
		if b.lv < 1 then
			return false, "Build a bunker first"
		end
		if a == "benter" and (s.loc and s.loc.city) ~= b.city then
			return false, ("Your bunker is in %s: travel there first"):format(Data.Cities[b.city].name)
		end
		b.inb = a == "benter"
		return true, b.inb and "🛡 You are in your bunker" or "You left the bunker"
	elseif a == "vin" or a == "vout" then
		if b.lv < 1 then
			return false, "Build a bunker first"
		end
		local f = tonumber(x) or 0
		if f <= 0 or f > 1 then
			return false, "Pick an amount"
		end
		if a == "vin" then
			local amt = math.floor(math.max(0, s.cash) * f)
			if not ctx.dev then
				amt = math.min(amt, math.floor(D.BUNK.cap - b.vault))
			end
			if amt < 1 then
				return false, "The vault is full or you have no cash"
			end
			s.cash -= amt
			b.vault += amt
			return true, ("🔒 %s locked in the vault"):format(money(amt))
		end
		local amt = math.floor(b.vault * f)
		if amt < 1 then
			return false, "The vault is empty"
		end
		b.vault -= amt
		s.cash += amt
		return true, ("🔓 %s taken out of the vault"):format(money(amt))
	end
	return false, "Unknown action"
end

function D.Act(s, ctx, a, x, y)
	local now = ctx.now
	if a == "sbuild" or a == "sq" or a == "sqx" or a == "restock" or a == "restockall" or a == "watch" or a == "spy" or a == "spyp" or a == "reap" or a == "nuke" or a == "plague" or a == "bs" or a == "bless" or a == "scorch" or a == "shel" or a == "calm" or a == "park" or a == "unpark" then
		return scyAct(s, ctx, a, x, y)
	end
	if a == "bbuy" or a == "benter" or a == "bexit" or a == "vin" or a == "vout" then
		return bunkAct(s, ctx, a, x)
	end
	local g = D.S(s)
	if a == "build" or a == "up" then
		local why = D.Why(s)
		if why then
			return false, why
		end
		if a == "build" and g.lv > 0 then
			return false, "Your government already has a Command Station"
		end
		if a == "up" and g.lv < 1 then
			return false, "Build the station first"
		end
		if g.lv >= D.ICS.lvMax then
			return false, "Already at the top level"
		end
		local c, ore = D.Cost(g.lv)
		if s.cash < c then
			return false, "Needs " .. money(c) .. " in cash"
		end
		if a == "build" and not D.Placed(s) and #s.mb.b >= 500 then
			return false, "Mars base is full"
		end
		if D.Ore(s) < ore then
			return false, ("Needs %d colony ore (you have %d)"):format(ore, math.floor(D.Ore(s)))
		end
		s.cash -= c
		takeOre(s, ore)
		g.lv += 1
		g.ut = g.ut or now
		place(s, g.lv, now)
		return true, g.lv == 1 and "🛰 The Command Station is in orbit: the galaxy map is open" or ("🛰 Command Station upgraded to level %d"):format(g.lv)
	end
	if g.lv < 1 then
		return false, "Needs a Command Station"
	end
	if a == "place" then -- web icsPlace for a station that isn't on the Mars map yet: free
		if D.Placed(s) then
			return false, "Your Command Station is already on Mars"
		end
		local ok, w = place(s, g.lv, now)
		return ok, ok and "🔴 Command Station placed in your Mars base" or w
	end
	if a == "probe" then
		local id = tonumber(x)
		local sy = id and BY[id]
		if not sy then
			return false, "Pick a system"
		end
		if sy.gi > g.gx then
			return false, "Reach this galaxy first"
		end
		if (g.sys[tostring(id)] or 0) >= 2 then
			return false, sy.name .. " is fully surveyed"
		end
		if #g.pr >= g.lv then
			return false, ("All %d probe slots are busy (slots = station level)"):format(g.lv)
		end
		for _, p in ipairs(g.pr) do
			if p.id == id then
				return false, "A probe is already on its way there"
			end
		end
		local c = D.PrbCost()
		if s.cash < c then
			return false, "Needs " .. money(c)
		end
		s.cash -= c
		local h = D.PRB.hMin + (D.PRB.hMax - D.PRB.hMin) * math.min(1, sy.d / D.PRB.dMax)
		table.insert(g.pr, { id = id, due = now + math.floor(h * HR) })
		return true, ("🛰 Probe launched to %s: arrives in %d game hours"):format(sy.name, math.floor(h + 0.5))
	elseif a == "greet" or a == "giftc" or a == "force" then
		local i = tonumber(x)
		local at = i and table.find(g.pc, i)
		if not at then
			return false, "No contact is waiting"
		end
		local st = D.AL.greet
		if a == "giftc" then
			local c = D.PrbCost() * D.AL.giftMul
			if s.cash < c then
				return false, "A gift needs " .. money(c)
			end
			s.cash -= c
			st = D.AL.gift
		elseif a == "force" then
			st = D.AL.force
		end
		table.remove(g.pc, at)
		g.sp[tostring(i)] = { c = true, st = st }
		return true, ("👽 Contact with the %s: standing %s"):format(D.SP[i].n, D.Word(st))
	elseif a == "fbuy" then -- web shpFuelBuy: a pack of exotic matter from a species
		local i, q = tonumber(x), tonumber(y)
		if not (q == D.SHPC.pack[1] or q == D.SHPC.pack[2]) then
			return false, "Pick a fuel pack"
		end
		local px = i and D.FuelPx(s, i, now) or 0
		if px <= 0 then
			return false, "They won't sell fuel right now"
		end
		local c = q * px
		if not (s.cash >= c) then
			return false, "Needs " .. money(c) .. " in cash"
		end
		s.cash -= c
		g.fuel = (g.fuel or 0) + q
		return true, ("👽 Bought %d exotic matter from the %s for %s"):format(q, D.SP[i].n, money(c))
	elseif a == "gift" or a == "trib" then
		local i = tonumber(x)
		local sp = i and g.sp[tostring(i)]
		if not (sp and sp.c) then
			return false, "No contact with them yet"
		end
		if a == "gift" then
			local day = math.floor(now / DAY)
			if sp.gd == day then
				return false, "Already sent a gift today"
			end
			local c = math.floor(D.PrbCost() * D.AL.giftMul * D.AL.dMul + 0.5)
			if s.cash < c then
				return false, "Needs " .. money(c) .. " in cash"
			end
			s.cash -= c
			sp.gd = day
			bump(s, i, D.AL.dGift)
			return true, ("🎁 Gift sent to the %s: standing +%d"):format(D.SP[i].n, D.AL.dGift)
		end
		if s.cash < D.ALW.trib then
			return false, "Tribute needs " .. money(D.ALW.trib) .. " in cash"
		end
		s.cash -= D.ALW.trib
		bump(s, i, D.ALW.tribSt)
		sp.calm = now + D.ALW.calm * DAY
		return true, ("🤝 Tribute paid to the %s: standing +%d, no raids for %d days"):format(D.SP[i].n, D.ALW.tribSt, D.ALW.calm)
	elseif a == "ship" then
		local K = D.SHP[x]
		if not K then
			return false, "Pick a ship"
		end
		-- web shpWhy 16429: Deep Space research, Space Warfare for warships, berths = station level
		if not (s.tech and s.tech.deepspace) then
			return false, "Needs the Deep Space research"
		end
		if x == "w" and not (s.tech and s.tech.spacewar) then
			return false, "Needs the Space Warfare research"
		end
		if #g.ships >= g.lv then
			return false, ("All %d berths full (ships = station level)"):format(g.lv)
		end
		if s.cash < K.c then
			return false, "Needs " .. money(K.c)
		end
		s.cash -= K.c
		g.sid += 1
		local nm = ("%s %d"):format(D.SHN[(g.sid - 1) % #D.SHN + 1], g.sid)
		table.insert(g.ships, { id = g.sid, k = x, n = nm, loc = 0 })
		return true, ("🚀 %s %s joins the fleet at Sol"):format(K.n, nm)
	elseif a == "rep" then
		-- web shpRepT: toggle repeat on a cargo ship
		local sh
		for _, v in ipairs(g.ships) do
			if v.id == tonumber(x) then
				sh = v
			end
		end
		if not sh or sh.k == "w" then
			return false, "Only cargo ships repeat trade runs"
		end
		sh.rp = not sh.rp or nil
		local rt = tonumber(sh.rt)
		return true, sh.rp and ("🔁 %s will repeat its trade run%s"):format(sh.n, rt and BY[rt] and (" to " .. BY[rt].name) or " (start a trade run first)")
			or ("🔁 %s stops repeating after this run"):format(sh.n)
	elseif a == "send" or a == "trade" or a == "attack" or a == "scrap" then
		local sh, at
		for i, v in ipairs(g.ships) do
			if v.id == tonumber(x) then
				sh, at = v, i
			end
		end
		if not sh then
			return false, "No such ship"
		end
		if sh.to then
			return false, sh.n .. " is in transit"
		end
		if a == "scrap" then
			table.remove(g.ships, at)
			local v = math.floor(D.SHP[sh.k].c * 0.5)
			s.cash += v
			return true, ("%s sold for %s"):format(sh.n, money(v))
		end
		if a == "send" then
			local to = tonumber(y)
			if not (to and (to == 0 or BY[to])) then
				return false, "Pick a system"
			end
			if to == sh.loc then
				return false, sh.n .. " is already there"
			end
			if to ~= 0 and (g.sys[tostring(to)] or 0) < 1 then
				return false, "Scout that system with a probe first"
			end
			if gxOf(to) > g.gx then
				return false, "Reach this galaxy first"
			end
			local okf, sec, lbl = payFuel(s, g, sh.k, sh.loc, to)
			if not okf then
				return false, "Fuel costs " .. lbl
			end
			sh.from, sh.to, sh.eta = sh.loc, to, now + math.floor(sec)
			return true, ("🚀 %s is under way to %s · %s"):format(sh.n, D.SysName(to), lbl)
		end
		local sy = BY[sh.loc]
		local st = sy and sy.sp and D.St(s, sy.sp)
		if not st then
			return false, "Dock at a system of a species you have met"
		end
		if a == "trade" then
			if D.SHP[sh.k].cap <= 0 then
				return false, "Warships carry no cargo"
			end
			if hostile(s, sy.gi, now) == sy.sp then
				return false, "They won't trade until standing is Neutral or better"
			end
			return D.Buy(s, sh)
		end
		if sh.k ~= "w" then
			return false, "Only warships attack"
		end
		if not (s.tech and s.tech.spacewar) then -- web alAtk 16710
			return false, "Needs the Space Warfare research"
		end
		bump(s, sy.sp, D.ALW.atk)
		if math.random() < D.ALW.win then
			g.sp[tostring(sy.sp)].calm = now + D.ALW.calm * DAY
			-- web alAtk: victory takes their tech if they still have one to give, else salvage
			local t = D.TechGive(s, sy.sp, "Victory")
			if t then
				return true, ("⚔ %s broke the %s fleet at %s, no raids for %d days · %s"):format(sh.n, D.SP[sy.sp].n, sy.name, D.ALW.calm, t)
			end
			s.cash += D.ALW.salv
			return true, ("⚔ %s broke the %s fleet at %s: salvage %s, no raids for %d days"):format(sh.n, D.SP[sy.sp].n, sy.name, money(D.ALW.salv), D.ALW.calm)
		end
		if math.random() < D.ALW.wl then
			table.remove(g.ships, at)
			return true, ("☠ %s was lost attacking the %s at %s"):format(sh.n, D.SP[sy.sp].n, sy.name)
		end
		return true, ("⚔ %s was beaten back by the %s at %s"):format(sh.n, D.SP[sy.sp].n, sy.name)
	elseif a == "op" then
		local id = tonumber(x)
		local sy = id and BY[id]
		if not sy then
			return false, "Pick a system"
		end
		if not (gov(s) or ctx.dev) then
			return false, "Only a government can build outposts"
		end
		if sy.gi > g.gx then
			return false, "Reach this galaxy first"
		end
		if (g.sys[tostring(id)] or 0) < 2 then
			return false, "Survey the system first (second probe)"
		end
		if g.op[tostring(id)] then
			return false, "You already have an outpost there"
		end
		local n = 0
		for _ in pairs(g.op) do
			n += 1
		end
		if n >= D.OP.per * g.lv then
			return false, ("The station runs %d outposts (%d per level)"):format(D.OP.per * g.lv, D.OP.per)
		end
		if sy.sp then
			local st = D.St(s, sy.sp)
			if not st or st < 0 then
				return false, ("The %s hold this system: reach Neutral standing or better"):format(D.SP[sy.sp].n)
			end
		end
		if s.cash < D.OP.cost then
			return false, "Needs " .. money(D.OP.cost)
		end
		s.cash -= D.OP.cost
		g.op[tostring(id)] = { at = now, paid = 0 }
		return true, ("🏗️ Outpost built at %s · %s · %s/day"):format(sy.name, sy.res, money(D.OpDay(id)))
	elseif a == "gate" then
		local to = g.gx + 1
		local T = D.GXT[to]
		if not T then
			return false, "Every galaxy is within reach"
		end
		if g.gate then
			return false, "A gate jump is under way"
		end
		if g.lv < T.lv then
			return false, ("Needs a level %d station"):format(T.lv)
		end
		if not (s.tech and s.tech[T.t]) then
			local nm = T.t
			for _, t in ipairs(Data.Tech or {}) do
				if t.key == T.t then
					nm = t.name
				end
			end
			return false, ("Research %s first"):format(nm)
		end
		local c = math.ceil(D.GATE.fu * D.Fu(s)) * D.FUEL -- web shpGateFuel x alFu
		if s.cash < c then
			return false, "Gate fuel costs " .. money(c)
		end
		s.cash -= c
		g.gate = { to = to, eta = now + math.floor(D.GATE.days * DAY / D.Spd(s)) }
		return true, ("🌀 Gate expedition to %s: %s days"):format(D.GLXN[to], tostring(math.floor(D.GATE.days / D.Spd(s) * 10 + 0.5) / 10))
	end
	return false, "Unknown action"
end

-- phone screens
local ui = { tab = "st", gi = 1, city = 1, n = nil }
D.ui = ui
local function left(sec)
	sec = math.max(0, sec)
	return sec >= 3600 and ("%.1f h"):format(sec / 3600) or ("%d min"):format(math.ceil(sec / 60))
end
local function galaxyUI(body, kit)
	if D.gmap then
		D.gmap(kit)
	end
	local s, T = kit.state, kit.T
	local now = os.time()
	local g = type(s.deep) == "table" and s.deep or {}
	local lv = g.lv or 0
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function act(...)
		kit.act("more", "deep", ...)
	end
	if lv < 1 then
		local c, ore = D.Cost(0)
		txt("🛰 Interplanetary Command Station", T.ink, 15, kit.BOLD)
		txt("One per government. It opens the galaxy: probes, alien species, ships, outposts and gates to other galaxies.")
		txt(("Cost %s and %d colony ore (you have %d) · upkeep %s a day per level"):format(kit.money(c), ore, math.floor(D.Ore(s)), kit.money(D.ICS.upk)), T.ink, 12, kit.MONO)
		local why = D.Why(s)
		if why then
			txt(why, T.bad)
		end
		n += 1
		local r = kit.row(body, n)
		kit.text(r, "Build the Command Station", 13, T.ink, kit.BOLD, 1)
		kit.pill(kit.buttons(r, 2), "Build " .. kit.money(c), "solid", function()
			act("build")
		end)
		return
	end
	n += 1
	local tabs = kit.row(body, n)
	local tb = kit.buttons(tabs, 1)
	for _, t in ipairs({ { "st", "Station" }, { "map", "Systems" }, { "sp", "Species" }, { "sh", "Fleet" }, { "op", "Outposts" } }) do
		kit.pill(tb, t[2], ui.tab == t[1] and "solid" or "ghost", function()
			ui.tab = t[1]
			kit.repaint()
		end)
	end
	local sys, sps, ships, ops = g.sys or {}, g.sp or {}, g.ships or {}, g.op or {}
	local gx = g.gx or 1
	if ui.tab == "st" then
		txt(("🛰 Command Station · level %d/%d"):format(lv, D.ICS.lvMax), T.ink, 15, kit.BOLD)
		txt(("Upkeep %s/day · outposts pay %s/day · probe slots %d · docks %d · outposts %d"):format(kit.money(D.ICS.upk * lv), kit.money(D.OpHr(s)), lv, lv, lv * D.OP.per), T.good, 12, kit.MONO)
		if not D.Placed(s) then
			n += 1
			local r = kit.row(body, n)
			kit.text(r, "Your station isn't in your Mars base yet. Place it there, no charge.", 12, T.ink, kit.SANS, 1)
			kit.pill(kit.buttons(r, 2), "🔴 Place on Mars · free", "chip", function()
				act("place")
			end)
		end
		if lv < D.ICS.lvMax then
			local c, ore = D.Cost(lv)
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("Upgrade to level %d · %d colony ore (you have %d)"):format(lv + 1, ore, math.floor(D.Ore(s))), 12, T.ink, kit.SANS, 1)
			kit.pill(kit.buttons(r, 2), "Upgrade " .. kit.money(c), "solid", function()
				act("up")
			end)
		end
		kit.section(body, "Galaxies", n + 1)
		n += 1
		for gi, nm in ipairs(D.GLXN) do
			local Tt = D.GXT[gi]
			n += 1
			local r = kit.row(body, n)
			local state = gi <= gx and "reached" or (g.gate and g.gate.to == gi) and ("gate opens in " .. left(g.gate.eta - now)) or ("needs level %d station + %s"):format(Tt.lv, Tt.t)
			kit.text(r, ("%s · outposts ×%.2g · %s"):format(nm, Tt.cv, state), 12, gi <= gx and T.ink or T.muted, kit.SANS, 1)
			if gi == gx + 1 and not g.gate then
				kit.pill(kit.buttons(r, 2), "Open gate " .. kit.money(D.GATE.fu * D.FUEL), "chip", function()
					act("gate")
				end)
			end
		end
		if #(g.pr or {}) > 0 then
			kit.section(body, "Probes in flight", n + 1)
			n += 1
			for _, p in ipairs(g.pr) do
				txt(("🛰 %s · arrives in %s"):format(D.SysName(p.id), left(p.due - now)), T.ink)
			end
		end
		return
	end
	if ui.tab == "map" or ui.tab == "op" then
		if ui.tab == "map" then
			n += 1
			local r = kit.row(body, n)
			local b = kit.buttons(r, 1)
			for gi = 1, gx do
				kit.pill(b, D.GLXN[gi], ui.gi == gi and "solid" or "ghost", function()
					ui.gi = gi
					kit.repaint()
				end)
			end
			txt(("Probe %s · first probe scouts, second surveys · %d/%d probes out · 10%% are lost"):format(kit.money(D.PrbCost()), #(g.pr or {}), lv))
			kit.pill(b, "🌌 3D galaxy map", "solid", function() -- web glxOpen (Shared/GalaxyMap.lua)
				pcall(function()
					require(script.Parent:WaitForChild("GalaxyMap")).Open(kit)
				end)
			end)
		else
			local cnt = 0
			for _ in pairs(ops) do
				cnt += 1
			end
			txt(("Outposts %d/%d · %s each · paying %s/day in total"):format(cnt, lv * D.OP.per, kit.money(D.OP.cost), kit.money(D.OpHr(s))), T.good, 12, kit.MONO)
		end
		local shown = 0
		for gi = 1, gx do
			if ui.tab == "op" or gi == math.min(ui.gi, gx) then
				local unk = 0
				for _, sy in ipairs(GAL[gi]) do
					local k = tostring(sy.id)
					local st = sys[k] or 0
					local has = ops[k] ~= nil
					unk += st == 0 and 1 or 0
					if (ui.tab == "map" and (st > 0 or unk <= 30)) or has or st >= 2 then
						shown += 1
						n += 1
						local r = kit.row(body, n)
						local who = st >= 1 and sy.sp and (" · 👽 " .. D.SP[sy.sp].n) or ""
						local line = st == 0 and ("Unknown system · %d ly"):format(sy.d) or ("%s · %d ly · %s%s%s"):format(sy.name, sy.d, sy.res, who, st >= 2 and (" · " .. kit.money(D.OpDay(sy.id)) .. "/day") or "")
						local ai = gi == 1 and D.AiScout(s, now)[sy.id]
						kit.text(r, (has and "🏗️ " or "") .. line .. (ai and (" · 🔴 first scouted by %s (AI government)"):format(ai.c) or ""), 12, st > 0 and T.ink or T.muted, kit.SANS, 1)
						local b = kit.buttons(r, 2)
						local flying = false
						for _, p in ipairs(g.pr or {}) do
							flying = flying or p.id == sy.id
						end
						if flying then
							kit.text(b, "probe en route", 11, T.muted, kit.SANS, 1)
						elseif st < 2 then
							kit.pill(b, st == 0 and "Scout" or "Survey", "chip", function()
								act("probe", sy.id)
							end)
						elseif not has then
							kit.pill(b, "Build outpost", "chip", function()
								act("op", sy.id)
							end)
						else
							kit.text(b, "paid " .. kit.money(ops[k].paid or 0), 11, T.good, kit.MONO, 1)
						end
					end
				end
			end
		end
		if shown == 0 then
			txt("Survey a system with two probes, then build an outpost there.")
		end
		return
	end
	if ui.tab == "sp" then
		for _, i in ipairs(g.pc or {}) do
			local sp = D.SP[i]
			txt(("👽 First contact: the %s (%s)"):format(sp.n, sp.t), T.accent, 14, kit.BOLD)
			n += 1
			local r = kit.row(body, n)
			local b = kit.buttons(r, 1)
			kit.pill(b, "Greet", "solid", function()
				act("greet", i)
			end)
			kit.pill(b, "Gift " .. kit.money(D.PrbCost() * D.AL.giftMul), "chip", function()
				act("giftc", i)
			end)
			kit.pill(b, "Show force", "ghost", function()
				act("force", i)
			end)
		end
		local any = false
		for i, sp in ipairs(D.SP) do
			local x = sps[tostring(i)]
			if x and x.c then
				any = true
				local st = math.clamp(x.st or 0, -100, 100)
				n += 1
				local r = kit.row(body, n)
				kit.text(r, ("%s · %s · %s"):format(sp.n, sp.t, D.GLXN[sp.gi]), 13, T.ink, kit.BOLD, 1)
				kit.text(r, ("Standing %d · %s%s"):format(st, D.Word(st), (x.calm or 0) > now and " · truce " .. left(x.calm - now) or ""), 12, st <= D.ALW.atk and T.bad or st >= 20 and T.good or T.muted, kit.MONO, 2)
				local b = kit.buttons(r, 3)
				kit.pill(b, "Gift " .. kit.money(D.PrbCost() * D.AL.giftMul * D.AL.dMul), "chip", function()
					act("gift", i)
				end)
				kit.pill(b, "Tribute " .. kit.money(D.ALW.trib), "ghost", function()
					act("trib", i)
				end)
				local fp = D.FuelPx(s, i, now)
				if fp > 0 then
					for _, q in ipairs(D.SHPC.pack) do
						kit.pill(b, ("Buy %d fuel %s"):format(q, kit.money(q * fp)), "chip", function()
							act("fbuy", i, q)
						end)
					end
				end
			end
		end
		if not any and #(g.pc or {}) == 0 then
			txt("No species met yet. Probes that find signs of life open first contact.")
		end
		txt("Hostile species raid ships in their galaxy. A warship in the fleet cuts the raid chance; tribute buys a truce.")
		-- web alwTechHtml
		local got = {}
		for _, k in ipairs(D.ALTK) do
			table.insert(got, k)
		end
		for _, k in ipairs(D.ALTKX) do
			table.insert(got, k)
		end
		local parts = {}
		for _, k in ipairs(got) do
			local by = (g.tech or {})[k[1]]
			if by ~= nil then
				table.insert(parts, ("%s (%s, from the %s)"):format(k[2], k[3], D.SP[tonumber(by) or 0] and D.SP[tonumber(by)].n or "?"))
			end
		end
		txt("Alien tech: " .. (#parts > 0 and table.concat(parts, ", ") or ("none yet. Reach Allied (+%d) with a species or defeat one in battle."):format(D.ALW.ally)), #parts > 0 and T.good or T.muted)
		return
	end
	-- fleet
	txt(("Berths %d/%d · exotic matter %d units (bought from species, used first; else fuel is paid in cash at launch) · freighters and scouts buy cargo from species you are Neutral or better with and sell it when they dock at Sol"):format(#ships, lv, math.floor(g.fuel or 0)))
	n += 1
	local r0 = kit.row(body, n)
	local b0 = kit.buttons(r0, 1)
	for _, k in ipairs(D.SHPK) do
		kit.pill(b0, ("%s %s"):format(D.SHP[k].n, kit.money(D.SHP[k].c)), "chip", function()
			act("ship", k)
		end)
	end
	for _, sh in ipairs(ships) do
		local K = D.SHP[sh.k]
		n += 1
		local r = kit.row(body, n)
		kit.text(r, ("%s · %s"):format(sh.n, K.n), 13, T.ink, kit.BOLD, 1)
		if sh.to then
			kit.text(r, ("→ %s · %s%s"):format(D.SysName(sh.to), left(sh.eta - now), sh.rp and " · 🔁 repeating" or ""), 12, T.accent, kit.MONO, 2)
			if K.cap > 0 then
				kit.pill(kit.buttons(r, 3), sh.rp and "🔁 Repeat on" or "🔁 Repeat off", sh.rp and "solid" or "chip", function()
					act("rep", sh.id)
				end)
			end
		else
			kit.text(r, "Docked at " .. D.SysName(sh.loc) .. (type(sh.cg) == "table" and (" · %d t %s, sells for %s at Sol"):format(sh.cg.q or 0, tostring(sh.cg.g):lower(), kit.money(sh.cg.v or 0)) or ""), 12, T.muted, kit.SANS, 2)
			local b = kit.buttons(r, 3)
			local sy = BY[sh.loc]
			if sy and sy.sp and D.St(s, sy.sp) then
				if K.cap > 0 and not sh.cg then
					kit.pill(b, ("Buy %s (%s)"):format(sy.res:lower(), D.Pr(sy.id)), "solid", function()
						act("trade", sh.id)
					end)
				elseif sh.k == "w" then
					kit.pill(b, "Attack", "ghost", function()
						act("attack", sh.id)
					end)
				end
			end
			kit.pill(b, ui.n == sh.id and "Pick a target ↓" or "Send", ui.n == sh.id and "solid" or "chip", function()
				ui.n = ui.n ~= sh.id and sh.id or nil
				kit.repaint()
			end)
			if K.cap > 0 then
				kit.pill(b, sh.rp and "🔁 Repeat on" or "🔁 Repeat off", sh.rp and "solid" or "chip", function()
					act("rep", sh.id)
				end)
			end
			kit.pill(b, "Sell", "ghost", function()
				act("scrap", sh.id)
			end)
			if ui.n == sh.id then
				local list = { 0 }
				for gi = 1, gx do
					for _, y in ipairs(GAL[gi]) do
						if (sys[tostring(y.id)] or 0) >= 1 then
							table.insert(list, y.id)
						end
					end
				end
				for _, id in ipairs(list) do
					if id ~= sh.loc then
						local c, sec = D.Trip(sh.k, sh.loc, id, s)
						local y = BY[id]
						n += 1
						local rr = kit.row(body, n)
						kit.text(rr, ("   %s%s · fuel %s · %s%s"):format(D.SysName(id), y and y.sp and (" · 👽 " .. D.SP[y.sp].n) or "", kit.money(c), left(sec), D.RtLbl(s, sh.loc, id)), 12, T.muted, kit.SANS, 1)
						kit.pill(kit.buttons(rr, 2), "Go", "chip", function()
							ui.n = nil
							act("send", sh.id, id)
						end)
					end
				end
			end
		end
	end
end

local function scytheUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function act(...)
		kit.act("more", "deep", ...)
	end
	txt("🛰 God's Scythe", T.ink, 15, kit.BOLD)
	if not kit.dev then
		txt("REAPER answers only to the developer.")
		return
	end
	local z, C = type(s.scy) == "table" and s.scy or {}, D.SCY
	if not D.ScyOn(s, now) then
		txt(("A weather and strike satellite. %s, %d days in orbit."):format(kit.money(C.cost), C.days))
		n += 1
		local r = kit.row(body, n)
		kit.text(r, "Launch the Scythe", 13, T.ink, kit.BOLD, 1)
		kit.pill(kit.buttons(r, 2), "Launch " .. kit.money(C.cost), "solid", function()
			act("sbuild")
		end)
		return
	end
	txt(("In orbit · %s left · favour ∞ (developer)"):format(left(z.till - now)), T.good, 12, kit.MONO)
	local c = Data.Cities[ui.city] or Data.Cities[1]
	n += 1
	local r = kit.row(body, n)
	kit.text(r, ("Target city: %s, %s"):format(c.name, c.country), 13, T.ink, kit.BOLD, 1)
	local b = kit.buttons(r, 2)
	kit.pill(b, "◀", "ghost", function()
		ui.city = (ui.city - 2) % #Data.Cities + 1
		kit.repaint()
	end)
	kit.pill(b, "▶", "ghost", function()
		ui.city = ui.city % #Data.Cities + 1
		kit.repaint()
	end)
	kit.pill(b, "Where I am", "chip", function()
		ui.city = s.loc and s.loc.city or ui.city
		kit.repaint()
	end)
	n += 1
	local r2 = kit.row(body, n)
	kit.text(r2, "🌪 Reap: call a disaster", 12, T.ink, kit.SANS, 1)
	local b2 = kit.buttons(r2, 2)
	for k, K in pairs(GX.DZ.k) do
		kit.pill(b2, K.n, "chip", function()
			act("reap", ui.city, k)
		end)
	end
	n += 1
	local r3 = kit.row(body, n)
	kit.text(r3, "☀️ Mirror (once a day)", 12, T.ink, kit.SANS, 1)
	local b3 = kit.buttons(r3, 2)
	kit.pill(b3, "✨ Bless +25%", "chip", function()
		act("bless", ui.city)
	end)
	kit.pill(b3, "☀️ Scorch −50%", "ghost", function()
		act("scorch", ui.city)
	end)
	kit.pill(b3, "🛡 Shelter " .. c.country, "chip", function()
		act("shel", c.country)
	end)
	kit.pill(b3, "🌤 Calm the world", "chip", function()
		act("calm")
	end)
	n += 1
	local rk = kit.row(body, n)
	kit.text(rk, type(z.pk) == "string" and ("🛰 Parked over %s: every strike on it is blocked"):format(z.pk) or "🛰 Defend a country: park the Scythe over it", 12, T.ink, kit.SANS, 1)
	local bk = kit.buttons(rk, 2)
	kit.pill(bk, z.pk and "Park over " .. c.country .. " instead" or "Park over " .. c.country, "chip", function()
		act("park", c.country)
	end)
	if z.pk then
		kit.pill(bk, "Resume orbit", "ghost", function()
			act("unpark")
		end)
	end
	kit.section(body, "Strike bays (countries your army is fighting)", n + 1)
	n += 1
	local any = false
	for nm in pairs(s.pol and s.pol.mil and s.pol.mil.wars or {}) do
		any = true
		n += 1
		local rw = kit.row(body, n)
		kit.text(rw, nm, 13, T.ink, kit.BOLD, 1)
		local bw = kit.buttons(rw, 2)
		kit.pill(bw, "☢️ Nuke " .. kit.money(C.nuke), "solid", function()
			act("nuke", nm)
		end)
		kit.pill(bw, "🦠 Plague " .. kit.money(C.plague), "chip", function()
			act("plague", nm)
		end)
		kit.pill(bw, "🌑 Black sun " .. kit.money(C.bs), "ghost", function()
			act("bs", nm)
		end)
	end
	if not any then
		txt("No army wars right now.")
	end
	-- web scyQAdd: the scheduler (fires as soon as ready after the wait, gives up after 48 h)
	local W = { { 0, "as soon as ready" }, { 600, "in 10 min" }, { 3600, "in 1 hour" }, { 21600, "in 6 hours" }, { 86400, "in 24 hours" } }
	ui.qw = ui.qw or 1
	n += 1
	local rq = kit.row(body, n)
	kit.text(rq, ("⏰ Schedule on %s · %s"):format(c.name, W[ui.qw][2]), 12, T.ink, kit.SANS, 1)
	local bq = kit.buttons(rq, 2)
	kit.pill(bq, "⏱ Wait", "ghost", function()
		ui.qw = ui.qw % #W + 1
		kit.repaint()
	end)
	for _, j in ipairs({ { "bless", ui.city }, { "scorch", ui.city }, { "shel", c.country }, { "calm", "all" } }) do
		kit.pill(bq, D.SCYQA[j[1]], "chip", function()
			act("sq", { a = j[1], x = j[2] }, W[ui.qw][1])
		end)
	end
	for k, K in pairs(GX.DZ.k) do
		kit.pill(bq, K.n, "chip", function()
			act("sq", { a = "reap", x = ui.city, y = k }, W[ui.qw][1])
		end)
	end
	for i, j in ipairs(type(z.q) == "table" and z.q or {}) do
		n += 1
		local rj = kit.row(body, n)
		local cj = Data.Cities[tonumber(j.x) or 0]
		kit.text(rj, ("%s on %s · %s"):format(D.SCYQA[j.a] or "?", cj and cj.name or tostring(j.x), j.at > now and ("in " .. left(j.at - now)) or "waiting to be ready"), 12, T.muted, kit.MONO, 1)
		kit.pill(kit.buttons(rj, 2), "×", "ghost", function()
			act("sqx", j.id)
		end)
	end
	-- web scySpy / scyRestock / scyWatchT
	n += 1
	local rs = kit.row(body, n)
	kit.text(rs, "📷 Spy on " .. c.name, 12, T.ink, kit.SANS, 1)
	kit.pill(kit.buttons(rs, 2), "Spy", "chip", function()
		act("spy", ui.city)
	end)
	if type(z.spy) == "table" then
		txt(("📷 %s · %s ago"):format(tostring(z.spy.c), left(now - (tonumber(z.spy.at) or now))), T.ink, 12, kit.MONO)
		for _, l in ipairs(type(z.spy.l) == "table" and z.spy.l or {}) do
			txt("  " .. tostring(l))
		end
	end
	kit.section(body, ("Gear · stealth L%d · flares %d · drones %d/4"):format(tonumber(z.stl) or 0, tonumber(z.flare) or 0, tonumber(z.drones) or 0), n + 1)
	n += 1
	n += 1
	local rg = kit.row(body, n)
	kit.text(rg, "Restock", 12, T.ink, kit.SANS, 1)
	local bg = kit.buttons(rg, 2)
	local G = D.SCYG
	local items = { { "stl", G.stl[math.min(5, (tonumber(z.stl) or 0) + 1)] }, { "laser", G.laser }, { "flare", G.flare }, { "drone", G.drone }, { "cam", G.gear.cam }, { "shield", G.gear.shield }, { "mirror", G.gear.mirror }, { "thr", G.gear.thr } }
	for _, it in ipairs(items) do
		local own = (it[1] == "laser" or G.gear[it[1]]) and z[it[1]]
		kit.pill(bg, (own and "✓ " or "") .. D.SCYGN[it[1]] .. (own and "" or " " .. kit.money(it[2])), own and "ghost" or "chip", function()
			act("restock", it[1])
		end)
	end
	kit.pill(bg, "Restock all", "solid", function()
		act("restockall")
	end)
	kit.section(body, "👁 Watch list (players in this server)", n + 1)
	n += 1
	local wl = {}
	for _, u in ipairs(type(z.watch) == "table" and z.watch or {}) do
		wl[u] = true
	end
	for _, p in ipairs(game:GetService("Players"):GetPlayers()) do
		n += 1
		local rp = kit.row(body, n)
		kit.text(rp, (wl[p.UserId] and "👁 " or "") .. p.Name, 12, T.ink, kit.SANS, 1)
		local bp = kit.buttons(rp, 2)
		kit.pill(bp, wl[p.UserId] and "Unwatch" or "Watch", "ghost", function()
			act("watch", p.UserId)
		end)
		kit.pill(bp, "📷 Spy", "chip", function()
			act("spyp", p.UserId)
		end)
	end
	for _, l in ipairs(z.log or {}) do
		txt("· " .. l.t)
	end
end

local function bunkerUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local b = type(s.bunk) == "table" and s.bunk or {}
	local lv = b.lv or 0
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function act(...)
		kit.act("more", "deep", ...)
	end
	txt("🛡 Bunker", T.ink, 15, kit.BOLD)
	txt("A shelter in one city for government players. Inside it you can survive strikes on that city, and its vault keeps cash safe from them.")
	if lv > 0 then
		txt(("%s (level %d) in %s · you are %s"):format(D.BUNK.lv[lv].n, lv, Data.Cities[b.city] and Data.Cities[b.city].name or "?", b.inb and "inside" or "outside"), T.good, 13, kit.MONO)
		local sv = D.BUNK.surv[lv]
		txt(("Survival inside: missile %d%% · cluster %d%% · nuke %d%% · H-bomb %d%% · ICBM %d%%"):format(sv.msl * 100, sv.clu * 100, sv.nuke * 100, sv.hbomb * 100, sv.icbm * 100))
	end
	if b.nx then
		txt(("Building %s: ready in %s"):format(D.BUNK.lv[b.nx].n, left((b.bt or now) - now)), T.accent)
	elseif D.BUNK.lv[lv + 1] then
		local L = D.BUNK.lv[lv + 1]
		n += 1
		local r = kit.row(body, n)
		kit.text(r, ("%s · %d days to build%s"):format(L.n, L.build, lv == 0 and " · built in the city you are in" or ""), 12, T.ink, kit.SANS, 1)
		kit.pill(kit.buttons(r, 2), (lv == 0 and "Build " or "Upgrade ") .. kit.money(L.cost), "solid", function()
			act("bbuy")
		end)
	end
	if lv < 1 then
		return
	end
	n += 1
	local r = kit.row(body, n)
	kit.text(r, b.inb and "You are inside" or "You are outside", 13, T.ink, kit.BOLD, 1)
	kit.pill(kit.buttons(r, 2), b.inb and "Leave the bunker" or "Enter the bunker", "chip", function()
		act(b.inb and "bexit" or "benter")
	end)
	kit.section(body, "Vault", n + 1)
	n += 1
	txt(("In the vault: %s%s"):format(kit.money(b.vault or 0), kit.dev and "" or (" · cap " .. kit.money(D.BUNK.cap))), T.good, 13, kit.MONO)
	for _, d in ipairs({ { "vin", "Deposit" }, { "vout", "Withdraw" } }) do
		n += 1
		local rr = kit.row(body, n)
		kit.text(rr, d[2], 12, T.ink, kit.SANS, 1)
		local bb = kit.buttons(rr, 2)
		for _, f in ipairs({ 0.1, 0.25, 0.5, 1 }) do
			kit.pill(bb, f == 1 and "All" or ("%d%%"):format(f * 100), "chip", function()
				act(d[1], f)
			end)
		end
	end
end
D.APPS = { galaxy = { { "galaxy", "Galaxy", "312e81", "🌌" }, galaxyUI }, scythe = { { "scythe", "Scythe", "111827", "🛰" }, scytheUI }, bunkapp = { { "bunkapp", "Bunker", "374151", "🛡" }, bunkerUI } }
return D

-- Player offices and the military base (web GOVCFG, pol, polCost, polChance, polRun, polPR, polResign, polFall, polSetTax, polHour,
-- polIncome salary part; MBACFG, mbase, mbaCost, mbaTime, buildings). Roblox has no cabinet of other players, so seats are never full.
-- Election campaigns for the next office (web ELCFG, elCamp, elCost, elBonus, elDebateChance, elAct): ads, rallies and debates build
-- support 0-100 in that country, worth up to +35% win chance in Off.Chance; support is spent when the race is run.
-- s.pol = {r (-1 none, 1..3), c, appr, since, cd, tax, taxCd, camp = {c, r, sup, ad, ra, db, rcd, dcd}}; s.mbase = {cty, sz, b = {[k] = {lv, to}}, rp}.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local Off = {}
Off.O = {
	{ n = "Councillor", nw = 1e6, cost = 25e3, win = 0.6, pay = 150 },
	{ n = "Minister", nw = 15e6, cost = 250e3, win = 0.45, pay = 1200 },
	{ n = "👑 Leader", nw = 75e6, cost = 1.5e6, win = 0.35, pay = 6000 },
}
Off.C = { apprStart = 60, apprDrift = -0.2, apprNoise = 2, apprOut = 15, prCost = 0.04, prGain = 10, taxCd = 3600, taxAppr = { [0] = 3, 1, 0, -3, -6 }, ctrlWin = 0.15, loseCd = 3 * 3600 }
Off.MB = {
	fee = 500e6, lvMax = 10, lvG = 1.6,
	order = { "bar", "air", "sil", "rad", "pat", "dep", "lab" },
	b = {
		bar = { n = "Barracks", i = "🪖", c = 400e6, h = 2, fx = "+%d%% army strength (stored until the army is ported)", k = 3 },
		air = { n = "Airfield & Hangar", i = "✈", c = 900e6, h = 4, fx = "−%d%% weapon production time (stored)", k = 4 },
		sil = { n = "Missile Silo", i = "🚀", c = 1.2e9, h = 6, fx = "%d missile bays (stored)", k = 2 },
		rad = { n = "Radar", i = "📡", c = 600e6, h = 3, fx = "+%ds warning on incoming strikes (stored)", k = 3 },
		pat = { n = "Patriot Site", i = "🛡", c = 1.5e9, h = 5, fx = "+%d%% Patriot intercept at home (stored)", k = 3 },
		dep = { n = "Depot", i = "⛽", c = 300e6, h = 2, fx = "%d fuel & ammo stock (stored)", k = 500 },
		lab = { n = "Research Lab", i = "🔬", c = 2e9, h = 8, fx = "%d research points a day", k = 1 },
	},
	cap = 8,
}
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function G()
	return require(Shared:WaitForChild("Gov"))
end

function Off.P(s)
	s.pol = s.pol or {}
	local p = s.pol
	p.r = p.r or -1
	p.appr = p.appr or Off.C.apprStart
	p.since, p.cd, p.taxCd = p.since or 0, p.cd or 0, p.taxCd or 0
	return p
end
function Off.Leader(s)
	return s.pol and s.pol.r == #Off.O
end
function Off.Cost(r, n)
	return math.floor(Off.O[r].cost * G().SCALE[n] + 0.5)
end
-- web ELCFG (index.html 7186); cooldowns in hours become seconds (one game day = one real hour)
Off.EL = { ad = { c = 0.04, g = 5, max = 8 }, ra = { c = 0.06, g = 9, cd = 2 }, db = { c = 0.03, win = 10, lose = -6, cd = 6 }, maxWin = 0.35 }
-- web polHere: the country you are standing in
function Off.Here(s)
	local ci = s.loc and tonumber(s.loc.city)
	if not ci then -- never travelled: same fallback as Travel.Loc, without writing s.loc
		ci = s.home and s.home.city or (s.shops and s.shops[1] and s.shops[1].city) or (s.biz and s.biz[1] and s.biz[1].city) or 1
	end
	local c = ci and Data.Cities[ci]
	return c and c.country or nil
end
-- the race the campaign is for: next office, in your office's country or (no office yet) the country you are in
function Off.Race(s)
	local p = s.pol or {}
	local pr = tonumber(p.r) or -1
	local r = pr < 1 and 1 or pr + 1
	local n = pr >= 1 and p.c or Off.Here(s)
	return r, n
end
local function sup(c)
	local v = tonumber(c and c.sup) or 0
	return v ~= v and 0 or math.clamp(v, 0, 100)
end
-- web elCamp. keep=true stores a fresh campaign when the race changed (server only); otherwise returns a read-only view.
function Off.Camp(s, keep)
	local r, n = Off.Race(s)
	local p = keep and Off.P(s) or (s.pol or {})
	local c = p.camp
	if type(c) ~= "table" or c.c ~= n or c.r ~= r then
		c = { c = n, r = r, sup = 0, ad = 0, ra = 0, db = 0, rcd = 0, dcd = 0 }
		if keep then
			p.camp = c
		end
	end
	if keep then
		c.sup = sup(c)
		c.ad, c.ra, c.db = tonumber(c.ad) or 0, tonumber(c.ra) or 0, tonumber(c.db) or 0
		c.rcd, c.dcd = tonumber(c.rcd) or 0, tonumber(c.dcd) or 0
	end
	return c
end
-- web elCost
function Off.ElCost(k, c)
	return math.floor(Off.Cost(c.r, c.c) * Off.EL[k].c + 0.5)
end
-- web elBonus: support / 100 x 35%, only for the race it was built for
function Off.ElBonus(s, r, n)
	local c = s.pol and s.pol.camp
	if type(c) ~= "table" or c.c ~= n or c.r ~= r then
		return 0
	end
	return sup(c) / 100 * Off.EL.maxWin
end
-- web elDebateChance
function Off.DebateChance(s, nw)
	local p, r = s.pol or {}, Off.Race(s)
	local O = Off.O[r] or Off.O[#Off.O]
	return math.clamp(0.45 + math.min(0.15, math.log10(math.max(1, (tonumber(nw) or 0) / O.nw)) * 0.06) + ((tonumber(p.r) or -1) >= 1 and ((p.appr or 0) - 50) / 300 or 0), 0.25, 0.8)
end
-- web elAct: k = "ad" | "ra" | "db"
function Off.Campaign(s, k, nw, now)
	local p, E = Off.P(s), Off.EL[k]
	if not E or (k ~= "ad" and k ~= "ra" and k ~= "db") then
		return false, "Unknown campaign action"
	end
	local r, n = Off.Race(s)
	if not Off.O[r] then
		return false, "You already hold the top office"
	end
	if s.trip then
		return false, "Finish your trip first"
	end
	if not (n and G().SCALE[n]) then
		return false, "Travel to a country to campaign"
	end
	if Off.Here(s) ~= n then
		return false, ("You must be in %s to campaign"):format(n)
	end
	now = now or os.time()
	local c = Off.Camp(s, true)
	if c.sup >= 100 then
		return false, "Support is already at 100"
	end
	local cost = Off.ElCost(k, c)
	if s.cash < cost then
		return false, "Costs " .. money(cost)
	end
	if k == "ad" and c.ad >= E.max then
		return false, "No more ad slots this race"
	end
	if k == "ra" and now < c.rcd then
		return false, ("Next rally in %d min"):format(math.ceil((c.rcd - now) / 60))
	end
	if k == "db" and now < c.dcd then
		return false, ("Next debate in %d min"):format(math.ceil((c.dcd - now) / 60))
	end
	s.cash -= cost
	if k == "ad" then
		c.ad += 1
		c.sup = math.min(100, c.sup + E.g)
		return true, ("Ad campaign aired · support %d"):format(math.floor(c.sup + 0.5))
	elseif k == "ra" then
		c.ra += 1
		c.rcd = now + E.cd * 3600
		local g = E.g * (p.r >= 1 and 0.6 + (p.appr or 0) / 125 or 1)
		c.sup = math.min(100, c.sup + g)
		return true, ("Rally in %s · support +%d"):format(c.c, math.floor(g + 0.5))
	end
	c.db += 1
	c.dcd = now + E.cd * 3600
	if math.random() < Off.DebateChance(s, nw) then
		c.sup = math.min(100, c.sup + E.win)
		return true, ("You won the debate! Support +%d"):format(E.win)
	end
	c.sup = math.max(0, c.sup + E.lose)
	return true, ("You lost the debate. Support %d"):format(E.lose)
end
-- web polChance, with the campaign bonus (elBonus, at most +35%) inside the 5-90% clamp
function Off.Chance(s, r, n, nw)
	local p, O = Off.P(s), Off.O[r]
	local g = (s.gov or {})[n]
	return math.clamp(O.win + ((g and g.ctrl and not g.polCtrl) and Off.C.ctrlWin or 0) + math.min(0.15, math.log10(math.max(1, nw / O.nw)) * 0.08) + (p.r >= 1 and (p.appr - 50) / 250 or 0) + Off.ElBonus(s, r, n), 0.05, 0.9)
end
function Off.Pay(s)
	local p = s.pol
	if not p or p.r < 1 or not p.c then
		return 0
	end
	return Off.O[p.r].pay * G().SCALE[p.c]
end
function Off.PRq(p)
	local gb = math.max(0, math.min(Off.C.prGain, 95 - p.appr))
	return gb, math.floor(Off.Cost(p.r, p.c) * Off.C.prCost * gb / Off.C.prGain + 0.5)
end
-- web polFall (also on the fall of your country, Diplomacy.Fall / web dipFall); a fallen Leader's controlled countries drop to loyalty 40.
-- Returns true when the office was lost (never for the dev account, web polImmune).
function Off.Fall(s)
	if s.devp then
		return false
	end
	local p = Off.P(s)
	if (p.r or -1) < 1 then
		return false
	end
	local g = p.c and (s.gov or {})[p.c]
	if g and g.polCtrl then
		g.ctrl, g.contract, g.polCtrl = false, false, nil
	end
	if p.r == #Off.O and type(p.ctrl) == "table" then
		for _, x in pairs(p.ctrl) do
			if type(x) == "table" and tonumber(x.loy) then
				x.loy = math.min(x.loy, 40)
			end
		end
	end
	p.r, p.tax = -1, nil
	p.cd = os.time() + Off.C.loseCd
	return true
end
-- One real hour: salary, approval drift, removal, Leaders run their government and keep their tax rate.
function Off.Hour(s, log)
	local p = s.pol
	if not p or p.r < 1 then
		return
	end
	s.cash += Off.Pay(s)
	p.appr = math.clamp(p.appr + Off.C.apprDrift + (math.random() - 0.5) * Off.C.apprNoise, 0, 95)
	if s.devp then -- dev account: always 100% approval (web dev immunity)
		p.appr = 100
		G().G(s, p.c).appr = 100
	end
	if p.appr < Off.C.apprOut then
		local o = Off.O[p.r].n
		Off.Fall(s)
		table.insert(log, "Politics: approval collapsed, you were removed as " .. o)
	elseif Off.Leader(s) then
		local g = G().G(s, p.c)
		if not g.ctrl then
			g.ctrl, g.polCtrl = true, true
			table.insert(log, "Politics: as Leader you now run the government of " .. p.c)
		end
		if p.tax ~= nil then
			g.laws.tax = p.tax
		end
	end
	Off.BaseTick(s, log)
end

-- Military base ------------------------------------------------------------------
function Off.BCost(k, lv)
	return math.floor(Off.MB.b[k].c * Off.MB.lvG ^ lv + 0.5)
end
function Off.BTime(k, lv)
	return math.floor(Off.MB.b[k].h * (1 + 0.5 * lv) * 3600)
end
function Off.BLv(s, k)
	local m, p = s.mbase, s.pol
	if not (m and m.b and m.b[k] and p and p.r >= 1 and p.c == m.cty) then
		return 0
	end
	return math.clamp(m.b[k].lv or 0, 0, 10)
end
function Off.BaseTick(s, log)
	local m = s.mbase
	if not m then
		return
	end
	local now = os.time()
	for k, b in pairs(m.b) do
		if b.to and now >= b.to then
			b.lv, b.to = (b.lv or 0) + 1, nil
			table.insert(log, ("Base: %s reached level %d"):format(Off.MB.b[k].n, b.lv))
		end
	end
end
-- research points a day from the base lab (added by the server's day loop)
function Off.BaseRP(s)
	return Off.BLv(s, "lab") * Off.MB.b.lab.k
end

function Off.Act(s, a, x, nw, isDev)
	local p = Off.P(s)
	local Gov = G()
	local now = os.time()
	if a == "run" then
		local r = p.r < 1 and 1 or p.r + 1
		local O = Off.O[r]
		if not O then
			return false, "You already hold the top office"
		end
		local n = p.r >= 1 and p.c or x
		if not Gov.SCALE[n or ""] then
			return false, "Pick a country"
		end
		if not isDev and now < p.cd then
			return false, ("Campaign cooldown: %d min"):format(math.ceil((p.cd - now) / 60))
		end
		if nw < O.nw then
			return false, "Need net worth " .. money(O.nw)
		end
		local cost = Off.Cost(r, n)
		if s.cash < cost then
			return false, "Campaign costs " .. money(cost)
		end
		local ch = isDev and 1 or Off.Chance(s, r, n, nw)
		s.cash -= cost
		-- web polRun: campaign support is spent on the race (cleared on a win, zeroed on a loss)
		local camp = type(p.camp) == "table" and p.camp.c == n and p.camp.r == r and p.camp or nil
		if math.random() < ch then
			p.camp = nil
			p.r, p.c, p.since = r, n, now
			p.appr = math.max(r > 1 and p.appr or 0, Off.C.apprStart)
			return true, ("You won! You are now %s of %s"):format(O.n, n)
		end
		if camp then
			camp.sup = 0
		end
		if p.r < 1 then
			p.cd = now + Off.C.loseCd
		else
			p.appr = math.max(0, p.appr - 5)
		end
		return false, ("You lost the race for %s of %s (%d%% chance)"):format(O.n, n, math.floor(ch * 100 + 0.5))
	elseif a == "camp" then
		return Off.Campaign(s, x, nw, now)
	elseif a == "pr" then
		if p.r < 1 then
			return false, "You hold no office"
		end
		if p.appr >= 95 then
			return false, "Approval is already maxed"
		end
		local g, c = Off.PRq(p)
		if s.cash < c then
			return false, "PR campaign costs " .. money(c)
		end
		s.cash -= c
		p.appr = math.min(95, p.appr + g)
		return true, ("Approval +%d"):format(math.floor(g + 0.5))
	elseif a == "resign" then
		if p.r < 1 then
			return false, "You hold no office"
		end
		local o = Off.O[p.r].n
		Off.Fall(s)
		return true, ("You stepped down as %s of %s"):format(o, p.c)
	elseif a == "tax" then
		local t = tonumber(x)
		if not Off.Leader(s) or not t then
			return false, "Only a Leader sets the tax rate"
		end
		if not isDev and now < p.taxCd then
			return false, ("Tax change cooldown: %d min"):format(math.ceil((p.taxCd - now) / 60))
		end
		t = math.clamp(math.floor(t), 0, 4)
		local g = Gov.G(s, p.c)
		if g.laws.tax == t then
			return false, "Already " .. Gov.LAWS.tax.v[t + 1]
		end
		g.laws.tax, p.tax = t, t
		p.taxCd = isDev and 0 or now + Off.C.taxCd
		p.appr = math.clamp(p.appr + Off.C.taxAppr[t], 0, 95)
		return true, ("%s corporate tax set to %s"):format(p.c, Gov.LAWS.tax.v[t + 1])
	elseif a == "mbase" then
		if not Off.Leader(s) then
			return false, "Only a Leader can build a military base"
		end
		if s.mbase then
			return false, "You already have a base"
		end
		if s.cash < Off.MB.fee then
			return false, "Need " .. money(Off.MB.fee)
		end
		s.cash -= Off.MB.fee
		s.mbase = { cty = p.c, b = {} }
		return true, "Military base founded in " .. p.c
	elseif a == "mbuild" then
		local m, B = s.mbase, Off.MB.b[x]
		if not (m and B) then
			return false, "No base"
		end
		if not Off.Leader(s) or p.c ~= m.cty then
			return false, "Only the Leader of " .. m.cty .. " can build here"
		end
		local cur = m.b[x]
		if not cur then
			local used = 0
			for _ in pairs(m.b) do
				used += 1
			end
			if used >= Off.MB.cap then
				return false, "No free plots"
			end
		end
		local lv = cur and cur.lv or 0
		if cur and cur.to then
			return false, "Already building"
		end
		if lv >= Off.MB.lvMax then
			return false, "Max level"
		end
		local c = Off.BCost(x, lv)
		if s.cash < c then
			return false, "Need " .. money(c)
		end
		s.cash -= c
		m.b[x] = { lv = lv, to = now + (isDev and 5 or Off.BTime(x, lv)) }
		return true, ("%s level %d under construction"):format(B.n, lv + 1)
	end
	return false, "Unknown action"
end
return Off

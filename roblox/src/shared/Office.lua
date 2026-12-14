-- Player offices and the military base (web GOVCFG, pol, polCost, polChance, polRun, polPR, polResign, polFall, polSetTax, polHour,
-- polIncome salary part; MBACFG, mbase, mbaCost, mbaTime, buildings). Roblox has no cabinet of other players, so seats are never full.
-- s.pol = {r (-1 none, 1..3), c, appr, since, cd, tax, taxCd}; s.mbase = {cty, sz, b = {[k] = {lv, to}}, rp}.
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
function Off.Chance(s, r, n, nw)
	local p, O = Off.P(s), Off.O[r]
	local g = (s.gov or {})[n]
	return math.clamp(O.win + ((g and g.ctrl and not g.polCtrl) and Off.C.ctrlWin or 0) + math.min(0.15, math.log10(math.max(1, nw / O.nw)) * 0.08) + (p.r >= 1 and (p.appr - 50) / 250 or 0), 0.05, 0.9)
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
function Off.Fall(s)
	if s.devp then
		return
	end
	local p = Off.P(s)
	local g = p.c and (s.gov or {})[p.c]
	if g and g.polCtrl then
		g.ctrl, g.contract, g.polCtrl = false, false, nil
	end
	p.r, p.tax = -1, nil
	p.cd = os.time() + Off.C.loseCd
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
		if math.random() < ch then
			p.r, p.c, p.since = r, n, now
			p.appr = math.max(r > 1 and p.appr or 0, Off.C.apprStart)
			return true, ("You won! You are now %s of %s"):format(O.n, n)
		end
		if p.r < 1 then
			p.cd = now + Off.C.loseCd
		else
			p.appr = math.max(0, p.appr - 5)
		end
		return false, ("You lost the race for %s of %s (%d%% chance)"):format(O.n, n, math.floor(ch * 100 + 0.5))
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

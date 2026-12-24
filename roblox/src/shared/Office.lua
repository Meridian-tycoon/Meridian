-- Player offices and the military base (web GOVCFG, pol, polCost, polChance, polRun, polPR, polResign, polFall, polSetTax, polHour,
-- polIncome salary + influence share, polAnnex/bid*, polLoyal, polRelease, presSwitch; MBACFG, mbase, mbaCost, mbaTime, buildings). Seats of other players (cabCheck/cabWeak) come from Shared/Cabinet.lua through Off.SeatHook.
-- Election campaigns for the next office (web ELCFG, elCamp, elCost, elBonus, elDebateChance, elAct): ads, rallies and debates build
-- support 0-100 in that country, worth up to +35% win chance in Off.Chance; support is spent when the race is run.
-- s.pol = {r (-1 none, 1..3), c, appr, since, cd, tax, taxCd, camp = {c, r, sup, ad, ra, db, rcd, dcd}};
-- s.mbase = {cty, lat, lon, km, near, sz, cap, pl, b = {[k] = {lv, to}}, at}. The base is sited from a list of candidate plots around
-- each city of your country (Off.Sites, instead of the web map pick in mbaPlace): land size and plot cap come from the distance to the
-- nearest city (web MBACFG.sz, mbaNear), plots are cleared one at a time (web mbaPlot, mbaPlotC). Barracks / Airfield / Patriot effects
-- are read in Army.lua (Off.BLv); Radar stays stored (Roblox strikes have no flight time). Wave 15: the globe pick (web mbaPlace: x = {lat, lon},
-- GlobeFx.Pick on the client) next to the candidate list. Not ported: the web's country outline map (mbaMap card).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local Off = {}
Off.O = {
	{ n = "Councillor", nw = 1e6, cost = 25e3, win = 0.6, pay = 150 },
	{ n = "Minister", nw = 15e6, cost = 250e3, win = 0.45, pay = 1200 },
	{ n = "👑 Leader", nw = 75e6, cost = 1.5e6, win = 0.35, pay = 6000 },
}
Off.C = { apprStart = 60, apprDrift = -0.2, apprNoise = 2, apprOut = 15, prCost = 0.04, prGain = 10, taxCd = 3600, taxAppr = { [0] = 3, 1, 0, -3, -6 }, ctrlWin = 0.15, loseCd = 3 * 3600, apprJail = -3, loyDrift = -0.4, loyLowAppr = -1.5, loyLose = 12,
	-- web GOVCFG takeover elections (polAnnex / bid*), aid (polLoyal), influence income (share); day cooldowns in real hours
	annexCd = 2 * 3600, annexWin = 0.5, annexStepWin = -0.04, annexFailAppr = -8, annexAppr = 4, bidAppr = 95, bidFund = 10, share = 3000, loyStart = 60, loyCost = 0.015, loyGain = 15 }
-- web ELCFG.land / landWin (7186): 80+ campaign support is a landslide
Off.LAND, Off.LANDWIN = 80, 0.85
local function jailed(s)
	return s.jail ~= nil and (tonumber(s.jail["until"]) or 0) > os.time()
end
Off.MB = {
	fee = 500e6, lvMax = 10, lvG = 1.6,
	order = { "bar", "air", "sil", "rad", "pat", "dep", "lab" },
	b = {
		bar = { n = "Barracks", i = "🪖", c = 400e6, h = 2, fx = "+%d%% army strength, −%d%% army upkeep", k = 3, k2 = 2 },
		air = { n = "Airfield & Hangar", i = "✈", c = 900e6, h = 4, fx = "−%d%% weapon production time", k = 4 },
		sil = { n = "Missile Silo", i = "🚀", c = 1.2e9, h = 6, fx = "%d missile bays (stored)", k = 2 },
		rad = { n = "Radar", i = "📡", c = 600e6, h = 3, fx = "+%ds warning on incoming strikes (stored)", k = 3 },
		pat = { n = "Patriot Site", i = "🛡", c = 1.5e9, h = 5, fx = "+%d%% Patriot intercept at home", k = 3 },
		dep = { n = "Depot", i = "⛽", c = 300e6, h = 2, fx = "%d fuel & ammo stock (stored)", k = 500 },
		lab = { n = "Research Lab", i = "🔬", c = 2e9, h = 8, fx = "%d research points a day", k = 1 },
	},
	cap = 8, -- old Roblox saves (before plots) keep this cap
	-- web MBACFG minKm/maxKm/plot/sz: nearest-city distance (km) -> land size, plot cap
	minKm = 40, maxKm = 600,
	plot = { c = 150e6, g = 1.35 },
	sz = { { 80, "Small", 4 }, { 150, "Medium", 8 }, { 250, "Large", 14 }, { 1e9, "Vast", 20 } },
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
	if jailed(s) then
		return false, "You can't campaign from prison"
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
	local v = Off.O[p.r].pay * G().SCALE[p.c]
	-- web polIncome: every bought country pays a Leader's salary (TKCFG takeover, Shared/Commons.lua)
	for n in pairs(type(p.own) == "table" and p.own or {}) do
		v += Off.O[#Off.O].pay * (G().SCALE[n] or 0)
	end
	-- web polIncome: GOVCFG.share per unit of size of every country in your sphere of influence
	for n in pairs(type(p.ctrl) == "table" and p.ctrl or {}) do
		v += Off.C.share * (G().SCALE[n] or 0)
	end
	return v
end
-- web polPRq: gain ×(1 + presFx pr) and cost ×(1 − presFx cost) with presidential office tools (pass s)
local function fx(s, k)
	if not s then
		return 0
	end
	local ok, v = pcall(function()
		return require(Shared:WaitForChild("Pres")).Fx(s, k)
	end)
	return ok and tonumber(v) or 0
end
Off.Fx = fx
function Off.PRq(p, s)
	local gb = math.max(0, math.min(Off.C.prGain, 95 - p.appr))
	local g = math.max(0, math.min(95 - p.appr, gb * (1 + fx(s, "pr"))))
	return g, math.floor(Off.Cost(p.r, p.c) * Off.C.prCost * gb / Off.C.prGain * (1 - fx(s, "cost")) + 0.5)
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
	Off.BaseTick(s, log) -- web mbaTick runs every tick: a build finishes even out of office
	-- web polHour 7418: controlled countries lose loyalty every hour (faster out of office or under 35% approval) and may break away
	if p and type(p.ctrl) == "table" then
		for n, c in pairs(p.ctrl) do
			if type(c) == "table" and tonumber(c.loy) then
				c.loy = math.clamp(c.loy + Off.C.loyDrift * (1 - fx(s, "loy")) + ((not Off.Leader(s) or (p.appr or 0) < 35) and Off.C.loyLowAppr or 0), 0, 100)
				if c.loy < Off.C.loyLose and math.random() < 0.25 then
					p.ctrl[n] = nil
					table.insert(log, ("Politics: %s broke away from your influence"):format(n))
				end
			end
		end
	end
	if not p or p.r < 1 then
		return
	end
	s.cash += Off.Pay(s)
	-- web polHour 7414: apprJail −3 an hour in prison; approval decay ×(1 − presFx drift)
	p.appr = math.clamp(p.appr + Off.C.apprDrift * (1 - fx(s, "drift")) + (math.random() - 0.5) * Off.C.apprNoise + (jailed(s) and Off.C.apprJail or 0), 0, 95)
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
		if not g.ctrl and G().CanLead(s) then -- web polHour 7417: not before the exposure cooldown (exCd)
			g.ctrl, g.polCtrl = true, true
			table.insert(log, "Politics: as Leader you now run the government of " .. p.c)
		end
		if p.tax ~= nil then
			g.laws.tax = p.tax
		end
	end
end

-- Takeover elections (web bidLaw, bidStage, bidCost, bidChance, bidFree, bidWhy, polAnnex) --------------------------------------
local function nCtrl(p)
	local k = 0
	for _ in pairs(type(p.ctrl) == "table" and p.ctrl or {}) do
		k += 1
	end
	return k
end
function Off.BidLaw(s, n)
	for _, x in ipairs(s.shops or {}) do
		local c = Data.Cities[x.city]
		if x.k == "lawfirm" and c and c.country == n then
			return true
		end
	end
	return false
end
function Off.BidStage(s, n)
	local b = s.pol and s.pol.bid
	return type(b) == "table" and b.c == n and math.clamp(tonumber(b.r) or 0, 0, #Off.O - 1) or 0
end
function Off.BidCost(s, n, dev)
	if dev or s.devp then
		return 0
	end
	return math.floor(Off.Cost(Off.BidStage(s, n) + 1, n) * Off.C.bidFund * (1 - fx(s, "cost")) + 0.5)
end
function Off.BidChance(s, n, dev)
	if dev or s.devp then
		return 1
	end
	local p = Off.P(s)
	local O = Off.O[Off.BidStage(s, n) + 1]
	return math.clamp(O.win + 0.2 + Off.C.annexStepWin * nCtrl(p) + (p.appr - 50) / 200, 0.1, 0.85)
end
function Off.BidWhy(s, n, dev)
	if dev or s.devp then
		return nil
	end
	local p = Off.P(s)
	if p.appr < Off.C.bidAppr then
		return ("Needs %d%% approval (you have %d%%)"):format(Off.C.bidAppr, math.floor(p.appr + 0.5))
	end
	local St = require(Shared:WaitForChild("Staff"))
	if not (St.Has(s, "camp") and St.Has(s, "mkt")) then
		return "Hire Campaign and Marketing heads in your HQ office"
	end
	if not Off.BidLaw(s, n) then
		return "Own a law firm in " .. n
	end
	local c = Off.BidCost(s, n, dev)
	if s.cash < c then
		return "Campaign funding is " .. money(c)
	end
	return nil
end
-- web polAnnex: run that country's elections in order; winning the Leader race puts it in your sphere of influence
function Off.Annex(s, n, now, dev)
	local p = Off.P(s)
	p.ctrl = type(p.ctrl) == "table" and p.ctrl or {}
	if not Off.Leader(s) then
		return false, "Only a Leader can take over other countries"
	end
	if type(n) ~= "string" or not G().SCALE[n] or n == p.c or p.ctrl[n] then
		return false, "Pick another country"
	end
	if not (dev or s.devp) and now < (tonumber(p.acd) or 0) then
		return false, ("Campaign cooldown: %d min"):format(math.ceil((p.acd - now) / 60))
	end
	local why = Off.BidWhy(s, n, dev)
	if why then
		return false, why
	end
	if type(p.bid) ~= "table" or p.bid.c ~= n then
		p.bid = { c = n, r = 0 }
	end
	local r = Off.BidStage(s, n)
	local O, cost, ch = Off.O[r + 1], Off.BidCost(s, n, dev), Off.BidChance(s, n, dev)
	s.cash -= cost
	if math.random() < ch then
		if r < #Off.O - 1 then
			p.bid.r = r + 1
			return true, ("You won the %s race in %s. Next: %s"):format(O.n, n, Off.O[r + 2].n)
		end
		p.bid = nil
		p.ctrl[n] = { since = now, loy = Off.C.loyStart }
		p.appr = math.min(95, p.appr + Off.C.annexAppr)
		return true, ("You won the Leader election in %s: it joined your sphere of influence"):format(n)
	end
	p.acd = (dev or s.devp) and 0 or now + Off.C.annexCd * (1 - fx(s, "cd"))
	if not s.devp then
		p.appr = math.max(0, p.appr + Off.C.annexFailAppr)
	end
	return false, ("You lost the %s race in %s (%d%% chance)"):format(O.n, n, math.floor(ch * 100 + 0.5))
end
-- web presSwitch (pcd-cty): govern an owned country from the presidential desk; the old one stays yours, each keeps its own army
function Off.Govern(s, n, now)
	local p = Off.P(s)
	local own = type(p.own) == "table" and p.own or {}
	if not Off.Leader(s) or not p.c or n == p.c or type(own[n]) ~= "table" then
		return false, "Pick a country you own"
	end
	if own[n].hold then
		return false, ("Cancel the sale offer for %s first"):format(n)
	end
	local old, o = p.c, own[n]
	own[n] = nil
	own[old] = { since = now, buy = 0, mil = p.mil or {} }
	p.mil = type(o.mil) == "table" and o.mil or nil
	p.c = n
	p.own = own
	return true, ("👑 Now governing %s from the presidential office. %s stays yours"):format(n, old)
end
-- Leader panel (Cabinet app): sphere of influence, takeover elections, owned countries
function Off.UI(body, kit, nx)
	local s, T = kit.state, kit.T
	local p = s.pol or {}
	local A = require(Shared:WaitForChild("Army"))
	kit.section(body, "🌐 Sphere of influence", nx())
	local any = false
	for n, c in pairs(type(p.ctrl) == "table" and p.ctrl or {}) do
		any = true
		local r = kit.row(body, nx())
		kit.text(r, ("%s · loyalty %d%% · +%s/h"):format(n, math.floor((tonumber(c.loy) or 0) + 0.5), money(Off.C.share * (G().SCALE[n] or 0))), 13, T.ink, kit.BOLD, 1)
		local b = kit.buttons(r, 2)
		kit.pill(b, "Aid package " .. money(math.floor(A.AnnexCost(s, n) * Off.C.loyCost + 0.5)), "solid", function()
			kit.act("office", "aid", n)
		end)
		kit.pill(b, "Release", "ghost", function()
			kit.act("office", "release", n)
		end)
	end
	if not any then
		kit.text(body, "No countries in your sphere yet.", 12, T.muted, kit.SANS, nx())
	end
	local now = os.time()
	local cd = (tonumber(p.acd) or 0) > now and not kit.dev
	kit.text(body, ("Take over a country by winning its Councillor, Minister and Leader races in order. Each race needs %d%% approval, Campaign and Marketing heads in your HQ office, a law firm you own there and campaign funding.%s"):format(Off.C.bidAppr, cd and (" Cooldown %d min."):format(math.ceil((p.acd - now) / 60)) or ""), 12, T.muted, kit.SANS, nx())
	local b = type(p.bid) == "table" and p.bid or nil
	local list = {}
	for _, n in ipairs(require(Shared:WaitForChild("War")).COUNTRIES) do
		if n ~= p.c and not (p.ctrl or {})[n] and (not b or b.c == n or Off.BidLaw(s, n) or kit.dev) then
			table.insert(list, n)
		end
	end
	table.sort(list, function(x, y)
		return (b and x == b.c and 0 or 1) .. x < (b and y == b.c and 0 or 1) .. y
	end)
	for i, n in ipairs(list) do
		if i > 12 then
			break
		end
		local st = Off.BidStage(s, n)
		local r = kit.row(body, nx())
		kit.text(r, ("%s · next race: %s · %d%% · %s"):format(n, Off.O[st + 1].n, math.floor(Off.BidChance(s, n, kit.dev) * 100 + 0.5), money(Off.BidCost(s, n, kit.dev))), 13, T.ink, kit.SANS, 1)
		local why = Off.BidWhy(s, n, kit.dev)
		if why then
			kit.text(r, why, 12, T.muted, kit.SANS, 2)
		end
		kit.pill(kit.buttons(r, 3), "Run", why and "ghost" or "solid", function()
			kit.act("office", "annex", n)
		end)
	end
	local own = type(p.own) == "table" and p.own or {}
	if next(own) then
		kit.section(body, "👑 Govern from the presidential desk", nx())
		kit.text(body, "You govern " .. tostring(p.c) .. ". Switch to another country you own; each keeps its own army.", 12, T.muted, kit.SANS, nx())
		local gb = kit.buttons(body, nx())
		for n in pairs(own) do
			kit.pill(gb, n, "ghost", function()
				kit.act("office", "govern", n)
			end)
		end
	end
end

-- Military base ------------------------------------------------------------------
function Off.BCost(k, lv)
	return math.floor(Off.MB.b[k].c * Off.MB.lvG ^ lv + 0.5)
end
function Off.BTime(k, lv)
	return math.floor(Off.MB.b[k].h * (1 + 0.5 * lv) * 3600)
end
-- web mbaLv: level of a finished building, only while you hold office in the base's country (whole number 0..10)
function Off.BLv(s, k)
	local m, p = s and s.mbase, s and s.pol
	if not (type(m) == "table" and type(m.b) == "table" and type(m.b[k]) == "table" and type(p) == "table" and (tonumber(p.r) or -1) >= 1 and p.c == m.cty) then
		return 0
	end
	local v = math.floor(tonumber(m.b[k].lv) or 0)
	if v ~= v then
		return 0
	end
	return math.clamp(v, 0, Off.MB.lvMax)
end
-- web mbaSz / mbaPlotC / mbaUsed
function Off.Sz(km)
	for _, z in ipairs(Off.MB.sz) do
		if km < z[1] then
			return z
		end
	end
	return Off.MB.sz[#Off.MB.sz]
end
function Off.Used(m)
	local n = 0
	for k in pairs(type(m) == "table" and type(m.b) == "table" and m.b or {}) do
		if Off.MB.b[k] then
			n += 1
		end
	end
	return n
end
-- old saves (fixed 8 free plots, no plot count): all 8 plots count as cleared
function Off.MBase(s)
	local m = s.mbase
	if type(m) ~= "table" then
		return nil
	end
	m.b = type(m.b) == "table" and m.b or {}
	if type(m.cap) ~= "number" then
		m.cap, m.sz = Off.MB.cap, m.sz or "Medium"
		m.pl = m.cap -- old bases paid for 8 free plots: all of them count as cleared, no new paid gate
	end
	local pl = math.floor(tonumber(m.pl) or 0)
	m.pl = pl == pl and math.clamp(pl, 0, m.cap) or 0
	return m
end
function Off.PlotCost(m)
	return math.floor(Off.MB.plot.c * Off.MB.plot.g ^ (tonumber(m and m.pl) or 0) + 0.5)
end
-- web distKm / mbaNear (nearest city of any country)
local function distKm(la1, lo1, la2, lo2)
	local r = math.pi / 180
	local h = math.sin((la2 - la1) * r / 2) ^ 2 + math.cos(la1 * r) * math.cos(la2 * r) * math.sin((lo2 - lo1) * r / 2) ^ 2
	return 12742 * math.asin(math.min(1, math.sqrt(h)))
end
function Off.Near(lat, lon)
	local best, d = nil, 1e9
	for i, c in ipairs(Data.Cities) do
		local x = distKm(c.lat, c.lon, lat, lon)
		if x < d then
			best, d = i, x
		end
	end
	return best, d
end
-- point on land inside a country (web wtLand), from the exported country outlines
local function inRing(r, x, y)
	local inside, n = false, #r // 2
	local j = n
	for i = 1, n do
		local xi, yi, xj, yj = r[2 * i - 1], r[2 * i], r[2 * j - 1], r[2 * j]
		if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then
			inside = not inside
		end
		j = i
	end
	return inside
end
function Off.InLand(cty, lat, lon)
	local ok, Bd = pcall(require, Shared:WaitForChild("Borders"))
	local rings = ok and type(Bd) == "table" and Bd[cty] or nil
	if not rings then
		-- no outline: accept only spots whose nearest city is in that country
		local ci = Off.Near(lat, lon)
		return ci ~= nil and Data.Cities[ci].country == cty
	end
	for _, r in ipairs(rings) do
		if inRing(r, lon, lat) then
			return true
		end
	end
	return false
end
-- candidate plots: around each city of the country, 8 bearings x a few distances; for each land size the first spot that lies in
-- the country, is at least minKm from every city and at most maxKm. Same list on client and server (the server never takes a km).
Off.SITE_KM = { 45, 60, 90, 120, 160, 200, 260, 330, 420, 520 }
local siteCache = {}
function Off.Sites(cty)
	if siteCache[cty] then
		return siteCache[cty]
	end
	local out, r = {}, math.pi / 180
	for ci, c in ipairs(Data.Cities) do
		if c.country == cty then
			local got = {}
			for _, dk in ipairs(Off.SITE_KM) do
				for b = 0, 7 do
					local th, dl, p1, l1 = b * math.pi / 4, dk / 6371, c.lat * r, c.lon * r
					local p2 = math.asin(math.sin(p1) * math.cos(dl) + math.cos(p1) * math.sin(dl) * math.cos(th))
					local l2 = l1 + math.atan2(math.sin(th) * math.sin(dl) * math.cos(p1), math.cos(dl) - math.sin(p1) * math.sin(p2))
					local lat, lon = p2 / r, ((l2 / r + 540) % 360) - 180
					local near, km = Off.Near(lat, lon)
					if km >= Off.MB.minKm and km <= Off.MB.maxKm then
						local z = Off.Sz(km)
						if not got[z[2]] and Off.InLand(cty, lat, lon) then
							got[z[2]] = { ci = ci, lat = math.floor(lat * 1000 + 0.5) / 1000, lon = math.floor(lon * 1000 + 0.5) / 1000, km = math.floor(km + 0.5), near = near, sz = z[2], cap = z[3] }
						end
					end
				end
			end
			for _, z in ipairs(Off.MB.sz) do
				if got[z[2]] then
					got[z[2]].id = ("%d|%s"):format(ci, z[2])
					table.insert(out, got[z[2]])
				end
			end
		end
	end
	siteCache[cty] = out
	return out
end
function Off.Site(cty, id)
	if type(id) ~= "string" then
		return nil
	end
	for _, x in ipairs(Off.Sites(cty)) do
		if x.id == id then
			return x
		end
	end
	return nil
end
function Off.BaseTick(s, log)
	local m = Off.MBase(s)
	if not m then
		return
	end
	local now = os.time()
	for k, b in pairs(type(m.b) == "table" and m.b or {}) do
		-- skip unknown building kinds or corrupt (non-table) entries instead of crashing the tick
		if type(b) == "table" and Off.MB.b[k] and tonumber(b.to) and now >= b.to then
			b.lv, b.to = (tonumber(b.lv) or 0) + 1, nil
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
		if jailed(s) then -- web polRun 7220
			return false, "You can't campaign from prison"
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
		-- web cabFull / cabWeak: a full office (other players' seats, Shared/Cabinet.lua) means challenging its weakest holder
		local foe = Off.SeatHook and Off.SeatHook(s, n, r, isDev)
		if type(foe) == "string" then
			return false, foe
		end
		-- web polRun 7229: campaign support is spent on the race (cleared on a win, zeroed on a loss);
		-- a landslide (support >= ELCFG.land) wins at least landWin and a loss keeps half the support with no cooldown
		local camp = type(p.camp) == "table" and p.camp.c == n and p.camp.r == r and p.camp or nil
		local land = camp ~= nil and (tonumber(camp.sup) or 0) >= Off.LAND
		local ch = isDev and 1 or (land and math.max(Off.LANDWIN, Off.Chance(s, r, n, nw)) or Off.Chance(s, r, n, nw))
		s.cash -= cost
		if math.random() < ch then
			p.camp = nil
			p.r, p.c, p.since = r, n, now
			p.appr = math.max(r > 1 and p.appr or 0, Off.C.apprStart)
			pcall(function() require(Shared:WaitForChild("Pulse")).Ann(s, n, r == #Off.O and "elect" or "office", r < #Off.O and O.n or nil, now) end) -- web govAnn
			return true, (type(foe) == "table" and ("You beat %s for a %s seat. "):format(tostring(foe.n), O.n) or "") .. ("You won! You are now %s of %s"):format(O.n, n)
		end
		if land then
			camp.sup = math.floor(camp.sup / 2 + 0.5)
		else
			p.cd = now + Off.C.loseCd
			if camp then
				camp.sup = 0
			end
		end
		if p.r >= 1 then
			p.appr = math.max(0, p.appr - 5)
		end
		return false, ("You lost the race for %s of %s (%d%% chance)"):format(O.n, n, math.floor(ch * 100 + 0.5))
	elseif a == "camp" then
		return Off.Campaign(s, x, nw, now)
	elseif a == "annex" then
		return Off.Annex(s, x, now, isDev)
	elseif a == "aid" or a == "release" then
		local c = type(p.ctrl) == "table" and p.ctrl[x]
		if not c then
			return false, "Not in your sphere of influence"
		end
		if a == "release" then
			p.ctrl[x] = nil
			return true, "You released " .. x
		end
		-- web polLoyal
		local v = math.floor(require(Shared:WaitForChild("Army")).AnnexCost(s, x) * Off.C.loyCost + 0.5)
		if math.floor((tonumber(c.loy) or 0) + 0.5) >= 100 then
			c.loy = 100
			return false, "Loyalty is maxed"
		end
		if s.cash < v then
			return false, "Aid package costs " .. money(v)
		end
		s.cash -= v
		c.loy = math.min(100, (tonumber(c.loy) or 0) + Off.C.loyGain)
		return true, ("%s loyalty +%d"):format(x, Off.C.loyGain)
	elseif a == "govern" then
		return Off.Govern(s, x, now)
	elseif a == "pr" then
		if p.r < 1 then
			return false, "You hold no office"
		end
		if p.appr >= 95 then
			return false, "Approval is already maxed"
		end
		local g, c = Off.PRq(p, s)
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
		p.taxCd = isDev and 0 or now + Off.C.taxCd * (1 - fx(s, "cd"))
		p.appr = math.clamp(p.appr + Off.C.taxAppr[t], 0, 95)
		return true, ("%s corporate tax set to %s"):format(p.c, Gov.LAWS.tax.v[t + 1])
	elseif a == "mbase" then
		if not Off.Leader(s) then
			return false, "Only a Leader can build a military base"
		end
		if s.mbase then
			return false, "You already have a base"
		end
		local st = Off.Site(p.c, x)
		if type(x) == "table" then -- web mbaPlace(lon, lat): a spot picked on the globe {lat, lon}
			st = nil
			local lat, lon = tonumber(x.lat), tonumber(x.lon)
			if not (lat and lon and lat == lat and lon == lon and math.abs(lat) <= 90 and math.abs(lon) <= 180) then
				return false, "Pick a spot on the map"
			end
			if not Off.InLand(p.c, lat, lon) then
				local okR, Rg = pcall(require, Shared:WaitForChild("Rigs"))
				return false, (okR and Rg.IsSea(lat, lon)) and "That's open sea: pick a spot on land" or ("That land is not in " .. tostring(p.c))
			end
			local near, km = Off.Near(lat, lon)
			if km < Off.MB.minKm then
				return false, ("Too close to %s (%d km): bases need %d km of open land"):format(Data.Cities[near].name, math.floor(km + 0.5), Off.MB.minKm)
			end
			local z = Off.Sz(km)
			st = { lat = math.floor(lat * 1000 + 0.5) / 1000, lon = math.floor(lon * 1000 + 0.5) / 1000, km = math.floor(km + 0.5), near = near, sz = z[2], cap = z[3] }
		end
		if not st then
			return false, "Pick a site in " .. tostring(p.c)
		end
		if s.cash < Off.MB.fee then
			return false, "Siting a base costs " .. money(Off.MB.fee)
		end
		s.cash -= Off.MB.fee
		s.mbase = { cty = p.c, lat = st.lat, lon = st.lon, km = st.km, near = st.near, sz = st.sz, cap = st.cap, pl = 0, b = {}, at = now }
		return true, ("🏰 Command Post established %d km from %s · %s land, %d plots"):format(st.km, Data.Cities[st.near].name, st.sz, st.cap)
	elseif a == "mplot" then
		-- web mbaPlot: clear the next plot, price 150M x 1.35^plots cleared, up to the land's cap
		local m = Off.MBase(s)
		if not m or not Off.Leader(s) then
			return false, "Only a Leader can fund the base"
		end
		if m.pl >= m.cap then
			return false, ("%s land: all %d plots are cleared. The land can't take more"):format(m.sz, m.cap)
		end
		local c = Off.PlotCost(m)
		if s.cash < c then
			return false, "The next plot costs " .. money(c)
		end
		s.cash -= c
		m.pl += 1
		return true, ("🚧 Plot %d/%d cleared"):format(m.pl, m.cap)
	elseif a == "mbuild" then
		local m, B = Off.MBase(s), Off.MB.b[x]
		if not (m and B) then
			return false, "No base"
		end
		if not Off.Leader(s) or p.c ~= m.cty then
			return false, "Only the Leader of " .. m.cty .. " can build here"
		end
		local cur = m.b[x]
		if not cur and Off.Used(m) >= m.pl then
			return false, "Clear a free plot first"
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
-- web bigMove (7152): a big purchase by an office holder becomes a public note ("Minister of X: builds an offshore oil rig ($…)"),
-- kept in s.pol.notes (12, newest first, no repeat of the newest) and written to the story journal (Bazaar.StNews). Only when
-- amt >= max($250k, 3% of net worth) unless always. nw is optional (0 when the caller has no net worth).
function Off.BigMove(s, txt, amt, always, nw)
	local p = type(s) == "table" and s.pol
	local O = p and Off.O[tonumber(p.r) or -1]
	if not (O and type(p.c) == "string") then
		return false
	end
	if not always and not ((tonumber(amt) or 0) >= math.max(250e3, 0.03 * (tonumber(nw) or 0))) then
		return false
	end
	local nm = O.n:gsub("^[^%w]+%s*", "")
	local t = (nm .. " of " .. p.c .. ": " .. tostring(txt)):sub(1, 200)
	p.notes = type(p.notes) == "table" and p.notes or {}
	if p.notes[1] and p.notes[1].t == t then
		return false
	end
	table.insert(p.notes, 1, { t = t, at = os.time() })
	while #p.notes > 12 do
		table.remove(p.notes)
	end
	pcall(function()
		require(Shared:WaitForChild("Bazaar")).StNews(s, {}, t)
	end)
	return true
end
return Off

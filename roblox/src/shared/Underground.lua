-- Underground (web UGJ, GANGS, UG, ugTick, ugDo, ugAct, bribeCost) plus prison (arrest, jailed, bail, criminal record).
-- s.ug = {heat, rep, gang = {n, col, m, own}, cd, turf, t, earned}; s.jail = {until, city, reason, bail}; s.rec = {{t, what}}.
-- One web DAYMS is one real hour, so heat cools 50% an hour and sentences are real hours. No cannabis job on Roblox.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Life = require(Shared:WaitForChild("Life"))

local UG = {}
UG.J = {
	{ k = "deal", n = "Move knock-off goods", d = "Fake designer bags out of a car trunk.", p = 60, heat = 4, ok = 0.9, cd = 45, sev = 6, reason = "selling counterfeit goods" },
	{ k = "cards", n = "Run a pop-up stall", d = "Bootleg merch off a folding table, a lookout on the corner.", p = 120, heat = 6, ok = 0.85, cd = 75, sev = 8, reason = "unlicensed street trading", rep = 2 },
	{ k = "scam", n = "Run a phone scam", d = "A call centre in a basement. Easy money, angry victims.", p = 220, heat = 9, ok = 0.75, cd = 120, sev = 14, reason = "fraud", rep = 5 },
	{ k = "fence", n = "Fence stolen electronics", d = "No questions asked.", p = 500, heat = 12, ok = 0.7, cd = 240, sev = 16, reason = "handling stolen goods", rep = 15 },
	{ k = "chop", n = "Strip a stolen car", d = "A back-alley garage sells the parts by morning.", p = 350, heat = 11, ok = 0.72, cd = 180, sev = 18, reason = "vehicle theft", rep = 10 },
	{ k = "extort", n = "Shake down a shop", d = "Collect 'protection' money. Needs a gang.", p = 900, heat = 18, ok = 0.7, cd = 300, sev = 24, reason = "extortion", gang = 1 },
	{ k = "smuggle", n = "Smuggle crates through the docks", d = "Unmarked crates, a friendly night guard. Needs real street rep.", p = 1600, heat = 22, ok = 0.65, cd = 480, sev = 30, reason = "smuggling", rep = 25 },
	{ k = "casino", n = "Run an after-hours lounge", d = "An unlicensed bar behind a laundromat. Needs a gang with 6+ members.", p = 3000, heat = 28, ok = 0.65, cd = 720, sev = 36, reason = "running an unlicensed lounge", gang = 6 },
	{ k = "heist", n = "Pull off a heist", d = "An armoured truck on a quiet road. Needs a gang with 10+ members.", p = 9000, heat = 45, ok = 0.5, cd = 1800, sev = 72, reason = "armed robbery", gang = 10 },
}
UG.BY = {}
for _, j in ipairs(UG.J) do
	UG.BY[j.k] = j
end
UG.GANGS = { { "Los Cuervos", "dc2626" }, { "Iron Saints", "2563eb" }, { "The Velvet", "9333ea" }, { "Northside Kings", "ca8a04" } }
UG.POLMULT = { [0] = 0.6, 1, 1.6 }
UG.POLCATCH = { [0] = 0.35, 0.55, 0.8 }
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function police(s, c)
	local ok, Gov = pcall(require, Shared:WaitForChild("Gov"))
	return ok and Gov.Law(s, c, "police") or 1
end

function UG.S(s)
	s.ug = s.ug or { heat = 0, rep = 0, cd = {}, turf = {}, t = os.time(), earned = 0 }
	return s.ug
end
-- web ugCity (6514): the city you stand in (s.loc), else home / job city for saves that never travelled
function UG.City(s)
	local ci = (s.loc and tonumber(s.loc.city)) or (s.home and s.home.city) or (s.job and s.job.city) or 1
	return Data.Cities[ci] or Data.Cities[1], ci
end
function UG.Jailed(s)
	return s.jail ~= nil and s.jail["until"] > os.time()
end
local function ownsLawFirm(s)
	for _, x in ipairs(s.shops or {}) do
		if x.k == "lawfirm" then
			return true
		end
	end
	return false
end
-- web lawRisk (6176): any law firm ×0.2, Legal head −25% a level (floor 0.1); lawBribe (6178): a law firm halves bail and lawyer fees
function UG.LawRisk(s)
	local k = 1
	local St = require(Shared:WaitForChild("Staff"))
	if St.Has(s, "law") then
		k = math.max(0.1, 1 - 0.25 * St.P(s, "law"))
	end
	return (ownsLawFirm(s) and 0.2 or 1) * k
end
function UG.LawBribe(s)
	return ownsLawFirm(s) and 0.5 or 1
end
-- web polImmune while in office (GOV_IMMUNE): the dev account is never arrested while holding an office
function UG.Immune(s, dev)
	return (dev == true or s.devp == true) and s.pol ~= nil and (s.pol.r or -1) >= 0
end
-- web arrest(reason, sev, c, quiet, pre) 6179: police catch roll (× lawRisk unless `pre`, the caller already rolled its own risk),
-- then a sentence in real hours and a bail price; an arrest cancels a trip
function UG.Arrest(s, reason, sev, c, pre, dev)
	if UG.Immune(s, dev) then
		return false
	end
	local pol = police(s, c)
	if math.random() > UG.POLCATCH[pol] * (pre and 1 or UG.LawRisk(s)) then
		return false
	end
	local h = sev * UG.POLMULT[pol] * (ownsLawFirm(s) and 0.5 or 1)
	if UG.Jailed(s) then
		h += (s.jail["until"] - os.time()) / 3600
	end
	local inc = 0
	pcall(function()
		inc = math.max(0, Life.Income(s))
	end)
	local bail = math.floor(math.max(2500, inc * h * 0.6, sev * 1500) * Life.PRICE[c.size or 3] + 0.5)
	s.jail = { ["until"] = os.time() + math.floor(h * 3600), city = c.name, reason = reason, bail = bail, lawyer = 0 }
	s.trip = nil
	s.rec = s.rec or {}
	table.insert(s.rec, { t = os.time(), what = reason })
	-- web logCrime ("Justice:" log lines) 6183-6184
	s.log = type(s.log) == "table" and s.log or {}
	local function crime(m)
		table.insert(s.log, 1, "Justice: " .. m)
		while #s.log > 3 do
			table.remove(s.log)
		end
	end
	if s.job and h > 24 then
		s.job = nil
		crime("You lost your job while in prison")
	end
	crime(("Arrested in %s for %s. Sentence: %d h"):format(c.name, reason, math.floor(h + 0.5)))
	return true, h
end
-- one 5-second step: heat cools, turf pays and draws rival attacks
function UG.Tick(s, log)
	local u = s.ug
	if not u then
		return
	end
	if u.pend then -- lines from a catch-up step run inside UG.Act
		for _, l in ipairs(u.pend) do
			table.insert(log, l)
		end
		u.pend = nil
	end
	local now = os.time()
	local h = (now - (u.t or now)) / 3600
	u.t = now
	u.heat = math.max(0, u.heat - h * 50)
	if s.jail and s.jail["until"] <= now then
		s.jail = nil
		table.insert(log, "Prison: you served your time and walked out")
	end
	if u.gang and u.gang.own then
		local inc, n = 0, 0
		for id, lv in pairs(u.turf) do
			local c = Data.Cities[tonumber(id)]
			if c then
				inc += 40 * c.size * Life.COL(c) * lv
				n += 1
			end
		end
		local v = inc * h
		s.cash += v
		u.earned += v
		u.heat = math.min(100, u.heat + h * n * 0.8)
		if n > 0 and math.random() < h * 0.08 then
			local ids = {}
			for id in pairs(u.turf) do
				table.insert(ids, id)
			end
			local id = ids[math.random(#ids)]
			local enemy = UG.GANGS[math.random(#UG.GANGS)][1]
			local cn = Data.Cities[tonumber(id)].name
			if math.random() < u.gang.m / (u.gang.m + 8) then
				u.rep += 3
				table.insert(log, ("Underground: your crew fought off %s in %s"):format(enemy, cn))
			else
				u.turf[id] = nil
				u.gang.m = math.max(1, u.gang.m - 2)
				table.insert(log, ("Underground: %s took your turf in %s"):format(enemy, cn))
			end
		end
	end
end
function UG.Cover(u)
	local g = u.gang
	if not g then
		return 0, 1
	end
	local m = g.m or 1
	return math.min(0.15, 0.08 + m * 0.005), math.max(0.6, 0.77 - m * 0.005)
end
function UG.Ok(u, j)
	local ok = UG.Cover(u)
	return math.min(0.95, j.ok + ok)
end
function UG.Heat(u, j)
	local _, ht = UG.Cover(u)
	return j.heat * ht
end
function UG.Pay(s, j)
	local u, c = UG.S(s), UG.City(s)
	return math.floor(j.p * Life.COL(c) * (1 + u.rep * 0.01) * ((u.gang and j.gang) and 1 + u.gang.m * 0.03 or 1) + 0.5)
end
function UG.Bribe(s)
	local c = UG.City(s)
	return math.floor(800 * Life.COL(c) * (1 + UG.S(s).heat / 20) + 0.5)
end
-- web ugHeatTxt (6531): heat cools 50 an hour; time to clear and to drop under the next risk band
function UG.HeatTxt(u, now)
	local function t(d)
		local sec = math.ceil(math.max(0, d) / 50 * 3600)
		local m = sec // 60
		return (m >= 60 and (m // 60) .. "h " or "") .. (m % 60) .. "m " .. ("%02d"):format(sec % 60) .. "s"
	end
	local h = math.max(0, (u.heat or 0) - ((now or os.time()) - (u.t or now or os.time())) / 3600 * 50)
	if h < 0.5 then
		return "Heat 0% · all clear", h
	end
	local x = ("Heat %d%% · clear in %s"):format(math.floor(h + 0.5), t(h))
	if h > 66 then
		x ..= " · high arrest risk drops in " .. t(h - 66)
	elseif h > 33 then
		x ..= " · arrest risk eases in " .. t(h - 33)
	end
	return x .. " · the higher it is, the likelier an arrest", h
end
-- web every(1000) ugbar/ugheat (6555): the phone's heat line and a heat bar under it tick every second while the screen is open (client)
function UG.Live(lbl, u, cname, T)
	if not (lbl and lbl.Parent) then
		return
	end
	local bg = Instance.new("Frame")
	bg.Size, bg.Position, bg.BackgroundColor3, bg.BorderSizePixel = UDim2.new(1, 0, 0, 3), UDim2.new(0, 0, 1, -3), Color3.fromRGB(31, 41, 55), 0
	local bar = Instance.new("Frame")
	bar.BorderSizePixel, bar.Parent = 0, bg
	local function upd()
		local x, h = UG.HeatTxt(u, os.time())
		lbl.Text = ("%s · street rep %d · %s"):format(cname, u.rep or 0, x)
		lbl.TextColor3 = h > 66 and T.bad or T.ink
		bar.Size = UDim2.new(math.clamp(h / 100, 0, 1), 0, 1, 0)
		bar.BackgroundColor3 = h > 66 and Color3.fromRGB(239, 68, 68) or h > 33 and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(34, 197, 94)
	end
	upd()
	bg.Parent = lbl -- a thin bar along the bottom of the heat line
	task.spawn(function()
		while lbl.Parent and bg.Parent do
			task.wait(1)
			pcall(upd)
		end
	end)
end
-- jail fees after lawBribe: bail, lawyer (40% of bail)
function UG.Fees(s)
	local J, k = s.jail or { bail = 0 }, UG.LawBribe(s)
	return math.floor(J.bail * k + 0.5), math.floor(J.bail * 0.4 * k + 0.5)
end
function UG.RecruitCost(u)
	return math.floor(3000 * 1.12 ^ u.gang.m + 0.5)
end

function UG.Act(s, a, x, isDev)
	local u, c = UG.S(s), UG.City(s)
	-- web ugTick at the start of ugAct (PR #1094): bring heat, turf and jail up to now so the arrest roll uses fresh heat
	local pend = {}
	UG.Tick(s, pend)
	if #pend > 0 then
		u.pend = pend
	end
	local now = os.time()
	if a == "bail" or a == "lawyer" then
		if not UG.Jailed(s) then
			return false, "You're not in prison"
		end
		local bl, lc = UG.Fees(s)
		local J = s.jail
		if a == "bail" then
			if s.cash < bl then
				return false, "Bail is " .. money(bl)
			end
			s.cash -= bl
			s.jail = nil
			return true, "Bail posted. You're free."
		end
		-- web jail "lawyer" (6303): one appeal per sentence, 55% to cut the time left to 40% and halve bail
		if (J.lawyer or 0) ~= 0 then
			return false, "Your lawyer already appealed this sentence"
		end
		if s.cash < lc then
			return false, "A lawyer costs " .. money(lc)
		end
		s.cash -= lc
		J.lawyer = 1
		if math.random() < 0.55 then
			J["until"] = now + math.floor((J["until"] - now) * 0.4)
			J.bail = math.floor(J.bail * 0.5 + 0.5)
			return true, "Your lawyer got the sentence cut"
		end
		return true, "Appeal denied: the sentence stands (the lawyer is paid)"
	end
	if UG.Jailed(s) and not isDev then
		return false, "Not from prison"
	end
	if a == "do" then
		local j = UG.BY[x]
		if not j then
			return false, "Unknown job"
		end
		if not isDev and (u.cd[j.k] or 0) > now then
			return false, "Lie low a little longer"
		end
		if j.rep and u.rep < j.rep then
			return false, ("Needs %d street rep"):format(j.rep)
		end
		if j.gang and (not u.gang or u.gang.m < j.gang) then
			return false, j.gang > 1 and ("Needs a gang with %d+ members"):format(j.gang) or "Join or start a gang first"
		end
		u.cd[j.k] = isDev and 0 or now + j.cd
		local pol = ({ [0] = 0.7, 1, 1.4 })[police(s, c)]
		local caught = math.random() < (u.heat / 100) * 0.5 * pol
		if caught or math.random() > UG.Ok(u, j) then
			u.heat = math.min(100, u.heat + UG.Heat(u, j) * 1.5)
			local got, h = UG.Arrest(s, j.reason, j.sev, c, nil, isDev)
			if got then
				u.rep = math.max(0, u.rep - 3)
				return false, ("Arrested for %s: %d h in prison (bail %s)"):format(j.reason, math.floor(h + 0.5), money((UG.Fees(s))))
			end
			return false, "It went wrong. You got away, barely."
		end
		local v = UG.Pay(s, j)
		s.cash += v
		u.earned += v
		u.heat = math.min(100, u.heat + UG.Heat(u, j))
		u.rep += 1
		return true, ("+%s · heat %d%%"):format(money(v), math.floor(u.heat + 0.5))
	elseif a == "bribe" then
		local p = UG.Bribe(s)
		if s.cash < p or u.heat < 1 then
			return false, "Nothing to bribe for"
		end
		s.cash -= p
		if math.random() < 0.85 then
			u.heat = math.max(0, u.heat - 35)
			return true, "The detective looks the other way"
		end
		local got, h = UG.Arrest(s, "bribing a police officer", 18, c, nil, isDev)
		return false, got and ("The cop was wired! %d h in prison"):format(math.floor(h + 0.5)) or "The cop was wired! You slipped away."
	elseif a == "join" then
		local g = UG.GANGS[tonumber(x) or 0]
		if not g then
			return false, "Unknown gang"
		end
		u.gang = { n = g[1], col = g[2], m = 4, own = false }
		u.rep += 2
		return true, ("You're with %s now"):format(g[1])
	elseif a == "found" then
		if s.cash < 50000 then
			return false, "Need $50,000"
		end
		s.cash -= 50000
		u.gang = { n = "Your crew", col = "0f766e", m = 3, own = true }
		return true, "You started your own gang"
	elseif a == "leave" then
		u.gang = nil
		u.turf = {}
		return true, "You walked away from the gang life"
	elseif a == "recruit" then
		if not (u.gang and u.gang.own) then
			return false, "Start your own gang first"
		end
		local p = UG.RecruitCost(u)
		if s.cash < p then
			return false, "Need " .. money(p)
		end
		s.cash -= p
		u.gang.m += 1
		u.heat = math.min(100, u.heat + 2)
		return true, ("%d members"):format(u.gang.m)
	elseif a == "turf" then
		if not (u.gang and u.gang.own) then
			return false, "Start your own gang first"
		end
		local ci = tonumber(x) or select(2, UG.City(s))
		local tc = Data.Cities[ci]
		if not tc then
			return false, "Unknown city"
		end
		local need = 3 + tc.size * 2
		if u.gang.m < need then
			return false, ("Needs %d members for %s"):format(need, tc.name)
		end
		if math.random() < 0.7 then
			u.turf[tostring(ci)] = (u.turf[tostring(ci)] or 0) + 1
			u.heat = math.min(100, u.heat + 10)
			u.rep += 4
			return true, ("You run %s now"):format(tc.name)
		end
		u.gang.m = math.max(1, u.gang.m - 2)
		u.heat = math.min(100, u.heat + 15)
		return false, "Turf war lost: 2 members down"
	end
	return false, "Unknown action"
end
return UG

-- Mars base and terraforming (web MBCFG, MBK, MBUP, mbShip, mbTick, mbLife, mbEco, mbPay, mbUpgrade, TFCFG, tfFund).
-- Needs the "marsciv" tech and an office. A crew ship (4 orbital launches, 2,000 fuel, $2B) lands after 7 game days (7 real hours);
-- then you build domes, factories and solar arrays. Colonists pay tax every game day (1 real hour), scaled by power.
-- s.mb = {ship={eta,from}, crew={at}, b={{k,lv}}, earned, tf}
local Data = require(script.Parent:WaitForChild("GameData"))
local M = {}
local H = 3600
M.C = { max = 500, refund = 0.5, ship = { cash = 2e9, ln = 4, fuel = 2000, days = 7 }, ls = 2, pop = 50, tax = 1.5e7, sun = 4, lander = 0.1, landerMax = 5, mast = 0.1, mastMax = 3, rover = 2e8, lab = 0.05, labMax = 5, away = 7 }
M.UP = { max = 12, mul = 3, eff = 0.5 }
M.ORDER = { "hab", "oxy", "food", "green", "ice", "solar", "lander", "mast", "rover", "lab" }
M.K = {
	hab = { "Habitat dome", "🫧", 2e11, "Pressurised glass dome where colonists live" },
	lander = { "Lander pad", "🚀", 1.5e11, "+10% colony income each (up to 5)" },
	green = { "Greenhouse dome", "🌱", 3e11, "Feeds 2 habitats" },
	solar = { "Solar array", "🔆", 1e11, "Powers 4 factories, drills, greenhouses, labs or rover garages" },
	ice = { "Ice drill", "🧊", 2.5e11, "Water for 2 habitats" },
	lab = { "Research station", "🔬", 4e11, "Terraforming funding costs 5% less each (up to 25%)" },
	mast = { "Comms mast", "📡", 1.2e11, "+10% colony income each (up to 3)" },
	oxy = { "Oxygen factory", "🫁", 3e11, "Air for 2 habitats" },
	food = { "Food factory", "🥫", 2.5e11, "Feeds 2 habitats" },
	rover = { "Rover garage", "🛞", 1.8e11, "+$200M a day each (needs power)" },
}
M.TF = { goal = 5e14, min = 1e10, ms = { 25, 50, 75, 100 } }
local function money(n)
	n = math.floor(n or 0)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" } }) do
		if math.abs(n) >= u[1] then
			return ("$%.2f%s"):format(n / u[1], u[2])
		end
	end
	return "$" .. n
end
function M.S(s)
	local m = s.mb
	if type(m) ~= "table" then
		m = {}
		s.mb = m
	end
	m.b = m.b or {}
	m.tf = m.tf or 0
	return m
end
function M.W(b)
	return 1 + M.UP.eff * (math.clamp(b.lv or 1, 1, M.UP.max) - 1)
end
function M.UpCost(b)
	local lv = b.lv or 1
	return lv >= M.UP.max and 0 or math.floor(M.K[b.k][3] * M.UP.mul ^ lv)
end
function M.Cnt(s)
	local c, top = {}, {}
	for _, b in ipairs(M.S(s).b) do
		c[b.k] = (c[b.k] or 0) + M.W(b)
		top[b.k] = top[b.k] or {}
		table.insert(top[b.k], M.W(b))
	end
	local function capd(k, n)
		local t = top[k] or {}
		table.sort(t, function(a, b)
			return a > b
		end)
		local v = 0
		for i = 1, math.min(n, #t) do
			v += t[i]
		end
		return v
	end
	c.landerC, c.mastC, c.labC = capd("lander", M.C.landerMax), capd("mast", M.C.mastMax), capd("lab", M.C.labMax)
	return c
end
function M.Life(s)
	local c = M.Cnt(s)
	local hab = c.hab or 0
	local cap = { air = (c.oxy or 0) * M.C.ls, food = ((c.food or 0) + (c.green or 0)) * M.C.ls, water = (c.ice or 0) * M.C.ls }
	local ok = math.min(hab, cap.air, cap.food, cap.water)
	return { hab = hab, cap = cap, ok = ok, pop = ok * M.C.pop }
end
function M.Eco(s)
	local c = M.Cnt(s)
	local L = M.Life(s)
	local need = (c.oxy or 0) + (c.food or 0) + (c.ice or 0) + (c.green or 0) + (c.lab or 0) + (c.rover or 0)
	local pw = (c.solar or 0) * M.C.sun
	local pr = need > 0 and math.min(1, pw / need) or 1
	local bonus = c.landerC * M.C.lander + c.mastC * M.C.mast
	local tax = L.pop * M.C.tax
	local rov = (c.rover or 0) * M.C.rover
	return { pw = pw, need = need, pr = pr, bonus = bonus, tax = tax, rov = rov, day = math.floor((tax * (1 + bonus) + rov) * pr), lab = math.min(0.9, c.labC * M.C.lab) }
end
function M.Pct(s)
	return math.min(100, M.S(s).tf / M.TF.goal * 100)
end
function M.ShipWhy(s, hasMars, gov, inv)
	local m = M.S(s)
	if not hasMars then
		return "Research Mars Civilization first"
	elseif not gov then
		return "Only a player government can send a crew to Mars"
	elseif m.crew then
		return "Your crew is already on Mars"
	elseif m.ship then
		return "Your crew ship is on its way"
	elseif not inv or (inv.launches or 0) < M.C.ship.ln or (inv.fuel or 0) < M.C.ship.fuel then
		return ("That spaceport depot needs %d orbital launches and %d fuel"):format(M.C.ship.ln, M.C.ship.fuel)
	elseif s.cash < M.C.ship.cash then
		return "The crew ship costs " .. money(M.C.ship.cash)
	end
	return nil
end
function M.Act(s, a, x, inv, hasMars, gov, from)
	local m = M.S(s)
	if a == "ship" then
		local why = M.ShipWhy(s, hasMars, gov, inv)
		if why then
			return false, why
		end
		inv.launches -= M.C.ship.ln
		inv.fuel -= M.C.ship.fuel
		s.cash -= M.C.ship.cash
		m.ship = { at = os.time(), eta = os.time() + M.C.ship.days * H, from = from }
		return true, ("👩‍🚀 Crew ship launched to Mars from %s: lands in %d hours"):format(Data.Cities[from] and Data.Cities[from].name or "?", M.C.ship.days)
	end
	if not m.crew then
		return false, "Mars is locked until your crew ship lands there"
	end
	if not gov then
		return false, "Only a player government can build on Mars"
	end
	if a == "build" then
		local K = M.K[x]
		if not K then
			return false, "Pick a building"
		elseif #m.b >= M.C.max then
			return false, "Mars base is full"
		elseif s.cash < K[3] then
			return false, K[1] .. " costs " .. money(K[3])
		end
		s.cash -= K[3]
		table.insert(m.b, { k = x, lv = 1 })
		return true, K[2] .. " " .. K[1] .. " built on Mars"
	elseif a == "up" or a == "demo" then
		local b
		for i = #m.b, 1, -1 do
			if m.b[i].k == x and (not b or (m.b[i].lv or 1) < (b.lv or 1)) then
				b = m.b[i]
			end
		end
		if not b then
			return false, "You have none of those"
		end
		if a == "demo" then
			table.remove(m.b, table.find(m.b, b))
			s.cash += M.K[x][3] * M.C.refund
			return true, ("%s demolished · %s refunded"):format(M.K[x][1], money(M.K[x][3] * M.C.refund))
		end
		local c = M.UpCost(b)
		if c <= 0 then
			return false, "Already at max level"
		elseif s.cash < c then
			return false, ("Level %d needs %s"):format((b.lv or 1) + 1, money(c))
		end
		s.cash -= c
		b.lv = (b.lv or 1) + 1
		return true, ("%s %s upgraded to level %d"):format(M.K[x][2], M.K[x][1], b.lv)
	elseif a == "tf" then
		local amt = tonumber(x) or 0
		if amt < M.TF.min then
			return false, "Minimum funding is " .. money(M.TF.min)
		end
		local pay = math.floor(amt * (1 - M.Eco(s).lab))
		if s.cash < pay then
			return false, "You need " .. money(pay)
		end
		local before = M.Pct(s)
		s.cash -= pay
		m.tf += amt
		local after = M.Pct(s)
		local ms = ""
		for _, v in ipairs(M.TF.ms) do
			if before < v and after >= v then
				ms = (" · Mars reaches %d%% terraformed!"):format(v)
			end
		end
		return true, ("🌍 Funded %s of terraforming (paid %s) · %.2f%%%s"):format(money(amt), money(pay), after, ms)
	end
	return false, "Unknown action"
end
-- every 5 s: land the crew ship, pay colony income
function M.Tick(s, log)
	local m = s.mb
	if type(m) ~= "table" then
		return
	end
	local now = os.time()
	if m.ship and now >= m.ship.eta then
		m.crew = { at = now }
		m.ship = nil
		table.insert(log, "👩‍🚀 Your crew has landed on Mars. Your government can now build on the planet")
	end
	if not m.crew then
		return
	end
	if not m.inT then
		m.inT = now
		return
	end
	local dt = math.min(M.C.away * H, now - m.inT)
	if dt < 60 then
		return
	end
	m.inT = now
	local amt = math.floor(M.Eco(s).day * dt / H)
	if amt > 0 then
		s.cash += amt
		m.earned = (m.earned or 0) + amt
	end
end
-- terraforming milestones cut supply use on Mars (25/50/75/100%)
function M.Ms(s)
	local n, p = 0, M.Pct(s)
	for _, v in ipairs(M.TF.ms) do
		if p >= v then
			n += 1
		end
	end
	return n
end
return M

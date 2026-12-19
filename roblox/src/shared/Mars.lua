-- Mars base and terraforming (web MBCFG, MBK, MBUP, mbShip, mbTick, mbLife, mbEco, mbPay, mbUpgrade, TFCFG, tfFund).
-- Needs the "marsciv" tech and an office. A crew ship (4 orbital launches, 2,000 fuel, $2B) lands after 7 game days (7 real hours);
-- then you build domes, factories and solar arrays. Colonists pay tax every game day (1 real hour), scaled by power.
-- s.mb = {ship={eta,from}, crew={at}, b={{k,lv,at}}, earned, tf}
-- Solar dust (web MBDUST, mbDust, mbDustAvg): a solar array loses up to 25% power over 5 game days; any rover garage keeps it under 20%.
-- Demolish (web mbDemolish): refunds 50% of what the building cost incl. upgrades (mbSpent); the Command Station can never be demolished.
-- AI Mars governments (web MBAICFG, MBAI, mbAiTop, mbAiObs, mbAiTick): s.mbai = {g={{c,at}}, t}, up to 4 top-quartile-GDP countries
-- (never yours), one every 2 game days, each base grows by one building every 2 game days up to 40. Display only: no cash or goods.
-- Up/Demolish take a kind (the lowest-level one of that kind) or a building's index in s.mb.b (web mbUpgrade/mbDemolish by id);
-- a demolish that leaves life support short warns first (M.DemoWarn) and needs a second tap.
-- Globe spots: every building has lng/lat (web mbBuild); build takes "kind@lng,lat" checked by M.Spot (web mbSpot, 2° gap from
-- your and other players' buildings, |lat| <= 80); old saves get spots once (M.Pos / M.AutoSpot). The globe is Shared/MarsGlobe.lua.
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
M.DUST = { loss = 0.25, full = 5, clean = 0.2 } -- web MBDUST 15341
M.AI = { max = 4, every = 2, grow = 2, b0 = 3, bMax = 40 } -- web MBAICFG 16024
M.KS = { "hab", "lander", "green", "solar", "ice", "lab", "mast", "oxy", "food", "rover" } -- web Object.keys(MBK) without "ics"
M.TF = { goal = 5e14, min = 1e10, tiers = { 1e10, 1e11, 1e12, 1e13 }, ms = { 25, 50, 75, 100 } }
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
-- web mbSpent: base cost plus every upgrade paid
function M.Spent(b)
	local base = M.K[b.k][3]
	local t = base
	for l = 1, math.clamp(math.floor(tonumber(b.lv) or 1), 1, M.UP.max) - 1 do
		t += base * M.UP.mul ^ l
	end
	return math.floor(t + 0.5)
end
-- web mbDust: 0..1 dust on a building (only solar arrays use it). Old buildings with no build time stay clean.
function M.Dust(s, b, now)
	local at = b and tonumber(b.at)
	if not at or at <= 0 or at ~= at then
		return 0
	end
	now = now or os.time()
	local t = math.max(0, now - at)
	local rov = false
	for _, x in ipairs(M.S(s).b) do
		if x.k == "rover" then
			rov = true
			break
		end
	end
	return rov and (t % H) / H * M.DUST.clean or math.min(1, t / (M.DUST.full * H))
end
function M.DustAvg(s, now)
	local n, v = 0, 0
	for _, b in ipairs(M.S(s).b) do
		if b.k == "solar" then
			n += 1
			v += M.Dust(s, b, now)
		end
	end
	return n > 0 and v / n or 0
end
function M.Eco(s)
	local c = M.Cnt(s)
	local L = M.Life(s)
	local need = (c.oxy or 0) + (c.food or 0) + (c.ice or 0) + (c.green or 0) + (c.lab or 0) + (c.rover or 0)
	local pw, now = 0, os.time()
	for _, b in ipairs(M.S(s).b) do
		if b.k == "solar" then
			pw += M.C.sun * M.W(b) * (1 - M.DUST.loss * M.Dust(s, b, now))
		end
	end
	pw = math.floor(pw * 10 + 0.5) / 10
	local pr = need > 0 and math.min(1, pw / need) or 1
	local bonus = c.landerC * M.C.lander + c.mastC * M.C.mast
	local tax = L.pop * M.C.tax
	local rov = (c.rover or 0) * M.C.rover
	return { pw = pw, need = need, pr = pr, bonus = bonus, tax = tax, rov = rov, day = math.floor((tax * (1 + bonus) + rov) * pr), lab = math.min(0.9, c.labC * M.C.lab) }
end
-- web tfTot / tfPct: the shared meter (world/terra, M.TFW from Shared/Commons.lua) when online, else this save's own meter
function M.Tot(tf)
	local w = type(M.TFW) == "table" and tonumber(M.TFW.tot) or 0
	return math.max(w, tonumber(tf) or 0)
end
function M.Pct(s)
	return math.min(100, M.Tot(M.S(s).tf) / M.TF.goal * 100)
end
-- web mbLicOk: a company holding a Mars licence from a player government builds without a crew ship or office
function M.LicOk(s)
	local l = type(s.mb) == "table" and s.mb.lic
	return type(l) == "table" and l.st == "ok"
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
-- web mbDemolish warning: which life-support needs (air, food, water) would run short without building b; nil when none
local DW = setmetatable({}, { __mode = "k" }) -- pending demolish confirmations (per save table, never saved)
M.LSN = { air = "Air", food = "Food", water = "Water" } -- web MBLS names
function M.DemoWarn(s, b)
	local m = M.S(s)
	local L0 = M.Life(s)
	local keep, rest = m.b, {}
	for _, x in ipairs(keep) do
		if x ~= b then
			table.insert(rest, x)
		end
	end
	m.b = rest
	local L1 = M.Life(s)
	m.b = keep
	local lost = {}
	for _, k in ipairs({ "air", "food", "water" }) do
		if L1.cap[k] < L1.hab and L1.cap[k] < L0.cap[k] then
			table.insert(lost, string.lower(M.LSN[k]))
		end
	end
	if #lost == 0 then
		return nil
	end
	local pct = L1.hab > 0 and math.floor(L1.ok / L1.hab * 100 + 0.5) or 100 -- web mbLife pct
	return ("⚠ Warning: %s would run short. Habitability drops to %d%% and %d colonists lose their homes."):format(table.concat(lost, " and "), pct, L0.pop - L1.pop)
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
	-- web tfFund 14719: fixed tiers, refused once Mars is fully terraformed; companies fund too (no crew or government needed);
	-- the Research station discount applies to a government only
	if a == "tf" then
		local amt = tonumber(x) or 0
		if not table.find(M.TF.tiers, amt) then
			return false, "Pick a funding tier"
		end
		if M.Pct(s) >= 100 then
			return false, "Mars is fully terraformed"
		end
		if s.cash < amt then
			return false, "Not enough cash: need " .. money(amt)
		end
		local pay = math.floor(amt * (1 - (gov and m.crew and M.Eco(s).lab or 0)) + 0.5)
		local before = M.Pct(s)
		s.cash -= pay
		m.tf += amt
		if M.Queue then
			-- web tfFund online: terra/{id} {c, amt} for the shared meter (governments fund as their country, companies as 🏢 name)
			M.Queue(s, gov and s.pol and s.pol.c or ("🏢 " .. tostring(s.name or s.co or "A company")), amt, os.time())
		end
		local after = M.Pct(s)
		local ms = ""
		for _, v in ipairs(M.TF.ms) do
			if before < v and after >= v then
				ms = (" · Mars reaches %d%% terraformed!"):format(v)
			end
		end
		return true, ("🌍 Funded %s of terraforming (paid %s) · %.2f%%%s"):format(money(amt), money(pay), after, ms)
	end
	if not m.crew then
		return false, "Mars is locked until your crew ship lands there"
	end
	if not gov and not M.LicOk(s) then
		return false, "Only a player government or a licensed company can build on Mars"
	end
	if a == "build" then
		-- web mbBuild(lng, lat): "kind@lng,lat" places at a globe spot (checked with mbSpot); a bare kind takes the next free spot
		local lng, lat
		if type(x) == "string" then
			local k, a1, a2 = x:match("^(%a+)@(-?[%d%.]+),(-?[%d%.]+)$")
			if k then
				x, lng, lat = k, tonumber(a1), tonumber(a2)
				if not (lng and lat and lng == lng and lat == lat and math.abs(lng) <= 180 and math.abs(lat) <= 90) then
					return false, "Pick a spot on the planet"
				end
			end
		end
		local K = M.K[x]
		if not K then
			return false, "Pick a building"
		elseif #m.b >= M.C.max then
			return false, "Mars base is full"
		elseif s.cash < K[3] then
			return false, K[1] .. " costs " .. money(K[3])
		end
		M.Pos(s)
		local others = M.Others and M.Others(s) or {}
		if lng then
			lng, lat = M.R3(lng), M.R3(lat)
			local why = M.Spot(lng, lat, m.b, others)
			if why ~= "" then
				return false, why
			end
		else
			lng, lat = M.AutoSpot(m.b, others, M.Seed(s))
			if not lng then
				return false, "No free spot"
			end
		end
		s.cash -= K[3]
		table.insert(m.b, { k = x, lv = 1, at = os.time(), lng = lng, lat = lat })
		return true, K[2] .. " " .. K[1] .. " built on Mars"
	elseif a == "up" or a == "demo" then
		if x == "ics" then
			return false, "The Command Station can't be demolished"
		end
		local b
		-- "index@at": the client also sends the building's build time, so a stale index (the list shifted after a quick
		-- second tap) can't land on another building
		local want
		if type(x) == "string" then
			local i, t = x:match("^(%d+)@(%d+)$")
			if i then
				x, want = tonumber(i), tonumber(t)
			end
		end
		local id = tonumber(x)
		if id then
			-- web mbUpgrade(id) / mbDemolish(id): a specific building, by its place in the base list
			b = id == math.floor(id) and m.b[id] or nil
			if type(b) == "table" and b.k == "ics" then
				return false, a == "demo" and "The Command Station can't be demolished" or "Upgrade the Command Station from the Galaxy app"
			end
			if type(b) ~= "table" or not M.K[b.k] or (want and want ~= math.floor(tonumber(b.at) or 0)) then
				return false, "That building is gone"
			end
			x = b.k
		else
			for i = #m.b, 1, -1 do
				if m.b[i].k == x and (not b or (m.b[i].lv or 1) < (b.lv or 1)) then
					b = m.b[i]
				end
			end
		end
		if not b then
			return false, "You have none of those"
		end
		if a == "demo" then
			-- web mbDemolish confirm(): warn when life support would run short; a second tap within 15 s demolishes
			local w = M.DemoWarn(s, b)
			if w and not (DW[s] and DW[s].b == b and os.clock() - DW[s].t < 15) then
				DW[s] = { b = b, t = os.clock() }
				return false, w .. " Tap Demolish again to confirm."
			end
			DW[s] = nil
			-- web mbDemolish 15289: refund MBCFG.refund of mbSpent (base + upgrades), rounded
			local back = math.floor(M.Spent(b) * M.C.refund + 0.5)
			table.remove(m.b, table.find(m.b, b))
			s.cash += back
			return true, ("%s %s demolished · %s refunded"):format(M.K[x][2], M.K[x][1], money(back))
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
	end
	return false, "Unknown action"
end
-- FNV-1a 32-bit (web spH 14320)
local function spH(u)
	local h = 2166136261
	for i = 1, #u do
		h = bit32.bxor(h, string.byte(u, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end
M.spH = spH

-- ===== globe spots (web mbSpot / mbBuild lng,lat; Roblox: AutoSpot for old saves and builds without a spot) =====
M.GAP = 2 -- web MBCFG.gap (degrees)
function M.R3(v)
	return math.floor(v * 1000 + 0.5) / 1000 -- web +v.toFixed(3)
end
-- web mbSpot: "" when the spot is free; others = flat list of {lng, lat} from other players' bases
function M.Spot(lng, lat, mine, others)
	if math.abs(lat) > 80 then
		return "Too close to the pole: the ice cap can't hold a building"
	end
	local cl = math.cos(math.rad(lat))
	local function near(b)
		local bl, ba = tonumber(b.lng), tonumber(b.lat)
		return bl and ba and math.sqrt(((bl - lng) * cl) ^ 2 + (ba - lat) ^ 2) < M.GAP
	end
	for _, b in ipairs(others or {}) do
		if near(b) then
			return "Too close to another player's building"
		end
	end
	for _, b in ipairs(mine or {}) do
		if near(b) then
			return "Too close to another building"
		end
	end
	return ""
end
-- base centre for a save with no placed building: from the company / player name, like the web AI bases (mbAiObs lng0/lat0)
function M.Seed(s)
	return tostring(s.uid or s.name or s.co or "base")
end
-- others are bucketed into a GAP-degree lat/lng grid so each candidate only checks its neighbourhood; nil when no free
-- spot is found within M.SPOTS tries (the build is then refused, like the web "No free spot")
M.SPOTS = 600
function M.AutoSpot(mine, others, seed)
	local l0, a0
	for _, b in ipairs(mine or {}) do
		if tonumber(b.lng) and tonumber(b.lat) then
			l0, a0 = tonumber(b.lng), tonumber(b.lat)
			break
		end
	end
	if not l0 then
		local h = spH("mb:" .. tostring(seed))
		l0, a0 = h % 300 - 150, (h // 512) % 100 - 50
	end
	local G, grid = M.GAP, {}
	for _, b in ipairs(others or {}) do
		local bl, ba = tonumber(b.lng), tonumber(b.lat)
		if bl and ba then
			local key = (ba // G) .. ":" .. (bl // G)
			grid[key] = grid[key] or {}
			table.insert(grid[key], b)
		end
	end
	for i = 0, M.SPOTS do
		local r, t = G * 1.1 * math.sqrt(i), i * 2.4
		local lat = math.clamp(a0 + r * math.sin(t), -78, 78)
		local lng = l0 + r * math.cos(t) / math.max(0.3, math.cos(math.rad(lat)))
		lng = (lng + 180) % 360 - 180
		lng, lat = M.R3(lng), M.R3(lat)
		local near = {}
		local span = math.ceil(1 / math.max(0.15, math.cos(math.rad(math.abs(lat) + G))))
		local ci, cj = lat // G, lng // G
		for di = -1, 1 do
			for dj = -span, span do
				for _, b in ipairs(grid[(ci + di) .. ":" .. (cj + dj)] or {}) do
					table.insert(near, b)
				end
			end
		end
		if M.Spot(lng, lat, mine, near) == "" then
			return lng, lat
		end
	end
	return nil
end
-- old Roblox buildings (and the Command Station placed by Deep) get a spot once; returns true when any changed
function M.Pos(s)
	local m = M.S(s)
	local ch = false
	for _, b in ipairs(m.b) do
		if type(b) == "table" and not (tonumber(b.lng) and tonumber(b.lat)) then
			local l, a = M.AutoSpot(m.b, nil, M.Seed(s))
			if not l then
				-- no free spot near the base: keep the building at the base centre (an old save is never left without a spot)
				l, a = M.AutoSpot({}, nil, M.Seed(s))
			end
			b.lng, b.lat = l or 0, a or 0
			ch = true
		end
	end
	return ch
end
local function countries()
	return require(script.Parent:WaitForChild("Diplomacy")).COUNTRIES
end
-- web MBAI: sanitize s.mbai (old saves have none)
function M.AiS(s)
	local a = s.mbai
	if type(a) ~= "table" then
		a = {}
		s.mbai = a
	end
	local ok, g = {}, {}
	for _, c in ipairs(countries()) do
		ok[c] = true
	end
	for _, x in ipairs(type(a.g) == "table" and a.g or {}) do
		if type(x) == "table" and type(x.c) == "string" and ok[x.c] and #g < M.AI.max then
			x.at = tonumber(x.at) or 0
			table.insert(g, x)
		end
	end
	a.g = g
	a.t = tonumber(a.t) or 0
	if not (a.t >= 0) then
		a.t = 0
	end
	return a
end
-- web mbAiTop: the top quarter of countries by GDP (this save's s.dip), richest first
function M.AiTop(s)
	local D = require(script.Parent:WaitForChild("Diplomacy"))
	local gdp = D.S(s).gdp
	local l = table.clone(D.COUNTRIES)
	table.sort(l, function(x, y)
		local gx, gy = tonumber(gdp[x]) or 0, tonumber(gdp[y]) or 0
		if gx ~= gy then
			return gx > gy
		end
		return x < y
	end)
	local out = {}
	for i = 1, math.ceil(#l / 4) do
		out[i] = l[i]
	end
	return out
end
-- web mbAiTick: one new AI government base every 2 game days, up to 4, never your own country
function M.AiTick(s, now, log)
	local a = M.AiS(s)
	if #a.g >= M.AI.max or now - a.t < M.AI.every * H then
		return
	end
	local me = s.pol and (s.pol.r or -1) >= 0 and s.pol.c or nil
	local have = {}
	for _, x in ipairs(a.g) do
		have[x.c] = true
	end
	for _, c in ipairs(M.AiTop(s)) do
		if c ~= me and not have[c] then
			table.insert(a.g, { c = c, at = now })
			a.t = now
			table.insert(log, ("🔴 %s lands a government crew on Mars and starts building a base"):format(c))
			return
		end
	end
end
-- web mbAiObs: each AI base's buildings, from the country name and its age (display only)
function M.AiObs(s, now)
	now = now or os.time()
	local out = {}
	if type(s.mbai) ~= "table" or type(s.mbai.g) ~= "table" then
		return out
	end
	for i, x in ipairs(s.mbai.g) do
		if i > M.AI.max then
			break
		end
		if type(x) == "table" and type(x.c) == "string" then
			local at = tonumber(x.at) or now
			local n = math.clamp(M.AI.b0 + math.floor(math.max(0, now - at) / (M.AI.grow * H)), M.AI.b0, M.AI.bMax)
			local cnt, bs = {}, {}
			-- web mbAiObs: base centre from spH("mbai:"..c), buildings on a spiral around it
			local h = spH("mbai:" .. x.c)
			local lng0, lat0 = h % 300 - 150, (h // 512) % 100 - 50
			for j = 0, n - 1 do
				local q = spH(x.c .. ":" .. j)
				local k = j < 2 and (j == 1 and "lander" or "hab") or M.KS[q % #M.KS + 1]
				cnt[k] = (cnt[k] or 0) + 1
				local r, t = 2.2 * math.sqrt(j + 1), j * 2.4 + (q % 100) / 100
				table.insert(bs, { k = k, lng = M.R3(lng0 + r * math.cos(t) / math.max(0.3, math.cos(math.rad(lat0)))), lat = M.R3(math.clamp(lat0 + r * math.sin(t), -78, 78)) })
			end
			table.insert(out, { c = x.c, at = at, n = n, cnt = cnt, b = bs })
		end
	end
	return out
end
-- every 5 s: AI Mars governments, land the crew ship, pay colony income
function M.Tick(s, log)
	pcall(M.AiTick, s, os.time(), log)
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
	pcall(M.Pos, s)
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

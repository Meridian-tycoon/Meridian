-- Personal life from the web game: needs (health, food, mind), homes, jobs and shop items.
-- Same numbers as index.html (COL, wage, homeRent, homeBuy, DECAY, HOMECAP, wageMult, hireChance).
local Data = require(script.Parent:WaitForChild("GameData"))

local Life = {}
Life.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 } -- by city size 1..5
Life.HOMECAP = 85
Life.DECAY = { h = 1.2, f = 6, m = 4 } -- per real hour without a home
Life.WAGECUT = 0.95
Life.NEEDS = { { "h", "Health" }, { "f", "Food" }, { "m", "Mind" } }
Life.JobByKey, Life.HomeByKey, Life.ItemByKey = {}, {}, {}
for _, j in ipairs(Data.Jobs) do
	Life.JobByKey[j.key] = j
end
for _, h in ipairs(Data.Homes) do
	Life.HomeByKey[h.key] = h
end
for _, i in ipairs(Data.Items) do
	Life.ItemByKey[i.key] = i
end

local function r2(x)
	return math.floor(x * 100 + 0.5) / 100
end
function Life.COL(c)
	return 0.7 + 0.3 * Life.PRICE[c.size]
end
function Life.Wage(j, c)
	return r2(j.wage * Life.COL(c))
end
function Life.Rent(h, c)
	return r2(h.rent * Life.COL(c) * Life.PRICE[c.size])
end
function Life.Buy(h, c)
	return math.floor(h.buy * Life.PRICE[c.size] * Life.PRICE[c.size] + 0.5)
end
function Life.ItemPrice(it, c)
	return r2(it.price * Life.COL(c))
end
-- Home gear (web GEARFX, gearDecay): each owned item slows a need's drain; capped at 15% for health, 25% for food and mind.
local GEARFX = require(script.Parent:WaitForChild("MoreData")).GEARFX
function Life.GearDecay(s, k)
	local cut = 0
	for x in pairs(s.gear or {}) do
		local fx = GEARFX[x]
		if fx and fx[k] then
			cut += fx[k]
		end
	end
	-- personal life (web plCut): car comfort, partner, kids and pets slow the drain further
	return (1 - math.min(k == "h" and 0.15 or 0.25, cut)) * (1 - require(script.Parent:WaitForChild("Personal")).Cut(s, k))
end
-- Career rank (web rankMult): +12% pay per rank in the job you hold.
function Life.CareerKey(s)
	return s.job and (s.job.k .. "@" .. tostring(s.job.city) .. "@" .. tostring(s.job.since)) or ""
end
function Life.RankMult(s)
	if s.job and s.career and s.career.key == Life.CareerKey(s) then
		return 1 + (s.career.rank or 0) * 0.12
	end
	return 1
end
function Life.NeedMin(s)
	local n = s.need
	return math.min(n.h, n.f, n.m)
end
function Life.WageMult(s)
	local m = Life.NeedMin(s)
	if m < 10 then
		return 0
	end
	return Life.WAGECUT * (m < 25 and 0.6 or m < 50 and 0.85 or m >= 95 and 1.1 or 1)
end
-- Education (EDU, eduCost, uniCity, hasEdu from index.html). "clean" = no criminal record;
-- Roblox has no crime yet, so it is always met.
Life.EduByKey = {}
for _, e in ipairs(Data.Edu or {}) do
	Life.EduByKey[e.key] = e
end
Life.EduByKey.clean = { key = "clean", name = "Clean record (2 weeks)" }
function Life.HasEdu(s, k)
	if k == "clean" then
		-- no arrest in the last 2 weeks (14 web game days = 14 real hours)
		for _, r in ipairs(s.rec or {}) do
			if os.time() - r.t < 14 * 3600 then
				return false
			end
		end
		return true
	end
	return s.edu ~= nil and s.edu[k] ~= nil
end
function Life.EduCost(e, c)
	return math.floor(e.cost * Life.COL(c) + 0.5)
end
function Life.UniCity(c)
	return c.size >= 3
end
-- Why a course can't be bought here (nil = can buy).
function Life.EduBlock(e, s, c)
	if s.jail and (tonumber(s.jail["until"]) or 0) > os.time() then
		return "Not from prison" -- web enroll 2065
	elseif Life.HasEdu(s, e.key) then
		return "Already earned"
	elseif e.req ~= "" and not Life.HasEdu(s, e.req) then
		return "Needs " .. Life.EduByKey[e.req].name .. "."
	elseif e.uni and not Life.UniCity(c) then
		return "No university here (size 3+ cities)."
	end
	return nil
end
function Life.Missing(j, s)
	local out = {}
	for _, k in ipairs(j.req or {}) do
		if not Life.HasEdu(s, k) then
			table.insert(out, k)
		end
	end
	return out
end
function Life.HireChance(j, s)
	local home = s.home and s.home.k ~= "room" and 0.1 or 0
	local lvl = 0
	for _, e in ipairs(Data.Edu or {}) do
		if Life.HasEdu(s, e.key) and (e.type:find("Bachelor") or e.type:find("Master") or e.type:find("Doctor")) then
			lvl += 1
		end
	end
	return math.min(0.95, 0.65 + math.min(0.1, lvl * 0.04) + home + math.min(0.25, ((s.exp or 0) - j.exp) * 0.01))
end
function Life.JobsIn(cityIndex)
	local out = {}
	for _, k in ipairs(Data.Cities[cityIndex].jobs or {}) do
		table.insert(out, Life.JobByKey[k])
	end
	return out
end
-- web lifeIncome (1921): wages only while you are in the job's city and not on a trip (or in prison). at = the time being
-- simulated (offline catch-up; default now): a trip whose arrival is <= at counts as landed in trip.to (web accrue runs runTrip first).
function Life.Here(s, at)
	local t = s.trip
	if t and (t.arr or math.huge) <= (at or os.time()) then
		return t.to, nil
	end
	return s.loc and s.loc.city or (s.home and s.home.city) or (s.shops and s.shops[1] and s.shops[1].city) or (s.biz and s.biz[1] and s.biz[1].city) or 1, t
end
function Life.AtWork(s, at)
	local here, trip = Life.Here(s, at)
	return s.job ~= nil and not (s.jail and s.jail["until"] > (at or os.time())) and not trip and here == s.job.city
end
-- Phone line when you have a job but earn nothing because you are elsewhere (nil when at work or no job)
function Life.AwayLine(s)
	if not s.job or Life.AtWork(s) then
		return nil
	end
	local here, trip = Life.Here(s)
	local jc = Data.Cities[s.job.city] and Data.Cities[s.job.city].name or "?"
	if s.jail and s.jail["until"] > os.time() then
		return "You're not at work: you're in prison. No wages until you're out."
	end
	if trip then
		return ("You're not at work: you're travelling to %s, your job is in %s. No wages until you're back."):format(Data.Cities[trip.to] and Data.Cities[trip.to].name or "?", jc)
	end
	return ("You're not at work: you're in %s, your job is in %s. Travel back to earn wages."):format(Data.Cities[here] and Data.Cities[here].name or "?", jc)
end
-- Money per real hour from your job minus rent (like lifeIncome()). at: see AtWork.
function Life.Income(s, at)
	local v = 0
	if Life.AtWork(s, at) then
		v += Life.Wage(Life.JobByKey[s.job.k], Data.Cities[s.job.city]) * Life.WageMult(s) * Life.RankMult(s) * require(script.Parent:WaitForChild("Personal")).HappyMult(s) * require(script.Parent:WaitForChild("Gov")).JobLaw(s, Data.Cities[s.job.city])
	end
	if s.home and not s.home.own then
		v -= Life.Rent(Life.HomeByKey[s.home.k], Data.Cities[s.home.city])
	end
	return v
end
-- Advance needs by `hours` (runNeeds). Returns true if you collapsed.
function Life.RunNeeds(s, hours)
	local N, collapsed = s.need, false
	local left = hours
	while left > 1e-6 do
		local h = math.min(0.25, left)
		left -= h
		for _, kn in ipairs(Life.NEEDS) do
			local k = kn[1]
			local d = -Life.DECAY[k] * Life.GearDecay(s, k)
			if k == "h" then
				if N.f <= 0 then
					d -= 4
				end
				if N.m <= 0 then
					d -= 1
				end
			end
			if s.home and N[k] < Life.HOMECAP then
				N[k] = math.min(Life.HOMECAP, N[k] + 15 * h)
			else
				N[k] = math.max(s.home and Life.HOMECAP or 0, N[k] + d * h)
			end
		end
		if N.h <= 0 then
			collapsed = true
			N.h = 40
		end
	end
	return collapsed
end
return Life

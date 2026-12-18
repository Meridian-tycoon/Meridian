-- City events, industry events and business incidents (index.html simDay):
-- tourist booms / slumps (S.events), droughts / strikes / outages (IEV, S.iev),
-- break-ins, breakdowns, fines and lawsuits on shops (secfirm / lawfirm protect).
-- EvMult also applies the weather-storm cut (WorldExtras.StormMult, web stormMult).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local World = {}
World.IEV = {
	drought = { n = "Drought", cats = { Farm = true, Ranch = true }, m = 0.4 },
	bumper = { n = "Bumper harvest", cats = { Farm = true }, m = 1.5 },
	strike = { n = "Miners' strike", cats = { Mine = true }, m = 0 },
	rich = { n = "Rich vein found", cats = { Mine = true }, m = 1.6 },
	outage = { n = "Power outage", cats = { Factory = true }, m = 0.3 },
}
World.IEVK = { "drought", "bumper", "strike", "rich", "outage" }
World.INCIDENTS = { { "Break-in at your", 0.04 }, { "Equipment breakdown at your", 0.03 }, { "Health inspection fine at your", 0.02 }, { "Customer lawsuit against your", 0.06 } }

-- Sales multiplier from a city boom (1.6) or slump (0.55), x0.85 under a weather storm (web _evMult: stormMult).
function World.EvMult(s, ci)
	local e = (s.events or {})[tostring(ci)]
	return (e and e.m or 1) * require(Shared:WaitForChild("WorldExtras")).StormMult(ci, os.time()) * require(Shared:WaitForChild("Civil")).CityMult(s, ci)
end
-- Output multiplier from an industry event for this category.
function World.IevMult(s, ci, cat)
	local e = (s.iev or {})[tostring(ci)]
	return e and World.IEV[e.t] and World.IEV[e.t].cats[cat] and World.IEV[e.t].m or 1
end

local function owns(s, ci, k)
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci and x.k == k then
			return true
		end
	end
	return false
end

-- One real hour (one game day). cost(x) gives a shop's purchase price. Returns log lines.
function World.Hour(s, cost)
	s.events = s.events or {}
	s.iev = s.iev or {}
	local log = {}
	for _, x in ipairs(s.shops or {}) do
		if math.random() < 0.004 then
			local kind = World.INCIDENTS[math.random(#World.INCIDENTS)]
			local skip = (kind[1]:find("Break%-in") and owns(s, x.city, "secfirm") and math.random() < 0.7) or (kind[1]:find("lawsuit") and owns(s, x.city, "lawfirm"))
			if not skip then
				local loss = math.floor(cost(x) * kind[2] * ((s.mgr or {})[tostring(x.city)] and 0.6 or 1) + 0.5)
				s.cash -= loss
				local b = require(Shared:WaitForChild("Retail")).ByKey[x.k]
				table.insert(log, ("%s %s in %s: -$%d"):format(kind[1], string.lower(b.name), Data.Cities[x.city].name, loss))
			end
		end
	end
	for _, t in ipairs({ s.iev, s.events }) do
		for k, e in pairs(t) do
			e.d -= 1
			if e.d <= 0 then
				t[k] = nil
			end
		end
	end
	if math.random() < 1 - 0.99 ^ (1 / 24) then
		local pool = {}
		if #(s.biz or {}) > 0 and math.random() < 0.6 then
			for _, b in ipairs(s.biz) do
				table.insert(pool, b.city)
			end
		else
			for i in ipairs(Data.Cities) do
				table.insert(pool, i)
			end
		end
		local ci = pool[math.random(#pool)]
		if not s.iev[tostring(ci)] then
			local t = World.IEVK[math.random(#World.IEVK)]
			local e = { t = t, d = 2 + math.random(0, 4) }
			s.iev[tostring(ci)] = e
			for _, b in ipairs(s.biz or {}) do
				if b.city == ci then
					table.insert(log, ("%s in %s (%dh)"):format(World.IEV[t].n, Data.Cities[ci].name, e.d))
					break
				end
			end
		end
	end
	if math.random() < 0.35 then
		local ci = math.random(#Data.Cities)
		if not s.events[tostring(ci)] then
			local boom = math.random() < 0.55
			s.events[tostring(ci)] = { m = boom and 1.6 or 0.55, d = 3 + math.random(0, 3) }
			local mine = false
			for _, x in ipairs(s.shops or {}) do
				mine = mine or x.city == ci
			end
			if mine then
				table.insert(log, ("%s in %s"):format(boom and "Tourist boom" or "Economic slump", Data.Cities[ci].name))
			end
		end
	end
	return log
end

return World

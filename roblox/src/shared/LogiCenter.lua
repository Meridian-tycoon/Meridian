-- Logistics center (web S.lc, LCO, lcCap, lcCost, lcUp, lcTake, lcDay, lcSell, LCUPG): a second, bigger store per city.
-- s.lc[ci] = {lv, inv, rx (deliveries come here first), ax (auto-expand when a delivery doesn't fit), upg{rack,cold,sec}}.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Economy = require(Shared:WaitForChild("Economy"))

local LC = {}
LC.ROW = 2000 -- tonnes per level
LC.UPG = {
	{ k = "rack", n = "High-bay racking", d = "Every bay holds 25% more per tier.", max = 3, p = 150000 },
	{ k = "cold", n = "Cold storage", d = "Food and other perishables stop spoiling.", max = 1, p = 120000 },
	{ k = "sec", n = "Security", d = "Tier 1: CCTV halves night thefts and what they take. Tier 2: night guards stop thefts.", max = 2, p = 80000 },
}
LC.UPGK = {}
for _, u in ipairs(LC.UPG) do
	LC.UPGK[u.k] = u
end
LC.SPOIL = { beef = 0.04, burgers = 0.04, cattle = 0.03, bread = 0.03, flour = 0.01, wheat = 0.01, corn = 0.01, medicine = 0.01 }

local function price(ci)
	return Economy.PRICE[Data.Cities[tonumber(ci)].size or 3]
end
function LC.Get(s, ci)
	return (s.lc or {})[tostring(ci)]
end
function LC.Cost(ci)
	return math.floor(250000 * price(ci) + 0.5)
end
function LC.UpCost(ci, lv)
	return math.floor(60000 * price(ci) * lv ^ 1.2 + 0.5)
end
function LC.UpgCost(ci, k, tier)
	return math.floor(LC.UPGK[k].p * price(ci) * (tier + 1) + 0.5)
end
function LC.Cap(s, ci)
	local L = LC.Get(s, ci)
	return L and L.lv * LC.ROW * (1 + 0.25 * (L.upg.rack or 0)) or 0
end
function LC.Used(s, ci)
	local L, t = LC.Get(s, ci), 0
	for g, q in pairs(L and L.inv or {}) do
		t += q * Fleet.Tpu(g)
	end
	return t
end
function LC.Room(s, ci)
	return math.max(0, LC.Cap(s, ci) - LC.Used(s, ci))
end
local function sub(L, g, q)
	L.inv[g] = (L.inv[g] or 0) - q
	if not (L.inv[g] >= 0.01) then
		L.inv[g] = nil
	end
end
LC.Sub = sub

-- deliveries: take up to q units into the center (receiving on); returns the units that didn't fit
function LC.Take(s, ci, g, q)
	local L = LC.Get(s, ci)
	if not L or L.rx == false or not (q > 0) then
		return q
	end
	local w = Fleet.Tpu(g)
	if L.ax then
		local n = 0
		while LC.Room(s, ci) + 1e-9 < q * w and n < 100 and s.cash >= LC.UpCost(ci, L.lv) do
			s.cash -= LC.UpCost(ci, L.lv)
			L.lv += 1
			n += 1
		end
	end
	local fit = math.min(q, math.floor(LC.Room(s, ci) / w * 100) / 100)
	if fit > 0 then
		L.inv[g] = (L.inv[g] or 0) + fit
	end
	return q - math.max(0, fit)
end

-- once per production day: spoilage without cold storage, rare night theft (halved by CCTV, stopped by guards)
function LC.Day(s, log)
	for ci, L in pairs(s.lc or {}) do
		local c = Data.Cities[tonumber(ci)]
		if (L.upg.cold or 0) == 0 then
			local lost = 0
			for g, r in pairs(LC.SPOIL) do
				if (L.inv[g] or 0) > 0 then
					local q = L.inv[g] * r
					lost += q * Economy.SellPrice(g, c)
					sub(L, g, q)
				end
			end
			if lost >= 1 then
				table.insert(log, ("Food spoiled in your %s logistics center: $%d lost. Cold storage stops this"):format(c.name, math.floor(lost)))
			end
		end
		local sec = L.upg.sec or 0
		if math.random() < (sec >= 2 and 0 or sec == 1 and 0.01 or 0.02) then
			local gs = {}
			for g in pairs(L.inv) do
				table.insert(gs, g)
			end
			if #gs > 0 then
				local g = gs[math.random(#gs)]
				local q = L.inv[g] * (0.02 + math.random() * 0.04) * (sec > 0 and 0.5 or 1)
				sub(L, g, q)
				table.insert(log, ("🚨 Thieves broke into your %s logistics center and took %d %s"):format(c.name, math.floor(q), Data.Goods[g] and Data.Goods[g].name or g))
			end
		end
	end
end

function LC.Value(s)
	local a = 0
	for _, L in pairs(s.lc or {}) do
		for g, q in pairs(L.inv) do
			a += q * (Data.Goods[g] and Data.Goods[g].price or 0) * 0.9
		end
	end
	return a
end

return LC

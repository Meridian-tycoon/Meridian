-- Retail businesses (the web game's BIZ list: carts, shops, restaurants, hotels...).
-- A Luau copy of index.html cost(), upCost(), uVal(), bonus(), profit() and bizWage().
-- Not ported yet: menus, supplies, managers, staff hiring, rivals, events, laws, licences.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local Retail = {}
Retail.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
Retail.DEMAND = { 0.7, 0.85, 1, 1.25, 1.6 }
Retail.MAXLV = 5
Retail.WAGECUT = 0.95
Retail.ONE_PER_CITY = { airport = true, rail = true, port = true }
Retail.CARTS = { cart = true, coffeecart = true, icecream = true, taco = true, pretzel = true, noodle = true, smoothie = true }
Retail.HIDDEN = { dispensary = true } -- needs a government licence (not ported yet)
Retail.ByKey = {}
for _, b in ipairs(Data.Biz) do
	Retail.ByKey[b.key] = b
end

function Retail.Cost(b, c)
	return math.floor(b.cost * 1.3 * Retail.PRICE[c.size or 3] + 0.5)
end
function Retail.UpCost(b, c, lv)
	return math.floor(Retail.Cost(b, c) * 0.8 * (Retail.CARTS[b.key] and 1.5 or 1.4) ^ (lv - 1) + 0.5)
end
-- Resale value: 75% of everything paid in.
function Retail.Value(b, c, lv)
	local x = Retail.Cost(b, c)
	for l = 1, lv - 1 do
		x += Retail.UpCost(b, c, l)
	end
	return x * 0.75
end
function Retail.Bonus(b, c, s)
	local k, size = b.key, c.size or 3
	if k == "airport" then
		local airline = false
		for _, x in ipairs(s and s.shops or {}) do
			if x.k == "airline" and Data.Cities[x.city] == c then
				airline = true
			end
		end
		return airline and 1.2 or (size >= 5 and 1.25 or size <= 2 and 0.8 or 1)
	elseif k == "airline" then
		return size >= 5 and 1.25 or size <= 2 and 0.8 or 1
	elseif k == "hotel" and size >= 4 then
		return 1.3
	elseif k == "apt" and size <= 2 then
		return 1.1
	end
	return 1
end
function Retail.Wage(b, c, lv, s, ci)
	return Retail.WAGECUT * b.up * 1.15 * Retail.PRICE[c.size or 3] * ((s and s.bonus or {})[tostring(ci)] and 1.25 or 1) * (1 + 0.15 * (lv - 1))
end
-- Profit per real hour (one game day on the web). hqMult: HQ network and staff bonus.
function Retail.Profit(x, s, hqMult)
	local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
	if not (b and c) then
		return 0
	end
	local lv = x.level or 1
	local m = b.gross * 0.85 * Retail.Bonus(b, c, s) * Retail.DEMAND[c.size or 3] * (hqMult or 1)
	return math.floor(m * (1 + 0.55 * (lv - 1)) - Retail.Wage(b, c, lv, s, x.city) + 0.5)
end
-- Why this business can't be opened here ("" if it can).
function Retail.Block(b, c, ci, s)
	if Retail.HIDDEN[b.key] then
		return "Needs a licence (coming to Roblox)"
	end
	if Retail.ONE_PER_CITY[b.key] then
		for _, x in ipairs(s.shops or {}) do
			if x.k == b.key and x.city == ci then
				return "Only 1 " .. string.lower(b.name) .. " per city"
			end
		end
	end
	if (b.key == "port" or b.key == "airport") and (c.size or 3) < 3 then
		return (b.key == "port" and "Seaports" or "Airports") .. " need a size 3+ city"
	end
	return ""
end

return Retail

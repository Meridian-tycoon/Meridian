-- Retail businesses (the web game's BIZ list: carts, shops, restaurants, hotels...).
-- A Luau copy of index.html cost(), upCost(), uVal(), bonus(), profit() and bizWage().
-- Not ported yet: menus, supplies, managers, staff hiring, rivals, events, laws, licences.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local World = require(Shared:WaitForChild("World"))

local Retail = {}
Retail.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
Retail.DEMAND = { 0.7, 0.85, 1, 1.25, 1.6 }
Retail.MAXLV = 5
Retail.WAGECUT = 0.95
Retail.ONE_PER_CITY = { airport = true, rail = true, port = true }
Retail.CARTS = { cart = true, coffeecart = true, icecream = true, taco = true, pretzel = true, noodle = true, smoothie = true }
Retail.HIDDEN = { dispensary = true } -- needs a government licence (not ported yet)
-- Menus for carts and restaurants: gross x g, supplies x u (MENUS). Switching costs 5% of the price.
Retail.MENUS = {
	cart = {
		{ id = "hot", n = "Classic hot dogs", g = 1, u = 1, d = "Cheap and steady. The default." },
		{ id = "taco", n = "Tacos", g = 1.02, u = 1.1, small = 0.14, d = "Street favourite: +14% sales in small towns (size 1-2)." },
		{ id = "burg", n = "Gourmet burgers", g = 1.06, u = 1.35, big = 0.14, d = "Big tickets: +14% sales in big cities and real booms." },
		{ id = "vegan", n = "Vegan bowls", g = 0.9, u = 0.72, slump = 0.3, d = "Lean on supplies; holds up in slumps (+30%)." },
	},
	rest = {
		{ id = "diner", n = "Diner classics", g = 1, u = 1, d = "Reliable. The default." },
		{ id = "steak", n = "Steakhouse", g = 1.05, u = 1.3, slump = 0.25, d = "Loyal regulars: +5% sales, +25% more in slumps." },
		{ id = "pizza", n = "Pizzeria", g = 0.88, u = 0.75, small = 0.15, d = "Cheap dough; town favourite: +15% sales in small towns (size 1-2)." },
		{ id = "fine", n = "Fine dining", g = 1.04, u = 1.4, big = 0.16, d = "Top prices: +16% sales in big cities and real booms." },
	},
}
Retail.MENU_SW = 0.05
function Retail.MenuOf(x)
	local m = Retail.MENUS[x.k]
	if not m then
		return nil
	end
	for _, o in ipairs(m) do
		if o.id == x.menu then
			return o
		end
	end
	return m[1]
end
function Retail.MenuG(x, c, s)
	local m = Retail.MenuOf(x)
	if not m then
		return 1
	end
	local e = (s and s.events or {})[tostring(x.city)]
	local boom, slump = e and e.m >= 1.5, e and e.m < 1
	return m.g + ((m.small and (c.size or 3) <= 2) and m.small or 0) + ((m.big and ((c.size or 3) >= 5 or boom)) and m.big or 0) + ((m.slump and slump) and m.slump or 0)
end
-- City manager: +20% sales for every shop in the city; incidents cost 40% less.
function Retail.MgrCost(c, perk)
	return math.floor(20000 * Retail.PRICE[c.size or 3] * (perk or 1) + 0.5)
end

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
	local mgr = (s and s.mgr or {})[tostring(x.city)] and 1.2 or 1
	local m = b.gross * Retail.MenuG(x, c, s) * 0.85 * Retail.Bonus(b, c, s) * Retail.DEMAND[c.size or 3] * World.EvMult(s or {}, x.city) * mgr * (hqMult or 1)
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

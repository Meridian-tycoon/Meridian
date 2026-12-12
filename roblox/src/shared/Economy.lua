-- Pure economy rules shared by server and client.
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))

local Economy = {}
Economy.OpByKey = {}
for _, op in ipairs(Data.Ops) do
	Economy.OpByKey[op.key] = op
end

-- Bigger cities pay a bit more for goods and cost more to run in (same idea as the web game).
local SIZE_PRICE = { 0.85, 0.92, 1.0, 1.08, 1.18 }

function Economy.City(index)
	return Data.Cities[index]
end

function Economy.HasDeposit(city, good)
	for _, d in ipairs(city.deposits) do
		if d == good then
			return true
		end
	end
	return false
end

-- Output multiplier for an operation in a city.
function Economy.OutputRate(op, city)
	if op.deposit and not Economy.HasDeposit(city, op.deposit) then
		return Config.NoDepositOutput
	end
	return 1
end

function Economy.BuildCost(op, city)
	return math.floor(op.cost * SIZE_PRICE[city.size or 3])
end

function Economy.Upkeep(op, city)
	return op.upkeep * SIZE_PRICE[city.size or 3]
end

function Economy.SellPrice(good, city)
	local g = Data.Goods[good]
	if not g then
		return 0
	end
	return g.price * Config.SellSpread * SIZE_PRICE[(city and city.size) or 3]
end

function Economy.BuyPrice(good)
	local g = Data.Goods[good]
	return g and g.price * Config.BuyMarkup or math.huge
end

-- Runs one production day for one business against a stock table. Returns produced, upkeep.
-- mult scales output (HQ network and staff bonus).
function Economy.RunDay(biz, stock, mult)
	local op = Economy.OpByKey[biz.op]
	local city = Data.Cities[biz.city]
	if not op or not city then
		return {}, 0
	end
	local level = biz.level or 1
	-- how much of the recipe we can afford with the inputs on hand
	local share = 1
	for good, qty in pairs(op.inputs) do
		local need = qty * level
		if need > 0 then
			share = math.min(share, (stock[good] or 0) / need)
		end
	end
	for good, qty in pairs(op.inputs) do
		stock[good] = (stock[good] or 0) - qty * level * share
	end
	local made = {}
	local rate = Economy.OutputRate(op, city) * share * level * (mult or 1)
	for good, qty in pairs(op.outputs) do
		local n = qty * rate
		stock[good] = (stock[good] or 0) + n
		made[good] = n
	end
	return made, Economy.Upkeep(op, city) * level
end

-- Profit of one business per production day (sales minus inputs and upkeep).
-- s (optional) applies HQ network and staff bonus.
function Economy.Profit(b, s)
	local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
	if not (op and c) then
		return 0
	end
	local lv = b.level or 1
	local m = 1
	if s then
		m = require(Shared:WaitForChild("HQ")).Mult(s, b.city)
	end
	local v = 0
	for g, n in pairs(op.outputs) do
		v += Economy.SellPrice(g, c) * n * Economy.OutputRate(op, c) * lv * m
	end
	for g, n in pairs(op.inputs) do
		v -= Economy.SellPrice(g, c) * n * lv
	end
	return v - Economy.Upkeep(op, c) * lv
end

function Economy.UpgradeCost(biz)
	local op = Economy.OpByKey[biz.op]
	local city = Data.Cities[biz.city]
	return math.floor(Economy.BuildCost(op, city) * 0.6 * (biz.level or 1))
end

return Economy

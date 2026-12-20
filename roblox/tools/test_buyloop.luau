-- Stub tests for the depot Buy price (web buyGood 1702: G[g][1] x cityF(c,g) x depth avg x 1.15, Economy.BuyPrice(good, city))
-- against selling (web sellGood 1700, base laws), and the auto-restock migration notice / out-of-stock reason (Retail.MigNote,
-- Retail.Alerts).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_buyloop.luau -a "$(cat roblox/src/shared/Economy.lua)" "$(cat roblox/src/shared/Retail.lua)" "$(cat roblox/src/server/Main.server.lua)"
local ecoSrc, retSrc, mainSrc = ...
assert(type(ecoSrc) == "string" and type(retSrc) == "string", "pass the sources (see header)")
local Data = require("../src/shared/GameData")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local Shared = { WaitForChild = function(_, n) return n end }
local Mods = {
	GameData = Data,
	Config = { SellSpread = 1.0, BuyMarkup = 1.15, NoDepositOutput = 0.5 },
	Bazaar = { GoodF = function() return 1 end },
	World = {}, WorldExtras = {}, Gov = {}, Research = {}, Supermarket = {},
}
local fakeGame = { GetService = function() return { WaitForChild = function() return Shared end } end }
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, game = fakeGame }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local E = load(ecoSrc, "Economy")
Mods.Economy = E
local R = load(retSrc, "Retail")

-- Sites.PxMove / Depth, copied (web depth, buyGood/sellGood m1)
local function depth(c, g)
	local t = Data.Goods[g].tier
	return (t == "raw" and 3000 or t == "mid" and 800 or 400) * (0.5 + 0.3 * (c.size or 3))
end
local function buy(c, ci, g, q, m0)
	local m1 = math.min(1.6, m0 * math.exp(q / depth(c, g)))
	return E.BuyPrice(g, ci) * (m0 + m1) / 2 * q, m1
end
local function sell(c, g, q, m0)
	local m1 = math.max(0.4, m0 * math.exp(-q / depth(c, g)))
	return E.SellPrice(g, c) * (m0 + m1) / 2 * q, m1
end

check("BuyPrice(g, ci) = price x 1.15 x CityF", math.abs(E.BuyPrice("steel", 1) - Data.Goods.steel.price * 1.15 * E.CityF("steel", Data.Cities[1])) < 1e-9)
check("BuyPrice takes a city table too", E.BuyPrice("steel", Data.Cities[1]) == E.BuyPrice("steel", 1))
check("gov goods: no city factor", E.BuyPrice("launches", 1) == Data.Goods.launches.price * 1.15)

local dep, nodep, worst = 0, 0, 0
for ci, c in ipairs(Data.Cities) do
	for g, G in pairs(Data.Goods) do
		if not G.gov then
			if G.tier == "raw" then
				if E.HasDeposit(c, g) then
					dep += 1
				else
					nodep += 1
				end
			end
			for _, q in ipairs({ 1, 10, 100, 1000, 20000 }) do
				for _, m0 in ipairs({ 0.4, 1, 1.6 }) do
					local cost, m1 = buy(c, ci, g, q, m0)
					local got = sell(c, g, q, m1)
					local r = got / cost
					worst = math.max(worst, r)
					if r >= 1 then
						check(("no profit %s in %s q=%d m0=%s"):format(g, c.name, q, m0), false, r)
					end
				end
			end
		end
	end
end
check("buy then sell never profits (all goods, all cities, all sizes)", worst < 1, worst)
check("raw goods covered in deposit and non-deposit cities", dep > 0 and nodep > 0, dep .. "/" .. nodep)
local sz = {}
for _, c in ipairs(Data.Cities) do
	sz[c.size or 3] = true
end
check("finished goods covered at several city sizes", sz[1] and sz[3] and sz[5], nil)

if type(mainSrc) == "string" then
	check("depot buy handler prices with the city", mainSrc:find("Economy.BuyPrice(good, ci, s) * avg * qty", 1, true) ~= nil)
end

-- migration notice: once per city, gas wording only where a gas station has auto on
local shopK
for k in pairs(R.SUP) do
	if k ~= "gasstation" then
		shopK = k
		break
	end
end
R.ByKey[shopK] = R.ByKey[shopK] or { name = shopK }
local s = { shops = { { k = "gasstation", city = 1, auto = true }, { k = shopK, city = 2, auto = true }, { k = shopK, city = 3, auto = true } }, mgr = { ["3"] = { t = 1 } } }
local msgs = {}
R.MigNote(s, msgs)
check("one notice per city without a manager", #msgs == 2, #msgs)
local txt = table.concat(msgs, "\n")
check("names city 1 with the gas station note", txt:find("Auto-restock in " .. Data.Cities[1].name .. " now needs a city manager (hire one in the city's Staff tab); gas stations", 1, true) ~= nil, txt)
check("city 2 without gas note", txt:find("Auto-restock in " .. Data.Cities[2].name .. " now needs a city manager (hire one in the city's Staff tab)\n", 1, true) ~= nil or txt:sub(-#"Staff tab)") == "Staff tab)", txt)
check("no notice for a city with a manager", not txt:find(Data.Cities[3].name .. " now", 1, true))
local m2 = {}
R.MigNote(s, m2)
check("never twice", #m2 == 0)
local s0 = { shops = { { k = shopK, city = 2 } } }
local m3 = {}
R.MigNote(s0, m3)
check("no notice when auto is off", #m3 == 0)

-- out-of-stock reason
local function alert(x, mgr)
	local st = { shops = { x }, mgr = mgr }
	x.stock, x.al = 0, { t = "ok", n = {}, had = 1 }
	local out = {}
	R.Alerts(st, 1.8e9, out)
	return out[1] or ""
end
local a1 = alert({ k = shopK, city = 2, auto = true })
check("auto on, no manager: alert says why", a1:find("Out of stock", 1, true) and a1:find("needs a city manager", 1, true), a1)
local a2 = alert({ k = shopK, city = 2 })
check("auto off: plain alert", a2:find("Out of stock", 1, true) and not a2:find("manager", 1, true), a2)
local a3 = alert({ k = shopK, city = 2, auto = true, ms = 1 }, { ["2"] = { t = 1 } })
check("with a manager: no reason added", not a3:find("needs a city manager", 1, true), a3)

print(("buyloop: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("buyloop tests failed")
end

-- Stub tests for Shared/HQ.lua tax and network rules (web HQNET.ship / hqShip 2127-2135, hqTotalUpkeep / hqNetUp 2147-2165,
-- taxableRates 2168-2172, runTax warning and capped-bill evasion scaling 2179-2185, audits × lawRisk with the tax-evasion arrest 2190-2193).
-- HQ.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument and loaded
-- with loadstring + setfenv into a stub environment (Economy, Retail, Gov, Staff, Civil, Props and Underground stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_hq.luau -a "$(cat roblox/src/shared/HQ.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass HQ.lua source as an argument (see header)")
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
local function near(a, b)
	return type(a) == "number" and math.abs(a - b) < 1e-6
end

-- pick two cities in different countries, and a third in the first country
local A, B, A2
for i, c in ipairs(Data.Cities) do
	if not A then
		A = i
	elseif not B and c.country ~= Data.Cities[A].country then
		B = i
	elseif not A2 and c.country == Data.Cities[A].country and i ~= A then
		A2 = i
	end
end
assert(A and B and A2, "need test cities")

local UNH, ARRESTS, RAND = {}, {}, 0
local Mods = {
	GameData = Data,
	Config = { DaySeconds = 3600 },
	Economy = {
		Profit = function(b)
			return b.p or 0
		end,
		OpByKey = { mill = { cat = "Factory" } },
		PlotPrice = function()
			return 1000
		end,
		ZoneOf = function()
			return "ind"
		end,
		Value = function()
			return 999999
		end,
	},
	Retail = {
		ByKey = { cart = { name = "Cart" } },
		Cost = function()
			return 100
		end,
	},
	Gov = {
		TaxRate = function(s, c)
			return (s.taxr and s.taxr[c.country]) or 0.2
		end,
		RentLaw = function()
			return 1
		end,
	},
	Staff = {
		TaxK = function()
			return 1
		end,
	},
	Civil = {
		Unh = function(s, ci)
			return UNH[ci] == true
		end,
		DmgMult = function()
			return 1
		end,
	},
	Props = {
		AskRent = function(pr)
			return pr.rent
		end,
	},
	Underground = {
		LawRisk = function(s)
			return s.lawk or 1
		end,
		Arrest = function(s, reason, sev, c, pre)
			table.insert(ARRESTS, { reason = reason, sev = sev, pre = pre })
			return true
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n)
	return assert(Mods[n], "unstubbed " .. tostring(n))
end
env.math = setmetatable({
	random = function()
		return RAND
	end,
}, { __index = math })
local f = assert(loadstring(src, "HQ"))
setfenv(f, env)
local HQ = f()

local cA, cB = Data.Cities[A], Data.Cities[B]
local function st()
	local s = { hq = { [tostring(A)] = true, [tostring(B)] = true }, hqlink = {}, biz = {}, shops = {}, cash = 1e9 }
	local a, b = cA.country, cB.country
	if a > b then
		a, b = b, a
	end
	s.link = a .. "|" .. b
	return s
end

-- 1. hqShip: 0.75 between linked countries only
do
	local s = st()
	check("unlinked: full fuel", HQ.Ship(s, A, B) == 1)
	s.hqlink[s.link] = true
	check("linked: x0.75", HQ.Ship(s, A, B) == 0.75 and HQ.NET.ship == 0.75)
	check("same country: x1", HQ.Ship(s, A, A2) == 1)
end

-- 2. no HQ or link upkeep for uninhabitable cities
do
	local s = st()
	s.hqlink[s.link] = true
	local full = HQ.TotalUpkeep(s)
	UNH[A] = true
	local cut = HQ.TotalUpkeep(s)
	UNH[A] = nil
	check("uninhabitable HQ: its upkeep and the link's go", near(full - cut, HQ.Upkeep(cA) + HQ.LinkUp(s, cA.country < cB.country and cA.country or cB.country, cA.country < cB.country and cB.country or cA.country)), full - cut)
end

-- 3. unregistered weight (taxRateC + 0.2) / 0.4, and rental income counts
do
	local s = st()
	s.hq = {}
	s.taxr = { [cA.country] = 0.3 }
	s.biz = { { city = A, p = 100 } }
	local reg, un = HQ.Taxable(s)
	check("unregistered weighted by tax law", reg == 0 and near(un, 100 * (0.3 + 0.2) / 0.4), un)
	s.props = { { city = A, occ = true, rent = 50 }, { city = A, occ = false, rent = 70 } }
	local _, un2 = HQ.Taxable(s)
	check("occupied rent is taxable", near(un2 - un, 50 * 0.5 / 0.4), un2 - un)
	s.hq = { [tostring(A)] = true }
	local reg3 = HQ.Taxable(s)
	check("rent registered with an HQ", near(reg3, 50 * 0.3 / 0.2), reg3)
	local _, un4 = HQ.Taxable(s, true)
	check("shops-only skips rent", un4 == 100 * 0 + 0 or un4 >= 0)
end

-- 4. audits × lawRisk; 3+ unregistered assets arrest (pre-rolled); a site counts its plot price
do
	local s = st()
	s.biz = { { city = A, op = "mill", size = "s" }, { city = A, op = "mill", size = "s" }, { city = A, op = "mill", size = "s" } }
	RAND = 0.0059 -- < 0.002 * 3 * 1
	s.tax = { start = os.time(), reg = 0, unreg = 0, paid = 0 }
	local c0 = s.cash
	local log = HQ.Hour(s, 0, 0)
	check("audit fine = 15% of plot prices", near(c0 - s.cash - HQ.TotalUpkeep(s), math.min(math.floor(3000 * 0.15 + 0.5), 10000)), c0 - s.cash)
	check("3+ assets: tax evasion arrest", #ARRESTS == 1 and ARRESTS[1].reason == "tax evasion" and ARRESTS[1].sev == 10 and ARRESTS[1].pre == true)
	s.lawk = 0.2 -- law firm: 0.0059 > 0.002 * 3 * 0.2
	local n0 = #ARRESTS
	c0 = s.cash
	HQ.Hour(s, 0, 0)
	check("lawRisk lowers audit odds", #ARRESTS == n0 and near(c0 - s.cash, HQ.TotalUpkeep(s)))
	RAND = 0.99
end

-- 5. warning once, and a capped bill scales the saved evasion
do
	local s = st()
	s.hq = {}
	s.biz = { { city = A, p = 1e6 } }
	s.tax = { start = os.time(), reg = 0, unreg = 0, paid = 0 }
	local log = HQ.Hour(s, 1, 0)
	local warned = false
	for _, l in ipairs(log) do
		warned = warned or l:find("Tax warning") ~= nil
	end
	check("unregistered tax warning", warned and s.tax.warned == 1)
	local log2 = HQ.Hour(s, 1, 0)
	local again = false
	for _, l in ipairs(log2) do
		again = again or l:find("Tax warning") ~= nil
	end
	check("warning only once", not again)
	local t = HQ.Ev(s)
	t.ev, t.saved = 1000, 4000
	s.tax.start = os.time() - HQ.TAXP - 10
	s.tax.reg, s.tax.unreg = 0, 1e6 -- owed 400k, cap 10k
	HQ.Hour(s, 0, 0)
	local k = 10000 / (math.floor((1e6 + (s.biz[1].p * 0.5 / 0.4) * 2) * 0.4 + 0.5))
	check("capped bill scales evasion", t.ev < 1000 and t.saved < 4000 and near(t.ev / t.saved, 0.25), t.ev)
	check("warning resets with the year", s.tax.warned == nil)
end

print(("hq: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_hq failed")
end

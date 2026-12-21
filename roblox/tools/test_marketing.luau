-- Stub tests for Shared/Marketing.lua (web mkc, MKT, mcLive, mktMult, mktBase, mktCost, mktBoost, mktDay, mktLaunch, index.html 2081-2102;
-- burnout 3011) and the multiplier in Retail.Profit (web _profitM 784: mktMult x burnout).
-- Marketing.lua and Retail.lua read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed
-- in as arguments and loaded with loadstring + setfenv into a stub environment (HQ.ShopProfit stubbed, every other Retail factor = 1).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_marketing.luau -a "$(cat roblox/src/shared/Marketing.lua)" "$(cat roblox/src/shared/Retail.lua)"
local mkSrc, retailSrc = ...
assert(type(mkSrc) == "string" and #mkSrc > 1000, "pass Marketing.lua source as an argument (see header)")
assert(type(retailSrc) == "string" and #retailSrc > 1000, "pass Retail.lua source as the 2nd argument (see header)")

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
local function near(a, b, eps)
	return type(a) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
-- any stub module: every function returns 1
local function ones()
	return setmetatable({}, {
		__index = function()
			return function()
				return 1
			end
		end,
	})
end
local Mods = { GameData = Data }
local HQ = {
	ShopProfit = function(s, x)
		return x.p * Mods.Marketing.Mult(s, x.city)
	end,
}
Mods.HQ = HQ
for _, n in ipairs({ "World", "WorldExtras", "Gov", "Research", "Civil", "Bazaar", "Staff", "Council", "Antitrust", "WarFund" }) do
	Mods[n] = ones()
end
Mods.Supermarket = setmetatable({
	Wage = function()
		return 0
	end,
}, getmetatable(ones()))
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Mods[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
local MK = load(mkSrc, "Marketing")
Mods.Marketing = MK
Mods.GrandOpen = { Mult = function() return 1 end } -- Shared/GrandOpen.lua: no ceremony boost
local Retail = load(retailSrc, "Retail")

-- a size-3 city and a size-5 city
local c3, c5
for i, c in ipairs(Data.Cities) do
	if c.size == 3 and not c3 then
		c3 = i
	end
	if c.size == 5 and not c5 then
		c5 = i
	end
end
local function st(cash)
	return { cash = cash or 1e9, shops = { { city = c3, p = 10000 }, { city = c5, p = 30000 } } }
end
local ctx = { now = clock }

-- 1. tiers and cost = min x PRICE + b x days x base x 0.75
check("5 tiers", #MK.T == 5 and MK.TK.blitz.b == 0.4 and near(MK.TK.blitz.days, 5 / 24) and MK.TK.global.g == true)
do
	local s = st()
	check("cost tv size 3", MK.Cost(s, MK.TK.tv, c3, clock) == math.floor(20000 * 1 + 0.3 * 4 * 10000 * 0.75 + 0.5), MK.Cost(s, MK.TK.tv, c3, clock))
	check("cost flyer size 5", MK.Cost(s, MK.TK.flyer, c5, clock) == math.floor(300 * 1.8 + 0.12 * 1 * 30000 * 0.75 + 0.5), MK.Cost(s, MK.TK.flyer, c5, clock))
	check("cost global: flat min + all cities", MK.Cost(s, MK.TK.global, nil, clock) == math.floor(60000 + 0.08 * 3 * 40000 * 0.75 + 0.5), MK.Cost(s, MK.TK.global, nil, clock))
end

-- 2. launch: pays, boosts, one at a time per city, fatigue halves the next boost
do
	local s = st()
	local p = MK.Cost(s, MK.TK.radio, c3, clock)
	local ok, msg = MK.Act(s, ctx, "launch", "radio", c3)
	check("launch ok", ok, msg)
	check("paid", s.cash == 1e9 - p, s.cash)
	check("mult +20% in that city", near(MK.Mult(s, c3, clock), 1.2))
	check("other city untouched", MK.Mult(s, c5, clock) == 1)
	check("base excludes the running campaign", near(MK.Base(s, c3, clock), 10000))
	local ok2 = MK.Act(s, ctx, "launch", "tv", c3)
	check("second campaign in same city refused", not ok2)
	check("fatigue 1", s.mkc.fat[tostring(c3)] == 1)
	check("tired boost halved", near(MK.Boost(s, MK.TK.tv, c3), 0.15))
	local okg = MK.Act(s, ctx, "launch", "global", nil)
	check("global ok alongside city campaign", okg)
	check("global stacks", near(MK.Mult(s, c3, clock), 1.2 * 1.08) and near(MK.Mult(s, c5, clock), 1.08))
	check("second global refused", not MK.Act(s, ctx, "launch", "global", nil))
	check("fat all", s.mkc.fat.all == 1)
	-- expires by age
	check("radio over after 2 days, global still on", near(MK.Mult(s, c3, clock + 2 * 3600 + 1), 1.08))
end

-- 3. server checks: bad tier, bad city, city without a business, not enough cash, client numbers ignored
do
	local s = st()
	check("unknown tier", not MK.Act(s, ctx, "launch", "mega", c3))
	check("unknown city", not MK.Act(s, ctx, "launch", "tv", 99999))
	check("fractional city", not MK.Act(s, ctx, "launch", "tv", c3 + 0.5))
	local other = c3 == 1 and 2 or 1
	check("no business there", not MK.Act(s, ctx, "launch", "tv", other))
	local poor = st(100)
	check("not enough cash", not MK.Act(poor, ctx, "launch", "tv", c3))
	check("no cash taken", poor.cash == 100 and #MK.Live(poor, clock) == 0)
	local none = { cash = 1e9, shops = {} }
	check("global needs a business", not MK.Act(none, ctx, "launch", "global", nil))
	check("table arg refused", not MK.Act(s, ctx, "launch", { k = "tv" }, c3))
end

-- 4. mktDay via Tick: fatigue -0.25 a game day, ended campaigns pruned by age
do
	local s = st()
	MK.Act(s, ctx, "launch", "blitz", c3)
	MK.Tick(s, {}, { now = clock + 3600 })
	check("fatigue decays 0.25", near(s.mkc.fat[tostring(c3)], 0.75))
	check("blitz (5 h) pruned", #s.mkc.camps == 0)
	MK.Tick(s, {}, { now = clock + 4 * 3600 })
	check("fatigue gone after 4 days", s.mkc.fat[tostring(c3)] == nil)
	local old = { cash = 1 }
	MK.Tick(old, {}, ctx)
	check("old save without mkc untouched", old.mkc == nil and MK.Mult(old, c3) == 1)
end

-- 5. burnout and Retail.Profit
do
	check("burnout under 15", MK.Burnout({ need = { m = 14 } }) == 0.9 and MK.Burnout({ need = { m = 15 } }) == 1 and MK.Burnout({}) == 1)
	local b = Retail.BIZ and Retail.BIZ[1] or nil
	local key
	for k in pairs(Retail.ByKey) do
		key = key or k
	end
	local x = { k = key, city = c3, level = 1 }
	local s0 = { cash = 0, shops = { x } }
	local p0 = Retail.Profit(x, s0)
	local w = Retail.Wage(Retail.ByKey[key], Data.Cities[c3], 1, s0, c3, x)
	local s1 = { cash = 0, shops = { x }, mkc = { camps = { { k = "tv", city = c3, b = 0.3, ["end"] = clock + 100 } }, fat = {} } }
	local p1 = Retail.Profit(x, s1)
	check("campaign lifts gross x1.3", near((p1 + w) / (p0 + w), 1.3, 0.01), (p1 + w) / (p0 + w))
	local s2 = { cash = 0, shops = { x }, need = { m = 5, h = 50, f = 50 } }
	local p2 = Retail.Profit(x, s2)
	check("burnout x0.9", near((p2 + w) / (p0 + w), 0.9, 0.01), (p2 + w) / (p0 + w))
	local _ = b
end

print(("marketing: %d passed, %d failed"):format(pass, fail))

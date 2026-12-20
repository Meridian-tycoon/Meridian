-- Stub tests for world-event price moves (plan task 31b; web WEVFX 13726, wevRnd 13747, wevBoom 13748, wevPropAt, wevGoodF 13751,
-- wevFuelF 13752, wevPropF 13754, wevRenoF 13755, wevStk 13757, wevMk 13758; cityF 1633, buyGood 1702, fuelM 1610, flipMk 2472,
-- flipRvCost 2493) in Bazaar.lua, Economy.lua, Fleet.lua, Props.lua and Market.lua.
-- The modules read game/script at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment with a controllable os.time.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wevprice.luau -a "$(cat roblox/src/shared/Bazaar.lua)" "$(cat roblox/src/shared/Economy.lua)" "$(cat roblox/src/shared/Props.lua)" "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/shared/SharedMarket.lua)"
local bazSrc, ecoSrc, propSrc, fleetSrc, serverSrc = ...
assert(type(bazSrc) == "string" and #bazSrc > 1000 and type(ecoSrc) == "string" and type(propSrc) == "string" and type(fleetSrc) == "string", "pass the sources (see header)")

local Data = require("../src/shared/GameData")
local Market = require("../src/shared/Market")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function near(a, b, e)
	return math.abs(a - b) < (e or 1e-9)
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local Shared = { WaitForChild = function(_, n) return n end }
local Mods = {
	GameData = Data,
	Retail = { RIVALS = {}, RIVAL_START = {}, CARTS = {}, RivalsIn = function() return {} end },
	Config = { SellSpread = 1.0, BuyMarkup = 1.15, NoDepositOutput = 0.5 },
	Council = { Up = function() return 1 end },
	Research = { VehCap = function() return 1 end, VehSpd = function() return 1 end, Wh = function() return 1 end },
	War = { Lvl = function() return 0 end },
	Gov = { RentLaw = function() return 1 end },
}
local fakeGame = { GetService = function() return { WaitForChild = function() return Shared end } end }
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, game = fakeGame, os = fakeOs }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local B = load(bazSrc, "Bazaar")
local B2 = load(bazSrc, "Bazaar2") -- a second server
Mods.Bazaar = B
local E = load(ecoSrc, "Economy")
Mods.Economy = E
local P = load(propSrc, "Props")
local F = load(fleetSrc, "Fleet")

for _, n in ipairs({ "GoodF", "FuelF", "PropF", "RenoF", "WevStk", "Boom", "WevRnd" }) do
	check("Bazaar." .. n .. " exists", type(B[n]) == "function")
end
check("Market.WevStep exists", type(Market.WevStep) == "function")
if fail > 0 then
	print(("wevprice: %d passed, %d failed"):format(pass, fail))
	error("wevprice API missing")
end

-- find one moment inside each kind of event, and a rest day
local at, rest = {}, nil
for h = 0, 24 * 7 * 14 do
	local t = 1.8e9 + h * 3600
	local c = B.EvCur(t)
	if c then
		at[c.e.k] = at[c.e.k] or (c.t0 + 3 * 86400) -- mid-event (day 3 of 6)
	elseif not rest then
		rest = t
	end
end
for _, k in ipairs({ "rush", "tour", "harvest", "build", "tech", "oil" }) do
	check("found a " .. k .. " week", at[k] ~= nil)
end

-- ---------- web wevRnd: same numbers as the JS (node) ----------
do
	local web = { [0] = { 0.06790189404923612, 0.8240716716777827 }, [1] = { 0.9072358480487172, 0.2393278490865524 }, [2976] = { 0.5394148440957861, 0.3007890599960318 }, [65530] = { 0.20265258466751118, 0.6076372460737779 } }
	for w, r in pairs(web) do
		local o = B.WevRnd(w, 2)
		check("wevRnd matches web for week " .. w, near(o[1], r[1], 1e-15) and near(o[2], r[2], 1e-15), o[1] .. "," .. o[2])
	end
end

-- ---------- goods ----------
clock = at.harvest
check("harvest: wheat x1.3", near(B.GoodF("wheat"), 1.3))
check("harvest: steel unchanged", B.GoodF("steel") == 1)
check("harvest: oil unchanged", B.GoodF("oil") == 1)
local c = Data.Cities[1]
check("sell price carries the factor", near(E.SellPrice("bread", c), Data.Goods.bread.price * E.CityF0("bread", c) * 1.3, 1e-6))
check("buy price carries the factor too (no new in-event gap)", near(E.BuyPrice("bread"), Data.Goods.bread.price * 1.15 * 1.3, 1e-6))
check("in-event buy/sell ratio is the same as on a rest day", near(E.SellPrice("bread", c) / E.BuyPrice("bread"), E.CityF0("bread", c) / 1.15, 1e-9))
check("gov goods never move", E.CityF("launches", c) == 1 and E.BuyPrice("launches") == Data.Goods.launches.price * 1.15)
clock = at.oil
check("oil: crude x1.4", near(B.GoodF("oil"), 1.4) and near(B.GoodF("fuel"), 1.4))
check("oil: fuel index x1.3", near(B.FuelF(), 1.3))
check("oil: Fleet.FuelM carries x1.3", near(F.FuelM(), F.FuelWalk(F.GameDay()).fuel * 1.3, 1e-9))
clock = at.rush
check("rush: fuel index x0.75", near(B.FuelF(), 0.75) and near(F.FuelM(), F.FuelWalk(F.GameDay()).fuel * 0.75, 1e-9))
check("rush: goods unchanged", B.GoodF("wheat") == 1)
clock = rest
check("rest day: everything at 1", B.GoodF("wheat") == 1 and B.GoodF("oil") == 1 and B.FuelF() == 1 and B.PropF() == 1 and B.RenoF() == 1 and B.WevStk() == nil)
check("rest day: FuelM is the walk", F.FuelM() == F.FuelWalk(F.GameDay()).fuel)
check("rest day: sell is base", near(E.SellPrice("bread", c), Data.Goods.bread.price * E.CityF0("bread", c), 1e-9))

-- ---------- Construction Boom ----------
do
	clock = at.build
	local cur = B.EvCur(clock)
	local b = B.Boom(cur.w)
	local r = B.WevRnd(cur.w, 2)
	check("boom lift = 0.12 x (0.5 + r1)", near(b.lift, 0.12 * (0.5 + r[1])))
	check("boom lift within 6-18%", b.lift >= 0.06 and b.lift < 0.18)
	check("boom starts in the first 72 h", b.at >= cur.t0 and b.at < cur.t0 + 72 * 3600)
	check("boom same on two servers", B2.Boom(cur.w).lift == b.lift and B2.Boom(cur.w).at == b.at)
	check("before the start: no lift", B.PropF(b.at - 1) == 1)
	check("12 h in: half the lift", near(B.PropF(b.at + 43200), 1 + b.lift * 0.5))
	check("a day in: full lift", near(B.PropF(b.at + 86400), 1 + b.lift))
	check("last 12 h: easing off", near(B.PropF(cur.t1 - 43200), 1 + b.lift * 0.5))
	check("renovations -15%", near(B.RenoF(), 0.85))
	-- Props: market factor and renovation cost
	clock = b.at + 2 * 86400
	local ci = 1
	local s = { flip = { mk = { [tostring(ci)] = 1 }, sh = {} } }
	local mkOn = P.Mk(s, ci)
	local R = { cost = 0.17 }
	clock = rest
	local mkOff = P.Mk(s, ci)
	check("Props.Mk lifted by the boom", near(mkOn / mkOff, 1 + b.lift, 1e-9) or (mkOn == 1.7), mkOn .. " / " .. mkOff)
	clock = b.at + 2 * 86400
	local why = P.Why(s, ci)
	local found = false
	for _, x in ipairs(why) do
		found = found or (x[1] == "🏗️ Construction Boom" and near(x[2], b.lift))
	end
	check("Props.Why lists the boom", found)
	do
		local on = P.RvCost({ k = "condo" }, R, Data.Cities[ci])
		clock = rest
		local off = P.RvCost({ k = "condo" }, R, Data.Cities[ci])
		local base = P.Base("condo", Data.Cities[ci]) * 0.17
		check("Props.RvCost x0.85", on == math.floor(base * 0.85 + 0.5) and off == math.floor(base + 0.5), on .. " vs " .. off)
	end
end

-- ---------- stock rally (wevMk) ----------
do
	clock = at.tech
	local cur = B.EvCur(clock)
	check("tech rally ramps from 1 at the start", near(B.WevStk(cur.t0).f, 1))
	check("tech rally full a day in", near(B.WevStk(cur.t0 + 86400).f, 1.25) and B.WevStk(cur.t0 + 86400).sec == "tech")
	check("tech rally half 12 h before the end", near(B.WevStk(cur.t1 - 43200).f, 1.125))
	check("same rally on two servers", B2.WevStk(clock).f == B.WevStk(clock).f)
	local MK = { px = {} }
	for _, a in ipairs(Market.ASSETS) do
		MK.px[a.s] = a.p0
	end
	local tech, other
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "s" and a.sec == "tech" then
			tech = tech or a
		elseif a.t == "s" then
			other = other or a
		end
	end
	for i = 0, 24 do -- 24 hourly steps: never compounds, lands on x1.25
		Market.WevStep(MK, cur.t0 + i * 3600, B.WevStk(cur.t0 + i * 3600))
	end
	check("tech stock at x1.25 after a day", near(MK.px[tech.s], tech.p0 * 1.25, 1e-6), MK.px[tech.s])
	check("other sector untouched", MK.px[other.s] == other.p0)
	for _ = 1, 50 do
		Market.WevStep(MK, cur.t0 + 2 * 86400, B.WevStk(cur.t0 + 2 * 86400))
	end
	check("repeated steps don't compound", near(MK.px[tech.s], tech.p0 * 1.25, 1e-6))
	Market.WevStep(MK, cur.t1 + 10, B.WevStk(cur.t1 + 10))
	check("event over: price back to where it was", near(MK.px[tech.s], tech.p0, 1e-6) and MK.evx == nil)
	Market.WevStep(MK, clock, { sec = "tech", f = 50 })
	check("a bad factor is clamped to 1.25", near(MK.px[tech.s], tech.p0 * 1.25, 1e-6))
	Market.WevStep(MK, clock, nil)
	MK.evx = { sec = "tech", lf = -3 }
	Market.WevStep(MK, clock, nil)
	check("corrupt evx is dropped, not applied", near(MK.px[tech.s], tech.p0, 1e-6) and MK.evx == nil)
	-- sector switch (tour -> travel) undoes the old one first
	MK.evx = nil
	Market.WevStep(MK, clock, { sec = "tech", f = 1.2 })
	Market.WevStep(MK, clock, { sec = "travel", f = 1.1 })
	check("sector switch undoes the old rally", near(MK.px[tech.s], tech.p0, 1e-6))
	clock = at.tour
	check("tour rallies travel", B.WevStk(B.EvCur(clock).t0 + 86400).sec == "travel")
	clock = at.oil
	check("oil rallies energy", B.WevStk(B.EvCur(clock).t0 + 86400).sec == "energy")
end

-- ---------- bounds over a long run ----------
do
	local ok = true
	for h = 0, 24 * 7 * 60, 5 do
		local t = 1.7e9 + h * 3600 + 17
		local g, fu, pr, rn = B.GoodF("oil", t), B.FuelF(t), B.PropF(t), B.RenoF(t)
		local st = B.WevStk(t)
		if not (g >= 1 and g <= 1.4 and fu >= 0.75 and fu <= 1.3 and pr >= 1 and pr < 1.18 and rn >= 0.85 and rn <= 1 and (st == nil or (st.f >= 1 and st.f <= 1.25))) then
			ok = false
		end
	end
	check("every factor stays inside the web bounds for 60 weeks", ok)
end

if type(serverSrc) == "string" and #serverSrc > 1000 then
	-- the market tick lives in Shared/SharedMarket.lua SM:Run (only the market runner steps; Main.server.lua passes Bazaar.WevStk)
	check("server steps the event rally before the RPL step", (serverSrc:find("Market.WevStep(MK, now, wev and wev(now))", 1, true) or 1e9) < (serverSrc:find("Market.RplStep(MK, now)", 1, true) or 0))
end

print(("wevprice: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("wevprice tests failed")
end

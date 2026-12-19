-- Stub tests for the item shop financing and shop trucks in Shared/Bazaar.lua (web ISH_DOWN/ISH_INT/ISH_TERM/ISH_MAXFIN 12559,
-- ishTr 12576, ishE spd 12578-12584, ishSpd 12607, ishFinHr 12609, ishAssets 12611, ishTick billing 12624, ishBuy 12629, ishSell 12644)
-- and their Logistics hooks through Fleet.ShopTrucks / Fleet.ShopSpd (web luCost 6414, jobDur 6440).
-- The modules read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment (stub Retail and Research).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_ishop.luau -a "$(cat roblox/src/shared/Bazaar.lua)" "$(cat roblox/src/shared/Fleet.lua)" "$(cat roblox/src/shared/Logistics.lua)"
local bazSrc, fleetSrc, logiSrc = ...
assert(type(bazSrc) == "string" and #bazSrc > 1000 and type(fleetSrc) == "string" and type(logiSrc) == "string", "pass Bazaar.lua, Fleet.lua and Logistics.lua sources (see header)")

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
	return math.abs(a - b) < 1e-6
end

local Stubs = {
	GameData = Data,
	Retail = {
		RIVALS = { { n = "R1" }, { n = "R2" } },
		RIVAL_START = { { 1 }, { 2 } },
		CARTS = {},
		Profit = function()
			return 0
		end,
		RivalsIn = function()
			return {}
		end,
	},
	Research = {
		VehSpd = function()
			return 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local clock = nil -- nil: real time; set to test a weekly event (B.Score reads os.time())
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock or os.time()
	end,
}, { __index = os })
local env = setmetatable({ script = { Parent = Shared }, warn = function() end, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
Stubs.Fleet = load(fleetSrc, "Fleet")
Stubs.Logistics = load(logiSrc, "Logistics")
local B = load(bazSrc, "Bazaar")
Stubs.Bazaar = B
local Fleet, L = Stubs.Fleet, Stubs.Logistics

for _, n in ipairs({ "Tr", "Spd", "FinHr", "FinLeft", "FinBill" }) do
	check("B." .. n .. " exists", type(B[n]) == "function")
end
check("Fleet hooks exist", type(Fleet.ShopTrucks) == "function" and type(Fleet.ShopSpd) == "function")
if fail > 0 then
	-- ---------- review fixes: old-save migrations ----------
local function oldLogi(earned)
	return { trucks = 6, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = earned, nid = 1 }
end
do
	-- old save: ish.le = 0 (read from the never-existing s.lg) and 40M lifetime contract earnings: the first tick pays no bonus on them
	for _, hasPl in ipairs({ false, true }) do
		local s = save(0)
		s.logi = oldLogi(40e6)
		s.ish = { own = { pickup = 1, box = 1, semi = 2 }, val = { pickup = 1, box = 1, semi = 2 }, st = {}, le = 0, pl = hasPl and 4 or nil }
		local tag = hasPl and " (save with pl)" or " (save without pl)"
		B.Tick(s, {}, { now = NOW, hours = 1 })
		check("old save: no cash jump on first tick" .. tag, s.cash == 0, s.cash)
		check("old save: le starts at lifetime earnings" .. tag, s.ish.le == 40e6, s.ish.le)
		s.logi.earned += 1000
		B.Tick(s, {}, { now = NOW, hours = 1 })
		local pay = B.E(s).pay
		check("old save: bonus paid on new earnings only" .. tag, pay > 0 and near(s.cash, 1000 * pay), s.cash)
		-- runs once: a later B.Ish never resets le again
		s.ish.le = 40e6
		s.logi.earned = 40e6 + 2000
		B.Ish(s)
		check("old save: le migration runs once" .. tag, s.ish.le == 40e6)
	end
	-- new shop owner: first purchase starts le at the current earnings
	local n = save(1e9)
	n.logi = oldLogi(5e6)
	act(n, "ibuy", "semi", 1)
	B.Tick(n, {}, { now = NOW, hours = 1 })
	check("new owner: no bonus on earnings from before the shop", n.ish.le == 5e6)
end
do
	-- huge finance balance: clamped, never dropped (dropping forgives the debt and keeps the item)
	local s = save(0)
	s.ish = { own = { pickup = 1 }, val = { pickup = 1 }, st = {}, pl = 0, fin = { { k = "pickup", n = 1, left = 1e20, pay = 5 }, { k = "pickup", n = 1, left = math.huge, pay = 5 } } }
	B.Ish(s)
	check("finance left >= 1e15 clamped, kept", #s.ish.fin == 2 and s.ish.fin[1].left == 1e15 and s.ish.fin[2].left == 1e15, #s.ish.fin)
	check("clamped deal still blocks the sale", not (act(s, "isell", "pickup")))
end
do
	-- Freight Rush live at the update: old saves have evt.le = 0, lifetime contract earnings must not score at once
	local rushT
	for h = 0, 24 * 7 * 12 do
		local t = 1.8e9 + h * 3600
		local c = B.EvCur(t)
		if c and c.e.k == "rush" then
			rushT = t
			break
		end
	end
	assert(rushT, "no Freight Rush week found")
	clock = rushT
	local w = tostring(B.EvCur(rushT).w)
	local s = save(0)
	s.logi = oldLogi(40e6)
	s.evt = { s = {}, paid = {}, log = {}, le = 0 }
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: no lifetime score on first tick", (s.evt.s[w] or 0) == 0, s.evt.s[w])
	s.logi.earned += 50000
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: new earnings score", near(s.evt.s[w] or 0, 50), s.evt.s[w])
	s.evt.le = 40e6
	s.logi.earned = 40e6 + 50000 + 3000
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: reset runs once", near(s.evt.s[w] or 0, 50 + 53), s.evt.s[w])
	clock = nil
end

-- wave 14: item storage (web ishMove, ishLoc, ishSell storage step)
do
	local s = save(1e9)
	s.shops = { { k = "trucking", city = 3 }, { k = "trucking", city = 5 } }
	s.ish = { own = { tractor = 3, pickup = 1 }, val = { tractor = 300, pickup = 1 }, st = {}, pl = 0 }
	check("store: vehicles not storable", B.IshMove(s, "pickup", nil, 3) == "Nothing to move")
	check("store: needs a hub", B.IshMove(s, "tractor", nil, 9) == "Buy a Trucking company there first")
	check("store: one in 3", B.IshMove(s, "tractor", nil, 3) == "" and B.IshStored(s, "tractor") == 1)
	B.IshMove(s, "tractor", nil, 3)
	B.IshMove(s, "tractor", nil, 5)
	check("store: all stored", B.IshMove(s, "tractor", nil, 5) == "All units are already stored" and B.IshStored(s, "tractor") == 3)
	check("store: not stored there", B.IshMove(s, "tractor", 9, 3) == "Not stored there")
	check("store: move 3 -> 5", B.IshMove(s, "tractor", 3, 5) == "" and B.IshLoc(s, "tractor")["5"] == 2 and B.IshLoc(s, "tractor")["3"] == 1)
	check("store: same city refused", B.IshMove(s, "tractor", 5, 5) == "Already stored there" and B.IshLoc(s, "tractor")["5"] == 2)
	local ok = act(s, "isell", "tractor")
	check("store: sell takes the last sent city", ok and B.IshLoc(s, "tractor")["5"] == 1 and B.IshLoc(s, "tractor")["3"] == 1, B.IshLocTxt(s, "tractor"))
	s.shops = { { k = "trucking", city = 3 } }
	check("store: lost hub no longer counts", B.IshStored(s, "tractor") == 1)
	check("store: act imove", (act(s, "imove", "tractor", nil, 3)) == true and B.IshStored(s, "tractor") == 2)
	act(s, "isell", "tractor")
	act(s, "isell", "tractor")
	check("store: sold out clears", s.ish.loc.tractor == nil)
	check("store: bad input", (act(s, "imove", {}, "x", "y")) == false)
end
print(("ishop: %d passed, %d failed"):format(pass, fail))
	error("ishop API missing")
end

local NOW = 1.8e9
local function save(cash)
	return { cash = cash or 1e9, shops = {}, biz = {}, tech = {} }
end
local function act(s, a, ...)
	return B.Act(s, { now = NOW, dev = false }, a, ...)
end

-- ---------- financing ----------
do
	local s = save(1e9)
	local tot = B.Quote(s, B.ISHC.pickup, 1, NOW)
	local ok, msg = act(s, "ibuy", "pickup", 1, true)
	local down = math.floor(tot * 0.25 + 0.5)
	local debt = math.floor((tot - down) * 1.12 + 0.5)
	check("finance buy ok", ok, msg)
	check("finance takes only the down payment", near(s.cash, 1e9 - down), s.cash)
	check("finance deal recorded", #s.ish.fin == 1 and s.ish.fin[1].left == debt and near(s.ish.fin[1].pay, debt / 72), s.ish.fin[1] and s.ish.fin[1].left)
	check("FinHr", near(B.FinHr(s), debt / 72))
	check("worth counts the debt", near(B.Worth(s), tot * 0.5 - debt), B.Worth(s))
	local ok2, m2 = act(s, "isell", "pickup")
	check("cannot sell while financed", not ok2 and m2 == "Pay off the finance deal first", m2)
	-- billing: one game day (one real hour) pays 1/72 of the debt
	local c0 = s.cash
	B.FinBill(s, 1)
	check("one day billed", near(c0 - s.cash, debt / 72) and near(s.ish.fin[1].left, debt - debt / 72))
	-- capped at the balance: a long gap (capped to 48 days) never takes more than what is left
	s.ish.fin[1].left = 100
	c0 = s.cash
	local paid, done = B.FinBill(s, 47)
	check("billing capped at the balance", near(c0 - s.cash, 100) and near(paid, 100) and done == 1 and #s.ish.fin == 0, c0 - s.cash)
	c0 = s.cash
	B.FinBill(s, 10)
	check("no more billing after payoff", s.cash == c0)
	-- never creates cash: bad entries are dropped
	s.ish.fin = { { k = "pickup", n = 1, left = -500, pay = 10 }, { k = "pickup", n = 1, left = 500, pay = -10 }, { k = "nope", n = 1, left = 5, pay = 1 }, { k = "box", n = 1, left = 5, pay = 1 } }
	B.Ish(s)
	check("sanitize: negative, unknown and not-owned deals dropped", #s.ish.fin == 0, #s.ish.fin)
	c0 = s.cash
	s.ish.fin = { { k = "pickup", n = 1, left = 50, pay = 1e9 } }
	B.FinBill(s, 0.001)
	check("huge pay still capped", near(c0 - s.cash, 50))
	check("negative hours bill nothing", (function()
		s.ish.fin = { { k = "pickup", n = 1, left = 50, pay = 1 } }
		local c1 = s.cash
		B.FinBill(s, -5)
		return s.cash == c1
	end)())
	local ok3 = act(s, "isell", "pickup")
	check("still financed: sell refused", not ok3)
	s.ish.fin = {}
	local ok4 = act(s, "isell", "pickup")
	check("paid off: sell ok", ok4)
	-- max 8 deals
	local t = save(1e12)
	t.ish = { own = {}, val = {}, st = {}, fin = {}, pl = 0 }
	for j = 1, 8 do
		t.ish.own.lab = 1
		table.insert(t.ish.fin, { k = "lab", n = 1, left = 100, pay = 1 })
	end
	local ok5, m5 = act(t, "ibuy", "pickup", 1, true)
	check("ninth deal refused", not ok5 and m5 == "Too many open finance deals", m5)
	local poor = save(10)
	local ok6, m6 = act(poor, "ibuy", "pickup", 1, true)
	check("down payment needed", not ok6 and string.find(m6, "down", 1, true) ~= nil, m6)
	-- no profit loop: buy on finance, pay off, sell back
	local u = save(1e9)
	act(u, "ibuy", "pickup", 1, true)
	B.FinBill(u, 48)
	B.FinBill(u, 48)
	act(u, "isell", "pickup")
	check("finance then sell loses money", u.cash < 1e9, u.cash)
end

-- ---------- shop trucks in the contract pool ----------
do
	local s = save(1e9)
	local p0 = L.UpCost(s, "trucks")
	act(s, "ibuy", "pickup", 1)
	act(s, "ibuy", "box", 1)
	check("shop trucks join the contract pool (s.logi)", s.logi and s.logi.trucks == 4 and s.ish.pl == 2, s.logi and s.logi.trucks)
	check("ishTr", B.Tr(s) == 2 and Fleet.ShopTrucks(s) == 2)
	check("shop trucks don't raise the truck price", L.UpCost(s, "trucks") == p0, L.UpCost(s, "trucks"))
	-- speed: pickup +12% and box +4% averaged over 4 trucks
	check("ishSpd fleet average", near(B.Spd(s), 1 + (0.12 + 0.04) / 4), B.Spd(s))
	local o = { km = 5000, from = 1 }
	s.ish.own.pickup, s.ish.own.box = nil, nil
	local slow = L.JobSec(s, o)
	s.ish.own.pickup, s.ish.own.box = 1, 1
	check("jobs are faster with the speed bonus", L.JobSec(s, o) < slow and near(L.JobSec(s, o) * B.Spd(s), slow))
	-- clamp: pl never counts more than the pool
	s.ish.pl = 50
	check("ishTr clamped to the truck count", B.Tr(s) == 4)
	s.ish.pl = 2
	-- sell: busy trucks stay
	s.logi.jobs = { {}, {}, {}, {} }
	local ok, m = act(s, "isell", "box")
	check("busy trucks: sell refused", not ok and m == "Its trucks are busy", m)
	s.logi.jobs = {}
	local ok2 = act(s, "isell", "box")
	check("sell removes its truck", ok2 and s.logi.trucks == 3 and s.ish.pl == 1)
	-- pl = 0: selling never takes a truck you bought yourself (web ishSell: fromP > s.pl = busy)
	s.ish.pl = 0
	local c3 = s.cash
	local ok3, m3 = act(s, "isell", "pickup")
	check("no shop trucks left: own trucks stay", s.logi.trucks == 3)
	check("pl < its trucks: sell refused like web", not ok3 and m3 == "Its trucks are busy" and s.ish.own.pickup == 1 and s.cash == c3, m3)
	-- a road train (2 trucks) with only 1 shop truck left in the pool is refused too
	local r = save(1e12)
	r.logi = { trucks = 10, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = 0, nid = 1 }
	r.ish = { own = { roadtrain = 1 }, val = { roadtrain = 1000 }, st = {}, pl = 1 }
	local ok7, m7 = act(r, "isell", "roadtrain")
	check("pl 1 < road train's 2 trucks: refused", not ok7 and m7 == "Its trucks are busy" and r.logi.trucks == 10 and r.ish.pl == 1, m7)
	r.ish.pl = 2
	local ok8 = act(r, "isell", "roadtrain")
	check("pl 2: road train sells, both trucks leave", ok8 and r.logi.trucks == 8 and r.ish.pl == 0)
	-- TRK_CEIL clamp
	local c = save(1e12)
	c.logi = { trucks = 1e6 - 1, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = 0, nid = 1 }
	act(c, "ibuy", "pickup", 3)
	check("trucks clamped to the ceiling", c.logi.trucks == 1e6 and c.ish.pl == 1, c.ish.pl)
	-- old save: owned shop vehicles were never added (s.lg); they join once
	local o2 = save(0)
	o2.ish = { own = { pickup = 2, roadtrain = 1 }, val = { pickup = 1, roadtrain = 1 }, st = {} }
	o2.logi = { trucks = 5, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = 0, nid = 1 }
	B.Ish(o2)
	check("old save: shop trucks join once", o2.logi.trucks == 9 and o2.ish.pl == 4 and o2.cash == 0)
	B.Ish(o2)
	check("old save: migration runs once", o2.logi.trucks == 9)
	check("old save: no fin defaults to empty", type(o2.ish.fin) == "table" and #o2.ish.fin == 0)
	-- speed caps
	local f = save()
	f.logi = { trucks = 1, jobs = {} }
	f.ish = { own = { convoy = 50 }, val = {}, st = {}, pl = 0 }
	check("speed capped at +40%", near(B.Spd(f), 1.4))
	f.ish.own = { roadtrain = 50 }
	check("speed floor -30%", near(B.Spd(f), 0.7))
	check("no ish: speed 1", B.Spd(save()) == 1 and Fleet.ShopSpd(save()) == 1)
end

-- ---------- review fixes: old-save migrations ----------
local function oldLogi(earned)
	return { trucks = 6, up = {}, offers = {}, jobs = {}, rep = {}, last = {}, done = 0, earned = earned, nid = 1 }
end
do
	-- old save: ish.le = 0 (read from the never-existing s.lg) and 40M lifetime contract earnings: the first tick pays no bonus on them
	for _, hasPl in ipairs({ false, true }) do
		local s = save(0)
		s.logi = oldLogi(40e6)
		s.ish = { own = { pickup = 1, box = 1, semi = 2 }, val = { pickup = 1, box = 1, semi = 2 }, st = {}, le = 0, pl = hasPl and 4 or nil }
		local tag = hasPl and " (save with pl)" or " (save without pl)"
		B.Tick(s, {}, { now = NOW, hours = 1 })
		check("old save: no cash jump on first tick" .. tag, s.cash == 0, s.cash)
		check("old save: le starts at lifetime earnings" .. tag, s.ish.le == 40e6, s.ish.le)
		s.logi.earned += 1000
		B.Tick(s, {}, { now = NOW, hours = 1 })
		local pay = B.E(s).pay
		check("old save: bonus paid on new earnings only" .. tag, pay > 0 and near(s.cash, 1000 * pay), s.cash)
		-- runs once: a later B.Ish never resets le again
		s.ish.le = 40e6
		s.logi.earned = 40e6 + 2000
		B.Ish(s)
		check("old save: le migration runs once" .. tag, s.ish.le == 40e6)
	end
	-- new shop owner: first purchase starts le at the current earnings
	local n = save(1e9)
	n.logi = oldLogi(5e6)
	act(n, "ibuy", "semi", 1)
	B.Tick(n, {}, { now = NOW, hours = 1 })
	check("new owner: no bonus on earnings from before the shop", n.ish.le == 5e6)
end
do
	-- huge finance balance: clamped, never dropped (dropping forgives the debt and keeps the item)
	local s = save(0)
	s.ish = { own = { pickup = 1 }, val = { pickup = 1 }, st = {}, pl = 0, fin = { { k = "pickup", n = 1, left = 1e20, pay = 5 }, { k = "pickup", n = 1, left = math.huge, pay = 5 } } }
	B.Ish(s)
	check("finance left >= 1e15 clamped, kept", #s.ish.fin == 2 and s.ish.fin[1].left == 1e15 and s.ish.fin[2].left == 1e15, #s.ish.fin)
	check("clamped deal still blocks the sale", not (act(s, "isell", "pickup")))
end
do
	-- Freight Rush live at the update: old saves have evt.le = 0, lifetime contract earnings must not score at once
	local rushT
	for h = 0, 24 * 7 * 12 do
		local t = 1.8e9 + h * 3600
		local c = B.EvCur(t)
		if c and c.e.k == "rush" then
			rushT = t
			break
		end
	end
	assert(rushT, "no Freight Rush week found")
	clock = rushT
	local w = tostring(B.EvCur(rushT).w)
	local s = save(0)
	s.logi = oldLogi(40e6)
	s.evt = { s = {}, paid = {}, log = {}, le = 0 }
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: no lifetime score on first tick", (s.evt.s[w] or 0) == 0, s.evt.s[w])
	s.logi.earned += 50000
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: new earnings score", near(s.evt.s[w] or 0, 50), s.evt.s[w])
	s.evt.le = 40e6
	s.logi.earned = 40e6 + 50000 + 3000
	B.Tick(s, {}, { now = rushT, hours = 1 })
	check("rush: reset runs once", near(s.evt.s[w] or 0, 50 + 53), s.evt.s[w])
	clock = nil
end

-- wave 14: item storage (web ishMove, ishLoc, ishSell storage step)
do
	local s = save(1e9)
	s.shops = { { k = "trucking", city = 3 }, { k = "trucking", city = 5 } }
	s.ish = { own = { tractor = 3, pickup = 1 }, val = { tractor = 300, pickup = 1 }, st = {}, pl = 0 }
	check("store: vehicles not storable", B.IshMove(s, "pickup", nil, 3) == "Nothing to move")
	check("store: needs a hub", B.IshMove(s, "tractor", nil, 9) == "Buy a Trucking company there first")
	check("store: one in 3", B.IshMove(s, "tractor", nil, 3) == "" and B.IshStored(s, "tractor") == 1)
	B.IshMove(s, "tractor", nil, 3)
	B.IshMove(s, "tractor", nil, 5)
	check("store: all stored", B.IshMove(s, "tractor", nil, 5) == "All units are already stored" and B.IshStored(s, "tractor") == 3)
	check("store: not stored there", B.IshMove(s, "tractor", 9, 3) == "Not stored there")
	check("store: move 3 -> 5", B.IshMove(s, "tractor", 3, 5) == "" and B.IshLoc(s, "tractor")["5"] == 2 and B.IshLoc(s, "tractor")["3"] == 1)
	local ok = act(s, "isell", "tractor")
	check("store: sell takes the last sent city", ok and B.IshLoc(s, "tractor")["5"] == 1 and B.IshLoc(s, "tractor")["3"] == 1, B.IshLocTxt(s, "tractor"))
	s.shops = { { k = "trucking", city = 3 } }
	check("store: lost hub no longer counts", B.IshStored(s, "tractor") == 1)
	check("store: act imove", (act(s, "imove", "tractor", nil, 3)) == true and B.IshStored(s, "tractor") == 2)
	act(s, "isell", "tractor")
	act(s, "isell", "tractor")
	check("store: sold out clears", s.ish.loc.tractor == nil)
	check("store: bad input", (act(s, "imove", {}, "x", "y")) == false)
end
print(("ishop: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("ishop tests failed")
end

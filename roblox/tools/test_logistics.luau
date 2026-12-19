-- Stub tests for Carriers dispatch policy and logistics-center sales (plan task 16; web TPOL 6387, hubPol 6430, trPick 6445,
-- runLogi 6447, lcRep 15453, lcDay 15454, lcSell 15465, lcMkt 15470) in Logistics.lua and LogiCenter.lua.
-- The modules read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in as arguments
-- and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_logistics.luau -a "$(cat roblox/src/shared/Logistics.lua)" "$(cat roblox/src/shared/LogiCenter.lua)" "$(cat roblox/src/server/Main.server.lua)" "$(cat roblox/src/shared/Sites.lua)"
local logiSrc, lcSrc, serverSrc, sitesSrc = ...
if type(serverSrc) == "string" and type(sitesSrc) == "string" then
	serverSrc = serverSrc .. "\n" .. sitesSrc -- the logistics-center handlers live in Shared/Sites.lua
end
assert(type(logiSrc) == "string" and #logiSrc > 1000 and type(lcSrc) == "string" and #lcSrc > 500, "pass Logistics.lua and LogiCenter.lua sources (see header)")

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
local function near(a, b, e)
	return math.abs(a - b) < (e or 1e-6)
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local fakeMath = setmetatable({
	random = function(a, b)
		if a == nil then
			return 0.99 -- never late, never stolen
		end
		return b or a
	end,
}, { __index = math })
local Research = { VehSpd = function() return 1 end }
local Retail = { RIVALS = { { n = "Carrier One" }, { n = "Carrier Two" } } }
local feeLog = {}
function Retail.RivalFee(s, i, fee) -- the rule itself is checked against the real Retail.lua in test_sites.luau
	table.insert(feeLog, { i, fee })
end
local Fleet = {
	Tpu = function() return 1 end,
	Km = function() return 1000 end,
	Landmass = function() return 1 end,
	HireM = function() return 1 end,
	SlotCap = function() return 5 end,
	ShopTrucks = function() return 0 end,
	ShopSpd = function() return 1 end,
	Inv = function(s, ci)
		s.inv = s.inv or {}
		s.inv[tostring(ci)] = s.inv[tostring(ci)] or {}
		return s.inv[tostring(ci)]
	end,
	HasWh = function() return true end,
	Room = function() return 1e9 end,
}
local Economy = {
	PRICE = { 0.6, 0.8, 1, 1.35, 1.8 },
	SellPrice = function(g, c)
		return Data.Goods[g].price * 0.9
	end,
}
local Shared = { WaitForChild = function(_, n) return n end }
local function load(src, name, mods)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, math = fakeMath }, { __index = getfenv(1) })
	env.require = function(n)
		local m = mods[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f = assert(loadstring(src, name))
	setfenv(f, env)
	return f()
end
local L = load(logiSrc, "Logistics", { GameData = Data, Research = Research, Retail = Retail, Fleet = Fleet })
local SMstub = {
	Lv = function() return 1 end,
	S = function(s, ci) return s.smkt[tostring(ci)] end,
	Cap = function() return 30 end,
}
local LC = load(lcSrc, "LogiCenter", {
	GameData = Data,
	Fleet = Fleet,
	Economy = Economy,
	Staff = { WhK = function() return 1 end, Has = function(s, k) return (s.heads or {})[k] == true end },
	Sites = { GovWhy = function(s, g) return (g == "launches" or not s.govok) and "no government buyer" or nil end },
	Gov = { SiteLaw = function() return 1 end },
	Supermarket = SMstub,
	LcOps = { Log = function() end, Day = function() return 1, 0 end, Install = function() end, Drop = function() end, Tick = function() end }, -- wave 6: staff / contracts (tested in test_lcops.luau)
	Civil = { Unh = function() return false end },
})

for _, n in ipairs({ "HubPol", "Pick", "SetPol" }) do
	check("Logistics." .. n .. " exists", type(L[n]) == "function")
end
for _, n in ipairs({ "Rep", "Sell", "Mkt" }) do
	check("LogiCenter." .. n .. " exists", type(LC[n]) == "function")
end
check("TPOL has the 5 web policies in order", type(L.TPOL) == "table" and #L.TPOL == 5 and L.TPOL[1][1] == "off" and L.TPOL[2][1] == "pay" and L.TPOL[3][1] == "rate" and L.TPOL[4][1] == "near" and L.TPOL[5][1] == "fast")
if fail > 0 then
	-- wave 14: LCVEH ride-on vehicles (web lcBuy "veh", lcShopP) and the auto-sorter order (web lcAdd with L.upg.sort)
do
	local P = Economy.PRICE[Data.Cities[1].size or 3]
	local s = { cash = 1e6, lc = { ["1"] = { lv = 1, inv = { wheat = 5, bread = 3, steel = 1 }, upg = {}, log = {} } } }
	check("veh: no center", LC.Veh(s, 2, "buy", "jack") == false)
	check("veh: unknown", LC.Veh(s, 1, "buy", "tank") == false)
	check("veh: walking speed 1", LC.RideSp(s, 1) == 1)
	check("veh: buy jack at city price", LC.Veh(s, 1, "buy", "jack") == true and s.cash == 1e6 - math.floor(15000 * P + 0.5) and s.lc["1"].ride == "jack")
	check("veh: jack speed 1.6", LC.RideSp(s, 1) == 1.6)
	check("veh: owned twice refused", LC.Veh(s, 1, "buy", "jack") == false)
	check("veh: spent counted", s.lc["1"].spent == math.floor(15000 * P + 0.5))
	check("veh: ride unowned refused", LC.Veh(s, 1, "ride", "cart") == false)
	check("veh: walk", LC.Veh(s, 1, "ride", "") == true and LC.RideSp(s, 1) == 1)
	local poor = { cash = 1, lc = { ["1"] = { lv = 1, inv = {}, upg = {}, log = {} } } }
	check("veh: cash short", LC.Veh(poor, 1, "buy", "cart") == false and poor.cash == 1)
	check("upg list has led and sort", LC.UPGK.led ~= nil and LC.UPGK.sort ~= nil)
	local o = LC.Order(s, 1)
	check("order by name without sorter", #o == 3 and o[1] == "bread")
	s.lc["1"].upg.sort = 1
	o = LC.Order(s, 1)
	local T = { raw = 0, mid = 1, fin = 2 }
	local ok = true
	for i = 2, #o do
		if T[Data.Goods[o[i - 1]].tier] > T[Data.Goods[o[i]].tier] then
			ok = false
		end
	end
	check("sorter files raw, parts, finished", ok and Data.Goods[o[1]].tier == "raw")
end
print(("logistics: %d passed, %d failed"):format(pass, fail))
	error("logistics API missing")
end

-- ---------- dispatch policy ----------
local HUB, OTHER = 1, 2
local function mkState(dispatch)
	local s = { cash = 0, shops = { { k = "trucking", city = HUB, level = 1 } } }
	local l = L.LG(s)
	l.up.dispatch = dispatch and 1 or nil
	l.trucks = 2
	l.last = { [tostring(HUB)] = clock } -- no new offers this tick
	-- a: best pay, long; b: nearest and quickest, low pay; c: best pay per hour
	l.offers = {
		{ id = 1, ri = 1, from = HUB, to = OTHER, km = 3000, tons = 30, g = "steel", pay = 90000, exp = clock + 600 },
		{ id = 2, ri = 1, from = HUB, to = OTHER, km = 200, tons = 30, g = "steel", pay = 4000, exp = clock + 600 },
		{ id = 3, ri = 2, from = HUB, to = OTHER, km = 900, tons = 30, g = "steel", pay = 60000, exp = clock + 600 },
	}
	return s
end
do
	local s = mkState(true)
	check("pay picks the best pay", L.Pick(s, HUB, "pay").id == 1)
	check("near picks the nearest", L.Pick(s, HUB, "near").id == 2)
	check("fast picks the quickest", L.Pick(s, HUB, "fast").id == 2)
	check("rate picks the best pay per hour", L.Pick(s, HUB, "rate").id == 3, L.Pick(s, HUB, "rate").id)
	check("off picks nothing", L.Pick(s, HUB, "off") == nil)
	check("other city has nothing to pick", L.Pick(s, OTHER, "pay") == nil)
	check("default with dispatch is Best pay", L.HubPol(s, HUB) == "pay")
	L.HB(s, HUB).pol = "bogus"
	check("unknown policy falls back to default", L.HubPol(s, HUB) == "pay")
	check("default without dispatch is Manual", L.HubPol(mkState(false), HUB) == "off")
end
do -- SetPol validation
	local s = mkState(false)
	local ok = L.SetPol(s, HUB, "near")
	check("SetPol refused without Dispatch software", not ok)
	s = mkState(true)
	check("SetPol refused for a city that is not a hub", not (L.SetPol(s, OTHER, "near")))
	check("SetPol refused for an unknown policy", not (L.SetPol(s, HUB, "steal")))
	check("SetPol refused for a non-string policy", not (L.SetPol(s, HUB, 5)))
	check("SetPol accepts a known policy", (L.SetPol(s, HUB, "near")) and L.HubPol(s, HUB) == "near")
end
do -- Run: the policy only chooses which job; pay is untouched
	local s = mkState(true)
	L.SetPol(s, HUB, "near")
	s.logi.trucks = 1
	L.Run(s)
	local j = s.logi.jobs[1]
	check("near policy took the nearest job", #s.logi.jobs == 1 and j.id == 2, j and j.id)
	check("pay unchanged by policy", j and j.pay == 4000)
	check("cash unchanged at dispatch", s.cash == 0)
	s = mkState(true)
	L.SetPol(s, HUB, "off")
	L.Run(s)
	check("manual hub takes nothing", #s.logi.jobs == 0 and #s.logi.offers == 3)
	s = mkState(true)
	L.Run(s)
	check("default pay policy fills both trucks by pay", #s.logi.jobs == 2 and s.logi.jobs[1].id == 1 and s.logi.jobs[2].id == 3)
	s = mkState(true)
	s.logi.auto = false
	L.Run(s)
	check("master switch off takes nothing", #s.logi.jobs == 0)
	s = mkState(false)
	L.Run(s)
	check("no dispatch software takes nothing", #s.logi.jobs == 0)
end

-- ---------- logistics-center sales ----------
local CI = 1
local function lcState()
	return { cash = 100, days = 7, lc = { [tostring(CI)] = { lv = 1, inv = { steel = 100, launches = 2 }, rx = true, upg = {} } } }
end
do
	local s = lcState()
	local px = Economy.SellPrice("steel")
	local v = LC.Sell(s, CI, "steel", 25)
	check("sell pays the server price x q", near(v, px * 25) and near(s.cash, 100 + px * 25), v)
	check("sell removes the goods", near(s.lc["1"].inv.steel, 75))
	check("report counts the sale", near(s.lc["1"].rep.sold, px * 25) and s.lc["1"].rep.d == 7)
	local v2 = LC.Sell(s, CI, "steel", 1e9)
	check("sell clamps to what is stored", near(v2, px * 75) and s.lc["1"].inv.steel == nil, v2)
	local c0 = s.cash
	check("selling again pays nothing", LC.Sell(s, CI, "steel", 10) == 0 and s.cash == c0)
	check("gov goods have no buyer here", LC.Sell(s, CI, "launches", 1) == 0 and s.lc["1"].inv.launches == 2 and s.cash == c0)
	check("NaN refused", LC.Sell(s, CI, "launches", 0 / 0) == 0)
	s.lc["1"].inv.steel = 10
	check("negative refused", LC.Sell(s, CI, "steel", -5) == 0 and s.lc["1"].inv.steel == 10 and s.cash == c0)
	check("zero refused", LC.Sell(s, CI, "steel", 0) == 0)
	check("unknown good refused", LC.Sell(s, CI, "gold_bars", 1) == 0)
	check("no center refused", LC.Sell(s, 2, "steel", 1) == 0 and s.cash == c0)
end
do -- day report rotation
	local s = lcState()
	local L0 = s.lc["1"]
	L0.inv.beef = 100
	LC.Sell(s, CI, "steel", 10)
	local sold = L0.rep.sold
	LC.Day(s, {})
	check("yesterday's report moved to prev", L0.prev and near(L0.prev.sold, sold) and L0.prev.d == 7)
	check("new report keyed to the new day", L0.rep and L0.rep.d == 8 and L0.rep.sold == 0)
	check("spoilage recorded", L0.rep.sp > 0, L0.rep.sp)
	s.days = 8
	LC.Sell(s, CI, "steel", 1)
	check("sale on the new day adds to the same report", L0.rep.d == 8 and L0.rep.sold > 0)
	for d = 9, 40 do
		s.days = d - 1
		LC.Day(s, {})
	end
	check("history keeps 14 days", #L0.hist == 14)
	local old = { lv = 1, inv = { steel = 5 }, upg = {} } -- an old save: no rep/prev/hist
	s.lc["2"] = old
	LC.Day(s, {})
	check("old save gets a report and no prev", old.rep and old.prev == nil)
end
do -- player-market listings from this center
	local s = lcState()
	s.pmk = { esc = { a = { k = "gd", c = CI, g = "steel", q = 5, px = 700, src = "lc" }, b = { k = "gd", c = 2, g = "steel", q = 5, px = 700, src = "lc" }, d = { k = "ore", c = CI, g = "he3", q = 1, px = 9, src = "wh" } } }
	local mk = LC.Mkt(s, CI)
	check("lists only this center's lc lots", #mk == 1 and mk[1].g == "steel" and mk[1].q == 5 and mk[1].p == 700)
	check("empty when nothing listed", #LC.Mkt(lcState(), CI) == 0)
end

-- ---------- server wiring ----------
-- ---------- wave 2: forklift jobs, center sale value, Warehouse Manager keep-at and supermarket unload, government goods ----------
do
	local P = Economy.PRICE[Data.Cities[1].size or 3]
	local s = { cash = 0, lc = { ["1"] = { lv = 2, inv = { steel = 500 }, upg = {} } } }
	local pays = {}
	for i = 1, 5 do
		local p = LC.JobDone(s, 1, nil, 7)
		pays[i] = p
	end
	check("3 full-pay jobs a day", pays[1] == math.floor(1500 * P + 0.5) and pays[3] == pays[1], pays[1])
	check("then -30% per job", pays[4] == math.floor(1500 * P * 0.7 + 0.5) and pays[5] == math.floor(1500 * P * 0.49 + 0.5), pays[4])
	check("new day resets the job count", LC.JobPay(s, 1, 8) == pays[1])
	local c0 = s.cash
	local _, msg = LC.JobDone(s, 1, "steel", 9)
	check("a job ships one pallet (a quarter bay)", s.lc["1"].inv.steel == 450 and s.cash > c0 + pays[1], msg)
	check("sale value: half of build + expansion + upgrades", LC.SellV(s, 1) == math.floor((LC.Cost(1) + LC.UpCost(1, 1)) * 0.5 + 0.5))
	s.lc["1"].spent = 1000
	check("sale value counts upgrade spend", LC.SellV(s, 1) == math.floor((LC.Cost(1) + LC.UpCost(1, 1) + 1000) * 0.5 + 0.5))
	-- keep-at needs the Warehouse Manager head
	local k = { cash = 0, lc = { ["1"] = { lv = 1, inv = {}, upg = {}, keep = { steel = 40 } } }, inv = { ["1"] = { steel = 100 } } }
	local lg = {}
	LC.KeepTick(k, lg)
	check("no head: no refill", (k.lc["1"].inv.steel or 0) == 0)
	k.heads = { wh = true }
	LC.KeepTick(k, lg)
	check("keep-at refills from the depot", k.lc["1"].inv.steel == 40 and k.inv["1"].steel == 60 and #lg == 1)
	-- supermarket unload: only what the shelves can still use
	local m = { cash = 0, heads = { wh = true }, lc = { ["1"] = { lv = 1, inv = { bread = 100 }, upg = {} } }, inv = { ["1"] = { bread = 5 } }, smkt = { ["1"] = { ls = { "bread" }, sh = { bread = 10 } } } }
	LC.SmUnload(m, {})
	check("unload what the shelves can use", m.inv["1"].bread == 20 and m.lc["1"].inv.bread == 85, m.inv["1"].bread)
	-- government goods: govOK only
	local gv = { cash = 0, lc = { ["1"] = { lv = 1, inv = { armored = 2 }, upg = {} } } }
	check("gov goods refused without govOK", LC.Sell(gv, 1, "armored", 1) == 0 and gv.lc["1"].inv.armored == 2)
	gv.govok = true
	check("gov goods sell at the fixed price", LC.Sell(gv, 1, "armored", 1) == Data.Goods.armored.price and gv.lc["1"].inv.armored == 1)
end

if type(serverSrc) == "string" and #serverSrc > 1000 then
	check("server sells from the center through LC.Sell", serverSrc:find("LC.Sell(s, ci, g,", 1, true) ~= nil)
	check("server only accepts the web shares", serverSrc:find('f ~= nil and f ~= 0.25 and f ~= 1', 1, true) ~= nil)
	check("server has the forklift job handler", serverSrc:find("function handlers.lcjob", 1, true) ~= nil and serverSrc:find("Sites.JOB_GAP", 1, true) ~= nil)
	check("server sells the center when empty", serverSrc:find("function handlers.lcsell", 1, true) ~= nil and serverSrc:find('"Empty it first"', 1, true) ~= nil)
	check("server has the hubpol handler", serverSrc:find("function handlers.hubpol", 1, true) ~= nil and serverSrc:find("Logistics.SetPol(s, ci, p)", 1, true) ~= nil)
	check("old inline full-stack sale is gone", serverSrc:find("L.inv[g] = nil\n\t\ts.cash += v", 1, true) == nil)
end

do -- wave 16: web hire (6483): the carrier fee goes to that rival's company
	local s = { cash = 1e9, inv = { ["1"] = { steel = 50 } }, lg = nil }
	local ok = L.Hire(s, 2, 1, 2, "steel", 50)
	check("hire ok", ok)
	check("hire credits the rival with the fee", #feeLog == 1 and feeLog[1][1] == 2 and feeLog[1][2] == 1e9 - s.cash, feeLog[1] and feeLog[1][2])
end
print(("logistics: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("logistics tests failed")
end

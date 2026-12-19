-- Stub tests for the Space manager (plan task 29b; web colMgr 14759, colMgrLog/colMgrRep/colMgrPorts/colMgrBuyAt 14753-14757,
-- colMgrReport 14782, COLCFG.mgr 14518, ofSpFee 12408, OFD "space" 12342) in Shared/Colony.lua and the Space head in Shared/Staff.lua.
-- Colony.lua and Staff.lua read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed in
-- as arguments and loaded with loadstring + setfenv into a stub environment (Economy, Civil, Research and Fleet stubbed; fake clock).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_spacemgr.luau -a "$(cat roblox/src/shared/Colony.lua)" "$(cat roblox/src/shared/Staff.lua)"
local colSrc, staffSrc = ...
assert(type(colSrc) == "string" and #colSrc > 1000 and type(staffSrc) == "string" and #staffSrc > 1000, "pass Colony.lua and Staff.lua sources as arguments (see header)")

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

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function()
		return clock
	end,
}, { __index = os })
local CITYF = {} -- per-city price factor for the Economy stub
local Stubs = {
	GameData = Data,
	Economy = {
		CityF = function(g, city)
			for i, c in ipairs(Data.Cities) do
				if c == city then
					return CITYF[i] or 1
				end
			end
			return 1
		end,
		BuyPrice = function(g) -- Config.BuyMarkup 1.15
			return Data.Goods[g].price * 1.15
		end,
		SellPrice = function(g, city) -- Config.SellSpread 1.0 x CityF
			for i, c in ipairs(Data.Cities) do
				if c == city then
					return Data.Goods[g].price * (CITYF[i] or 1)
				end
			end
			return Data.Goods[g].price
		end,
	},
	Civil = {
		Unh = function(s, ci, now)
			local u = s.unh and s.unh[tostring(ci)]
			return u ~= nil and u > (now or clock)
		end,
	},
	Research = {
		Has = function(s, k)
			return s.tech ~= nil and s.tech[k] == true
		end,
	},
	Fleet = {
		Inv = function(s, ci)
			s.inv = s.inv or {}
			s.inv[tostring(ci)] = s.inv[tostring(ci)] or {}
			return s.inv[tostring(ci)]
		end,
		Room = function(s, ci)
			return s.room or 1e12
		end,
		Tpu = function(g)
			local t = Data.Tpu and Data.Tpu[g]
			return (t and t > 0) and t or 1
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local function load(src, name)
	local env = setmetatable({ script = { Parent = Shared }, os = fakeOs, warn = function(...)
		print("WARN", ...)
	end }, { __index = getfenv(1) })
	env.require = function(n)
		local m = Stubs[n]
		assert(m ~= nil, "unstubbed module " .. tostring(n))
		return m
	end
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
Stubs.Staff = load(staffSrc, "Staff")
local CO = load(colSrc, "Colony")
local St = Stubs.Staff

check("Space manager API exists", type(CO.Mgr) == "function" and type(CO.MgrAct) == "function" and type(CO.MgrS) == "function" and type(St.SpFee) == "function")
if not (type(CO.Mgr) == "function" and type(CO.MgrAct) == "function" and type(St.SpFee) == "function") then
	print(("spacemgr: %d passed, %d failed"):format(pass, fail))
	error("tests failed")
end

local P = Data.Goods
local function colony(i, sup, crewTo)
	return { s = i, c = "Canada", lv = 1, sup = sup, supAt = clock, ore = 0, gar = { armored = 0, drones = 0 }, up = { dome = 0, driver = 0, lab = 0, turret = 0 }, tour = 0, crewTo = crewTo or 0 }
end
local function save(cash, cols, launches)
	return {
		cash = cash,
		pol = { r = 1, c = "Canada" },
		tech = { lunar = true },
		biz = { { op = "spaceport", city = 1 } },
		wh = { ["1"] = 0, ["2"] = 0 },
		inv = { ["1"] = { launches = launches or 5 } },
		col = { ms = {}, list = cols, seq = 0, tourists = 0 },
	}
end
local function sends(s, t)
	local n = 0
	for _, m in ipairs(s.col.ms) do
		if not m.ret and m.t == t then
			n += 1
		end
	end
	return n
end

-- Space head perk (web ofSpFee)
do
	local s = { cash = 0 }
	check("no Space head: +10% / +25%", St.SpFee(s, 0.1) == 0.1 and St.SpFee(s, 0.25) == 0.25)
	s.off = { d = { space = { nm = "A B", at = clock } } }
	local a, b = St.SpFee(s, 0.1), St.SpFee(s, 0.25)
	check("Space head level 1: +5% / +15%", near(a, 0.05) and near(b, 0.15), a .. " " .. b)
	s.off.d.space.at = clock - 4 * 24 * 3600 -- level 5 (perk x2)
	check("level 5 never below 0", St.SpFee(s, 0.1) >= 0 and near(St.SpFee(s, 0.1), 0) and near(St.SpFee(s, 0.25), 0.05))
	check("Space desk in the office list", St.BY.space ~= nil and St.BY.space[4] == 8000)
end

-- old saves: nothing is created or run
do
	local s = save(1e9, { colony(1, 5) })
	CO.Tick(s, {}, function(ci)
		return Stubs.Fleet.Inv(s, ci)
	end)
	check("old save: no manager made by the tick", s.col.mgr == nil and s.cash == 1e9 and #s.col.ms == 0)
	local m = CO.MgrS({ col = { ms = {}, list = {}, mgr = { on = 1, keep = 0 / 0, log = { { t = 1, txt = "x" }, "junk", { t = "y" } }, rep = { t = 5, crew = 0 / 0 } } } })
	check("corrupt fields get defaults", m.keep == 1e7 and #m.log == 1 and m.rep.crew == 0 and m.crew == 1 and m.supply == 1 and m.stock == 1 and m.sell == 0)
end

-- settings through the colony remote (Send with mission "mgr"); explicit values are idempotent
do
	local s = save(0, {})
	local ok = CO.Send(s, nil, "mgr", nil, nil, true, "on", 1)
	check("turn on via Send", ok and s.col.mgr.on == 1)
	CO.Send(s, nil, "mgr", nil, nil, true, "on", 1)
	check("on twice stays on", s.col.mgr.on == 1)
	check("sell off -> on", CO.MgrAct(s, "sell", true) and s.col.mgr.sell == 1)
	check("bad keep refused", not CO.MgrAct(s, "keep", "nan") and not CO.MgrAct(s, "keep", -5) and not CO.MgrAct(s, "keep", math.huge) and s.col.mgr.keep == 1e7)
	check("keep set and capped", CO.MgrAct(s, "keep", 1e20) and s.col.mgr.keep == 1e15)
	check("bad hub refused", not CO.MgrAct(s, "hub", 99999) and s.col.mgr.hub == nil)
	check("hub set / cleared", CO.MgrAct(s, "hub", 1) and s.col.mgr.hub == 1 and CO.MgrAct(s, "hub", "") and s.col.mgr.hub == nil)
	check("unknown setting refused", not CO.MgrAct(s, "cash", 5) and not CO.MgrAct(s, {}, 1))
end

-- stock at +10% and send crew + supply
local need = (120 * P.bread.price + 60 * P.medicine.price + 500 * P.fuel.price)
do
	local s = save(1e9, { colony(1, 5) })
	local m = CO.MgrS(s)
	m.on = 1
	local out = {}
	CO.Mgr(s, clock, function(ci)
		return Stubs.Fleet.Inv(s, ci)
	end, out)
	check("bought cargo at market +10%", near(1e9 - s.cash, need * 1.1), 1e9 - s.cash)
	check("crew and supply sent", sends(s, "crew") == 1 and sends(s, "supply") == 1)
	local inv = s.inv["1"]
	check("launches and cargo taken by the sends", inv.launches == 3 and inv.bread == 120 - 60 and inv.medicine == 60 - 30 and inv.fuel == 500 - 250, inv.bread)
	check("report counts", m.rep.crew == 1 and m.rep.sup == 1 and near(m.rep.spent, need * 1.1))
	check("status running", m.st == "Running", m.st)
	check("send news lines", #out == 2 and out[1]:find("Space manager") ~= nil)
	-- next pass: missions are in flight, no double sends; stock tops up only what is missing
	local c1 = s.cash
	CO.Mgr(s, clock + 20, function(ci)
		return Stubs.Fleet.Inv(s, ci)
	end)
	check("no duplicate missions", sends(s, "crew") == 1 and sends(s, "supply") == 1)
	check("tops up only the missing cargo", near(c1 - s.cash, (60 * P.bread.price + 30 * P.medicine.price + 250 * P.fuel.price) * 1.1), c1 - s.cash)
end

-- Space head: +5%
do
	local s = save(1e9, { colony(1, 5) })
	s.off = { d = { space = { nm = "A B", at = clock } } }
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	check("Space head +5% floored at 0.95 x the Buy button", near(1e9 - s.cash, need * 1.15 * 0.95), 1e9 - s.cash)
end
-- wave 14: web ofSav("space", q x (full - u)): the Space head's saving goes into the Office tally
do
	local s = save(1e9, { colony(1, 5) })
	s.off = { d = { space = { nm = "A B", at = clock } } }
	CO.MgrS(s).on = 1
	local b = CO.MgrBuyAt(s, 1, "bread", clock)
	check("full price without the head >= price with it", b.full >= b.u and b.full > 0, b.full)
	CO.Mgr(s, clock)
	local sv = s.off.d.space.sv
	check("space saving tallied", type(sv) == "table" and sv.v > 0 and near(sv.v, need * (1.1 - 1.15 * 0.95)), sv and sv.v)
	local s2 = save(1e9, { colony(1, 5) })
	CO.MgrS(s2).on = 1
	CO.Mgr(s2, clock)
	check("no head: no tally", s2.off == nil or s2.off.d == nil or s2.off.d.space == nil)
end

-- price floor: never below 0.95 x Buy button, never below the best sell price anywhere (no buy-then-resell loop)
do
	local s = save(1e9, { colony(1, 5) })
	s.off = { d = { space = { nm = "A B", at = clock - 4 * 24 * 3600 } } } -- level 5 head: fee 0
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	check("fee 0 still pays 0.95 x Buy button", near(1e9 - s.cash, need * 1.15 * 0.95), 1e9 - s.cash)
	CITYF[3] = 1.3 -- a big city that pays 1.3x for these goods
	local profit = false
	for _, g in ipairs({ "bread", "medicine", "fuel" }) do
		local b = CO.MgrBuyAt(s, 1, g, clock)
		local best = 0
		for _, city in ipairs(Data.Cities) do
			best = math.max(best, Stubs.Economy.SellPrice(g, city))
		end
		check("unit price >= 0.95 x Buy button (" .. g .. ")", b.u >= Stubs.Economy.BuyPrice(g) * 0.95 - 1e-9, b.u)
		check("unit price >= sell price here (" .. g .. ")", b.u >= Stubs.Economy.SellPrice(g, Data.Cities[1]) - 1e-9, b.u)
		if best - b.u > 1e-9 then
			profit = true
		end
	end
	check("loop: manager buy then sell at the best city never profits", not profit)
	-- the same through a full run: what the stock is worth at the best city never exceeds what was paid
	local s2 = save(1e9, { colony(1, 5) })
	CO.MgrS(s2).on = 1
	CO.Mgr(s2, clock)
	local paid, worth = 1e9 - s2.cash, 0
	for _, g in ipairs({ "bread", "medicine", "fuel" }) do
		worth += 2 * ({ bread = 60, medicine = 30, fuel = 250 })[g] * P[g].price * 1.3
	end
	check("loop through Mgr: resale at 1.3x city <= paid", worth <= paid + 1e-6, paid - worth)
	CITYF[3] = nil
end

-- depot room: the manager buys no more than fits, like the Buy button
do
	local s = save(1e9, { colony(1, 5) })
	s.room = 10
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	local inv = s.inv["1"]
	for _, g in ipairs({ "bread", "medicine", "fuel" }) do
		check("depot room caps " .. g, (inv[g] or 0) * Stubs.Fleet.Tpu(g) <= 10 + 1e-9, inv[g])
	end
	check("room-capped: spent less than the full stock", 1e9 - s.cash < need * 1.1 - 1)
	s.room = 0
	local c1 = s.cash
	s.inv["1"].bread = 0
	CO.Mgr(s, clock + 20)
	check("full depot: nothing bought", s.cash == c1)
end

-- cash reserve: never spends below keep
do
	local keep = 1e7
	local s = save(keep + 1000, { colony(1, 5) })
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	check("never below the reserve", s.cash >= keep and s.cash <= keep + 1000)
	check("out of cash status and log", s.col.mgr.st == "Out of cash reserve" and s.col.mgr.log[1].txt:find("Out of cash reserve") ~= nil, s.col.mgr.st)
	local s2 = save(5, { colony(1, 5) })
	CO.MgrS(s2).on = 1
	CO.MgrS(s2).keep = 0
	CO.Mgr(s2, clock)
	check("cash never negative", s2.cash >= 0 and s2.cash <= 5)
end

-- far: the spaceport city is uninhabitable, so buy at the nearest other depot city +25%, never below the local price
do
	local s = save(1e9, { colony(1, 5) })
	s.unh = { ["1"] = clock + 1000 }
	CITYF[2], CITYF[1] = 0.5, 1
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	check("space freight at +25%, floored at the local price", near(1e9 - s.cash, need * 1.25), 1e9 - s.cash)
	check("freight log line", s.col.mgr.log[#s.col.mgr.log].txt:find("space freight") ~= nil or s.col.mgr.log[2].txt:find("space freight") ~= nil)
	CITYF[2], CITYF[1] = nil, nil
	s.wh = { ["1"] = 0 }
	local c1 = s.cash
	s.inv["1"].bread = 0
	CO.Mgr(s, clock + 30)
	check("no market: nothing bought", s.cash == c1 and s.col.mgr.log[1].txt ~= nil)
end

-- auto-sell: only ore held in spaceport depots, stacks over 20, at the broker price
do
	local s = save(0, {})
	s.inv["1"].lice = 25.7
	s.inv["1"].ilm = 20
	s.inv["9"] = { he3 = 1000 }
	local m = CO.MgrS(s)
	m.on, m.sell = 1, 1
	CO.Mgr(s, clock)
	check("sold the stack over 20", near(s.cash, 25 * P.lice.price * 0.85) and near(s.inv["1"].lice, 0.7), s.cash)
	check("20 or less kept", s.inv["1"].ilm == 20)
	check("non-spaceport depot untouched", s.inv["9"].he3 == 1000)
	check("sold counted", near(m.rep.sold, 25 * P.lice.price * 0.85) and m.rep.ore == 25)
	local c1 = s.cash
	CO.Mgr(s, clock + 20)
	check("nothing sold twice", s.cash == c1)
	m.sell = 0
	s.inv["1"].lice = 500
	CO.Mgr(s, clock + 40)
	check("auto-sell off: kept", s.inv["1"].lice == 500)
end

-- bounded: at most 6 sends a tick
do
	local cols = {}
	for i = 1, 10 do
		table.insert(cols, colony(i, 1))
	end
	local s = save(1e12, cols, 100)
	CO.MgrS(s).on = 1
	CO.Mgr(s, clock)
	local n = sends(s, "crew") + sends(s, "supply")
	check("max 6 sends a tick", n == 6, n)
end

-- gates
do
	local s = save(1e9, { colony(1, 5) })
	CO.MgrS(s).on = 1
	s.pol = nil
	CO.Mgr(s, clock)
	check("no office: paused, nothing spent", s.cash == 1e9 and s.col.mgr.st:find("Paused") ~= nil)
	s.pol = { r = 1, c = "Canada" }
	s.tech = {}
	CO.Mgr(s, clock)
	check("no lunar research: off", s.cash == 1e9 and s.col.mgr.st:find("Lunar") ~= nil)
	s.tech = { lunar = true }
	s.inv["1"].launches = 0
	CO.Mgr(s, clock)
	check("no launches: waiting, nothing spent", s.cash == 1e9 and s.col.mgr.st == "Waiting for launches (0 ready)")
end

-- log: 20 lines, same line refreshes; report rolls over after 24 h
do
	local m = CO.MgrS({ col = { ms = {}, list = {} } })
	for i = 1, 30 do
		CO.MgrLog(m, "line " .. i, clock)
	end
	check("log capped at 20", #m.log == 20 and m.log[1].txt == "line 30")
	CO.MgrLog(m, "line 30", clock + 10)
	check("same line refreshes", #m.log == 20 and m.log[1].t == clock + 10)
	CO.MgrRep(m, "crew", 2, clock)
	local today, before = CO.MgrReport(m, clock + 86400)
	check("report rolls over (read-only)", today.crew == 0 and before and before.crew == 2 and m.rep.crew == 2)
	CO.MgrRep(m, "sup", 1, clock + 86400)
	check("rep rolls into prev", m.prev.crew == 2 and m.rep.sup == 1 and m.rep.crew == 0)
end

-- tick: runs every 20 s only
do
	local s = save(1e9, { colony(1, 5) })
	CO.MgrAct(s, "on", 1)
	local c1 = s.cash
	check("turning on runs at once", c1 < 1e9)
	s.inv["1"].bread = 0
	CO.Tick(s, {}, function(ci)
		return Stubs.Fleet.Inv(s, ci)
	end)
	check("tick within 20 s: no run", s.cash == c1)
	clock += 21
	CO.Tick(s, {}, function(ci)
		return Stubs.Fleet.Inv(s, ci)
	end)
	check("tick after 20 s: runs", s.cash < c1)
	-- toggling off and on again within 20 s does not run it again
	local c2 = s.cash
	s.inv["1"].bread = 0
	CO.MgrAct(s, "on", 0)
	CO.MgrAct(s, "on", 1)
	check("re-toggle within 20 s: no extra run", s.cash == c2 and s.col.mgr.on == 1, c2 - s.cash)
	clock += 21
	CO.MgrAct(s, "on", 0)
	CO.MgrAct(s, "on", 1)
	check("re-toggle after 20 s: runs", s.cash < c2)
end

print(("spacemgr: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

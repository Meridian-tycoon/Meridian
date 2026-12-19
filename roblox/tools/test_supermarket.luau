-- Stub tests for Shared/Supermarket.lua: fixtures (web SM_FX, SM_COLD, SM_PROD, SM_FX_REFUND, smAutoLay, smFxAdd, smFxSell, smFree, smGF)
-- and staff skill levels (web smSL, smPay, smTrainFee, smSkFx, smStaffF, smParts skill/mgr, smHour theft and 2nd restock).
-- Supermarket.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (fake script/require, controllable math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_supermarket.luau -a "$(cat roblox/src/shared/Supermarket.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Supermarket.lua source as an argument (see header)")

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
	return math.abs(a - b) < 1e-9
end

local R = { q = {} }
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #R.q > 0 and table.remove(R.q, 1) or 0.99
		if a == nil then
			return v
		end
		if b == nil then
			a, b = 1, a
		end
		return a + math.floor(v * (b - a + 1))
	end,
}, { __index = math })
local Economy = {
	PRICE = { 0.6, 0.8, 1, 1.35, 1.8 },
	BuyPrice = function()
		return 10
	end,
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath }, { __index = getfenv(1) })
env.require = function(n)
	if n == "GameData" then
		return Data
	elseif n == "Economy" then
		return Economy
	end
	error("unstubbed module " .. tostring(n))
end
local f, err = loadstring(src, "=Supermarket")
assert(f, err)
setfenv(f, env)
local SM = f()

-- a size-3 city (price factor 1)
local ci
for i, c in ipairs(Data.Cities) do
	if (c.size or 3) == 3 then
		ci = i
		break
	end
end
assert(ci, "no size-3 city")
local function store(extra)
	local s = { cash = 1e6, inv = {}, shops = { { k = "smkt", city = ci, level = 1 } }, hrs = 10 }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end
local function count(t, k)
	local n = 0
	for _, f in ipairs(t.lay) do
		if f.k == k then
			n += 1
		end
	end
	return n
end

-- 1. config copied from the web
check("fixture kinds", SM.FX.shelf.sl == 2 and SM.FX.fridge.cold == "f" and SM.FX.freezer.cold == "z" and SM.FX.endcap.sl == 1 and SM.FX.produce.cost == 5000)
check("fixture caps per tier", SM.TIER[1].fx == 10 and SM.TIER[2].fx == 18 and SM.TIER[3].fx == 30)
check("refund 50%", SM.FX_REFUND == 0.5)

-- 2. new store / old save: goods on free fixtures, cold goods in fridges and freezers
do
	local s = store()
	local t = SM.S(s, ci)
	-- first 12 goods: bread flour sugar rice pasta | beef pork chicken burgers (freezer) | cheese butter yoghurt (fridge)
	check("2 fridges", count(t, "fridge") == 2, count(t, "fridge"))
	check("2 freezers", count(t, "freezer") == 2, count(t, "freezer"))
	check("3 shelves", count(t, "shelf") == 3, count(t, "shelf"))
	check("12 goods still on sale", #t.ls == 12, #t.ls)
	local fz
	for _, x in ipairs(t.lay) do
		if x.k == "freezer" then
			fz = x
		end
		check("starter fixtures are free", x.pd == 0)
	end
	check("beef in a freezer", SM.GF(t, "beef") == 1)
	-- old save from before fixtures, with goods past the cap: they go back to the depot with their stock
	local o = store({ smkt = { [tostring(ci)] = { tier = 1, mk = 3, ls = {}, sh = {}, st = { cash = 2, stock = 1, sec = 0, mgr = 0 }, add = {}, ab = {}, mem = 0, pu = 0, pcd = 0, war = 0, wcd = 0, rv = 0.1, rep = {} } } })
	local ot = o.smkt[tostring(ci)]
	for _, g in ipairs(SM.G) do
		if Data.Goods[g] and not SM.COLD[g] and #ot.ls < 24 then
			table.insert(ot.ls, g)
			ot.sh[g] = 5
		end
	end
	SM.S(o, ci)
	check("old save capped at 10 fixtures", #ot.lay == 10, #ot.lay)
	check("20 goods fit", #ot.ls == 20, #ot.ls)
	local back = 0
	for _, q in pairs(o.inv[tostring(ci)] or {}) do
		back += q
	end
	check("leftover stock back to the depot", back == 20, back)
	check("conversion runs once", (function()
		local n = #ot.lay
		SM.S(o, ci)
		return #ot.lay == n
	end)())
end

-- 3. buy, cap, sell (50% of what was paid), free fixtures refund nothing
do
	local s = store()
	local t = SM.S(s, ci)
	local n0, c0 = #t.lay, s.cash
	local ok = SM.Act(s, ci, "fxbuy", "endcap")
	check("buy end-cap", ok and #t.lay == n0 + 1 and s.cash == c0 - 3000, s.cash)
	check("unknown fixture refused", (SM.Act(s, ci, "fxbuy", "rocket")) == false)
	check("non-string kind refused", (SM.Act(s, ci, "fxbuy", { 1 })) == false)
	SM.Act(s, ci, "fxbuy", "shelf")
	SM.Act(s, ci, "fxbuy", "shelf")
	local ok2, m2 = SM.Act(s, ci, "fxbuy", "shelf")
	check("cap 10 on a Mini-mart", ok2 == false and #t.lay == 10 and m2:find("at most 10", 1, true) ~= nil, m2)
	local ec = t.lay[n0 + 1]
	local c1 = s.cash
	check("sell end-cap", (SM.Act(s, ci, "fxsell", ec.i)) and s.cash == c1 + 1500 and #t.lay == 9, s.cash - c1)
	check("sell again fails (idempotent)", (SM.Act(s, ci, "fxsell", ec.i)) == false and s.cash == c1 + 1500)
	-- a free fixture: goods back to depot, no cash
	local fr = t.lay[1]
	local g1 = fr.g[1]
	t.sh[g1] = 7
	local c2 = s.cash
	check("free fixture sells for nothing", (SM.Act(s, ci, "fxsell", fr.i)) and s.cash == c2)
	check("its goods leave sale and go to the depot", not table.find(t.ls, g1) and s.inv[tostring(ci)][g1] == 7)
end

-- 4. putting goods on: best free slot (cold to the right fixture), none free
do
	local s = store()
	local t = SM.S(s, ci)
	SM.Act(s, ci, "fxbuy", "fridge")
	local ok, m = SM.Act(s, ci, "good", "milk")
	check("milk goes in a fridge", ok and m:find("fridge", 1, true) ~= nil, m)
	check("milk sells at full rate", SM.GF(t, "milk") == 1)
	SM.Act(s, ci, "fxbuy", "endcap")
	ok, m = SM.Act(s, ci, "good", "snacks")
	check("snacks go to the end-cap", ok and m:find("end-cap", 1, true) ~= nil, m)
	check("end-cap +15%", near(SM.GF(t, "snacks"), 1.15))
	-- fill every free slot, then one more is refused
	for _, g in ipairs(SM.G) do
		if Data.Goods[g] and not table.find(t.ls, g) then
			SM.Act(s, ci, "good", g)
		end
	end
	check("all slots used", #t.ls == SM.Slots(t), #t.ls)
	local left
	for _, g in ipairs(SM.G) do
		if Data.Goods[g] and not table.find(t.ls, g) then
			left = g
			break
		end
	end
	if left then
		local ok2, m2 = SM.Act(s, ci, "good", left)
		check("no free slot refused", ok2 == false and m2:find("No free shelf slot", 1, true) ~= nil, m2)
	end
	-- cold good on a plain shelf sells at 60%; produce stand +10% for fruit
	local t2 = { lay = { { i = 1, k = "shelf", g = { "milk", "fruit" } }, { i = 2, k = "produce", g = { "veg", "rice" } } } }
	check("milk on a shelf 60%", near(SM.GF(t2, "milk"), 0.6))
	check("veg on a produce stand +10%", near(SM.GF(t2, "veg"), 1.1))
	check("rice on a produce stand no bonus", SM.GF(t2, "rice") == 1)
	-- clearing a slot
	local fx = t.lay[1]
	local g = fx.g[1]
	check("slot cleared", (SM.Act(s, ci, "slot", fx.i, 1)) and fx.g[1] == false and not table.find(t.ls, g))
	check("bad slot refused", (SM.Act(s, ci, "slot", fx.i, 9)) == false)
end

-- 5. staff skills: pay, training fee, effects
do
	local s = store()
	local t = SM.S(s, ci)
	check("level 1 default", SM.SL(t, "cash") == 1 and t.sl.cash == 1)
	check("pay +25% per level", near(SM.Pay(t, "cash", 1, 3), 130 * 1.5))
	check("training fee", SM.TrainFee(t, "cash", 1) == 130 * 5 * 1 * 2, SM.TrainFee(t, "cash", 1))
	local c0 = s.cash
	local ok = SM.Act(s, ci, "train", "cash")
	check("train cashiers", ok and t.sl.cash == 2 and s.cash == c0 - 1300, s.cash)
	check("no security to train", (SM.Act(s, ci, "train", "sec")) == false)
	check("unknown job", (SM.Act(s, ci, "train", "ceo")) == false)
	t.sl.cash = 5
	check("max level", (SM.Act(s, ci, "train", "cash")) == false)
	check("wage uses skill", near(SM.Wage(s, ci), 2 * 130 * 2 + 1 * 125), SM.Wage(s, ci))
	check("skill part", near(SM.Parts(s, ci).skill, 1 + 0.03 * 4))
	t.st.mgr, t.sl.mgr = 1, 3
	check("manager part", near(SM.Parts(s, ci).mgr, 1.12))
	check("SkFx text", SM.SkFx("stock", 2) == "works like 1.15 stockers, +3% sales, 2nd restock after sales" and SM.SkFx("sec", 3) == "theft risk ×0.28", SM.SkFx("sec", 3))
	check("layout part", SM.Parts(s, ci).layout ~= nil)
end

-- 6. hour: 2nd restock only from stocker level 2
do
	local s = store()
	local t = SM.S(s, ci)
	local g = t.ls[1]
	t.keep[g] = SM.Cap(s, ci, t) -- web smFill: fills go up to the keep-at target
	t.sh = { [g] = 1 }
	s.inv[tostring(ci)] = { [g] = 1000 }
	-- first fill (auto-buy off) takes depot stock up to cap, sales take some, the 2nd restock tops it back up only at level 2
	R.q = { 0.99 }
	SM.Hour(s, {})
	local cap = SM.Cap(s, ci, t)
	check("level 1 stockers: no 2nd restock", (t.sh[g] or 0) < cap, t.sh[g])
	t.sl.stock = 2
	R.q = { 0.99 }
	SM.Hour(s, {})
	check("level 2 stockers: 2nd restock", near(t.sh[g] or 0, cap), t.sh[g])
end

-- wave 2: tier staff caps, keep-at targets, daily auto-buy cap, store manager pull, empty-shelf alert (web smAct staff, smKeepT,
-- smFill, smMgrPull, smEmpty, smEmptyLoss)
do
	local s = store()
	local t = SM.S(s, ci)
	check("new store: no keep targets (web smS)", next(t.keep) == nil and t.cap == math.floor(SM.CAP0 * Economy.PRICE[Data.Cities[ci].size or 3] + 0.5))
	check("cashier cap tier 1 = 6", SM.StaffMax(t, "cash") == 6 and SM.StaffMax(t, "stock") == 4 and SM.StaffMax(t, "sec") == 6 and SM.StaffMax(t, "mgr") == 1)
	for _ = 1, 10 do
		SM.Act(s, ci, "staff", "cash", 1)
	end
	check("hiring stops at the tier cap", t.st.cash == 6, t.st.cash)
	t.tier = 3
	check("hypermarket cashier cap 22", SM.StaffMax(t, "cash") == 22 and SM.StaffMax(t, "stock") == 14)
	t.tier = 1
	-- no keep target: the hourly fill leaves the shelf alone
	local g = t.ls[1]
	t.sh[g] = 0
	s.inv[tostring(ci)] = { [g] = 50 }
	SM.Fill(s, ci, t, g, true)
	check("no keep target: nothing filled", (t.sh[g] or 0) == 0 and s.inv[tostring(ci)][g] == 50)
	SM.Act(s, ci, "keep", g, 10)
	check("keep-at fills from the depot", t.sh[g] == 10 and s.inv[tostring(ci)][g] == 40, t.sh[g])
	check("keep target never above the cap", (SM.Act(s, ci, "keep", g, 1e9)) and t.keep[g] == SM.Cap(s, ci, t))
	-- auto-buy within the daily limit
	local g2 = t.ls[2]
	t.sh[g2] = 0
	t.keep[g2] = 20
	t.ab[g2] = true
	t.cap = 10 * 1.05 * 5 -- 5 units' worth
	local c0 = s.cash
	SM.Fill(s, ci, t, g2, true)
	check("auto-buy capped by today's limit", t.sh[g2] == 5 and math.abs((c0 - s.cash) - 52.5) < 1e-6, t.sh[g2])
	SM.Fill(s, ci, t, g2, true)
	check("limit spent: no more today", t.sh[g2] == 5)
	s.hrs += 1
	SM.S(s, ci)
	SM.Fill(s, ci, t, g2, true)
	check("next day: limit resets", t.sh[g2] == 10, t.sh[g2])
	check("cap action validated", not SM.Act(s, ci, "cap", -5) and SM.Act(s, ci, "cap", 5000) and t.cap == 5000)
	-- store manager: pulls on-sale goods without a keep target to the full shelf
	local g3 = t.ls[3]
	t.sh[g3] = 0
	t.keep[g3] = nil
	s.inv[tostring(ci)][g3] = 500
	SM.MgrPull(s)
	check("no manager: no pull", t.sh[g3] == 0)
	t.st.mgr = 1
	SM.MgrPull(s)
	check("manager pulls to the cap", t.sh[g3] == SM.Cap(s, ci, t) and s.inv[tostring(ci)][g3] == 500 - SM.Cap(s, ci, t), t.sh[g3])
	-- empty shelves
	for _, x in ipairs(t.ls) do
		t.sh[x] = 5
	end
	check("no empties, no loss", #SM.Empty(t) == 0 and SM.EmptyLoss(t) == 0)
	t.sh[t.ls[1]] = 0
	check("one empty shelf: a loss estimate", #SM.Empty(t) == 1 and SM.EmptyLoss(t) >= 1)
	-- old saves: keep every good at max (Roblox always refilled to the full shelf)
	local o = store()
	local t0 = SM.S(o, ci)
	t0.keep = nil
	SM.S(o, ci)
	check("old save: keep all at max", t0.keep[t0.ls[1]] == SM.Cap(o, ci, t0))
end

print(("supermarket: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

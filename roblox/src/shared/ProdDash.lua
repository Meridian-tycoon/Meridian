-- Production dashboard for a city's Land tab (web pdHtml / pdStockHtml / pdClick, index.html "Production dashboard").
-- KPIs (Sites, Output value, Upkeep, Need attention), Buy land toggle, Sites / Depot stock / Shipping tabs,
-- All / Farms / Mines / Factories / Needs attention filters, the advisor, quick fixes for the city, ALL CITIES and
-- <CITY> bulk actions, sort (Output / Cheapest upgrade / Level) and one card per site with Let crew go / Upgrade / Pause.
-- Bulk actions run on the server through handlers.pd (M.Install), which prices everything itself.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Economy = require(Shared:WaitForChild("Economy"))

local M = { v = "sites", f = "all", sort = "out" }
local sellArm = nil
local W = {} -- the open window (M.Open) -- two-tap "Sell all land here" (web pdSell)

-- web EQ (equipment level names) and GIC (goods icons, opIc)
M.EQ = {
	Farm = { "Hand tools", "Tractors", "Combine harvesters", "Irrigation & drones" },
	Ranch = { "Open pasture", "Feedlots", "Automated feeders", "Genetics program" },
	Mine = { "Wheelbarrows", "Dump trucks", "Excavators", "Bucket-wheel excavators" },
	Factory = { "Basic line", "Conveyor line", "Automated line", "Smart factory" },
}
M.GIC = { wheat = "🌾", corn = "🌽", cattle = "🐄", ore = "🪨", coal = "⚫", sand = "⏳", flour = "🫓", beef = "🥩", steel = "🔩", glass = "🪟", concrete = "🧱", lime = "⬜", bread = "🍞", burgers = "🍔", electronics = "📟", power = "⚡", oil = "🛢️", fuel = "⛽", plastics = "🧴", cars = "🚗", chips = "💾", medicine = "💊", aero = "✈️", robots = "🤖", uranium = "☢️", armored = "🪖", engines = "🚀", satellites = "🛰️", launches = "🚀", rice = "🍚", soy = "🫘", cane = "🎋", cotton = "☁️", fruit = "🍎", grapes = "🍇", logs = "🪵", milk = "🥛", pigs = "🐖", eggs = "🥚", wool = "🐑", gold = "🥇", silver = "🥈", bauxite = "🟤", ree = "💠", salt = "🧂", gas = "🔥", lumber = "🪚", paper = "📄", fabric = "🧵", clothes = "👕", fert = "🌱", chem = "🧪", alu = "⚙️", batteries = "🔋", canned = "🥫", cbeans = "🫘", ccorn = "🌽", cmeat = "🍖", cbeef = "🥫", soup = "🍲", cheese = "🧀", sugar = "🍬", wine = "🍷", pork = "🥓", jewelry = "💍", ships = "🚢", softdrinks = "🥤", juice = "🧃", coffee = "☕", water = "💧", butter = "🧈", yoghurt = "🍶", chicken = "🍗", veg = "🥦", pasta = "🍝", snacks = "🍿", soap = "🧼", detergent = "🧴", tpaper = "🧻" }
local GROUPC = { Farm = "4ade80", Ranch = "a3e635", Mine = "94a3b8", Factory = "fbbf24" }

function M.Icon(op)
	if (op.rp or 0) > 0 then
		return "🔬"
	end
	local g = next(op.outputs)
	return (g and M.GIC[g]) or ({ Farm = "🌾", Ranch = "🐄", Mine = "⛏️" })[op.cat] or "🏭"
end
function M.Kind(op)
	return op.cat == "Mine" and "mine" or op.cat == "Factory" and "fact" or "farm"
end
-- web siteStaff
function M.Staff(b, op)
	local f = (op.rp or 0) > 0 and 1 or op.cat == "Farm" and 0.5 or op.cat == "Ranch" and 0.3 or op.cat == "Mine" and 2 or 3
	return math.ceil(Economy.Ha(b) * f * (1 + 0.2 * ((b.level or 1) - 1)))
end
-- web indUpkeepOf (+ land rent for rented plots)
function M.Upkeep(s, b, op)
	local c = Data.Cities[b.city]
	local u = Economy.Upkeep(op, c) * Economy.UpMul(b) * (b.nocrew and 0.2 or 1)
	if b.lease and b.size then
		u += Economy.PlotPrice(c, b.zone or "farm", b.size) * Economy.RENT
	end
	return u
end
-- web siteEst: output worth per hour (0 while paused)
function M.Est(s, b, op)
	if b.paused then
		return 0
	end
	return math.max(0, Economy.Profit(b, s) + Economy.Upkeep(op, Data.Cities[b.city]) * Economy.UpMul(b) * (b.nocrew and 0.2 or 1))
end
local function bad(b)
	return b.nocrew or b.paused or b.why ~= nil
end
local function canUp(b)
	return b.reg and (b.level or 1) < Economy.SITE_MAXLV
end

-- Pure numbers for one city (tests and the UI).
function M.Stats(s, ci)
	local d = { sites = {}, n = { farm = 0, mine = 0, fact = 0 }, val = 0, upk = 0, att = 0, miss = 0, pz = 0, crews = 0, sell = 0, unreg = 0, npw = 0, rent = 0 }
	local c = Data.Cities[ci]
	for _, b in ipairs(s.biz or {}) do
		local op = Economy.OpByKey[b.op]
		if op and b.size and b.city == ci then
			table.insert(d.sites, b)
			d.n[M.Kind(op)] += 1
			d.val += M.Est(s, b, op)
			d.upk += M.Upkeep(s, b, op)
			if bad(b) then
				d.att += 1
			end
			if b.nocrew then
				d.miss += 1
			else
				d.crews += 1
			end
			if b.paused then
				d.pz += 1
			end
			if not b.reg then
				d.unreg += 1
			end
			if op.cat == "Factory" and not op.outputs.power and not ((op.rp or 0) > 0) and not b.pw then
				d.npw += 1
			end
			if b.lease then
				d.rent += 1
			else
				d.sell += Economy.PlotPrice(c, b.zone or Economy.ZoneOf(op) or "farm", b.size) * 0.75
			end
		end
	end
	for _, pl in ipairs(s.plots or {}) do
		if pl.city == ci then
			d.att += 1 -- empty plot: needs setting up
			if pl.lease then
				d.rent += 1
			else
				d.sell += Economy.PlotPrice(c, pl.zone, pl.size) * 0.75
			end
		end
	end
	d.nplots = #d.sites
	for _, pl in ipairs(s.plots or {}) do
		if pl.city == ci then
			d.nplots += 1
		end
	end
	return d
end

-- Server: bulk actions (web pdClick hireall / upall / resall / hireallw / upallw / fireallw / fireall / sellall).
function M.Install(handlers)
	function handlers.pd(player, s, a, ci)
		ci = tonumber(ci)
		local here = function(b)
			return b.size and Economy.OpByKey[b.op] and (ci == nil or b.city == ci)
		end
		if a == "hireall" or a == "hireallw" then
			local k = 0
			for _, b in ipairs(s.biz) do
				if here(b) and (a == "hireallw" or b.city == ci) and b.nocrew then
					b.nocrew = nil
					k += 1
				end
			end
			return k > 0, k > 0 and ("Crews hired at %d site%s%s. Wages start now."):format(k, k > 1 and "s" or "", a == "hireallw" and " in every city" or "") or "Every site already has a crew"
		elseif a == "fireall" or a == "fireallw" then
			local k = 0
			for _, b in ipairs(s.biz) do
				if here(b) and (a == "fireallw" or b.city == ci) and not b.nocrew then
					b.nocrew = true
					k += 1
				end
			end
			return k > 0, k > 0 and ("Let %d crew%s go%s. Sites run slower without them."):format(k, k > 1 and "s" or "", a == "fireall" and Data.Cities[ci] and (" in " .. Data.Cities[ci].name) or " in every city") or "No crews to let go"
		elseif a == "resall" then
			local k = 0
			for _, b in ipairs(s.biz) do
				if here(b) and b.city == ci and b.paused then
					b.paused = nil
					k += 1
				end
			end
			return k > 0, ("Resumed %d site%s"):format(k, k == 1 and "" or "s")
		elseif a == "upall" or a == "upallw" then
			local l = {}
			for _, b in ipairs(s.biz) do
				if here(b) and (a == "upallw" or b.city == ci) and canUp(b) then
					table.insert(l, b)
				end
			end
			table.sort(l, function(x, y)
				return Economy.UpgradeCost(x) < Economy.UpgradeCost(y)
			end)
			local k, t = 0, 0
			for _, b in ipairs(l) do
				local q = Economy.UpgradeCost(b)
				if s.cash >= q then
					s.cash -= q
					t += q
					b.level = (b.level or 1) + 1
					k += 1
				end
			end
			if k == 0 then
				return false, #l > 0 and "Not enough cash for an upgrade" or "Nothing left to upgrade"
			end
			return true, ("Upgraded %d site%s%s for $%d"):format(k, k > 1 and "s" or "", a == "upallw" and " across all cities" or "", math.floor(t))
		elseif a == "sellall" then
			local c = Data.Cities[ci]
			if not c then
				return false, "Unknown city"
			end
			local k, t = 0, 0
			for i = #s.biz, 1, -1 do
				local b = s.biz[i]
				if here(b) then
					if not b.lease then
						t += Economy.PlotPrice(c, b.zone or Economy.ZoneOf(Economy.OpByKey[b.op]) or "farm", b.size) * 0.75
					end
					table.remove(s.biz, i)
					k += 1
				end
			end
			s.plots = s.plots or {}
			for i = #s.plots, 1, -1 do
				local pl = s.plots[i]
				if pl.city == ci then
					if not pl.lease then
						t += Economy.PlotPrice(c, pl.zone, pl.size) * 0.75
					end
					table.remove(s.plots, i)
					k += 1
				end
			end
			t = math.floor(t)
			s.cash += t
			return k > 0, ("Sold %d site%s in %s for $%d. Rented plots were handed back."):format(k, k == 1 and "" or "s", c.name, t)
		end
		return false, "Unknown action"
	end
end

-- Client UI. kit = { get (returns the live state), act, render, money, make, text, pill, buttons, T, SANS, BOLD, shop = function(parent, order) (the plot shop), depot = function() }
function M.Page(parent, kit, ci)
	local s, money, make, T, SANS, BOLD = kit.get(), kit.money, kit.make, kit.T, kit.SANS, kit.BOLD
	local c = Data.Cities[ci]
	local d = M.Stats(s, ci)
	local o = 0
	local function nx()
		o += 1
		return o
	end
	local function corner(x, r)
		make("UICorner", { CornerRadius = UDim.new(0, r or 12) }, x)
	end
	local function box(p, order, col)
		local f = make("Frame", { BackgroundColor3 = T.card, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, p)
		corner(f)
		make("UIStroke", { Color = col or T.line, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, f)
		make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, f)
		make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, f)
		return f
	end
	local function chips(order)
		return kit.buttons(parent, order)
	end
	local function lbl(p, str, size, col, font, order)
		return kit.text(p, str, size, col, font, order)
	end
	local WD = (W.body and W.body.AbsoluteSize.X or 0) > 0 and W.body.AbsoluteSize.X - 32 or (parent.AbsoluteSize.X > 0 and parent.AbsoluteSize.X or 400)

	-- KPI cards (web pd-k)
	local kp = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, parent)
	local cols = WD >= 700 and 4 or 2
	make("UIGridLayout", { CellSize = UDim2.new(1 / cols, -6, 0, 74), CellPadding = UDim2.new(0, 6, 0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, kp)
	local function kpi(i, t, v, sub, col)
		local f = box(kp, i)
		f.AutomaticSize = Enum.AutomaticSize.None
		lbl(f, t, 11, T.muted, BOLD, 1)
		lbl(f, v, 20, col or T.ink, BOLD, 2)
		lbl(f, sub, 11, T.muted, SANS, 3)
	end
	kpi(1, "Sites", tostring(#d.sites), ("%d farms · %d mines · %d factories"):format(d.n.farm, d.n.mine, d.n.fact))
	kpi(2, "Output value", money(d.val) .. "/hr", "estimated, at local prices")
	kpi(3, "Upkeep", money(d.upk) .. "/hr", "crews and land")
	kpi(4, "Need attention", tostring(d.att), "no crew, paused or stopped", d.att > 0 and T.bad or nil)

	kit.pill(chips(nx()), M.shop and "✕ Close land shop" or ("🏗️ Buy land in " .. c.name), M.shop and "chip" or "solid", function()
		M.shop = not M.shop
		kit.render()
	end)
	if M.shop then
		kit.shop(parent, nx())
		o += 100
	end

	-- Sites / Depot stock / Shipping
	local tr = chips(nx())
	for _, x in ipairs({ { "sites", "🏭 Sites" }, { "stock", "📦 Depot stock" }, { "ship", "🚚 Shipping" } }) do
		kit.pill(tr, x[2], M.v == x[1] and "chipOn" or "chip", function()
			M.v = x[1]
			kit.render()
		end)
	end
	if M.v == "stock" then
		M.StockPage(parent, kit, ci, nx())
		return
	elseif M.v == "ship" then
		local f = box(parent, nx())
		lbl(f, "Ship goods from this depot to any of your logistics centers or cities. Shipping uses the vehicles in " .. c.name .. ".", 13, T.ink, SANS, 1)
		kit.pill(kit.buttons(f, 2), "🚚 Open shipping in the Depot tab", "solid", function()
			kit.depot()
		end)
		return
	end

	local fr = chips(nx())
	for _, x in ipairs({ { "all", "All" }, { "farm", "🌾 Farms" }, { "mine", "⛏️ Mines" }, { "fact", "🏭 Factories" }, { "att", "⚠️ Needs attention" } }) do
		kit.pill(fr, x[2], M.f == x[1] and "chipOn" or "chip", function()
			M.f = x[1]
			kit.render()
		end)
	end

	-- Advisor (web tips)
	local tips = {}
	local Fleet = require(Shared:WaitForChild("Fleet"))
	if Fleet.HasWh(s, ci) then
		local cap = Fleet.Cap(s, ci)
		local pc = cap > 0 and Fleet.Stored(s, ci) / cap or 0
		if pc >= 0.9 then
			table.insert(tips, ("📦 Warehouse %d%% full. Sell or ship goods from the Depot tab, or expand it, or new output has nowhere to go."):format(math.floor(pc * 100 + 0.5)))
		end
	elseif #d.sites > 0 then
		table.insert(tips, "📦 No warehouse here yet. Open one in the Depot tab so output can be stored and sold.")
	end
	if d.unreg > 0 then
		table.insert(tips, ("🏢 %d site%s unregistered and can't be upgraded. Open an HQ in %s to register them."):format(d.unreg, d.unreg > 1 and "s are" or " is", c.name))
	end
	if d.npw > 0 then
		table.insert(tips, ("⚡ %d factor%s without power. A power plant in this city gives +25%% output."):format(d.npw, d.npw > 1 and "ies run" or "y runs"))
	end
	local nw = 0
	for _, b in ipairs(d.sites) do
		if b.why and not b.paused and nw < 3 then
			nw += 1
			table.insert(tips, ("⚠️ %s: %s."):format(Economy.OpByKey[b.op].name, b.why))
		end
	end
	if d.rent > 0 then
		table.insert(tips, ("🔑 %d plot%s rented. Buying the land ends the rent."):format(d.rent, d.rent > 1 and "s are" or " is"))
	end
	if #tips > 0 then
		local f = box(parent, nx())
		lbl(f, "💡 ADVISOR", 12, T.muted, BOLD, 0)
		for i, t in ipairs(tips) do
			lbl(f, t, 13, T.ink, SANS, i)
		end
	end

	-- Quick fixes for this city
	local ups, cash, un, ut = {}, s.cash, 0, 0
	for _, b in ipairs(d.sites) do
		if canUp(b) then
			table.insert(ups, b)
		end
	end
	table.sort(ups, function(x, y)
		return Economy.UpgradeCost(x) < Economy.UpgradeCost(y)
	end)
	for _, b in ipairs(ups) do
		local k = Economy.UpgradeCost(b)
		if cash >= k then
			cash -= k
			un += 1
			ut += k
		end
	end
	if d.miss > 0 or un > 0 or d.pz > 0 then
		local q = chips(nx())
		if d.miss > 0 then
			kit.pill(q, ("👷 Hire all crews (%d)"):format(d.miss), "solid", function()
				kit.act("pd", "hireall", ci)
			end)
		end
		if un > 0 then
			kit.pill(q, ("⬆️ Upgrade %d for %s"):format(un, money(ut)), "solid", function()
				kit.act("pd", "upall", ci)
			end)
		end
		if d.pz > 0 then
			kit.pill(q, ("▶️ Resume all (%d)"):format(d.pz), "chip", function()
				kit.act("pd", "resall", ci)
			end)
		end
	end

	-- ALL CITIES
	local wm, wu, wc = 0, 0, 0
	for _, b in ipairs(s.biz or {}) do
		if b.size and Economy.OpByKey[b.op] then
			if b.nocrew then
				wm += 1
			else
				wc += 1
			end
			if canUp(b) then
				wu += 1
			end
		end
	end
	local ar = chips(nx())
	lbl(ar, "ALL CITIES", 12, T.muted, BOLD).Size = UDim2.new(0, 80, 0, 30)
	kit.pill(ar, ("👷 Hire all crews everywhere (%d)"):format(wm), wm > 0 and "solid" or "chip", function()
		kit.act("pd", "hireallw")
	end)
	kit.pill(ar, ("⬆️ Upgrade all everywhere (%d)"):format(wu), wu > 0 and "solid" or "chip", function()
		kit.act("pd", "upallw")
	end)
	kit.pill(ar, ("🚪 Let all crews go everywhere (%d)"):format(wc), "chip", function()
		kit.act("pd", "fireallw")
	end)
	if d.nplots > 0 then
		local cr = chips(nx())
		lbl(cr, string.upper(c.name), 12, T.muted, BOLD).Size = UDim2.new(0, 90, 0, 30)
		kit.pill(cr, ("🚪 Let all crews go here (%d)"):format(d.crews), "chip", function()
			kit.act("pd", "fireall", ci)
		end)
		local armed = sellArm == ci
		local sb = kit.pill(cr, armed and ("⚠️ Tap again to sell all %d sites for %s"):format(d.nplots, money(d.sell)) or ("💰 Sell all land here (%d) · %s"):format(d.nplots, money(d.sell)), "chip", function()
			if sellArm ~= ci then
				sellArm = ci
				kit.render()
				return
			end
			sellArm = nil
			kit.act("pd", "sellall", ci)
		end)
		sb.TextColor3 = T.bad
	end
	if sellArm and sellArm ~= ci then
		sellArm = nil
	end

	if #d.sites > 1 then
		local sr = chips(nx())
		lbl(sr, "Sort:", 12, T.muted, SANS).Size = UDim2.new(0, 36, 0, 30)
		for _, x in ipairs({ { "out", "Output" }, { "up", "Cheapest upgrade" }, { "lv", "Level" } }) do
			kit.pill(sr, x[2], M.sort == x[1] and "chipOn" or "chip", function()
				M.sort = x[1]
				kit.render()
			end)
		end
	end

	-- Site cards
	local ls = {}
	for _, b in ipairs(d.sites) do
		local op = Economy.OpByKey[b.op]
		if M.f == "all" or (M.f == "att" and bad(b)) or M.Kind(op) == M.f then
			table.insert(ls, { b = b, op = op, est = M.Est(s, b, op), up = canUp(b) and Economy.UpgradeCost(b) or 1e18 })
		end
	end
	table.sort(ls, function(x, y)
		if M.sort == "up" then
			return x.up < y.up
		elseif M.sort == "lv" then
			return (x.b.level or 1) > (y.b.level or 1)
		end
		return x.est > y.est
	end)
	local empties = {}
	for _, pl in ipairs(s.plots or {}) do
		if pl.city == ci and (M.f == "all" or M.f == "att") then
			table.insert(empties, pl)
		end
	end
	if #ls == 0 and #empties == 0 then
		lbl(parent, d.nplots > 0 and "Nothing matches this filter." or ("No land in %s yet. Tap Buy land above."):format(c.name), 13, T.muted, SANS, nx())
		return
	end
	local grid = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, parent)
	local gc = WD >= 1000 and 3 or WD >= 620 and 2 or 1
	make("UIGridLayout", { CellSize = UDim2.new(1 / gc, -8, 0, 124), CellPadding = UDim2.new(0, 8, 0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	local function card(i, colHex)
		local f = make("Frame", { BackgroundColor3 = T.card, LayoutOrder = i, ClipsDescendants = true }, grid)
		corner(f)
		make("UIStroke", { Color = T.line, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, f)
		make("Frame", { BackgroundColor3 = Color3.fromHex(colHex), BorderSizePixel = 0, Size = UDim2.new(0, 4, 1, 0) }, f)
		return f
	end
	for i, x in ipairs(ls) do
		local b, op = x.b, x.op
		local lv = b.level or 1
		local st = b.paused and "Paused" or b.why or (b.nocrew and "No crew") or "Running"
		local ok = st == "Running"
		local f = card(i, GROUPC[op.cat] or "94a3b8")
		local ic = make("TextLabel", { BackgroundColor3 = T.chip, Text = M.Icon(op), TextSize = 22, Position = UDim2.new(0, 14, 0, 10), Size = UDim2.new(0, 40, 0, 40), Font = SANS, TextColor3 = T.ink }, f)
		corner(ic, 8)
		local nm = make("TextLabel", { BackgroundTransparency = 1, RichText = true, Text = ('%s  <font size="11" color="#%s">%s</font>'):format(op.name, ok and "4ade80" or "f87171", st), TextSize = 15, Font = BOLD, TextColor3 = T.ink, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.new(0, 62, 0, 8), Size = UDim2.new(1, -170, 0, 20) }, f)
		nm.Name = "Name"
		local dots = ""
		for k = 1, 4 do
			dots ..= ('<font color="#%s">▬</font>'):format(k <= lv and "818cf8" or "334155")
		end
		local L = Economy.LAND[b.size]
		make("TextLabel", { BackgroundTransparency = 1, RichText = true, Text = ("%s  %s  ·  %d ha%s  ·  👷 %d/%d"):format(dots, (M.EQ[op.cat] or {})[lv] or ("Mk " .. lv), L[2], b.lease and " · rented" or "", b.nocrew and 0 or M.Staff(b, op), M.Staff(b, op)), TextSize = 12, Font = SANS, TextColor3 = T.muted, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Position = UDim2.new(0, 62, 0, 30), Size = UDim2.new(1, -70, 0, 30) }, f)
		local pv = make("TextLabel", { BackgroundColor3 = T.chip, Text = "≈" .. money(x.est) .. "/hr", TextSize = 13, Font = BOLD, TextColor3 = Color3.fromHex(GROUPC[op.cat] or "94a3b8"), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.new(0, 100, 0, 24) }, f)
		corner(pv, 6)
		local br = make("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 14, 1, -42), Size = UDim2.new(1, -22, 0, 34) }, f)
		make("UIGridLayout", { CellSize = UDim2.new(1 / 3, -6, 0, 32), CellPadding = UDim2.new(0, 6, 0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, br)
		local function btn(n, str, style, fn)
			local p = kit.pill(br, str, style, fn, n)
			p.AutomaticSize = Enum.AutomaticSize.None
			p.TextScaled = false
			p.TextTruncate = Enum.TextTruncate.AtEnd
			return p
		end
		btn(1, b.nocrew and ("Hire crew (%d)"):format(M.Staff(b, op)) or "Let crew go", b.nocrew and "solid" or "chip", function()
			kit.act("crew", b.id)
		end)
		if lv >= Economy.SITE_MAXLV then
			btn(2, "★ Maxed", "ghost")
		elseif b.reg then
			btn(2, ("⬆ %s %s"):format((M.EQ[op.cat] or {})[lv + 1] or ("Mk " .. (lv + 1)), money(Economy.UpgradeCost(b))), s.cash >= Economy.UpgradeCost(b) and "solid" or "ghost", function()
				kit.act("upgrade", b.id)
			end)
		else
			btn(2, "Register at HQ", "ghost")
		end
		btn(3, b.paused and "Resume" or "Pause", "chip", function()
			kit.act("sitepause", b.id)
		end)
	end
	for j, pl in ipairs(empties) do
		local f = card(#ls + j, "94a3b8")
		local L = Economy.LAND[pl.size]
		make("TextLabel", { BackgroundTransparency = 1, RichText = true, Text = ('%s  <font size="11" color="#f87171">Empty plot</font>'):format(Economy.ZONE[pl.zone].n), TextSize = 15, Font = BOLD, TextColor3 = T.ink, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(1, -20, 0, 20) }, f)
		make("TextLabel", { BackgroundTransparency = 1, Text = ("%s · %d ha%s · Pick what to run on it"):format(L[1], L[2], pl.lease and " · rented" or ""), TextSize = 12, Font = SANS, TextColor3 = T.muted, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 14, 0, 32), Size = UDim2.new(1, -20, 0, 20) }, f)
		local p = kit.pill(f, "Set up", "solid", function()
			M.shop = true
			kit.render()
		end)
		p.Position = UDim2.new(0, 14, 1, -42)
	end
end

-- web pdStockHtml: depot use and a table of goods here with price and worth
function M.StockPage(parent, kit, ci, order)
	local s, money, T, SANS, BOLD = kit.get(), kit.money, kit.T, kit.SANS, kit.BOLD
	local Fleet = require(Shared:WaitForChild("Fleet"))
	local c = Data.Cities[ci]
	local f = kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, parent)
	kit.make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, f)
	if not Fleet.HasWh(s, ci) then
		kit.text(f, ("No depot in %s yet. Open one from the city's Depot tab."):format(c.name), 13, T.muted, SANS, 1)
	else
		local cap, u = Fleet.Cap(s, ci), Fleet.Stored(s, ci)
		kit.text(f, ("Depot · %d t / %d t (%d%%)"):format(math.floor(u), math.floor(cap), cap > 0 and math.floor(math.min(100, u / cap * 100) + 0.5) or 0), 13, T.ink, BOLD, 1)
	end
	local inv = (s.inv or {})[tostring(ci)] or {}
	local keys = {}
	for g, n in pairs(inv) do
		if n >= 0.01 and Data.Goods[g] then
			table.insert(keys, g)
		end
	end
	table.sort(keys, function(a, b)
		return Data.Goods[a].name < Data.Goods[b].name
	end)
	if #keys == 0 then
		kit.text(f, ("Nothing in stock in %s."):format(c.name), 13, T.muted, SANS, 2)
		return
	end
	local function line(i, a, b2, c2, d2, font, col)
		local r = kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = i }, f)
		for k, v in ipairs({ { a, 0, 0.4 }, { b2, 0.4, 0.18 }, { c2, 0.58, 0.2 }, { d2, 0.78, 0.22 } }) do
			kit.make("TextLabel", { BackgroundTransparency = 1, Text = v[1], TextSize = 13, Font = font or SANS, TextColor3 = col or T.ink, TextXAlignment = k == 1 and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right, Position = UDim2.new(v[2], 0, 0, 0), Size = UDim2.new(v[3], -4, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd }, r)
		end
	end
	line(2, "Item", "In depot", "Price here", "Worth", BOLD, T.muted)
	local tv = 0
	for i, g in ipairs(keys) do
		local q, p = inv[g], Economy.SellPrice(g, c, s)
		tv += q * p
		line(2 + i, (M.GIC[g] or "📦") .. " " .. Data.Goods[g].name, q >= 100 and tostring(math.floor(q)) or string.format("%.1f", q), money(p), money(q * p))
	end
	line(3 + #keys, "Total", "", "", money(tv), BOLD)
end

-- Window (web pdOpen / pdRender / pdClose): full-screen panel "🏭 Production · <city>" with ×, opened from the Land tab button.
-- Re-renders itself every second from kit.get() (keeps the scroll position) and after every tap.
function M.Close()
	if W.gui then
		W.gui:Destroy()
	end
	W = {}
end
function M.Open(kit, ci)
	M.Close()
	local T, make = kit.T, kit.make
	local pg = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", { Name = "MeridiaProdDash", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, pg)
	local shade = make("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, Size = UDim2.new(1, 0, 1, 0) }, gui)
	shade.Activated:Connect(M.Close)
	local win = make("Frame", { BackgroundColor3 = Color3.fromHex("0b1220"), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0), Size = UDim2.new(1, -40, 1, -40), Active = true }, gui)
	make("UISizeConstraint", { MaxSize = Vector2.new(1400, 99999) }, win)
	make("UICorner", { CornerRadius = UDim.new(0, 14) }, win)
	make("UIStroke", { Color = T.line, Thickness = 1 }, win)
	local head = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52) }, win)
	make("TextLabel", { BackgroundTransparency = 1, Text = "🏭", TextSize = 22, Font = kit.SANS, TextColor3 = T.ink, Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(0, 30, 1, 0) }, head)
	make("TextLabel", { BackgroundTransparency = 1, Text = "Production · " .. Data.Cities[ci].name, TextSize = 18, Font = kit.BOLD, TextColor3 = T.ink, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 52, 0, 0), Size = UDim2.new(1, -110, 1, 0) }, head)
	local x = make("TextButton", { Text = "×", TextSize = 22, Font = kit.BOLD, TextColor3 = T.ink, BackgroundColor3 = T.chip, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.new(0, 36, 0, 36) }, head)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, x)
	x.Activated:Connect(M.Close)
	make("Frame", { BackgroundColor3 = T.line, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 52), Size = UDim2.new(1, 0, 0, 1) }, win)
	local body = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 53), Size = UDim2.new(1, 0, 1, -53), CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, ScrollingDirection = Enum.ScrollingDirection.Y }, win)
	W = { gui = gui, body = body, kit = kit, ci = ci }
	local wk = setmetatable({}, { __index = kit })
	wk.render = function()
		M.Repaint()
	end
	wk.act = function(...)
		kit.act(...)
		M.Repaint()
	end
	W.wk = wk
	M.Repaint()
	task.spawn(function()
		local g = gui
		while W.gui == g and g.Parent do
			task.wait(1)
			if W.gui == g and not W.busy then
				M.Repaint()
			end
		end
	end)
end
function M.Repaint()
	if not (W.gui and W.body) then
		return
	end
	W.busy = true
	local body, pos = W.body, W.body.CanvasPosition
	local inner = W.kit.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, nil)
	W.kit.make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 40) }, inner)
	W.kit.make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, inner)
	for _, c in ipairs(body:GetChildren()) do
		c:Destroy()
	end
	inner.Parent = body
	local ok, err = pcall(M.Page, inner, W.wk, W.ci)
	if not ok then
		warn("ProdDash: " .. tostring(err))
	end
	body.CanvasPosition = pos
	W.busy = false
end

return M

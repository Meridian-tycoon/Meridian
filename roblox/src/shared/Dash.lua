-- Full-size dashboards drawn like the web game's mdx windows (index.html mkdOpen market dashboard, parts/oil-rigs.js rxRender,
-- lxRender logistics overview, redOpen developments dashboard, parts/exchange.js). Client only.
-- Dash.Render(body, key, ctx) fills a scrolling window body; ctx = {state, act(kind, ...), repaint(), open(key), isDev, exAct()}.
local Shared = script.Parent
local GA = require(Shared:WaitForChild("GovApps"))
local Data = require(Shared:WaitForChild("GameData"))
local Market = require(Shared:WaitForChild("Market"))
local Rigs = require(Shared:WaitForChild("Rigs"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local RE = require(Shared:WaitForChild("RealEstate"))
local Exchange = require(Shared:WaitForChild("Exchange"))
local RS = game:GetService("ReplicatedStorage")

local D = {}
local C, H = GA.COL, Color3.fromHex
local SANS, BOLD, MONO = Enum.Font.Gotham, Enum.Font.GothamBold, Enum.Font.Code
local money = Rigs.Money
D.KEYS = { stocks = 1, rig = 1, logi = 1, props = 1, exch = 1 }
D.TITLE = { stocks = "📈  Market dashboard", rig = "🛢  Offshore Oil Operations", logi = "🏢  Logistics", props = "🏗  Developments dashboard", exch = "🏛  Stock exchange dashboard" }
function D.Has(k)
	return D.KEYS[k] ~= nil
end
local ord = 0
local function nx()
	ord += 1
	return ord
end
local function mk(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function rnd(o, r)
	mk("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o)
	return o
end
local function str(o, col)
	mk("UIStroke", { Color = col or H("22304a"), Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
	return o
end
local function pad(o, x, y)
	mk("UIPadding", { PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x), PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y) }, o)
end
local function list(o, gap)
	mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, gap or 8) }, o)
end
local function lbl(p, t, size, col, font, props)
	local l = mk("TextLabel", { BackgroundTransparency = 1, Text = t, TextSize = size, TextColor3 = col or C.ink, Font = font or SANS, RichText = true, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Size = UDim2.new(1, 0, 0, size + 4) }, p)
	for k, v in pairs(props or {}) do
		l[k] = v
	end
	return l
end
-- page title row: big title left, green-dot pill right
local function title(p, t, pill)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = nx() }, p)
	lbl(r, t, 26, Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(0.6, 0, 1, 0), TextWrapped = false })
	if pill then
		local pl = rnd(mk("TextLabel", { BackgroundColor3 = H("111a2e"), Text = '<font color="#22c55e">●</font>  ' .. pill, RichText = true, TextSize = 13, Font = BOLD, TextColor3 = C.ink, AutomaticSize = Enum.AutomaticSize.X, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0, 0, 0, 32) }, r), 10)
		pad(pl, 12, 0)
		str(pl)
	end
	return r
end
-- KPI cards: {icon, iconBg, label, value, sub}
local function kpis(p, items)
	local g = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 96), LayoutOrder = nx() }, p)
	mk("UIGridLayout", { CellSize = UDim2.new(1 / #items, -12 + 12 / #items, 1, 0), CellPadding = UDim2.new(0, 12, 0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, g)
	for i, x in ipairs(items) do
		local f = rnd(mk("Frame", { BackgroundColor3 = H("111a2e"), LayoutOrder = i }, g), 14)
		str(f)
		local ic = rnd(mk("TextLabel", { Text = x[1], TextSize = 22, Font = SANS, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H(x[2]), Position = UDim2.new(0, 16, 0, 16), Size = UDim2.new(0, 46, 0, 46) }, f), 10)
		ic.TextXAlignment = Enum.TextXAlignment.Center
		lbl(f, x[3], 13, C.ink, BOLD, { Position = UDim2.new(0, 74, 0, 16), Size = UDim2.new(1, -80, 0, 16) })
		lbl(f, x[4], 22, Color3.new(1, 1, 1), BOLD, { Position = UDim2.new(0, 74, 0, 34), Size = UDim2.new(1, -80, 0, 28), TextWrapped = false, TextScaled = false })
		lbl(f, x[5] or "", 11, x[6] or C.mut, SANS, { Position = UDim2.new(0, 74, 0, 64), Size = UDim2.new(1, -80, 0, 14) })
	end
	return g
end
-- section card
local function card(p, t, right)
	local f = rnd(mk("Frame", { BackgroundColor3 = H("111a2e"), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, p), 14)
	str(f)
	pad(f, 16, 16)
	list(f, 8)
	if t then
		local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 0 }, f)
		lbl(r, t, 17, Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(1, 0, 1, 0) })
		if right then
			lbl(r, right, 12, C.mut, SANS, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		end
	end
	return f
end
local function empty(p, t)
	lbl(p, t, 13, C.mut, SANS, { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 50), LayoutOrder = nx() })
end
-- two columns: left wide, right narrow
local function cols(p, lw)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, p)
	local a = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(lw, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, r)
	local b = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(lw, 8, 0, 0), Size = UDim2.new(1 - lw, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, r)
	list(a, 16)
	list(b, 16)
	return a, b
end
-- row: title + sub on the left, a button on the right
local function item(p, t, sub, btn, cb, kind, dis)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46), LayoutOrder = nx() }, p)
	lbl(r, t, 14, Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(1, -150, 0, 18), Position = UDim2.new(0, 0, 0, 4) })
	lbl(r, sub or "", 12, C.mut, SANS, { Size = UDim2.new(1, -150, 0, 16), Position = UDim2.new(0, 0, 0, 24) })
	mk("Frame", { BackgroundColor3 = H("22304a"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1) }, r)
	if btn then
		local bg = kind == "go" and H("0f766e") or kind == "warn" and H("9a3412") or kind == "red" and H("991b1b") or H("111a2e")
		local b = rnd(mk("TextButton", { Text = btn, TextSize = 12, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = bg, AutoButtonColor = not dis, AutomaticSize = Enum.AutomaticSize.X, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0, 0, 0, 30) }, r), kind and 999 or 8)
		pad(b, 12, 0)
		if not kind then
			str(b, H("334155"))
		end
		if dis then
			b.BackgroundTransparency = 0.5
			b.TextTransparency = 0.4
		end
		b.Activated:Connect(function()
			if not dis then
				cb()
			end
		end)
	end
	return r
end
-- label/value line (web Operations list)
local function kv(p, k, v, col)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = nx() }, p)
	lbl(r, k, 13, C.ink, SANS, { Size = UDim2.new(1, 0, 1, 0) })
	lbl(r, v, 13, col or Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	mk("Frame", { BackgroundColor3 = H("22304a"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1) }, r)
end
local function pills(p, opts, cur, cb)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = nx() }, p)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, r)
	for i, o in ipairs(opts) do
		local on = o[1] == cur
		local b = rnd(mk("TextButton", { Text = o[2], TextSize = 13, Font = on and BOLD or SANS, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = on and H("16a34a") or H("0b1220"), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = i }, r), 999)
		pad(b, 14, 0)
		if not on then
			str(b, H("334155"))
		end
		b.Activated:Connect(function()
			cb(o[1])
		end)
	end
end
local function spark(p, pts, h)
	local f = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h), LayoutOrder = nx() }, p)
	if #pts < 2 then
		return f
	end
	local lo, hi = math.huge, -math.huge
	for _, y in ipairs(pts) do
		lo, hi = math.min(lo, y), math.max(hi, y)
	end
	local up = pts[#pts] >= pts[1]
	for k, y in ipairs(pts) do
		local hg = hi > lo and (y - lo) / (hi - lo) or 0.5
		mk("Frame", { BackgroundColor3 = up and C.good or C.redl, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new((k - 1) / #pts, 0, 1, 0), Size = UDim2.new(1 / #pts, -1, 0.12 + 0.88 * hg, 0) }, f)
	end
	return f
end
D.ui = { title = title, kpis = kpis, card = card, empty = empty, cols = cols, item = item, kv = kv, pills = pills, spark = spark, lbl = lbl }

-- MARKET DASHBOARD (web mkdOpen) ------------------------------------------------
local MK = { days = 7, sort = "ch" }
local function prices()
	local mf = RS:FindFirstChild("Market")
	local px, op, hist = {}, {}, {}
	for _, a in ipairs(Market.ASSETS) do
		local v = mf and mf:FindFirstChild(a.s)
		px[a.s] = v and v.Value or a.p0
		op[a.s] = v and v:GetAttribute("Open") or a.p0
		local t = {}
		for x in string.gmatch(v and v:GetAttribute("Hist") or "", "[^,]+") do
			table.insert(t, tonumber(x))
		end
		hist[a.s] = t
	end
	return px, op, hist
end
local function fmtPx(p)
	return p < 10 and ("$%.3f"):format(p) or money(p)
end
function D.stocks(body, ctx)
	local s = ctx.state
	local px, op, hist = prices()
	local m = s.mkt or {}
	local hold = m.hold or {}
	local hv, cost = 0, 0
	for sym, h in pairs(hold) do
		hv += (px[sym] or 0) * h.q
		cost += h.avg * h.q
	end
	local nS, nC = 0, 0
	local best, worst
	local chg = {}
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "c" then
			nC += 1
		else
			nS += 1
		end
		local h = hist[a.s]
		local n = math.min(#h, MK.days * 4)
		local base = n >= 2 and h[#h - n + 1] or op[a.s]
		chg[a.s] = (px[a.s] / math.max(1e-9, base) - 1) * 100
		if not best or chg[a.s] > chg[best.s] then
			best = a
		end
		if not worst or chg[a.s] < chg[worst.s] then
			worst = a
		end
	end
	title(body, "Stock & crypto markets 📈", ("%d stocks · %d coins · prices update live"):format(nS, nC))
	kpis(body, {
		{ "💼", "1e3a34", "Portfolio", money(hv), "cost " .. money(cost) },
		{ "📊", "1e2a4a", "Open gain", money(hv - cost), money(m.realized or 0) .. " realized", hv - cost >= 0 and C.good or C.redl },
		{ "🚀", "1e3a34", ("Best %dd"):format(MK.days), best and best.s or "-", best and ("%+.1f%%"):format(chg[best.s]) or "" },
		{ "📉", "3a1e2a", ("Worst %dd"):format(MK.days), worst and worst.s or "-", worst and ("%+.1f%%"):format(chg[worst.s]) or "" },
	})
	pills(body, { { 7, "7 days" }, { 14, "14 days" }, { 21, "21 days" }, { 28, "28 days" }, { 45, "45 days" }, { 60, "60 days" } }, MK.days, function(v)
		MK.days = v
		ctx.repaint()
	end)
	local c = card(body, "All assets", "fee 1% per trade · tap Buy to invest")
	pills(c, { { "ch", "Sort: change" }, { "px", "Sort: price" }, { "hold", "Sort: my holdings" } }, MK.sort, function(v)
		MK.sort = v
		ctx.repaint()
	end)
	local L = table.clone(Market.ASSETS)
	table.sort(L, function(a, b)
		if MK.sort == "px" then
			return px[a.s] > px[b.s]
		elseif MK.sort == "hold" then
			local ha, hb = hold[a.s] and px[a.s] * hold[a.s].q or 0, hold[b.s] and px[b.s] * hold[b.s].q or 0
			return ha > hb
		end
		return chg[a.s] > chg[b.s]
	end)
	for _, a in ipairs(L) do
		local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 58), LayoutOrder = nx() }, c)
		local ch = chg[a.s]
		lbl(r, ('%s  <font color="#9aa8bd">%s</font>'):format(a.s, a.n), 14, Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(0.3, 0, 0, 18), Position = UDim2.new(0, 0, 0, 6) })
		local h = hold[a.s]
		lbl(r, h and ("You hold %s · %s"):format(a.t == "c" and ("%.4f"):format(h.q) or tostring(h.q), money(px[a.s] * h.q)) or (a.t == "c" and "Coin" or "Stock"), 11, h and C.good or C.mut, SANS, { Size = UDim2.new(0.3, 0, 0, 14), Position = UDim2.new(0, 0, 0, 28) })
		local sp = spark(r, hist[a.s], 36)
		sp.Position = UDim2.new(0.31, 0, 0, 10)
		sp.Size = UDim2.new(0.22, 0, 0, 36)
		lbl(r, fmtPx(px[a.s]), 14, Color3.new(1, 1, 1), MONO, { Position = UDim2.new(0.55, 0, 0, 6), Size = UDim2.new(0.12, 0, 0, 18), TextXAlignment = Enum.TextXAlignment.Right })
		lbl(r, ("%+.1f%%"):format(ch), 12, ch >= 0 and C.good or C.redl, MONO, { Position = UDim2.new(0.55, 0, 0, 28), Size = UDim2.new(0.12, 0, 0, 14), TextXAlignment = Enum.TextXAlignment.Right })
		local bx = mk("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 12), Size = UDim2.new(0.31, 0, 0, 30) }, r)
		mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, bx)
		for i, amt in ipairs({ 1e4, 1e6, 1e8 }) do
			local b = rnd(mk("TextButton", { Text = "Buy " .. money(amt), TextSize = 11, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("16a34a"), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = i }, bx), 999)
			pad(b, 10, 0)
			b.Activated:Connect(function()
				ctx.act("trade", a.s, amt)
			end)
		end
		if h then
			local b = rnd(mk("TextButton", { Text = "Sell all", TextSize = 11, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("991b1b"), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = 9 }, bx), 999)
			pad(b, 10, 0)
			b.Activated:Connect(function()
				ctx.act("trade", a.s, -1)
			end)
		end
		mk("Frame", { BackgroundColor3 = H("22304a"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1) }, r)
	end
	if ctx.isDev then
		local dc = card(body, "Dev tools")
		item(dc, "Crash the market", "Every asset drops for a while", "Crash", function()
			ctx.act("mktdev", "crash")
		end, "red")
		item(dc, "End the crash", "Prices recover", "End", function()
			ctx.act("mktdev", "end")
		end)
	end
end

-- OIL RIGS (web parts/oil-rigs.js rxRender) --------------------------------------
local RX = { hub = nil }
function D.rig(body, ctx)
	local s = ctx.state
	local Cf, rs, now = Rigs.C, Rigs.List(s), os.time()
	local outV, bbl, board, sea, asset = 0, 0, 0, 0, 0
	for _, r in ipairs(rs) do
		local L = Rigs.Lv(r)
		if r.t and r.t <= now or not r.t then
			outV += L.val
			bbl += L.bbl
		end
		local st = r.st or {}
		board += (st.oil or 0) * Rigs.Px("oil") + (st.fuel or 0) * Rigs.Px("fuel")
		sea += #(r.sh or {})
		asset += (Cf.lv[r.lv] and Cf.lv[r.lv].cost or 0) * Cf.asset
	end
	title(body, "Oil rigs 🛢", "Platforms reporting live")
	kpis(body, {
		{ "🛢", "1e3a34", "Output", money(outV) .. "/day", Rigs.Num(bbl) .. " bbl/day drilled" },
		{ "🛳️", "3a321e", "Oil on board", money(board), "waiting to ship" },
		{ "🚢", "1e2a4a", "At sea", tostring(sea), sea > 0 and "shipments under way" or "no shipments" },
		{ "🏗️", "e2e8f0", "Rigs", ("%d/%d"):format(#rs, Cf.max), "asset value " .. money(asset) },
	})
	local L, R = cols(body, 0.66)
	-- platforms
	local pc = card(L, "Platforms")
	if #rs == 0 then
		empty(pc, "No rigs yet. Get a drilling permit, then build one in the ocean.")
	end
	local depots = {}
	for k in pairs(s.wh or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] then
			table.insert(depots, ci)
		end
	end
	table.sort(depots, function(a, b)
		return Data.Cities[a].name < Data.Cities[b].name
	end)
	for _, r in ipairs(rs) do
		local Lv, st = Rigs.Lv(r), r.st or {}
		local f = rnd(mk("Frame", { BackgroundColor3 = H("0b1220"), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() }, pc), 10)
		str(f)
		pad(f, 12, 10)
		list(f, 4)
		lbl(f, ("%s · Level %d · %s"):format(r.n or "Rig", r.lv, Lv.n), 14, Color3.new(1, 1, 1), BOLD)
		lbl(f, ('<font color="#22c55e">%s/day</font> · %s bbl/day · on board %s crude, %s fuel · %d%% full'):format(money(Lv.val), Rigs.Num(Lv.bbl), Rigs.Num(st.oil or 0), Rigs.Num(st.fuel or 0), math.floor(Rigs.CapU(r) * 100 + 0.5)), 12, C.mut)
		local tk, free = Rigs.Tk(r), Rigs.TkFree(r, now)
		lbl(f, #tk > 0 and ("🛳️ Tankers %d/%d in port"):format(#free, #tk) or "No tankers yet: oil only leaves the rig by ship", 12, C.mut)
	end
	-- ship oil
	local sc = card(L, "Ship oil to a depot")
	if #rs == 0 then
		empty(sc, "Build a rig first.")
	elseif #depots == 0 then
		empty(sc, "Open a depot (warehouse) in a city to ship your oil there.")
	else
		for _, r in ipairs(rs) do
			for i, ci in ipairs(depots) do
				if i > 4 then
					break
				end
				item(sc, ("%s → %s"):format(r.n or "Rig", Data.Cities[ci].name), "Loads a free tanker with crude and fuel", "Ship", function()
					ctx.act("rig", "ship", r.id, ci)
				end, "go", #Rigs.TkFree(r, now) == 0)
			end
		end
	end
	-- sell surplus
	local ss = card(L, "Sell surplus to market")
	if #rs == 0 then
		empty(ss, "Build a rig first.")
	end
	for _, r in ipairs(rs) do
		local st = r.st or {}
		local v = ((st.oil or 0) * Rigs.Px("oil") + (st.fuel or 0) * Rigs.Px("fuel")) * Cf.sell
		item(ss, r.n or "Rig", ("Sell everything on board at %d%% of market"):format(math.floor(Cf.sell * 100)), "Sell · " .. money(v), function()
			ctx.act("rig", "sell", r.id)
		end, "warn", v <= 0)
	end
	-- export contracts
	local fx = s.fx or {}
	local have = Rigs.Fuel(s)
	local ec = card(L, "Export contracts", (fx.done or 0) .. " delivered")
	local any = false
	for _, o in ipairs(fx.of or {}) do
		if o.exp > now then
			any = true
			item(ec, ("🏢 %s wants %s fuel"):format(o.co, Rigs.Num(o.q)), ("%s/unit · expires in %s"):format(money(o.px), Rigs.Dur(o.exp - now)), "Deliver · " .. money(o.q * o.px), function()
				ctx.act("rig", "fxdel", o.id)
			end, "go", have < o.q)
		end
	end
	if not any then
		empty(ec, "No offers right now. Companies send new ones every few hours.")
	end
	-- upgrades
	local uc = card(R, "Upgrades")
	if #rs == 0 then
		lbl(uc, "No rigs yet.", 13, C.ink)
	end
	for _, r in ipairs(rs) do
		local NX = Cf.lv[r.lv + 1]
		if NX then
			item(uc, r.n or "Rig", "→ " .. NX.n, money(NX.cost), function()
				ctx.act("rig", "up", r.id)
			end, "go", s.cash < NX.cost)
		else
			item(uc, r.n or "Rig", "Max level")
		end
		for _, k in ipairs(Rigs.TK) do
			local K = Cf.tk[k]
			if k == "coastal" or k == "vlcc" then
				item(uc, "🛳️ " .. K.n, Rigs.Num(K.cap) .. " capacity", money(K.cost), function()
					ctx.act("rig", "tkbuy", r.id, k)
				end, nil, s.cash < K.cost)
			end
		end
	end
	-- quick actions
	local qa = card(R, "Quick Actions")
	local pm = s.rigPmt or {}
	item(qa, "📜 Drilling permit", pm.ok and "Approved" or ("%d%% approval · %s"):format(math.floor(Cf.permit.p * 100), money(Cf.permit.fee)), pm.ok and "✓" or "Apply", function()
		ctx.act("rig", "permit")
	end, "warn", pm.ok or (pm.next or 0) > now)
	local here = s.loc and s.loc.city
	RX.hub = RX.hub or here
	local hn = RX.hub and Data.Cities[RX.hub] and Data.Cities[RX.hub].name or "your city"
	item(qa, "🏗️ New rig", ("%s · off %s"):format(money(Cf.lv[1].cost), hn), "Build", function()
		ctx.act("rig", "build", RX.hub)
	end, "go", not pm.ok or #rs >= Cf.max or not RX.hub)
	-- operations
	local op = card(R, "Operations")
	kv(op, "🚁 Helipad", "Passengers & medical")
	kv(op, "⚡ Power", "Self-generated")
	kv(op, "🏭 Refining", "On board")
	kv(op, "📦 Storage", Cf.store .. " days of output")
	kv(op, "Cash", money(s.cash))
end

-- LOGISTICS (web lxRender overview) ----------------------------------------------
function D.logi(body, ctx)
	local s = ctx.state
	local stored, cap, val, nwh = 0, 0, 0, 0
	local cities = {}
	for k in pairs(s.wh or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] then
			nwh += 1
			local t = Fleet.Stored(s, ci)
			stored += t
			cap += Fleet.Cap(s, ci)
			table.insert(cities, { ci, t })
		end
	end
	for _, inv in pairs(s.inv or {}) do
		for g, n in pairs(inv) do
			if n > 0 then
				val += n * (Data.Goods[g] and Data.Goods[g].price or 0)
			end
		end
	end
	local moving = 0
	for _, v in ipairs(s.fleet or {}) do
		if v.dest then
			moving += 1
		end
	end
	local hr = tonumber(os.date("%H"))
	local greet = hr < 12 and "Good morning" or hr < 18 and "Good afternoon" or "Good evening"
	title(body, greet .. ' <font color="#9aa8bd">Tycoon</font> 👋', "Day " .. ((s.days or 0) + 1))
	kpis(body, {
		{ "📦", "1e2a4a", "Stored", Rigs.Num(stored) .. " t", ("of %s t · %d warehouses"):format(Rigs.Num(cap), nwh) },
		{ "💲", "1e3a34", "Stock value", money(val), "at local prices" },
		{ "🚚", "3a321e", "In transit", tostring(moving), "loads on the move" },
		{ "🚛", "1e2a4a", "Vehicles", tostring(#(s.fleet or {})), "in your fleet" },
	})
	local fn = card(body, "Freight network")
	lbl(fn, "Your depots", 14, Color3.new(1, 1, 1), BOLD, { LayoutOrder = nx() })
	table.sort(cities, function(a, b)
		return a[2] > b[2]
	end)
	if #cities == 0 then
		empty(fn, "No warehouses yet. Open one in a city's Depot tab.")
	end
	for _, x in ipairs(cities) do
		local ci = x[1]
		local c = Data.Cities[ci]
		local capc = Fleet.Cap(s, ci)
		item(fn, c.name, ("%s / %s t · level %d"):format(Rigs.Num(x[2]), Rigs.Num(capc), (s.wh[tostring(ci)] or 0) + 1), "Upgrade · " .. money(Fleet.WhUp(s, ci)), function()
			ctx.act("whup", ci)
		end, nil, s.cash < Fleet.WhUp(s, ci))
		local bar = rnd(mk("Frame", { BackgroundColor3 = H("1e293b"), Size = UDim2.new(1, 0, 0, 4), LayoutOrder = nx() }, fn), 2)
		rnd(mk("Frame", { BackgroundColor3 = H("3b82f6"), BorderSizePixel = 0, Size = UDim2.new(math.clamp(capc > 0 and x[2] / capc or 0, 0, 1), 0, 1, 0) }, bar), 2)
	end
	local se = card(body, "Stock everywhere")
	local tot = {}
	for _, inv in pairs(s.inv or {}) do
		for g, n in pairs(inv) do
			if n > 0 then
				tot[g] = (tot[g] or 0) + n
			end
		end
	end
	local gl = {}
	for g, n in pairs(tot) do
		table.insert(gl, { g, n })
	end
	table.sort(gl, function(a, b)
		return a[2] > b[2]
	end)
	if #gl == 0 then
		empty(se, "Nothing in stock. Build mines, farms or factories, or buy goods in a city market.")
	end
	for i, x in ipairs(gl) do
		if i > 30 then
			break
		end
		kv(se, x[1], Rigs.Num(x[2]))
	end
	ctx.phoneCard(body, "freight")
end

-- DEVELOPMENTS (web redOpen) -------------------------------------------------------
function D.props(body, ctx)
	local s = ctx.state
	local L = (s.sky or {}).l or {}
	local open, building, floors = 0, 0, 0
	for _, pj in ipairs(L) do
		local T = RE.TK[pj.k]
		if pj.done then
			open += 1
			floors += T and T.fl or 0
		else
			building += 1
		end
	end
	title(body, "All developments 🏗", ("%d sites · %d open · %d building · cash %s"):format(#L, open, building, money(s.cash)))
	kpis(body, {
		{ "💰", "3a321e", "Rent income", money(RE.Income(s)) .. "/hr", open .. " open buildings" },
		{ "🏷", "1e2a4a", "Portfolio value", money(RE.Assets(s)), "" },
		{ "🚧", "3a2112", "Under construction", tostring(building), building > 0 and "active sites" or "no active sites" },
		{ "🏢", "1e2a4a", "Floors owned", tostring(floors), "" },
	})
	local c = card(body)
	if #L == 0 then
		empty(c, "You have no developments yet. Open a city and break ground under Real estate developments.")
	end
	for _, pj in ipairs(L) do
		local T = RE.TK[pj.k] or {}
		local cty = Data.Cities[pj.city]
		local stg = RE.Stages(pj)
		local why = RE.Why and RE.Why(s, pj)
		local sub = pj.done and ("Open · rent %s/hr · value %s"):format(money(RE.Rent(pj)), money(RE.Val(pj))) or ("Stage %d/%d · %d%% · %s"):format(pj.s, stg, math.floor((pj.p or 0) * 100), why or "building")
		if pj.done then
			item(c, ("%s %s · %s"):format(T.i or "🏢", T.n or pj.k, cty and cty.name or "?"), sub, "Upgrade · " .. money(RE.UpCost(pj)), function()
				ctx.act("sky", "upg", pj.id)
			end)
		else
			item(c, ("%s %s · %s"):format(T.i or "🏢", T.n or pj.k, cty and cty.name or "?"), sub, "Sell", function()
				ctx.act("sky", "sell", pj.id)
			end, "warn")
		end
	end
	lbl(body, "Rent includes occupancy, upgrades, local rent laws and demand. Selling an open building gets 90% of its build cost plus 60% of upgrades; an unfinished site sells for 60% of what you paid.", 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
end

-- EXCHANGE (web parts/exchange.js) ---------------------------------------------------
function D.exch(body, ctx)
	local s = ctx.state
	local x = s.exch
	local a = ctx.exAct and ctx.exAct() or 0
	if not Exchange.Own(s) then
		title(body, "Stock exchange 🏛", "One per server · New York")
		local c = card(body, "Open the exchange")
		lbl(c, ("Costs %s and earns fees from every trade on the market. You must be in New York to open it."):format(money(Exchange.C.cost)), 13, C.mut, SANS, { AutomaticSize = Enum.AutomaticSize.Y })
		item(c, "🏛 Meridia Stock Exchange", "Sole owner", "Open · " .. money(Exchange.C.cost), function()
			ctx.act("exch", "buy", "Meridia Stock Exchange")
		end, "go", s.cash < Exchange.C.cost)
		return
	end
	title(body, x.name .. " 🏛", "Trading floor open")
	kpis(body, {
		{ "📈", "1e3a34", "Market activity", math.floor(a * 100) .. "%", "moves today" },
		{ "💵", "3a321e", "Fees per hour", money(Exchange.Hr(s, a)), x.mgr == 1 and "manager +25%" or "no manager" },
		{ "🏦", "1e2a4a", "Exchange account", money(x.cap or 0), "withdraw any time" },
		{ "🏆", "1e2a4a", "Earned so far", money(x.tot or 0), "" },
	})
	local L, R = cols(body, 0.6)
	local ac = card(L, "Account")
	item(ac, "Withdraw everything", "Moves the account to your cash", "Withdraw all", function()
		ctx.act("exch", "out", math.floor(x.cap or 0))
	end, "go", (x.cap or 0) <= 0)
	item(ac, "Deposit", "Top up the exchange account", "Deposit $1B", function()
		ctx.act("exch", "in", 1e9)
	end, nil, s.cash < 1e9)
	local st = card(R, "Staff")
	if x.mgr == 1 then
		item(st, "👔 Exchange manager", ("On duty · %s/hr salary"):format(money(Exchange.C.mgrSal)), "Let go", function()
			ctx.act("exch", "fire")
		end, "warn")
	else
		item(st, "👔 Exchange manager", "+25% fee income", "Hire · " .. money(Exchange.C.mgrHire), function()
			ctx.act("exch", "mgr")
		end, "go")
	end
	local op = card(R, "Operations")
	kv(op, "City", Exchange.C.city)
	kv(op, "AI fund commission", ("%.1f%%"):format(Exchange.C.com * 100))
	kv(op, "Cash", money(s.cash))
end

function D.Render(body, k, ctx)
	ord = 0
	D[k](body, ctx)
end
return D

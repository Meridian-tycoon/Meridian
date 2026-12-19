-- Full-size dashboards drawn like the web game's mdx windows (index.html mkdOpen market dashboard, parts/oil-rigs.js rxRender,
-- lxRender logistics overview, redOpen developments dashboard, parts/exchange.js). Client only.
-- Dash.Render(body, key, ctx) fills a scrolling window body; ctx = {state, act(kind, ...), repaint(), open(key), isDev, exAct(),
-- go("desk:<page>" | "app:<phone app>")}.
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
D.KEYS = { stocks = 1, rig = 1, logi = 1, props = 1, exch = 1, truck = 1, air = 1 }
D.TITLE = { stocks = "📈  Market dashboard", rig = "🛢  Offshore Oil Operations", logi = "🏢  Logistics", props = "🏗  Developments dashboard", exch = "🏛  Stock exchange dashboard", truck = "🚚  Trucking", air = "✈️  Airline" }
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
-- Deliveries and Production dashboards live in Shared/DashX.lua (lazily required)
D.KEYS.deliv, D.KEYS.prod = 1, 1
D.TITLE.deliv, D.TITLE.prod = "🚚  Deliveries", "🏭  Production"
for _, k in ipairs({ "deliv", "prod" }) do
	D[k] = function(body, ctx)
		local U = table.clone(D.ui)
		U.money, U.C = money, C
		require(Shared:WaitForChild("DashX"))[k](body, ctx, U)
	end
end

-- MARKET DASHBOARD (web mkdOpen) ------------------------------------------------
local MK = { days = 7, sort = "name", tab = "all", own = false, find = "", q = "" } -- web MKD filters (tab, own only, search) and mkCQ
-- a text box in the dashboard style (keeps focus across live repaints only until the next action)
local function box(p, ph, val, cb)
	local b = rnd(mk("TextBox", { Text = val, PlaceholderText = ph, ClearTextOnFocus = false, TextSize = 13, Font = SANS, TextColor3 = Color3.new(1, 1, 1), PlaceholderColor3 = H("64748b"), BackgroundColor3 = H("0b1220"), TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = nx() }, p), 8)
	str(b, H("334155"))
	pad(b, 10, 0)
	b.FocusLost:Connect(function()
		cb(b.Text)
	end)
	return b
end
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
	pills(c, { { "name", "A–Z" }, { "ch", "Top gainers" }, { "loss", "Top losers" }, { "px", "Price" }, { "hold", "My holdings" } }, MK.sort, function(v) -- web MKD sort (name/gain/loss/price) + holdings
		MK.sort = v
		ctx.repaint()
	end)
	pills(c, { { "all", "All" }, { "s", "Stocks" }, { "c", "Crypto" } }, MK.tab, function(v)
		MK.tab = v
		ctx.repaint()
	end)
	pills(c, { { true, "★ Only what I own" }, { false, "Everything" } }, MK.own, function(v)
		MK.own = v
		ctx.repaint()
	end)
	box(c, "Search symbol or name", MK.find, function(v)
		MK.find = v
		ctx.repaint()
	end)
	-- web mkCQ custom amount: whole shares for stocks, up to 6 decimals for coins; the server caps buys to cash and sells to holdings
	box(c, "Custom amount (shares or coins), then Buy / Sell on a row", MK.q, function(v)
		MK.q = v
		ctx.repaint()
	end)
	local cq = tonumber(MK.q)
	cq = cq and cq > 0 and cq < 1e15 and cq or nil
	local L = {}
	local fnd = string.lower(MK.find or "")
	for _, a in ipairs(Market.ASSETS) do
		if (MK.tab == "all" or (MK.tab == "c") == (a.t == "c")) and (not MK.own or hold[a.s]) and (fnd == "" or string.find(string.lower(a.s .. " " .. a.n), fnd, 1, true)) then
			table.insert(L, a)
		end
	end
	table.sort(L, function(a, b)
		if MK.sort == "px" then
			return px[a.s] > px[b.s]
		elseif MK.sort == "hold" then
			local ha, hb = hold[a.s] and px[a.s] * hold[a.s].q or 0, hold[b.s] and px[b.s] * hold[b.s].q or 0
			return ha > hb
		elseif MK.sort == "loss" then
			return chg[a.s] < chg[b.s]
		elseif MK.sort == "name" then
			return a.s < b.s
		end
		return chg[a.s] > chg[b.s]
	end)
	if #L == 0 then
		lbl(c, "Nothing matches these filters.", 12, C.mut, SANS, { LayoutOrder = nx() })
	end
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
		local q = cq and (a.t == "c" and math.floor(cq * 1e6 + 1e-9) / 1e6 or math.floor(cq))
		if q and q > 0 then
			for i, sg in ipairs({ 1, -1 }) do
				local b = rnd(mk("TextButton", { Text = (sg > 0 and "Buy " or "Sell ") .. tostring(q), TextSize = 11, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H(sg > 0 and "0f766e" or "7f1d1d"), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = 10 + i }, bx), 999)
				pad(b, 10, 0)
				b.Activated:Connect(function()
					ctx.act("trade", a.s, sg * q, "q")
				end)
			end
		end
		for i, amt in ipairs(q and {} or { 1e4, 1e6, 1e8 }) do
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
		-- web dvmHtml: crash or boom every server's shared market (target, hold, back to normal by the end)
		for _, pr in ipairs({ { "c", 50, "Crash all -50% (5 min)" }, { "b", 100, "Boom all +100% (5 min)" }, { "c", 95, "Crash all -95% (10 min)", 10 }, { "b", 1000, "Boom all +1000% (10 min)", 10 } }) do
			item(dc, pr[3], "Every player sees it", "Start", function()
				ctx.act("mktdev", "dvgo", pr[1], "*", pr[2], pr[4] or 5)
			end, pr[1] == "c" and "red" or nil)
		end
		item(dc, "Stop the market event", "Prices go straight back", "Stop", function()
			ctx.act("mktdev", "dvstop")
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
		lbl(f, ('<font color="#22c55e">%s/day</font> · %s bbl/day · on board %s crude, %s fuel · %d%% full'):format(money(Lv.val), Rigs.Num(Lv.bbl), Rigs.Num(st.oil or 0), Rigs.Num(st.fuel or 0), Rigs.Full(r, s)), 12, C.mut)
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
		local sub = pj.done and ("Open · rent %s/hr · value %s"):format(money(RE.Paid(pj, s)), money(RE.Val(pj, s))) or ("Stage %d/%d · %d%% · %s%s"):format(pj.s, type(stg) == "table" and #stg or stg, math.floor((pj.p or 0) * 100), (RE.WHY and RE.WHY[why or ""]) or why or "building", (RE.Delays and RE.Delays(pj) ~= "") and (" · delays: " .. RE.Delays(pj)) or "")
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

-- EXCHANGE (web parts/exchange.js exDraw): stat cards, holdings, futures, live trades, account, top movers, player companies,
-- fee history, manager, listing fees and player commissions. Data from Shared/ExDash.lua (stub-tested); this only draws.
-- ctx.go(where): "desk:<page>" or "app:<phone app>" (Main.client.lua openBizDash).
local ExDash = require(Shared:WaitForChild("ExDash"))
local function pct(v)
	return ("%s%.2f%%"):format(v >= 0 and "+" or "", v)
end
local function pl(v)
	return ('<font color="#%s">%s%s</font>'):format(v >= 0 and "16a34a" or "dc2626", v >= 0 and "+" or "−", money(math.abs(v)))
end
local function esc(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function go(ctx, where)
	if ctx.go then
		ctx.go(where)
	end
end
local function exMovers(L, ctx, px, op, hist)
	local XS = require(Shared:WaitForChild("ExStock"))
	local c = card(L, "Top movers", "today · last 30 ticks · tap a name for its chart")
	local hd = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = nx() }, c)
	for _, h in ipairs({ { "Asset", 0, 0.34, false }, { "Price", 0.34, 0.14, true }, { "Today", 0.48, 0.12, true }, { "30 ticks", 0.63, 0.2, false } }) do
		lbl(hd, h[1], 11, C.mut, BOLD, { Position = UDim2.new(h[2], 0, 0, 0), Size = UDim2.new(h[3], 0, 1, 0), TextXAlignment = h[4] and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left })
	end
	for _, r in ipairs((ExDash.Movers(px, op, hist))) do
		local row = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), LayoutOrder = nx() }, c)
		lbl(row, ('<b>%s</b>  <font color="#9aa8bd">%s</font>'):format(r.s, esc(r.a.n)), 13, Color3.new(1, 1, 1), SANS, { Size = UDim2.new(0.34, 0, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, TextWrapped = false })
		local pickSym = r.s
		mk("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(0.34, 0, 1, 0), ZIndex = 2 }, row).Activated:Connect(function()
			-- tap an asset: show its daily candles in the chart card
			ExDash.ui.sel = pickSym
			ctx.repaint()
		end)
		lbl(row, fmtPx(r.p), 13, Color3.new(1, 1, 1), MONO, { Position = UDim2.new(0.34, 0, 0, 0), Size = UDim2.new(0.14, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		lbl(row, pct(r.c), 12, r.c >= 0 and C.good or C.redl, MONO, { Position = UDim2.new(0.48, 0, 0, 0), Size = UDim2.new(0.12, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		local sp = spark(row, r.h, 26)
		sp.Position = UDim2.new(0.63, 0, 0, 9)
		sp.Size = UDim2.new(0.2, 0, 0, 26)
		local sym = r.s
		local b = rnd(mk("TextButton", { Text = "Trade", TextSize = 12, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("475569"), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0.14, 0, 0, 28) }, row), 999)
		b.Activated:Connect(function()
			-- the Exchange app's trade card (Shared/ExStock.lua), with this asset picked
			XS.ui.sel, XS.ui.amt, XS.ui.sm = sym, "", nil
			go(ctx, "app:exch")
		end)
		mk("Frame", { BackgroundColor3 = H("22304a"), BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1) }, row)
	end
end
-- candle chart on the exchange dashboard (web MKD daily candles mkdChart / mkdStats): the Meridian 30 index (ExDash.IdxCandles) or
-- the asset picked in Top movers, from the market's daily candles (ReplicatedStorage.Market <SYM> attributes Days / Day, the price)
local function exChart(body, ctx)
	local U = ExDash.ui
	local mf = RS:FindFirstChild("Market")
	local n = math.clamp(tonumber(U.rng) or 14, 7, 28)
	local function cs(sym)
		local v = mf and mf:FindFirstChild(sym)
		local l = Market.Dec(v and v:GetAttribute("Days"))
		local t, p = Market.Dec(v and v:GetAttribute("Day"))[1], v and v.Value
		if t and p then
			table.insert(l, { o = t.o, h = math.max(t.h, p), l = math.min(t.l, p), c = p, now = true })
		end
		return l
	end
	local a = U.sel ~= "M30" and Market.ByS[U.sel or ""] or nil
	local K
	if a then
		K = ExDash.AssetCandles(cs(a.s), n)
	else
		local all = {}
		for _, x in ipairs(Market.ASSETS) do
			if x.t == "s" then
				all[x.s] = cs(x.s)
			end
		end
		K = ExDash.IdxCandles(all, n)
	end
	local S = ExDash.CandleStats(K)
	local nm = a and (a.n .. " · " .. a.s) or "Meridian 30 index"
	local c = card(body, S and ('%s <font color="#%s">%s over %d days</font>'):format(esc(nm), S.chp >= 0 and "16a34a" or "dc2626", pct(S.chp), n) or esc(nm), "daily candles")
	lbl(c, "Each candle is one day: open, high, low and close" .. (a and "" or " · the index averages every listed stock against its start price, ×1000"), 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
	local opts = { { "M30", "Meridian 30" } }
	if a then
		table.insert(opts, { a.s, a.s })
	end
	pills(c, opts, a and a.s or "M30", function(k)
		U.sel = k
		ctx.repaint()
	end)
	local ro = {}
	for _, r in ipairs(ExDash.RANGES) do
		table.insert(ro, { r, r .. "D" })
	end
	table.insert(ro, { "ct", U.ct == "line" and "Line" or "Candles" })
	pills(c, ro, n, function(k)
		if k == "ct" then
			U.ct = U.ct == "line" and "candle" or "line"
		else
			U.rng = k
		end
		ctx.repaint()
	end)
	if #K < 1 or not S then
		empty(c, "No price history yet.")
		return
	end
	if #K <= n then -- the shared market keeps real days only: a young market shows the days it has (just today on day one)
		lbl(c, ("%d day%s of history so far: a new candle is added each day at 00:00 UTC."):format(#K, #K == 1 and "" or "s"), 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
	end
	local lo, hi = math.huge, -math.huge
	for _, x in ipairs(K) do
		lo, hi = math.min(lo, x.l), math.max(hi, x.h)
	end
	local span = hi > lo and hi - lo or 1
	local function y(v)
		return 1 - (v - lo) / span
	end
	local ch = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 160), LayoutOrder = nx() }, c)
	local w = 1 / #K
	for i, x in ipairs(K) do
		local col = x.c >= x.o and C.good or C.redl
		if U.ct == "line" then
			mk("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new((i - 0.5) * w, 0, y(x.c), 0), Size = UDim2.new(0, 5, 0, 5) }, ch)
		else
			mk("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new((i - 0.5) * w, 0, y(x.h), 0), Size = UDim2.new(0, 1, math.max(0.005, (x.h - x.l) / span), 0) }, ch)
			mk("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new((i - 0.5) * w, 0, y(math.max(x.o, x.c)), 0), Size = UDim2.new(w * 0.7, 0, math.max(0.01, math.abs(x.c - x.o) / span), 0) }, ch)
		end
	end
	local function ago(d)
		return d == 0 and "today" or d == 1 and "yesterday" or d .. " days ago"
	end
	local f = a and fmtPx or function(v)
		return Rigs.Num(math.floor(v * 100 + 0.5) / 100)
	end
	kv(c, ("Start (%s close)"):format(ago(#K - 1)), f(S.start))
	kv(c, "Last", f(S.last))
	kv(c, "Change", ('<font color="#%s">%s%s (%s)</font>'):format(S.ch >= 0 and "16a34a" or "dc2626", S.ch >= 0 and "+" or "−", f(math.abs(S.ch)), pct(S.chp)))
	kv(c, "Average close", f(S.avg))
	kv(c, ("High (%s)"):format(ago(S.hiAgo)), f(S.hi))
	kv(c, ("Low (%s)"):format(ago(S.loAgo)), f(S.lo))
	kv(c, "Range", ("%s (%.1f%%)"):format(f(S.range), S.rangeP))
	kv(c, "Daily swing (volatility)", ("%.2f%%"):format(S.vol))
	kv(c, "Up days", ("%d of %d"):format(S.up, S.days))
	kv(c, ("Best day (%s)"):format(ago(S.bestAgo)), pct(S.best))
	kv(c, ("Worst day (%s)"):format(ago(S.worstAgo)), pct(S.worst))
end
local function exIpos(s, now)
	local IT = require(Shared:WaitForChild("IPOTrade"))
	local ok, raw = pcall(function()
		return game:GetService("HttpService"):JSONDecode(RS:GetAttribute(IT.ATTR) or "[]")
	end)
	local list = {}
	for _, v in ipairs(ok and type(raw) == "table" and raw or {}) do
		local x = type(v) == "table" and IT.Clean(v, v.id)
		if x then
			table.insert(list, x)
		end
	end
	return ExDash.Listed(list, IT.Px, now), ExDash.IpoLive(s, list, IT.Stat, now), RS:GetAttribute(IT.OKATTR)
end
function D.exch(body, ctx)
	local s = ctx.state
	local x = s.exch
	local now = math.floor(workspace:GetServerTimeNow()) -- server exchange day (skewed client clocks)
	local px, op, hist = prices()
	local a = ctx.exAct and ctx.exAct() or 0
	local own = Exchange.Own(s)
	local st = ExDash.Stats(s, { now = now, act = a, px = px, open = op })
	local bd = require(Shared:WaitForChild("ExStock")).Board()
	local owner = RS:GetAttribute("NyseOwner") or 0
	title(body, (own and esc(x.name) or type(bd.nm) == "string" and owner ~= 0 and esc(bd.nm) or "Stock exchange") .. " 🏛", "Wall Street, " .. Exchange.C.city .. " · market open")
	local ipos, live, ipoOk = exIpos(s, now)
	if own then
		kpis(body, {
			{ "📈", "1e2a4a", "Volume today", money(st.vol), ("%d player trade%s"):format(st.n, st.n == 1 and "" or "s") },
			{ "💵", "1e3a34", "Fee income today", money(st.fee), ("%s/hr now · %s all time"):format(money(st.hr), money(st.tot)) },
			{ "📊", "3a321e", "Meridian 30 index", Rigs.Num(st.ix), ("%s today · activity ×%.2f"):format(pct(st.ich), st.act), st.ich >= 0 and C.good or C.redl },
			{ "🏦", "3a361e", "Account", money(st.acct), "capital held by the exchange" },
		})
		kpis(body, {
			{ "🤝", "1e293b", "Commissions", money(st.com), "paid into the exchange account today" },
			{ "🤖", "2e1e4a", "AI investors", money(st.ai), ("volume today · %s/hr in fees"):format(money(st.aiHr)) },
		})
	else
		local c = card(body, "🏛 The exchange")
		if owner ~= 0 then
			lbl(c, ("%s is owned by <b>%s</b>. There is only one stock exchange on the server: buy from its stock and sell back in the Exchange app, or route your Stocks app trades through it (0.4%% fee per trade, paid to its owner)."):format(esc(type(bd.nm) == "string" and bd.nm or "The exchange"), esc(type(bd.on) == "string" and bd.on or "another player")), 13, C.mut, SANS, { AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() })
		else
			lbl(c, ("Own the trading floor: open your own exchange in %s (only one on the server, %s). It earns fees from every trade on it, and other players can route their trades through it."):format(Exchange.C.city, money(Exchange.C.cost)), 13, C.mut, SANS, { AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nx() })
			item(c, "🏛 Meridia Stock Exchange", "Sole owner · you must be in New York", "Open · " .. money(Exchange.C.cost), function()
				ctx.act("exch", "buy", "Meridia Stock Exchange")
			end, "go", s.cash < Exchange.C.cost)
		end
		item(c, "Exchange app", "Buy, sell back, where your trades go", "Open", function()
			go(ctx, "app:exch")
		end)
		-- web exApp: "<owner> offers it to you for $X" (exAccept)
		local of = require(Shared:WaitForChild("ExStock")).OfferSeen()
		if of and tonumber(of.to) == game:GetService("Players").LocalPlayer.UserId and not s.exbuy then
			local id, p = of.id, tonumber(of.p) or 0
			item(c, ("%s offers it to you"):format(esc(of.on or "The owner")), "for " .. money(p), "Buy for " .. money(p), function()
				ctx.act("exstk", "accept", id, p)
			end, "go", (s.cash or 0) < p)
		end
		kpis(body, { { "📊", "3a321e", "Meridian 30 index", Rigs.Num(st.ix), ("%s today · activity ×%.2f"):format(pct(st.ich), st.act), st.ich >= 0 and C.good or C.redl } })
	end
	exChart(body, ctx)
	-- Your holdings
	do
		local rows, tv, tc = ExDash.Holdings(s, px)
		local c = card(body, "Your holdings · " .. money(tv), "P/L " .. pl(tv - tc))
		if #rows == 0 then
			kv(c, "No holdings yet. Buy shares in the Exchange app.", "")
		end
		for _, r in ipairs(rows) do
			kv(c, ('<b>%s</b> <font color="#9aa8bd">%s · %s</font>'):format(esc(r.n), esc(r.d), r.q >= 1e3 and Rigs.Num(r.q) or (("%.4f"):format(r.q):gsub("0+$", ""):gsub("%.$", ""))), money(r.v) .. "  " .. pl(r.v - r.c))
		end
	end
	-- Commodity futures (web futExCard; trading is the Futures phone app)
	do
		local F = require(Shared:WaitForChild("Futures"))
		local rows, oi, np, fvol = ExDash.Fut(s, F, now)
		local c = card(body, "Commodity futures", table.concat(F.C.exp, " / ") .. "-day contracts · cash-settled")
		local function fpx(v)
			return v >= 100 and money(v) or ("$%.2f"):format(v)
		end
		for _, r in ipairs(rows) do
			kv(c, r.ico .. " " .. r.n, ("spot %s · 14d %s"):format(fpx(r.spot), fpx(r.p14)))
		end
		kv(c, ("Your open interest · %d position%s"):format(np, np == 1 and "" or "s"), money(oi))
		kv(c, "Your futures volume today", money(fvol))
		item(c, "Trade futures", "Long or short in the Futures app (20% margin, 0.1% fee)", "Open", function()
			go(ctx, "app:fut")
		end)
	end
	-- Live trades (AI funds and rival companies; web exAiTrades)
	local feed = { list = {}, tn = 0, tr = {}, ipo = 0 }
	if own then
		local F = require(Shared:WaitForChild("Futures"))
		local fut = {}
		for _, k in ipairs(F.ORDER) do
			table.insert(fut, F.K[k].n)
		end
		local riv = {}
		for _, r in ipairs(require(Shared:WaitForChild("Retail")).RIVALS) do
			table.insert(riv, r.n)
		end
		feed = ExDash.Feed(s, { now = now, act = a, px = px, open = op, ipo = live, fut = fut, exps = F.C.exp, rivals = riv })
		if #feed.list > 0 then
			local c = card(body, "Live trades", ("%d AI trades today · %s volume · %s commission"):format(feed.tn, money(st.ai), money(st.ai * Exchange.C.com)))
			lbl(c, "⭐ = a stock you own · 🆕 = a player company (IPO)", 11, C.mut, SANS, { LayoutOrder = nx() })
			for _, e in ipairs(feed.list) do
				item(c, ('%s %s %s %s%s%s   <font color="#%s">%s</font>'):format(e.r == 1 and "🏢" or "🤖", esc(e.f), e.sell == 1 and "sold" or "bought", esc(e.s), e.me == 1 and " ⭐" or "", e.ipo == 1 and " 🆕" or "", e.sell == 1 and "dc2626" or "16a34a", money(e.v)), "you earned " .. money(e.c))
			end
			if #feed.tr > 0 then
				local t = {}
				for _, r in ipairs(feed.tr) do
					table.insert(t, esc(r.f) .. " " .. money(r.v))
				end
				lbl(c, "Top traders today: " .. table.concat(t, " · "), 12, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
			end
		end
		-- the AI funds (web EXAIF) trading on your exchange: each fund's volume today and the 0.1% commission it paid you
		if feed.tn > 0 then
			local fc = card(body, "🤖 AI funds", ("%d funds · %s/hr of volume at today's activity"):format(#feed.funds, money(st.aiVol)))
			for _, r in ipairs(feed.funds) do
				kv(fc, ('%s <font color="#9aa8bd">· you earned %s</font>'):format(esc(r.f), ExDash.MoneyC(r.c, money)), money(r.v))
			end
			lbl(fc, "AI investors trade through your exchange all day and pay the 0.1% commission on every trade. Rival companies trade here too (Top traders today).", 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
		end
	end
	local L, R = cols(body, 0.62)
	if own then
		local ac = card(L, "🏦 Exchange account")
		kv(ac, "Balance", money(st.acct))
		kv(ac, "Flowing in", money(st.hr) .. "/hr")
		item(ac, "Withdraw everything", "Moves the account to your cash", "Withdraw all", function()
			ctx.act("exch", "out", math.floor(x.cap or 0))
		end, "go", st.acct <= 0)
		item(ac, "Deposit", "Top up the exchange account", "Deposit $1B", function()
			ctx.act("exch", "in", 1e9)
		end, nil, s.cash < 1e9)
		local tc = card(L, "Trade on " .. esc(x.name))
		lbl(tc, "Stock up the exchange, and see what players buy and sell back, in the Exchange app. Tap Trade on any mover to open its trade card.", 12, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
		item(tc, "Exchange app", "Stock up · Move my shares in · Unstock · accounts", "Open", function()
			go(ctx, "app:exch")
		end, "go")
	end
	exMovers(L, ctx, px, op, hist)
	do
		local c = card(L, "Listed player companies")
		if #ipos == 0 then
			empty(c, ipoOk == false and "The player stock market is unavailable here." or "No player company is listed yet.")
		end
		for _, y in ipairs(ipos) do
			item(c, ("<b>%s</b>  %s"):format(esc(y.tk), esc(y.name)), ("%s · market cap %s"):format(fmtPx(y.px), money(y.cap)), "Trade", function()
				pcall(require(Shared:WaitForChild("IPOTrade")).Pick, y.id)
				go(ctx, "app:pstk")
			end)
		end
	end
	if own then
		local fc = card(R, "Fee income · 14 days")
		if #st.hist > 1 then
			spark(fc, st.hist, 60)
		else
			empty(fc, "History builds up day by day.")
		end
		lbl(fc, ("Base fees: %s/hr × market activity (busier on big-move days)."):format(money(Exchange.C.base)), 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
		local mc = card(R, "Manager")
		if st.mgr then
			item(mc, "👔 On duty", ("+%d%% fee income (level %d) · salary %s/hr"):format(math.floor((Exchange.Boost(s) - 1) * 100 + 0.5), Exchange.MgrLv(s), money(st.mgrSal)), "Let go", function()
				ctx.act("exch", "fire")
			end, "red")
		else
			item(mc, "No manager", ("+25%% fee income · salary %s/hr"):format(money(Exchange.C.mgrSal)), "Hire " .. money(Exchange.C.mgrHire), function()
				ctx.act("exch", "mgr")
			end, "go", s.cash < Exchange.C.mgrHire)
		end
		-- web exApp sale card (exOffer / exUnoffer): the offer itself is made in the Exchange app
		do
			local of = require(Shared:WaitForChild("ExStock")).OfferSeen()
			local sc = card(R, "Sell your exchange")
			if of and tonumber(of.u) == owner then
				item(sc, ("Offered to <b>%s</b>"):format(esc(of.tn or "a player")), ("for %s · you get paid when they accept"):format(money(tonumber(of.p) or 0)), "Withdraw offer", function()
					ctx.act("exstk", "unoffer")
				end, "red")
			else
				item(sc, "Offer it to one player at your price", "They pay you in cash and take it over", "Exchange app", function()
					go(ctx, "app:exch")
				end)
			end
		end
		local lc = card(R, "Listed companies")
		kv(lc, 'Player companies listed <font color="#9aa8bd">· AI funds trade them here</font>', tostring(#live))
		kv(lc, "Listing fees earned · 1% of every IPO", money(st.lfee))
		kv(lc, "AI volume in player stocks today", money(feed.ipo))
		for i, l in ipairs(st.lst) do
			if i > 5 then
				break
			end
			kv(lc, ("🆕 %s listed · by %s"):format(esc(l.tk or "IPO"), esc(l.by or "a player")), money(tonumber(l.v) or 0))
		end
		if #live > 0 then
			local t = {}
			for i = 1, math.min(12, #live) do
				table.insert(t, esc(live[i]))
			end
			lbl(lc, table.concat(t, " · "), 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
		end
		lbl(lc, "When a player takes their company public (IPO), 1% of the money they raise is paid to you as a listing fee. It comes out of their underwriting fee and lands in the exchange account.", 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
		local pc = card(R, "Player commissions")
		if #st.cl == 0 then
			kv(pc, "No commissions yet.", "")
		end
		for _, o in ipairs(st.cl) do
			kv(pc, ('%s <font color="#9aa8bd">on %s %s</font>'):format(esc(o.bn or "Trader"), money(tonumber(o.vol) or 0), o.fu == 1 and "of futures" or "traded"), money(tonumber(o.amt) or 0))
		end
		lbl(pc, "Other players pick your exchange in their Exchange app (Where your trades go). The 0.4% fee on every trade they make (and 0.4% of the value of every futures contract they open or close) lands in the exchange account automatically; withdraw it any time.", 11, C.mut, SANS, { LayoutOrder = nx(), AutomaticSize = Enum.AutomaticSize.Y })
	end
end

-- TRUCKING (web txRender: KPIs, hubs, contract board, active jobs, fleet, history) ---------------
local Logi = require(Shared:WaitForChild("Logistics"))
local Retail = require(Shared:WaitForChild("Retail"))
local Air = require(Shared:WaitForChild("Airline"))
D.st = { tt = "board", at = "ov", bk = "nb", bh = nil, rh = nil, rd = nil }
local function sgn(v)
	return (v >= 0 and "+" or "−") .. money(math.abs(v))
end
local function mins(sec)
	sec = math.max(0, math.floor(sec))
	return sec >= 3600 and ("%dh %02dm"):format(sec // 3600, sec % 3600 // 60) or ("%dm %02ds"):format(sec // 60, sec % 60)
end
-- empty state: cheapest cities to open a business of key k (web txEmpty / axEmpty)
local function openList(body, ctx, k, head, note)
	local b = Retail.ByKey[k]
	local cd = card(body, head)
	lbl(cd, note, 13, C.mut, SANS, { LayoutOrder = nx(), Size = UDim2.new(1, 0, 0, 34) })
	local cs = {}
	for ci, c in ipairs(Data.Cities) do
		if Retail.Block(b, c, ci, ctx.state) == "" then
			table.insert(cs, { ci, Retail.Cost(b, c) })
		end
	end
	table.sort(cs, function(x, y)
		return x[2] < y[2]
	end)
	for i = 1, math.min(8, #cs) do
		local ci, cost = cs[i][1], cs[i][2]
		local c = Data.Cities[ci]
		item(cd, c.name, ("%s to open · size %d%s"):format(money(cost), c.size or 1, k == "airline" and Air.OwnAp(ctx.state, ci) and " · your airport" or ""), "Open in " .. c.name, function()
			ctx.act("buyshop", k, ci)
		end, "go", ctx.state.cash < cost)
	end
end
function D.truck(body, ctx)
	local s = ctx.state
	local l = Logi.LG(s)
	local hubs = Logi.Hubs(s)
	local dev = ctx.isDev
	title(body, "🚚 Trucking", #hubs > 0 and (#hubs .. " hub" .. (#hubs == 1 and "" or "s")) or nil)
	if #hubs == 0 then
		openList(body, ctx, "trucking", "Buy a Trucking company to start", "Each Trucking company is a hub: rivals post freight contracts there and your trucks haul them for cash. You need to be in the city to buy.")
		return
	end
	local now, run = os.time(), 0
	for _, j in ipairs(l.jobs) do
		run += j.pay
	end
	kpis(body, {
		{ "🚛", "1e2a4a", "Trucks", ("%d / %d"):format(#l.jobs, l.trucks), "busy / in fleet" },
		{ "📋", "3a321e", "Offers", tostring(#l.offers), "on your boards" },
		{ "💲", "1e3a34", "On the road", money(run), #l.jobs .. " active contracts" },
		{ "🏁", "1e2a4a", "Delivered", tostring(l.done or 0), money(l.earned or 0) .. " earned" },
	})
	local st = D.st
	pills(body, { { "board", "Contracts" }, { "active", "Active" }, { "hubs", "Hubs" }, { "fleet", "Fleet" } }, st.tt, function(v)
		st.tt = v
		ctx.repaint()
	end)
	if st.tt == "board" then
		local cd = card(body, "Contract board", ("%d free trucks"):format(math.max(0, l.trucks - #l.jobs)))
		local os_ = {}
		for _, o in ipairs(l.offers) do
			table.insert(os_, o)
		end
		table.sort(os_, function(a, b)
			return a.pay > b.pay
		end)
		if #os_ == 0 then
			empty(cd, "No offers right now. Rivals post new contracts every minute or two.")
		end
		local full = #l.jobs >= l.trucks
		for _, o in ipairs(os_) do
			local rv = Retail.RIVALS[o.ri] and Retail.RIVALS[o.ri].n or "A rival"
			item(cd, ("%s → %s · %s"):format(Data.Cities[o.from].name, Data.Cities[o.to].name, money(o.pay)), ("%s · %d t %s · %s km · ~%s · expires in %s"):format(rv, o.tons, o.g, Rigs.Num(math.floor(o.km)), mins(Logi.JobSec(s, o)), mins(o.exp - now)), full and "Fleet busy" or "Accept", function()
				ctx.act("contract", o.id)
			end, "go", full)
		end
	elseif st.tt == "active" then
		local cd = card(body, "On the road", #l.jobs .. " contracts")
		if #l.jobs == 0 then
			empty(cd, "No trucks on the road. Accept a contract on the board.")
		end
		for _, j in ipairs(l.jobs) do
			local pc = math.clamp((now - (j.dep or now)) / math.max(1, j.arr - (j.dep or now)), 0, 1)
			item(cd, ("%s → %s%s"):format(Data.Cities[j.from].name, Data.Cities[j.to].name, j.late and ' <font color="#f59e0b">· delayed</font>' or ""), ("%d t %s · pays %s · arrives in %s"):format(j.tons, j.g, money(j.pay), mins(j.arr - now)))
			local bar = rnd(mk("Frame", { BackgroundColor3 = H("1e293b"), Size = UDim2.new(1, 0, 0, 4), LayoutOrder = nx() }, cd), 2)
			rnd(mk("Frame", { BackgroundColor3 = H("3b82f6"), BorderSizePixel = 0, Size = UDim2.new(pc, 0, 1, 0) }, bar), 2)
		end
	elseif st.tt == "hubs" then
		for _, ci in ipairs(hubs) do
			local h = Logi.HB(s, ci)
			local n = 0
			for _, o in ipairs(l.offers) do
				if o.from == ci then
					n += 1
				end
			end
			local cd = card(body, Data.Cities[ci].name .. " hub", ("%d / %d offers"):format(n, Logi.Slots(s, ci)))
			for _, u in ipairs(Logi.HU) do
				local lvn, cs = h[u.k] or 0, Logi.HubCost(s, ci, u.k)
				local done = lvn >= u.max
				item(cd, ("%s · Lv %d/%d"):format(u.n, lvn, u.max), u.d, done and "Maxed" or money(cs), function()
					ctx.act("hubup", ci, u.k)
				end, nil, done or s.cash < cs)
			end
		end
		openList(body, ctx, "trucking", "Open another hub", "More hubs mean more contract boards.")
	else
		local cd = card(body, "Fleet & upgrades", l.trucks .. " trucks")
		if Logi.Lvl(s, "dispatch") > 0 then
			item(cd, "Auto-dispatch", l.auto and "On: hubs take the best-paying offers when trucks are free" or "Off: you accept contracts yourself", l.auto and "Turn off" or "Turn on", function()
				ctx.act("logiauto")
			end, l.auto and "go" or nil)
		end
		for _, u in ipairs(Logi.LU) do
			local lvn = u.k == "trucks" and (l.trucks - 2) or Logi.Lvl(s, u.k)
			local done = u.k ~= "trucks" and lvn >= u.max
			local cs = Logi.UpCost(s, u.k)
			item(cd, u.k == "trucks" and (u.n .. " · " .. l.trucks .. " owned") or ("%s · Lv %d/%d"):format(u.n, lvn, u.max), u.d, done and "Maxed" or money(cs), function()
				ctx.act("logiup", u.k)
			end, nil, done or s.cash < cs)
		end
		local hc = card(body, "Rival reputation")
		local any = false
		for i, r in ipairs(Retail.RIVALS) do
			local rp = l.rep[tostring(i)]
			if rp and rp > 0 then
				any = true
				kv(hc, r.n, ("+%d%% pay"):format(rp * 2))
			end
		end
		if not any then
			empty(hc, "Deliver contracts to build reputation with each rival: +2% pay per delivery, up to +100%.")
		end
	end
	if dev then
		return
	end
end

-- AIRLINE (web axRender: Overview, Fleet, Routes, Upgrades, History) -----------------------
local function cyc(p, t, opts, cur, cb)
	-- a select box as a row of buttons: label + ‹ value ›
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = nx() }, p)
	lbl(r, t, 13, C.ink, BOLD, { Size = UDim2.new(0, 90, 1, 0) })
	local idx = 1
	for i, o in ipairs(opts) do
		if o[1] == cur then
			idx = i
		end
	end
	local function bt(x, w, s2, d)
		local b = rnd(mk("TextButton", { Text = s2, TextSize = 13, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("0b1220"), Position = UDim2.new(0, x, 0, 2), Size = UDim2.new(0, w, 1, -4) }, r), 8)
		str(b, H("334155"))
		b.Activated:Connect(function()
			if #opts > 0 then
				cb(opts[(idx - 1 + d) % #opts + 1][1])
			end
		end)
	end
	bt(92, 30, "‹", -1)
	lbl(r, opts[idx] and opts[idx][2] or "—", 13, Color3.new(1, 1, 1), SANS, { Position = UDim2.new(0, 130, 0, 0), Size = UDim2.new(1, -176, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
	local b = rnd(mk("TextButton", { Text = "›", TextSize = 13, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("0b1220"), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 2), Size = UDim2.new(0, 30, 1, -4) }, r), 8)
	str(b, H("334155"))
	b.Activated:Connect(function()
		if #opts > 0 then
			cb(opts[idx % #opts + 1][1])
		end
	end)
	return idx
end
function D.air(body, ctx)
	local s = ctx.state
	local a = Air.S(s)
	local H_ = Air.Hubs(s)
	local st = D.st
	local now = os.time()
	title(body, "✈️ Airline", #H_ > 0 and (#a.pl .. " planes · " .. #a.rt .. " routes") or nil)
	if #H_ == 0 then
		openList(body, ctx, "airline", "Buy an Airline to start", "Each Airline is a hub. Buy planes, base them at your hubs and fly them on routes to any airport city. You need to be in the city to buy.")
		return
	end
	local function isHub(ci)
		for _, x in ipairs(H_) do
			if x == ci then
				return true
			end
		end
	end
	if not isHub(st.bh) then
		st.bh = H_[1]
	end
	if not isHub(st.rh) then
		st.rh, st.rd = H_[1], nil
	end
	local d = Air.Day(s)
	local flying = 0
	for _, p in ipairs(a.pl) do
		if p.r and (p.nx or 0) > 0 then
			flying += 1
		end
	end
	kpis(body, {
		{ "✈️", "1e2a4a", "Planes", ("%d / %d"):format(flying, #a.pl), "flying / owned" },
		{ "🧭", "3a321e", "Routes", tostring(#a.rt), #H_ .. " hubs" },
		{ "💲", "1e3a34", "Today", sgn(d.net), Rigs.Num(d.pax) .. " passengers", d.net >= 0 and C.good or C.redl },
		{ "🏷", "1e2a4a", "Fleet value", money(Air.FleetVal(s)), Rigs.Num(a.legs) .. " flights flown" },
	})
	pills(body, { { "ov", "Overview" }, { "fleet", "Fleet" }, { "routes", "Routes" }, { "up", "Upgrades" }, { "hist", "History" } }, st.at, function(v)
		st.at = v
		ctx.repaint()
	end)
	local function rtName(r)
		return Data.Cities[r.a].name .. " ⇄ " .. Data.Cities[r.b].name
	end
	local function rtHr(r)
		local hr = 0
		for _, p in ipairs(a.pl) do
			if p.r == r.id then
				local e = Air.Est(s, p.k, r, 0)
				hr += e.net / math.max(1, e.sec) * 3600
			end
		end
		return hr
	end
	if st.at == "ov" then
		local L_, R_ = cols(body, 0.6)
		local ch = card(L_, "Profit by hour", "last 24 hours")
		local pts = {}
		for i = #a.hh, 1, -1 do
			table.insert(pts, a.hh[i].rev - a.hh[i].cost)
		end
		if #pts < 2 then
			empty(ch, "Fly some routes to see your airline's hourly results.")
		else
			spark(ch, pts, 110)
		end
		local tr = card(L_, "Top routes")
		local rs = {}
		for _, r in ipairs(a.rt) do
			table.insert(rs, { r, rtHr(r) })
		end
		table.sort(rs, function(x, y)
			return x[2] > y[2]
		end)
		if #rs == 0 then
			empty(tr, "No routes yet. Open one on the Routes tab.")
		end
		for i = 1, math.min(6, #rs) do
			kv(tr, rtName(rs[i][1]), sgn(rs[i][2]) .. "/hr", rs[i][2] >= 0 and C.good or C.redl)
		end
		local tot = card(R_, "All time")
		kv(tot, "Flights", Rigs.Num(a.legs))
		kv(tot, "Passengers", Rigs.Num(a.pax))
		kv(tot, "Cargo", Rigs.Num(a.tons) .. " t")
		kv(tot, "Revenue", money(a.rev))
		kv(tot, "Costs", money(a.cost))
		kv(tot, "Profit", sgn(a.rev - a.cost), a.rev >= a.cost and C.good or C.redl)
		kv(tot, "On time", a.legs > 0 and ("%d%%"):format(math.floor((1 - a.late / a.legs) * 100 + 0.5)) or "—")
		for _, ci in ipairs(H_) do
			local hb = Air.HB(s, ci)
			local hc = card(R_, Data.Cities[ci].name .. " hub", ("%d / %d gates"):format(Air.Based(s, ci), Air.Gates(s, ci)))
			for _, k in ipairs(Air.HORD) do
				local u, n, cs = Air.HU[k], hb[k], Air.HCost(s, ci, k)
				item(hc, ("%s · Lv %d/%d"):format(u.n, n, u.max), u.d, n >= u.max and "Maxed" or money(cs), function()
					ctx.act("air", "hup", ci, k)
				end, nil, n >= u.max or s.cash < cs)
			end
		end
	elseif st.at == "fleet" then
		local bc = card(body, "Buy a plane")
		local ho = {}
		for _, ci in ipairs(H_) do
			table.insert(ho, { ci, ("%s · %d/%d gates"):format(Data.Cities[ci].name, Air.Based(s, ci), Air.Gates(s, ci)) })
		end
		cyc(bc, "Base it at", ho, st.bh, function(v)
			st.bh = v
			ctx.repaint()
		end)
		local full = Air.Based(s, st.bh) >= Air.Gates(s, st.bh)
		for _, k in ipairs(Air.ORD) do
			local P, pr, own = Air.P[k], Air.Price(s, k), 0
			for _, p in ipairs(a.pl) do
				if p.k == k then
					own += 1
				end
			end
			item(bc, P.n .. ' <font color="#9aa8bd">· ' .. P.m .. "</font>", ("%s · %s km range · %d km/h · fuel %s/km · %d owned"):format(P.seats > 0 and (P.seats .. " seats") or (P.cargo .. " t cargo"), Rigs.Num(P.rng), P.spd, money(P.burn), own), full and "Hub full" or money(pr), function()
				ctx.act("air", "buy", k, st.bh)
			end, "go", full or s.cash < pr)
		end
		local fc = card(body, "Your planes", #a.pl .. " owned")
		if #a.pl == 0 then
			empty(fc, "No planes yet. Buy one above.")
		end
		for _, p in ipairs(a.pl) do
			local P = Air.P[p.k]
			local r = p.r and Air.Rt(s, p.r)
			local ok = r and (p.nx or 0) > 0
			local stt = ok and (("%s → %s · lands in %s"):format(Data.Cities[p.dir == 1 and r.b or r.a].name, Data.Cities[p.dir == 1 and r.a or r.b].name, mins(p.nx - now))) or "Idle: pick a route"
			item(fc, ("✈️ %s #%d%s"):format(P.n, p.id, ok and ' <font color="#22c55e">· Flying</font>' or ""), Data.Cities[p.hub].name .. " · " .. stt, "Sell " .. money(P.cost * Air.C.sell), function()
				ctx.act("air", "sell", p.id)
			end, "red")
			local ro = { { 0, "— no route —" } }
			for _, x in ipairs(a.rt) do
				if x.a == p.hub and Air.P[p.k].rng >= Air.Km(x) then
					table.insert(ro, { x.id, rtName(x) })
				end
			end
			cyc(fc, "Route", ro, p.r or 0, function(v)
				ctx.act("air", "assign", p.id, v ~= 0 and v or nil)
			end)
		end
	elseif st.at == "routes" then
		local oc = card(body, "Open a route")
		local ho = {}
		for _, ci in ipairs(H_) do
			table.insert(ho, { ci, Data.Cities[ci].name })
		end
		cyc(oc, "From hub", ho, st.rh, function(v)
			st.rh, st.rd = v, nil
			ctx.repaint()
		end)
		local hc = Data.Cities[st.rh]
		local ds = {}
		for ci, c in ipairs(Data.Cities) do
			if ci ~= st.rh and Air.HasAirport(c) then
				local km = Fleet.Km(hc, c)
				if km <= 14000 then
					table.insert(ds, { ci, km })
				end
			end
		end
		table.sort(ds, function(x, y)
			return x[2] < y[2]
		end)
		local dopt = {}
		for _, x in ipairs(ds) do
			table.insert(dopt, { x[1], ("%s · %s km · size %d"):format(Data.Cities[x[1]].name, Rigs.Num(math.floor(x[2])), Data.Cities[x[1]].size or 1) })
		end
		if not st.rd and dopt[1] then
			st.rd = dopt[1][1]
		end
		cyc(oc, "To", dopt, st.rd, function(v)
			st.rd = v
			ctx.repaint()
		end)
		if st.rd then
			local tmp = { id = -1, a = st.rh, b = st.rd, p = 1 }
			local ks, parts = Air.Fits(tmp), {}
			for _, k in ipairs(ks) do
				local e = Air.Est(s, k, tmp, 0)
				table.insert(parts, ("%s: %s · %s"):format(Air.P[k].n, sgn(e.net), mins(e.sec)))
			end
			item(oc, "Per flight (estimate)", #ks > 0 and table.concat(parts, " · ") or "Too far for any plane", "Open route · " .. money(Air.C.rtFee), function()
				ctx.act("air", "ropen", st.rh, st.rd)
			end, "go", s.cash < Air.C.rtFee or #ks == 0)
			lbl(oc, "Landing rights cost " .. money(Air.C.rtFee) .. " once.", 11, C.mut, SANS, { LayoutOrder = nx() })
		end
		local rc = card(body, "Your routes", #a.rt .. " open")
		if #a.rt == 0 then
			empty(rc, "No routes yet.")
		end
		for _, r in ipairs(a.rt) do
			local n, lf = 0, 0
			local pls = 0
			for _, p in ipairs(a.pl) do
				if p.r == r.id then
					pls += 1
					if Air.P[p.k].seats > 0 then
						n += 1
						lf += Air.Est(s, p.k, r, 0).lf
					end
				end
			end
			local hr = rtHr(r)
			local row = item(rc, rtName(r) .. (Air.OwnAp(s, r.b) and ' <font color="#22c55e">· your airport</font>' or ""), ("%s km · %d plane%s · %s · %s/hr · fares ×%.1f"):format(Rigs.Num(math.floor(Air.Km(r))), pls, pls == 1 and "" or "s", n > 0 and (math.floor(lf / n * 100 + 0.5) .. "% full") or "no passenger planes", sgn(hr), r.p), "Close", function()
				ctx.act("air", "rclose", r.id)
			end, "red")
			for i, dd in ipairs({ { -1, "−" }, { 1, "+" } }) do
				local b = rnd(mk("TextButton", { Text = dd[2], TextSize = 14, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("111a2e"), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -80 - (2 - i) * 36, 0.5, 0), Size = UDim2.new(0, 30, 0, 30) }, row), 8)
				str(b, H("334155"))
				b.Activated:Connect(function()
					ctx.act("air", "fare", r.id, dd[1])
				end)
			end
		end
	elseif st.at == "up" then
		local uc = card(body, "Airline upgrades")
		for _, k in ipairs(Air.UORD) do
			local u, n, cs = Air.U[k], Air.Lv(s, k), Air.UCost(s, k)
			item(uc, ("%s · Lv %d/%d"):format(u.n, n, u.max), u.d, n >= u.max and "Maxed" or money(cs), function()
				ctx.act("air", "up", k)
			end, nil, n >= u.max or s.cash < cs)
		end
		openList(body, ctx, "airline", "Open another hub", "Every Airline you own is another hub with its own gates.")
	else
		local hc = card(body, "Recent flights", #a.log .. " shown")
		if #a.log == 0 then
			empty(hc, "No flights yet.")
		end
		for _, g in ipairs(a.log) do
			kv(hc, ("%s → %s · %s%s"):format(Data.Cities[g.f] and Data.Cities[g.f].name or "?", Data.Cities[g.to] and Data.Cities[g.to].name or "?", Air.P[g.k] and Air.P[g.k].n or "", g.late == 1 and " · late" or ""), (g.pax > 0 and (g.pax .. " pax · ") or (g.tons .. " t · ")) .. sgn(g.net), g.net >= 0 and C.good or C.redl)
		end
	end
end

function D.Render(body, k, ctx)
	ord = 0
	D[k](body, ctx)
end
return D

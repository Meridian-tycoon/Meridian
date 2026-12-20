-- Opt-in "VANZ.CORP" HQ dashboard theme for the Desk Finance page (Mark, 2026-12-20; mock: hq-dashboard-mock, Roblox tab).
-- Classic stays the default: s.hqth = "vanz" only once the player opts in (nil = Classic, so old saves load unchanged).
-- Player-named HQ: s.hqn (filtered with TextService on the server, 2-24 chars, one rename per RENAME_CD seconds, s.hqnT).
-- Server: M.Install(handlers) adds the "hqdash" action. Client: M.Page(body, k) draws the dashboard from real save data only
-- (no daily bonus card: Roblox has no daily-bonus system yet). Both sides are lazily required, so Main.client.lua gains no locals.
local Shared = script.Parent
local M = { MAXN = 24, MINN = 2, RENAME_CD = 60 }

-- ===== rules (shared, tested in tools/test_hqdash.luau) =====
function M.On(s)
	return type(s) == "table" and s.hqth == "vanz"
end
function M.Clean(n)
	if type(n) ~= "string" then
		return ""
	end
	n = n:gsub("[%c<>\"'`&\\]", ""):gsub("%s+", " ")
	n = n:match("^%s*(.-)%s*$") or ""
	return M.Cut(n)
end
-- cut to MAXN characters (UTF-8 safe); invalid UTF-8 becomes ""
function M.Cut(n)
	local len = utf8.len(n)
	if not len then
		return ""
	end
	if len > M.MAXN then
		n = n:sub(1, utf8.offset(n, M.MAXN + 1) - 1)
	end
	return n
end
-- why a rename is refused (nil = allowed); the filter runs after this
function M.Why(s, n, now, dev)
	if (utf8.len(n) or 0) < M.MINN then
		return ("Give your HQ a name (%d-%d letters)"):format(M.MINN, M.MAXN)
	end
	local t = tonumber(s.hqnT) or 0
	if not dev and now - t < M.RENAME_CD then
		return ("You can rename again in %ds"):format(M.RENAME_CD - (now - t))
	end
	if n == s.hqn then
		return "That is already your HQ name"
	end
	return nil
end
function M.Name(s, fallback)
	return type(s.hqn) == "string" and s.hqn ~= "" and s.hqn or fallback or "My Company"
end
-- tech era: highest tier with a finished tech, and progress through the next tier
function M.Era(s, techs, tiers)
	local tech = type(s.tech) == "table" and s.tech or {}
	local era, n, done = 0, {}, {}
	for _, t in ipairs(techs or {}) do
		n[t.tier] = (n[t.tier] or 0) + 1
		if tech[t.key] then
			done[t.tier] = (done[t.tier] or 0) + 1
			era = math.max(era, t.tier + 1)
		end
	end
	local nx = math.min(era, #tiers - 1) -- 0-based tier being worked on
	local pct = (n[nx] or 0) > 0 and math.floor((done[nx] or 0) / n[nx] * 100) or 100
	return { era = era, name = tiers[math.max(1, era)] or "Startup", next = tiers[nx + 1], pct = pct }
end
-- share of revenue by business type, biggest first; the rest after 5 types goes in "Other"
function M.Mix(rows)
	local by, tot = {}, 0
	for _, r in ipairs(rows or {}) do
		local k = tostring(r.n or "?"):gsub("%s+L%d+$", "")
		by[k] = (by[k] or 0) + math.max(0, r.rev or 0)
		tot += math.max(0, r.rev or 0)
	end
	local out = {}
	for k, v in pairs(by) do
		table.insert(out, { k, v })
	end
	table.sort(out, function(a, b)
		return a[2] > b[2] or (a[2] == b[2] and a[1] < b[1])
	end)
	if #out > 6 then
		local o = 0
		for i = 6, #out do
			o += out[i][2]
		end
		for i = #out, 6, -1 do
			table.remove(out, i)
		end
		table.insert(out, { "Other", o })
	end
	for _, x in ipairs(out) do
		x[3] = tot > 0 and x[2] / tot or 0
	end
	return out, tot
end
-- goals from real save data (display only, no invented rewards)
function M.Goals(s, nw, nBiz)
	local cities = {}
	for _, x in ipairs(s.shops or {}) do
		cities[x.city or 0] = true
	end
	for _, b in ipairs(s.biz or {}) do
		cities[b.city or 0] = true
	end
	local nc = 0
	for _ in pairs(cities) do
		nc += 1
	end
	local function step(v, ladder)
		for _, x in ipairs(ladder) do
			if v < x then
				return x
			end
		end
		return ladder[#ladder]
	end
	local bt = step(nBiz, { 5, 10, 20, 40, 80, 150, 300 })
	local nt = step(nw, { 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12 })
	local ct = step(nc, { 3, 5, 10, 20, 40 })
	local tn = 0
	for _ in pairs(type(s.tech) == "table" and s.tech or {}) do
		tn += 1
	end
	local tt = step(tn, { 5, 10, 20, 40, 80 })
	return {
		{ "Own " .. bt .. " businesses", nBiz, bt, nBiz .. "/" .. bt },
		{ "Reach net worth " .. nt, nw, nt, math.floor(math.clamp(nw / nt, 0, 1) * 100) .. "%", money = nt },
		{ "Businesses in " .. ct .. " cities", nc, ct, nc .. "/" .. ct },
		{ "Research " .. tt .. " techs", tn, tt, tn .. "/" .. tt },
	}
end

-- ===== server =====
function M.Install(handlers, deps)
	local TS = game:GetService("TextService")
	function handlers.hqdash(player, s, a, x)
		if a == "theme" then
			if x == "vanz" then
				s.hqth = "vanz"
				return true, "VANZ.CORP theme on"
			elseif x == "classic" then
				s.hqth = nil
				return true, "Classic theme on"
			end
			return false, "Unknown theme"
		elseif a == "name" then
			local n = M.Clean(x)
			local now = os.time()
			local why = M.Why(s, n, now, deps and deps.isDev and deps.isDev(player))
			if why then
				return false, why
			end
			s.hqnT = now -- the cooldown counts failed filter calls too (rate limit on TextService)
			local ok, res = pcall(function()
				return TS:FilterStringAsync(n, player.UserId):GetNonChatStringForBroadcastAsync()
			end)
			if not ok or type(res) ~= "string" then
				return false, "Name check failed, try again in a minute"
			end
			if res ~= n then
				return false, "That name is not allowed"
			end
			s.hqn = n
			return true, "HQ renamed to " .. n
		end
		return false, "Unknown action"
	end
end

-- ===== client UI =====
local C = {
	bg = Color3.fromHex("0b1220"), card = Color3.fromHex("111a2b"), card2 = Color3.fromHex("1a2438"), line = Color3.fromHex("26324a"),
	ink = Color3.fromHex("f1f5f9"), muted = Color3.fromHex("94a3b8"), green = Color3.fromHex("22c55e"), red = Color3.fromHex("ef4444"),
	amber = Color3.fromHex("f5b82e"), blue = Color3.fromHex("3b82f6"), purple = Color3.fromHex("a855f7"), teal = Color3.fromHex("14b8a6"),
	gray = Color3.fromHex("64748b"),
}
local MIX = { C.green, C.teal, C.blue, C.purple, C.amber, C.gray }
M.C = C
local UI = {}
local function mk(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function rnd(o, r)
	mk("UICorner", { CornerRadius = UDim.new(0, r or 14) }, o)
	return o
end
local function pad(o, x, y)
	mk("UIPadding", { PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x), PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y) }, o)
end
local function txt(p, t, size, col, font, props)
	local l = mk("TextLabel", { BackgroundTransparency = 1, RichText = true, Text = t, TextSize = size, TextColor3 = col, Font = font or UI.SANS,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, size + 6), TextWrapped = true }, p)
	for k, v in pairs(props or {}) do
		l[k] = v
	end
	return l
end
local function btn(p, t, bg, fg, fn, props)
	local b = rnd(mk("TextButton", { Text = t, Font = UI.BOLD, TextSize = 18, TextColor3 = fg, BackgroundColor3 = bg, AutoButtonColor = true,
		Size = UDim2.new(0, 0, 0, 48), AutomaticSize = Enum.AutomaticSize.X }, p), 12)
	pad(b, 20, 0)
	for k, v in pairs(props or {}) do
		b[k] = v
	end
	b.Activated:Connect(fn)
	return b
end
local function vl(p, gap)
	mk("UIListLayout", { Padding = UDim.new(0, gap or 8), SortOrder = Enum.SortOrder.LayoutOrder }, p)
end
local function card(p, order, w, title, sub)
	local c = rnd(mk("Frame", { BackgroundColor3 = C.card, Size = UDim2.new(w or 1, w and w < 1 and -12 or 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, p), 18)
	mk("UIStroke", { Color = C.line, Thickness = 1.5 }, c)
	pad(c, 22, 18)
	vl(c, 10)
	if title then
		txt(c, title, 24, C.ink, UI.BOLD, { LayoutOrder = 0 })
	end
	if sub then
		txt(c, sub, 16, C.muted, UI.SANS, { LayoutOrder = 0 })
	end
	return c
end
local function row(p, order, h)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h or 0), AutomaticSize = h and Enum.AutomaticSize.None or Enum.AutomaticSize.Y, LayoutOrder = order }, p)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 16), SortOrder = Enum.SortOrder.LayoutOrder }, r)
	return r
end
local function bar(p, order, frac, col, h)
	local b = rnd(mk("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, h or 10), LayoutOrder = order }, p), 5)
	rnd(mk("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, Size = UDim2.new(math.clamp(frac, 0, 1), 0, 1, 0) }, b), 5)
	return b
end

M.rename = false -- rename box open (client)
-- k: state, act, render, money, nw, d (finData), hist (deskHist), news (newsLog), ledger (deskLedger), go (openBizDash), coName, SANS, BOLD
function M.Page(body, k)
	UI.SANS, UI.BOLD = k.SANS, k.BOLD
	local s, money, d, now = k.state, k.money, k.d, os.time()
	local Data = require(Shared:WaitForChild("GameData"))
	local Staff = require(Shared:WaitForChild("Staff"))
	local root = mk("Frame", { BackgroundColor3 = C.bg, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, body)
	rnd(root, 18)
	pad(root, 18, 16)
	vl(root, 16)
	-- news ticker (web WORLD NEWS strip): the latest real news lines
	local tk = rnd(mk("Frame", { BackgroundColor3 = Color3.fromHex("060a12"), Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 1, ClipsDescendants = true }, root), 12)
	pad(tk, 12, 0)
	rnd(txt(tk, "● WORLD NEWS", 15, Color3.fromHex("052e16"), k.BOLD, { BackgroundTransparency = 0, BackgroundColor3 = C.green, TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(0, 140, 0, 28), Position = UDim2.new(0, 0, 0.5, -14), TextWrapped = false }), 14)
	local items = {}
	for i = 1, math.min(6, #(k.news or {})) do
		table.insert(items, (tostring(k.news[i]):gsub("<[^>]->", "")))
	end
	txt(tk, table.concat(items, "  ·  "), 17, C.ink, k.SANS, { Position = UDim2.new(0, 156, 0, 0), Size = UDim2.new(1, -156, 1, 0), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, RichText = false })
	-- top stat bar: logo, player-named HQ + Rename, cash, net worth, profit / day, theme switch
	local name = M.Name(s, k.coName)
	local top = card(root, 2)
	local tr = row(top, 1, 64)
	rnd(txt(tr, string.upper(name:sub(1, 1)), 30, Color3.new(1, 1, 1), k.BOLD, { BackgroundTransparency = 0, BackgroundColor3 = C.green, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(0, 64, 0, 64), LayoutOrder = 1, RichText = false }), 14)
	local nmB = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.32, 0, 1, 0), LayoutOrder = 2 }, tr)
	txt(nmB, name, 30, C.ink, k.BOLD, { Size = UDim2.new(1, 0, 0, 36), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, RichText = false })
	local rb = mk("TextButton", { Text = "✎ Rename your HQ", Font = k.BOLD, TextSize = 17, TextColor3 = C.green, BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.new(0, 0, 0, 38), Size = UDim2.new(1, 0, 0, 26) }, nmB)
	rb.Activated:Connect(function()
		M.rename = not M.rename
		k.render()
	end)
	local stats = { { "💵", "Cash", money(s.cash or 0), C.ink }, { "💎", "Net worth", money(k.nw), C.ink },
		{ "📈", "Profit / day", (d.net >= 0 and "+" or "") .. money(d.net), d.net >= 0 and C.green or C.red } }
	for i, st in ipairs(stats) do
		local f = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.18, 0, 1, 0), LayoutOrder = 2 + i }, tr)
		txt(f, st[1] .. "  " .. st[2], 16, C.muted, k.SANS, { Position = UDim2.new(0, 0, 0, 4) })
		txt(f, st[3], 28, st[4], k.BOLD, { Position = UDim2.new(0, 0, 0, 28), Size = UDim2.new(1, 0, 0, 32), TextWrapped = false, TextScaled = false })
	end
	if M.rename then
		local rr = row(top, 2, 48)
		local box = rnd(mk("TextBox", { Text = name, PlaceholderText = "HQ name (2-24 letters)", ClearTextOnFocus = false, Font = k.SANS, TextSize = 18, TextColor3 = C.ink,
			BackgroundColor3 = C.card2, Size = UDim2.new(0.5, 0, 1, 0), LayoutOrder = 1 }, rr), 12)
		pad(box, 14, 0)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if (utf8.len(box.Text) or 0) > M.MAXN then
				box.Text = M.Cut(box.Text)
			end
		end)
		btn(rr, "Save name", C.green, Color3.fromHex("052e16"), function()
			if k.act("hqdash", "name", box.Text) then
				M.rename = false
			end
			k.render()
		end, { LayoutOrder = 2 })
		btn(rr, "Cancel", C.card2, C.ink, function()
			M.rename = false
			k.render()
		end, { LayoutOrder = 3 })
	end
	local th = row(top, 3, 48)
	txt(th, "Theme", 17, C.muted, k.SANS, { Size = UDim2.new(0, 70, 1, 0), LayoutOrder = 1 })
	btn(th, "Classic", C.card2, C.ink, function()
		k.act("hqdash", "theme", "classic")
		k.render()
	end, { LayoutOrder = 2 })
	btn(th, "✓ VANZ.CORP", C.green, Color3.fromHex("052e16"), function() end, { LayoutOrder = 3, AutoButtonColor = false })
	-- campaign banner (real Marketing state: a running campaign, or the Marketing head ready to run one)
	local MK = require(Shared:WaitForChild("Marketing"))
	local live = MK.Live(s, now)
	local ban = card(root, 3)
	local br = row(ban, 1, 56)
	local bt = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.7, 0, 1, 0), LayoutOrder = 1 }, br)
	if #live > 0 then
		local left = math.max(0, (live[1]["end"] or now) - now)
		txt(bt, ("🔥 Marketing campaign running · %d live"):format(#live), 22, C.ink, k.BOLD)
		txt(bt, ("Next one ends in %dm"):format(math.ceil(left / 60)), 16, C.muted, k.SANS, { Position = UDim2.new(0, 0, 0, 30) })
	else
		txt(bt, "🔥 Marketing campaign: boost revenue for a few days", 22, C.ink, k.BOLD)
		txt(bt, Staff.Has(s, "mkt") and "Your Marketing head can run one now" or "Hire a Marketing head in the Office for +6% revenue and campaigns", 16, C.muted, k.SANS, { Position = UDim2.new(0, 0, 0, 30) })
	end
	btn(br, #live > 0 and "Open campaigns" or "Launch campaign", C.amber, Color3.fromHex("1f1300"), function()
		k.go("app:" .. MK.APP[1])
	end, { LayoutOrder = 2 })
	-- 4 KPIs
	local unst = 0
	for _, r in ipairs(d.rows) do
		if r.status == "Unstaffed" then
			unst += 1
		end
	end
	local heads = 0
	for _ in pairs(type(s.off) == "table" and type(s.off.d) == "table" and s.off.d or {}) do
		heads += 1
	end
	local kr = row(root, 4)
	for i, kp in ipairs({
		{ "💵", "Revenue / day", money(d.rev), C.ink, #d.rows .. " businesses selling" },
		{ "💸", "Costs / day", money(d.exp), C.ink, "Wages " .. money(d.cats.wages) .. " · HQ, loans" },
		{ "📈", "Net profit / day", (d.net >= 0 and "+" or "") .. money(d.net), d.net >= 0 and C.green or C.red, d.rev > 0 and ("Margin %.1f%%"):format(d.net / d.rev * 100) or "No sales yet" },
		{ "🏢", "Businesses", tostring(#d.rows), C.ink, unst .. " unstaffed · Office heads " .. heads },
	}) do
		local c = card(kr, i, 0.25)
		txt(c, kp[1] .. "  " .. kp[2], 17, C.muted, k.SANS, { LayoutOrder = 1 })
		txt(c, kp[3], 34, kp[4], k.BOLD, { LayoutOrder = 2, TextWrapped = false })
		txt(c, kp[5], 15, C.muted, k.SANS, { LayoutOrder = 3 })
	end
	-- tech era + goals
	local mr = row(root, 5)
	local era = M.Era(s, Data.Tech, Data.Tiers)
	local te = card(mr, 1, 0.5, "🔬 Tech era", ("Era %d · %s%s"):format(era.era, era.name, era.next and (" · " .. era.pct .. "% of " .. era.next) or ""))
	bar(te, 1, era.pct / 100, C.green, 12)
	txt(te, ("Research points: <b>%s</b>"):format(tostring(math.floor(tonumber(s.rp) or 0))), 18, C.ink, k.SANS, { LayoutOrder = 2 })
	btn(te, "Open Research", C.card2, C.ink, function()
		k.go("app:research")
	end, { LayoutOrder = 3 })
	local go = card(mr, 2, 0.5, "🎯 Goals", "Milestones from your empire")
	for i, g in ipairs(M.Goals(s, k.nw, #d.rows)) do
		local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = i }, go)
		txt(r, g.money and ("Reach " .. money(g.money) .. " net worth") or g[1], 18, C.ink, k.SANS, { Size = UDim2.new(0.5, 0, 1, 0), TextWrapped = false })
		local b = bar(r, 0, g[2] / g[3], C.green, 8)
		b.Position, b.Size = UDim2.new(0.52, 0, 0.5, -4), UDim2.new(0.3, 0, 0, 8)
		txt(r, g[4], 16, C.muted, k.SANS, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	end
	-- profit chart (this session's real samples) + business mix
	local cr = row(root, 6)
	local ch = card(cr, 1, 0.6, "📊 Net profit per day", "Sampled live this session · all companies")
	local plot = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 200), LayoutOrder = 1 }, ch)
	local h = k.hist or {}
	local n0 = math.max(1, #h - 29)
	local mx = 1
	for i = n0, #h do
		mx = math.max(mx, math.abs(h[i].net or 0))
	end
	if #h == 0 then
		txt(plot, "Profit samples appear here as the game runs.", 16, C.muted, k.SANS)
	end
	for i = n0, #h do
		local v = h[i].net or 0
		local f = math.max(0.02, math.abs(v) / mx)
		rnd(mk("Frame", { BackgroundColor3 = v >= 0 and C.green or C.red, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new((i - n0) / 30, 2, 1, 0), Size = UDim2.new(1 / 30, -4, f, 0) }, plot), 3)
	end
	local mixC = card(cr, 2, 0.4, "🧩 Business mix", "Share of daily revenue")
	local mix = M.Mix(d.rows)
	local stack = rnd(mk("Frame", { BackgroundColor3 = C.line, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = 1, ClipsDescendants = true }, mixC), 8)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder }, stack)
	for i, x in ipairs(mix) do
		mk("Frame", { BackgroundColor3 = MIX[i] or C.gray, BorderSizePixel = 0, Size = UDim2.new(x[3], 0, 1, 0), LayoutOrder = i }, stack)
		txt(mixC, ("<font color=\"#%s\">●</font>  %s %d%%"):format((MIX[i] or C.gray):ToHex(), (x[1]:gsub("[<>&]", "")), math.floor(x[3] * 100 + 0.5)), 17, C.ink, k.SANS, { LayoutOrder = 1 + i })
	end
	if #mix == 0 then
		txt(mixC, "No revenue yet.", 16, C.muted, k.SANS, { LayoutOrder = 2 })
	end
	-- head office + activity
	local lr = row(root, 7)
	local ho = card(lr, 1, 0.6, "👔 Head office", heads .. " department heads")
	local grid = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, ho)
	mk("UIGridLayout", { CellSize = UDim2.new(0.333, -10, 0, 70), CellPadding = UDim2.new(0, 12, 0, 12), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	for i, o in ipairs(Staff.OFD) do
		if Staff.Has(s, o[1]) then
			local c = rnd(mk("Frame", { BackgroundColor3 = C.card2, LayoutOrder = i }, grid), 12)
			pad(c, 12, 8)
			txt(c, ("%s · Lv %d"):format(o[3], Staff.Lv(s.off.d[o[1]], now)), 18, C.ink, k.SANS, { TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
			txt(c, o[5], 13, C.green, k.SANS, { Position = UDim2.new(0, 0, 0, 26), Size = UDim2.new(1, 0, 0, 28), TextTruncate = Enum.TextTruncate.AtEnd, RichText = false })
		end
	end
	if heads == 0 then
		txt(ho, "No heads hired yet. Hire them in the Office.", 16, C.muted, k.SANS, { LayoutOrder = 2 })
	end
	btn(ho, "Open Office", C.card2, C.ink, function()
		k.go("app:" .. Staff.KEY)
	end, { LayoutOrder = 3 })
	local ac = card(lr, 2, 0.4, "⚡ Activity")
	local led = k.ledger or {}
	for i = 1, math.min(6, #led) do
		local e = led[i]
		local ago = now - (e.t or now)
		local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = i }, ac)
		txt(r, tostring(e.d) .. ("  <font color=\"#%s\"><b>%s%s</b></font>"):format(e.a >= 0 and "22c55e" or "ef4444", e.a >= 0 and "+" or "", money(e.a)), 16, C.ink, k.SANS,
			{ Size = UDim2.new(0.82, 0, 1, 0), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd })
		txt(r, ago < 60 and "now" or (math.floor(ago / 60) .. "m"), 14, C.muted, k.SANS, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	end
	if #led == 0 then
		txt(ac, "Cash movements appear here as they happen.", 16, C.muted, k.SANS, { LayoutOrder = 1 })
	end
end
-- Classic page: the opt-in button (a small row on top of the Finance page)
function M.OptIn(body, k)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 0 }, body)
	UI.BOLD = k.BOLD
	btn(r, "✨ Try the VANZ.CORP HQ theme", C.green, Color3.fromHex("052e16"), function()
		k.act("hqdash", "theme", "vanz")
		k.render()
	end, { TextSize = 16, Size = UDim2.new(0, 0, 0, 40) })
end
return M

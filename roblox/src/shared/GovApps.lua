-- Presidential computer government windows, drawn like the web game's PCW windows (index.html PCW.eo/bud/poll/dip/red/nuke/spy/cc/mba/cal/ad/ars, .pcw/.pw-it/.pw-b CSS).
-- Client only. GovApps.Render(body, key, ctx) fills a scrolling body; ctx = {state, act(kind, ...), repaint()}.
local Shared = script.Parent
local Pres = require(Shared:WaitForChild("Pres"))
local Data = require(Shared:WaitForChild("GameData"))
local Army = require(Shared:WaitForChild("Army"))
local Office = require(Shared:WaitForChild("Office"))
local War = require(Shared:WaitForChild("War"))
local Dip = require(Shared:WaitForChild("Diplomacy"))

local G = {}
local H = Color3.fromHex
G.COL = {
	win = H("0b1220"), hd = H("141d30"), hdb = H("1c2840"), ink = H("e6ebf5"), mut = H("9aa8bd"), line = H("2a3750"),
	btn = H("1c2840"), on = H("1d4ed8"), onl = H("60a5fa"), red = H("b91c1c"), redl = H("ef4444"), warn = H("7c2d12"), tag = H("334155"),
	good = H("22c55e"), amber = H("eab308"), orange = H("f97316"), blue = H("60a5fa"),
}
local C = G.COL
local SANS, BOLD, MONO = Enum.Font.Gotham, Enum.Font.GothamBold, Enum.Font.Code
G.SIZE = { cc = Vector2.new(1180, 700), mba = Vector2.new(1000, 470) }
G.KEYS = { eo = 1, bud = 1, poll = 1, dip = 1, red = 1, nuke = 1, cc = 1, mba = 1, spy = 1, cal = 1, ad = 1, ars = 1 }
G.TITLE = { eo = "Executive Orders", bud = "National Budget", poll = "Polls & Elections", dip = "Diplomacy", red = "Red Phone", nuke = "Nuclear Briefcase", cc = "Command Center", mba = "Military Base", spy = "Spy Feed", cal = "Calendar", ad = "Air Defence", ars = "Arsenal & WMD" }
G.ICON = { eo = "🖋", bud = "💰", poll = "🗳", dip = "🤝", red = "☎️", nuke = "☢️", cc = "🚨", mba = "🏰", spy = "🛰", cal = "📅", ad = "🛡", ars = "🚀" }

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
local function str(o, col, th)
	mk("UIStroke", { Color = col or C.line, Thickness = th or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
	return o
end
local function list(o, gap, dir)
	mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, gap or 6), FillDirection = dir or Enum.FillDirection.Vertical, Wraps = dir == Enum.FillDirection.Horizontal }, o)
end
local function pad(o, x, y)
	mk("UIPadding", { PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x), PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y) }, o)
end
local money = Pres.Money
local function dur(sec)
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then
		return ("%dh %dm"):format(sec // 3600, (sec % 3600) // 60)
	end
	return ("%dm %ds"):format(sec // 60, sec % 60)
end
G.Dur = dur

-- building blocks (web .pw-m, .pw-it, .pw-b, .pw-tag, pk rows)
local B = {}
G.B = B
local order = 0
local function nxt()
	order += 1
	return order
end
function B.txt(p, s, size, col, font, props)
	local t = mk("TextLabel", { BackgroundTransparency = 1, Text = s, TextSize = size or 13, TextColor3 = col or C.ink, Font = font or SANS, RichText = true, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p)
	for k, v in pairs(props or {}) do
		t[k] = v
	end
	return t
end
function B.m(p, s)
	return B.txt(p, s, 12, C.mut)
end
function B.it(p, kind)
	local f = rnd(mk("Frame", { BackgroundColor3 = kind == "nk" and C.red or C.win, BackgroundTransparency = kind == "nk" and 0.88 or 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p), 10)
	str(f, kind == "nk" and C.red or C.line)
	pad(f, 10, 10)
	list(f, 6)
	return f
end
function B.row(p)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p)
	list(r, 6, Enum.FillDirection.Horizontal)
	return r
end
-- label left, value right
function B.pk(p, k, v, col)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), LayoutOrder = nxt() }, p)
	mk("TextLabel", { BackgroundTransparency = 1, Text = k, TextSize = 13, Font = SANS, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0.6, 0, 1, 0) }, r)
	mk("TextLabel", { BackgroundTransparency = 1, Text = v, TextSize = 13, Font = BOLD, TextColor3 = col or C.ink, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 1, 0) }, r)
	return r
end
-- title row with a value on the right
function B.head(p, k, v, col)
	local r = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = nxt() }, p)
	mk("TextLabel", { BackgroundTransparency = 1, Text = k, TextSize = 13, Font = BOLD, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 1, 0) }, r)
	if v then
		mk("TextLabel", { BackgroundTransparency = 1, Text = v, TextSize = 13, Font = BOLD, TextColor3 = col or C.ink, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 1, 0) }, r)
	end
	return r
end
function B.tag(p, s, on)
	local t = rnd(mk("TextLabel", { Text = " " .. s .. " ", TextSize = 10, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = on and H("16a34a") or C.tag, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 0, 16), LayoutOrder = nxt() }, p), 999)
	pad(t, 6, 0)
	return t
end
-- kind: nil, "on", "red", "warn"; full = stretch to the width
function B.b(p, s, cb, kind, dis, full)
	local bg = kind == "on" and C.on or kind == "red" and C.red or kind == "warn" and H("3b1d1d") or C.btn
	local b = rnd(mk("TextButton", { Text = s, TextSize = 12, Font = BOLD, TextColor3 = kind == "warn" and H("fca5a5") or Color3.new(1, 1, 1), BackgroundColor3 = bg, AutoButtonColor = not dis, AutomaticSize = full and Enum.AutomaticSize.None or Enum.AutomaticSize.X, Size = full and UDim2.new(1, 0, 0, 30) or UDim2.new(0, 0, 0, 30), LayoutOrder = nxt() }, p), 8)
	pad(b, 10, 0)
	str(b, kind == "on" and C.onl or kind == "red" and C.redl or C.line)
	if dis then
		b.BackgroundTransparency = 0.45
		b.TextTransparency = 0.45
	end
	b.Activated:Connect(function()
		if not dis and cb then
			cb()
		end
	end)
	return b
end
function B.bar(p, pct, col)
	local o = rnd(mk("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.92, Size = UDim2.new(1, 0, 0, 5), LayoutOrder = nxt() }, p), 3)
	rnd(mk("Frame", { BackgroundColor3 = col, Size = UDim2.new(math.clamp(pct, 0, 1), 0, 1, 0), BorderSizePixel = 0 }, o), 3)
	return o
end
-- a drag slider 0..max with step 1; onSet(v) on release
function B.slider(p, v, max, onSet)
	local track = rnd(mk("Frame", { BackgroundColor3 = H("cbd5e1"), Size = UDim2.new(1, 0, 0, 6), LayoutOrder = nxt() }, p), 3)
	local fill = rnd(mk("Frame", { BackgroundColor3 = H("3b82f6"), BorderSizePixel = 0, Size = UDim2.new(v / max, 0, 1, 0) }, track), 3)
	local knob = rnd(mk("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = H("3b82f6"), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(v / max, 0, 0.5, 0), Size = UDim2.new(0, 16, 0, 16) }, track), 8)
	local UIS = game:GetService("UserInputService")
	local drag, cur = false, v
	local function at(x)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		cur = math.floor(a * max + 0.5)
		fill.Size = UDim2.new(cur / max, 0, 1, 0)
		knob.Position = UDim2.new(cur / max, 0, 0.5, 0)
	end
	local hit = mk("TextButton", { Text = "", BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, -8), Size = UDim2.new(1, 0, 1, 16) }, track)
	local function start(i)
		drag = true
		at(i.Position.X)
	end
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			start(i)
		end
	end)
	knob.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			start(i)
		end
	end)
	local c1, c2
	c1 = UIS.InputChanged:Connect(function(i)
		if not track.Parent then
			c1:Disconnect()
			c2:Disconnect()
			return
		end
		if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			at(i.Position.X)
		end
	end)
	c2 = UIS.InputEnded:Connect(function(i)
		if drag and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			drag = false
			onSet(cur)
		end
	end)
	return track
end
-- a dropdown: shows the current value, tapping opens a list of options below
function B.select(p, label, opts, cur, onPick, dis)
	local wrap = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p)
	list(wrap, 2)
	local shown = label
	for _, o in ipairs(opts) do
		if o[1] == cur then
			shown = o[2]
		end
	end
	local b = rnd(mk("TextButton", { Text = "  " .. shown .. "  ▾", TextSize = 13, Font = SANS, TextColor3 = dis and C.mut or Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.hd, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 1 }, wrap), 6)
	str(b, C.line)
	local open = false
	local box
	b.Activated:Connect(function()
		if dis then
			return
		end
		open = not open
		if box then
			box:Destroy()
			box = nil
		end
		if open then
			box = rnd(mk("ScrollingFrame", { BackgroundColor3 = C.hd, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, math.min(180, #opts * 26 + 4)), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4, LayoutOrder = 2 }, wrap), 6)
			list(box, 0)
			for i, o in ipairs(opts) do
				local ob = mk("TextButton", { Text = "  " .. o[2], TextSize = 13, Font = SANS, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = i }, box)
				ob.Activated:Connect(function()
					onPick(o[1])
				end)
			end
		end
	end)
	return wrap
end

-- helpers on state
local function lead(s)
	return s.pol and s.pol.r == #Office.O
end
local function myC(s)
	return s.pol and s.pol.c or "your country"
end
local function cityById(i)
	return Data.Cities[i]
end

-- windows --------------------------------------------------------------------
local W = {}
G.W = W
-- briefcase picks live only on this client (web PB)
local PB = { k = "nuke", tc = nil, c = nil, code = "", typed = "", arm = false }
-- spy map
local function worldMap(p, s, h, focus)
	local box = rnd(mk("Frame", { BackgroundColor3 = H("0b1a33"), Size = UDim2.new(1, 0, 0, h), ClipsDescendants = true, LayoutOrder = nxt() }, p), 8)
	str(box, H("1e3a8a"))
	local lo0, lo1, la0, la1 = -180, 180, -60, 85
	if focus then
		lo0, lo1, la0, la1 = 999, -999, 999, -999
		for _, c in ipairs(Data.Cities) do
			if c.country == focus then
				lo0, lo1, la0, la1 = math.min(lo0, c.lon), math.max(lo1, c.lon), math.min(la0, c.lat), math.max(la1, c.lat)
			end
		end
		if lo0 > lo1 then
			lo0, lo1, la0, la1 = -180, 180, -60, 85
		else
			local mx, my = math.max(8, (lo1 - lo0) * 0.25), math.max(6, (la1 - la0) * 0.3)
			lo0, lo1, la0, la1 = lo0 - mx, lo1 + mx, la0 - my, la1 + my
		end
	end
	for gx = 1, 5 do
		mk("Frame", { BackgroundColor3 = H("1e3a8a"), BackgroundTransparency = 0.6, BorderSizePixel = 0, Position = UDim2.new(gx / 6, 0, 0, 0), Size = UDim2.new(0, 1, 1, 0) }, box)
	end
	for gy = 1, 3 do
		mk("Frame", { BackgroundColor3 = H("1e3a8a"), BackgroundTransparency = 0.6, BorderSizePixel = 0, Position = UDim2.new(0, 0, gy / 4, 0), Size = UDim2.new(1, 0, 0, 1) }, box)
	end
	local function pos(c)
		return UDim2.new((c.lon - lo0) / (lo1 - lo0), 0, 1 - (c.lat - la0) / (la1 - la0), 0)
	end
	local cap = {}
	for _, c in ipairs(Data.Cities) do
		if not focus or c.country == focus then
			local mine = s.pol and c.country == s.pol.c
			local big = not cap[c.country]
			cap[c.country] = true
			local sz = focus and 7 or (big and 4 or 2)
			rnd(mk("Frame", { BackgroundColor3 = mine and H("facc15") or H("93c5fd"), BackgroundTransparency = mine and 0 or 0.35, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = pos(c), Size = UDim2.new(0, mine and sz + 3 or sz, 0, mine and sz + 3 or sz) }, box), 6)
			if mine and big and not focus then
				mk("TextLabel", { BackgroundTransparency = 1, Text = c.name, TextSize = 9, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0, 0.5), Position = pos(c) + UDim2.new(0, 6, 0, 0), Size = UDim2.new(0, 80, 0, 10), TextXAlignment = Enum.TextXAlignment.Left }, box)
			end
		end
	end
	if not focus then
		pcall(require(Shared:WaitForChild("WWar")).MapFx, box, s, pos, mk) -- web wlDraw marks + wwarBan
	end
	return box
end

function W.eo(body, ctx)
	local s = ctx.state
	local x = s.pres or {}
	local now = os.time()
	B.m(body, "Sign decrees straight from the desk. Each one lasts a few days, then needs a cooldown before you can sign it again.")
	for _, k in ipairs(Pres.C.eoOrder) do
		local E = Pres.C.eo[k]
		local on = ((x.eo or {})[k] or 0) > now
		local cd = ((x.eoCd or {})[k] or 0) > now
		local it = B.it(body)
		B.txt(it, E.ic .. " " .. E.n, 13, C.ink, BOLD)
		if on then
			B.tag(it, "IN FORCE · " .. dur(x.eo[k] - now), true)
		elseif cd then
			B.tag(it, "cooldown " .. dur(x.eoCd[k] - now))
		end
		B.txt(it, E.d, 12, C.mut)
		B.b(it, "Sign order", function()
			ctx.act("pres", "sign", k)
		end, nil, on or cd or not lead(s), true)
	end
end

function W.bud(body, ctx)
	local s = ctx.state
	local x = s.pres or {}
	local b = x.bud or Pres.C.bud
	local c = myC(s)
	local d = s.dip or {}
	local g = (d.gdp or {})[c] or 0
	local gr = ((d.gr or {})[c] or 0) * 100
	local now = os.time()
	local cd = (x.invCd or 0) > now and not s.devp
	local cap = g >= Dip.Base(c) * Pres.C.inv.max
	local pw, rk = 0, 1
	local all = {}
	for _, n in ipairs(Dip.COUNTRIES) do
		local v = ((d.gdp or {})[n] or Dip.Base(n)) * (0.75 + (((s.gov or {})[n] or {}).appr or 50) / 200)
		table.insert(all, { n, v })
		if n == c then
			pw = v
		end
	end
	table.sort(all, function(a1, a2)
		return a1[2] > a2[2]
	end)
	for i, a in ipairs(all) do
		if a[1] == c then
			rk = i
		end
	end
	-- web pcd-cty (presSwitch): govern another country you own from this desk
	local own = type(s.pol) == "table" and type(s.pol.own) == "table" and s.pol.own or {}
	if next(own) and lead(s) then
		local gi = B.it(body)
		B.txt(gi, "👑 Country this office governs: " .. tostring(c), 13, C.ink, BOLD)
		for n in pairs(own) do
			B.b(gi, "Govern " .. n, function()
				ctx.act("office", "govern", n)
			end, nil, false, true)
		end
	end
	local it = B.it(body)
	B.txt(it, "🏛 " .. c .. " country value", 13, C.ink, BOLD)
	B.pk(it, "GDP", "$" .. math.floor(g + 0.5) .. "bn")
	B.pk(it, "Growth today", ("%s%.2f%%"):format(gr >= 0 and "+" or "", gr), gr >= 0 and C.good or C.redl)
	B.pk(it, "National power", tostring(math.floor(pw + 0.5)))
	B.pk(it, "World rank", ("#%d of %d"):format(rk, #Dip.COUNTRIES))
	if (x.invT or 0) > 0 then
		B.pk(it, "You have invested", money(x.invT))
	end
	local iv = B.it(body)
	B.txt(iv, "🏗 Invest in the country", 13, C.ink, BOLD)
	if cd then
		B.tag(iv, "next in " .. dur(x.invCd - now))
	end
	B.txt(iv, "Spend your own cash on roads, ports and factories. GDP rises at once; once a game day. The economy slowly drifts back toward its natural size, so keep investing to stay ahead.", 12, C.mut)
	local r = B.row(iv)
	for _, f in ipairs(Pres.C.inv.tiers) do
		local cost = Pres.InvCost(s, c, f)
		B.b(r, ("+%.1f%% · %s"):format(f * 100, money(cost)), function()
			ctx.act("pres", "inv", f)
		end, nil, cd or cap or not lead(s) or s.cash < cost)
	end
	if cap then
		B.txt(iv, "The economy is at its ceiling.", 12, C.mut)
	end
	B.m(body, "Split the national budget (always 100%). Effects apply once per game day.")
	for _, k in ipairs(Pres.C.budOrder) do
		local L = Pres.C.budL[k]
		local bi = B.it(body)
		B.head(bi, L[1], (b[k] or 0) .. "%")
		B.slider(bi, b[k] or 0, 70, function(v)
			ctx.act("pres", "bud", k, v)
		end)
		B.txt(bi, L[2], 12, C.mut)
	end
end

function W.poll(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local x = s.pres or {}
	local ah = table.clone(x.ah or {})
	table.insert(ah, math.floor((p.appr or 0) + 0.5))
	while #ah > 30 do
		table.remove(ah, 1)
	end
	local tr = #ah > 1 and ah[#ah] - ah[1] or 0
	local fc = math.clamp(math.floor((p.appr or 0) + tr * 0.5 + 0.5), 0, 100)
	local out = Office.C.apprOut
	local g = (s.gov or {})[p.c or ""]
	local nx = g and g.next and g.next - os.time() or 0
	B.pk(body, "Approval now", math.floor((p.appr or 0) + 0.5) .. "%")
	B.pk(body, "30-day trend", (tr >= 0 and "+" or "") .. tr)
	B.pk(body, "Forecast next election", fc .. "%", fc >= 50 and C.good or fc >= out and H("f59e0b") or C.redl)
	B.pk(body, myC(s) .. " election in", nx > 0 and dur(nx) or "soon")
	-- chart
	local ch = rnd(mk("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.96, Size = UDim2.new(1, 0, 0, 90), LayoutOrder = nxt() }, body), 8)
	for i = 0, 40 do
		if i % 2 == 0 then
			mk("Frame", { BackgroundColor3 = C.redl, BorderSizePixel = 0, Position = UDim2.new(i / 40, 0, 1 - out / 100, 0), Size = UDim2.new(1 / 40, 0, 0, 1) }, ch)
		end
	end
	local pts = #ah < 2 and { ah[1], ah[1] } or ah
	for i = 1, #pts - 1 do
		local x1, y1 = (i - 1) / (#pts - 1), 1 - pts[i] / 100
		local x2, y2 = i / (#pts - 1), 1 - pts[i + 1] / 100
		local seg = mk("Frame", { BackgroundColor3 = C.blue, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5) }, ch)
		local function place()
			local W2, H2 = ch.AbsoluteSize.X, ch.AbsoluteSize.Y
			local ax, ay, bx, by = x1 * W2, y1 * H2, x2 * W2, y2 * H2
			local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
			seg.Size = UDim2.new(0, len + 1, 0, 2.5)
			seg.Position = UDim2.new(0, (ax + bx) / 2, 0, (ay + by) / 2)
			seg.Rotation = math.deg(math.atan2(by - ay, bx - ax))
		end
		place()
		ch:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	end
	if #ah < 2 then
		B.m(body, "History fills in once a game day.")
	end
	B.m(body, ("Red line: below %d%% you are removed from office.%s"):format(out, (p.appr or 0) < out + 10 and ' <b><font color="#ef4444">You are close to it.</font></b>' or ""))
	local it = B.it(body)
	B.txt(it, "📺 Campaign ads", 13, C.ink, BOLD)
	B.txt(it, "A national ad campaign lifts approval.", 12, C.mut)
	local cost = 0
	if (p.r or -1) >= 1 and p.c then
		local _, c2 = Office.PRq(p, s)
		cost = c2
	end
	B.b(it, "Run ads" .. (cost > 0 and (" " .. money(cost)) or ""), function()
		ctx.act("pres", "ad")
	end, nil, false, true)
	W.elect(body, ctx)
end
-- Election campaign for the next office (web elHtml, index.html 7201): ads, rallies, debates; the server prices and rolls them
function W.elect(body, ctx)
	local s = ctx.state
	local r, n = Office.Race(s)
	local O = Office.O[r]
	if not (O and n) then
		return
	end
	local c, now, E = Office.Camp(s, false), os.time(), Office.EL
	local here = Office.Here(s) == n and not s.trip
	local nw = 0
	pcall(function()
		nw = game:GetService("Players").LocalPlayer.leaderstats["Net worth"].Value
	end)
	local it = B.it(body)
	B.txt(it, ("🗳 Election campaign · %s of %s"):format(O.n, n), 13, C.ink, BOLD)
	B.pk(it, "Support", ("%d/100"):format(math.floor((c.sup or 0) + 0.5)), C.blue)
	local bar = rnd(mk("Frame", { BackgroundColor3 = H("1f2937"), Size = UDim2.new(1, 0, 0, 8), LayoutOrder = nxt() }, it), 4)
	rnd(mk("Frame", { BackgroundColor3 = H("3b82f6"), BorderSizePixel = 0, Size = UDim2.new(math.clamp((c.sup or 0) / 100, 0, 1), 0, 1, 0) }, bar), 4)
	B.pk(it, "Win chance from support", ("+%d%%"):format(math.floor(Office.ElBonus(s, r, n) * 100 + 0.5)), C.good)
	B.pk(it, "Debate win odds", ("%d%%"):format(math.floor(Office.DebateChance(s, nw) * 100 + 0.5)))
	local ac, rc, dc = Office.ElCost("ad", c), Office.ElCost("ra", c), Office.ElCost("db", c)
	local rw, dw = math.max(0, (c.rcd or 0) - now), math.max(0, (c.dcd or 0) - now)
	local full = (c.sup or 0) >= 100
	local row = B.row(it)
	B.b(row, ("Ads %s · %d/%d"):format(money(ac), c.ad or 0, E.ad.max), function()
		ctx.act("office", "camp", "ad")
	end, nil, not here or full or (c.ad or 0) >= E.ad.max or s.cash < ac)
	B.b(row, ("Rally %s%s"):format(money(rc), rw > 0 and (" · " .. dur(rw)) or ""), function()
		ctx.act("office", "camp", "ra")
	end, nil, not here or full or rw > 0 or s.cash < rc)
	B.b(row, ("Debate %s%s"):format(money(dc), dw > 0 and (" · " .. dur(dw)) or ""), function()
		ctx.act("office", "camp", "db")
	end, nil, not here or full or dw > 0 or s.cash < dc)
	if not here then
		B.m(it, ("Travel to %s to campaign."):format(n))
	end
	B.m(it, "Support is spent when you run the race and resets if you switch to a different race.")
end

-- web wlHtml: living wars (level 3+) with troops, the front, the battle under way and captured cities
local WLCOL = { a = "4aa3ff", b = "ff7a59" }
local function wlCards(body, s)
	pcall(require(Shared:WaitForChild("WWar")).Pull)
	local K = War.WlK
	local any = false
	for _, w in ipairs(s.wars or {}) do
		if (w.l or 0) >= 3 and type(w.tr) == "table" then
			if not any then
				any = true
				B.txt(body, "⚔ Living wars", 13, C.ink, BOLD)
			end
			local it = B.it(body)
			local A, Bv = War.WlSide(s, w, "a"), War.WlSide(s, w, "b")
			local T = math.max(1, A + Bv)
			local fp = math.floor((w.fp or 50) + 0.5)
			local lead = fp >= 52 and "a" or fp <= 48 and "b" or nil
			for _, sd in ipairs({ "a", "b" }) do
				local v = sd == "a" and A or Bv
				B.txt(it, ('<font color="#%s">■</font> <b>%s</b> side · %s troops<font color="#fca5a5">%s</font> · %d%%'):format(WLCOL[sd], w[sd], K(v), War.WlLost(w, sd), math.floor(v / T * 100 + 0.5)), 12, C.ink)
			end
			B.bar(it, fp / 100, H(WLCOL.a))
			B.txt(it, ("%s, %s pushing%s."):format(lead and ("<b>" .. w[lead] .. " is winning</b>") or "Stalemate", w[w.pu or "a"] or w.a, w.inv and " (invasion front)" or ""), 12, C.mut)
			local bt = type(w.bt) == "table" and Data.Cities[w.bt.c]
			if bt then
				B.txt(it, ("⚔ Battle for <b>%s</b>: %s %d%% · %s %d%%"):format(bt.name, w.a, math.floor((w.bt.ha or 0) * 100 + 0.5), w.b, math.floor((w.bt.hb or 0) * 100 + 0.5)), 12, C.mut)
			end
			for _, sd in ipairs({ "a", "b" }) do
				local held = {}
				for id, o in pairs(type(w.cc) == "table" and w.cc or {}) do
					local c = Data.Cities[tonumber(id) or 0]
					if o == sd and c then
						table.insert(held, c.name)
					end
				end
				table.sort(held)
				if #held > 0 then
					B.txt(it, ("%s holds: %s"):format(w[sd], table.concat(held, ", ")), 12, C.mut)
				end
			end
			local ev = {}
			for i, e in ipairs(type(w.ev) == "table" and w.ev or {}) do
				local c = Data.Cities[tonumber(e.c) or 0]
				if i <= 4 and c and w[e.s] then
					table.insert(ev, ("%s → %s (day %s)"):format(c.name, w[e.s], tostring(e.d)))
				end
			end
			if #ev > 0 then
				B.txt(it, "Changed hands: " .. table.concat(ev, " · "), 12, C.mut)
			end
			for _, sd in ipairs({ "a", "b" }) do
				local j = {}
				for n, o in pairs(w.al or {}) do
					if o == sd then
						table.insert(j, ("%s%s %s"):format(n, n == myC(s) and " (you)" or "", K((w.at or {})[n])))
					end
				end
				for _, x in ipairs(require(Shared:WaitForChild("WWar")).Joined(w, sd)) do -- web wlRemote: online players
					table.insert(j, ("%s (%s) %s"):format(tostring(x.name), tostring(x.c), K(x.n)))
				end
				table.sort(j)
				if #j > 0 then
					B.txt(it, ("With %s: %s"):format(w[sd], table.concat(j, ", ")), 12, C.mut)
				end
			end
		end
	end
end
-- web dipInvHtml / phInvCard: the invasion of the country you govern, with Rally defences and Fund talks
local function invCard(body, ctx)
	local s = ctx.state
	local d = s.dip
	local inv = d and type(d.inv) == "table" and d.inv or nil
	if not inv then
		return
	end
	local w = War.Find(s, inv.w)
	if not w then
		return
	end
	local warn = inv.stage ~= 2
	local rc, tc = math.floor(War.Cost(w) * Dip.INV.rallyCost + 0.5), War.Cost(w)
	local it = B.it(body, "nk")
	B.head(it, ("⚠ %s %s %s"):format(inv.by, warn and "threatens" or "is invading", inv.n), warn and "WARNING" or "INVASION", C.redl)
	if warn then
		local left = math.max(0, Dip.INV.warn - ((d.day or 0) - (inv.day or 0)))
		B.txt(it, ("Warning: attack in %d day(s)%s. Fund talks, rally defences, or raise an army (Army app)."):format(left, (inv.fort or 0) > 0 and (" · fortified +" .. math.floor(inv.fort + 0.5)) or ""), 12, C.mut)
	else
		B.txt(it, ("Front %d/100 (you lose the country at 100) · invader %s vs your defence %s. Fund talks, rally defences, or raise an army (Army app)."):format(math.floor((inv.prog or 0) + 0.5), tostring(inv.atk or "?"), tostring(inv.def or "?")), 12, C.mut)
		B.bar(it, (inv.prog or 0) / 100, C.red)
	end
	local rw = B.row(it)
	B.b(rw, "Rally " .. money(rc), function()
		ctx.act("pres", "rally")
	end, "red", s.cash < rc or (d.day or 0) < (inv.rcd or 0))
	B.b(rw, "Fund talks " .. money(tc), function()
		ctx.act("war", "peace", w.id)
	end, "warn", s.cash < tc)
end
function W.dip(body, ctx)
	local s = ctx.state
	local x = s.pres or {}
	local c = myC(s)
	invCard(body, ctx)
	wlCards(body, s)
	local it = B.it(body)
	B.txt(it, "🛡 Player alliances", 13, C.ink, BOLD)
	B.txt(it, "Roblox has no shared online world yet, so alliances are with AI governments below.", 12, C.mut)
	B.m(body, ("Relations come from the tension meters plus your own diplomacy. Envoys %s, trade deals need %d+, alliances %d+."):format(money(Pres.C.envoy), Pres.C.deal.min, Pres.C.ally.min))
	local L = {}
	for _, n in ipairs(Dip.COUNTRIES) do
		if n ~= c then
			table.insert(L, { n, Pres.Rel(s, n) })
		end
	end
	table.sort(L, function(a, b2)
		return a[2] < b2[2]
	end)
	for _, e in ipairs(L) do
		local n, r = e[1], e[2]
		local col = r >= 50 and C.good or r >= 0 and C.amber or r > -50 and C.orange or C.redl
		local ci = B.it(body)
		B.head(ci, n .. ((x.ally or {})[n] and " 🛡" or "") .. ((x.deal or {})[n] and " 🤝" or ""), (r > 0 and "+" or "") .. r, col)
		B.bar(ci, (r + 100) / 200, col)
		local rw = B.row(ci)
		B.b(rw, "🕊 Envoy", function()
			ctx.act("pres", "envoy", n)
		end)
		B.b(rw, "🤝 Trade deal", function()
			ctx.act("pres", "deal", n)
		end, nil, (x.deal or {})[n] ~= nil or r < Pres.C.deal.min)
		B.b(rw, (x.ally or {})[n] and "End alliance" or "🛡 Alliance", function()
			ctx.act("pres", "ally", n)
		end, nil, not (x.ally or {})[n] and r < Pres.C.ally.min)
		B.b(rw, "Recall ambassador", function()
			ctx.act("pres", "recall", n)
		end, "warn")
	end
end

function W.red(body, ctx)
	local s = ctx.state
	local c = myC(s)
	invCard(body, ctx)
	B.m(body, ("A direct line to a rival leader. A call costs twice a talks fund and works %d%% of the time: tension −%d."):format(math.floor(Pres.C.red.p * 100), Pres.C.red.cut))
	local any = false
	local seen = {}
	for _, w in ipairs(s.wars or {}) do
		if (w.a == c or w.b == c) and (w.l or 0) > 0 then
			local n = w.a == c and w.b or w.a
			if not seen[n] then
				seen[n] = true
				any = true
				local v = Pres.Tens(s, n)
				local it = B.it(body)
				B.head(it, n, ("%s %d/100"):format(War.L[w.l], v), H(War.COL[w.l]))
				local cost = Pres.RedCost(s, n)
				B.b(it, ("☎️ Call %s · %s"):format(n, money(cost)), function()
					ctx.act("pres", "red", n)
				end, "red", s.cash < cost or not lead(s), true)
			end
		end
	end
	if not any then
		local it = B.it(body)
		B.txt(it, ("No tension with %s right now. The line is quiet."):format(c), 12, C.mut)
	end
end

function W.nuke(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local m = p.mil or {}
	local wpn = m.wpn or {}
	local WC = require(Shared:WaitForChild("Council"))
	local ban = WC.On and WC.On(s, "nuke")
	local it = B.it(body, "nk")
	B.txt(it, "☢️ Launch authority · " .. myC(s), 13, C.ink, BOLD)
	B.txt(it, ban and '<b><font color="#ef4444">The World Council nuclear ban is in force: launches are blocked.</font></b>' or "Two steps: pick a weapon and a target, then read back the authentication code.", 12, C.mut)
	local wi = B.it(body)
	B.txt(wi, "Weapon", 13, C.ink, BOLD)
	local r = B.row(wi)
	for _, k in ipairs({ "nuke", "hbomb", "icbm" }) do
		B.b(r, ("%s · %d in stock"):format(Army.W[k].n, wpn[k] or 0), function()
			PB.k = k
			ctx.repaint()
		end, PB.k == k and "on" or nil)
	end
	local ti = B.it(body)
	B.txt(ti, "Target", 13, C.ink, BOLD)
	local tg = {}
	for n in pairs(m.wars or {}) do
		table.insert(tg, { n, n })
	end
	table.sort(tg, function(a, b2)
		return a[1] < b2[1]
	end)
	if PB.tc and not (m.wars or {})[PB.tc] then
		PB.tc, PB.c = nil, nil
	end
	B.select(ti, "Country…", tg, PB.tc, function(v)
		PB.tc, PB.c = v, nil
		ctx.repaint()
	end)
	local cs = {}
	if PB.tc then
		for i, c in ipairs(Data.Cities) do
			if c.country == PB.tc then
				table.insert(cs, { i, c.name })
			end
		end
	end
	B.select(ti, "City…", cs, PB.c, function(v)
		PB.c = v
		ctx.repaint()
	end, #cs == 0)
	if PB.arm then
		local ai = B.it(body, "nk")
		B.txt(ai, 'Authentication code: <font face="RobotoMono" size="22">' .. PB.code .. "</font>", 13, C.ink, BOLD)
		local box = rnd(mk("TextBox", { Text = PB.typed, PlaceholderText = "Type the code", TextSize = 14, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = C.hd, ClearTextOnFocus = false, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = nxt() }, ai), 6)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			PB.typed = box.Text:gsub("%D", ""):sub(1, 4)
		end)
		B.b(ai, "☢️ LAUNCH", function()
			if PB.typed ~= PB.code then
				ctx.toast("Authentication code doesn't match")
				return
			end
			PB.arm, PB.typed = false, ""
			ctx.act("army", "fire", PB.k, PB.c)
		end, "red", ban or not lead(s), true)
		B.b(ai, "Cancel", function()
			PB.arm, PB.typed = false, ""
			ctx.repaint()
		end, nil, false, true)
	else
		B.b(body, "🔓 Open the briefcase", function()
			PB.code = tostring(math.random(1000, 9999))
			PB.typed, PB.arm = "", true
			ctx.repaint()
		end, "red", ban or PB.c == nil or not ((wpn[PB.k] or 0) > 0) or not lead(s), true)
	end
end

function W.spy(body, ctx)
	local s = ctx.state
	local c = myC(s)
	worldMap(body, s, 180)
	B.txt(body, '<font color="#facc15">●</font> your capital · <font color="#3b82f6">●</font> your spy networks (bigger = deeper) · <font color="#22c55e">●</font> allies\' networks · red dashes: strikes in flight · solid lines: wars (colour = stage)', 11, C.mut)
	local function sec(t, lines)
		local it = B.it(body)
		B.txt(it, t, 13, C.ink, BOLD)
		for _, l in ipairs(lines) do
			B.txt(it, l, 12, C.mut)
		end
	end
	sec("Networks", { "No assets abroad yet. Recruit them in Intelligence." })
	local wars = {}
	for _, w in ipairs(s.wars or {}) do
		table.insert(wars, ('%s – %s · <font color="#%s">%s</font>'):format(w.a, w.b, War.COL[w.l], War.L[w.l]))
	end
	sec(("Wars (%d)"):format(#wars), #wars > 0 and wars or { "The world is at peace." })
	local hot = {}
	for _, w in ipairs(s.wars or {}) do
		if (w.l or 0) >= 1 then
			table.insert(hot, ("%s – %s · tension %d"):format(w.a, w.b, math.min(100, w.l * 25 + 10)))
		end
	end
	sec("Hotspots", #hot > 0 and hot or { "No tension above 25." })
	sec("Live intel", { "No active reports." })
	local m = (s.pol or {}).mil or {}
	local rec, fl = {}, {}
	local now = os.time()
	for _, st in ipairs(m.strikes or {}) do
		local ct = cityById(st.city)
		local W2 = Army.W[st.k]
		local line = ("%s %s on %s%s"):format(W2 and W2.i or "💥", W2 and W2.n or st.k, ct and ct.name or "?", st.foe and " (incoming)" or "")
		if now - (st.t or 0) < 4 * 3600 then
			table.insert(rec, line)
		end
		if st.till and st.till > now and st.foe then
			table.insert(fl, line)
		end
	end
	sec("Recent strikes", #rec > 0 and rec or { "None logged." })
	sec("Strikes in flight", #fl > 0 and fl or { "None." })
	B.b(body, "Open Intelligence", function()
		ctx.open("int")
	end, nil, false, true)
	if c == "" then
		return
	end
end

function W.mba(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local m = s.mbase
	local cols = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, body)
	local left = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.55, -8, 0, 400) }, cols)
	list(left, 6)
	local right = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0.55, 8, 0, 0), Size = UDim2.new(0.45, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, cols)
	list(right, 6)
	worldMap(left, s, 400, p.c)
	if not ((p.r or -1) >= 0) or not p.c then
		B.m(right, "Hold a government office to found a military base.")
		return
	end
	if not m then
		-- web mbaPlace: pick a spot of open land; here from the candidate plots around each city of your country
		B.m(right, ("Site ONE base on open land in %s, at least %d km from any city. The farther from the nearest city, the bigger the land and the more building plots. Effects work only while you govern %s."):format(p.c, Office.MB.minKm, p.c))
		for i, z in ipairs(Office.MB.sz) do
			B.pk(right, z[2] .. " land", ("%d%s km → %d plots"):format(i > 1 and Office.MB.sz[i - 1][1] or Office.MB.minKm, z[1] < 1e8 and ("–" .. z[1]) or "+", z[3]))
		end
		B.pk(right, "Siting fee", money(Office.MB.fee))
		if not lead(s) then
			B.m(right, "Only a Leader can site the base.")
		end
		B.txt(right, "Country · " .. p.c, 13, C.ink, BOLD)
		B.b(B.row(B.it(right)), "🗺 Pick the spot on the globe", function() -- web mbaMap pick (wave 15): server checks land, country and distance
			pcall(function()
				require(Shared:WaitForChild("GlobeFx")).Pick(require(Shared:WaitForChild("Config")), function(la, lo)
					ctx.act("office", "mbase", { lat = la, lon = lo })
				end)
			end)
		end, nil, not lead(s) or (s.cash or 0) < Office.MB.fee)
		B.m(right, "Close the computer, then tap your country on the globe (Esc cancels). Or take one of the surveyed plots:")
		local sites = Office.Sites(p.c)
		local byCity, order = {}, {}
		for _, x in ipairs(sites) do
			if not byCity[x.ci] then
				byCity[x.ci] = {}
				table.insert(order, x.ci)
			end
			table.insert(byCity[x.ci], x)
		end
		for _, ci in ipairs(order) do
			local it = B.it(right)
			B.txt(it, "Near " .. Data.Cities[ci].name, 12, C.ink, BOLD)
			local r = B.row(it)
			for _, x in ipairs(byCity[ci]) do
				B.b(r, ("📍 %s · %d km · %d plots"):format(x.sz, x.km, x.cap), function()
					ctx.act("office", "mbase", x.id)
				end, nil, not lead(s) or (s.cash or 0) < Office.MB.fee)
			end
		end
		if #order == 0 then
			B.m(right, "No open land found in " .. p.c .. ".")
		end
		return
	end
	local pl, cap = tonumber(m.pl) or 0, tonumber(m.cap) or Office.MB.cap
	if type(m.cap) ~= "number" then
		pl = cap -- old bases (before plots): all 8 plots count as cleared, as Office.MBase migrates them
	end
	local used = 0
	for k in pairs(m.b or {}) do
		if Office.MB.b[k] then
			used += 1
		end
	end
	B.txt(right, ("🏰 %s base"):format(m.cty), 14, C.ink, BOLD)
	B.m(right, p.c == m.cty and "Your base is active." or ("Inactive: you no longer govern %s."):format(m.cty))
	B.pk(right, "Land", ("%s%s"):format(m.sz or "Medium", m.km and m.near and Data.Cities[m.near] and (" · " .. m.km .. " km from " .. Data.Cities[m.near].name) or ""))
	B.pk(right, "Plots", ("%d built / %d cleared / %d max"):format(used, pl, cap)) -- web PCW.mba summary 15736
	B.pk(right, "Research points", ("%d/day from the lab"):format(math.floor(Office.BaseRP(s))))
	B.pk(right, "Treasury", money(s.cash or 0))
	B.m(right, ("🏢 Command Post (free, does not use a plot). Each building takes one plot and levels 1–%d; cost ×%s per level."):format(Office.MB.lvMax, tostring(Office.MB.lvG)))
	do -- web mbaView: go and see the base (client-side 3D view, nothing saved or sent)
		local okB, BV = pcall(require, Shared:WaitForChild("BaseView"))
		local can, why = false, nil
		if okB then
			can, why = BV.Can(s)
		end
		B.b(right, "🗺 Visit base", function()
			if ctx.room then
				ctx.room("base", ("🏰 %s military base"):format(m.cty or ""))
			end
		end, nil, not can or not ctx.room)
		if okB and not can and why then
			B.m(right, why)
		end
	end
	if pl < cap then
		local pc = math.floor(Office.MB.plot.c * Office.MB.plot.g ^ pl + 0.5)
		B.b(right, ("🚧 Clear plot %d · %s"):format(pl + 1, money(pc)), function()
			ctx.act("office", "mplot")
		end, nil, not lead(s) or (s.cash or 0) < pc)
	else
		B.m(right, ("%s land: all %d plots are cleared."):format(m.sz or "Medium", cap))
	end
	for _, k in ipairs(Office.MB.order) do
		local Bd, cur = Office.MB.b[k], m.b[k]
		local lv = cur and cur.lv or 0
		local it = B.it(right)
		-- web PCW.mba card (15731-15734): Lv x/10, "Not built", Next, build countdown, Max level, Needs a free plot, build time
		B.head(it, ("%s %s"):format(Bd.i, Bd.n), ("Lv %d/%d"):format(lv, Office.MB.lvMax))
		B.txt(it, lv > 0 and Bd.fx:format(Bd.k * lv, (Bd.k2 or 0) * lv) or "Not built", 12, C.mut)
		if lv < Office.MB.lvMax then
			B.txt(it, "Next: " .. Bd.fx:format(Bd.k * (lv + 1), (Bd.k2 or 0) * (lv + 1)), 11, C.mut)
		end
		local need = not cur and used >= pl
		if cur and cur.to then
			B.tag(it, ("🏗 Level %d in %s"):format(lv + 1, dur(cur.to - os.time())))
		elseif lv >= Office.MB.lvMax then
			B.tag(it, "Max level", true)
		else
			B.b(it, ("%s · %s · %s"):format(lv == 0 and "🏗 Build" or "⬆ Upgrade", money(Office.BCost(k, lv)), dur(Office.BTime(k, lv))), function()
				ctx.act("office", "mbuild", k)
			end, nil, not lead(s) or p.c ~= m.cty or s.cash < Office.BCost(k, lv) or need)
			if need then
				B.m(it, "Needs a free plot")
			end
		end
	end
end

-- Command Center: threat bar, quick launch, then the other windows side by side (web grid layout)
function W.cc(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local m = p.mil or {}
	local myWars, inbound = 0, 0
	for _ in pairs(m.wars or {}) do
		myWars += 1
	end
	local now = os.time()
	for _, st in ipairs(m.strikes or {}) do
		if st.foe and st.till and st.till > now then
			inbound += 1
		end
	end
	local t = War.Tension(s)
	local def = myWars > 0 and (inbound > 0 and 1 or 2) or t >= 50 and 3 or t > 0 and 4 or 5
	local dcol = ({ H("ef4444"), H("f97316"), H("eab308"), H("60a5fa"), C.good })[def]
	local top = rnd(mk("Frame", { BackgroundColor3 = H("05140f"), Size = UDim2.new(1, 0, 0, 50), LayoutOrder = nxt() }, body), 8)
	str(top, dcol, 1.5)
	local function stat(xp, k, v, col)
		mk("TextLabel", { BackgroundTransparency = 1, Text = k, TextSize = 9, Font = BOLD, TextColor3 = C.mut, Position = UDim2.new(0, xp, 0, 8), Size = UDim2.new(0, 110, 0, 10), TextXAlignment = Enum.TextXAlignment.Left }, top)
		mk("TextLabel", { BackgroundTransparency = 1, Text = v, TextSize = 16, Font = BOLD, TextColor3 = col or C.ink, Position = UDim2.new(0, xp, 0, 20), Size = UDim2.new(0, 110, 0, 20), TextXAlignment = Enum.TextXAlignment.Left }, top)
	end
	stat(12, "THREAT LEVEL", "DEFCON " .. def, dcol)
	stat(130, "Inbound strikes", tostring(inbound))
	stat(240, "Your wars", tostring(myWars))
	stat(350, "World wars", tostring(#(s.wars or {})))
	stat(460, "Approval", math.floor((p.appr or 0) + 0.5) .. "%")
	local em = rnd(mk("TextButton", { Text = "🚨 Emergency protocol", TextSize = 12, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("dc2626"), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.new(0, 170, 0, 30) }, top), 8)
	em.Activated:Connect(function()
		ctx.act("pres", "sign", "mar")
		task.delay(0.6, function()
			ctx.act("pres", "sign", "emg")
		end)
	end)
	B.m(body, "Emergency protocol signs Martial law and State of emergency in one tap (skips any already in force or cooling down).")
	local ql = B.row(body)
	B.txt(ql, "Quick launch", 12, C.ink, BOLD, { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(0, 0, 0, 30) })
	for _, q in ipairs({ { "🪖 Military Command", "mil" }, { "🏰 Military Base", "mba" }, { "🕵️ Intelligence", "int" }, { "🌍 World Council", "wcl" }, { "🚀 Space Agency", "space" } }) do
		B.b(ql, q[1], function()
			ctx.open(q[2])
		end)
	end
	local grid = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, body)
	mk("UIGridLayout", { CellSize = UDim2.new(0.25, -6, 0, 300), CellPadding = UDim2.new(0, 8, 0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	for i, k in ipairs({ "nuke", "red", "spy", "eo", "dip", "bud", "poll", "mba" }) do
		local cell = rnd(mk("Frame", { BackgroundColor3 = C.win, LayoutOrder = i, ClipsDescendants = true }, grid), 10)
		str(cell, H("7f1d1d"), 1)
		local hd = mk("Frame", { BackgroundColor3 = H("7f1d1d"), BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 24) }, cell)
		mk("TextLabel", { BackgroundTransparency = 1, Text = "  " .. G.ICON[k] .. " " .. G.TITLE[k], TextSize = 12, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -30, 1, 0) }, hd)
		local open = mk("TextButton", { Text = "↗", TextSize = 13, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -2, 0, 0), Size = UDim2.new(0, 24, 0, 24) }, hd)
		open.Activated:Connect(function()
			ctx.open(k)
		end)
		local sb = mk("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 24), Size = UDim2.new(1, 0, 1, -24), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3 }, cell)
		pad(sb, 8, 8)
		list(sb, 6)
		if k == "mba" then
			W.mbaMini(sb, ctx)
		else
			W[k](sb, ctx)
		end
	end
	W.ccFeed(body)
end
-- web sfFeedHtml: live strike feed, all strikes worldwide over the last 4 days (shared feed, Shared/Pulse.lua attribute SFEED)
function W.ccFeed(body)
	local Pulse = require(Shared:WaitForChild("Pulse"))
	local now = os.time()
	local L = Pulse.Rows(game:GetService("ReplicatedStorage"):GetAttribute("SFEED"), now)
	B.txt(body, ("📡 Live strike feed · all strikes worldwide · last 4 days · %d"):format(#L), 12, C.ink, BOLD)
	if #L == 0 then
		B.m(body, "No strikes in the last 4 days. New ones appear here live.")
	end
	local me = game:GetService("Players").LocalPlayer.UserId
	for i = 1, math.min(60, #L) do
		local x = L[i]
		local c = Data.Cities[x.c] or {}
		local src = x.u == me and "YOU" or x.ai and "AI GOV" or "PLAYER"
		local age = now - (x.t or now)
		local ago = age >= 86400 and ("%dd %dh"):format(age // 86400, age % 86400 // 3600) or age >= 3600 and ("%dh %dm"):format(age // 3600, age % 3600 // 60) or ("%dm"):format(age // 60)
		B.m(body, ("[%s] %s %s %s → %s (%s)%s%s · %s ago"):format(src, x.i == 1 and "🛡" or "💥", Pulse.WN[x.k] or "Strike", tostring(x.f or "?"), c.name or "?", c.country or "", x.i == 1 and " · intercepted" or "", x.nm and (" · " .. tostring(x.nm)) or "", ago))
	end
end
function W.mbaMini(body, ctx)
	local s = ctx.state
	local m = s.mbase
	if not m then
		B.m(body, "No base yet.")
		B.b(body, "Open Military Base", function()
			ctx.open("mba")
		end, nil, false, true)
		return
	end
	for _, k in ipairs(Office.MB.order) do
		local cur = m.b[k]
		B.pk(body, Office.MB.b[k].i .. " " .. Office.MB.b[k].n, "L" .. (cur and cur.lv or 0))
	end
end

-- Calendar (web PCW.cal 10292): your country's election, the next season, the World Council voting week, executive orders and
-- trade deals running out, an invasion warning, open cabinet bills closing (cab = the Shared/Cabinet.lua view). Read-only.
function G.CalEvents(s, now, cab)
	now = now or os.time()
	local ev = {}
	local function add(t, ic, n)
		t = tonumber(t)
		if t and t == t and t > -math.huge and t < math.huge then
			table.insert(ev, { t = t, ic = ic, n = n })
		end
	end
	local p = type(s.pol) == "table" and s.pol or {}
	local g = type(p.c) == "string" and type(s.gov) == "table" and s.gov[p.c] or nil
	if type(g) == "table" and g.next then
		add(g.next, "🗳", p.c .. " election")
	end
	local okX, GX = pcall(require, Shared:WaitForChild("WorldExtras"))
	if okX and GX.SsnLeft then
		add(now + GX.SsnLeft() * 86400, "🍂", "Next season starts (world calendar)")
	end
	local okC, WC = pcall(require, Shared:WaitForChild("Council"))
	if okC and WC.End then
		add(WC.End(s), "🌍", "World Council voting week ends")
	end
	local x = type(s.pres) == "table" and s.pres or {}
	for k, t in pairs(type(x.eo) == "table" and x.eo or {}) do
		if (tonumber(t) or 0) > now then
			add(t, "🖋", ((Pres.C.eo[k] and Pres.C.eo[k].n) or tostring(k)) .. " ends")
		end
	end
	for n, t in pairs(type(x.deal) == "table" and x.deal or {}) do
		if (tonumber(t) or 0) > now then
			add(t, "🤝", "Trade deal with " .. tostring(n) .. " ends")
		end
	end
	for _, b in ipairs(type(cab) == "table" and type(cab.b) == "table" and cab.b or {}) do
		if type(b) == "table" and b.st == "open" and (tonumber(b.exp) or 0) > now then
			add(b.exp, "📜", "Cabinet vote closes: " .. require(Shared:WaitForChild("Cabinet")).Title(b))
		end
	end
	local d = type(s.dip) == "table" and s.dip or {}
	local inv = type(d.inv) == "table" and d.inv or nil
	if inv and inv.stage == 1 then
		add(now + math.max(0, Dip.INV.warn - ((tonumber(d.day) or 0) - (tonumber(inv.day) or 0))) * Pres.DAY, "⚔️", tostring(inv.by) .. " attacks")
	end
	table.sort(ev, function(a, b)
		if a.t ~= b.t then
			return a.t < b.t
		end
		return a.n < b.n
	end)
	return ev
end
function W.cal(body, ctx)
	local now = os.time()
	local ev = G.CalEvents(ctx.state, now, require(Shared:WaitForChild("Cabinet")).Mine())
	if #ev == 0 then
		B.m(body, "Nothing scheduled.")
		return
	end
	for _, e in ipairs(ev) do
		local it = B.it(body)
		B.head(it, e.ic .. "  " .. e.n, e.t > now and dur(e.t - now) or "now")
		B.m(it, os.date("%a %b %d, %H:%M", math.floor(e.t)))
	end
end

-- Air Defence (web PCW.ad 10346, adSt, adMine, adCover, adBuy, adChg): country and city pickers, batteries per city,
-- interceptor charges. Buttons only send the existing army "adbuy" / "adchg" actions; Army.Act checks Leader, cash,
-- levels, the dev-only systems and the +20% abroad fee on the server. Not ported: the Other player governments card
-- (no shared government list on Roblox).
local ADP = { ct = nil, sel = nil } -- this client's picks (web ADCt / ADSel)
local function adMine(s, c)
	local p = s.pol
	return c ~= nil and type(p) == "table" and (p.r or -1) >= 0 and p.c ~= nil and (c.country == p.c or (type(p.ctrl) == "table" and p.ctrl[c.country] ~= nil))
end
function G.AdView(s, ct, sel)
	local p = type(s.pol) == "table" and s.pol or {}
	local AD = Army.AD
	local home, set, cts = false, {}, {}
	for _, c in ipairs(Data.Cities) do
		home = home or adMine(s, c)
		if not set[c.country] then
			set[c.country] = true
			table.insert(cts, c.country)
		end
	end
	if not home then
		return nil
	end
	table.sort(cts)
	if not set[ct] then
		ct = p.c
	end
	local cs = {}
	for i, c in ipairs(Data.Cities) do
		if c.country == ct then
			table.insert(cs, i)
		end
	end
	table.sort(cs, function(a, b)
		local sa, sb = Data.Cities[a].size or 0, Data.Cities[b].size or 0
		if sa ~= sb then
			return sa > sb
		end
		return a < b
	end)
	local ok = false
	for _, i in ipairs(cs) do
		ok = ok or i == sel
	end
	if not ok then
		sel = cs[1]
	end
	local m = type(p.mil) == "table" and p.mil or {}
	local ad = type(m.ad) == "table" and m.ad or {}
	local function lv(i)
		local t = 0
		for _, v in pairs(type(ad[tostring(i)]) == "table" and ad[tostring(i)] or {}) do
			t += tonumber(v) or 0
		end
		return t
	end
	local cov, abroad = 0, 0
	for i, c in ipairs(Data.Cities) do
		if lv(i) > 0 then
			cov += 1
			if not adMine(s, c) then
				abroad += 1
			end
		end
	end
	local c = Data.Cities[sel]
	local mine = adMine(s, c)
	local fx = mine and 1 or 1 + AD.fee
	local cash, ld = tonumber(s.cash) or 0, lead(s)
	local b = type(ad[tostring(sel)]) == "table" and ad[tostring(sel)] or {}
	local sys = {}
	for _, key in ipairs(AD.order) do
		local y = AD.s[key]
		if not y.dev or s.devp == true then
			local n = math.clamp(tonumber(b[key]) or 0, 0, AD.max)
			local cost = math.floor(y.cost * fx)
			table.insert(sys, { k = key, y = y, n = n, full = n >= AD.max, cost = cost, dis = n >= AD.max or cash < cost or not ld })
		end
	end
	local adc = math.clamp(tonumber(m.adc) or 0, 0, AD.chg.max)
	local ads = type(m.ads) == "table" and m.ads or {}
	return {
		cts = cts, ct = ct, cs = cs, sel = sel, mine = mine, fx = fx, sys = sys, cov = cov, abroad = abroad, lv = lv,
		adc = adc, adsN = tonumber(ads.n) or 0, adsH = tonumber(ads.h) or 0,
		chgDis = adc >= AD.chg.max or cash < AD.chg.cost or not ld,
	}
end
-- web PCW.ad "Other player governments" card (adGovs): directory rows (PDIR) of other players' governments with air defence
function G.AdOthers(dir, me)
	local o = {}
	for _, e in ipairs(type(dir) == "table" and dir or {}) do
		if type(e) == "table" and e.u ~= me and type(e.c) == "string" and (tonumber(e.nad) or 0) > 0 then
			table.insert(o, { n = tostring(e.n or "Player"):sub(1, 24), c = e.c, nad = math.floor(tonumber(e.nad)) })
		end
	end
	table.sort(o, function(a, b)
		return a.nad > b.nad
	end)
	return o
end
local function adOthersCard(body)
	local it = B.it(body)
	B.head(it, "Other player governments")
	local dir = {}
	pcall(function()
		dir = require(Shared:WaitForChild("Commons")).Attr("PDIR") or {}
	end)
	local L = G.AdOthers(dir, game:GetService("Players").LocalPlayer.UserId)
	for _, g in ipairs(L) do
		B.m(it, ("%s · %s — 🛡 %d cit%s defended"):format(g.n, g.c, g.nad, g.nad == 1 and "y" or "ies"))
	end
	if #L == 0 then
		B.m(it, "No other player government has air defence yet.")
	end
	B.m(it, "Their batteries can shoot down your strikes on their cities, and yours stop theirs.")
end
function W.ad(body, ctx)
	local s = ctx.state
	local v = G.AdView(s, ADP.ct, ADP.sel)
	if not v then
		B.m(body, "Govern a country to build air defence.")
		return
	end
	ADP.ct, ADP.sel = v.ct, v.sel
	local AD, p = Army.AD, s.pol
	local pc = function(x)
		return math.floor(x * 100 + 0.5) .. "%"
	end
	B.m(body, ("Patriot batteries shoot down cruise missiles and cluster barrages before they land. Weapons of mass destruction can't be intercepted. Cities covered: %d%s · intercepts %d/%d%s"):format(v.cov, v.abroad > 0 and (" (" .. v.abroad .. " abroad)") or "", v.adsH, v.adsN, v.adsN > 0 and (" (" .. pc(v.adsH / v.adsN) .. ")") or ""))
	do -- web 10365: base radar line
		local rl = Office.BLv(s, "rad")
		if rl > 0 then
			B.m(body, ("📡 Base radar L%d: incoming strikes are spotted %ds earlier"):format(rl, 3 * rl))
		end
	end
	if ctx.isDev then -- web devAct "dome": Iron Dome on/off (dev only; Shared/Death.lua handlers.death "dome")
		local di = B.it(body)
		B.head(di, "🛡 Iron Dome", s.dome ~= 0 and "ON" or "OFF", s.dome ~= 0 and C.good or C.mut)
		B.m(di, "Dev only. While on, every missile and WMD aimed at a city of the country you govern is stopped, and strikes you didn't order can't hurt you.")
		B.b(B.row(di), s.dome ~= 0 and "Turn Iron Dome off" or "Turn Iron Dome on", function()
			ctx.act("death", "dome")
		end)
	end
	local it = B.it(body)
	B.head(it, "🚀 Interceptor charges", v.adc .. "/" .. AD.chg.max, v.adc > 0 and C.ink or C.redl)
	B.m(it, "Every intercept attempt uses one charge. With 0 charges your batteries can't fire.")
	local r = B.row(it)
	B.b(r, "Buy 1 · " .. money(AD.chg.cost), function()
		ctx.act("army", "adchg", 1)
	end, nil, v.chgDis)
	B.b(r, "Refill to " .. AD.chg.max, function()
		ctx.act("army", "adchg", AD.chg.max)
	end, nil, v.chgDis)
	local ci = B.it(body)
	B.txt(ci, "Country", 13, C.ink, BOLD)
	local home = {}
	for _, c in ipairs(Data.Cities) do
		if adMine(s, c) then
			home[c.country] = true
		end
	end
	local co = {}
	for _, n in ipairs(v.cts) do
		table.insert(co, { n, (n == p.c and "🏠 " or home[n] and "⚑ " or "") .. n })
	end
	B.select(ci, "Country…", co, v.ct, function(n)
		ADP.ct, ADP.sel = n, nil
		ctx.repaint()
	end)
	if not v.mine then
		B.m(ci, ("📦 Sending abroad: batteries cost +%d%% to ship and use your own interceptor charges."):format(math.floor(AD.fee * 100 + 0.5)))
	end
	local cc = B.it(body)
	B.txt(cc, "City", 13, C.ink, BOLD)
	local co2 = {}
	for _, i in ipairs(v.cs) do
		local c = Data.Cities[i]
		table.insert(co2, { i, (v.lv(i) > 0 and "🛡 " or "") .. c.name .. (c.country ~= p.c and (" (" .. c.country .. ")") or "") })
	end
	B.select(cc, "City…", co2, v.sel, function(i)
		ADP.sel = i
		ctx.repaint()
	end)
	local ch = {}
	for _, k in ipairs({ "msl", "clu" }) do
		table.insert(ch, Army.W[k].n .. " " .. pc(Army.ADCover(s, k, v.sel)))
	end
	B.m(cc, ("Intercept chance over %s: %s"):format(Data.Cities[v.sel].name, table.concat(ch, " · ")))
	for _, x in ipairs(v.sys) do
		local y = x.y
		local si = B.it(body)
		B.head(si, y.ic .. " " .. y.n .. (y.dev and " · DEV" or ""), string.rep("■", x.n) .. string.rep("□", AD.max - x.n))
		local st = {}
		for _, k in ipairs(Army.WORDER) do
			if y.k[k] then
				table.insert(st, string.lower(Army.W[k].n))
			end
		end
		B.m(si, ("Stops %s · +%s per level"):format(table.concat(st, ", "), pc(y.p)))
		local key, cid = x.k, v.sel
		B.b(si, x.full and "Max level" or ((v.fx > 1 and "Send" or "Deploy") .. " · " .. money(x.cost)), function()
			ctx.act("army", "adbuy", key, cid)
		end, nil, x.dis)
	end
	adOthersCard(body)
end

-- Arsenal & WMD (web PCW.ars 10354 -> wpnHtml 8383): stock, build queue and strikes on cities of countries you are at war with.
-- Buttons only send the existing army "buildn" / "fire" / "barrage" actions; Army.Act checks Leader, air wings, Rocketry,
-- the nuclear licence, the nukes/ICBMs queue, cash, stock and the war on the server. Wave 18: "Test" (globe pick ->
-- Intel.WtPlayer) and the city damage notes (G.CityDmg, web strikeMult x dmgMult).
function G.ArsView(s, now, roc)
	now = now or os.time()
	local p = type(s.pol) == "table" and s.pol or {}
	local m = type(p.mil) == "table" and p.mil or {}
	local wpn = type(m.wpn) == "table" and m.wpn or {}
	local wq = type(m.wq) == "table" and m.wq or {}
	local air = type(m.units) == "table" and tonumber(m.units.air) or 0
	local nf = 0
	for _, q in ipairs(wq) do
		if not Army.WC.free[q.k] then
			nf += 1
		end
	end
	local cash, ld = tonumber(s.cash) or 0, lead(s)
	local rows, have, cnt = {}, {}, {}
	-- same build time (air-base cut) and price (World Council arms embargo) as Army.Act "buildn"
	local okC, Cn = pcall(require, Shared:WaitForChild("Council"))
	local arms = okC and Cn.Arms and tonumber(Cn.Arms(s)) or 1
	local bcut = 1 - 0.04 * Army.BLv(s, "air")
	for _, k in ipairs(Army.WORDER) do
		local W = Army.W[k]
		local n = math.max(0, math.floor(tonumber(wpn[k]) or 0))
		local qn, nx = 0, math.huge
		for _, q in ipairs(wq) do
			if q.k == k then
				qn += 1
				nx = math.min(nx, tonumber(q.done) or now)
			end
		end
		local ok = air >= W.air and (not W.tech or roc == true)
		local full = not Army.WC.free[k] and nf >= Army.WC.queue
		local wc = math.floor(W.cost * arms + 0.5)
		table.insert(rows, { k = k, W = W, n = n, ok = ok, qn = qn, cost = wc, bt = W.build * 3600 * bcut, next = qn > 0 and math.max(0, nx - now) or nil, dis = not ld or not ok or full or cash < wc })
		cnt[k] = n
		if n > 0 then
			table.insert(have, k)
		end
	end
	local wars = {}
	if ld and #have > 0 then
		for n in pairs(type(m.wars) == "table" and m.wars or {}) do
			table.insert(wars, n)
		end
		table.sort(wars)
	end
	local sanc = type(m.sanc) == "table" and (tonumber(m.sanc.till) or 0) > now and m.sanc or nil
	return { rows = rows, have = have, cnt = cnt, wars = wars, nf = nf, qlen = #wq, ld = ld, msl = math.floor(tonumber(wpn.msl) or 0), sanc = sanc }
end
G.ARS = { peace = "" }
-- web strikeMult(c) * dmgMult(c): the city damage note in the Arsenal strike list
function G.CityDmg(s, ci, now)
	local m = type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil or {}
	local f = 1
	for _, x in ipairs(type(m.strikes) == "table" and m.strikes or {}) do
		if type(x) == "table" and x.city == ci and (tonumber(x.till) or 0) > now and x.till > (x.t or 0) then
			f *= 1 - (tonumber(x.dmg) or 0) * math.max(0, (x.till - now) / (x.till - x.t))
		end
	end
	f = math.max(0.1, f)
	pcall(function()
		f *= require(Shared:WaitForChild("Civil")).DmgMult(s, ci, now)
	end)
	return tonumber(f) or 1
end
-- web wpnFire 7664: true when firing k at city i would need "sure" (you stand there, outside your bunker)
function G.FireSure(s, k, i)
	local bk = type(s.bunk) == "table" and s.bunk
	return (k == "icbm" or k == "nuke" or k == "hbomb") and require(Shared:WaitForChild("Death")).Present(s, i) and not (bk and bk.inb and bk.city == i and (bk.lv or 0) > 0)
end
function W.ars(body, ctx)
	local s = ctx.state
	local now = os.time()
	local v = G.ArsView(s, now, require(Shared:WaitForChild("Research")).Has(s, "rocketry"))
	B.txt(body, ("Arsenal · %d in production · missiles & gas unlimited, nukes/ICBMs %d/%d"):format(v.qlen, v.nf, Army.WC.queue), 13, C.ink, BOLD)
	for _, x in ipairs(v.rows) do
		local W = x.W
		local it = B.it(body)
		B.head(it, ("%s %s × %d"):format(W.i, W.n, x.n))
		B.m(it, ("%s%s"):format(x.ok and ("build " .. dur(x.bt)) or ("needs " .. W.need), x.qn > 0 and (" · %d building, next %s"):format(x.qn, dur(x.next)) or ""))
		local r = B.row(it)
		local box = rnd(mk("TextBox", { Text = "1", PlaceholderText = "1", TextSize = 13, Font = SANS, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = C.hd, ClearTextOnFocus = false, Size = UDim2.new(0, 48, 0, 30), LayoutOrder = nxt() }, r), 6)
		local k = x.k
		B.b(r, "Build · " .. money(x.cost), function()
			local q = math.floor(tonumber(box.Text) or 1)
			ctx.act("army", "buildn", k, q == q and math.clamp(q, 1, Army.BUILDN) or 1)
		end, "red", x.dis)
		if require(Shared:WaitForChild("Intel")).WT.fail[k] then -- web wpnHtml "Test" (wtStart): pick a site on the globe
			B.b(r, "Test", function()
				require(Shared:WaitForChild("Intel")).PickTest(k, ctx.toast, ctx.act)
			end, "warn", not v.ld or x.n < 1)
		end
	end
	-- web wtPlayer / wmdPeaceOk: strike a country you're not at war with (the server checks it). Type a country name.
	local tgt = {}
	for _, n in ipairs(v.wars) do
		table.insert(tgt, n)
	end
	if #v.have > 0 and lead(s) then
		local it = B.it(body)
		B.txt(it, "Strike without a war (sanctions, approval and loyalty costs apply; no war starts)", 12, C.mut)
		local box = rnd(mk("TextBox", { Text = G.ARS.peace, PlaceholderText = "Country, e.g. Brazil", TextSize = 13, Font = SANS, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = C.hd, ClearTextOnFocus = false, Size = UDim2.new(0, 220, 0, 30), LayoutOrder = nxt() }, it), 6)
		box.FocusLost:Connect(function()
			G.ARS.peace = box.Text
			ctx.repaint()
		end)
		local want = string.lower((G.ARS.peace or ""):match("^%s*(.-)%s*$"))
		if want ~= "" then
			for _, c in ipairs(Data.Cities) do
				if string.lower(c.country) == want and not table.find(tgt, c.country) then
					table.insert(tgt, c.country)
					break
				end
			end
		end
	end
	for _, n in ipairs(tgt) do
		B.txt(body, "Strike " .. n .. (table.find(v.wars, n) and "" or " (no war)"), 13, C.ink, BOLD)
		for i, c in ipairs(Data.Cities) do
			if c.country == n then
				local it = B.it(body)
				local sm = G.CityDmg(s, i, now) -- web wpnHtml: strikeMult(c) * dmgMult(c), "damaged −X%"
				B.txt(it, c.name .. (sm < 1 and ('  <font color="#f87171">damaged −%d%%</font>'):format(math.floor((1 - sm) * 100 + 0.5)) or ""), 12, C.ink, BOLD)
				local r = B.row(it)
				for _, k in ipairs(v.have) do
					B.b(r, ("%s %d"):format(Army.W[k].i, v.cnt[k]), function()
						-- web wpnFire sure: a nuke, H-bomb or ICBM on the city you stand in asks once more (tap again within 10 s)
						local key = k .. ":" .. i
						local sure = G.ARS.sure == key and os.clock() - (G.ARS.at or 0) < 10
						G.ARS.sure, G.ARS.at = key, os.clock()
						if not sure and G.FireSure(s, k, i) then
							ctx.toast(("You are in %s: a %s here would kill you. Tap again to fire anyway"):format(c.name, string.lower(Army.W[k].n)))
							return
						end
						ctx.act("army", "fire", k, i, sure and 1 or nil)
					end, "red")
				end
				if v.msl >= 2 then -- web wpnBarrage: peacetime targets too (server checks wmdPeaceOk)
					B.b(r, ("🎆 ×%d"):format(math.min(Army.BARRAGE.n, v.msl)), function()
						ctx.act("army", "barrage", i)
					end, "warn")
				end
			end
		end
	end
	B.m(body, ("Strikes cut enemy strength, push the front (never past %d, or %d with a nuke or ICBM, which wins the war) and wreck demand in the hit city for a few days (your businesses there lose %d%% of that). Gas and nukes cost heavy approval and the loyalty of every country in your sphere, and raise resistance in occupied lands. Enemies strike back at your own cities with missiles, and with gas or nukes if you used them first; the world answers WMD with sanctions."):format(Army.WC.frontCap, Army.WC.nukeCap, math.floor(Army.WC.ownHit * 100 + 0.5)))
	if v.sanc then
		B.txt(body, ("Sanctions: demand −%d%% in all cities for %s"):format(math.floor((tonumber(v.sanc.f) or 0) * 100 + 0.5), dur(v.sanc.till - now)), 12, C.redl)
	end
end

-- Military Command dashboard (web MX window: header, page tabs, banner card, page body) ------------------
G.MX = { pol = 1, war = 1, mil = 1, int = 1, off = 1, cab = 1, wcl = 1, wf = 1 }
G.MXPAGES = { { "pol", "🗳 Politics" }, { "war", "🎯 Missions" }, { "int", "🕵️ Intelligence" }, { "mil", "🪖 Military" }, { "off", "🏛 Office" }, { "wf", "🕶 Anonymous War Funding" }, { "cab", "🏛 Cabinet" }, { "wcl", "🌍 World council" } }
G.BANNER = {
	pol = { "🗳 Politics", "Offices, influence and countries you own" },
	mil = { "🪖 Military", "Same controls as the Government app" },
	int = { "Intelligence Agency 🕵️", "Station chiefs reporting" },
	cab = { "🏛 Cabinet", "Your government, live" },
	wcl = { "🌍 World council", "Global rules, one season per week" },
	wf = { "Anonymous War Funding 🕶", "Donors stay hidden" },
	war = { "🎯 Missions", "Military Intelligence war room" },
	off = { "🏛 Presidential office", "Government tools shop" },
}
for k in pairs(G.MX) do
	G.SIZE[k] = Vector2.new(1100, 780)
end
local function card(p, title)
	local f = rnd(mk("Frame", { BackgroundColor3 = H("111a2e"), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p), 14)
	str(f, H("22304a"))
	pad(f, 18, 16)
	list(f, 8)
	if title then
		B.txt(f, title, 16, C.ink, BOLD)
	end
	return f
end
G.card = card
local function banner(p, k)
	local bn = G.BANNER[k]
	local f = rnd(mk("Frame", { BackgroundColor3 = H("16213a"), Size = UDim2.new(1, 0, 0, 82), LayoutOrder = nxt() }, p), 14)
	str(f, H("22304a"))
	mk("UIGradient", { Rotation = 0, Color = ColorSequence.new(H("1b2a4a"), H("101a30")) }, f)
	mk("TextLabel", { BackgroundTransparency = 1, Text = bn[1], TextSize = 24, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 18, 0, 10), Size = UDim2.new(0.7, 0, 0, 30) }, f)
	local pill = rnd(mk("TextLabel", { BackgroundColor3 = H("0b1220"), Text = '<font color="#22c55e">●</font>  ' .. bn[2], RichText = true, TextSize = 12, Font = BOLD, TextColor3 = C.ink, AutomaticSize = Enum.AutomaticSize.X, Position = UDim2.new(0, 16, 0, 46), Size = UDim2.new(0, 0, 0, 24) }, f), 999)
	pad(pill, 10, 0)
	str(pill, H("22304a"))
	-- radar art
	local rad = mk("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -24, 0.5, 0), Size = UDim2.new(0, 64, 0, 64) }, f)
	for i = 1, 3 do
		local r = rnd(mk("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0), Size = UDim2.new(i / 3, 0, i / 3, 0) }, rad), 999)
		str(r, H("94a3b8"), 1)
	end
	mk("Frame", { BackgroundColor3 = C.good, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0), Size = UDim2.new(0.5, 0, 0, 2), Rotation = -35 }, rad)
	rnd(mk("Frame", { BackgroundColor3 = C.redl, BorderSizePixel = 0, Position = UDim2.new(0.72, 0, 0.2, 0), Size = UDim2.new(0, 5, 0, 5) }, rad), 3)
	for i = 0, 6 do
		rnd(mk("Frame", { BackgroundColor3 = H("64748b"), BackgroundTransparency = 0.4, BorderSizePixel = 0, Position = UDim2.new(1, -170 + i * 14, 1, -28 - (i % 3) * 6), Size = UDim2.new(0, 3, 0, 3) }, f), 2)
	end
	return f
end
-- two columns of label/value rows
local function grid2(p, rows)
	local g = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, p)
	mk("UIGridLayout", { CellSize = UDim2.new(0.5, -20, 0, 22), CellPadding = UDim2.new(0, 40, 0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, g)
	for i, r in ipairs(rows) do
		local c = mk("Frame", { BackgroundTransparency = 1, LayoutOrder = i }, g)
		mk("TextLabel", { BackgroundTransparency = 1, Text = r[1], TextSize = 13, Font = SANS, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 1, 0) }, c)
		mk("TextLabel", { BackgroundTransparency = 1, Text = r[2], TextSize = 13, Font = MONO, TextColor3 = r[3] or Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 1, 0) }, c)
	end
	return g
end
-- web .buy button: orange-red with a dashed look, mono text
local function buy(p, s, cb, dis, w)
	local b = rnd(mk("TextButton", { Text = s, TextSize = 12, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("9a3412"), AutoButtonColor = not dis, Size = w and UDim2.new(0, w, 0, 30) or UDim2.new(1, 0, 0, 30), LayoutOrder = nxt() }, p), 4)
	str(b, H("f97316"), 1)
	if dis then
		b.BackgroundTransparency = 0.5
		b.TextTransparency = 0.4
	end
	b.Activated:Connect(function()
		if not dis then
			cb()
		end
	end)
	return b
end
local function chip(p, s, on, cb)
	local b = rnd(mk("TextButton", { Text = s, TextSize = 12, Font = BOLD, TextColor3 = on and H("0b1220") or C.ink, BackgroundColor3 = on and Color3.new(1, 1, 1) or H("1c2840"), Size = UDim2.new(0, 48, 0, 28), LayoutOrder = nxt() }, p), 999)
	b.Activated:Connect(cb)
	return b
end

local MXP = {}
G.MXP = MXP
function MXP.pol(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local Gov = require(Shared:WaitForChild("Gov"))
	local c = card(body)
	if (p.r or -1) < 1 or not p.c then
		B.txt(c, "🗳 No office yet", 18, C.ink, BOLD)
		B.m(c, "Run for Councillor first. Open the Government app on your phone to start a campaign.")
		return
	end
	local O = Office.O[p.r]
	B.txt(c, O.n, 18, C.ink, BOLD)
	B.m(c, p.c)
	local gb, cost = Office.PRq(p, s)
	grid2(c, { { "Approval", math.floor((p.appr or 0) + 0.5) .. "%", (p.appr or 0) >= 50 and C.good or C.redl }, { "Salary", money(Office.Pay(s)) .. "/hr" }, { "Removed below", Office.C.apprOut .. "%" } })
	buy(c, ("PR campaign · %s (+%d%%)"):format(money(cost), gb), function()
		ctx.act("office", "pr")
	end, gb <= 0)
	B.m(c, "Cabinet of " .. p.c)
	grid2(c, {
		{ "👑 Leaders " .. (p.r == 3 and "1/1" or "0/1"), p.r == 3 and "You" or "open" },
		{ "Ministers " .. (p.r == 2 and "1/3" or "0/3"), p.r == 2 and "You" or "open" },
		{ "Councillors " .. (p.r == 1 and "1/6" or "0/6"), p.r == 1 and "You" or "open" },
	})
	if Office.Leader(s) then
		B.m(c, "Corporate tax in " .. p.c)
		local r = B.row(c)
		local g = (s.gov or {})[p.c] or {}
		local cur = p.tax or (g.laws and g.laws.tax)
		for t = 0, 4 do
			chip(r, Gov.LAWS.tax.v[t + 1], cur == t, function()
				ctx.act("office", "tax", t)
			end)
		end
	elseif Office.O[p.r + 1] then
		local N = Office.O[p.r + 1]
		B.m(c, ("Next office: %s of %s · needs %s net worth"):format(N.n, p.c, money(N.nw)))
		buy(c, ("Run for %s · %s"):format(N.n, money(Office.Cost(p.r + 1, p.c))), function()
			ctx.act("office", "run", p.c)
		end)
	end
	local cc = card(body, "Countries you control")
	local any = false
	for _, n in ipairs(Gov.COUNTRIES) do
		local g = (s.gov or {})[n]
		if g and g.ctrl then
			any = true
			grid2(cc, { { n, ("approval %d%%"):format(math.floor((g.appr or 0) + 0.5)) } })
		end
	end
	if not any then
		B.m(cc, "None yet. Lobby a government to a majority, or win its Leader race.")
	end
end
function MXP.mil(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local m = p.mil or {}
	local u = m.units or {}
	local ld = Office.Leader(s)
	local hc = s.home and s.home.city
	local c = card(body)
	local ok, st = pcall(Army.Str, s)
	local ok2, up = pcall(Army.Upkeep, s)
	grid2(c, { { "Strength", tostring(ok and math.floor(st) or 0) }, { "Morale", math.floor(m.morale or 70) .. "%", C.good }, { "Supply", math.floor(m.supply or 55) .. "%", H("f59e0b") }, { "Upkeep", money(ok2 and up or 0) .. "/hr" } })
	B.m(c, "Army")
	local g = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, c)
	mk("UIGridLayout", { CellSize = UDim2.new(0.5, -20, 0, 58), CellPadding = UDim2.new(0, 40, 0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, g)
	for i, k in ipairs(Army.ORDER) do
		local U = Army.C.units[k]
		local cell = mk("Frame", { BackgroundTransparency = 1, LayoutOrder = i }, g)
		mk("TextLabel", { BackgroundTransparency = 1, Text = ("%s × %d"):format(U.n, u[k] or 0), TextSize = 13, Font = SANS, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18) }, cell)
		mk("TextLabel", { BackgroundTransparency = 1, Text = ("str %s · %s/hr ea"):format(tostring(U.str), money(Army.UnitUp and Army.UnitUp(s, k) or U.up)), TextSize = 10, Font = SANS, TextColor3 = C.mut, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 0, 18) }, cell)
		local q = rnd(mk("TextBox", { Text = "5", TextSize = 12, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("1f2937"), ClearTextOnFocus = false, Position = UDim2.new(0, 0, 0, 22), Size = UDim2.new(0, 36, 0, 30) }, cell), 4)
		local rb = rnd(mk("TextButton", { Text = "Recruit · " .. money(U.cost) .. " ea", TextSize = 12, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("991b1b"), Position = UDim2.new(0, 42, 0, 22), Size = UDim2.new(1, -92, 0, 30) }, cell), 4)
		str(rb, H("ef4444"))
		rb.Activated:Connect(function()
			ctx.act("army", "rec", k, math.max(1, math.floor(tonumber(q.Text) or 5)), hc)
		end)
		local db = rnd(mk("TextButton", { Text = "Disb", TextSize = 11, Font = MONO, TextColor3 = C.mut, BackgroundColor3 = H("1f2937"), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 22), Size = UDim2.new(0, 44, 0, 30) }, cell), 4)
		db.Activated:Connect(function()
			ctx.act("army", "dis", k, math.max(1, math.floor(tonumber(q.Text) or 5)))
		end)
	end
	if not ld then
		B.m(c, "Only a Leader can recruit, declare war and order strikes.")
		return
	end
	B.m(c, ("Declare war (approval %d)"):format(Army.C.warAppr))
	local dg = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, c)
	mk("UIGridLayout", { CellSize = UDim2.new(0.5, -20, 0, 36), CellPadding = UDim2.new(0, 40, 0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, dg)
	local i = 0
	for _, n in ipairs(Army.COUNTRIES) do
		if n ~= p.c and not (m.wars or {})[n] and not (m.occ or {})[n] and not (p.ctrl or {})[n] then
			i += 1
			local cell = mk("Frame", { BackgroundTransparency = 1, LayoutOrder = i }, dg)
			mk("TextLabel", { BackgroundTransparency = 1, Text = n, TextSize = 13, Font = SANS, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -100, 0, 18) }, cell)
			mk("TextLabel", { BackgroundTransparency = 1, Text = ("%s · enemy %d vs you %d"):format(Army.Terrain(n), Army.Enemy(n), ok and math.floor(st) or 0), TextSize = 10, Font = SANS, TextColor3 = C.mut, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 0, 0, 18), Size = UDim2.new(1, -100, 0, 14) }, cell)
			local b = rnd(mk("TextButton", { Text = money(Army.AnnexCost(s, n) * Army.C.warMob), TextSize = 12, Font = MONO, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = H("991b1b"), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 3), Size = UDim2.new(0, 90, 0, 28) }, cell), 4)
			str(b, H("ef4444"))
			b.Activated:Connect(function()
				ctx.act("army", "declare", n)
			end)
		end
	end
	local wc = card(body, "Your wars")
	local any = false
	for n, w in pairs(m.wars or {}) do
		any = true
		grid2(wc, { { n, ("front %d%% · enemy %d"):format(math.floor(w.front or 0), math.floor(w.enemyStr or 0)) } })
	end
	if not any then
		B.m(wc, "At peace.")
	end
end
function MXP.int(body, _ctx)
	local c = card(body)
	local f = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 120), LayoutOrder = nxt() }, c)
	local ic = rnd(mk("TextLabel", { Text = "🕵️", TextSize = 26, BackgroundColor3 = H("e2e8f0"), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.new(0, 44, 0, 44) }, f), 10)
	ic.Font = SANS
	mk("TextLabel", { BackgroundTransparency = 1, Text = "Intelligence Agency", TextSize = 17, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), Position = UDim2.new(0, 0, 0, 52), Size = UDim2.new(1, 0, 0, 22) }, f)
	mk("TextLabel", { BackgroundTransparency = 1, Text = "Operations, station reports and your spy network live in the 🛰 Intelligence and 🕵️ Spies phone apps. Buy the Intelligence Agency in the presidential office shop first to unlock them.", TextWrapped = true, TextSize = 12, Font = SANS, TextColor3 = C.mut, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 78), Size = UDim2.new(0, 420, 0, 36) }, f)
end
-- web misApp / MX "war" page: Missions (Army.MisRun), unlocked by the Military Intelligence tool
function MXP.war(body, ctx)
	local s = ctx.state
	local c = card(body, "🎯 Military dashboard")
	if not Army.MisOn(s) then
		B.m(c, ("Locked. Buy Military Intelligence (%s) in the 🏛 Office page to open the war room: recon flights, sabotage and airstrikes against your enemies."):format(money(Pres.TOOLS.milint.price)))
		return
	end
	local x, tg = Army.MisSt(s), Army.MisTargets(s)
	B.m(c, ("%s · %d missions, %d successful"):format(#tg > 0 and (#tg .. " target" .. (#tg > 1 and "s" or "") .. " in range") or "No active war: declare one or send troops to a war first", x.n, x.ok))
	local now = os.time()
	for _, o in ipairs(tg) do
		local it = B.it(body)
		B.head(it, o.n .. (o.own and "" or (" (fighting for " .. tostring(o.fr) .. ")")))
		local rw = B.row(it)
		for _, k in ipairs(Army.MIS.order) do
			local T = Army.MIS.t[k]
			local cd = (x.cd[k] or 0) - now
			B.b(rw, ("%s %s · %s · %d%%%s"):format(T.i, T.n, money(Army.MisCost(k, o.n)), math.floor(Army.MisOdds(s, k, o.n) * 100 + 0.5), cd > 0 and (" · " .. dur(cd)) or ""), function()
				ctx.act("army", "mis", k, o.n)
			end, k == "air" and "red" or nil, cd > 0)
		end
	end
	if #x.log > 0 then
		local lc = card(body, "Mission log")
		for _, e in ipairs(x.log) do
			B.m(lc, ("%s %s on %s: %s"):format(e.ok == 1 and "✅" or "❌", Army.MIS.t[e.k] and Army.MIS.t[e.k].n or e.k, e.n, e.res))
		end
	end
end
-- web presShopHtml (tools): the presidential office shop. Decor for the 3D office is not on Roblox yet.
function MXP.off(body, ctx)
	local s = ctx.state
	local c = card(body, "Government tools")
	B.m(c, "Tool bonuses apply only while you are Leader. Cash " .. money(s.cash or 0))
	for _, k in ipairs(Pres.FXORDER) do
		local F, v = Pres.FX[k], Pres.Fx(s, k)
		B.m(c, ("%s: %s (max %d%%)"):format(F.n, v > 0 and (F.sg .. math.floor(v * 100 + 0.5) .. "%") or "0%", math.floor(F.cap * 100 + 0.5)))
	end
	for _, k in ipairs(Pres.TORDER) do
		local it, own = Pres.TOOLS[k], Pres.Owns(s, k)
		local b = B.it(body)
		B.head(b, it.i .. " " .. it.n, own and "Owned" or money(it.price), own and C.good or C.ink)
		B.m(b, Pres.FxText(it) .. ". " .. it.d)
		if not own then
			B.b(B.row(b), "Buy · " .. money(it.price), function()
				ctx.act("pres", "tool", k)
			end, nil, (s.cash or 0) < it.price or not lead(s))
		end
	end
end
function MXP.cab(body, ctx)
	local s = ctx.state
	local p = s.pol or {}
	local c = card(body)
	B.txt(c, "Roblox has no shared online world yet, so your cabinet is just you. These are your seats:", 13, C.mut, SANS, { TextXAlignment = Enum.TextXAlignment.Center })
	if (p.r or -1) >= 1 then
		grid2(c, { { "Country", p.c or "?" }, { "Office", Office.O[p.r].n }, { "Approval", math.floor((p.appr or 0) + 0.5) .. "%" }, { "Salary", money(Office.Pay(s)) .. "/hr" } })
	end
end
function MXP.wcl(body, ctx)
	local s = ctx.state
	local WC = require(Shared:WaitForChild("Council"))
	local p = s.pol or {}
	local c = card(body, "🌐 World Council Leader")
	if WC.Mine(s) then
		B.m(c, "You hold the seat. Your decree overrides the vote for next season.")
		buy(c, "⏭ End this season now", function()
			ctx.act("council", "cut")
		end)
	else
		B.m(c, ("The seat is empty. One seat in the whole world. Needs a government office and %s. The holder gets the highest status in the game and the final say on every council rule."):format(money(WC.PRICE)))
		local b = buy(c, "Take the seat · " .. money(WC.PRICE), function()
			ctx.act("council", "buy")
		end)
		b.BackgroundColor3 = H("dcfce7")
		b.TextColor3 = H("0b1220")
	end
	local w = WC.W(s)
	local actv = WC.Active(s)
	local left = WC.End(s) - os.time()
	local rc = card(body, ("🌍 Rules in force · season %d"):format(w))
	for _, k in ipairs(WC.K) do
		local R = WC.R[k]
		local row = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nxt() }, rc)
		list(row, 0)
		B.txt(row, R.i .. " " .. R.n, 13, C.ink, SANS)
		B.txt(row, R.fx, 11, C.mut)
		mk("TextLabel", { BackgroundTransparency = 1, Text = actv[k] and "In force" or "Not in force", TextSize = 12, Font = MONO, TextColor3 = actv[k] and H("f87171") or C.mut, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 120, 0, 18), TextXAlignment = Enum.TextXAlignment.Right }, row)
	end
	B.m(rc, ("Rules apply to every player until the season ends in %s."):format(dur(left)))
	local bc = card(body, "🗳 Ballot for next season")
	local mine = (s.wc and s.wc.v and s.wc.v[tostring(w)]) or {}
	local tally = WC.Tally(s, w)
	local dec = s.wcl and s.wcl.dec
	for _, k in ipairs(WC.K) do
		local R = WC.R[k]
		B.txt(bc, ("%s %s · %d yes · %d no%s"):format(R.i, R.n, tally[k][1], tally[k][2], mine[k] and (" · you voted " .. (mine[k] == 1 and "yes" or "no")) or ""), 13, C.ink, SANS)
		local r = B.row(bc)
		if (p.r or -1) >= 1 then
			B.b(r, "Vote yes", function()
				ctx.act("council", "vote", k, true)
			end, mine[k] == 1 and "on" or nil)
			B.b(r, "Vote no", function()
				ctx.act("council", "vote", k, false)
			end, mine[k] == 0 and "on" or nil)
		end
		if WC.Mine(s) then
			local cur = dec and dec.w == w and dec.v and dec.v[k]
			B.b(r, "Decree: pass", function()
				ctx.act("council", "dec", k, 1)
			end, cur == 1 and "on" or nil)
			B.b(r, "Decree: block", function()
				ctx.act("council", "dec", k, 0)
			end, cur == 0 and "on" or nil)
			B.b(r, "Let them vote", function()
				ctx.act("council", "dec", k, nil)
			end, cur == nil and "on" or nil)
		end
	end
	if (p.r or -1) < 1 then
		B.m(bc, "Hold a government office to vote.")
	end
end
-- web parts/war-funding.js wfDash (rules in Shared/WarFund.lua). G.WFF is the client-side form (web WF.f).
G.WFF = { k = "w", w = nil, s = "a", to = nil, vs = nil, amt = "" }
local function ago(t)
	local x = math.max(0, os.time() - (t or 0))
	return x < 60 and x .. "s ago" or x < 3600 and math.floor(x / 60 + 0.5) .. " min ago" or x < 86400 and math.floor(x / 3600 + 0.5) .. " h ago" or math.floor(x / 86400 + 0.5) .. " d ago"
end
local function wfKpis(body, s, v, act, tk)
	local WF = require(Shared:WaitForChild("WarFund"))
	local sent, tw = 0, 0
	for _, x in ipairs(v.mine) do
		if x.st ~= "refunded" then
			sent += x.amt or 0
		end
	end
	for _, t in pairs(v.tot) do
		tw += (t.a or 0) + (t.b or 0)
	end
	local st = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 74), LayoutOrder = nxt() }, body)
	mk("UIGridLayout", { CellSize = UDim2.new(0.25, -9, 1, 0), CellPadding = UDim2.new(0, 12, 0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, st)
	local hi = #tk > 0 and (WF.Stage(v.tens[tk[1]].v)[2] .. " at most") or "all calm"
	for i, x in ipairs({ { "⚔️", "Active wars", tostring(#act), "open to funding", "3f1d1d" }, { "💰", "Funding in wars", money(tw), "anonymous, all sides", "2e1f4a" }, { "🔥", "Rising tensions", tostring(#tk), hi, "3a2f12" }, { "🕶", "You sent", money(sent), ("%d donation%s"):format(#v.mine, #v.mine == 1 and "" or "s"), "1e2a4a" } }) do
		local f = rnd(mk("Frame", { BackgroundColor3 = H("111a2e"), LayoutOrder = i }, st), 12)
		str(f, H("22304a"))
		local ic = rnd(mk("TextLabel", { Text = x[1], TextSize = 20, Font = SANS, BackgroundColor3 = H(x[5]), Position = UDim2.new(0, 12, 0.5, -20), Size = UDim2.new(0, 40, 0, 40) }, f), 10)
		ic.TextColor3 = Color3.new(1, 1, 1)
		mk("TextLabel", { BackgroundTransparency = 1, Text = x[2], TextSize = 12, Font = BOLD, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 62, 0, 10), Size = UDim2.new(1, -66, 0, 16) }, f)
		mk("TextLabel", { BackgroundTransparency = 1, Text = x[3], TextSize = 18, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 62, 0, 26), Size = UDim2.new(1, -66, 0, 22) }, f)
		mk("TextLabel", { BackgroundTransparency = 1, Text = x[4], TextSize = 11, Font = SANS, TextColor3 = C.mut, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.new(0, 62, 0, 48), Size = UDim2.new(1, -66, 0, 14) }, f)
	end
end
local function wfOffers(body, ctx, s)
	local WF = require(Shared:WaitForChild("WarFund"))
	local Retail = require(Shared:WaitForChild("Retail"))
	local p = s.pol or {}
	local c = card(body, "Backer offers")
	B.m(c, "heads of government only")
	local now = os.time()
	if (p.r or -1) >= 1 and p.c then
		local any = false
		for _, o in ipairs((s.wf or {}).off or {}) do
			if (o.exp or 0) > now and o.to == p.c then
				any = true
				local m = math.max(0, math.floor((o.exp - now) / 60 + 0.5))
				B.head(c, (o.ty == "co" and "🏢 " or "🏛 ") .. o.fr, money(o.amt))
				B.m(c, ("%s · expires in %s"):format(o.k == "w" and ("to fight on in %s's war against %s"):format(o.to, o.vs) or ("to raise tension between %s and %s"):format(o.to, o.vs), m >= 60 and ("%d h %d min"):format(m // 60, m % 60) or (m .. " min")))
				local r = B.row(c)
				B.b(r, "✓ Take the money", function()
					ctx.act("more", "wf", "offer", o.id, true)
				end, "on")
				B.b(r, "× Decline", function()
					ctx.act("more", "wf", "offer", o.id, false)
				end)
			end
		end
		if not any then
			B.m(c, ("No offers right now. AI companies and foreign governments approach %s now and then."):format(p.c))
		end
	else
		B.m(c, "Only players who govern a country get backer offers. Win an office in the Politics tab.")
	end
	local rc = card(body, "Corporate rivalries")
	local cr = {}
	for _, x in ipairs((s.wf or {}).cr or {}) do
		if (x["end"] or 0) > now and Retail.RIVALS[x.a] and (x.b == -1 or Retail.RIVALS[x.b]) then
			table.insert(cr, x)
		end
	end
	for _, x in ipairs(cr) do
		B.pk(rc, ("⚔️ %s vs %s"):format(Retail.RIVALS[x.a].n, x.b == -1 and "your company" or Retail.RIVALS[x.b].n), math.max(1, math.ceil((x["end"] - now) / WF.DAY)) .. " d left")
	end
	if #cr > 0 then
		B.m(rc, ("Feuding companies back their home country against their rival's. A company feuding with you cuts your profits %d%% in cities you share."):format(math.floor((1 - WF.C.cr.hit) * 100 + 0.5)))
	else
		B.m(rc, "No corporate rivalries right now.")
	end
end
local function wfForm(body, ctx, s, act)
	local WF = require(Shared:WaitForChild("WarFund"))
	local f = G.WFF
	local c = card(body, "Send funding")
	local seg = B.row(c)
	B.b(seg, "Fund a war", function()
		f.k = "w"
		ctx.repaint()
	end, f.k == "w" and "on" or nil)
	B.b(seg, "Escalate a rivalry", function()
		f.k = "e"
		ctx.repaint()
	end, f.k == "e" and "on" or nil)
	if f.k == "w" then
		local cur
		for _, w in ipairs(act) do
			if w.id == f.w then
				cur = w
			end
		end
		if not cur and act[1] then
			cur = act[1]
			f.w = cur.id
		end
		if #act > 0 then
			local opts = {}
			for _, w in ipairs(act) do
				table.insert(opts, { w.id, ("%s vs %s · %s"):format(w.a, w.b, War.L[w.l] or "War") })
			end
			B.select(c, "Pick a war", opts, f.w, function(id)
				f.w = id
				ctx.repaint()
			end)
			B.select(c, "Side", { { "a", "Support " .. cur.a }, { "b", "Support " .. cur.b } }, f.s == "b" and "b" or "a", function(sd)
				f.s = sd
				ctx.repaint()
			end)
		else
			B.m(c, "No active wars right now. Try escalating a rivalry.")
		end
	else
		local cs = table.clone(War.COUNTRIES)
		table.sort(cs)
		local o1, o2 = {}, {}
		for _, n in ipairs(cs) do
			table.insert(o1, { n, n })
			if n ~= f.to then
				table.insert(o2, { n, n })
			end
		end
		B.select(c, "Government to fund…", o1, f.to, function(n)
			f.to = n
			ctx.repaint()
		end)
		B.select(c, "…against rival country", o2, f.vs, function(n)
			f.vs = n
			ctx.repaint()
		end)
		if f.to and f.vs and f.to ~= f.vs then
			B.m(c, ("≈ %s per meter point · at most %d points a donation, %d an hour"):format(money(WF.Pt(f.to, f.vs)), WF.C.step, WF.C.hrCap))
		end
	end
	local box = rnd(mk("TextBox", { Text = f.amt, PlaceholderText = "Amount (min " .. money(WF.C.min) .. ")", TextSize = 13, Font = MONO, TextColor3 = Color3.new(1, 1, 1), PlaceholderColor3 = C.mut, BackgroundColor3 = C.hd, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = nxt() }, c), 6)
	pad(box, 8, 0)
	str(box, C.line)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		f.amt = box.Text
	end)
	buy(c, ("🕶 Send anonymously · cash %s"):format(money(s.cash or 0)), function()
		local amt = tonumber((string.gsub(f.amt or "", "[^%d%.]", ""))) or 0
		if f.k == "w" then
			ctx.act("more", "wf", "send", "w", f.w, f.s == "b" and "b" or "a", amt)
		else
			ctx.act("more", "wf", "send", "e", f.to, f.vs, amt)
		end
		f.amt = ""
	end)
	B.m(c, ("The government sees the amount, never the sender. War budgets buy reinforcements (up to %d%% of an army a day, %d%% in total). At 100 on a meter war breaks out and the funded side starts ahead."):format(math.floor(WF.C.relDay * 100 + 0.5), math.floor(WF.C.maxBoost * 100 + 0.5)))
	local hc = card(body, "Your funding history")
	B.m(hc, "only you see this")
	local mine = (s.wf or {}).mine or {}
	for i, x in ipairs(mine) do
		if i > 20 then
			break
		end
		B.pk(hc, ("%s · %s%s%s"):format(ago(x.t), x.to or "?", x.vs and (" vs " .. x.vs) or "", x.k == "e" and " (escalation)" or ""), money(x.amt or 0))
	end
	if #mine == 0 then
		B.m(hc, "You haven't funded anyone yet.")
	end
end
local function wfBoards(body, ctx, s, v, act, tk)
	local WF = require(Shared:WaitForChild("WarFund"))
	local ac = card(body, "Active wars · anonymous funding")
	for _, w in ipairs(act) do
		local t = v.tot[tostring(w.id)] or { a = 0, b = 0 }
		local bt = v.g[tostring(w.id)] or { a = 0, b = 0 }
		B.txt(ac, ('⚔️ %s vs %s  <font color="#%s">%s</font>'):format(w.a, w.b, War.COL[w.l] or "d84a4a", War.L[w.l] or "War"), 13, C.ink, BOLD)
		grid2(ac, { { w.a, money(t.a or 0) .. ((bt.a or 0) > 0 and (" · +" .. bt.a .. " troops") or "") }, { w.b, money(t.b or 0) .. ((bt.b or 0) > 0 and (" · +" .. bt.b .. " troops") or "") } })
	end
	if #act == 0 then
		B.m(ac, "No active wars.")
	end
	local rc = card(body, "Rising tensions · escalation meters")
	if #tk > 0 then
		local r = B.row(rc)
		B.txt(r, "Amount per click:", 12, C.mut, SANS, { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(0, 0, 0, 0) })
		local cur = WF.TensX(s)
		for _, m in ipairs(WF.C.tensx) do
			B.b(r, "×" .. m, function()
				ctx.act("more", "wf", "tx", m)
			end, cur == m and "on" or nil)
		end
		B.m(rc, "no limit, click as often as you like")
	end
	for _, k in ipairs(tk) do
		local T = v.tens[k]
		local a, b = WF.Split(k)
		local st = WF.Stage(T.v)
		local hx = string.sub(st[3], 2)
		local col = H(#hx == 3 and (string.gsub(hx, ".", "%0%0")) or hx)
		B.head(rc, a .. " – " .. b, ("%s · %d/100"):format(st[2], math.floor(T.v)), col)
		B.bar(rc, math.min(100, T.v) / 100, col)
		B.m(rc, ("funding: %s %s · %s %s"):format(a, money((T.f or {})[a] or 0), b, money((T.f or {})[b] or 0)))
		local c = WF.TensAmt(s, a, b)
		local r = B.row(rc)
		B.b(r, "🕊 Fund talks " .. money(c), function()
			ctx.act("more", "wf", "tens", k, "tpeace")
		end, nil, (s.cash or 0) < c)
		B.b(r, "🔫 Sell arms " .. money(c), function()
			ctx.act("more", "wf", "tens", k, "tarms")
		end, "warn", (s.cash or 0) < c)
	end
	if #tk == 0 then
		B.m(rc, "All calm. No rivalry is being funded.")
	end
	local lf = card(body, "Live feed")
	for i, x in ipairs(v.feed) do
		if i > 15 then
			break
		end
		B.txt(lf, ('%s  <font color="#9aa8bd">%s</font>'):format((string.gsub((string.gsub(x.x, "&", "&amp;")), "<", "&lt;")), ago(x.t)), 12, C.ink)
	end
	if #v.feed == 0 then
		B.m(lf, "Nothing yet.")
	end
end
function MXP.wf(body, ctx)
	local s = ctx.state
	local WF = require(Shared:WaitForChild("WarFund"))
	local w = type(s.wf) == "table" and s.wf or {}
	local v = { tot = w.tot or {}, g = w.g or {}, tens = w.tens or {}, feed = w.feed or {}, mine = w.mine or {} }
	local act = WF.Active(s)
	local tk = {}
	for k in pairs(v.tens) do
		table.insert(tk, k)
	end
	table.sort(tk, function(x, y)
		return v.tens[x].v > v.tens[y].v
	end)
	wfKpis(body, s, v, act, tk)
	wfOffers(body, ctx, s)
	wfForm(body, ctx, s, act)
	wfBoards(body, ctx, s, v, act, tk)
end
-- the dashboard window body: tabs, banner, page
function G.RenderMX(body, k, ctx)
	order = 0
	local tabs = mk("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 36), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, LayoutOrder = nxt() }, body)
	list(tabs, 4, Enum.FillDirection.Horizontal)
	tabs:FindFirstChildOfClass("UIListLayout").Wraps = false
	for i, t in ipairs(G.MXPAGES) do
		local on = t[1] == k
		local b = rnd(mk("TextButton", { Text = t[2], TextSize = 12, Font = BOLD, TextColor3 = on and H("0b1220") or C.ink, BackgroundColor3 = on and Color3.new(1, 1, 1) or H("0b1220"), BackgroundTransparency = on and 0 or 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 0, 30), LayoutOrder = i }, tabs), 999)
		pad(b, 12, 0)
		b.Activated:Connect(function()
			ctx.open(t[1])
		end)
	end
	banner(body, k)
	MXP[k](body, ctx)
end

function G.Has(k)
	return G.KEYS[k] ~= nil or G.MX[k] ~= nil
end
function G.Render(body, k, ctx)
	if G.MX[k] then
		return G.RenderMX(body, k, ctx)
	end
	order = 0
	W[k](body, ctx)
end
return G

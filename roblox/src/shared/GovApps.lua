-- Presidential computer government windows, drawn like the web game's PCW windows (index.html PCW.eo/bud/poll/dip/red/nuke/spy/cc/mba, .pcw/.pw-it/.pw-b CSS).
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
G.KEYS = { eo = 1, bud = 1, poll = 1, dip = 1, red = 1, nuke = 1, cc = 1, mba = 1, spy = 1 }
G.TITLE = { eo = "Executive Orders", bud = "National Budget", poll = "Polls & Elections", dip = "Diplomacy", red = "Red Phone", nuke = "Nuclear Briefcase", cc = "Command Center", mba = "Military Base", spy = "Spy Feed" }
G.ICON = { eo = "🖋", bud = "💰", poll = "🗳", dip = "🤝", red = "☎️", nuke = "☢️", cc = "🚨", mba = "🏰", spy = "🛰" }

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
		local _, c2 = Office.PRq(p)
		cost = c2
	end
	B.b(it, "Run ads" .. (cost > 0 and (" " .. money(cost)) or ""), function()
		ctx.act("pres", "ad")
	end, nil, false, true)
end

function W.dip(body, ctx)
	local s = ctx.state
	local x = s.pres or {}
	local c = myC(s)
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
		B.m(right, ("Site ONE base on open land in %s. Barracks, airfield, missile silo, radar, Patriot site, depot and a research lab. Effects work only while you govern %s."):format(p.c, p.c))
		B.pk(right, "Building plots", tostring(Office.MB.cap))
		B.pk(right, "Max level", tostring(Office.MB.lvMax))
		B.pk(right, "Siting fee", money(Office.MB.fee))
		B.b(right, "📍 Found the base", function()
			ctx.act("office", "mbase")
		end, nil, not lead(s))
		return
	end
	B.txt(right, ("🏰 %s base"):format(m.cty), 14, C.ink, BOLD)
	B.m(right, p.c == m.cty and "Your base is active." or ("Inactive: you no longer govern %s."):format(m.cty))
	for _, k in ipairs(Office.MB.order) do
		local Bd, cur = Office.MB.b[k], m.b[k]
		local lv = cur and cur.lv or 0
		local it = B.it(right)
		B.head(it, ("%s %s"):format(Bd.i, Bd.n), "L" .. lv)
		B.txt(it, Bd.fx:format(Bd.k * math.max(1, lv)), 12, C.mut)
		if cur and cur.to then
			B.tag(it, "building · " .. dur(cur.to - os.time()))
		elseif lv < Office.MB.lvMax then
			B.b(it, (lv == 0 and "Build · " or "Upgrade · ") .. money(Office.BCost(k, lv)), function()
				ctx.act("office", "mbuild", k)
			end, nil, not lead(s) or s.cash < Office.BCost(k, lv))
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

function G.Has(k)
	return G.KEYS[k] ~= nil
end
function G.Render(body, k, ctx)
	order = 0
	W[k](body, ctx)
end
return G

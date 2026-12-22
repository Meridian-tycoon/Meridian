-- Meridia client: the same layout as the web game (HUD, news ticker, city sheet,
-- phone with apps, bottom nav) plus the planet camera.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local Shared = RS:WaitForChild("Shared")
-- Coming soon gate (server sets Gate = "soon" for everyone but the dev account)
do
	local t0 = os.clock()
	while player:GetAttribute("Gate") == nil and os.clock() - t0 < 15 do
		task.wait(0.1)
	end
	if player:GetAttribute("Gate") == "soon" then
		local g = Instance.new("ScreenGui")
		g.Name, g.IgnoreGuiInset, g.ResetOnSpawn, g.DisplayOrder = "MeridiaComingSoon", true, false, 100
		local bg = Instance.new("Frame")
		bg.Size, bg.BackgroundColor3, bg.BorderSizePixel = UDim2.fromScale(1, 1), Color3.fromHex("0b1220"), 0
		local gr = Instance.new("UIGradient")
		gr.Color, gr.Rotation = ColorSequence.new(Color3.fromHex("1e3a8a"), Color3.fromHex("05070f")), 90
		gr.Parent = bg
		bg.Parent = g
		local function lab(txt, y, size, col, font)
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency, l.Text, l.TextSize, l.TextColor3, l.Font = 1, txt, size, col, font
			l.AnchorPoint, l.Position, l.Size, l.TextWrapped = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, y), UDim2.new(0.9, 0, 0, size + 10), true
			l.Parent = bg
		end
		lab("MERIDIA", -120, 96, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
		lab("TYCOON", -40, 56, Color3.fromHex("eab308"), Enum.Font.GothamBlack)
		lab("Build an empire. Rule a nation. Own the world.", 30, 22, Color3.fromHex("e5e7eb"), Enum.Font.GothamBold)
		local pill = Instance.new("TextLabel")
		pill.Text, pill.TextSize, pill.Font, pill.TextColor3, pill.BackgroundColor3 = "COMING SOON", 28, Enum.Font.GothamBlack, Color3.new(1, 1, 1), Color3.fromHex("dc2626")
		pill.AnchorPoint, pill.Position, pill.Size = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 100), UDim2.new(0, 300, 0, 56)
		Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)
		pill.Parent = bg
		lab("Favorite the game and tap Notify to hear when it opens.", 160, 16, Color3.fromHex("9aa8bd"), Enum.Font.Gotham)
		local b = Instance.new("TextButton")
		b.Text, b.TextSize, b.Font, b.TextColor3, b.BackgroundColor3, b.Modal = "Leave", 18, Enum.Font.GothamBold, Color3.new(1, 1, 1), Color3.fromHex("334155"), true
		b.AnchorPoint, b.Position, b.Size = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 220), UDim2.new(0, 160, 0, 44)
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 10)
		b.Parent = bg
		b.Activated:Connect(function()
			player:Kick("Thanks for stopping by! Meridia Tycoon is coming soon.")
		end)
		g.Parent = player:WaitForChild("PlayerGui")
		pcall(function()
			game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
		end)
		return
	end
end
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))
local Life = require(Shared:WaitForChild("Life"))
local Bank = require(Shared:WaitForChild("Bank"))
local HQ = require(Shared:WaitForChild("HQ"))
local Galaxy = require(Shared:WaitForChild("Galaxy"))
local Retail = require(Shared:WaitForChild("Retail"))
local World = require(Shared:WaitForChild("World"))
local Companies = require(Shared:WaitForChild("Companies"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Market = require(Shared:WaitForChild("Market"))
local Research = require(Shared:WaitForChild("Research"))
local WX = require(Shared:WaitForChild("WorldExtras"))
local Gov = require(Shared:WaitForChild("Gov"))
local Council = require(Shared:WaitForChild("Council"))
local Exchange = require(Shared:WaitForChild("Exchange"))
local function exActC()
	local mf = RS:FindFirstChild("Market")
	local px, open = {}, {}
	for _, v in ipairs(mf and mf:GetChildren() or {}) do
		px[v.Name] = v.Value
		open[v.Name] = v:GetAttribute("Open") or v.Value
	end
	return Exchange.Act(Market.ASSETS, px, open)
end
local War = require(Shared:WaitForChild("War"))
local Office = require(Shared:WaitForChild("Office"))
local OB = require(Shared:WaitForChild("OBank"))
local UG = require(Shared:WaitForChild("Underground"))
local Space = require(Shared:WaitForChild("Space"))
local Colony = require(Shared:WaitForChild("Colony"))
local Mars = require(Shared:WaitForChild("Mars"))
local Rigs = require(Shared:WaitForChild("Rigs"))
local Interior = require(Shared:WaitForChild("Interior"))
local Army = require(Shared:WaitForChild("Army"))
local Travel = require(Shared:WaitForChild("Travel"))
local Logistics = require(Shared:WaitForChild("Logistics"))
local LC = require(Shared:WaitForChild("LogiCenter"))
local Supermarket = require(Shared:WaitForChild("Supermarket"))
local RealEstate = require(Shared:WaitForChild("RealEstate"))
local hireG, hireTo
local CityWorld = require(Shared:WaitForChild("CityWorld"))
local Remotes = RS:WaitForChild("Remotes")
local Action = Remotes:WaitForChild("Action")

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end)

local state = { cash = 0, stock = {}, biz = {}, autoSell = {}, days = 0 }
local isDev = false
local selectedCity = 1
local newsLog = { "You start with $50,000. Tap a city on the planet, then build your first business." }

-- Theme: the web game's dark theme ---------------------------------------------------------
local T = {
	space = Color3.fromHex("070d0f"),
	panel = Color3.fromHex("141f21"),
	card = Color3.fromHex("1b2a2c"),
	line = Color3.fromHex("2c3a38"),
	ink = Color3.fromHex("e8efe9"),
	muted = Color3.fromHex("94a3a0"),
	accent = Color3.fromHex("fb923c"),
	own = Color3.fromHex("2dd4bf"),
	good = Color3.fromHex("4ade80"),
	bad = Color3.fromHex("f87171"),
	chip = Color3.fromHex("253536"),
}
local SANS = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local MONO = Enum.Font.RobotoMono

-- Helpers -------------------------------------------------------------------------------------
local function money(n)
	n = math.floor(n or 0)
	local a = math.abs(n)
	local s
	if a >= 1e15 then
		s = string.format("%.2fQ", a / 1e15)
	elseif a >= 1e12 then
		s = string.format("%.2fT", a / 1e12)
	elseif a >= 1e9 then
		s = string.format("%.2fB", a / 1e9)
	elseif a >= 1e6 then
		s = string.format("%.2fM", a / 1e6)
	elseif a >= 1e5 then
		s = string.format("%.1fK", a / 1e3)
	else
		s = tostring(a):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	end
	return (n < 0 and "-$" or "$") .. s
end
local function qty(n)
	if n >= 100 then
		return tostring(math.floor(n))
	end
	return string.format("%.1f", n)
end

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function corner(o, r)
	make("UICorner", { CornerRadius = UDim.new(0, r or 10) }, o)
	return o
end
local function stroke(o, c, t)
	make("UIStroke", { Color = c or T.line, Thickness = t or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
	return o
end
local function pad(o, x, y)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, x),
		PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y or x),
		PaddingBottom = UDim.new(0, y or x),
	}, o)
	return o
end
local function vlist(o, gap)
	make("UIListLayout", { Padding = UDim.new(0, gap or 6), SortOrder = Enum.SortOrder.LayoutOrder }, o)
	return o
end
local function hlist(o, gap, valign)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, gap or 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = valign or Enum.VerticalAlignment.Center,
	}, o)
	return o
end
local function text(parent, str, size, color, font, order)
	return make("TextLabel", {
		BackgroundTransparency = 1,
		Text = str,
		TextSize = size or 14,
		TextColor3 = color or T.ink,
		Font = font or SANS,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		RichText = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = order or 0,
	}, parent)
end
-- Pill button like the web game's .buy buttons. style: "solid" | "ghost" | "chip" | "chipOn"
local function pill(parent, str, style, onClick, order)
	local solid = style == "solid"
	local on = style == "chipOn"
	local b = make("TextButton", {
		Text = str,
		TextSize = 13,
		Font = BOLD,
		TextColor3 = solid and T.space or (on and T.space or T.ink),
		BackgroundColor3 = solid and T.ink or (on and T.ink or T.chip),
		BackgroundTransparency = style == "ghost" and 1 or 0,
		AutoButtonColor = true,
		Size = UDim2.new(0, 0, 0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = order or 0,
	}, parent)
	pad(b, 12, 0)
	corner(b, 15)
	if style == "ghost" then
		stroke(b, T.line)
	end
	if onClick then
		b.Activated:Connect(onClick)
	end
	return b
end
local function row(parent, order)
	local f = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order or 0,
	}, parent)
	vlist(f, 4)
	make("Frame", {
		BackgroundColor3 = T.line,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
		LayoutOrder = 1000,
	}, f)
	return f
end
local function buttonRow(parent, order)
	local f = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 30),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order or 100,
	}, parent)
	-- wrap onto new lines instead of running off the right edge
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Wraps = true,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, f)
	return f
end
local function section(parent, title, order)
	local f = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = order or 0 }, parent)
	text(f, string.upper(title), 12, T.ink, BOLD).Position = UDim2.new(0, 0, 0, 6)
	make("Frame", { BackgroundColor3 = T.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, f)
	return f
end
local function scroller(parent, size, pos)
	local s = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		Size = size,
		Position = pos or UDim2.new(),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = T.line,
		BorderSizePixel = 0,
	}, parent)
	vlist(s, 8)
	return s
end
local function clear(f)
	for _, ch in ipairs(f:GetChildren()) do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
end
local function recipe(op)
	local ins, outs = {}, {}
	for g, n in pairs(op.inputs) do
		table.insert(ins, qty(n) .. " " .. Data.Goods[g].name)
	end
	for g, n in pairs(op.outputs) do
		table.insert(outs, qty(n) .. " " .. Data.Goods[g].name)
	end
	return (#ins > 0 and (table.concat(ins, ", ") .. " → ") or "") .. table.concat(outs, ", ") .. " a day"
end
-- Rough profit a business makes per game day at market prices.
local function bizProfit(b)
	return Economy.Profit(b, state)
end
local function netWorth()
	local w = state.cash
	for ci, inv in pairs(state.inv or {}) do
		for g, n in pairs(inv) do
			w += Economy.SellPrice(g, Data.Cities[tonumber(ci)]) * n
		end
	end
	w += Fleet.Value(state)
	w += require(Shared:WaitForChild("More")).Worth(state)
	for _, pl in ipairs(state.plots or {}) do
		w += Economy.PlotPrice(Data.Cities[pl.city], pl.zone, pl.size) * 0.75
	end
	for _, x in ipairs(state.shops or {}) do
		w += Retail.Value(Retail.ByKey[x.k], Data.Cities[x.city], x.level or 1, x.ls) * (x.cm or 1)
	end
	for _, b in ipairs(state.biz) do
		local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
		if op and c then
			w += Economy.Value(b) * 0.5
		end
	end
	return w
end

-- Root ------------------------------------------------------------------------------------------
local gui = make("ScreenGui", {
	Name = "MeridiaUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))
local inset = game:GetService("GuiService"):GetGuiInset().Y

-- Toast
local toast = corner(make("TextLabel", {
	BackgroundColor3 = T.panel,
	TextColor3 = T.ink,
	Font = SANS,
	TextSize = 14,
	Size = UDim2.new(0, 0, 0, 36),
	AutomaticSize = Enum.AutomaticSize.X,
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -84),
	Visible = false,
	ZIndex = 50,
}, gui), 18)
pad(toast, 16, 0)
stroke(toast)
local toastId = 0
local tickerLabel
local function showToast(str)
	toastId += 1
	local my = toastId
	toast.Text = str
	toast.Visible = true
	task.delay(3, function()
		if toastId == my then
			toast.Visible = false
		end
	end)
end
local function news(str)
	table.insert(newsLog, 1, str)
	if #newsLog > 40 then
		table.remove(newsLog)
	end
	if tickerLabel then
		tickerLabel.Text = str
	end
end
Remotes:WaitForChild("Notice").OnClientEvent:Connect(function(str)
	news(str)
	require(Shared:WaitForChild("Sfx")).Play("ping")
end)

local render -- forward
local openBizDash, openPresPC -- forward: Desk business dashboard for a city, or "desk:<page>" / "app:<phone app>" (set in the Desk block)
local cityIncome = {}
local devWipeArm
local function act(kind, ...)
	local cash0 = state.cash
	local ok, msg = Action:InvokeServer(kind, ...)
	if msg then
		showToast(msg)
		if ok then
			news(msg)
		end
	end
	-- sound: buzz on a refusal, cash when money moved, a ping for any other message
	task.delay(0.15, function()
		local X = require(Shared:WaitForChild("Sfx"))
		if ok == false then
			X.Play("err")
		elseif state.cash ~= cash0 then
			X.Play("cash")
		elseif msg then
			X.Play("ping")
		end
	end)
	return ok
end

-- Walk-in 3D rooms (web 3D offices): one overlay with the room name and Exit; the main HUD hides while inside.
local roomUI = { gui = nil }
local function enterRoom(key, title)
	if not roomUI.gui then
		local g = make("ScreenGui", { Name = "MeridiaRoom", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false, DisplayOrder = 50 }, player:WaitForChild("PlayerGui"))
		local bar = corner(make("Frame", { BackgroundColor3 = T.panel, BackgroundTransparency = 0.15, Size = UDim2.new(0, 0, 0, 44), AutomaticSize = Enum.AutomaticSize.X, Position = UDim2.new(0, 12, 0, inset + 10) }, g), 22)
		pad(bar, 16, 0)
		hlist(bar, 12)
		roomUI.title = make("TextLabel", { BackgroundTransparency = 1, Font = BOLD, TextSize = 15, TextColor3 = T.ink, Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1 }, bar)
		local ex = pill(bar, "× Exit", "solid", function()
			Interior.Exit()
			roomUI.gui.Enabled = false
			gui.Enabled = true
		end, 2)
		ex.BackgroundColor3 = Color3.fromHex("dc2626")
		ex.TextColor3 = Color3.new(1, 1, 1)
		make("TextLabel", { BackgroundTransparency = 1, Font = SANS, TextSize = 12, TextColor3 = T.muted, Text = "WASD or the joystick to walk · drag to look · Exit to leave", Size = UDim2.new(0, 0, 0, 16), AutomaticSize = Enum.AutomaticSize.X, Position = UDim2.new(0, 16, 0, inset + 60) }, g)
		roomUI.gui = g
	end
	local ok, msg = Interior.Enter(key, state)
	if ok == false then
		showToast(msg)
		return
	end
	roomUI.title.Text = title
	gui.Enabled = false
	roomUI.gui.Enabled = true
	if key == "lc" and roomUI.office then
		roomUI.office()
	elseif key == "pres" then -- presidential decor (Shared/PresDecor.lua, web PRES_ITEMS decor)
		pcall(function()
			require(Shared:WaitForChild("PresDecor")).Mount({ gui = roomUI.gui, model = workspace:FindFirstChild("MeridiaInterior_Pres"), origin = Interior.ORIGIN, state = function() return state end, money = money, act = function(...) return act("more", "pdec", ...) end, pos = function()
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				local p = hrp and hrp.Position - Interior.ORIGIN or Vector3.zero
				return p.X / 3.5, p.Z / 3.5
			end })
		end)
	elseif key == "sm" then -- walk-in supermarket + build mode (Shared/SmStore.lua, web parts/supermarket.js)
		pcall(function()
			require(Shared:WaitForChild("SmStore")).Mount({ gui = roomUI.gui, origin = Interior.ORIGIN, state = function() return state end, money = money, toast = showToast, act = function(a, x, y) return act("sm", Interior.smCity, a, x, y) end, rebuild = function() enterRoom("sm", title) end })
		end)
	end
end
local function enterBtn(parent, order, label, key, title)
	local b = pill(buttonRow(parent, order), label, "solid", function()
		enterRoom(key, title)
	end)
	b.BackgroundColor3 = Color3.fromHex("1d4ed8")
	b.TextColor3 = Color3.new(1, 1, 1)
	return b
end


-- HUD (top bar) -------------------------------------------------------------------------------------
local hud = make("Frame", {
	BackgroundColor3 = T.space,
	BackgroundTransparency = 0.05,
	BorderSizePixel = 0,
	Size = UDim2.new(1, 0, 0, inset + 62),
}, gui)
make("Frame", { BackgroundColor3 = T.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, hud)
local hudInner = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -32, 0, 62), Position = UDim2.new(0, 16, 0, inset) }, hud)
-- Logo + clock
local logo = make("TextLabel", {
	BackgroundTransparency = 1,
	RichText = true,
	Text = 'Meridia<font color="#fb923c">.</font>',
	Font = BOLD,
	TextSize = 24,
	TextColor3 = T.ink,
	TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(0, 160, 0, 28),
	Position = UDim2.new(0, 0, 0, 6),
}, hudInner)
-- Keep the logo and clock clear of Roblox's own top-left buttons (logo, menu, chat).
local GuiService = game:GetService("GuiService")
local function placeLogo()
	local x = 150
	pcall(function()
		local r = GuiService.TopbarInset
		if r.Min.X > 0 then
			x = r.Min.X + 4
		end
	end)
	logo.Position = UDim2.new(0, x, 0, 6)
end
local clockLabel = make("TextLabel", {
	BackgroundTransparency = 1,
	Text = "6:00 AM",
	Font = MONO,
	TextSize = 13,
	TextColor3 = T.ink,
	TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(0, 160, 0, 16),
	Position = UDim2.new(0, 0, 0, 34),
}, hudInner)
clockLabel.Size = UDim2.new(0, 320, 0, 16)
local function placeClock()
	clockLabel.Position = UDim2.new(0, logo.Position.X.Offset, 0, 34)
end
placeLogo()
placeClock()
pcall(function()
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(function()
		placeLogo()
		placeClock()
	end)
end)
-- Cash and per-day
local function stat(xScale, xOff, big, small, color)
	local f = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 130, 0, 50), Position = UDim2.new(xScale, xOff, 0, 6) }, hudInner)
	local v = make("TextLabel", {
		BackgroundTransparency = 1,
		Text = big,
		Font = MONO,
		TextSize = 20,
		TextColor3 = color or T.ink,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 24),
	}, f)
	make("TextLabel", {
		BackgroundTransparency = 1,
		Text = small,
		Font = SANS,
		TextSize = 11,
		TextColor3 = T.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.new(0, 0, 0, 26),
	}, f)
	return v
end
local cashLabel = stat(1, -560, "$0", "💰 CASH")
local incomeLabel = stat(1, -420, "+$0", "⏱ PER HOUR", T.good)
local worthLabel = stat(1, -280, "$0", "📈 NET WORTH")
-- Date pill in the middle, like the web game: Day N · date · time (your real clock).
local datePill = corner(make("TextLabel", {
	BackgroundColor3 = T.space,
	BackgroundTransparency = 0.2,
	RichText = true,
	Text = "",
	Font = MONO,
	TextSize = 15,
	TextColor3 = T.ink,
	AutomaticSize = Enum.AutomaticSize.X,
	Size = UDim2.new(0, 0, 0, 34),
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, -60, 0, 12),
}, hudInner), 17)
stroke(datePill)
pad(datePill, 18, 0)
local function fitHud()
	datePill.Visible = workspace.CurrentCamera.ViewportSize.X >= 1250
end
fitHud()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitHud)
-- Needs bars
local needs = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 110, 0, 40), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 10) }, hudInner)
for i = 1, 3 do
	local track = corner(make("Frame", {
		BackgroundColor3 = T.line,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 32, 0, 7),
		Position = UDim2.new(0, (i - 1) * 37, 0, 4),
	}, needs), 4)
	corner(make("Frame", { Name = "Fill", BackgroundColor3 = T.good, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0) }, track), 4)
	track.Name = "N" .. i
end
make("TextLabel", {
	BackgroundTransparency = 1,
	Text = "NEEDS",
	Font = SANS,
	TextSize = 11,
	TextColor3 = T.muted,
	Size = UDim2.new(1, 0, 0, 14),
	Position = UDim2.new(0, 0, 0, 16),
}, needs)

-- News ticker
local ticker = corner(make("Frame", {
	Name = "Ticker",
	BackgroundColor3 = T.panel,
	BackgroundTransparency = 0.1,
	Size = UDim2.new(0, 460, 0, 28),
	Position = UDim2.new(0, 16, 0, inset + 72),
}, gui), 14)
stroke(ticker)
corner(make("Frame", { BackgroundColor3 = T.accent, BorderSizePixel = 0, Size = UDim2.new(0, 7, 0, 7), Position = UDim2.new(0, 12, 0.5, -3) }, ticker), 4)
tickerLabel = make("TextLabel", {
	BackgroundTransparency = 1,
	Text = newsLog[1],
	Font = MONO,
	TextSize = 13,
	TextColor3 = T.ink,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Size = UDim2.new(1, -36, 1, 0),
	Position = UDim2.new(0, 26, 0, 0),
}, ticker)

-- Stats pill
local statsOpen = false
local statsPill = corner(make("TextButton", {
	Text = "📊  Stats  +",
	Font = BOLD,
	TextSize = 14,
	TextColor3 = T.ink,
	BackgroundColor3 = T.panel,
	Size = UDim2.new(0, 130, 0, 40),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0.36, 0),
}, gui), 20)
stroke(statsPill)
local statsBox = corner(make("Frame", {
	BackgroundColor3 = T.panel,
	Size = UDim2.new(0, 220, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0.36, 48),
	Visible = false,
}, gui), 12)
stroke(statsBox)
pad(statsBox, 12, 10)
vlist(statsBox, 4)
statsPill.Activated:Connect(function()
	statsOpen = not statsOpen
	statsBox.Visible = statsOpen
	statsPill.Text = statsOpen and "📊  Stats  −" or "📊  Stats  +"
end)

make("TextLabel", {
	BackgroundTransparency = 1,
	Text = "Drag to spin · scroll or pinch to zoom · tap a city · double-click a city to see its streets",
	Font = SANS,
	TextSize = 14,
	TextColor3 = Color3.fromRGB(190, 198, 205),
	Size = UDim2.new(1, 0, 0, 20),
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 0, 1, -72),
}, gui)

-- Bottom nav ---------------------------------------------------------------------------------------------
local nav = make("Frame", {
	BackgroundColor3 = T.space,
	BackgroundTransparency = 0.05,
	BorderSizePixel = 0,
	Size = UDim2.new(1, 0, 0, 64),
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 0, 1, 0),
}, gui)
make("Frame", { BackgroundColor3 = T.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1) }, nav)
local navInner = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0) }, nav)
make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 0),
}, navInner)
local navTab = "Map"
local navButtons = {}
local NAV = { { "Map", "🗺" }, { "Empire", "🏛" }, { "Research", "⚗" }, { "Desk", "🖥" }, { "Saves", "💾" }, { "Phone", "📱" } }

-- City sheet (bottom-left panel) -------------------------------------------------------------------------------
local sheet = corner(make("Frame", {
	BackgroundColor3 = T.panel,
	Size = UDim2.new(0, 430, 1, -(inset + 72 + 64 + 70)),
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 16, 1, -72),
	Visible = false,
}, gui), 18)
stroke(sheet)
local sheetHead = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -32, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Position = UDim2.new(0, 16, 0, 14) }, sheet)
vlist(sheetHead, 6)
local sheetBody = scroller(sheet, UDim2.new(1, -32, 1, -150), UDim2.new(0, 16, 0, 146))
local sheetClose = corner(make("TextButton", {
	Text = "×",
	Font = BOLD,
	TextSize = 16,
	TextColor3 = T.ink,
	BackgroundColor3 = T.chip,
	Size = UDim2.new(0, 34, 0, 34),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -14, 0, 14),
	ZIndex = 3,
}, sheet), 17)
local sheetMode = "city" -- "city" | "empire" | "research" | "saves"
local cityTab = "Business"
sheetClose.Activated:Connect(function()
	sheet.Visible = false
	navTab = "Map"
	render()
end)

-- Phone ------------------------------------------------------------------------------------------------------------------
local phone = corner(make("Frame", {
	BackgroundColor3 = Color3.fromHex("0b1214"),
	Size = UDim2.new(0, 340, 0, 600),
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -24, 1, -76),
	Visible = false,
}, gui), 34)
stroke(phone, Color3.fromHex("3b4a48"), 3)
local phoneTop = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -40, 0, 30), Position = UDim2.new(0, 20, 0, 10) }, phone)
make("TextLabel", {
	BackgroundTransparency = 1,
	Text = "Meridia · 5G",
	Font = MONO,
	TextSize = 12,
	TextColor3 = T.muted,
	Size = UDim2.new(1, 0, 1, 0),
	TextXAlignment = Enum.TextXAlignment.Left,
}, phoneTop)
local phoneMin = corner(make("TextButton", {
	Text = "−",
	Font = BOLD,
	TextSize = 16,
	TextColor3 = T.ink,
	BackgroundColor3 = T.chip,
	Size = UDim2.new(0, 26, 0, 26),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 2),
}, phoneTop), 13)
local screen = corner(make("Frame", {
	BackgroundColor3 = Color3.fromHex("11201f"),
	ClipsDescendants = true,
	Size = UDim2.new(1, -20, 1, -60),
	Position = UDim2.new(0, 10, 0, 44),
}, phone), 26)
make("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new(Color3.fromHex("1d3b3a"), Color3.fromHex("0d1617")),
}, screen)
corner(make("Frame", {
	BackgroundColor3 = T.muted,
	BorderSizePixel = 0,
	Size = UDim2.new(0, 110, 0, 4),
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -6),
}, phone), 2)
local phoneApp = nil -- nil = home screen
local hqTab = "dash" -- HQ app tab, like the web: Dashboard, Staff & tax, Depots, Logistics, Network
phoneMin.Activated:Connect(function()
	phone.Visible = false
	render()
end)

-- The web game's 32 phone apps, in the same order and colours.
local APPS = {
	{ "settings", "Settings", "52525b", "⚙" },
	{ "wallet", "Wallet", "0f766e", "👛" },
	{ "hq", "HQ", "0e7490", "🏢" },
	{ "news", "News", "c2410c", "📰" },
	{ "needs", "Health", "be185d", "♥" },
	{ "food", "Eats", "a16207", "🍴" },
	{ "job", "Work", "1d4ed8", "💼" },
	{ "weather", "Weather", "475569", "⛅" },
	{ "market", "Market", "7c3aed", "📊" },
	{ "travel", "Travel", "15803d", "📍" },
	{ "calc", "Calc", "334155", "🧮" },
	{ "bank", "Bank", "1e3a8a", "🏛" },
	{ "freight", "Freight", "b45309", "🚚" },
	{ "cartel", "Cartel", "7f1d1d", "🛡" },
	{ "obank", "My Bank", "14532d", "🏦" },
	{ "gig", "Gigs", "b45309", "✋" },
	{ "ug", "Underground", "111827", "🕶" },
	{ "stocks", "Stocks", "15803d", "📈" },
	{ "research", "Research", "0369a1", "🔬" },
	{ "shop", "Shop", "db2777", "🛍" },
	{ "govt", "Government", "7c2d12", "🏛" },
	{ "army", "Army", "7f1d1d", "🪖" },
	{ "council", "World Council", "1e40af", "🌐" },
	{ "exch", "Exchange", "0f766e", "🏛" },
	{ "rig", "Oil Rigs", "0f172a", "🛢" },
	{ "props", "Properties", "166534", "🏠" },
	{ "pop", "Population", "0369a1", "👥" },
	{ "trophy", "Trophies", "a16207", "🏆" },
	{ "story", "Story", "6d28d9", "📖" },
	{ "lotto", "Lottery", "9333ea", "🎟" },
	{ "club", "Sports", "16a34a", "⚽" },
	{ "auction", "Auction", "7c2d12", "🔨" },
	{ "events", "Events", "b91c1c", "📅" },
	{ "spy", "Spy", "1f2937", "🕵" },
	{ "space", "Space", "312e81", "🚀" },
	{ "ant", "Antarctica", "0c4a6e", "🧊" },
}
-- apps not ported yet: hidden from the phone and the Desk until they work
APPS.off = { cartel = 1, gig = 1, pop = 1, trophy = 1, story = 1, auction = 1, events = 1, spy = 1 }
for _, a in ipairs(require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("More")).Apps()) do
	APPS.off[a[1]] = nil
	APPS.dup = false
	for i, b in ipairs(APPS) do
		if b[1] == a[1] then
			APPS[i] = a
			APPS.dup = true
		end
	end
	if not APPS.dup then
		table.insert(APPS, a)
	end
end
local APP_BY_KEY = {}
local tv = { q = "" }
local adCity = nil
for _, a in ipairs(APPS) do
	APP_BY_KEY[a[1]] = a
end

-- Shared page builders (used by the city sheet, the Empire sheet and phone apps) -------------------------------------------
local function bizList(parent, filterCity)
	local any = false
	for i, b in ipairs(state.biz) do
		local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
		if op and c and (not filterCity or b.city == filterCity) then
			any = true
			local r = row(parent, 10 + i)
			text(r, ("%s · Lv %d%s"):format(op.name, b.level or 1, b.size and (" · %s %d ha%s"):format(Economy.LAND[b.size][1], Economy.LAND[b.size][2], (not b.reg and Economy.LAND[b.size][2] > 2) and " (2 ha worked until registered)" or "") or ""), 15, T.ink, BOLD, 1)
			local p = bizProfit(b)
			text(r, ('%s · <font color="#%s">%s%s an hour</font>'):format(c.name, p >= 0 and "4ade80" or "f87171", p >= 0 and "+" or "", money(p)), 12, T.muted, SANS, 2)
			text(r, recipe(op) .. " per level", 12, T.muted, SANS, 3)
			local br = buttonRow(r, 4)
			if (b.level or 1) < (b.size and Economy.SITE_MAXLV or 10) then
				pill(br, "Upgrade " .. money(Economy.UpgradeCost(b)), "solid", function()
					act("upgrade", b.id)
				end)
			end
			pill(br, b.size and "Demolish (30% back)" or "Sell", "ghost", function()
				act("demolish", b.id)
			end)
			pill(br, b.nocrew and "Hire crew" or "Let crew go", b.nocrew and "solid" or "chip", function()
				act("crew", b.id)
			end)
			if b.size then -- web Pause / Resume
				pill(br, b.paused and "Resume" or "Pause", "chip", function()
					act("sitepause", b.id)
				end)
			end
			if b.why then -- web s.why: why a site is stopped (uninhabitable, no licence, paused, no crew)
				text(r, "Stopped: " .. b.why, 12, T.bad, BOLD, 6)
			end
			local ie = (state.iev or {})[tostring(b.city)]
			if ie and World.IEV[ie.t] and World.IEV[ie.t].cats[op.cat] then
				text(r, ("%s here: output ×%s for %d more h"):format(World.IEV[ie.t].n, tostring(World.IEV[ie.t].m), ie.d), 12, World.IEV[ie.t].m >= 1 and T.good or T.bad, BOLD, 5)
			end
			if b.lease then
				pill(br, "Buy land " .. money(Economy.PlotPrice(c, b.zone or "farm", b.size)), "chip", function()
					act("ownland", b.id)
				end)
			end
			if b.nocrew then
				text(r, "No crew: 40% output only while you are in this city, 20% upkeep.", 12, T.bad, SANS, 6)
			end
			if not filterCity then
				pill(br, "City", "chip", function()
					selectedCity = b.city
					sheetMode = "city"
					cityTab = "Business"
					sheet.Visible = true
					render()
				end)
			end
		end
	end
	if not any then
		text(parent, "No land sites yet. Buy land in a city's Land tab and build on it.", 13, T.muted, SANS, 10)
	end
end

-- City sheet Business tab: retail shops (the web game's BIZ list).
local shopRows
do
local shopOpen = {} -- shop id -> expanded (rows start collapsed)
shopRows = function(parent, filterCity, order)
	local n = 0
	for _, x in ipairs(state.shops or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
		if b and c and (not filterCity or x.city == filterCity) then
			n += 1
			local p = HQ.ShopProfit(state, x)
			local r = row(parent, order + n)
			local open = shopOpen[x.id] == true
			local tl = text(r, ("%s %s · Lv %d"):format(open and "▾" or "▸", x.cn or b.name, x.level), 15, T.own, BOLD, 1)
			make("TextButton", { BackgroundTransparency = 1, Text = "", Size = UDim2.new(1, 0, 1, 0) }, tl).MouseButton1Click:Connect(function()
				shopOpen[x.id] = not open
				render()
			end)
			text(r, ('%s · <font color="#%s">%s%s/hr</font>'):format(c.name, p >= 0 and "4ade80" or "f87171", p >= 0 and "+" or "", money(p)), 12, T.muted, SANS, 2)
			if not open then
				continue
			end
			local br = buttonRow(r, 3)
			if x.level < Retail.MAXLV then
				local u = Retail.UpCost(b, c, x.level) * (x.cm or 1)
				pill(br, "Upgrade " .. money(u), state.cash >= u and "solid" or "ghost", function()
					act("upshop", x.id)
				end)
			end
			pill(br, "Sell " .. money(Retail.Value(b, c, x.level, x.ls) * (x.cm or 1)), "ghost", function()
				act("sellshop", x.id)
			end)
			pill(br, (type(state.spos) == "table" and state.spos[tostring(x.id)]) and "📍 Move on map" or "📍 Place on map", "chip", function()
				require(Shared:WaitForChild("ShopPos")).Start(x, act, showToast)
			end)
			require(Shared:WaitForChild("GrandOpen")).Pill(br, x, state, act, pill)
			if x.ls then -- web "Rented · $/hr" tag and data-own (pay the other 80%)
				pill(br, ("Rented · %s/hr · Own premises %s"):format(money(Retail.Rent(b, c, x.city, state)), money(Retail.Cost(b, c) * (1 - Retail.FIT))), "chip", function()
					act("ownshop", x.k, x.city)
				end)
			end
			do
				local cs = (state.cos and state.cos.l) or {}
				if #cs > 1 then
					local cur = Companies.Of(state, x.id)
					local nxt = cs[1].id
					for i, co in ipairs(cs) do
						if co.id == cur then
							nxt = cs[i % #cs + 1].id
							text(r, "Company: " .. co.n, 12, T.own, SANS, 9)
						end
					end
					pill(br, "Move company", "chip", function()
						act("comove", x.id, nxt)
					end)
				end
			end
			pill(br, x.nostaff and "Hire staff" or "Let staff go", x.nostaff and "solid" or "chip", function()
				act("staff", x.id)
			end)
			if x.k == "smkt" then -- the store menu lives on the city's Supermarket tab
				pill(br, "🛒 Manage supermarket", "solid", function()
					cityTab = "Supermarket"
					render()
				end)
			end
			if x.nostaff and not Retail.TENANT[x.k] then
				text(r, "No staff: opens (up to 60%) only while you are in this city. Wages 25%.", 12, T.bad, SANS, 6)
			end
			if Retail.SUP[x.k] then
				local S, rate = Retail.SUP[x.k], Retail.UseRate(x, c)
				local hrs = rate > 0 and (x.stock or 0) / rate or 0
				text(r, ("%s: %d %s (%.1f h left)%s"):format(S.n, math.floor(x.stock or 0), S.u, hrs, ((x.opf or 1) < 1 and " · running below full speed" or "") .. (x.ord and " · order on the way" or "")), 12, hrs < 2 and T.bad or T.muted, SANS, 7)
				local sr = buttonRow(r, 8)
				local q = math.ceil(rate * 12)
				local dq = x.k == "gasstation" and math.min(q, math.floor(((state.inv or {})[tostring(x.city)] or {}).fuel or 0)) or 0 -- server: depot fuel first, fee only on (q - depot)
				pill(sr, ("Restock 12 h %s"):format(money((q - dq) * Retail.UnitCost(x, c) * Retail.SupFee(state, x.city))), "chip", function()
					act("restock", x.id, 12)
				end)
				pill(sr, state.supMode == "own" and (Retail.OwnSup(state, x.city) and "Own trucks: free, half time" or "Own network (no trucking here: carrier +6%)") or "Hired carrier +6%", "chip", function()
					act("supmode")
				end)
				pill(sr, x.auto and (Retail.HasMgr(state, x.city) and "Auto-restock on" or "Auto-restock on (needs a city manager)") or "Auto-restock off", x.auto and "chipOn" or "chip", function()
					act("autostock", x.id)
				end)
			end
			if Retail.MENUS[x.k] then
				local cur = Retail.MenuOf(x)
				text(r, ("Menu: <b>%s</b> · %s · switching costs %s"):format(cur.n, cur.d, money(Retail.Cost(b, c) * Retail.MENU_SW)), 12, T.muted, SANS, 4)
				local mr = buttonRow(r, 5)
				for _, m in ipairs(Retail.MENUS[x.k]) do
					pill(mr, m.n, m.id == cur.id and "chipOn" or "chip", function()
						act("menu", x.id, m.id)
					end)
				end
			end
		end
	end
	return n
end
end
local function shopPage(parent, ci)
	local c = Data.Cities[ci]
	local ev = (state.events or {})[tostring(ci)]
	if ev then
		text(parent, ev.m > 1 and ("📈 Tourist boom: sales ×1.6 for %d more h"):format(ev.d) or ("📉 Economic slump: sales ×0.55 for %d more h"):format(ev.d), 13, ev.m > 1 and T.good or T.bad, BOLD, -1)
	end
	-- weather storm over the city (web cityHead STORM tag, stormMult x0.85)
	if WX.StormAt(c, workspace:GetServerTimeNow()) then
		text(parent, "🌀 STORM: sales ×0.85 while it lasts", 13, T.bad, BOLD, 0)
	end
	-- City Market Leader + antitrust probe (web mlLine); the server applies every answer
	do
		local AT = require(Shared:WaitForChild("Antitrust"))
		local mine = false
		for _, x in ipairs(state.shops or {}) do
			if x.city == ci then
				mine = true
				break
			end
		end
		if mine then
			local sh = AT.Share(state, ci)
			local pct = math.floor(sh * 100 + 0.5)
			local lead = sh >= AT.D.lead
			local m = state.ml or {}
			local cd = (m.cd or {})[tostring(ci)] or 0
			local r = row(parent, 0)
			text(r, (lead and '<font color="#4ade80">🏆 MARKET LEADER</font>  ' or "") .. ("Market share %d%%"):format(pct), 14, T.ink, BOLD, 1)
			local track = make("Frame", { BackgroundColor3 = T.chip, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 6), LayoutOrder = 2 }, r)
			corner(track, 3)
			corner(make("Frame", { BackgroundColor3 = Color3.fromHex(sh >= AT.D.probe and "dc2626" or lead and "16a34a" or "2563eb"), BorderSizePixel = 0, Size = UDim2.new(math.min(1, sh), 0, 1, 0) }, track), 3)
			text(r, (lead and "+3% profit on your businesses here." or ("Own %d%% of the business types here to lead the market (+3%% profit)."):format(math.floor(AT.D.lead * 100 + 0.5)))
				.. (" Above %d%% the %s government may open an antitrust case."):format(math.floor(AT.D.probe * 100 + 0.5), c.country)
				.. (cd > os.time() and (" Cleared for %s."):format(AT.Dur(cd - os.time())) or ""), 12, T.muted, SANS, 3)
			local pr = m.pr
			-- a case waiting on another player who leads this country (web mlLine)
			local cs = m.cs
			if type(cs) == "table" and tonumber(cs.city) == ci then
				text(r, cs.st == "s" and ("⚖️ Antitrust case waiting on %s, Leader of %s (%s left)."):format(string.gsub(tostring(cs.name or "the Leader"):sub(1, 20), "[<>&\"']", ""), c.country, AT.Dur(math.max(0, (tonumber(cs.at) or 0) + AT.D.wait - os.time())))
					or "⚖️ Antitrust case opened: finding who rules on it…", 12, T.muted, SANS, 4)
			end
			if isDev and not pr then
				pill(buttonRow(row(parent, 0), 1), "🧪 Dev: force antitrust probe", "chip", function()
					act("antitrustforce", ci)
				end)
			end
			if pr and tonumber(pr.city) == ci then
				local pn = AT.Country(pr)
				local lc = pn and Gov.LobbyCost(state, pn) or nil
				local wk, wname, wn = AT.Weakest(state, ci)
				local pr2 = row(parent, 0)
				text(pr2, "⚖️ Antitrust probe", 14, T.bad, BOLD, 1)
				text(pr2, ("Opened by %s. Answer within %s or the fine is charged."):format(pr.src or "the government", AT.Dur(math.max(0, (pr.at or 0) + AT.D.wait - os.time()))), 12, T.muted, SANS, 2)
				local br = buttonRow(pr2, 3)
				pill(br, wk and ("Sell weakest: %d× %s"):format(wn, wname) or "Close probe", "solid", function()
					act("antitrust", "sell")
				end)
				pill(br, "Pay fine " .. money(pr.fine or 0), state.cash >= (pr.fine or 0) and "solid" or "ghost", function()
					act("antitrust", "fine")
				end)
				if lc then
					pill(br, "Lobby " .. money(lc), state.cash >= lc and "solid" or "ghost", function()
						act("antitrust", "lobby")
					end)
				end
			end
		end
	end
	do
		local rv = Retail.RivalsIn(state, ci)
		if #rv > 0 then
			section(parent, "Rivals here", 0)
			text(parent, ("%d rival%s here: your sales ×%.2f."):format(#rv, #rv > 1 and "s" or "", Retail.CompMult(state, ci)), 12, T.muted, SANS, 0)
			for _, i in ipairs(rv) do
				local R = Retail.RIVALS[i]
				local k = Retail.BuyoutCost(c, state)
				local rr = row(parent, 0)
				text(rr, ('<font color="#%s">●</font> %s'):format(R.col, R.n), 14, T.ink, BOLD, 1)
				pill(buttonRow(rr, 2), "Buy out " .. money(k), state.cash >= k and "solid" or "ghost", function()
					act("buyout", ci, i)
				end)
			end
		end
	end
	do
		local on = (state.mgr or {})[tostring(ci)]
		local r = row(parent, 0)
		text(r, on and "City manager hired" or "Hire a city manager", 14, on and T.own or T.ink, BOLD, 1)
		text(r, "+20% sales at every shop you own here, and incidents (break-ins, fines, lawsuits) cost 40% less.", 12, T.muted, SANS, 2)
		if on then
			pill(buttonRow(r, 3), "Fire (no refund)", "ghost", function()
				act("firemgr", ci)
			end)
		else
			local p = Retail.MgrCost(c, HQ.Perk(state, c))
			pill(buttonRow(r, 3), "Hire " .. money(p), state.cash >= p and "solid" or "ghost", function()
				act("hiremgr", ci)
			end)
		end
	end
	do
		local db = pill(buttonRow(parent, 0), "📊 Business dashboard · " .. Data.Cities[ci].name, "solid", function()
			openBizDash(ci)
		end)
		db.BackgroundColor3 = Color3.fromHex("7c3aed")
		db.TextColor3 = Color3.new(1, 1, 1)
		-- web exRow (New York only): the stock exchange, its owner and its dashboard (web ex-dash button)
		if c.name == Exchange.C.city then
			local own = Exchange.Own(state)
			local ow = RS:GetAttribute("NyseOwner") or 0
			local nm = require(Shared:WaitForChild("ExStock")).Board().nm
			local er = row(parent, 0)
			text(er, own and ("🏛 %s <font color=\"#4ade80\">Yours</font>"):format(state.exch.name) or ("🏛 %s"):format(ow ~= 0 and type(nm) == "string" and nm or "Stock trading office"), 14, T.ink, BOLD, 1)
			text(er, own and ("Earns about %s/hr in trading fees."):format(money(Exchange.Hr(state, exActC()))) or ow ~= 0 and "Owned by another player. There is only one stock exchange on the server. You can still trade through it from the Exchange app." or ("Open your own exchange on Wall Street for %s: about %s/hr in trading fees (more on busy market days)."):format(money(Exchange.C.cost), money(Exchange.C.base)), 12, T.muted, SANS, 2)
			pill(buttonRow(er, 3), "📊 Open exchange dashboard", "solid", function()
				openBizDash("desk:exch")
			end)
		end
	end
	local nShops = shopRows(parent, ci, 1)
	do
		local RE = RealEstate
		section(parent, "Real estate developments", 170)
		text(parent, "Build a tower or mall in four stages over several game days. Each stage pays labour in cash and uses concrete, lumber, steel, glass or electronics from your depot here. Crews can strike. Finished buildings earn rent.", 12, T.muted, SANS, 171)
		local n = 171
		for _, pj in ipairs((state.sky or {}).l or {}) do
			if pj.city == ci then
				n += 1
				local Tt = RE.TK[pj.k]
				local r = row(parent, n)
				local why = RE.Why(state, pj)
				if pj.done then
					text(r, ("%s %s · level %d · %s/hr rent%s"):format(Tt.i, Tt.n, pj.u or 0, money(RE.Paid(pj, state)), select(2, RE.Delays(pj)) >= 1 and (" · built with %d h of delays"):format(math.floor(select(2, RE.Delays(pj)) + 0.5)) or ""), 14, T.own, BOLD, 1)
				else
					local st = RE.Stages(pj)[pj.s]
					local extra = ""
					if why == "mats" then
						local q = RE.Quote(state, pj)
						local parts = {}
						for g, k in pairs(q.short) do
							table.insert(parts, ("%d %s"):format(k, string.lower(Data.Goods[g].name)))
						end
						extra = " · 🧱 needs " .. table.concat(parts, ", ")
					elseif why == "funds" then
						extra = " · 💰 needs " .. money(RE.Quote(state, pj).v)
					elseif why == "strike" then
						extra = " · 🪧 crews on strike"
					else -- web skyHtml WHY: rad, storm, or building
						extra = " · " .. RE.WHY[why]
					end
					if RE.Delays(pj) ~= "" then
						extra ..= " · delays: " .. RE.Delays(pj)
					end
					text(r, ("%s %s · %s %d%%%s"):format(Tt.i, Tt.n, st.n, math.floor(pj.p * 100), extra), 14, T.ink, BOLD, 1)
				end
				local br = buttonRow(r, 2)
				if pj.done and (pj.u or 0) < RE.U.max then
					pill(br, "Upgrade · " .. money(RE.UpCost(pj)), "chip", function()
						act("sky", "upg", pj.id)
					end)
				end
				if why == "strike" then
					pill(br, "Settle · " .. money(RE.Settle(pj)), "solid", function()
						act("sky", "settle", pj.id)
					end)
				end
				pill(br, "Sell · " .. money(RE.Val(pj, state)), "ghost", function()
					act("sky", "sell", pj.id)
				end)
			end
		end
		n += 1
		local br = buttonRow(parent, n)
		for _, Tt in ipairs(RE.T) do
			if (c.size or 3) >= Tt.min then
				pill(br, ("%s %s · %s"):format(Tt.i, Tt.n, money(RE.Cost(Tt, c))), "chip", function()
					act("sky", "start", Tt.k, ci)
				end)
			end
		end
	end
	if nShops > 0 then
		section(parent, "Open another", 200)
		do -- web sellAll: sell every business here (+50% of the manager's cost); tap twice to confirm
			local armed = sheetBody:GetAttribute("sellArm") == ci
			pill(buttonRow(parent, 200), armed and "Tap again to confirm sale" or ("Sell everything in " .. c.name), "ghost", function()
				if armed then
					sheetBody:SetAttribute("sellArm", nil)
					act("sellcity", ci)
				else
					sheetBody:SetAttribute("sellArm", ci)
					render()
				end
			end)
		end
	else
		section(parent, "Open a business in " .. c.name, 200)
	end
	for i, b in ipairs(Data.Biz) do
		local why = Retail.Block(b, c, ci, state)
		local p = Retail.XCost(b, c, state, ci)
		local est = Retail.Profit({ k = b.key, city = ci, level = 1 }, state, HQ.Mult(state, ci))
		local r = row(parent, 200 + i)
		text(r, b.name, 15, why ~= "" and T.muted or T.ink, BOLD, 1)
		text(r, b.desc, 12, T.muted, SANS, 2)
		text(r, ('<font color="#%s">%s%s/hr</font> at level 1 · payback %s%s'):format(est >= 0 and "4ade80" or "f87171", est >= 0 and "+" or "", money(est), est > 0 and (math.ceil(p / est) .. " h") or "never", why ~= "" and (" · " .. why) or ""), 12, T.muted, MONO, 3)
		if why == "" then
			pill(buttonRow(r, 4), "Buy " .. money(p), state.cash >= p and "solid" or "ghost", function()
				-- remember where the list was: the new shop adds a row above this list, so keep the Buy button under the finger
				sheetBody:SetAttribute("buyY", sheetBody.CanvasPosition.Y)
				sheetBody:SetAttribute("buyH", sheetBody.AbsoluteCanvasSize.Y)
				act("buyshop", b.key, ci)
			end)
			if Retail.Count(state, ci, b.key) == 0 then -- web data-rent: 20% fit-out now + hourly rent; ⚠ when rent exceeds Lv1 profit
				local fit, rn = Retail.Cost(b, c) * Retail.FIT, Retail.Rent(b, c, ci, state)
				pill(buttonRow(r, 4), ("Rent · %s + %s/hr%s"):format(money(fit), money(rn), rn > est and " ⚠" or ""), state.cash >= fit and "chip" or "ghost", function()
					act("rentshop", b.key, ci)
				end)
			end
			if Retail.Count(state, ci, b.key) > 0 then -- web buyN: +5 to +25
				local br5 = buttonRow(r, 5)
				for _, k in ipairs({ 5, 10, 15, 20, 25 }) do
					pill(br5, "+" .. k, "chip", function()
						act("buyshopn", b.key, ci, k)
					end)
				end
			end
		end
	end
end
roomUI.smPage = function(parent, ci) -- city sheet "Supermarket" tab: the whole store menu (web smkt panel)
	local c = Data.Cities[ci]
	local t = Supermarket.Lv(state, ci) > 0 and state.smkt and state.smkt[tostring(ci)]
	if t then
		local SM = Supermarket
		local tr = SM.TIER[t.tier]
		local on = SM.In(t)
		local function sm(a, x, y)
			return function()
				act("sm", ci, a, x, y)
			end
		end
		section(parent, ("🛒 %s · %d/%d goods on the shelves · %d/%d fixtures · sales ×%.2f"):format(tr.n, #on, SM.Slots(t), #(t.lay or {}), tr.fx, SM.Mult(state, ci)), 150)
		do -- web SM_TABS (Overview / Shelves / Staff / Upgrades / Marketing); the open tab lives on the module (client only)
			local tb = buttonRow(parent, 150)
			for _, k in ipairs({ { "ov", "Overview" }, { "sh", "Shelves" }, { "st", "Staff" }, { "up", "Upgrades" }, { "mk", "Marketing" } }) do
				local ne = k[1] == "sh" and #SM.Empty(t) or 0
				pill(tb, k[2] .. (ne > 0 and (" · " .. ne .. " empty") or ""), (SM.tab or "ov") == k[1] and "chipOn" or "chip", function()
					SM.tab = k[1]
					render()
				end)
			end
		end
		local rep = (SM.tab or "ov") == "ov" and t.rep[1]
		if (SM.tab or "ov") == "ov" then
			require(Shared:WaitForChild("LcUI")).Sm(parent, ci, t, { state = state, act = act, text = text, pill = pill, buttons = buttonRow, money = money, T = T, SANS = SANS, BOLD = BOLD, repaint = render })
		end
		if rep then text(parent, ("Last hour: %s units sold · rival %s takes %d%% · loyalty members %d%%%s"):format(rep and rep.u or 0, SM.Rival(ci).n, math.floor(t.rv * 100), math.floor(t.mem * 100), rep and rep.ab > 0 and (" · auto-buy " .. money(rep.ab)) or ""), 12, T.muted, SANS, 151) end
		local r1 = buttonRow(parent, 152)
		local nx = SM.TIER[t.tier + 1]
		if nx and SM.tab == "up" then
			pill(r1, ("Upgrade to %s · %s"):format(nx.n, money(nx.up * Economy.PRICE[c.size or 3])), "solid", sm("tier"))
		end
		if SM.tab == "mk" then pill(r1, "📣 Flyer · " .. money(SM.PROMO_FEE * Economy.PRICE[c.size or 3]), "chip", sm("promo"))
		pill(r1, t.loy and "✓ Loyalty card" or "Start loyalty card", t.loy and "chipOn" or "chip", sm("loy"))
		pill(r1, t.sb and "✓ Store brand" or ("Store brand · " .. money(SM.SB_FEE * Economy.PRICE[c.size or 3])), t.sb and "chipOn" or "chip", sm("sb")) end
		local r2 = buttonRow(parent, 153)
		for i, m in ipairs(SM.tab == "mk" and SM.MK or {}) do
			pill(r2, m.n .. " prices", t.mk == i and "chipOn" or "chip", sm("mk", i))
		end
		local r3 = buttonRow(parent, 154)
		for _, j in ipairs(SM.tab == "st" and SM.JOB or {}) do
			pill(r3, ("− %s"):format(j.n), "ghost", sm("staff", j.k, -1))
			pill(r3, ("%s: %d +"):format(j.n, t.st[j.k] or 0), "chip", sm("staff", j.k, 1))
			-- staff skill (web smSkFx / smTrainFee): stars and a Train button
			pill(r3, SM.SL(t, j.k) >= SM.SLMAX and (string.rep("★", SM.SL(t, j.k)) .. " Max level") or ("%s Train %s"):format(string.rep("★", SM.SL(t, j.k)) .. string.rep("☆", SM.SLMAX - SM.SL(t, j.k)), money(SM.TrainFee(t, j.k, Economy.PRICE[c.size or 3]))), (SM.SL(t, j.k) < SM.SLMAX and (t.st[j.k] or 0) > 0) and "chip" or "ghost", sm("train", j.k))
		end
		if SM.tab == "st" then text(parent, ("Now: cashiers %s · stockers %s · security %s · manager %s"):format(SM.SkFx("cash", SM.SL(t, "cash")), SM.SkFx("stock", SM.SL(t, "stock")), SM.SkFx("sec", SM.SL(t, "sec")), SM.SkFx("mgr", SM.SL(t, "mgr"))), 12, T.muted, SANS, 154) end
		local r4 = buttonRow(parent, 155)
		for _, ad in ipairs(SM.tab == "up" and SM.ADD or {}) do
			pill(r4, t.add[ad.k] and ("✓ " .. ad.n) or (ad.n .. " · " .. money(ad.cost * Economy.PRICE[c.size or 3])), t.add[ad.k] and "chipOn" or "chip", sm("add", ad.k))
		end
		pill(buttonRow(parent, 150), "🚶 Walk into the store · 🔨 build mode", "solid", function()
			Interior.smCity = ci
			require(Shared:WaitForChild("SmStore")).Prep(Interior, ci)
			enterRoom("sm", "🛒 " .. tr.n .. " · " .. c.name)
		end)
		if SM.tab == "sh" then
		-- fixtures (web SM_FX), as a list: buy, sell (50% of what you paid back), tap a good on a fixture to take it off
		text(parent, ("Fixtures (%d/%d). Cold goods sell at 60%% outside a fridge or freezer; an end-cap gives +15%%, a produce stand +10%% to fruit, veg and bread:"):format(#(t.lay or {}), tr.fx), 12, T.muted, SANS, 156)
		local rf = buttonRow(parent, 157)
		for _, k in ipairs(SM.FXK) do
			pill(rf, ("%s %s · %s"):format(SM.FX[k].ic, SM.FX[k].n, money(SM.FxCost(ci, k))), #(t.lay or {}) < tr.fx and "chip" or "ghost", sm("fxbuy", k))
		end
		for _, f in ipairs(t.lay or {}) do
			local rr = buttonRow(parent, 158)
			pill(rr, ("%s %s #%d"):format(SM.FX[f.k].ic, SM.FX[f.k].n, f.i), "ghost", nil)
			for j, g in ipairs(f.g) do
				pill(rr, g and (Data.Goods[g].name .. ((SM.COLD[g] and SM.FX[f.k].cold ~= SM.COLD[g]) and (" ⚠ needs " .. (SM.COLD[g] == "f" and "fridge" or "freezer")) or "") .. " ×") or "empty", g and "chipOn" or "ghost", g and sm("slot", f.i, j) or nil)
			end
			pill(rr, ("Sell · %s"):format(money(math.floor(SM.FxCost(ci, f.k) * SM.FX_REFUND + 0.5))), "ghost", sm("fxsell", f.i))
		end
		text(parent, "Goods (tap to put on the best free fixture slot or take off sale; ⟳ = auto-buy at market +5% when the depot runs out):", 12, T.muted, SANS, 168)
		local r5 = buttonRow(parent, 169)
		for _, g in ipairs(SM.G) do
			if Data.Goods[g] then
				local isOn = table.find(t.ls, g) ~= nil
				pill(r5, ("%s%s"):format(Data.Goods[g].name, isOn and (" " .. math.floor(t.sh[g] or 0)) or ""), isOn and "chipOn" or "chip", sm("good", g))
				if isOn then
					pill(r5, t.ab[g] and "⟳ on" or "⟳", t.ab[g] and "chipOn" or "ghost", sm("ab", g))
					-- web keep-at target: tap cycles off -> half shelf -> full shelf
					pill(r5, "keep " .. (SM.KeepT(state, ci, t, g) > 0 and SM.KeepT(state, ci, t, g) or "off"), SM.KeepT(state, ci, t, g) > 0 and "chipOn" or "ghost", sm("keep", g, SM.KeepT(state, ci, t, g) <= 0 and math.floor(SM.Cap(state, ci, t) / 2) or SM.KeepT(state, ci, t, g) < SM.Cap(state, ci, t) and SM.Cap(state, ci, t) or 0))
				end
			end
		end
		do -- web kmax, the daily auto-buy limit (t.cap / t.abd) and the empty-shelf alert (smEmpty / smEmptyLoss)
			local r6 = buttonRow(parent, 169)
			pill(r6, "Keep all at max", "chip", sm("kmax"))
			pill(r6, ("Auto-buy limit %s/day (spent %s) ÷2"):format(money(t.cap or 0), money((t.abd or {}).v or 0)), "chip", sm("cap", math.floor((t.cap or 0) / 2)))
			pill(r6, "×2", "chip", sm("cap", math.max(1000, (t.cap or 0) * 2)))
			local em = SM.Empty(t)
			if #em > 0 then
				text(parent, ("⚠ %d on-sale goods have empty shelves: about %d%% of sales lost. Set keep-at targets or hire a store manager to refill from the depot."):format(#em, SM.EmptyLoss(t)), 12, T.bad, BOLD, 169)
			end
		end
		end
	end
end
-- City sheet Land tab: buy zoned plots, build on them (LAND / ZONE / plotPrice).
local landZone = "farm"
local function landShop(parent, ci)
	local c = Data.Cities[ci]
	local chips = buttonRow(parent, 1)
	for _, z in ipairs(Economy.ZONES) do
		pill(chips, Economy.ZONE[z].n, z == landZone and "chipOn" or "chip", function()
			landZone = z
			render()
		end)
	end
	local Z = Economy.ZONE[landZone]
	text(parent, ("%s Land here is %s a hectare."):format(Z.d, money(Economy.HaPrice(c) * Z.pm)), 12, T.muted, SANS, 2)
	for i, k in ipairs(Economy.SIZES) do
		local L, p = Economy.LAND[k], Economy.PlotPrice(c, landZone, k)
		local r = row(parent, 2 + i)
		text(r, ("%s · %d ha"):format(L[1], L[2]), 14, T.ink, BOLD, 1)
		text(r, L[2] > 2 and "Unregistered land only works 2 ha. Register it at your HQ to use it all." or "Works fully without registering.", 12, T.muted, SANS, 2)
		local lr = buttonRow(r, 3)
		pill(lr, "Buy " .. money(p), state.cash >= p and "solid" or "ghost", function()
			act("buyplot", ci, landZone, k)
		end)
		pill(lr, ("Rent %s/hr"):format(money(p * Economy.RENT)), "chip", function()
			act("leaseland", ci, landZone, k)
		end)
	end
	local n = 0
	for _, pl in ipairs(state.plots or {}) do
		if pl.city == ci then
			n += 1
			if n == 1 then
				section(parent, "Your empty land here", 20)
			end
			local PZ, L = Economy.ZONE[pl.zone], Economy.LAND[pl.size]
			local r = row(parent, 20 + n)
			text(r, ("%s · %s %d ha%s"):format(PZ.n, L[1], L[2], pl.lease and (" · rented " .. money(Economy.PlotPrice(c, pl.zone, pl.size) * Economy.RENT) .. "/hr") or ""), 14, T.ink, BOLD, 1)
			local br = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }, r)
			hlist(br, 6):FindFirstChildOfClass("UIListLayout").Wraps = true
			for _, op in ipairs(Data.Ops) do
				if PZ.cats[op.cat] and not (pl.zone == "mine" and op.deposit and not Economy.HasDeposit(c, op.deposit)) and not (op.tech and not Research.Has(state, op.tech)) then
					local cost = math.floor(op.cost * L[2] + 0.5)
					pill(br, ("%s %s"):format(op.name, money(cost)), state.cash >= cost and "chip" or "ghost", function()
						act("buildsite", pl.id, op.key)
					end)
				end
			end
			local er = buttonRow(r, 4)
			if pl.lease then
				pill(er, "Buy land " .. money(Economy.PlotPrice(c, pl.zone, pl.size)), "chip", function()
					act("ownland", pl.id)
				end)
			end
			pill(er, pl.lease and "End lease" or "Sell land", "ghost", function()
				act("sellplot", pl.id)
			end)
		end
	end
end
-- Land tab = web Production dashboard (Shared/ProdDash.lua); the plot shop opens from its "Buy land" button.
local function landPage(parent, ci)
	local PD = require(Shared:WaitForChild("ProdDash"))
	local kit -- web pdOpen: the Production dashboard opens in its own window (data-pd="tog")
	kit = { get = function() return state end, act = act, money = money, make = make, text = text, pill = pill, buttons = buttonRow, T = T, SANS = SANS, BOLD = BOLD, vlist = vlist,
		shop = function(p, order)
			local box = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, p)
			vlist(box, 6)
			landShop(box, ci)
		end,
		depot = function()
			PD.Close()
			selectedCity, sheetMode, cityTab = ci, "city", "Depot"
			sheet.Visible = true
			render()
		end }
	local b = pill(buttonRow(parent, 0), ("📊 Production dashboard · %s"):format(Data.Cities[ci].name), "solid", function()
		PD.Open(kit, ci)
	end)
	PD.lastKit = kit
	b.Size = UDim2.new(1, 0, 0, 38)
	b.AutomaticSize = Enum.AutomaticSize.None
	b.TextSize = 15
	landShop(parent, ci)
	local mine = false
	for _, x in ipairs(state.biz) do
		if x.city == ci then
			mine = true
		end
	end
	if mine then
		section(parent, "Your land here", 60)
		local holder = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 61 }, parent)
		vlist(holder, 8)
		bizList(holder, ci)
	end
	pcall(function() -- web marketHtml: NPC listings (Shared/NpcMkt.lua), then gxHtml: goods other players list in this city (Shared/PMarket.lua CityRows)
		require(Shared:WaitForChild("NpcMkt")).CityRows(parent, { section = section, row = row, text = text, pill = pill, buttons = buttonRow, act = act, repaint = render, T = T, SANS = SANS, BOLD = BOLD, money = money, make = make }, 64, state, ci)
		require(Shared:WaitForChild("PMarket")).CityRows(parent, { section = section, row = row, text = text, pill = pill, buttons = buttonRow, act = act, repaint = render, T = T, SANS = SANS, make = make }, 70, state, ci)
	end)
end

local itemModels = RS:FindFirstChild("ItemModels")
local function itemPreview(parent, good)
	local src = itemModels and itemModels:FindFirstChild(good)
	if not src then
		return
	end
	local vp = make("ViewportFrame", { Size = UDim2.new(0, 56, 0, 56), BackgroundTransparency = 1, LayoutOrder = 0 }, parent)
	local m = src:Clone()
	m.Parent = vp
	local cf, size
	if m:IsA("Model") then
		cf, size = m:GetBoundingBox()
	else
		cf, size = m.CFrame, m.Size
	end
	local cam = make("Camera", { FieldOfView = 40 }, vp)
	vp.CurrentCamera = cam
	cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(1, 0.7, 1).Unit * size.Magnitude * 1.4, cf.Position)
end

local depotMode = "Stock"
local sendVeh, sendTo, sendGood = nil, nil, nil
local function fleetSection(parent, ci, order)
	local c = Data.Cities[ci]
	do
		-- web fxCard: freight network (reputation, fuel price index, fleet upkeep)
		local fx = type(state.fx) == "table" and state.fx or {}
		local tr = Fleet.Tier(state)
		local nx = Fleet.FXT[tr.i + 1]
		local tons = tonumber(fx.tons) or 0
		local W = Fleet.FuelWalk(Fleet.GameDay())
		local fm = Fleet.FuelM()
		local up, wn = 0, 0
		for _, v in ipairs(state.fleet or {}) do
			up += Fleet.Upkeep(v)
			if Fleet.Cond(v) < 40 then
				wn += 1
			end
		end
		section(parent, "Freight network · " .. tr.n, order + 48)
		local r = row(parent, order + 49)
		text(r, ("Reputation · %s t hauled%s"):format(qty(tons), nx and (" · " .. qty(nx.t - tons) .. " t to " .. nx.n) or " · top tier"), 14, T.ink, BOLD, 1)
		text(r, (tr.i > 1 and ("Perks: hire fees -%d%% · +%d shipment slots · service -%d%%"):format(math.floor(tr.disc * 100 + 0.5), tr.jobs, math.floor(tr.sv * 100 + 0.5)) or "Haul goods with your own vehicles to earn perks") .. (nx and (" · next: fees -%d%%, +%d slots"):format(math.floor(nx.disc * 100 + 0.5), nx.jobs) or ""), 12, T.muted, SANS, 2)
		local band = fm < 0.85 and "cheap" or fm < 1.2 and "normal" or fm < 1.6 and "high" or "very high"
		local spark = {}
		for i = math.max(1, #W.h - 23), #W.h do -- web fxSpark: 24 points
			table.insert(spark, ("%.2f"):format(W.h[i]))
		end
		text(r, ("Fuel price index %.2fx%s · fuel is %s · applies to running costs and part of hire fees"):format(fm, W.ev and (W.ev.up and " · SPIKE" or " · CRASH") or "", band), 13, W.ev and (W.ev.up and T.bad or T.good) or T.ink, BOLD, 3)
		text(r, "Last days: " .. table.concat(spark, " "), 11, T.muted, MONO, 4)
		text(r, ("Fleet upkeep %s per game day · %s paid so far · %s on service"):format(money(up), money(tonumber(fx.paid) or 0), money(tonumber(fx.svc) or 0)), 12, T.muted, SANS, 5)
		if wn > 0 then
			text(r, ("%d vehicle%s below 40%% condition: breakdown risk"):format(wn, wn > 1 and "s" or ""), 12, T.bad, BOLD, 6)
			pill(buttonRow(r, 7), "Service all", "chip", function()
				act("vsvcall")
			end)
		end
		pill(buttonRow(r, 8), "Max upgrades on all trucks", "chip", function() -- web fupMaxAll
			act("vupall")
		end)
	end
	section(parent, "Vehicles here", order)
	local n = 0
	for _, v in ipairs(state.fleet or {}) do
		local V = Fleet.ByKey[v.type]
		if v.city == ci or (v.arr and v.dest == ci) then
			n += 1
			local r = row(parent, order + n)
			if v.arr then
				text(r, ("%s #%d · arriving in %.1f h%s"):format(V.name, v.id, math.max(0, v.arr - os.time()) / 3600, v.cargo and (" with " .. math.floor(v.cargo.q) .. " " .. Data.Goods[v.cargo.g].name) or ""), 14, T.muted, BOLD, 1)
			else
				text(r, ("%s #%d · %s t · %d km/day · %d%% condition%s"):format(V.name, v.id, math.floor(Fleet.CapU(v, "steel", state) * Fleet.Tpu("steel")), math.floor(V.spd * Fleet.M(v, "spd") + 0.5), math.floor(Fleet.Cond(v)), v.route and (" · route " .. Data.Goods[v.route.g].name .. " to " .. Data.Cities[v.route.to].name .. (Fleet.RouteWhy(state, v) and (" · " .. Fleet.RouteWhy(state, v)) or "")) or ""), 14, Fleet.Cond(v) < 40 and T.bad or T.ink, BOLD, 1)
				local br = buttonRow(r, 2)
				-- web vsvc: service back to 100% (the server prices it)
				local fee = Fleet.Fee(state, v)
				if fee > 0 then
					pill(br, "Service " .. money(fee), state.cash >= fee and "chip" or "ghost", function()
						act("vsvc", v.id)
					end)
				end
				pill(br, sendVeh == v.id and "Cancel" or "Ship", "solid", function()
					sendVeh = sendVeh ~= v.id and v.id or nil
					sendTo, sendGood = nil, nil
					render()
				end)
				if v.route then
					pill(br, "Stop route", "chip", function()
						act("stoproute", v.id)
					end)
				end
				-- web vsell: only when parked, empty and idle; tap twice to sell (the server re-checks and prices it)
				if Fleet.SellOk(v) then
					local armed = false
					local sb
					sb = pill(br, "Sell " .. money(Fleet.SellP(v)), "ghost", function()
						if not armed then
							armed = true
							sb.Text = "Tap again: sell " .. money(Fleet.SellP(v))
							return
						end
						act("sellveh", v.id)
					end)
				end
				-- web fupCell: Engine tuning and Reinforced chassis, one level or Max (as many as the cash covers)
				for ui, k in ipairs(Fleet.FUPK) do
					local F, l = Fleet.FUP[k], Fleet.Lv(v, k)
					local mx = l >= F.max
					text(r, ("%s · Lv %d/%d · +%d%%%s"):format(F.n, l, F.max, math.floor(F.per * l * 100 + 0.5), mx and "" or (", next +" .. math.floor(F.per * (l + 1) * 100 + 0.5) .. "%")), 12, T.muted, BOLD, 9 + ui * 2)
					if not mx then
						local ur = buttonRow(r, 10 + ui * 2)
						pill(ur, "Upgrade · " .. money(Fleet.UpCost(v, k)), "chip", function()
							act("vup", v.id, k)
						end)
						if F.max - l > 1 then
							pill(ur, "Max · " .. money(Fleet.UpMaxCost(v, k)), "chip", function()
								act("vupmax", v.id, k)
							end)
						end
					end
				end
				if sendVeh == v.id then
					text(r, "Destination", 12, T.muted, BOLD, 3)
					local list = {}
					for di, d in ipairs(Data.Cities) do
						if Fleet.CanGo(v, ci, di) then
							table.insert(list, { di, Fleet.Km(c, d) })
						end
					end
					table.sort(list, function(a, b)
						return a[2] < b[2]
					end)
					local dr = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4 }, r)
					hlist(dr, 6):FindFirstChildOfClass("UIListLayout").Wraps = true
					for i = 1, math.min(16, #list) do
						local di = list[i][1]
						pill(dr, ("%s %dkm"):format(Data.Cities[di].name, list[i][2]), sendTo == di and "chipOn" or "chip", function()
							sendTo = di
							render()
						end)
					end
					text(r, "Cargo", 12, T.muted, BOLD, 5)
					local gr = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 6 }, r)
					hlist(gr, 6):FindFirstChildOfClass("UIListLayout").Wraps = true
					pill(gr, "Empty", sendGood == nil and "chipOn" or "chip", function()
						sendGood = nil
						render()
					end)
					for g, q in pairs(Fleet.Inv(state, ci)) do
						if q >= 1 and Data.Goods[g] then
							pill(gr, ("%s (%d)"):format(Data.Goods[g].name, math.min(q, Fleet.CapU(v, g, state))), sendGood == g and "chipOn" or "chip", function()
								sendGood = g
								render()
							end)
						end
					end
					if sendTo then
						local q = sendGood and math.min(Fleet.CapU(v, sendGood, state), Fleet.Inv(state, ci)[sendGood] or 0) or 0
						local km = Fleet.Km(c, Data.Cities[sendTo])
						local fuel = Fleet.Fuel(v, km, q * (sendGood and Fleet.Tpu(sendGood) or 0), state, ci, sendTo)
						text(r, ("%.1f h trip · fuel %s%s"):format(Fleet.LegSec(v, ci, sendTo, state) / 3600, money(fuel), HQ.Ship(state, ci, sendTo) < 1 and " (HQ link −25%)" or ""), 12, T.ink, MONO, 7)
						local gb = buttonRow(r, 8)
						pill(gb, "Go", "solid", function()
							act("sendveh", v.id, sendTo, sendGood)
							sendVeh = nil
						end)
						if sendGood then
							pill(gb, "Repeat as route", "chip", function()
								act("route", v.id, sendTo, sendGood)
								sendVeh = nil
							end)
						end
					end
				end
			end
		end
	end
	if n == 0 then
		text(parent, "No vehicles here.", 13, T.muted, SANS, order + 1)
	end
	section(parent, "Buy vehicles", order + 50)
	for i, V in ipairs(Data.Veh) do
		local r = row(parent, order + 50 + i)
		text(r, ("%s · %s t · %d km/h"):format(V.name, V.cap, V.spd), 14, T.ink, BOLD, 1)
		local br = buttonRow(r, 2)
		pill(br, "Buy " .. money(V.cost), state.cash >= V.cost and "solid" or "ghost", function()
			act("buyveh", V.key, ci, 1)
		end)
		pill(br, "×5", "chip", function()
			act("buyveh", V.key, ci, 5)
		end)
	end
end

local function depotList(parent, cityIndex)
	if not cityIndex then
		section(parent, "Stock by city", 1)
		local any = false
		for ci, inv in pairs(state.inv or {}) do
			local t, n = 0, 0
			for g, q in pairs(inv) do
				t += Economy.SellPrice(g, Data.Cities[tonumber(ci)]) * q
				n += 1
			end
			if n > 0 then
				any = true
				local r = row(parent, 2)
				text(r, ("%s · %d goods · %s"):format(Data.Cities[tonumber(ci)].name, n, money(t)), 14, T.ink, BOLD, 1)
				pill(buttonRow(r, 2), "Open depot", "chip", function()
					selectedCity = tonumber(ci)
					sheetMode = "city"
					cityTab = "Depot"
					sheet.Visible = true
					render()
				end)
			end
		end
		if not any then
			text(parent, "Your depots are empty.", 13, T.muted, SANS, 3)
		end
		return
	end
	local chips = buttonRow(parent, 1)
	for _, m in ipairs({ { "Stock", "My stock" }, { "Buy", "Buy inputs" }, { "Fleet", "Vehicles" }, { "Hire", "Hire a carrier" }, { "Center", "Logistics center" } }) do
		pill(chips, m[2], depotMode == m[1] and "chipOn" or "chip", function()
			depotMode = m[1]
			render()
		end)
	end
	local city = Data.Cities[cityIndex]
	if not Fleet.HasWh(state, cityIndex) then
		section(parent, "No depot in " .. city.name, 2)
		text(parent, "Open a depot to store goods here: 400 t of space to start, and you can expand it. Buying or renting land here, or a delivery arriving, opens one for free.", 13, T.muted, SANS, 3)
		pill(buttonRow(parent, 4), ("Open depot · %s"):format(money(Fleet.WhCost(cityIndex))), "solid", function()
			act("whbuy", cityIndex)
		end)
		if depotMode == "Fleet" then
			fleetSection(parent, cityIndex, 5)
		end
		return
	end
	local inv = Fleet.Inv(state, cityIndex)
	do
		local cap, used = Fleet.Cap(state, cityIndex), Fleet.Stored(state, cityIndex)
		local r = row(parent, 2)
		text(r, ("Depot · %d t / %d t (%d%%)"):format(math.floor(used), math.floor(cap), math.floor(cap > 0 and used / cap * 100 or 0)), 14, T.ink, BOLD, 1)
		local br = buttonRow(r, 2)
		pill(br, ("Expand x2 · %s"):format(money(Fleet.WhUp(state, cityIndex))), "chip", function()
			act("whup", cityIndex)
		end)
		pill(br, ("Sell · %s"):format(money(Fleet.WhSell(state, cityIndex))), "chip", function()
			act("whsell", cityIndex)
		end)
	end
	if depotMode == "Fleet" then
		fleetSection(parent, cityIndex, 2)
	elseif depotMode == "Center" then
		local L = LC.Get(state, cityIndex)
		if not L then
			section(parent, "Logistics center", 3)
			text(parent, "A second, much bigger store: 2,000 t per level, no level cap. Trucks, ships, planes and carriers unload into it first, and you can sell straight from it. Perishables spoil without cold storage, and thieves strike now and then.", 12, T.muted, SANS, 4)
			pill(buttonRow(parent, 5), "Open logistics center · " .. money(LC.Cost(cityIndex)), "solid", function()
				act("lcbuy", cityIndex)
			end)
		else
			local cap, used = LC.Cap(state, cityIndex), LC.Used(state, cityIndex)
			local r = row(parent, 3)
			text(r, ("Logistics center Lv %d · %d t / %d t"):format(L.lv, math.floor(used), math.floor(cap)), 14, T.ink, BOLD, 1)
			Interior.lcLv = L.lv
			Interior.lcCity = cityIndex
			enterBtn(r, 6, "📦 Enter logistics center", "lc", "📦 Logistics center · " .. Data.Cities[cityIndex].name)
			local br = buttonRow(r, 2)
			pill(br, "📍 Move", "ghost", function() -- web lcmove: pick a new spot in the city's streets
				require(Shared:WaitForChild("ShopPos")).Start({ id = "lc:" .. cityIndex, city = cityIndex, lc = true }, act, showToast)
			end)
			pill(br, "Expand · " .. money(LC.UpCost(cityIndex, L.lv)), "chip", function()
				act("lcup", cityIndex)
			end)
			pill(br, L.rx == false and "Receiving off" or "Receiving on", L.rx == false and "chip" or "chipOn", function()
				act("lcflag", cityIndex, "rx")
			end)
			pill(br, L.ax and "Auto-expand on" or "Auto-expand off", L.ax and "chipOn" or "chip", function()
				act("lcflag", cityIndex, "ax")
			end)
			pill(br, used >= 0.05 and "Sell (empty it first)" or ("Sell center · " .. money(LC.SellV(state, cityIndex))), "ghost", function()
				act("lcsell", cityIndex)
			end)
			local ur = buttonRow(parent, 4)
			for _, u in ipairs(LC.UPG) do
				local t = L.upg[u.k] or 0
				if t < u.max then
					pill(ur, ("%s · %s"):format(u.n, money(LC.UpgCost(cityIndex, u.k, t))), "chip", function()
						act("lcupg", cityIndex, u.k)
					end)
				else
					pill(ur, "✓ " .. u.n, "chipOn", function() end)
				end
			end
			pcall(function() -- web LCVEH: ride-on vehicles for the walk-in center
				local vr = buttonRow(parent, 5)
				for _, v in ipairs(LC.VEH) do
					local own = type(L.veh) == "table" and table.find(L.veh, v.k)
					pill(vr, own and ((L.ride == v.k and "✓ " or "") .. v.e .. " " .. v.n) or (v.e .. " " .. v.n .. " · " .. money(LC.VehCost(cityIndex, v.k))), L.ride == v.k and "chipOn" or "chip", function()
						act("lcveh", cityIndex, own and "ride" or "buy", (own and L.ride == v.k) and "" or v.k)
					end)
				end
			end)
			local n = 5
			for _, g in ipairs(LC.Order(state, cityIndex)) do
				local q = L.inv[g]
				n += 1
				local rr = row(parent, n)
				text(rr, ("%s · %s in center"):format(Data.Goods[g] and Data.Goods[g].name or g, qty(q)), 14, T.ink, BOLD, 1)
				local b2 = buttonRow(rr, 2)
				pill(b2, "To depot", "chip", function()
					act("lcmove", cityIndex, g, "out")
				end)
				-- web Warehouse Manager keep-at target: tap keeps today's amount, tap again clears it
				pill(b2, (L.keep or {})[g] and ("Keep " .. qty(L.keep[g]) .. " ×") or "Keep at this level", (L.keep or {})[g] and "chipOn" or "chip", function()
					act("lckeep", cityIndex, g, (L.keep or {})[g] and 0 or math.floor(q))
				end)
				if Data.Goods[g] and not Data.Goods[g].gov then -- web lcSell: 25% or all, at the live price
					pill(b2, "Sell 25%", "chip", function()
						act("lcmove", cityIndex, g, "sell", 0.25)
					end)
					pill(b2, "Sell all · " .. money(Economy.SellPrice(g, city, state) * q), "solid", function()
						act("lcmove", cityIndex, g, "sell", 1)
					end)
				else
					text(rr, "Can't be sold here", 12, T.muted, SANS, 3)
				end
			end
			for g, q in pairs(inv) do
				if q >= 1 and Data.Goods[g] then
					n += 1
					local rr = row(parent, n)
					text(rr, ("%s · %s in depot"):format(Data.Goods[g].name, qty(q)), 13, T.muted, SANS, 1)
					pill(buttonRow(rr, 2), "Move into center", "chip", function()
						act("lcmove", cityIndex, g, "in")
					end)
				end
			end
			-- web lcMkt: lots listed on the player market ship out of this center
			do
				local mk = LC.Mkt(state, cityIndex)
				n += 1
				section(parent, ("On the player market · %d listing%s"):format(#mk, #mk == 1 and "" or "s"), n)
				if #mk == 0 then
					n += 1
					text(parent, "Nothing listed. Post listings from the Market tab: they ship out of this center.", 12, T.muted, SANS, n)
				end
				for _, m in ipairs(mk) do
					n += 1
					text(parent, ("%s · %s left · %s · asking %s"):format(Data.Goods[m.g] and Data.Goods[m.g].name or tostring(m.g), qty(m.q), m.w, money(m.p or 0)), 12, T.ink, SANS, n)
				end
			end
			-- web lcRep report (ocBody "rp"): today and yesterday
			n += 1
			section(parent, "Daily report", n)
			for _, R in ipairs({ { "Today", type(L.rep) == "table" and L.rep.d == (state.days or 0) and L.rep or nil }, { "Yesterday", type(L.prev) == "table" and L.prev or nil } }) do
				n += 1
				local x = R[2]
				if x then
					text(parent, ("%s (day %d) · sold %s · spoiled -%s · stolen -%s · net %s"):format(R[1], x.d or 0, money(x.sold or 0), money(x.sp or 0), money(x.th or 0), money((x.sold or 0) + (x.ship or 0) + (x.job or 0) - (x.sp or 0) - (x.th or 0))), 12, T.ink, MONO, n)
				else
					text(parent, R[1] .. " · no data yet", 12, T.muted, SANS, n)
				end
			end
			-- web staff, contracts, docks, center orders and lcLog activity (Shared/LcUI.lua, lazily required)
			require(Shared:WaitForChild("LcUI")).Render(parent, cityIndex, n, { state = state, act = act, text = text, pill = pill, section = section, buttons = buttonRow, money = money, T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, repaint = render })
		end
	elseif depotMode == "Hire" then
		-- web TPOL / txHubCard: this city's hub picks which contract offers auto-dispatch takes (never changes their pay)
		if table.find(Logistics.Hubs(state), cityIndex) then
			local hasD = Logistics.Lvl(state, "dispatch") > 0
			local pol = Logistics.HubPol(state, cityIndex)
			section(parent, "Auto-dispatch · " .. (Logistics.TPOLK[pol] or "Manual only"), 990)
			text(parent, hasD and ((state.logi or {}).auto ~= false and "Takes offers by this policy when trucks are free." or "Master switch is off (Freight app).") or "Buy Dispatch software in the Freight app to unlock.", 12, T.muted, SANS, 991)
			local pr = buttonRow(parent, 992)
			for _, p in ipairs(Logistics.TPOL) do
				pill(pr, p[2], pol == p[1] and "chipOn" or (hasD and "chip" or "ghost"), function()
					if hasD then
						act("hubpol", cityIndex, p[1])
					end
				end)
			end
			do -- web txHubCard: trucks reserved for this hub and its "most at once" limit (Logistics.SetRes)
				local h = Logistics.HB(state, cityIndex)
				local rr = buttonRow(parent, 993)
				pill(rr, ("Reserved for this hub: %d · room now %d"):format(h.res or 0, Logistics.Room(state, cityIndex)), "ghost", nil)
				pill(rr, "−", "chip", function() act("hubres", cityIndex, "res", -1) end)
				pill(rr, "+", "chip", function() act("hubres", cityIndex, "res", 1) end)
				pill(rr, (h.cap or 0) > 0 and ("Most at once: %d"):format(h.cap) or "Most at once: no limit", "ghost", nil)
				pill(rr, "−", "chip", function() act("hubres", cityIndex, "cap", -1) end)
				pill(rr, "+", "chip", function() act("hubres", cityIndex, "cap", 1) end)
			end
		end
		section(parent, "Hire a logistics company", 3)
		text(parent, ("Rival carriers move your goods to any city where you have a depot, even overseas, without owning vehicles. Lost shipments are refunded. Fees follow the fuel index (%.2fx)%s · %d/%d shipments in flight."):format(Fleet.FuelM(), Fleet.Tier(state).disc > 0 and (" less your " .. Fleet.Tier(state).n .. " discount of " .. math.floor(Fleet.Tier(state).disc * 100 + 0.5) .. "%") or "", #(state.hired or {}), Fleet.SlotCap(state)), 12, T.muted, SANS, 4)
		local goods, dests = {}, {}
		for g, n in pairs(inv) do
			if n >= 1 and Data.Goods[g] then
				table.insert(goods, g)
			end
		end
		table.sort(goods)
		for ci in pairs(state.wh or {}) do
			if tonumber(ci) ~= cityIndex then
				table.insert(dests, tonumber(ci))
			end
		end
		table.sort(dests)
		if #goods == 0 or #dests == 0 then
			text(parent, #dests == 0 and "Open a depot in another city to ship there." or "Nothing in this depot to ship.", 13, T.muted, SANS, 5)
		else
			if not table.find(goods, hireG) then
				hireG = goods[1]
			end
			if not table.find(dests, hireTo) then
				hireTo = dests[1]
			end
			local gr = buttonRow(parent, 5)
			for _, g in ipairs(goods) do
				pill(gr, ("%s (%s)"):format(Data.Goods[g].name, qty(inv[g])), hireG == g and "chipOn" or "chip", function()
					hireG = g
					render()
				end)
			end
			local dr = buttonRow(parent, 6)
			for _, ci in ipairs(dests) do
				pill(dr, Data.Cities[ci].name, hireTo == ci and "chipOn" or "chip", function()
					hireTo = ci
					render()
				end)
			end
			local q = math.floor(inv[hireG])
			for i, rv in ipairs(Retail.RIVALS) do
				local Q = Logistics.Quote(state, i, cityIndex, hireTo, q, hireG)
				local r = row(parent, 6 + i)
				text(r, ("%s · %s"):format(rv.n, money(Q.price)), 14, T.ink, BOLD, 1)
				text(r, ("%s · %d min · %d%% reliable · all %d units"):format(Q.sea and "🚢 by sea" or "🚚 by road", math.ceil(Q.sec / 60), math.floor(Q.rel * 100), q), 12, T.muted, SANS, 2)
				pill(buttonRow(r, 3), "Hire", state.cash >= Q.price and "solid" or "ghost", function()
					act("hire", i, cityIndex, hireTo, hireG, q)
				end)
			end
		end
	elseif depotMode == "Stock" then
		section(parent, ("Depot in %s · %s t stored"):format(city.name, math.floor(Fleet.Stored(state, cityIndex))), 2)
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
			text(parent, "Empty. Businesses in this city fill it every game day; vehicles bring goods from other cities.", 13, T.muted, SANS, 3)
		end
		for i, g in ipairs(keys) do
			local n = inv[g]
			local r = row(parent, 3 + i)
			itemPreview(r, g)
			text(r, ("%s · %s"):format(Data.Goods[g].name, qty(n)), 15, T.ink, BOLD, 1)
			if Data.Goods[g].gov then -- web govOK: fixed price to government buyers (size 4+, Defense contractor licence, HQ)
				text(r, require(Shared:WaitForChild("Sites")).GovWhy(state, g, cityIndex) or ("Government buyers pay %s each · %s total"):format(money(Data.Goods[g].price), money(Data.Goods[g].price * n)), 12, T.muted, SANS, 2)
			else -- web sellGood: × siteLaw (tariff law, war) on the sale price
				text(r, ("%s each in %s · %s total"):format(money(Economy.SellPrice(g, city, state) * Gov.SiteLaw(state, city)), city.name, money(Economy.SellPrice(g, city, state) * Gov.SiteLaw(state, city) * n)), 12, T.muted, SANS, 2)
			end
			local br = buttonRow(r, 3)
			pill(br, "Sell all", "solid", function()
				act("sell", g, n, cityIndex)
			end)
			local on = ((state.auto or {})[tostring(cityIndex)] or {})[g]
			pill(br, on and "Auto-sell on (−3%)" or "Auto-sell off", on and "chipOn" or "chip", function()
				act("autosell", g, not on, cityIndex)
			end)
		end
	else
		section(parent, "Buy inputs into this depot · market price + 15%", 2)
		local keys = {}
		for g in pairs(Data.Goods) do
			table.insert(keys, g)
		end
		table.sort(keys, function(a, b)
			return Data.Goods[a].name < Data.Goods[b].name
		end)
		for i, g in ipairs(keys) do
			local r = row(parent, 3 + i)
			text(r, ("%s · %s each"):format(Data.Goods[g].name, money(Economy.BuyPrice(g, cityIndex, state))), 14, T.ink, BOLD, 1)
			local br = buttonRow(r, 2)
			for _, n in ipairs({ 1, 10, 100 }) do
				pill(br, "Buy " .. n, "chip", function()
					act("buy", g, n, cityIndex)
				end)
			end
		end
	end
end

-- City sheet HQ tab (renderHQ): open, register, staff bonus, network, tax year.
local hqTab = "reg"
local function officeBox(parent, n0, here)
	local p = state.pol or { r = -1, appr = 60 }
	local r = (p.r or -1) < 1 and 1 or p.r + 1
	n0 += 1
	section(parent, "Your office", n0)
	n0 += 1
	local rw = row(parent, n0)
	if (p.r or -1) >= 1 then
		text(rw, ("%s of %s"):format(Office.O[p.r].n, p.c), 15, T.ink, BOLD, 1)
		text(rw, ("Approval %d%% · salary %s/hr · removed below %d%%"):format(math.floor(p.appr + 0.5), money(Office.Pay(state)), Office.C.apprOut), 12, T.muted, SANS, 2)
		local br = buttonRow(rw, 3)
		local g, c = Office.PRq(p, state)
		if g > 0 then
			pill(br, ("PR campaign · %s (+%d%%)"):format(money(c), math.floor(g + 0.5)), "solid", function()
				act("office", "pr")
			end)
		end
		pill(br, "Resign", "ghost", function()
			act("office", "resign")
		end)
	else
		text(rw, "Private citizen", 15, T.ink, BOLD, 1)
	end
	local n = (p.r or -1) >= 1 and p.c or here
	local O = Office.O[r]
	if O and n then
		n0 += 1
		local r2 = row(parent, n0)
		text(r2, ("Run for %s of %s"):format(O.n, n), 14, T.ink, BOLD, 1)
		text(r2, ("Needs net worth %s · campaign %s · salary %s/hr. Approval and controlling the government raise your odds."):format(money(O.nw), money(Office.Cost(r, n)), money(O.pay * Gov.SCALE[n])), 12, T.muted, SANS, 2)
		pill(buttonRow(r2, 3), "Campaign · " .. money(Office.Cost(r, n)), "solid", function()
			act("office", "run", n)
		end)
		pcall(function() -- web elHtml campaign card in the run-for-office box: ads, rallies, debates (server prices and rolls them)
			local rr, rn = Office.Race(state)
			if not (rr and rn) then
				return
			end
			local c, E = Office.Camp(state, false), Office.EL
			local hereOk = Office.Here(state) == rn and not state.trip
			local full = (c.sup or 0) >= 100
			n0 += 1
			local r4 = row(parent, n0)
			text(r4, ("🗳 Campaign support %d/100 · win chance +%d%%"):format(math.floor((c.sup or 0) + 0.5), math.floor(Office.ElBonus(state, rr, rn) * 100 + 0.5)), 13, T.ink, BOLD, 1)
			text(r4, hereOk and "Support is spent when you run the race and resets if you switch to a different race." or ("Travel to %s to campaign."):format(rn), 12, T.muted, SANS, 2)
			local b4 = buttonRow(r4, 3)
			local now = os.time()
			local rw, dw = math.max(0, (c.rcd or 0) - now), math.max(0, (c.dcd or 0) - now)
			for _, x in ipairs({ { "ad", ("Ads %s · %d/%d"):format(money(Office.ElCost("ad", c)), c.ad or 0, E.ad.max), (c.ad or 0) >= E.ad.max }, { "ra", "Rally " .. money(Office.ElCost("ra", c)) .. (rw > 0 and (" · " .. math.ceil(rw / 60) .. " min") or ""), rw > 0 }, { "db", "Debate " .. money(Office.ElCost("db", c)) .. (dw > 0 and (" · " .. math.ceil(dw / 60) .. " min") or ""), dw > 0 } }) do
				pill(b4, x[2], (hereOk and not full and not x[3]) and "chip" or "ghost", function()
					act("office", "camp", x[1])
				end)
			end
		end)
	end
	if Office.Leader(state) then
		n0 += 1
		local r3 = row(parent, n0)
		text(r3, "Set corporate tax", 14, T.ink, BOLD, 1)
		text(r3, "Lower taxes raise your approval; higher taxes cost it. One change an hour.", 12, T.muted, SANS, 2)
		local br = buttonRow(r3, 3)
		for t = 0, 4 do
			pill(br, Gov.LAWS.tax.v[t + 1], "chip", function()
				act("office", "tax", t)
			end)
		end
		n0 += 1
		section(parent, "Military base", n0)
		local m = state.mbase
		if not m then
			n0 += 1
			local r4 = row(parent, n0)
			text(r4, "Found a military base in " .. p.c, 14, T.ink, BOLD, 1)
			text(r4, "Barracks, airfield, silo, radar, Patriot site, depot and a research lab. Effects work only while you govern its country.", 12, T.muted, SANS, 2)
			pill(buttonRow(r4, 3), "Found · " .. money(Office.MB.fee), "solid", function()
				act("office", "mbase")
			end)
		else
			for _, k in ipairs(Office.MB.order) do
				local B, cur = Office.MB.b[k], m.b[k]
				local lv = cur and cur.lv or 0
				n0 += 1
				local r5 = row(parent, n0)
				text(r5, ("%s %s · L%d%s"):format(B.i, B.n, lv, cur and cur.to and (" · building, %d min left"):format(math.ceil((cur.to - os.time()) / 60)) or ""), 14, T.ink, BOLD, 1)
				text(r5, B.fx:format(B.k * math.max(1, lv), (B.k2 or 0) * math.max(1, lv)), 12, T.muted, SANS, 2)
				if lv < Office.MB.lvMax and not (cur and cur.to) then
					pill(buttonRow(r5, 3), (lv == 0 and "Build · " or "Upgrade · ") .. money(Office.BCost(k, lv)), "solid", function()
						act("office", "mbuild", k)
					end)
				end
			end
		end
	end
	return n0
end

local function warList(parent, filter, n0)
	local any = false
	for _, w in ipairs(state.wars or {}) do
		if not filter or w.a == filter or w.b == filter then
			if not any then
				n0 += 1
				section(parent, ("Conflicts · world tension %d/100"):format(War.Tension(state)), n0)
				any = true
			end
			n0 += 1
			local r = row(parent, n0)
			text(r, ('%s – %s  <font color="#%s">%s</font>'):format(w.a, w.b, War.COL[w.l], string.upper(War.L[w.l])), 14, T.ink, BOLD, 1)
			local sup = War.SupOf(state, w.id)
			text(r, War.EFF[w.l] .. (sup and ("  📦 Supplying %s: earned %s of %s staked"):format(sup.n, money(sup.got), money(sup.amt)) or ""), 12, T.muted, SANS, 2)
			local br = buttonRow(r, 3)
			local cst = War.Cost(w)
			pill(br, "Fund talks · " .. money(cst), "solid", function()
				act("war", "peace", w.id)
			end)
			pill(br, "Sell arms · " .. money(cst), "ghost", function()
				act("war", "arms", w.id)
			end)
			if w.l >= 3 and not sup then
				local amt = cst * War.SUP.stake
				for _, sd in ipairs({ "a", "b" }) do
					pill(br, ("Supply %s · %s"):format(w[sd], money(amt)), "ghost", function()
						act("war", "sup", w.id, sd)
					end)
				end
			end
		end
	end
	return n0
end

local function govPage(parent, ci)
	local c = Data.Cities[ci]
	local n = c.country
	local gs = (state.gov or {})[n]
	if not gs then
		-- the server creates each government on its first hourly tick; show the starting one meanwhile
		gs = Gov.G({}, n)
	end
	local P = Gov.PARTIES[gs.party]
	section(parent, "Government of " .. n, 1)
	local r = row(parent, 2)
	text(r, ('<font color="#%s">■</font> %s'):format(P.col, P.n), 15, T.ink, BOLD, 1)
	local left = math.max(0, (gs.next or 0) - os.time())
	text(r, ("%s Approval %d%% · next election in %dd %dh%s"):format(P.d, math.floor(gs.appr + 0.5), left // 86400, (left % 86400) // 3600, (gs.favor or 0) > 0 and (" · you have their ear (+%d%% lobbying)"):format(math.floor(gs.favor * 100 + 0.5)) or ""), 12, T.muted, SANS, 2)
	local n0 = 2
	if (gs.strike or 0) > os.time() then
		n0 += 1
		text(parent, ("⚠ General strike: businesses earn 30%% less for %d h."):format(math.ceil((gs.strike - os.time()) / 3600)), 13, T.bad, BOLD, n0)
	end
	if gs.ctrl then
		n0 += 1
		section(parent, "You control this government", n0)
		n0 += 1
		local r2 = row(parent, n0)
		text(r2, "State contract" .. (gs.contract and " · ACTIVE" or ""), 14, T.ink, BOLD, 1)
		text(r2, ("Set any law for %s with no vote. The state contract pays you %s an hour but more than doubles the exposure risk."):format(money(Gov.DonUnit(n)), money(Gov.ContractPay(n))), 12, T.muted, SANS, 2)
		pill(buttonRow(r2, 3), gs.contract and "Cancel contract" or "Award to yourself", "solid", function()
			act("gov", "contract", n)
		end)
	end
	n0 = officeBox(parent, n0, n)
	n0 = warList(parent, n, n0)
	-- web tensHtml(n): the WarFund tension meters that involve this country (Shared/WWar.lua)
	n0 = require(Shared:WaitForChild("WWar")).TensUI(parent, n, n0, { state = state, act = act, section = section, row = row, text = text, buttons = buttonRow, pill = pill, money = money, T = T, SANS = SANS, BOLD = BOLD, dev = isDev })
	n0 += 1
	section(parent, "Research licence", n0)
	n0 += 1
	local r3 = row(parent, n0)
	text(r3, "Advanced research licence" .. (gs.rPermit and " · ACTIVE" or ""), 14, T.ink, BOLD, 1)
	text(r3, ("Tier 3 and 4 research needs a government's approval. Fee %s, only charged if approved (%d%% chance here)."):format(money(Gov.RSQ), math.floor(Gov.AiOdds({ gov = { [n] = gs } }, n) * 100 + 0.5)), 12, T.muted, SANS, 2)
	pill(buttonRow(r3, 3), gs.rPermit and "Give up licence" or gs.rReq and ("Withdraw application (waiting for " .. tostring(gs.rReq.name) .. ")") or ("Apply · " .. money(Gov.RSQ)), (gs.rPermit or gs.rReq) and "ghost" or "solid", function()
		act("gov", "rpermit", n)
	end)
	n0 += 1
	section(parent, "Laws", n0)
	local lc = Gov.LobbyCost(state, n)
	for _, k in ipairs(Gov.LORDER) do
		local L, v, want = Gov.LAWS[k], gs.laws[k] or 0, P.pl[k]
		n0 += 1
		local lr = row(parent, n0)
		text(lr, ("%s · %s%s"):format(L.n, L.v[v + 1], v ~= want and ("  (gov wants " .. L.v[want + 1] .. ")") or ""), 14, T.ink, BOLD, 1)
		text(lr, L.e[v + 1], 12, T.muted, SANS, 2)
		local br = buttonRow(lr, 3)
		for _, d in ipairs({ -1, 1 }) do
			if L.v[v + d + 1] then
				pill(br, (gs.ctrl and "Set " or (d < 0 and "↓ " or "↑ ")) .. L.v[v + d + 1], "solid", function()
					act("gov", gs.ctrl and "set" or "lobby", n, k, d)
				end)
			end
		end
	end
	n0 += 1
	text(parent, ("Lobbying costs %s per attempt. Bills that match the ruling party's platform pass more often. There's a scandal risk, higher without an HQ in %s. Each lobby raises the price of the next one."):format(money(lc), n), 12, T.muted, SANS, n0)
	n0 += 1
	section(parent, "Fund a party", n0)
	local u = Gov.DonUnit(n)
	local top, tv = nil, 0
	for _, k in ipairs(Gov.PORDER) do
		local p, d = Gov.PARTIES[k], (gs.don or {})[k] or 0
		if d > tv then
			top, tv = k, d
		end
		n0 += 1
		local pr = row(parent, n0)
		text(pr, ('<font color="#%s">■</font> %s%s'):format(p.col, p.n, k == gs.party and "  · IN POWER" or ""), 14, T.ink, BOLD, 1)
		text(pr, p.d .. (d > 0 and (" You've given %s this cycle."):format(money(d)) or ""), 12, T.muted, SANS, 2)
		local br = buttonRow(pr, 3)
		pill(br, money(u), "solid", function()
			act("gov", "don", n, k, 1)
		end)
		pill(br, money(u * 10), "ghost", function()
			act("gov", "don", n, k, 10)
		end)
	end
	n0 += 1
	text(parent, ("Control the next government: %s. Donations raise a party's odds at the next election; if the party you funded most wins, lobbying gets easier for their term."):format(top and ("%s %s / %s"):format(Gov.PARTIES[top].n, money(tv), money(Gov.CtrlNeed(n))) or ("give " .. money(Gov.CtrlNeed(n)) .. " to one party")), 12, T.muted, SANS, n0)
end

local function hqPage(parent, ci)
	local s, c = state, Data.Cities[ci]
	local t = s.tax or { start = os.time(), reg = 0, unreg = 0, paid = 0 }
	local left = math.max(0, t.start + HQ.TAXP - os.time())
	text(parent, ("Tax year ends in %dd %dh · owed so far %s"):format(left // 86400, left % 86400 // 3600, money((s.tax and HQ.Owed(s)) or 0)), 13, T.muted, MONO, 1)
	local hc, hid = HQ.City(s, c.country)
	if not hc then
		section(parent, "Open a headquarters in " .. c.country, 2)
		local r = row(parent, 3)
		text(r, "Country HQ in " .. c.name, 14, T.ink, BOLD, 1)
		text(r, ("One HQ covers every city in %s. Lets you register businesses anywhere in %s and see every registered business you own. Registered assets pay 20%% tax each tax year (every %d days); unregistered ones pay 40%% and risk audit fines. Upkeep %s/hr."):format(c.country, c.country, HQ.TAXDAYS, money(HQ.Upkeep(c))), 12, T.muted, SANS, 2)
		local p = HQ.Cost(c)
		pill(buttonRow(r, 3), "Open " .. money(p), s.cash >= p and "solid" or "ghost", function()
			act("hqopen", ci)
		end)
		local un = 0
		for _, b in ipairs(s.biz) do
			if b.city == ci and not b.reg then
				un += 1
			end
		end
		if un > 0 then
			text(parent, ("You have %d unregistered asset%s here."):format(un, un > 1 and "s" or ""), 13, T.bad, SANS, 4)
		end
		return
	end
	do
		local t = s.tax or {}
		local lv, locked = (os.time() < (t.lock or 0)) and 0 or (t.hide or 0), os.time() < (t.lock or 0)
		local heat = t.heat or 0
		local p = (t.ev or 0) > 0 and 0.12 * (heat / 100) ^ 2 or 0
		local r = row(parent, 2)
		text(r, ("Hide income <b>%d%%</b> · Heat %d/100"):format(HQ.EVADE.lv[lv + 1] * 100, heat), 14, heat >= 60 and T.bad or T.ink, BOLD, 1)
		text(r, ("Under-report profit to pay less tax, but heat rises (4/9/18 per day at 25/50/75%%, cools 3/day). Audit chance now %.1f%%/day. A caught audit costs the saved tax plus 1.5x penalty and locks evasion for 3 days. A law firm cuts heat by 80%%. Saved but unpunished: %s · fined %s (%d audits)%s"):format(p * 100, money(t.ev or 0), money(t.fined or 0), t.audits or 0, locked and " · locked" or ""), 12, T.muted, SANS, 2)
		local br = buttonRow(r, 3)
		for i, v in ipairs(HQ.EVADE.lv) do
			pill(br, math.floor(v * 100) .. "%", (t.hide or 0) == i - 1 and "chipOn" or "chip", function()
				act("hqhide", i - 1)
			end)
		end
	end
	local nb = HQ.NetBonus(s, c)
	text(parent, (hid == ci and ("Your %s HQ. It covers every city in %s."):format(c.country, c.country) or ("Your HQ in %s already covers %s."):format(hc.name, c.country)) .. (nb > 0 and (" HQ network: +%d%% income here."):format(math.floor(nb * 100 + 0.5)) or ""), 12, T.muted, SANS, 2)
	local tabs = buttonRow(parent, 3)
	for _, x in ipairs({ { "reg", "📝 Register" }, { "emp", "👥 Staff" }, { "net", "🌐 Network" }, { "all", "📊 Registered" } }) do
		pill(tabs, x[2], hqTab == x[1] and "chipOn" or "chip", function()
			hqTab = x[1]
			render()
		end)
	end
	if hqTab == "reg" then
		local ua = HQ.Unreg(s, c.country)
		if #ua > 0 then
			local tf = 0
			for _, b in ipairs(ua) do
				tf += HQ.RegFee(s, b)
			end
			pill(buttonRow(parent, 4), ("📝 Register all (%d) · %s"):format(#ua, money(tf)), "solid", function()
				act("hqregall", ci)
			end)
		end
		section(parent, "Businesses in " .. c.country, 5)
		local n = 0
		local all = {}
		for _, b in ipairs(s.biz) do
			table.insert(all, b)
		end
		for _, b in ipairs(s.shops or {}) do
			table.insert(all, b)
		end
		for _, b in ipairs(all) do
			local bc = Data.Cities[b.city]
			if bc and bc.country == c.country then
				n += 1
				local r = row(parent, 5 + n)
				text(r, ('%s · %s  <font color="#%s">%s</font>'):format(HQ.AssetName(b), bc.name, b.reg and "4ade80" or "f87171", b.reg and "Registered" or "Unregistered"), 14, T.ink, BOLD, 1)
				text(r, b.reg and "Taxed at 20%." or "Taxed at 40% and at risk of audit.", 12, T.muted, SANS, 2)
				if not b.reg then
					local f = HQ.RegFee(s, b)
					pill(buttonRow(r, 3), "Register " .. money(f), s.cash >= f and "solid" or "ghost", function()
						act("hqreg", b.id)
					end)
				end
			end
		end
		if n == 0 then
			text(parent, "No businesses here yet.", 13, T.muted, SANS, 6)
		end
	elseif hqTab == "emp" then
		local on = (s.bonus or {})[tostring(ci)]
		local r = row(parent, 4)
		text(r, "Pay above market", 14, T.ink, BOLD, 1)
		text(r, on and "On: staff paid 25% more, sales here are 8% higher." or "Pay your business staff 25% more; better service lifts sales here by 8%.", 12, T.muted, SANS, 2)
		pill(buttonRow(r, 3), on and "Turn off" or "Turn on", on and "chipOn" or "solid", function()
			act("hqbonus", ci)
		end)
	elseif hqTab == "net" then
		local cs = HQ.Countries(s)
		text(parent, ("Each link: +3%% business income in both countries (max +15%%), 25%% off registration fees in linked countries. Link upkeep is 25%% of both HQs' upkeep."), 12, T.muted, SANS, 4)
		if #cs < 2 then
			text(parent, "Own HQs in two or more countries to connect them into a network.", 13, T.muted, SANS, 5)
		end
		local n = 0
		for _, o in ipairs(cs) do
			if o ~= c.country then
				n += 1
				local on = HQ.Linked(s, c.country, o)
				local r = row(parent, 5 + n)
				text(r, (on and "Linked to " or "Connect to ") .. o .. " HQ", 14, on and T.own or T.ink, BOLD, 1)
				text(r, ("%s ↔ %s · upkeep %s/hr"):format(hc.name, HQ.City(s, o).name, money(HQ.LinkUp(s, c.country, o))), 12, T.muted, SANS, 2)
				pill(buttonRow(r, 3), on and "Disconnect" or ("Connect " .. money(HQ.LinkCost(s, c.country, o))), on and "ghost" or "solid", function()
					act("hqlink", c.country, o, not on)
				end)
			end
		end
	else
		local list, sum = {}, 0
		for _, b in ipairs(s.biz) do
			if b.reg then
				local p = bizProfit(b) * 3600 / Config.DaySeconds
				sum += p
				table.insert(list, { b, p })
			end
		end
		for _, x in ipairs(s.shops or {}) do
			if x.reg then
				local p = HQ.ShopProfit(s, x)
				sum += p
				table.insert(list, { x, p })
			end
		end
		table.sort(list, function(x, y)
			return x[2] > y[2]
		end)
		text(parent, ("Registered %d · earning %s/hr · tax rate 20%%"):format(#list, money(sum)), 13, T.ink, MONO, 4)
		for i, x in ipairs(list) do
			local r = row(parent, 4 + i)
			text(r, ("%s · %s"):format(HQ.AssetName(x[1]), Data.Cities[x[1].city].name), 14, T.ink, BOLD, 1)
			text(r, ("Lv %d · %s/hr"):format(x[1].level or 1, money(x[2])), 12, x[2] < 0 and T.bad or T.good, MONO, 2)
		end
		if #list == 0 then
			text(parent, "Nothing registered yet.", 13, T.muted, SANS, 5)
		end
	end
end
-- Phone Bank app (bankHtml): credit score, factors, card, loans and offers.
local function bankPage(body)
	local s = state
	local b = Bank.State(s)
	local sc = Bank.Score(s)
	local band, bc = Bank.Band(sc)
	local f = Bank.Factors(s)
	section(body, "Credit score", 1)
	local hdr = text(body, ('%d  <font size="14">%s</font>'):format(sc, band), 34, bc, MONO, 2)
	hdr.RichText = true
	local function pct(x)
		return math.floor(x * 100 + 0.5) .. "%"
	end
	local facs = {
		{ "Payment history", f.ph, ("%d on time, %d late marks"):format(b.ontime, #b.lates) },
		{ "Card utilization", f.ut, f.util and pct(f.util) .. " used" or "no card yet" },
		{ "Credit age", f.age, b.first > 0 and ("%d h"):format((os.time() - b.first) // 3600) or "new" },
		{ "Hard inquiries", f.iq, ("%d in 48 h"):format(f.inq) },
		{ "Credit mix", f.mix, (b.card and "card" or "no card") .. " · " .. (#b.loans > 0 and "loans" or "no loans") },
		{ "Debt to income", f.dti, money(Bank.Debt(s)) .. " owed" },
	}
	for i, x in ipairs(facs) do
		local r = row(body, 2 + i)
		text(r, ("%s  <b>%s</b>"):format(x[1], pct(x[2])), 13, x[2] >= 0.7 and T.good or x[2] >= 0.4 and T.ink or T.bad, SANS, 1).RichText = true
		text(r, x[3], 12, T.muted, SANS, 2)
	end
	section(body, "Credit card", 20)
	local c = b.card
	if c then
		local r = row(body, 21)
		text(r, ("Balance %s of %s · %.1f%%/hr"):format(money(c.bal), money(c.lim), c.rate * 100), 14, T.ink, BOLD, 1)
		text(r, ("Statement %s · due in %d h · min %s"):format(money(c.stmt), math.max(0, (c.due - os.time()) // 3600), money(math.min(c.bal, math.max(25, c.bal * 0.03)))), 12, T.muted, SANS, 2)
		local br = buttonRow(r, 3)
		pill(br, "Pay min", "ghost", function()
			act("paycard", false)
		end)
		pill(br, "Pay all", "solid", function()
			act("paycard", true)
		end)
		pill(br, "Cash advance", "chip", function()
			act("advance")
		end)
	else
		local r = row(body, 21)
		text(r, ("Apply for a card. Rate %.1f%%/hr. It covers you automatically if cash goes negative."):format(Bank.CardRate(sc) * 100), 12, T.muted, SANS, 1)
		pill(buttonRow(r, 2), "Apply for card", "solid", function()
			act("card")
		end)
	end
	section(body, "Your loans", 30)
	if #b.loans == 0 then
		text(body, "No loans.", 12, T.muted, SANS, 31)
	end
	for i, l in ipairs(b.loans) do
		local r = row(body, 31 + i)
		text(r, ("%s · %s left%s"):format(Bank.LOANT[l.type].n, money(l.bal), l.coll and " · COLLECTIONS" or ""), 14, l.coll and T.bad or T.ink, BOLD, 1)
		text(r, ("%s/hr · %.2f%%/hr · %d h left%s"):format(money(l.pay), l.rate * 100, l.left, l.miss > 0 and (" · " .. l.miss .. " missed") or ""), 12, T.muted, SANS, 2)
		pill(buttonRow(r, 3), "Pay off", "solid", function()
			act("repay", l.id)
		end)
	end
	section(body, "Borrow", 60)
	for i, typ in ipairs(Bank.TYPES) do
		local T0 = Bank.LOANT[typ]
		local r = row(body, 60 + i)
		local term = Bank.Term(s, typ)
		local rate = Bank.LoanRate(s, sc, typ, isDev)
		text(r, ("%s  <font color=\"#94a3a0\">%.2f%%/hr · min score %d</font>"):format(T0.n, rate * 100, T0.min), 14, T.ink, BOLD, 1).RichText = true
		local offers, room = Bank.Offers(s, typ)
		text(r, ("%s You can borrow %s."):format(T0.d, money(room)), 12, T.muted, SANS, 2)
		local tr = buttonRow(r, 3)
		for k, h in ipairs(T0.terms) do
			pill(tr, ("%s %dh"):format(Bank.TERMN[k], h), k == term and "chipOn" or "chip", function()
				act("loanterm", typ, k)
			end)
		end
		if sc < T0.min then
			text(r, ("Needs a %d+ score."):format(T0.min), 12, T.bad, SANS, 4)
		elseif #offers > 0 then
			local orow = buttonRow(r, 5)
			for _, v in ipairs(offers) do
				local pay = Bank.Amort(v, rate, T0.terms[term])
				pill(orow, ("%s (%s/hr)"):format(money(v), money(pay)), "solid", function()
					act("loan", typ, v)
				end)
			end
		end
	end
end
-- Oil rigs app (web rigApp + the oil rig dashboard's tankers, export and supply contracts). Hub city for a new rig: rigPage.hub
local rigPage = setmetatable({ hub = nil, coast = nil }, {
	__call = function(self, body)
		local C, rs, now = Rigs.C, Rigs.List(state), os.time()
		local M, N = Rigs.Money, Rigs.Num
		local totV = 0
		for _, r in ipairs(rs) do
			totV += Rigs.Val(r)
		end
		text(body, "🛢 Offshore oil rigs", 15, T.ink, BOLD, 1)
		text(body, ("Drill and refine at sea: crude comes up and part of it is refined into fuel on board. The rig keeps what it makes (up to %d days of output) until you ship it to one of your depots by tanker. Each rig makes its own power from its own gas, so there is no power bill. Build up to %d, in open ocean off a coastal city."):format(C.store, C.max), 12, T.muted, SANS, 2)
		text(body, ('%d/%d rigs · <font color="#4ade80">%s of oil a day</font> · %s fuel on board'):format(#rs, C.max, M(totV), N(Rigs.Fuel(state))), 13, T.ink, MONO, 3)
		-- permit
		local pm = state.rigPmt or {}
		local pr = row(body, 4)
		text(pr, "📜 Offshore drilling permit", 14, T.ink, BOLD, 1)
		if pm.ok then
			text(pr, '<font color="#4ade80">Approved: you can build rigs</font>', 12, T.muted, SANS, 2)
		else
			text(pr, ("Required to build a rig. Fee %s per application, %d%% approval chance%s."):format(M(C.permit.fee), math.floor(C.permit.p * 100), (pm.next or 0) > now and (" · reapply in " .. Rigs.Dur(pm.next - now)) or ""), 12, T.muted, SANS, 2)
			pill(buttonRow(pr, 3), "Apply · " .. M(C.permit.fee), "solid", function()
				act("rig", "permit")
			end)
		end
		-- build
		if #rs < C.max then
			if not self.coast then
				self.coast = {}
				for i in ipairs(Data.Cities) do
					if Rigs.SpotNear(i) then
						table.insert(self.coast, i)
					end
				end
			end
			local cs = self.coast
			if not self.hub or not table.find(cs, self.hub) then
				local here = state.loc and state.loc.city
				self.hub = (here and table.find(cs, here)) and here or cs[1]
			end
			local br0 = row(body, 5)
			text(br0, ("🏗 Build a rig · %s"):format(M(C.lv[1].cost)), 14, T.ink, BOLD, 1)
			text(br0, "Placed in the nearest open ocean off this city. Crew and cargo fly in from there.", 12, T.muted, SANS, 2)
			local bb = buttonRow(br0, 3)
			local idx = table.find(cs, self.hub) or 1
			pill(bb, "◀", "ghost", function()
				self.hub = cs[(idx - 2) % #cs + 1]
				render()
			end)
			pill(bb, "Off " .. (Data.Cities[self.hub] and Data.Cities[self.hub].name or "?"), "chip")
			pill(bb, "▶", "ghost", function()
				self.hub = cs[idx % #cs + 1]
				render()
			end)
			pill(bb, "Build", "solid", function()
				act("rig", "build", self.hub)
			end)
			pill(bb, "📍 Pick on globe", "ghost", function() -- web rigPlace: any open-ocean spot (server checks it is sea)
				require(Shared:WaitForChild("GlobeFx")).Pick(Config, function(la, lo)
					act("rig", "buildat", la, lo)
				end)
				showToast("Close the phone and tap the ocean on the globe to place the rig (Esc cancels)")
			end)
		end
		-- each rig
		local depots = {}
		for k, v in pairs(state.wh or {}) do
			if v ~= nil and Data.Cities[tonumber(k)] then
				table.insert(depots, tonumber(k))
			end
		end
		table.sort(depots)
		for i, r in ipairs(rs) do
			local L, NX, st = Rigs.Lv(r), C.lv[r.lv + 1], r.st or {}
			local rr = row(body, 10 + i)
			text(rr, ("%s · Level %d"):format(r.n or "Rig", r.lv), 15, T.ink, BOLD, 1)
			text(rr, ("%s · %s bbl/day drilled · %s refined on board · self-powered"):format(L.n, N(L.bbl), N(L.bbl * L.ref)), 12, T.muted, SANS, 2)
			local cp = Rigs.CapU(r, state)
			text(rr, ('Output worth <font color="#4ade80">%s/day</font> · on board %s crude, %s fuel (≈%s) · %d%% full%s'):format(M(L.val), N(st.oil or 0), N(st.fuel or 0), M((st.oil or 0) * Rigs.Px("oil") + (st.fuel or 0) * Rigs.Px("fuel")), math.floor((st.fuel or 0) / math.max(1, cp.fuel) * 100), (r.sh and #r.sh > 0) and (" · 🚢 " .. #r.sh .. " at sea") or ""), 12, T.muted, SANS, 3)
			local tk, free = Rigs.Tk(r), Rigs.TkFree(r, now)
			text(rr, #tk > 0 and ("🛳️ Tankers: %d/%d in port"):format(#free, #tk) or "No tankers yet: oil only leaves the rig by ship", 12, T.muted, SANS, 4)
			local b1 = buttonRow(rr, 5)
			if #depots > 0 and #free > 0 then
				for _, ci in ipairs(depots) do
					pill(b1, "Ship to " .. Data.Cities[ci].name, "solid", function()
						act("rig", "ship", r.id, ci)
					end)
				end
			elseif #depots == 0 then
				text(rr, '<font color="#fbbf24">Open a depot (warehouse) in a city to ship your oil there.</font>', 12, T.muted, SANS, 6)
			end
			local b2 = buttonRow(rr, 7)
			pill(b2, "Sell surplus fuel · " .. M((st.fuel or 0) * Rigs.Px("fuel") * C.sell), "ghost", function()
				act("rig", "sell", r.id)
			end)
			if NX then
				pill(b2, ("Upgrade to %s · %s"):format(NX.n, M(NX.cost)), "solid", function()
					act("rig", "up", r.id)
				end)
			else
				text(rr, '<font color="#fbbf24">Max level</font>', 12, T.muted, SANS, 8)
			end
			local b3 = buttonRow(rr, 9)
			for _, k in ipairs(Rigs.TK) do
				local K = C.tk[k]
				pill(b3, ("+ %s (%s t) · %s"):format(K.n, N(K.cap), M(K.cost)), "ghost", function()
					act("rig", "tkbuy", r.id, k)
				end)
			end
			for _, t in ipairs(tk) do
				if not ((t.back or 0) > now) then
					pill(b3, ("Sell %s #%d · %s"):format(C.tk[t.k].n, t.id, M(C.tk[t.k].cost * 0.6)), "ghost", function()
						act("rig", "tksell", r.id, t.id)
					end)
				end
			end
		end
		if #rs == 0 then
			return
		end
		-- export contracts
		local f = state.fx or {}
		local have = Rigs.Fuel(state)
		section(body, ("Export contracts · %d delivered"):format(f.done or 0), 100)
		local n = 100
		for _, o in ipairs(f.of or {}) do
			if o.exp > now then
				n += 1
				local r = row(body, n)
				text(r, ("🏢 %s wants %s fuel"):format(o.co, N(o.q)), 14, T.ink, BOLD, 1)
				text(r, ("%s/unit (+%d%% over market) · expires in %s"):format(M(o.px), math.floor((o.px / Rigs.Px("fuel") - 1) * 100 + 0.5), Rigs.Dur(o.exp - now)), 12, T.muted, SANS, 2)
				local b = pill(buttonRow(r, 3), "Deliver · " .. M(o.q * o.px), have >= o.q and "solid" or "ghost", function()
					act("rig", "fxdel", o.id)
				end)
				b.AutoButtonColor = have >= o.q
			end
		end
		if n == 100 then
			text(body, "No offers right now. Companies send new ones every few hours.", 12, T.muted, SANS, 101)
		end
		-- supply contracts
		local na, used = 0, 0
		for _, c in ipairs(f.sc or {}) do
			if c.left > 0 then
				na += 1
				used += c.q
			end
		end
		section(body, ("Supply contracts · promised %s/day of %s/day"):format(N(used), N(Rigs.FuelDay(state))), 200)
		n = 200
		if isDev and na > 0 then
			n += 1
			pill(buttonRow(body, n), "⚡ Dev: complete signed contracts", "solid", function()
				act("rig", "scdev")
			end)
		end
		for _, c in ipairs(f.sc or {}) do
			if c.left > 0 then
				n += 1
				local r = row(body, n)
				text(r, ("📜 %s · %s fuel/day at %s"):format(c.co, N(c.q), M(c.px)), 14, T.ink, BOLD, 1)
				text(r, ("%d of %d days left · next delivery in %s · earned %s%s"):format(c.left, c.d, Rigs.Dur(c.next - now), M(c.paid), c.miss > 0 and (' · <font color="#ef4444">%d/%d short days</font>'):format(c.miss, Rigs.SC.strikes) or ""), 12, T.muted, SANS, 2)
			end
		end
		for _, o in ipairs(f.so or {}) do
			if o.exp > now then
				n += 1
				local r = row(body, n)
				text(r, ("🏢 %s offers %s: %s fuel/day for %d days"):format(o.co, o.d == 3 and "a short-term deal" or o.d == 7 and "a weekly deal" or "a monthly deal", N(o.q), o.d), 14, T.ink, BOLD, 1)
				text(r, ("%s/unit · %s total%s · offer ends in %s"):format(M(o.px), M(o.q * o.px * o.d), o.d >= 30 and (" + signing bonus " .. M(o.q * o.px)) or "", Rigs.Dur(o.exp - now)), 12, T.muted, SANS, 2)
				pill(buttonRow(r, 3), "Sign", "solid", function()
					act("rig", "scsign", o.id)
				end)
			end
		end
		text(body, ("Fuel is taken from your rigs once a game day (1 hour). A short day costs a 50%% penalty on what's missing; %d short days break the deal (penalty = %d days of supply)."):format(Rigs.SC.strikes, Rigs.SC.breakDays), 12, T.muted, SANS, n + 1)
	end,
})

local function comingSoon(parent, name)
	local box = corner(make("Frame", {
		BackgroundColor3 = T.card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 5,
	}, parent), 12)
	pad(box, 14, 12)
	vlist(box, 4)
	text(box, name .. " is coming to Roblox", 15, T.ink, BOLD, 1)
	text(box, "This part of Meridia still runs only in the web game. It will be ported in a later update.", 12, T.muted, SANS, 2)
end

local function importBox(parent)
	section(parent, "Bring your web save", 20)
	local lk = state.rbxLink
	if lk and lk.till > os.time() then
		text(parent, ("Your code: %s"):format(lk.code), 22, T.good, MONO, 21)
		text(parent, ("In the web game open Saves, sign in, type this code under Play on Roblox and press Link. Waiting… (%d min left)"):format(math.ceil((lk.till - os.time()) / 60)), 12, T.muted, SANS, 22)
	else
		text(parent, "Move your save between the web game and Roblox any time. First press Link web save and type the code in the web game's Saves tab (once). Then Get web save copies the web save here (replaces this one), and Send to web sends this save to the web game, which asks before using it.", 12, T.muted, SANS, 21)
		local br = buttonRow(parent, 22)
		pill(br, state.rbxLinked and "Link again" or "Link web save", state.rbxLinked and "ghost" or "solid", function()
			act("rbxlink")
		end)
		pill(br, "⬇ Get web save", "solid", function()
			act("rbxpull")
		end)
		pill(br, "⬆ Send to web", "solid", function()
			act("rbxpush")
		end)
	end
	local dev = isDev
	for _, n in ipairs(Config.DevUsernames) do
		if string.lower(n) == string.lower(Players.LocalPlayer.Name) then
			dev = true
		end
	end
	if not dev then
		return
	end
	local dr = buttonRow(parent, 23)
	pill(dr, "🧨 Wipe and dev start ($500B, Canada leader)", "ghost", function()
		if devWipeArm and os.clock() - devWipeArm < 5 then
			devWipeArm = nil
			act("devstart")
		else
			devWipeArm = os.clock()
			showToast("Tap again within 5 s to wipe this Roblox save")
		end
	end)
	text(parent, "Developer: or paste an MRB1 code from the web Dev tab.", 12, T.muted, SANS, 23)
	local box = corner(make("TextBox", {
		Text = "",
		PlaceholderText = "MRB1:…",
		ClearTextOnFocus = false,
		TextColor3 = T.ink,
		PlaceholderColor3 = T.muted,
		BackgroundColor3 = T.space,
		Font = MONO,
		TextSize = 12,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, 0, 0, 80),
		LayoutOrder = 24,
	}, parent), 8)
	pad(box, 8, 6)
	pill(buttonRow(parent, 25), "Import", "solid", function()
		act("import", box.Text)
	end)
end

local function needColor(v)
	return v < 25 and T.bad or v < 50 and T.accent or T.good
end
-- Life tab: needs, home, job, jobs here and the shop (like renderLife on the web).
local function lifePage(parent, ci)
	local c = Data.Cities[ci]
	local s = state
	local N = s.need or { h = 100, f = 100, m = 100 }
	local inc = Life.Income(s)
	text(parent, ('<font color="#94a3a0">Experience</font> %.1f h    <font color="#94a3a0">You</font> %s%s/hr'):format(s.exp or 0, inc >= 0 and "" or "-", money(math.abs(inc))), 13, T.ink, MONO, 1)
	section(parent, "Your needs", 2)
	for i, kn in ipairs(Life.NEEDS) do
		local v = math.floor(N[kn[1]] + 0.5)
		local r = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 2 + i }, parent)
		text(r, kn[2], 13, T.ink, SANS).Size = UDim2.new(0, 60, 1, 0)
		local track = corner(make("Frame", { BackgroundColor3 = T.line, BorderSizePixel = 0, Size = UDim2.new(1, -116, 0, 8), Position = UDim2.new(0, 66, 0.5, -4) }, r), 4)
		corner(make("Frame", { BackgroundColor3 = needColor(v), BorderSizePixel = 0, Size = UDim2.new(v / 100, 0, 1, 0) }, track), 4)
		local l = text(r, v .. "%", 13, T.ink, MONO)
		l.Size = UDim2.new(0, 44, 1, 0)
		l.Position = UDim2.new(1, -44, 0, 0)
		l.TextXAlignment = Enum.TextXAlignment.Right
	end
	local wm = Life.WageMult(s)
	local note = s.home and ("Your home keeps each need at %d%% or better. Buy things to top up the rest."):format(Life.HOMECAP)
		or ("No home: every need drains over time. Renting even a room keeps them at %d%%."):format(Life.HOMECAP)
	if wm == 0 then
		note ..= ' <font color="#f87171"><b>Too unwell to work: no wages until you recover.</b></font>'
	elseif wm < Life.WAGECUT then
		note ..= (' <font color="#f87171"><b>Wages ×%s while you\'re run down.</b></font>'):format(wm)
	elseif wm > 1 then
		note ..= ' <font color="#4ade80"><b>All needs above 95%: wages +10%.</b></font>'
	end
	text(parent, note, 12, T.muted, SANS, 6)
	for i, cat in ipairs({ "Food", "Mind", "Health" }) do
		for j, it in ipairs(Data.Items) do
			if it.cat == cat then
				local fx = {}
				for _, kn in ipairs(Life.NEEDS) do
					local d = it[kn[1]]
					if d ~= 0 then
						table.insert(fx, ("%s%d %s"):format(d > 0 and "+" or "", d, kn[2]:lower()))
					end
				end
				local r = row(parent, 6 + i * 20 + j)
				text(r, ("%s · %s"):format(it.name, money(Life.ItemPrice(it, c))), 14, T.ink, BOLD, 1)
				text(r, cat .. " · " .. table.concat(fx, ", "), 12, T.muted, SANS, 2)
				pill(buttonRow(r, 3), "Buy", "chip", function()
					act("item", it.key, ci)
				end)
			end
		end
	end
	section(parent, "Education", 500)
	local got = {}
	for _, e in ipairs(Data.Edu) do
		if Life.HasEdu(s, e.key) then
			table.insert(got, e.name)
		end
	end
	if #got > 0 then
		local r = row(parent, 501)
		text(r, "Your credentials", 14, T.own, BOLD, 1)
		text(r, table.concat(got, " · "), 12, T.muted, SANS, 2)
	end
	for i, e in ipairs(Data.Edu) do
		if not Life.HasEdu(s, e.key) then
			local why = Life.EduBlock(e, s, c)
			local p = Life.EduCost(e, c)
			local r = row(parent, 501 + i)
			text(r, ('%s  <font color="#94a3a0">%s</font>'):format(e.name, e.type), 14, why and T.muted or T.ink, BOLD, 1)
			text(r, ("%s Instant · <b>%s</b>%s"):format(e.desc, money(p), why and (" · " .. why) or ""), 12, T.muted, SANS, 2)
			if not why and s.cash >= p then
				pill(buttonRow(r, 3), "Buy", "solid", function()
					act("enroll", e.key, ci)
				end)
			end
		end
	end
	section(parent, "Home", 100)
	local hm = s.home
	if hm then
		local hc, H = Data.Cities[hm.city], Life.HomeByKey[hm.k]
		local r = row(parent, 101)
		text(r, ("%s in %s · %s"):format(H.name, hc.name, hm.own and "Owned" or ("rent " .. money(Life.Rent(H, hc)) .. "/hr")), 14, T.own, BOLD, 1)
		text(r, hm.city == ci and "You live here." or ("You live in " .. hc.name .. ". You can only work in the city you live in."), 12, T.muted, SANS, 2)
		if not hm.own and H.buy > 0 and hm.city == ci then
			pill(buttonRow(r, 3), "Buy " .. money(Life.Buy(H, hc)), "solid", function()
				act("buyhome", H.key, ci)
			end)
		end
	end
	for i, H in ipairs(Data.Homes) do
		if not (hm and hm.city == ci and hm.k == H.key) then
			local r = row(parent, 101 + i)
			text(r, H.name, 14, T.ink, BOLD, 1)
			text(r, ("%s %s/hr rent%s%s"):format(H.desc, money(Life.Rent(H, c)), H.buy > 0 and (" · or buy for " .. money(Life.Buy(H, c))) or "", hm and hm.city ~= ci and s.job and " · moving here ends your job" or ""), 12, T.muted, SANS, 2)
			local br = buttonRow(r, 3)
			pill(br, hm and "Move · rent" or "Rent", "solid", function()
				act("rent", H.key, ci)
			end)
			if H.buy > 0 then
				pill(br, "Buy " .. money(Life.Buy(H, c)), "chip", function()
					act("buyhome", H.key, ci)
				end)
			end
		end
	end
	section(parent, "Your job", 200)
	if s.job then
		local j, jc = Life.JobByKey[s.job.k], Data.Cities[s.job.city]
		local r = row(parent, 201)
		text(r, ("%s · %s"):format(j.name, jc.name), 14, T.ink, BOLD, 1)
		text(r, ("Earning %s/hr"):format(money(Life.Wage(j, jc) * Life.WageMult(s))), 12, T.good, SANS, 2)
		if Life.AwayLine(s) then
			text(parent, Life.AwayLine(s), 13, T.bad or T.muted, SANS, 201)
		end
		pill(buttonRow(r, 3), "Quit", "chip", function()
			act("quit")
		end)
	elseif s.app then
		text(parent, ("Application sent: %s · %s · reply in about a minute"):format(Life.JobByKey[s.app.k].name, Data.Cities[s.app.city].name), 13, T.muted, SANS, 201)
	else
		text(parent, "Unemployed." .. (hm and "" or " You need a home before you can apply."), 13, T.muted, SANS, 201)
	end
	section(parent, "Jobs in " .. c.name, 300)
	local here = hm and hm.city == ci
	for i, j in ipairs(Life.JobsIn(ci)) do
		local miss = Life.Missing(j, s)
		local locked = (s.exp or 0) < j.exp or #miss > 0
		local cur = s.job and s.job.k == j.key and s.job.city == ci
		local r = row(parent, 300 + i)
		text(r, ("%s  %s/hr"):format(j.name, money(Life.Wage(j, c))), 14, locked and T.muted or T.ink, BOLD, 1)
		local d = j.desc .. (j.exp > 0 and (" Needs %d h experience."):format(j.exp) or " No experience needed.")
		if #j.req > 0 then
			local parts = {}
			for _, k in ipairs(j.req) do
				local e = Life.EduByKey[k]
				table.insert(parts, (Life.HasEdu(s, k) and "✓ " or "✗ ") .. (e and e.name or k))
			end
			d ..= " Requires: " .. table.concat(parts, ", ") .. "."
		end
		if not locked and here and not cur then
			d ..= (" %d%% chance."):format(math.floor(Life.HireChance(j, s) * 100 + 0.5))
		end
		text(r, d, 12, T.muted, SANS, 2)
		if cur then
			text(r, "Current", 12, T.own, BOLD, 3)
		elseif not locked and here and not s.app then
			pill(buttonRow(r, 3), s.job and "Switch" or "Apply", "solid", function()
				act("apply", j.key, ci)
			end)
		end
	end
	if not here then
		text(parent, hm and "Move here to apply for these jobs." or "Rent a home here to apply.", 12, T.muted, SANS, 400)
	end
end

-- City sheet pages ---------------------------------------------------------------------------------------------------------------
local CITY_TABS = { "Life", "HQ", "Business", "Land", "Depot", "Gov" }
local function renderSheet()
	clear(sheetHead)
	clear(sheetBody)
	if sheetMode == "city" then
		local c = Data.Cities[selectedCity]
		text(sheetHead, c.name, 28, T.ink, BOLD, 1)
		local dots = string.rep("●", c.size) .. string.rep("○", 5 - c.size)
		text(sheetHead, ("%s · market size %s"):format(c.country, dots), 13, T.muted, SANS, 2)
		text(sheetHead, ('<font color="#94a3a0">Deposits</font>  %s'):format(#c.deposits > 0 and table.concat(c.deposits, ", ") or "none"), 13, T.ink, MONO, 3)
		local tabs = make("ScrollingFrame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 34),
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.X,
			ScrollBarThickness = 0,
			ScrollingDirection = Enum.ScrollingDirection.X,
			LayoutOrder = 4,
		}, sheetHead)
		hlist(tabs, 6)
		local hasSm = Supermarket.Lv(state, selectedCity) > 0 and state.smkt and state.smkt[tostring(selectedCity)]
		if cityTab == "Supermarket" and not hasSm then
			cityTab = "Business"
		end
		for i, t in ipairs(hasSm and { "Life", "HQ", "Business", "Supermarket", "Land", "Depot", "Gov" } or CITY_TABS) do
			pill(tabs, t == "Supermarket" and "🛒 Supermarket" or t, t == cityTab and "chipOn" or "chip", function()
				cityTab = t
				render()
			end, i)
		end
		if cityTab == "Business" then
			shopPage(sheetBody, selectedCity)
		elseif cityTab == "Supermarket" then
			roomUI.smPage(sheetBody, selectedCity)
		elseif cityTab == "Depot" then
			depotList(sheetBody, selectedCity)
		elseif cityTab == "Life" then
			lifePage(sheetBody, selectedCity)
		elseif cityTab == "Land" then
			landPage(sheetBody, selectedCity)
		elseif cityTab == "HQ" then
			hqPage(sheetBody, selectedCity)
		elseif cityTab == "Gov" then
			govPage(sheetBody, selectedCity)
		else
			comingSoon(sheetBody, cityTab)
		end
	elseif sheetMode == "empire" then
		text(sheetHead, "Empire", 28, T.ink, BOLD, 1)
		local total = 0
		for _, b in ipairs(state.biz) do
			total += bizProfit(b)
		end
		text(sheetHead, ("%d sites · %d shops · %s/hr"):format(#state.biz, #(state.shops or {}), money(total * 3600 / Config.DaySeconds + HQ.ShopsHr(state))), 13, T.muted, SANS, 2)
		shopRows(sheetBody, nil, 0)
		bizList(sheetBody)
	elseif sheetMode == "research" then
		text(sheetHead, "Research", 28, T.ink, BOLD, 1)
		comingSoon(sheetBody, "Research")
	elseif sheetMode == "saves" then
		text(sheetHead, "Saves", 28, T.ink, BOLD, 1)
		text(sheetHead, "Your game saves to Roblox automatically every few game days and when you leave.", 13, T.muted, SANS, 2)
		section(sheetBody, "This save", 1)
		text(sheetBody, ("Day %d · cash %s · net worth %s · %d businesses"):format(state.days or 0, money(state.cash), money(netWorth()), #state.biz), 13, T.ink, MONO, 2)
		if isDev then
			importBox(sheetBody)
		end
	end
end

-- Phone pages -------------------------------------------------------------------------------------------------------------------
local function renderPhone(target, appKey, plain)
	local DashMod = target and appKey and not plain and require(Shared:WaitForChild("Dash"))
	if DashMod and DashMod.Has(appKey) then
		DashMod.Render(target, appKey, {
			state = state,
			act = act,
			isDev = isDev,
			exAct = exActC,
			go = function(w)
				openBizDash(w) -- "desk:<page>" / "app:<phone app>"
			end,
			repaint = function()
				render()
			end,
			phoneCard = function(parent, key)
				local inner = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 999 }, DashMod.ui.card(parent, "All controls"))
				vlist(inner, 8)
				renderPhone(inner, key, true)
			end,
		})
		return
	end
	if not target then
		clear(screen)
	end
	local app = appKey or phoneApp
	if not target and not app then
		local clock = make("TextLabel", {
			Name = "Clock",
			BackgroundTransparency = 1,
			Text = (clockLabel.Text:match("^(%d+:%d+)") or clockLabel.Text),
			Font = BOLD,
			TextSize = 44,
			TextScaled = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = T.ink,
			Size = UDim2.new(1, 0, 0, 50),
			Position = UDim2.new(0, 0, 0, 18),
		}, screen)
		make("TextLabel", {
			BackgroundTransparency = 1,
			Text = "Day " .. tostring((state.days or 0) + 1) .. ((clockLabel.Text:match("^%d+:%d+ %a+(.*)$")) or ""),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Font = SANS,
			TextSize = 13,
			TextColor3 = T.muted,
			Size = UDim2.new(1, 0, 0, 16),
			Position = UDim2.new(0, 0, 0, 68),
		}, screen)
		local grid = make("ScrollingFrame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -24, 1, -110),
			Position = UDim2.new(0, 12, 0, 98),
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 0,
			BorderSizePixel = 0,
		}, screen)
		make("UIGridLayout", {
			CellSize = UDim2.new(0, 88, 0, 84),
			CellPadding = UDim2.new(0, 6, 0, 4),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, grid)
		for i, a in ipairs(APPS) do
			if not APPS.off[a[1]] then
				local cell = make("TextButton", { Text = "", BackgroundTransparency = 1, LayoutOrder = i }, grid)
				local icon = corner(make("TextLabel", {
					BackgroundColor3 = Color3.fromHex(a[3]),
					Text = a[4],
					TextSize = 26,
					Font = SANS,
					TextColor3 = Color3.new(1, 1, 1),
					Size = UDim2.new(0, 54, 0, 54),
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0, 0, 2),
				}, cell), 14)
				icon.Active = false
				make("TextLabel", {
					BackgroundTransparency = 1,
					Text = a[2],
					Font = SANS,
					TextSize = 12,
					TextColor3 = T.ink,
					Size = UDim2.new(1, 0, 0, 16),
					Position = UDim2.new(0, 0, 0, 60),
				}, cell)
				cell.Activated:Connect(function()
					phoneApp = a[1]
					render()
				end)
			end
		end
		return
	end
	local body
	if target then
		body = target
	else
	local a = APP_BY_KEY[app]
	local bar = make("Frame", { BackgroundColor3 = Color3.fromHex(a[3]), BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 52) }, screen)
	local back = make("TextButton", {
		Text = "‹ Home",
		Font = BOLD,
		TextSize = 14,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 70, 1, 0),
		Position = UDim2.new(0, 12, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
	}, bar)
	back.Activated:Connect(function()
		phoneApp = nil
		render()
	end)
	make("TextLabel", {
		BackgroundTransparency = 1,
		Text = a[4] .. "  " .. a[2],
		Font = BOLD,
		TextSize = 16,
		TextColor3 = Color3.new(1, 1, 1),
		Size = UDim2.new(1, -100, 1, 0),
		Position = UDim2.new(0, 84, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
	}, bar)
	body = scroller(screen, UDim2.new(1, -24, 1, -64), UDim2.new(0, 12, 0, 60))
	end
	if app == "wallet" then
		section(body, "Balance", 1)
		text(body, money(state.cash), 30, T.good, MONO, 2)
		local total = 0
		for _, b in ipairs(state.biz) do
			total += bizProfit(b)
		end
		text(body, ("Net worth %s"):format(money(netWorth())), 13, T.ink, MONO, 3)
		text(body, ("Businesses earn about %s%s a day"):format(total >= 0 and "+" or "", money(total)), 13, T.muted, SANS, 4)
	elseif app == "hq" then
		-- Web HQ app tabs (Staff, Depots, Dashboard, Logistics, Network)
		if HQ.Any(state) then
			enterBtn(body, -1, "🏢 Enter office", "hq", "🏢 HQ office")
		end
		local tabs = buttonRow(body, 0)
		for _, t in ipairs({ { "dash", "📊 Dashboard" }, { "staff", "👷 Staff & tax" }, { "depots", "📦 Depots" }, { "logi", "🚚 Logistics" }, { "net", "🌐 Network" } }) do
			pill(tabs, t[2], hqTab == t[1] and "solid" or "ghost", function()
				hqTab = t[1]
				render()
			end)
		end
		local homeCi = (state.home and state.home.city) or (state.biz[1] and state.biz[1].city) or 1
		if hqTab == "staff" then
			hqPage(body, homeCi)
			return
		elseif hqTab == "depots" then
			depotList(body, nil)
			return
		elseif hqTab == "logi" then
			fleetSection(body, homeCi, 1)
			return
		elseif hqTab == "net" then
			section(body, "HQ network", 1)
			local cs = HQ.Countries(state)
			text(body, ("Country HQs: %d · links %d · upkeep %s/hr"):format(#cs, #HQ.Links(state), money(HQ.TotalUpkeep(state))), 13, T.ink, MONO, 2)
			for i, l in ipairs(HQ.Links(state)) do
				text(body, ("%s ↔ %s · +%d%%"):format(tostring(l.a or l[1]), tostring(l.b or l[2]), math.floor((l.bonus or 0.03) * 100 + 0.5)), 13, T.good, SANS, 2 + i)
			end
			return
		end
		section(body, "My companies", 1)
		text(body, "Each company has its own businesses and profits account. Shop profits are paid into it; withdraw to your personal account.", 12, T.muted, SANS, 2)
		local h = Companies.Hr(state)
		for i, co in ipairs(Companies.State(state).l) do
			local r = row(body, 2 + i)
			local hr = h[co.id] or { n = 0, pr = 0, rev = 0 }
			text(r, ("%s%s · <b>%s</b>"):format(co.n, i == 1 and " (main)" or "", money(co.bal)), 14, T.ink, BOLD, 1).RichText = true
			text(r, ("%d business%s · profit %s/hr · revenue %s/hr · withdrawn %s"):format(hr.n, hr.n == 1 and "" or "es", money(hr.pr), money(hr.rev), money(co.wd or 0)), 12, T.muted, SANS, 2)
			local br = buttonRow(r, 3)
			pill(br, "Withdraw all", co.bal >= 1 and "solid" or "ghost", function()
				act("cowd", co.id)
			end)
			if i > 1 then
				pill(br, "Close", "ghost", function()
					act("coclose", co.id)
				end)
			end
		end
		local nr = row(body, 40)
		text(nr, ("Register a new company (%s, up to %d)"):format(money(Companies.CFG.fee), Companies.CFG.max), 14, T.ink, BOLD, 1)
		local box = corner(make("TextBox", {
			Text = "",
			PlaceholderText = "Company name",
			ClearTextOnFocus = false,
			TextColor3 = T.ink,
			PlaceholderColor3 = T.muted,
			BackgroundColor3 = T.space,
			Font = SANS,
			TextSize = 14,
			Size = UDim2.new(1, 0, 0, 34),
			LayoutOrder = 2,
		}, nr), 8)
		pill(buttonRow(nr, 3), "Register", "solid", function()
			act("conew", box.Text)
		end)
		section(body, "Land sites", 50)
		local holder = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 51 }, body)
		vlist(holder, 8)
		bizList(holder)
	elseif app == "market" then
		depotList(body, nil)
	elseif app == "news" then
		for i, n in ipairs(newsLog) do
			text(body, n, 13, i == 1 and T.ink or T.muted, SANS, i)
		end
	elseif app == "calc" then
		local out = text(body, "0", 30, T.ink, MONO, 1)
		local input = corner(make("TextBox", {
			Text = "",
			PlaceholderText = "e.g. 6200*3+420",
			ClearTextOnFocus = false,
			TextColor3 = T.ink,
			PlaceholderColor3 = T.muted,
			BackgroundColor3 = T.space,
			Font = MONO,
			TextSize = 16,
			Size = UDim2.new(1, 0, 0, 40),
			LayoutOrder = 2,
		}, body), 8)
		input:GetPropertyChangedSignal("Text"):Connect(function()
			local expr = input.Text
			if expr:match("^[%d%.%+%-%*/%(%)%s]+$") then
				-- simple left-to-right evaluator (no loadstring on clients)
				local ok, v = pcall(function()
					local tokens = {}
					for num, opch in expr:gsub("%s", ""):gmatch("([%d%.]*)([%+%-%*/]?)") do
						if num ~= "" then
							table.insert(tokens, tonumber(num))
						end
						if opch ~= "" then
							table.insert(tokens, opch)
						end
					end
					-- * and / first
					local i = 2
					while i <= #tokens do
						if tokens[i] == "*" or tokens[i] == "/" then
							local r = tokens[i] == "*" and tokens[i - 1] * tokens[i + 1] or tokens[i - 1] / tokens[i + 1]
							tokens[i - 1] = r
							table.remove(tokens, i)
							table.remove(tokens, i)
						else
							i += 2
						end
					end
					local acc = tokens[1]
					for j = 2, #tokens, 2 do
						acc = tokens[j] == "+" and acc + tokens[j + 1] or acc - tokens[j + 1]
					end
					return acc
				end)
				out.Text = ok and v and tostring(v) or "…"
			end
		end)
	elseif app == "freight" then
		local l = state.logi or { trucks = 2, up = {}, offers = {}, jobs = {}, done = 0, earned = 0 }
		local hubs = Logistics.Hubs(state)
		text(body, ("%d contract trucks · %d busy · %d delivered · %s earned"):format(l.trucks, #(l.jobs or {}), l.done or 0, money(l.earned or 0)), 13, T.ink, MONO, 1)
		local n = 2
		if #hubs == 0 then
			text(body, "Own a Trucking company in a city to get haulage contracts from rivals there.", 12, T.muted, SANS, 2)
		end
		if #(state.hired or {}) > 0 then
			n += 1
			section(body, "Hired shipments", n)
			for _, h in ipairs(state.hired) do
				n += 1
				text(body, ("%s: %d %s · %s → %s · %d min"):format(Retail.RIVALS[h.ri].n, math.floor(h.q), Data.Goods[h.g] and Data.Goods[h.g].name or h.g, Data.Cities[h.from].name, Data.Cities[h.to].name, math.max(0, math.ceil((h.arr - os.time()) / 60))), 12, T.muted, SANS, n)
			end
		end
		if #(l.jobs or {}) > 0 then
			n += 1
			section(body, "On the road", n)
			for _, j in ipairs(l.jobs) do
				n += 1
				text(body, ("%s → %s · %d t %s · %s · %d min"):format(Data.Cities[j.from].name, Data.Cities[j.to].name, j.tons, j.g, money(j.pay), math.max(0, math.ceil((j.arr - os.time()) / 60))), 12, T.muted, SANS, n)
			end
		end
		if #hubs > 0 then
			n += 1
			section(body, "Contract offers", n)
			for _, o in ipairs(l.offers or {}) do
				n += 1
				local r = row(body, n)
				text(r, ("%s → %s · %s"):format(Data.Cities[o.from].name, Data.Cities[o.to].name, money(o.pay)), 14, T.ink, BOLD, 1)
				text(r, ("%s · %d t %s · %d km · %d min"):format(Retail.RIVALS[o.ri].n, o.tons, o.g, math.floor(o.km), math.ceil(Logistics.JobSec(state, o) / 60)), 12, T.muted, SANS, 2)
				pill(buttonRow(r, 3), "Accept", "solid", function()
					act("contract", o.id)
				end)
			end
			if #(l.offers or {}) == 0 then
				n += 1
				text(body, "No offers right now. Rivals post new ones every minute or two.", 12, T.muted, SANS, n)
			end
		end
		for _, ci in ipairs(hubs) do
			n += 1
			section(body, "Hub: " .. Data.Cities[ci].name, n)
			local h = ((l.hub or {})[tostring(ci)]) or {}
			n += 1
			local hr = buttonRow(body, n)
			for _, u in ipairs(Logistics.HU) do
				local lv = h[u.k] or 0
				if lv < u.max then
					local p = math.floor(u.base * u.g ^ lv + 0.5)
					pill(hr, ("%s %d/%d · %s"):format(u.n, lv, u.max, money(p)), state.cash >= p and "chip" or "ghost", function()
						act("hubup", ci, u.k)
					end)
				else
					pill(hr, "✓ " .. u.n, "chipOn", function() end)
				end
			end
		end
		n += 1
		section(body, "Fleet upgrades", n)
		for _, u in ipairs(Logistics.LU) do
			n += 1
			local lv = u.k == "trucks" and (l.trucks - 2) or ((l.up or {})[u.k] or 0)
			local r = row(body, n)
			text(r, ("%s%s"):format(u.n, u.k ~= "trucks" and (" · " .. lv .. "/" .. u.max) or ""), 14, T.ink, BOLD, 1)
			text(r, u.d, 12, T.muted, SANS, 2)
			local br = buttonRow(r, 3)
			if u.k == "trucks" or lv < u.max then
				local p = Logistics.UpCost(state, u.k)
				pill(br, "Buy · " .. money(p), state.cash >= p and "solid" or "ghost", function()
					act("logiup", u.k)
				end)
			end
			if u.k == "dispatch" and lv > 0 then
				pill(br, l.auto ~= false and "Auto-dispatch on" or "Auto-dispatch off", l.auto ~= false and "chipOn" or "chip", function()
					act("logiauto")
				end)
			end
		end
	elseif app == "research" then
		local done = 0
		for _ in pairs(state.tech or {}) do
			done += 1
		end
		local rate = Research.Rate(state, Economy.EffHa, function(b)
			return Economy.CrewF(b, state)
		end)
		text(body, ("%d RP · earning %.1f RP/day · %d / %d researched"):format(math.floor(state.rp or 0), rate, done, #Research.TECH), 13, T.ink, MONO, 1)
		text(body, "Build research labs on industrial land to earn points faster. Tiers 3-4 need an advanced research licence (any city's Gov tab). Government techs need you to hold an office (any country).", 12, T.muted, SANS, 2)
		local n = 2
		for ti, tn in ipairs(Research.TIERS) do
			n += 1
			section(body, tn, n)
			for _, t in ipairs(Research.TECH) do
				if t.tier == ti - 1 then
					n += 1
					local st = Research.State(state, t, isDev)
					local r = row(body, n)
					text(r, (st == "done" and "✓ " or "") .. t.name, 14, st == "done" and T.good or T.ink, BOLD, 1)
					text(r, t.desc, 12, T.muted, SANS, 2)
					if st ~= "done" then
						local ok = st == "open" and (state.rp or 0) >= t.rp and state.cash >= t.cash
						local lbl = st == "open" and ("Research · %d RP + %s"):format(t.rp, money(t.cash))
							or st == "locked" and "Locked: research earlier steps" or Research.Why(state, t, st)
						pill(buttonRow(r, 3), lbl, ok and "solid" or "ghost", function()
							act("research", t.key)
						end)
					end
				end
			end
		end
	elseif app == "weather" then
		local sI = WX.SsnIdx(nil)
		local sn = WX.SSN[sI]
		text(body, ("%s %s in the north · %d days left"):format(sn[3], sn[2], WX.SsnLeft()), 13, T.ink, MONO, 1)
		text(body, "Seasons follow the real calendar and flip south of the equator. Disasters cut income in a city for a few days and cost repairs. Insurance cuts repair bills 80% and income loss 65%.", 12, T.muted, SANS, 2)
		local n = 2
		-- weather storms (web phone "weather": active storms, else clear skies, then the next storm)
		do
			local now = workspace:GetServerTimeNow()
			local act = WX.Storms(now)
			for _, x in ipairs(act) do
				n += 1
				text(body, ("🌀 Storm near %s · ends in %s"):format(WX.StormNear(x, now), WX.FmtDur(x["end"] - now)), 13, T.bad, BOLD, n)
			end
			if #act == 0 then
				n += 1
				text(body, "Clear skies · No storms anywhere right now.", 13, T.ink, SANS, n)
			end
			local up = WX.NextStorm(now)
			if up then
				n += 1
				text(body, ("Next storm: %s · %.1f h"):format(os.date("%a %H:%M", math.floor(up.start)), (up["end"] - up.start) / 3600), 12, T.muted, SANS, n)
			end
		end
		local act0 = (state.dsx or {}).act or {}
		if next(act0) then
			n += 1
			section(body, "Active disasters", n)
			for id, a in pairs(act0) do
				local c, K = Data.Cities[tonumber(id)], WX.DZ.k[a.k]
				if c and K then
					n += 1
					text(body, ("%s %s in %s · %d%% income · %d days left"):format(K.i, K.n, c.name, math.floor(WX.DzMult(state, tonumber(id)) * 100 + 0.5), a.left), 13, T.bad, SANS, n)
				end
			end
		end
		n += 1
		section(body, "Your cities", n)
		local seen = {}
		local function cityRow(ci)
			if seen[ci] then
				return
			end
			seen[ci] = true
			local c = Data.Cities[ci]
			n += 1
			local r = row(body, n)
			local s2 = WX.SSN[WX.SsnIdx(c)]
			text(r, ("%s %s · %s"):format(s2[3], c.name, s2[2]), 14, T.ink, BOLD, 1)
			local ins = ((state.dsx or {}).ins or {})[tostring(ci)]
			text(r, ("Disaster risk %d%% · premium %s/day"):format(math.floor(WX.Haz(c) * 100 + 0.5), money(WX.Prem(state, ci))), 12, T.muted, SANS, 2)
			pill(buttonRow(r, 3), ins and "Insured · cancel" or "Insure", ins and "chipOn" or "solid", function()
				act("gx", "ins", ci)
			end)
		end
		for _, b in ipairs(state.biz) do
			cityRow(b.city)
		end
		for _, x in ipairs(state.shops or {}) do
			cityRow(x.city)
		end
		if not next(seen) then
			n += 1
			text(body, "Own a business to insure its city.", 12, T.muted, SANS, n)
		end
		local hist = (state.dsx or {}).hist or {}
		if #hist > 0 then
			n += 1
			section(body, "Recent disasters", n)
			for _, e in ipairs(hist) do
				local c, K = Data.Cities[e.c], WX.DZ.k[e.k]
				if c and K then
					n += 1
					text(body, ("%s %s · %s%s"):format(K.i, c.name, K.n, e.rep > 0 and (" · repairs " .. money(e.rep)) or ""), 12, T.muted, SANS, n)
				end
			end
		end
	elseif app == "lotto" then
		local inc = WX.Inc(state)
		local t = state.lto or {}
		local tk = t.tk or {}
		text(body, ("Scratch card %s · lottery ticket %s · next draw day %d"):format(money(WX.ScrP(inc)), money(WX.TkP(inc)), WX.LtNext(state)), 13, T.ink, MONO, 1)
		text(body, ("Spent %s · won %s. Pick 3 of 20: 2 matches pays 6x, 3 pays 500x."):format(money(t.spent or 0), money(t.won or 0)), 12, T.muted, SANS, 2)
		if t.card then
			text(body, table.concat(t.card.s, "  ") .. (t.card.v > 0 and ("   Won " .. money(t.card.v)) or "   No win"), 22, T.ink, BOLD, 3)
		end
		local br = buttonRow(body, 4)
		pill(br, "Free daily card", "solid", function()
			act("gx", "ltfree")
		end)
		pill(br, "Scratch · " .. money(WX.ScrP(inc)), "ghost", function()
			act("gx", "ltscr")
		end)
		section(body, ("Your tickets (%d / %d)"):format(#tk, WX.LT.maxTk), 5)
		local br2 = buttonRow(body, 6)
		pill(br2, "Buy 1", "solid", function()
			act("gx", "ltbuy", 1)
		end)
		pill(br2, "Buy 5", "ghost", function()
			act("gx", "ltbuy", 5)
		end)
		local n = 6
		for _, k in ipairs(tk) do
			n += 1
			text(body, table.concat(k.n, " - "), 13, T.ink, MONO, n)
		end
		if #(t.hist or {}) > 0 then
			n += 1
			section(body, "Past draws", n)
			for _, h in ipairs(t.hist) do
				n += 1
				text(body, ("Day %d · %s · %s"):format(h.day, table.concat(h.nums, "-"), h.n > 0 and (h.won > 0 and ("won " .. money(h.won)) or "no win") or "no tickets"), 12, T.muted, SANS, n)
			end
		end
	elseif app == "club" then
		local cl = (state.spt or {}).cl or {}
		text(body, ("Season ends in %d days · %d trophies"):format(WX.SpLeft(state), (state.spt or {}).tr or 0), 13, T.ink, MONO, 1)
		text(body, "Own a club in a city where you have a business. Win the league and your businesses there earn more next season; reach the playoffs for half that.", 12, T.muted, SANS, 2)
		local n = 2
		for id, c0 in pairs(cl) do
			local c, Tt = Data.Cities[tonumber(id)], WX.SP.tiers[c0.t]
			if c and Tt then
				n += 1
				local r = row(body, n)
				text(r, c0.n .. " · " .. Tt.n, 14, T.ink, BOLD, 1)
				local h = (c0.hist or {})[1]
				text(r, ("Win chance %d%% · upkeep %s/day%s%s"):format(math.floor(WX.SpP(c0) * 100 + 0.5), money(WX.SpUpk(c0)), h and (" · last %d-%d"):format(h.w, h.l) or "", WX.SpMult(state, tonumber(id)) > 1 and (" · +%d%% now"):format(math.floor(c0.bv * 100 + 0.5)) or ""), 12, T.muted, SANS, 2)
				local br = buttonRow(r, 3)
				if c0.b < WX.SP.maxB then
					pill(br, "Raise budget · " .. money(Tt.c * 0.2 * (c0.b + 1)), "solid", function()
						act("gx", "spbud", id)
					end)
				end
				pill(br, "Sell · " .. money(c0.paid * WX.SP.sell), "ghost", function()
					act("gx", "spsell", id)
				end)
			end
		end
		n += 1
		section(body, "Buy a club", n)
		local seen = {}
		local cities = {}
		for _, b in ipairs(state.biz) do
			if not seen[b.city] then
				seen[b.city] = true
				table.insert(cities, b.city)
			end
		end
		for _, x in ipairs(state.shops or {}) do
			if not seen[x.city] then
				seen[x.city] = true
				table.insert(cities, x.city)
			end
		end
		for _, ci in ipairs(cities) do
			if not cl[tostring(ci)] then
				n += 1
				local r = row(body, n)
				text(r, Data.Cities[ci].name, 14, T.ink, BOLD, 1)
				local br = buttonRow(r, 2)
				for ti, Tt in ipairs(WX.SP.tiers) do
					pill(br, ("%s · %s"):format(Tt.n, money(Tt.c)), state.cash >= Tt.c and "solid" or "ghost", function()
						act("gx", "spbuy", ci, ti)
					end)
				end
			end
		end
		if #cities == 0 then
			n += 1
			text(body, "Own a business first.", 12, T.muted, SANS, n)
		end
	elseif app == "govt" then
		-- the Leader's antitrust case card (web mlPhone): cases against other players in the country you lead (Shared/ATCase.lua)
		local ib = type(state.ml) == "table" and type(state.ml.ib) == "table" and state.ml.ib or {}
		if #ib > 0 then
			local AT = require(Shared:WaitForChild("Antitrust"))
			-- own LayoutOrders before the presidential office buttons (0) and the country list (1+)
			text(body, "⚖️ Antitrust cases", 13, Color3.fromHex("fca5a5"), BOLD, -20)
			for i, x in ipairs(ib) do
				local c = Data.Cities[tonumber(x.city) or 0]
				local fine = math.max(0, tonumber(x.fine) or 0)
				local r = row(body, -20 + i)
				text(r, ("<b>%s</b> owns %d%% of business types in %s (%s/hr). <font color=\"#fbbf24\">%s to rule</font>, then the AI decides.")
					:format(string.gsub(tostring(x.nm or "A tycoon"):sub(1, 20), "[<>&\"']", ""), math.clamp(tonumber(x.share) or 0, 0, 100), c and c.name or "?", money(tonumber(x.inc) or 0), AT.Dur(math.max(0, (tonumber(x.at) or 0) + AT.D.wait - os.time()))), 12, T.ink, SANS, 1)
				local br = buttonRow(r, 2)
				for _, b in ipairs({ { "o", "Open probe · fine " .. money(fine), "b91c1c" }, { "w", "Wave through · approval −" .. AT.D.wave, "374151" }, { "d", ("Take a deal · %s, scandal risk"):format(money(fine * AT.D.bribe)), "a16207" } }) do
					local pb = pill(br, b[2], "solid", function()
						act("atrule", x.id, b[1])
					end)
					pb.BackgroundColor3 = Color3.fromHex(b[3])
					pb.TextColor3 = Color3.new(1, 1, 1)
				end
			end
		end
		if state.pol and (state.pol.r or -1) >= #Office.O then
			enterBtn(body, 0, "🏛 Enter presidential office", "pres", "🏛 Presidential office")
			local pb = pill(buttonRow(body, 0), "🖥 Presidential computer", "solid", function()
				openPresPC()
			end)
			pb.BackgroundColor3 = Color3.fromHex("7c2d12")
			pb.TextColor3 = Color3.new(1, 1, 1)
		end
		text(body, "Governments where you do business. Open a city's Gov tab to lobby, fund parties or apply for licences.", 12, T.muted, SANS, 1)
		local n = 1
		for _, cn in ipairs(Gov.COUNTRIES) do
			local gs = (state.gov or {})[cn]
			if gs and Gov.OwnsIn(state, cn) then
				local P = Gov.PARTIES[gs.party]
				n += 1
				local r = row(body, n)
				text(r, ('<font color="#%s">■</font> %s · %s'):format(P.col, cn, P.n), 14, T.ink, BOLD, 1)
				text(r, ("Approval %d%% · tax %s · wage %s%s%s"):format(math.floor(gs.appr + 0.5), Gov.LAWS.tax.v[gs.laws.tax + 1], Gov.LAWS.wage.v[gs.laws.wage + 1], gs.ctrl and " · you control it" or "", (gs.strike or 0) > os.time() and " · ⚠ strike" or ""), 12, T.muted, SANS, 2)
			end
		end
		if n == 1 then
			text(body, "Open a business somewhere first.", 12, T.muted, SANS, 2)
		end
		if state.pol and (state.pol.r or -1) >= 1 then
			n = officeBox(body, n, state.pol.c)
		end
		n = warList(body, nil, n + 1)
		do -- web govSummary: World War banner and tensHtml(null) (Shared/WWar.lua)
			local WWm = require(Shared:WaitForChild("WWar"))
			WWm.Pull()
			if WWm.Banner(state) then
				n += 1
				text(body, WWm.Banner(state), 14, T.bad, BOLD, n)
			end
			n = WWm.TensUI(body, nil, n, { state = state, act = act, section = section, row = row, text = text, buttons = buttonRow, pill = pill, money = money, T = T, SANS = SANS, BOLD = BOLD, dev = isDev })
		end
		if not (state.wars and #state.wars > 0) then
			text(body, "The world is calm: no conflicts right now.", 12, T.muted, SANS, n + 1)
		end
	elseif app == "obank" then
		local o = state.ob
		local E = state.econ or { base = OB.C.baseRate, ph = 2 }
		local P = OB.C.econ[E.ph] or OB.C.econ[2]
		if not o then
			text(body, ("Economy: %s · central bank rate %.2f%%"):format(P.n, E.base * 100), 13, T.ink, MONO, 1)
			text(body, ("Found your own bank: take deposits, approve loans, grow from Small to Regional to Major. Needs %s net worth and %s (licence + starting capital)."):format(money(OB.C.unlockNW), money(OB.C.license + OB.C.minCapital)), 12, T.muted, SANS, 2)
			pill(buttonRow(body, 3), "Found a bank · " .. money(OB.C.license + OB.C.minCapital), "solid", function()
				act("ob", "found", "")
			end)
		else
			local t = OB.C.tiers[o.tier]
			local l = o.last
			text(body, ("%s · %s bank · %s · rate %.2f%%"):format(o.name, t.n, P.n, E.base * 100), 14, T.ink, BOLD, 1)
			text(body, ("Customers %d · deposits %s · reserves %s (%d%%) · loans %s · equity %s · reputation %d%s"):format(o.nc, money(o.deposits), money(o.reserves), math.floor(math.min(9, o.deposits > 0 and o.reserves / o.deposits or 9) * 100 + 0.5), money(OB.LoanBal(o)), money(o.capital or 0), math.floor(o.rep + 0.5), o.run > 0 and " · ⚠ BANK RUN" or ""), 12, T.muted, MONO, 2)
			if l then
				text(body, ("Last month: profit %s (income %s, costs %s, written off %s) · +%d / −%d customers"):format(money(l.p), money(l.inc), money(l.exp), money(l.wo or 0), l.add, l.lose), 12, l.p >= 0 and T.good or T.bad, SANS, 3)
			end
			text(body, ("A bank month is 15 minutes. Profit account %s (%d%% of each profitable month)."):format(money(o.pacct or 0), (o.psweep or 0.5) * 100), 12, T.muted, SANS, 4)
			local br = buttonRow(body, 5)
			pill(br, "Withdraw profit", "solid", function()
				act("ob", "pwd")
			end)
			do -- web obHealth, obPWd(v), obPBack, obpsw, obPull / obRepay, obauto, obnf, the default log
				local hs = OB.Health(state)
				text(body, ("Health %d/100%s"):format(hs.s, #hs.why > 0 and (" · " .. table.concat(hs.why, " · ")) or ""), 12, hs.s >= 70 and T.good or hs.s >= 40 and T.ink or T.bad, BOLD, 4)
				local pr = buttonRow(body, 5)
				pill(pr, "Withdraw half", "chip", function()
					act("ob", "pwd", (o.pacct or 0) / 2)
				end)
				pill(pr, "Profit → reserves", "chip", function()
					act("ob", "pback")
				end)
				for _, v in ipairs({ 0, 0.25, 0.5, 1 }) do
					pill(pr, (v > 0 and ("Sweep %d%%"):format(v * 100) or "Sweep off"), (o.psweep or 0.5) == v and "chipOn" or "chip", function()
						act("ob", "psweep", v)
					end)
				end
				local pr2 = buttonRow(body, 5)
				pill(pr2, "Borrow $1M from reserves", "ghost", function()
					act("ob", "pull", 1e6)
				end)
				if (o.owed or 0) > 0 then
					pill(pr2, "Repay founder loan " .. money(o.owed), "ghost", function()
						act("ob", "repay")
					end)
				end
				pill(pr2, o.autoCut == 0 and "Auto-cancel: off" or "Auto-cancel: on", o.autoCut == 0 and "chip" or "chipOn", function()
					act("ob", "autocut")
				end)
				for _, k in ipairs(OB.NF) do
					pill(pr2, (o.nf and o.nf[k[1]] == 0) and ("🔕 " .. k[2]) or ("🔔 " .. k[2]), (o.nf and o.nf[k[1]] == 0) and "ghost" or "chip", function()
						act("ob", "nf", k[1])
					end)
				end
				local dl = o.dlog or {}
				if #dl > 0 then
					local last = dl[#dl]
					text(body, ("Defaults so far: %d logged · last: %s, %s %s (month %d)"):format(#dl, last.n, money(last.bal), last.src, last.m or 0), 12, T.muted, SANS, 5)
				end
			end
			pill(br, (o.mg and o.mg.on) and ("Margin desk on · %s lent · %d%%"):format(money(o.mg.book or 0), OB.MG.rates[o.mg.r or 2] * 100) or "Margin desk off", (o.mg and o.mg.on) and "chip" or "ghost", function()
				act("ob", "mgon")
			end)
			if o.mg and o.mg.on then
				pill(br, "Margin rate", "ghost", function()
					act("ob", "mgrate")
				end)
			end
			pill(br, "Dividend · " .. money(OB.Free(o)), "ghost", function()
				act("ob", "div")
			end)
			pill(br, "Inject $1M", "ghost", function()
				act("ob", "inject", 1e6)
			end)
			pill(br, o.mgr and "Manager: on" or "Hire manager", o.mgr and "chipOn" or "chip", function()
				act("ob", "mgr")
			end)
			local br2 = buttonRow(body, 6)
			pill(br2, ("Deposit rate %.2f%% −"):format(o.depRate * 100), "chip", function()
				act("ob", "deprate", -0.0025)
			end)
			pill(br2, "+", "chip", function()
				act("ob", "deprate", 0.0025)
			end)
			pill(br2, ("Loan margin %+.2f%% −"):format(o.lm * 100), "chip", function()
				act("ob", "lm", -0.0025)
			end)
			pill(br2, "+", "chip", function()
				act("ob", "lm", 0.0025)
			end)
			local br3 = buttonRow(body, 7)
			pill(br3, "Min credit " .. o.crit.cr .. " −", "chip", function()
				act("ob", "crit", -20)
			end)
			pill(br3, "+", "chip", function()
				act("ob", "crit", 20)
			end)
			pill(br3, "Borrow $1M (central bank)", "ghost", function()
				act("ob", "emerg", 1e6)
			end)
			if o.emerg > 0 then
				pill(br3, "Repay " .. money(o.emerg), "ghost", function()
					act("ob", "emerg", -1)
				end)
			end
			-- web obMgrPrice / OBMAP (needs a manager) and the deposit auto-tracker (o.at, BANKCFG.atR)
			if o.mgr then
				text(body, ("Auto-pricing: %s · Match market sets loan and card margins to the fair %+.1f%% and the deposit rate to the market rate; Keep customers keeps margins between +1.5%% and fair and the deposit rate at or above market. Applied at the start of each bank month."):format(OB.MAP[(o.map or 0) + 1], OB.C.lmFair * 100), 12, T.muted, SANS, 8)
				local ar = buttonRow(body, 9)
				for i, nm in ipairs(OB.MAP) do
					pill(ar, nm, (o.map or 0) == i - 1 and "chipOn" or "chip", function()
						act("ob", "obmap", i - 1)
					end)
				end
			end
			text(body, (o.at or 0) > 0 and ("Deposit rate auto-tracks: base × %s = %.2f%%, reset every month"):format(tostring(o.at), E.base * o.at * 100) or "Deposit rate auto-track: off (manual)", 12, T.muted, SANS, 10)
			do
				local tr = buttonRow(body, 11)
				pill(tr, "Off", (o.at or 0) == 0 and "chipOn" or "chip", function()
					act("ob", "obat", 0)
				end)
				for _, r in ipairs(OB.C.atR) do
					pill(tr, "×" .. tostring(r), o.at == r and "chipOn" or "chip", function()
						act("ob", "obat", r)
					end)
				end
			end
			section(body, ("Loan applications (%d)"):format(#o.apps), 12)
			pill(buttonRow(body, 13), "Approve all eligible", "solid", function()
				act("ob", "approveall")
			end)
			local n = 13
			for i, a in ipairs(o.apps) do
				if i > 15 then
					break
				end
				n += 1
				local r = row(body, n)
				text(r, ("%s · %s over %d mo"):format(a.n, money(a.amt), a.term), 14, T.ink, BOLD, 1)
				text(r, ("Credit %d · %s risk · %.2f%%"):format(a.cr, OB.Risk(a.risk), a.rate * 100), 12, OB.Elig(o, a) and T.muted or T.bad, SANS, 2)
				local rb = buttonRow(r, 3)
				pill(rb, "Approve", "solid", function()
					act("ob", "approve", a.id)
				end)
				pill(rb, "Reject", "ghost", function()
					act("ob", "reject", a.id)
				end)
			end
			n += 1
			section(body, ("Card applications (%d) · card margin %+.2f%%"):format(#(o.capps or {}), (o.cm or 0) * 100), n)
			n += 1
			local cb = buttonRow(body, n)
			pill(cb, "Approve all eligible", "solid", function()
				act("ob", "capproveall")
			end)
			pill(cb, "Card margin −", "chip", function()
				act("ob", "cm", -0.0025)
			end)
			pill(cb, "+", "chip", function()
				act("ob", "cm", 0.0025)
			end)
			for i, a in ipairs(o.capps or {}) do
				if i > 8 then
					break
				end
				n += 1
				local r = row(body, n)
				text(r, ("%s · %s limit · %.2f%% APR"):format(a.n, money(a.lim), a.rate * 100), 13, T.ink, BOLD, 1)
				text(r, ("Credit %d · %s risk"):format(a.cr, OB.Risk(a.risk)), 12, OB.Elig(o, a) and T.muted or T.bad, SANS, 2)
				pill(buttonRow(r, 3), "Approve", "solid", function()
					act("ob", "capprove", a.id)
				end)
			end
			local cbal = 0
			for _, c in ipairs(o.cards or {}) do
				cbal += c.bal
			end
			n += 1
			section(body, ("Cards (%d / %d) · balances %s"):format(#(o.cards or {}), t.ccap, money(cbal)), n)
			local open = {}
			for _, k in ipairs(o.coll or {}) do
				if k.st == "open" then
					table.insert(open, k)
				end
			end
			n += 1
			section(body, ("Collections (%d open)"):format(#open), n)
			for i, k in ipairs(open) do
				if i > 8 then
					break
				end
				n += 1
				local r = row(body, n)
				text(r, ("%s · owes %s (%s)"):format(k.n, money(k.owed), k.src), 13, T.ink, BOLD, 1)
				text(r, ("%d%% chance · fee %s · %d tries"):format(math.floor(k.p * 100 + 0.5), money(OB.CFee(k)), k.att), 12, T.muted, SANS, 2)
				local rb = buttonRow(r, 3)
				pill(rb, "Collect", "solid", function()
					act("ob", "collect", k.id)
				end)
				pill(rb, "Offer settlement (30%)", "ghost", function()
					act("ob", "collect", k.id, "set")
				end)
				pill(rb, "Write off", "ghost", function()
					act("ob", "cclose", k.id)
				end)
			end
			n += 1
			section(body, ("Loan book (%d / %d) · recent payments oldest → newest"):format(#o.loans, t.lcap), n)
			local cmap = OB.CustMap(o)
			for i, x in ipairs(o.loans) do
				if i > 12 then
					break
				end
				n += 1
				-- web obPH dots: green paid, amber late, red default
				local ph, dots = cmap[x.cid] and cmap[x.cid].ph, {}
				for _, v in ipairs(ph and ph.h or {}) do
					table.insert(dots, ('<font color="#%s">▮</font>'):format(v > 0 and "4ade80" or v == 0 and "fbbf24" or "f87171"))
				end
				text(body, ("%s · %s left · %.2f%%%s%s"):format(x.n, money(x.bal), x.rate * 100, x.st == "late" and (" · LATE ×" .. x.miss) or "", #dots > 0 and ("  " .. table.concat(dots)) or ""), 12, x.st == "late" and T.bad or T.muted, SANS, n)
				if x.st == "late" then -- web obRevoke / obRevokeCust
					local rv = buttonRow(body, n)
					pill(rv, "Cancel loan", "ghost", function()
						act("ob", "rev", "l", x.id)
					end)
					if x.cid then
						pill(rv, "Close customer", "ghost", function()
							act("ob", "revc", x.cid)
						end)
					end
				end
			end
			-- web obTabs2 Analytics and Customers sheets (Shared/ObUI.lua, lazily required)
			n = require(Shared:WaitForChild("ObUI")).Render(body, n, { state = state, text = text, pill = pill, section = section, buttons = buttonRow, money = money, T = T, SANS = SANS, MONO = MONO, repaint = render })
		end
	elseif app == "ug" then
		local u = state.ug or { heat = 0, rep = 0, cd = {}, turf = {}, earned = 0 }
		local c, ci = UG.City(state)
		local htx, heat = UG.HeatTxt(u, os.time())
		UG.Live(text(body, ("%s · street rep %d · %s"):format(c.name, u.rep, htx), 13, heat > 66 and T.bad or T.ink, MONO, 1), u, c.name, T)
		local n = 1
		if state.jail and state.jail["until"] > os.time() then
			n += 1
			local r = row(body, n)
			text(r, ("⛓ In prison for %s · %d h %d m left"):format(state.jail.reason, (state.jail["until"] - os.time()) // 3600, ((state.jail["until"] - os.time()) % 3600) // 60), 14, T.bad, BOLD, 1)
			local bl, lc = UG.Fees(state)
			local br = buttonRow(r, 2)
			pill(br, "Post bail · " .. money(bl), "solid", function()
				act("ug", "bail")
			end)
			if (state.jail.lawyer or 0) == 0 then
				pill(br, "Hire lawyer · " .. money(lc), "ghost", function()
					act("ug", "lawyer")
				end)
			end
		end
		if u.gang then
			local ok, ht = UG.Cover(u)
			n += 1
			text(body, ("Gang cover: −%d%% heat, +%d%% success"):format(math.floor((1 - ht) * 100 + 0.5), math.floor(ok * 100 + 0.5)), 12, T.good, SANS, n)
		end
		for _, j in ipairs(UG.J) do
			n += 1
			local r = row(body, n)
			local cd = math.max(0, ((u.cd or {})[j.k] or 0) - os.time())
			local lock = (j.rep and u.rep < j.rep) or (j.gang and (not u.gang or u.gang.m < j.gang))
			text(r, ("%s · ~%s"):format(j.n, money(UG.Pay(state, j))), 14, T.ink, BOLD, 1)
			text(r, ("%s %d%% odds · +%.1f%% heat%s"):format(j.d, math.floor(UG.Ok(u, j) * 100 + 0.5), UG.Heat(u, j), j.rep and (" · " .. j.rep .. " rep") or ""), 12, T.muted, SANS, 2)
			pill(buttonRow(r, 3), cd > 0 and ("Lie low %ds"):format(cd) or lock and "Locked" or "Do it", (cd > 0 or lock) and "ghost" or "solid", function()
				act("ug", "do", j.k)
			end)
		end
		n += 1
		pill(buttonRow(body, n), ("Bribe a detective %s (−35%% heat)"):format(money(UG.Bribe(state))), "ghost", function()
			act("ug", "bribe")
		end)
		n += 1
		section(body, "Gang", n)
		if not u.gang then
			n += 1
			local br = buttonRow(body, n)
			for i, g in ipairs(UG.GANGS) do
				pill(br, "Join " .. g[1], "chip", function()
					act("ug", "join", i)
				end)
			end
			pill(br, "Start your own gang · $50,000", "solid", function()
				act("ug", "found")
			end)
		else
			local tf = {}
			for id in pairs(u.turf or {}) do
				table.insert(tf, Data.Cities[tonumber(id)].name)
			end
			n += 1
			text(body, ('<font color="#%s">%s</font> · %d members%s'):format(u.gang.col, u.gang.n, u.gang.m, u.gang.own and (" · turf: %s · earned %s"):format(#tf > 0 and table.concat(tf, ", ") or "none", money(u.earned or 0)) or ""), 13, T.ink, BOLD, n)
			n += 1
			local br = buttonRow(body, n)
			if u.gang.own then
				pill(br, "Recruit · " .. money(UG.RecruitCost(u)), "solid", function()
					act("ug", "recruit")
				end)
				pill(br, ("Take over %s (needs %d)"):format(c.name, 3 + c.size * 2), "solid", function()
					act("ug", "turf", ci)
				end)
			end
			pill(br, "Leave the gang", "ghost", function()
				act("ug", "leave")
			end)
		end
		n += 1
		text(body, "Turf pays protection money every hour but slowly adds heat. Every arrest goes on your record and can mean prison time (real hours).", 12, T.muted, SANS, n)
	elseif app == "space" then
		if not Research.Has(state, "spaceport") then
			text(body, "🔒 Space program", 15, T.ink, BOLD, 1)
			text(body, "Run your own orbital launches and satellite fleet. Unlocks with the Launch complex research (after Rocketry and Satellites), then build a Spaceport on industrial land.", 12, T.muted, SANS, 2)
		else
			local sp = state.space or { fl = {}, log = {} }
			text(body, ("🚀 %d satellites in orbit · demand +%.1f%% (cap +50%%) · failure chance %.1f%% · data fees earned %s"):format(state.sats or 0, math.min(50, (state.sats or 0) * 0.5), Space.Fail(state) * 100, money(sp.inc or 0)), 13, T.ink, MONO, 1)
			text(body, ("Each launch uses one orbital launch from a spaceport city's depot; the government pays %s for it. Satellites wear out over %d hours."):format(money(Space.Pay()), Space.C.life), 12, T.muted, SANS, 2)
			local n = 2
			for ci, inv in pairs(state.inv or {}) do
				local q = math.floor(inv.launches or 0)
				if q >= 1 then
					local c = Data.Cities[tonumber(ci)]
					n += 1
					local r = row(body, n)
					text(r, ("%s · %d launch%s ready"):format(c.name, q, q == 1 and "" or "es"), 14, T.ink, BOLD, 1)
					local br = buttonRow(r, 2)
					for _, k in ipairs(Space.ORDER) do
						pill(br, Space.T[k][2] .. " " .. Space.T[k][1], "solid", function()
							act("space", "launch", tonumber(ci), k)
						end)
					end
				end
			end
			if n == 2 then
				n += 1
				text(body, "No launches ready. Spaceports turn engines, satellites and fuel into orbital launches.", 12, T.muted, SANS, n)
			end
			n += 1
			section(body, "Your fleet", n)
			for _, k in ipairs(Space.ORDER) do
				n += 1
				text(body, ("%s %s × %d · %s"):format(Space.T[k][2], Space.T[k][1], Space.Cnt(state, k), Space.T[k][3]), 12, T.muted, SANS, n)
			end
			for i = #sp.fl, math.max(1, #sp.fl - 9), -1 do
				local x = sp.fl[i]
				n += 1
				local r = row(body, n)
				text(r, ("#%d %s %s · health %d%%"):format(x.id, Space.T[x.t][2], Space.T[x.t][1], math.floor(Space.Hp(x))), 13, T.ink, SANS, 1)
				local br = buttonRow(r, 2)
				pill(br, "Replace", "ghost", function()
					act("space", "deorbit", x.id, "rep")
				end)
				pill(br, "Deorbit", "ghost", function()
					act("space", "deorbit", x.id)
				end)
			end
			-- mission control panel (web spDraw ov KPIs + wr tab: spRate, spEta, SPAI cadence, spFeed both ways)
			do
				local now, P = os.time(), Space.Ports(state)
				local ready, rate, eta, spy = 0, Space.Rate(state, P), Space.Eta(state, P), Space.Cnt(state, "spy") > 0
				for _, p in ipairs(P) do
					ready += math.floor(p.st.launches)
				end
				n += 1
				section(body, "📊 Mission control", n)
				n += 1
				text(body, ("Launches ready %d · next launch %s · launch rate %.1f/day (%d spaceport%s · 1 day = 1 real hour)"):format(ready, ready > 0 and "Ready now" or #P > 0 and Space.Dur(eta) or "Build a spaceport", rate, #P, #P == 1 and "" or "s"), 13, T.ink, MONO, n)
				n += 1
				section(body, "Government & AI space programs", n)
				for _, a in ipairs(Space.AI) do
					n += 1
					text(body, ("%s (%s) · %s satellites · %.1f launches/day"):format(a[1], a[2], money(Space.AiSats(a, now)):sub(2), Space.AiRate(a)), 12, T.muted, SANS, n)
				end
				n += 1
				text(body, ("🧑‍🚀 You · %d satellites · %.1f launches/day"):format(state.sats or 0, rate), 12, T.ink, BOLD, n)
				for dir = 1, -1, -2 do
					n += 1
					section(body, dir > 0 and "Upcoming launches" or "Recent launches", n)
					for _, e in ipairs(Space.Feed(now, 10, dir)) do
						n += 1
						text(body, ("%s · %s · %s · %s"):format(os.date("%H:%M", e.t), dir > 0 and Space.In(e.t, now) or Space.Ago(e.t, now), e.a, spy and (Space.T[e.ty][2] .. " " .. Space.T[e.ty][1] .. (dir > 0 and " · scheduled" or e.ok and " · success" or " · failed")) or (dir > 0 and "classified · scheduled" or "classified · launched")), 12, T.muted, SANS, n)
					end
				end
				if not spy then
					n += 1
					text(body, "Put a spy satellite in orbit to see payloads and outcomes.", 12, T.muted, SANS, n)
				end
			pcall(function() -- web spDraw tabs: Overview / Fleet orbit table / Launch log (Shared/MissionCtl.lua)
					n = require(Shared:WaitForChild("MissionCtl")).UI(state, { body = body, n = n, text = text, row = row, section = section, buttons = buttonRow, pill = pill, act = act, money = money, T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, render = render, Data = Data })
				end)
			end
			n += 1
			section(body, "🌙 Moon colonies", n)
			n += 1
			if not Colony.Gov(state) then
				text(body, "Only a player who holds office can run a national space colony (Gov tab).", 12, T.muted, SANS, n)
			elseif not Research.Has(state, "lunar") then
				text(body, "Research Lunar outpost to found colonies on the Moon.", 12, T.muted, SANS, n)
			else
				text(body, ("Missions take %d h each way and fly from a spaceport depot. Colonies dig ore and research while supplies last."):format(Colony.C.days), 12, T.muted, SANS, n)
				local port
				for ci, inv in pairs(state.inv or {}) do
					if (inv.launches or 0) >= 1 then
						port = tonumber(ci)
						break
					end
				end
				for i, site in ipairs(Colony.SITES) do
					local x = Colony.Get(state, i)
					local ai = not x and (Colony.Held(state, i) or Colony.Ai(state, i)) or nil
					n += 1
					local r = row(body, n)
					local d
					if x then
						d = ("%s · level %d · supplies %d days · ore %d %s · defence %d"):format(site[1], x.lv, math.floor(Colony.Sup(x)), math.floor(x.ore), Data.Goods[site[2]] and Data.Goods[site[2]].name or site[2], Colony.DefFull(x))
					elseif ai then
						d = ("%s · held by %s (level %d, defence %d)"):format(site[1], ai.a, ai.lv, ai.def)
					else
						d = site[1] .. " · free"
					end
					text(r, d, 13, x and T.good or T.ink, SANS, 1)
					local br = buttonRow(r, 2)
					for _, k in ipairs(Colony.TORDER) do
						local ok = (k == "found" and not x and not ai) or (k == "assault" and ai) or (x and k ~= "found" and k ~= "assault" and k ~= "build")
						if ok then
							pill(br, Colony.T[k][2] .. " " .. Colony.T[k][1], "chip", function()
								act("colony", "send", i, k, port, "armored")
							end)
						end
					end
					if x then
						for _, b in ipairs(Colony.UORDER) do
							pill(br, Colony.UP[b][2] .. " " .. Colony.UP[b][1] .. " " .. Colony.Up(x, b), "ghost", function()
								act("colony", "send", i, "build", port, "armored", b)
							end)
						end
					end
				end
				for _, m in ipairs((state.col or {}).ms or {}) do
					n += 1
					text(body, ("%s %s · %s · %s · %d min left"):format(Colony.T[m.t][2], Colony.T[m.t][1], Colony.SITES[m.site][1], m.ret and "returning" or "outbound", math.max(0, math.floor((m.eta - os.time()) / 60))), 12, T.muted, SANS, n)
				end
				do -- web colMgrCard: the Space manager (server runs it; settings go through the colony remote as mission "mgr")
					local mg = type(state.col) == "table" and type(state.col.mgr) == "table" and state.col.mgr or {}
					local on = function(k)
						if k == "crew" or k == "supply" or k == "stock" then
							return not (mg[k] == 0 or mg[k] == false)
						end
						return mg[k] == 1 or mg[k] == true
					end
					local keep = tonumber(mg.keep) or Colony.MGR.keep
					local ports = Colony.MgrPorts(state, mg)
					local fee, far = Colony.MgrFees(state)
					n += 1
					section(body, "🤖 Space manager", n)
					local st = not on("on") and "Off" or (mg.st ~= nil and mg.st ~= "" and mg.st or "Running")
					local ready = 0
					for _, p in ipairs(ports) do
						ready += p.l
					end
					n += 1
					text(body, st .. ((on("on") and ready == 0) and " · make sure your spaceports are producing launches" or ""), 13, not on("on") and T.muted or (st:find("Running") and T.good or T.accent), BOLD, n)
					for _, it in ipairs({
						{ "on", "Manager", "Runs crews, supply runs, depot stock and ore sales for your colonies." },
						{ "crew", "Crew", "Sends a crew rotation before the current crew's time runs out." },
						{ "supply", "Supply", ("Flies a supply run to any colony under %d days."):format(Colony.MGR.autoBelow) },
						{ "stock", "Stock", ("Buys medicine, bread and fuel for the next %d crew and supply runs per colony: market price +%d%%, or +%d%% space freight from the nearest depot city."):format(Colony.MGR.minGoodsMissions, math.floor(fee * 100 + 0.5), math.floor(far * 100 + 0.5)) },
						{ "sell", "Auto-sell", ("Sells any ore stack over %d units in a spaceport depot to the Space broker."):format(Colony.MGR.sellAt) },
						isDev and { "scy", "🛰 Scythe", "Developer: launches the God's Scythe while you hold office, refuels it under 2 days left (+7 days, $5B), keeps 2 flares and 4 drones." } or nil,
					}) do
						n += 1
						local r = row(body, n)
						text(r, it[3], 12, T.muted, SANS, 1)
						local k, v = it[1], on(it[1])
						pill(buttonRow(r, 2), it[2] .. (v and " On" or " Off"), v and "solid" or "ghost", function()
							act("colony", "send", nil, "mgr", nil, k, not v)
						end)
					end
					n += 1
					local kr = row(body, n)
					text(kr, "Cash reserve: never spends below " .. money(keep), 12, T.muted, SANS, 1)
					local kbr = buttonRow(kr, 2)
					local kb = corner(make("TextBox", {
						Text = tostring(math.floor(keep)),
						ClearTextOnFocus = false,
						TextColor3 = T.ink,
						BackgroundColor3 = T.space,
						Font = SANS,
						TextSize = 13,
						Size = UDim2.new(0, 130, 0, 30),
					}, kbr), 6)
					pill(kbr, "Set", "ghost", function()
						act("colony", "send", nil, "mgr", nil, "keep", tonumber((string.gsub(kb.Text, "[,%$%s]", ""))))
					end)
					n += 1
					local hr = row(body, n)
					text(hr, "Preferred hub: launches and stocks from this spaceport first.", 12, T.muted, SANS, 1)
					local hbr = buttonRow(hr, 2)
					pill(hbr, "Any spaceport", mg.hub == nil and "solid" or "ghost", function()
						act("colony", "send", nil, "mgr", nil, "hub", "")
					end)
					for _, p in ipairs(ports) do
						pill(hbr, Data.Cities[p.c].name, tonumber(mg.hub) == p.c and "solid" or "ghost", function()
							act("colony", "send", nil, "mgr", nil, "hub", p.c)
						end)
					end
					local today, before = Colony.MgrReport(mg, os.time())
					for _, rr in ipairs({ { today, "Today" }, { before, "Before that" } }) do
						local r = rr[1]
						if r then
							n += 1
							text(body, ("%s: %d crew · %d supply · bought %s · sold %s%s"):format(rr[2], r.crew, r.sup, money(r.spent), money(r.sold), r.ore > 0 and (" (" .. math.floor(r.ore) .. " ore)") or ""), 12, T.ink, MONO, n)
						end
					end
					n += 1
					text(body, "You only keep launches coming. Founding, expanding, upgrades, assaults and tourist flights stay manual.", 12, T.muted, SANS, n)
					local lg = type(mg.log) == "table" and mg.log or {}
					if #lg == 0 then
						n += 1
						text(body, "Nothing done yet.", 12, T.muted, SANS, n)
					end
					for i = 1, math.min(8, #lg) do
						local e = lg[i]
						if type(e) == "table" and type(e.txt) == "string" then
							local q = math.max(0, math.floor(((os.time() - (tonumber(e.t) or os.time())) / 60) + 0.5))
							n += 1
							text(body, ("%s · %s ago"):format(e.txt, q < 60 and (q .. " min") or q < 2880 and (math.floor(q / 60) .. " h") or (math.floor(q / 1440) .. " d")), 12, T.muted, SANS, n)
						end
					end
				end
			end
			n += 1
			section(body, "☄ Asteroid mining", n)
			for _, a in ipairs(Colony.AST) do
				n += 1
				local r = row(body, n)
				text(r, ("%s %s · %s · %d h · %d%% risk · %d launches, %d fuel, %s"):format(a.i, a.n, a.d, a.days, Colony.AstFail(state, a.k), a.ln, a.fuel, money(a.cash)), 12, T.ink, SANS, 1)
				pill(buttonRow(r, 2), "Launch", "solid", function()
					for ci, inv in pairs(state.inv or {}) do
						if (inv.launches or 0) >= a.ln then
							act("colony", "ast", a.k, nil, tonumber(ci))
							return
						end
					end
					act("colony", "ast", a.k, nil, nil)
				end)
			end
			for ci, inv in pairs(state.inv or {}) do
				for _, g in ipairs({ "lice", "ilm", "he3", "kreep", "anor", "rglass", "dice" }) do
					if (inv[g] or 0) >= 1 then
						n += 1
						local r = row(body, n)
						text(r, ("%s · %d %s"):format(Data.Cities[tonumber(ci)].name, math.floor(inv[g]), Data.Goods[g].name), 12, T.ink, SANS, 1)
						pill(buttonRow(r, 2), "Sell to government 85%", "ghost", function()
							act("colony", "sell", g, nil, tonumber(ci))
						end)
					end
				end
			end
			do
				local mb = Mars.S(table.clone(state))
				n += 1
				section(body, "🔴 Mars base", n)
				if not mb.crew then
					n += 1
					local r = row(body, n)
					text(r, mb.ship and ("👩‍🚀 Crew ship on its way · lands in %d min"):format(math.max(0, math.ceil((mb.ship.eta - os.time()) / 60)))
						or ("Research Mars Civilization, hold an office, then send the crew ship: %d orbital launches, %d fuel, %s. It lands after %d hours."):format(Mars.C.ship.ln, Mars.C.ship.fuel, money(Mars.C.ship.cash), Mars.C.ship.days), 12, T.ink, SANS, 1)
					if not mb.ship then
						pill(buttonRow(r, 2), "Launch crew ship", "solid", function()
							for ci, inv in pairs(state.inv or {}) do
								if (inv.launches or 0) >= Mars.C.ship.ln and (inv.fuel or 0) >= Mars.C.ship.fuel then
									act("mars", "ship", nil, tonumber(ci))
									return
								end
							end
							act("mars", "ship", nil, nil)
						end)
					end
				else
					local e, L = Mars.Eco(state), Mars.Life(state)
					n += 1
					pill(buttonRow(row(body, n), 1), "🔴 Mars globe", "solid", function() -- web mgOpen (Shared/MarsGlobe.lua)
						pcall(function() require(Shared:WaitForChild("MarsGlobe")).Open({ get = function() return state end, act = act, money = money }) end)
					end)
					n += 1
					text(body, ("💰 %s/day · 🔆 power %d/%d%s · 👥 %d colonists · life support for %d of %d habitats · +%d%% bonus%s"):format(money(e.day), e.pw, e.need, e.pr < 1 and (" (income at " .. math.floor(e.pr * 100) .. "%)") or "", L.pop, L.ok, L.hab, math.floor(e.bonus * 100), mb.earned and (" · earned " .. money(mb.earned)) or ""), 12, T.good, SANS, n)
					local cnt = {}
					for _, b in ipairs(mb.b) do
						cnt[b.k] = (cnt[b.k] or 0) + 1
					end
					if (cnt.solar or 0) > 0 then
						n += 1
						text(body, ("🌫️ Solar dust %d%% · arrays lose up to %d%% power after %d sols · %s"):format(math.floor(Mars.DustAvg(state) * 100 + 0.5), math.floor(Mars.DUST.loss * 100), Mars.DUST.full, (cnt.rover or 0) > 0 and "your rover garage cleans them every sol" or "build a Rover garage to clean them"), 12, T.muted, SANS, n)
					end
					for _, k in ipairs(Mars.ORDER) do
						local K = Mars.K[k]
						n += 1
						local r = row(body, n)
						text(r, ("%s %s × %d · %s · %s"):format(K[2], K[1], cnt[k] or 0, money(K[3]), K[4]), 12, T.ink, SANS, 1)
						local br = buttonRow(r, 2)
						pill(br, "Build", "solid", function() act("mars", "build", k) end)
						if (cnt[k] or 0) > 0 then
							pill(br, "Upgrade", "ghost", function() act("mars", "up", k) end)
							pill(br, "Demolish (50%)", "ghost", function() act("mars", "demo", k) end)
							if (cnt[k] or 0) > 1 then
								-- web mbUpgrade/mbDemolish(id): each building of this kind on its own row
								for bi, b in ipairs(mb.b) do
									if b.k == k then
										n += 1
										local rb = row(body, n)
										text(rb, ("   #%d · level %d · built for %s"):format(bi, b.lv or 1, money(Mars.Spent(b))), 11, T.muted, SANS, 1)
										local bb = buttonRow(rb, 2)
										pill(bb, "Upgrade", "chip", function() act("mars", "up", bi .. "@" .. math.floor(tonumber(b.at) or 0)) end)
										pill(bb, "Demolish", "chip", function() act("mars", "demo", bi .. "@" .. math.floor(tonumber(b.at) or 0)) end)
									end
								end
							end
						end
					end
				end
				-- terraforming: any company can fund (web tfFund), the lab discount needs your base
				n += 1
				local rt = row(body, n)
				local lab = mb.crew and Mars.Eco(state).lab or 0
				text(rt, ("🌍 Terraforming %.2f%% · funded %s of %s%s"):format(Mars.Pct(state), money(mb.tf), money(Mars.TF.goal), lab > 0 and (" · " .. math.floor(lab * 100) .. "% lab discount") or ""), 12, T.ink, SANS, 1)
				if Mars.Pct(state) < 100 then
					local bt = buttonRow(rt, 2)
					for _, v in ipairs(Mars.TF.tiers) do
						pill(bt, "Fund " .. money(v), "solid", function() act("mars", "tf", v) end)
					end
				end
				-- web mbAiObs: AI government bases on Mars (display only)
				for _, o in ipairs(Mars.AiObs(state)) do
					n += 1
					text(body, ("🏳️ %s · AI government · %d buildings (%d hab, %d solar) · landed %dd ago"):format(o.c, o.n, o.cnt.hab or 0, o.cnt.solar or 0, math.max(0, os.time() - o.at) // 3600), 12, T.muted, SANS, n)
				end
			end
		end
	elseif app == "council" then
		local w = Council.W(state)
		local act = Council.Active(state)
		local p = state.pol or {}
		local left = Council.End(state) - os.time()
		text(body, ("🌐 World Council · season %d · ends in %dd %dh"):format(w, left // 86400, (left % 86400) // 3600), 13, T.ink, MONO, 1)
		text(body, Council.Mine(state) and "You are the World Council Leader: your decree overrides the vote for next season." or "Office holders (Government app) vote once per rule. Rules with more yes than no are in force next season.", 12, T.muted, SANS, 2)
		local n = 2
		local mine = (state.wc and state.wc.v and state.wc.v[tostring(w)]) or {}
		local dec = state.wcl and state.wcl.dec
		local tally = Council.Tally(state, w)
		for _, k in ipairs(Council.K) do
			local R = Council.R[k]
			n += 1
			section(body, ("%s %s · %s now"):format(R.i, R.n, act[k] and "IN FORCE" or "not in force"), n)
			n += 1
			local r = row(body, n)
			text(r, R.fx, 12, T.muted, SANS, 1)
			text(r, ("This season: %d yes · %d no%s"):format(tally[k][1], tally[k][2], mine[k] and (" · you voted " .. (mine[k] == 1 and "yes" or "no")) or ""), 12, T.ink, MONO, 2)
			local br = buttonRow(r, 3)
			if p.r and p.r >= 1 then
				pill(br, "Vote yes", mine[k] == 1 and "solid" or "ghost", function()
					act("council", "vote", k, true)
				end)
				pill(br, "Vote no", mine[k] == 0 and "solid" or "ghost", function()
					act("council", "vote", k, false)
				end)
			end
			if Council.Mine(state) then
				local cur = dec and dec.w == w and dec.v and dec.v[k]
				pill(br, "Decree: pass", cur == 1 and "solid" or "ghost", function()
					act("council", "dec", k, 1)
				end)
				pill(br, "Decree: block", cur == 0 and "solid" or "ghost", function()
					act("council", "dec", k, 0)
				end)
				pill(br, "Let them vote", cur == nil and "solid" or "ghost", function()
					act("council", "dec", k, nil)
				end)
			end
		end
		n += 1
		local br = buttonRow(body, n)
		if Council.Mine(state) then
			pill(br, "⏭ End this season now", "solid", function()
				act("council", "cut")
			end)
		else
			pill(br, ("🌐 Take the Leader seat · %s"):format(money(Council.PRICE)), "solid", function()
				act("council", "buy")
			end)
		end
	elseif app == "exch" then
		local x = state.exch
		local ow = RS:GetAttribute("NyseOwner") or 0
		-- web exApp "📊 Open exchange dashboard" (exOpen): the full dashboard on the Desk (Shared/Dash.lua D.exch)
		local dbb = pill(buttonRow(body, 0), "📊 Open exchange dashboard", "solid", function()
			openBizDash("desk:exch")
		end)
		dbb.BackgroundColor3 = Color3.fromHex("1e3a8a")
		dbb.TextColor3 = Color3.new(1, 1, 1)
		if not Exchange.Own(state) then
			text(body, ow ~= 0 and ow ~= player.UserId and "🏛 The stock exchange already belongs to another player on this server." or ("🏛 One stock exchange per server, in New York. It costs %s and earns fees from every trade on the market."):format(money(Exchange.C.cost)), 13, T.ink, SANS, 1)
			if ow == 0 or ow == player.UserId then
				pill(buttonRow(body, 2), "Open the exchange · " .. money(Exchange.C.cost), "solid", function()
					act("exch", "buy", "Meridia Stock Exchange")
				end)
			end
		else
			local a = exActC()
			text(body, ("🏛 %s · sole owner"):format(x.name), 14, T.ink, BOLD, 1)
			text(body, ("Market activity %d%% · fees %s/hr · manager %s"):format(math.floor(a * 100), money(Exchange.Hr(state, a)), x.mgr == 1 and "on duty (+25%)" or "none"), 13, T.ink, MONO, 2)
			text(body, ("Exchange account %s · earned so far %s"):format(money(x.cap or 0), money(x.tot or 0)), 13, T.ink, MONO, 3)
			local br = buttonRow(body, 4)
			pill(br, "Withdraw all", "solid", function()
				act("exch", "out", math.floor(x.cap or 0))
			end)
			pill(br, "Deposit $1B", "ghost", function()
				act("exch", "in", 1e9)
			end)
			if x.mgr == 1 then
				pill(br, "Let manager go", "ghost", function()
					act("exch", "fire")
				end)
			else
				pill(br, "Hire manager · " .. money(Exchange.C.mgrHire), "ghost", function()
					act("exch", "mgr")
				end)
			end
		end
		-- web exiHtml / exiAcctHtml / exApp: exchange stock, Stock up / Buy / Sell, accounts and pool, where your trades go (Shared/ExStock.lua)
		require(Shared:WaitForChild("ExStock")).UI(body, {
			state = state, act = act, text = text, pill = pill, row = row, section = section, buttons = buttonRow, money = money,
			T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, dev = isDev, repaint = render, make = make, uid = player.UserId,
			owner = RS:GetAttribute("NyseOwner") or 0,
			px = (function()
				local mf, out = RS:FindFirstChild("Market"), {}
				for _, v in ipairs(mf and mf:GetChildren() or {}) do
					out[v.Name] = v.Value
				end
				return out
			end)(),
		}, 10)
	elseif app == "army" then
		local p = state.pol or {}
		local m = p.mil or {}
		local u = m.units or {}
		local ld = p.r == 3
		local hc = state.home and state.home.city
		text(body, ld and ("🪖 Army of %s · strength %d · morale %d%% · supply %d%% · upkeep %s/hr"):format(p.c or "?", math.floor(Army.Str(state)), math.floor(m.morale or 70), math.floor(m.supply or 55), money(Army.Upkeep(state))) or "Only a Leader (Gov tab) can raise an army, declare war and order strikes. A reserve army costs 25% upkeep.", 13, T.ink, MONO, 1)
		local n = 1
		n += 1
		section(body, "Units", n)
		for _, k in ipairs(Army.ORDER) do
			local U = Army.C.units[k]
			n += 1
			local r = row(body, n)
			text(r, ("%s × %d · str %s · %s/hr each"):format(U.n, u[k] or 0, tostring(U.str), money(Army.UnitUp and Army.UnitUp(state, k) or U.up)), 13, T.ink, SANS, 1)
			local br = buttonRow(r, 2)
			for _, q in ipairs({ 5, 50 }) do
				pill(br, ("Recruit %d · %s"):format(q, money(U.cost * q)), "solid", function()
					act("army", "rec", k, q, hc)
				end)
			end
			pill(br, "Disband 5", "ghost", function()
				act("army", "dis", k, 5)
			end)
		end
		do -- web milDisbandAll: every free unit goes, garrisons stay
			local free = -Army.Gar(state)
			for _, k in ipairs(Army.ORDER) do
				free += u[k] or 0
			end
			if free > 0 then
				n += 1
				local r = row(body, n)
				text(r, ("%d free units · upkeep %s/hr%s"):format(free, money(Army.Upkeep(state)), Army.Gar(state) > 0 and " (garrisons stay)" or ""), 12, T.muted, SANS, 1)
				pill(buttonRow(r, 2), "Disband army", "ghost", function()
					act("army", "disall")
				end)
			end
		end
		for n2, w in pairs(m.wars or {}) do
			n += 1
			section(body, ("⚔ War with %s · front %d · enemy %d/%d · weariness %d · %s"):format(n2, math.floor(w.front), math.floor(w.enemyStr), w.enemyMax, math.floor(w.weariness), w.terrain), n)
			n += 1
			local r = row(body, n)
			local b = w.battles and w.battles[1]
			text(r, b and ("Last battle: you %d vs them %d, front %+.1f"):format(b.ps, b.es, b.mv) or "No battles yet", 12, T.muted, SANS, 1)
			local br = buttonRow(r, 2)
			pill(br, "Offer peace", "ghost", function()
				act("army", "peace", n2)
			end)
			pill(br, w.home and "Send troops back" or "Bring troops home", "ghost", function()
				act("army", "home", n2)
			end)
			pill(br, ("Reinforce %d inf"):format(Army.PACE.rfN), "chip", function()
				act("army", "rf", n2)
			end)
			for _, k in ipairs(Army.WORDER) do
				if ((m.wpn or {})[k] or 0) >= 1 then
					for i, c in ipairs(Data.Cities) do
						if c.country == n2 then
							pill(br, ("%s Fire %s at %s (%d)"):format(Army.W[k].i, Army.W[k].n, c.name, m.wpn[k]), "solid", function()
								act("army", "fire", k, i)
							end)
						end
					end
				end
			end
			if ld and ((m.wpn or {}).msl or 0) >= 2 then -- web wpnBarrage
				for i, c in ipairs(Data.Cities) do
					if c.country == n2 then
						pill(br, ("🎆 Barrage %s ×%d"):format(c.name, math.min(Army.BARRAGE.n, m.wpn.msl)), "solid", function()
							act("army", "barrage", i)
						end)
					end
				end
			end
		end
		pcall(function() -- web Army "Strike without war" picker: an error here must not break the Army app
			if ld then -- web Army app "Strike without war" (8392): pick a country, then fire at one of its cities (server checks wmdPeaceOk)
				local ok = Army.PeaceList(state)
				local hv = {}
				for _, k in ipairs(Army.WORDER) do
					if ((m.wpn or {})[k] or 0) >= 1 then
						table.insert(hv, k)
					end
				end
				n += 1
				section(body, "🎯 Strike without war", n)
				Army.pk = ok[Army.pk or 0] and Army.pk or nil
				n += 1
				local r = row(body, n)
				text(r, #hv == 0 and "Build a missile, gas bomb, nuke or ICBM to strike any foreign country without declaring war." or Army.pk and (ok[Army.pk] .. ": tap a weapon on a city. No war starts; sanctions, approval and loyalty costs still apply.") or "Pick a country, then tap a weapon on one of its cities. No war starts.", 12, T.muted, SANS, 1)
				local br = buttonRow(r, 2)
				if #hv > 0 and #ok > 0 then
					pill(br, "◀", "ghost", function()
						Army.pk = ((Army.pk or 1) - 2) % #ok + 1
						render()
					end)
					pill(br, Army.pk and ok[Army.pk] or "Pick a country…", "chip", function()
						Army.pk = (Army.pk or 0) % #ok + 1
						render()
					end)
					for i, c in ipairs(Army.pk and Data.Cities or {}) do
						if c.country == ok[Army.pk] then
							for _, k in ipairs(hv) do
								pill(br, ("%s %s (%d)"):format(Army.W[k].i, c.name, m.wpn[k]), "solid", function()
									act("army", "fire", k, i)
								end)
							end
							if (m.wpn.msl or 0) >= 2 then
								pill(br, ("🎆 %s ×%d"):format(c.name, math.min(Army.BARRAGE.n, m.wpn.msl)), "solid", function()
									act("army", "barrage", i)
								end)
							end
						end
					end
				end
			end
		end)
		for n2, o in pairs(m.occ or {}) do
			n += 1
			local r = row(body, n)
			text(r, ("🏳 Occupied %s · resistance %d%% · garrison %d · calm %d/%dh"):format(n2, math.floor(o.resist), o.gar or 0, o.calm or 0, Army.C.occDays * 24), 12, T.ink, SANS, 1)
			local br = buttonRow(r, 2)
			pill(br, "+5 garrison", "chip", function()
				act("army", "gar", n2, 1)
			end)
			pill(br, "−5", "ghost", function()
				act("army", "gar", n2, -1)
			end)
			pill(br, "Withdraw", "ghost", function()
				act("army", "abandon", n2)
			end)
		end
		for n2 in pairs(p.ctrl or {}) do
			n += 1
			text(body, ("👑 You control %s · loyalty %d"):format(n2, math.floor(p.ctrl[n2].loy)), 12, T.good, SANS, n)
		end
		do -- web agHtml: garrisons abroad
			local ag = type(m.agar) == "table" and m.agar or {}
			local list, seen = {}, {}
			for c in pairs(ag) do
				seen[c] = true
				table.insert(list, c)
			end
			for c in pairs(ld and Army.Allies(state) or {}) do
				if not seen[c] then
					table.insert(list, c)
				end
			end
			table.sort(list)
			if #list > 0 then
				local B = Army.C.batch
				local fr = (u.inf or 0) - Army.Gar(state)
				n += 1
				section(body, ("Garrisons abroad · %d inf"):format(Army.AgTot(state)), n)
				for _, c in ipairs(list) do
					local g = ag[c] or 0
					n += 1
					local r = row(body, n)
					text(r, ("%s · %d/%d inf · %s"):format(c, g, Army.AG.max, g > 0 and ("ally pays %s/hr · relations ↑"):format(money(g * Army.C.units.inf.up * Army.AG.fee * (ld and 1 or Army.C.reserveUp))) or "🛡 allied"), 12, T.ink, SANS, 1)
					if ld then
						local br = buttonRow(r, 2)
						if fr >= B and g + B <= Army.AG.max then
							pill(br, ("+%d garrison"):format(B), "chip", function()
								act("army", "agsend", c, 1)
							end)
						end
						if g > 0 then
							pill(br, "−", "ghost", function()
								act("army", "agsend", c, -1)
							end)
							pill(br, "🏠", "ghost", function()
								act("army", "aghome", c)
							end)
						end
					end
				end
				n += 1
				text(body, ("Stationed troops stay out of your own battles. The ally pays %d%% of their upkeep and relations rise each day. If someone attacks a country you garrison, your army joins its defence and takes losses at the front."):format(math.floor(Army.AG.fee * 100 + 0.5)), 11, T.muted, SANS, n)
			end
		end
		n += 1
		section(body, "Arsenal", n)
		for _, k in ipairs(Army.WORDER) do
			local W = Army.W[k]
			n += 1
			local r = row(body, n)
			text(r, ("%s %s × %d · %s · %d h build · needs %s"):format(W.i, W.n, (m.wpn or {})[k] or 0, money(W.cost), W.build, W.need), 12, T.ink, SANS, 1)
			local br = buttonRow(r, 2)
			local qb = corner(make("TextBox", { -- web wpnBuildN: how many to build, 1-99 (the server clamps)
				Text = "1",
				ClearTextOnFocus = false,
				TextColor3 = T.ink,
				BackgroundColor3 = T.space,
				Font = SANS,
				TextSize = 13,
				Size = UDim2.new(0, 44, 0, 30),
			}, br), 6)
			pill(br, "Build", "solid", function()
				local q = math.floor(tonumber(qb.Text) or 1)
				act("army", "buildn", k, q == q and math.clamp(q, 1, Army.BUILDN) or 1)
			end)
		end
		for _, q in ipairs(m.wq or {}) do
			n += 1
			text(body, ("⏳ %s ready in %d min"):format(Army.W[q.k].n, math.max(0, math.ceil((q.done - os.time()) / 60))), 12, T.muted, SANS, n)
		end
		if ld then
			n += 1
			section(body, "Declare war (mobilisation costs 4% of the annex cost)", n)
			for _, c in ipairs(Army.COUNTRIES) do
				if c ~= p.c and not (m.wars or {})[c] and not (m.occ or {})[c] and not (p.ctrl or {})[c] then
					n += 1
					local r = row(body, n)
					text(r, ("%s · enemy strength %d · %s · %s"):format(c, Army.Enemy(c), Army.Terrain(c), money(Army.AnnexCost(state, c) * Army.C.warMob)), 12, T.ink, SANS, 1)
					pill(buttonRow(r, 2), "Declare war", "ghost", function()
						act("army", "declare", c)
					end)
				end
			end
		end
		do
			local AD = Army.AD
			local am = m
			local ads = am.ads or { n = 0, h = 0 }
			n += 1
			section(body, ("🛡 Air defence · %d/%d interceptor charges · %d/%d shot down"):format(am.adc or 0, AD.chg.max, ads.h, ads.n), n)
			n += 1
			local rc = row(body, n)
			text(rc, "Each intercept attempt uses one charge ($5B). With 0 charges your batteries can't fire. Gas and other WMDs can't be stopped.", 12, T.muted, SANS, 1)
			local brc = buttonRow(rc, 2)
			for _, q in ipairs({ 1, 5 }) do
				pill(brc, ("Buy %d"):format(q), "solid", function() act("army", "adchg", q) end)
			end
			local ci = adCity or hc or (state.loc and state.loc.city)
			n += 1
			local rp = row(body, n)
			local brp = buttonRow(rp, 1)
			for i, c in ipairs(Data.Cities) do
				if c.country == p.c or (p.ctrl or {})[c.country] or (am.ad or {})[tostring(i)] then
					pill(brp, c.name, ci == i and "chipOn" or "chip", function()
						adCity = i
						render()
					end)
				end
			end
			if ci and Data.Cities[ci] then
				local b = (am.ad or {})[tostring(ci)] or {}
				for _, key in ipairs(AD.order) do
					local y = AD.s[key]
					if not y.dev or isDev then
						n += 1
						local r = row(body, n)
						text(r, ("%s %s over %s · level %d/%d · %d%% per level · %s"):format(y.ic, y.n, Data.Cities[ci].name, b[key] or 0, AD.max, math.floor(y.p * 100), money(y.cost)), 12, T.ink, SANS, 1)
						if (b[key] or 0) < AD.max then
							local cc = ci
							pill(buttonRow(r, 2), "Deploy", "solid", function() act("army", "adbuy", key, cc) end)
						end
					end
				end
			end
		end
		do
			local Dip = require(Shared:WaitForChild("Diplomacy"))
			local War = require(Shared:WaitForChild("War"))
			local me = (p.r or -1) >= 0 and p.c or nil
			n += 1
			section(body, "🌐 Diplomacy · world conflicts", n)
			for _, w in ipairs(state.wars or {}) do
				n += 1
				local r = row(body, n)
				local al = {}
				for c, sd in pairs(w.al or {}) do
					table.insert(al, ("%s with %s"):format(c == me and (c .. " (you)") or c, w[sd]))
				end
				text(r, ("%s vs %s · %s%s"):format(w.a, w.b, War.L[w.l], #al > 0 and (" · allies: " .. table.concat(al, ", ")) or ""), 12, T.ink, SANS, 1)
				local br = buttonRow(r, 2)
				if ld and me and w.a ~= me and w.b ~= me and w.l >= 3 then
					if w.al and w.al[me] then
						pill(br, "Bring troops home", "ghost", function()
							act("dip", "join", w.id, "leave")
						end)
					else
						for _, sd in ipairs({ "a", "b" }) do
							pill(br, ("Fight for %s · %s"):format(w[sd], money(War.Cost(w) * Dip.ALLY.cost)), "chip", function()
								act("dip", "join", w.id, sd)
							end)
						end
					end
				end
				if ld and me and w.l >= 2 and (w.a == me or w.b == me or (w.al and w.al[me])) then
					pill(br, "🕊 Send peace deal", "ghost", function()
						act("dip", "peace", w.id)
					end)
				end
			end
			local d = state.dip
			if d and d.gdp then
				n += 1
				section(body, "Economies (GDP $bn, growth per day)", n)
				local list = {}
				for c, v in pairs(d.gdp) do
					table.insert(list, { c, v })
				end
				table.sort(list, function(x, y)
					return x[2] > y[2]
				end)
				for i = 1, math.min(12, #list) do
					local c = list[i][1]
					n += 1
					text(body, ("%s · %.1f · %+.2f%%%s%s"):format(c, list[i][2], (d.gr[c] or 0) * 100, d.ph[c] and (d.ph[c].g < 0 and " · recession" or " · boom") or "", Dip.EmbOn(state, me, c) and " · ⛔ embargo" or ""), 12, T.muted, SANS, n)
				end
			end
			if ld and me then
				n += 1
				section(body, "Embargoes (your businesses lose 2% per embargo you set; theirs lose 4%)", n)
				for _, c in ipairs(Dip.COUNTRIES) do
					if c ~= me then
						n += 1
						local r = row(body, n)
						local on = Dip.EmbOn(state, me, c)
						text(r, c .. (on and " · ⛔ embargo on" or ""), 12, T.ink, SANS, 1)
						pill(buttonRow(r, 2), on and "Lift embargo" or "Embargo", on and "chipOn" or "ghost", function()
							act("dip", "emb", c)
						end)
					end
				end
			end
			for _, l in ipairs(d and d.news or {}) do
				n += 1
				text(body, l, 11, T.muted, SANS, n)
			end
		end
		for _, l in ipairs(m.log or {}) do
			n += 1
			text(body, l, 11, T.muted, SANS, n)
		end
	elseif app == "travel" then
		local here = state.loc and state.loc.city or Travel.Loc(table.clone(state))
		local tr = state.trip
		if tr then
			text(body, tr.lcl and ("🚗 %s to %s · arriving in %ds"):format(tr.n, tostring(tr.lbl), math.max(0, math.ceil(tr.arr - os.time()))) or ("✈ %s to %s · arriving in %d min"):format(tr.n, Data.Cities[tr.to].name, math.max(0, math.ceil((tr.arr - os.time()) / 60))), 15, T.ink, BOLD, 1)
		else
			text(body, ("📍 You're in %s, %s. You must be there in person to buy or rent somewhere."):format(Data.Cities[here].name, Data.Cities[here].country), 14, T.ink, BOLD, 1)
		end
		local n = 1
		if not tr and tv.dest and tv.dest ~= here then
			local km, o = Travel.Options(state, here, tv.dest)
			n += 1
			section(body, ("To %s · %d km"):format(Data.Cities[tv.dest].name, math.floor(km)), n)
			if #o == 0 then
				n += 1
				text(body, "No connection: both cities need an airport (size 2+), or the same landmass for trains, coaches and cars.", 12, T.muted, SANS, n)
			end
			for _, x in ipairs(o) do
				n += 1
				local r = row(body, n)
				text(r, ("%s · %s · %d min · %s"):format(x.n, money(math.floor(x.price * (Travel.Disc(state, here, tv.dest, x.m)) * 100 + 0.5) / 100), math.ceil(x.min), x.note), 13, T.ink, SANS, 1)
				local dest = tv.dest
				pill(buttonRow(r, 2), "Go", "solid", function()
					act("travel", "go", dest, x.m)
				end)
			end
		end
		n += 1
		section(body, "Destinations", n)
		n += 1
		local r = row(body, n)
		local qbox = corner(make("TextBox", {
			Text = tv.q,
			PlaceholderText = "🔍 Search city or country…",
			ClearTextOnFocus = false,
			TextColor3 = T.ink,
			PlaceholderColor3 = T.muted,
			BackgroundColor3 = T.space,
			Font = SANS,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 34),
			LayoutOrder = 1,
		}, r), 8)
		pad(qbox, 10, 0)
		local none = text(r, "", 12, T.muted, SANS, 3)
		local br = buttonRow(r, 2)
		local chips = {}
		for i, c in ipairs(Data.Cities) do
			if i ~= here then
				local b = pill(br, c.name .. (Travel.Airport(i) and "" or " · no airport"), tv.dest == i and "chipOn" or "chip", function()
					tv.dest = i
					render()
				end)
				chips[#chips + 1] = { b, (c.name .. " " .. tostring(c.country)):lower() }
			end
		end
		local function filter()
			local q = qbox.Text:lower():gsub("^%s+", ""):gsub("%s+$", "")
			local shown = 0
			for _, ch in ipairs(chips) do
				local ok = q == "" or ch[2]:find(q, 1, true) ~= nil
				ch[1].Visible = ok
				if ok then shown += 1 end
			end
			none.Text = shown == 0 and ('No city or country matches "' .. q .. '".') or ""
			none.Visible = shown == 0
		end
		qbox:GetPropertyChangedSignal("Text"):Connect(function()
			tv.q = qbox.Text
			filter()
		end)
		filter()
		n = require(Shared:WaitForChild("TravelUI")).Rides(body, n, { row = row, text = text, pill = pill, buttonRow = buttonRow, section = section, act = act, money = money, T = T, SANS = SANS, state = state, city = Data.Cities[here].name })
		n += 1
		section(body, "🚗 Cars", n)
		for _, c in ipairs(Travel.CARS) do
			n += 1
			local r2 = row(body, n)
			local mine = state.car and state.car.k == c.k
			text(r2, ("%s · %s · ×%.2f speed · fuel $%.2f/km%s"):format(c.n, money(c.p), c.f, c.fuel, mine and " · yours" or ""), 12, mine and T.good or T.ink, SANS, 1)
			if mine then
				pill(buttonRow(r2, 2), "Sell (60%)", "ghost", function()
					act("travel", "sell")
				end)
			else
				pill(buttonRow(r2, 2), "Buy", "solid", function()
					act("travel", "buy", c.k)
				end)
			end
		end
		local gs = Travel.GovSt(setmetatable({ a1 = table.clone(state.a1 or { own = false, tl = 1 }), g1 = state.g1, s1 = state.s1, luxv = state.luxv }, { __index = state }))
		n += 1
		section(body, "🏛 Government transport" .. (Travel.Gov(gs) and "" or " · win an office to use it"), n)
		n += 1
		local ra = row(body, n)
		local aL = Travel.AIR.lv[gs.a1.tl or 1]
		local aN = Travel.AIR.lv[(gs.a1.tl or 1) + 1]
		text(ra, gs.a1.own and ("✈ Air One · %s · %d km/min%s"):format(aL.n, aL.kpm, aL.war and " · war zones" or "") or ("✈ Air One · your official plane · " .. money(Travel.AIR.cost)), 12, gs.a1.own and T.good or T.ink, SANS, 1)
		if not gs.a1.own then
			pill(buttonRow(ra, 2), "Buy", "solid", function() act("travel", "a1buy") end)
		elseif aN then
			pill(buttonRow(ra, 2), "Upgrade: " .. aN.n .. " " .. money(aN.cost), "solid", function() act("travel", "a1up") end)
		end
		do -- web Air One Evacuation tiers (evBuy), bought on top of Air One
			n += 1
			local re = row(body, n)
			local ev, eT = gs.a1.ev or 0, Travel.EV.tiers
			local cur, nx = eT[ev], eT[ev + 1]
			local cd = (gs.a1.cd or 0) - os.time()
			text(re, cur and ("🛫 %s · tier %d/%d · out in %ds · %d escort jets%s"):format(cur.n, ev, #eT, cur.prep + Travel.EV.clr, cur.jets, cd > 0 and (" · cooldown " .. math.ceil(cd / 3600) .. "h") or " · ready") or ("🛫 Air One Evacuation · " .. eT[1].d), 12, cur and T.good or T.ink, SANS, 1)
			if gs.a1.own and nx then
				pill(buttonRow(re, 2), (ev == 0 and "Buy: " or "Upgrade: ") .. nx.n .. " " .. money(nx.cost), "solid", function() act("travel", "evbuy") end)
			end
		end
		for _, g in ipairs({ { "g1", Travel.G1, "🚙 Ground One" }, { "s1", Travel.S1, "🛥 Sea One" } }) do
			n += 1
			local rg = row(body, n)
			local lv = gs[g[1]].lv
			local cur, nx = g[2].lv[lv], g[2].lv[lv + 1]
			text(rg, cur and ("%s · L%d %s · %d escorts · %s/day upkeep%s"):format(g[3], lv, cur.n, cur.esc, money(cur.up), cur.war and " · war zones" or "") or (g[3] .. " · not owned"), 12, cur and T.good or T.ink, SANS, 1)
			if nx then
				local key = g[1]
				pill(buttonRow(rg, 2), (lv == 0 and "Buy: " or "Upgrade: ") .. nx.n .. " " .. money(nx.cost), "solid", function() act("travel", key) end)
			end
		end
		n += 1
		section(body, "🛩 Luxury: homes, jets, boats, cruise ship", n)
		n = require(Shared:WaitForChild("TravelUI")).Lux(body, n, { row = row, text = text, pill = pill, buttonRow = buttonRow, section = section, act = act, money = money, T = T, SANS = SANS, state = state })
	elseif app == "stocks" and require(Shared:WaitForChild("StockTabs")).Other(body, {
		state = state, act = act, text = text, pill = pill, row = row, section = section, buttons = buttonRow, money = money,
		T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, dev = isDev, repaint = render, make = make, nw = netWorth, go = openBizDash,
		open = function(k)
			phoneApp = k
			render()
		end,
	}) then
		-- web mktApp tabs Futures / Players / My IPO: drawn by Shared/StockTabs.lua
	elseif app == "stocks" then
		local mf = RS:FindFirstChild("Market")
		local px = {}
		for _, a in ipairs(Market.ASSETS) do
			local v = mf and mf:FindFirstChild(a.s)
			px[a.s] = v and v.Value or a.p0
		end
		local hv = Market.HoldVal(state, px)
		text(body, ("Portfolio %s · realized %s · fee %s%% per trade"):format(money(hv), money((state.mkt and state.mkt.realized) or 0), tostring(require(Shared:WaitForChild("ExStock")).Fee(state, RS:GetAttribute("NyseOwner"), player.UserId) * 100)), 13, T.ink, MONO, 1)
		-- web prodBlock / exViaHtml: the game market is closed to players (they buy from the exchange's stock; selling stays open)
		text(body, require(Shared:WaitForChild("ExStock")).ViaLine(state, RS:GetAttribute("NyseOwner"), player.UserId) .. "\n" .. (require(Shared:WaitForChild("ExStock")).PubBlock(state, RS:GetAttribute("NyseOwner"), player.UserId, isDev, "stocks") and "Only the exchange owner buys on the game market. Buy from the exchange's stock in the Exchange app; you can still sell what you hold here." or "Prices move all the time and every trade pays a small fee, so quick back-and-forth trading usually loses money."), 12, T.muted, SANS, 2)
		if isDev then
			local dr = buttonRow(body, 2)
			pill(dr, "Dev: crash the market", "ghost", function()
				act("mktdev", "crash")
			end)
			pill(dr, "Dev: end crash", "ghost", function()
				act("mktdev", "end")
			end)
		end
		-- web MKD daily candles / line chart (7-28 days) and the RPL rally banner: drawn by Shared/Market.lua (state in Market.ui)
		Market.ChartUI(body, 3, { make = make, pill = pill, buttons = buttonRow, text = text, T = T, MONO = MONO, SANS = SANS, BOLD = BOLD, repaint = render, mf = mf })
		for i, a in ipairs(Market.ASSETS) do
			if not require(Shared:WaitForChild("StockTabs")).Show(a, state) then
				continue -- web mkTab: Stocks / Crypto / Portfolio
			end
			local v = mf and mf:FindFirstChild(a.s)
			local open = v and v:GetAttribute("Open") or a.p0
			local p = px[a.s]
			local ch = (p / open - 1) * 100
			local h = ((state.mkt and state.mkt.hold) or {})[a.s]
			local r = row(body, 3 + i)
			do
				local hs = v and v:GetAttribute("Hist") or ""
				local pts = {}
				for x in string.gmatch(hs, "[^,]+") do
					table.insert(pts, tonumber(x))
				end
				if #pts >= 2 then
					local lo, hi = math.huge, -math.huge
					for _, y in ipairs(pts) do
						lo, hi = math.min(lo, y), math.max(hi, y)
					end
					local chart = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 0 }, r)
					local up = pts[#pts] >= pts[1]
					for k, y in ipairs(pts) do
						local hgt = hi > lo and (y - lo) / (hi - lo) or 0.5
						make("Frame", {
							BackgroundColor3 = up and T.good or T.bad,
							BorderSizePixel = 0,
							AnchorPoint = Vector2.new(0, 1),
							Position = UDim2.new((k - 1) / #pts, 0, 1, 0),
							Size = UDim2.new(1 / #pts, -1, 0.15 + 0.85 * hgt, 0),
						}, chart)
					end
				end
			end
			text(r, ('%s <font color="#94a3a0">%s</font>  %s  <font color="#%s">%+.1f%%</font>'):format(a.s, a.n, money(p < 10 and math.floor(p * 1000) / 1000 or p), ch >= 0 and "4ade80" or "f87171", ch), 14, T.ink, BOLD, 1)
			if h then
				local pl = (p - h.avg) * h.q
				text(r, ("You hold %s · worth %s · %s%s"):format(a.t == "c" and ("%.4f"):format(h.q) or tostring(h.q), money(p * h.q), pl >= 0 and "+" or "-", money(math.abs(pl))), 12, pl >= 0 and T.good or T.bad, MONO, 2)
			end
			local br = buttonRow(r, 3)
			for _, amt in ipairs((require(Shared:WaitForChild("ExStock")).PubBlock(state, RS:GetAttribute("NyseOwner"), player.UserId, isDev, a.s) or require(Shared:WaitForChild("ExStock")).Via(state, RS:GetAttribute("NyseOwner"), player.UserId) ~= "") and {} or { 1000, 10000, 100000 }) do
				pill(br, "Buy " .. money(amt), "chip", function()
					act("trade", a.s, amt)
				end)
			end
			pill(br, "Chart", Market.ui.sel == a.s and "chipOn" or "chip", function()
				Market.ui.sel = a.s
				render()
			end)
			if h then
				pill(br, "Sell all", "solid", function()
					act("trade", a.s, -1)
				end)
			end
		end
		require(Shared:WaitForChild("StockTabs")).After(body, { state = state, text = text, row = row, section = section, money = money, T = T, SANS = SANS, MONO = MONO }, 100 + #Market.ASSETS)
	elseif app == "ant" then
		text(body, "❄ Station Aurora", 15, T.ink, BOLD, 1)
		if isDev then
			text(body, "Classified Antarctic bunker. Moderator clearance.", 12, T.muted, SANS, 2)
			enterBtn(body, 3, "❄ Enter the bunker", "bunker", "❄ Station Aurora")
		else
			text(body, "A classified facility deep in the Antarctic interior. Only moderators have clearance.", 12, T.muted, SANS, 2)
		end
		require(Shared:WaitForChild("Aurora")).UI(body, { text = text, pill = pill, buttons = buttonRow, act = act, T = T, SANS = SANS, BOLD = BOLD, dev = isDev })
		require(Shared:WaitForChild("Airfield")).UI(body, { state = state, text = text, pill = pill, buttons = buttonRow, row = row, section = section, act = act, repaint = render, T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, dev = isDev })
	elseif app == "rig" then
		rigPage(body)
	elseif app == "bank" then
		bankPage(body)
	elseif app == "settings" then
		section(body, "Sound", 1)
		local sn = state.snd or {}
		local sr = buttonRow(body, 2)
		pill(sr, sn.m and "🔇 Sound effects off" or "🔊 Sound effects on", sn.m and "ghost" or "solid", function()
			act("snd", "m")
		end)
		pill(sr, sn.mu and "🔇 Music off" or "🎵 Music on", sn.mu and "ghost" or "solid", function()
			act("snd", "mu")
		end)
		if isDev then
			importBox(body)
		end
	elseif app == "needs" or app == "food" or app == "job" or app == "shop" then
		-- web Health / Eats / Work / Shop apps: all live on the Life page of the city you're in
		lifePage(body, (state.loc and state.loc.city) or (state.home and state.home.city) or 1)
	elseif require(Shared:WaitForChild("More")).Has(app) then
		require(Shared:WaitForChild("More")).Render(app, body, {
			state = state, act = act, text = text, pill = pill, row = row, section = section, buttons = buttonRow, money = money,
			T = T, SANS = SANS, BOLD = BOLD, MONO = MONO, dev = isDev, repaint = render, make = make, nw = netWorth, go = openBizDash,
		})
	elseif not target and require(Shared:WaitForChild("Dash")).Has(app) then
		renderPhone(body, app)
	elseif not plain then
		comingSoon(body, (APP_BY_KEY[app] or { "", app })[2])
	end
end

-- Render everything -------------------------------------------------------------------------------------------------------------------

local openCity -- forward (defined with the map code)
require(Shared:WaitForChild("Sfx")).HookButtons()
local desk, finData, renderDesk, openDesk -- the Desk lives in a do-block (main chunk has a 200-local limit)
local deskLedger, deskLastCash, deskHist = {}, nil, {}
do
-- Windowed dashboards: Roblox copy of the web Company Dashboard (mdx-win, DXCSS): top bar with logo, segment and theme,
-- page tabs, greeting, KPI cards, charts and tables. Colours are the web --dx* variables (light and dark theme).
local DXL = { bg = "f4f6fb", card = "ffffff", ink = "0f172a", ink2 = "334155", muted = "64748b", line = "e6eaf2", card2 = "f1f5f9", hov = "dbe7ff" }
local DXD = { bg = "0b1220", card = "141d30", ink = "e6ebf5", ink2 = "cbd5e1", muted = "9aa8bd", line = "2a3750", card2 = "1c2840", hov = "27395f" }
local D = {
	blue = Color3.fromHex("2563eb"),
	green = Color3.fromHex("16a34a"),
	red = Color3.fromHex("dc2626"),
	amber = Color3.fromHex("eab308"),
	purple = Color3.fromHex("9333ea"),
	pink = Color3.fromHex("ec4899"),
	teal = Color3.fromHex("14b8a6"),
}
local deskDark = true
local function deskTheme()
	for k, v in pairs(deskDark and DXD or DXL) do
		D[k] = Color3.fromHex(v)
	end
	D.side = D.card
end
deskTheme()
local DESK = {
	{ "Business", "💼", {
		{ "fin", "Finance", "📊" }, { "bdash", "Business dashboard", "💼" }, { "biz", "Businesses", "🏪" }, { "bank", "Money", "🏦" }, { "hq:staff", "Office", "👷" },
		{ "hq:depots", "Depots", "📦" }, { "hq:logi", "Logistics", "🚚" }, { "freight", "Trucking", "🛻" }, { "hq:net", "HQ network", "🌐" },
		{ "market", "Market", "🛒" }, { "props", "Properties", "🏠" }, { "stocks", "Stocks", "📈" },
		{ "exch", "Exchange", "💱" }, { "rig", "Oil rigs", "🛢" }, { "research", "Research", "🔬" }, { "deliv", "Deliveries", "🚚" }, { "prod", "Production", "🏭" },
	} },
	{ "Government", "🏛", {
		{ "govt", "Government", "🏛" }, { "army", "Army & wars", "🪖" }, { "council", "World Council", "🌐" },
		{ "space", "Space & Mars", "🚀" }, { "ant", "Antarctica", "🧊" },
	} },
	{ "Personal", "👤", {
		{ "wallet", "Wallet", "👛" }, { "obank", "My Bank", "🏦" }, { "travel", "Travel", "✈" }, { "ug", "Underground", "🕶" }, { "news", "News", "📰" },
	} },
}
local deskGroup, deskPage = 1, "fin"
local deskSort, deskSortDesc, deskChart = "net", true, "rev"
local function dk(class, props, parent)
	return make(class, props, parent)
end
local function lbl(parent, str, size, color, font, props)
	local l = dk("TextLabel", {
		BackgroundTransparency = 1,
		Text = str,
		TextSize = size or 13,
		TextColor3 = color or D.ink,
		Font = font or SANS,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Size = UDim2.new(1, 0, 0, (size or 13) + 6),
	}, parent)
	for k, v in pairs(props or {}) do
		l[k] = v
	end
	return l
end
local function hoverable(btn, base, over)
	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = over
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = base
	end)
end
desk = corner(dk("Frame", {
	BackgroundColor3 = D.bg,
	Size = UDim2.new(0.9, 0, 1, -(inset + 72 + 70)),
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, inset + 60),
	Visible = false,
	ZIndex = 5,
	ClipsDescendants = true,
}, gui), 18)
local deskStroke = dk("UIStroke", { Color = D.line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, desk)
dk("UISizeConstraint", { MaxSize = Vector2.new(1500, 900), MinSize = Vector2.new(760, 460) }, desk)
-- top bar (.mdx-bar)
local deskBar = dk("Frame", { BackgroundColor3 = D.card, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 52) }, desk)
local deskBarLine = dk("Frame", { BackgroundColor3 = D.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, deskBar)
local logo = corner(lbl(deskBar, "🏢", 14, Color3.new(1, 1, 1), BOLD, { BackgroundTransparency = 0, BackgroundColor3 = D.blue, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 16, 0, 12), Size = UDim2.new(0, 28, 0, 28) }), 9)
dk("UIGradient", { Rotation = 45, Color = ColorSequence.new(Color3.fromHex("2563eb"), Color3.fromHex("60a5fa")) }, logo)
local brand = lbl(deskBar, "", 15, D.ink, BOLD, { Position = UDim2.new(0, 54, 0, 14), Size = UDim2.new(0.4, 0, 0, 24), TextTruncate = Enum.TextTruncate.AtEnd })
local deskSeg = corner(dk("Frame", { BackgroundColor3 = D.card2, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -96, 0, 11), Size = UDim2.new(0, 0, 0, 30), AutomaticSize = Enum.AutomaticSize.X }, deskBar), 15)
pad(deskSeg, 3, 3)
dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, deskSeg)
local deskMoon = corner(dk("TextButton", { Text = "☾", Font = BOLD, TextSize = 15, AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -56, 0, 10), Size = UDim2.new(0, 32, 0, 32) }, deskBar), 16)
local deskX = corner(dk("TextButton", { Text = "X", Font = BOLD, TextSize = 13, AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 10), Size = UDim2.new(0, 32, 0, 32) }, deskBar), 16)
local moonStroke, xStroke = dk("UIStroke", { Color = D.line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, deskMoon), dk("UIStroke", { Color = D.line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, deskX)
deskX.Activated:Connect(function()
	desk.Visible = false
	render()
end)
deskMoon.Activated:Connect(function()
	deskDark = not deskDark
	deskTheme()
	render()
end)
-- page tabs row (.mdx-pages)
local deskTabs = dk("ScrollingFrame", {
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.new(0, 18, 0, 64),
	Size = UDim2.new(1, -36, 0, 40),
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.X,
	ScrollingDirection = Enum.ScrollingDirection.X,
	ScrollBarThickness = 0,
}, desk)
dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }, deskTabs)
local deskTabsBg = corner(dk("Frame", { BackgroundColor3 = D.card2, Position = UDim2.new(0, 12, 0, 62), Size = UDim2.new(1, -24, 0, 44), ZIndex = 0 }, desk), 22)
-- greeting row
local deskHead = dk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, 112), Size = UDim2.new(1, 0, 0, 52) }, desk)
local deskTitle = lbl(deskHead, "", 22, D.ink, BOLD, { Position = UDim2.new(0, 22, 0, 6), Size = UDim2.new(1, -320, 0, 28) })
local deskSub = lbl(deskHead, "", 12, D.muted, SANS, { Position = UDim2.new(0, 22, 0, 32), Size = UDim2.new(1, -320, 0, 16) })
local deskDate = corner(lbl(deskHead, "", 12, D.ink, BOLD, {
	BackgroundTransparency = 0,
	BackgroundColor3 = D.card,
	TextXAlignment = Enum.TextXAlignment.Center,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -22, 0, 8),
	Size = UDim2.new(0, 240, 0, 32),
}), 16)
local dateStroke = dk("UIStroke", { Color = D.line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, deskDate)
local deskBody = dk("ScrollingFrame", {
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.new(0, 18, 0, 170),
	Size = UDim2.new(1, -30, 1, -180),
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 4,
	ScrollBarImageColor3 = D.line,
}, desk)
vlist(deskBody, 16)
pad(deskBody, 4, 4)
local deskNav = deskTabs
-- tooltip
local tip = corner(lbl(desk, "", 12, Color3.new(1, 1, 1), SANS, {
	BackgroundTransparency = 0,
	BackgroundColor3 = Color3.fromHex("0f172a"),
	AutomaticSize = Enum.AutomaticSize.XY,
	Size = UDim2.new(0, 0, 0, 0),
	Visible = false,
	ZIndex = 20,
}), 8)
pad(tip, 10, 8)
local function tipOn(gobj, str)
	gobj.MouseEnter:Connect(function()
		tip.Text = str
		tip.Visible = true
		local p = gobj.AbsolutePosition - desk.AbsolutePosition
		tip.Position = UDim2.new(0, p.X + gobj.AbsoluteSize.X / 2 - 50, 0, math.max(4, p.Y - 70))
	end)
	gobj.MouseLeave:Connect(function()
		tip.Visible = false
	end)
end
-- building blocks
local function dcard(parent, order, wScale, wOff)
	local c = corner(dk("Frame", {
		BackgroundColor3 = D.card,
		Size = UDim2.new(wScale or 1, wOff or 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order or 0,
	}, parent), 14)
	stroke(c, D.line)
	pad(c, 18, 16)
	vlist(c, 10)
	return c
end
local function cardHead(c, title, right)
	local h = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 0 }, c)
	lbl(h, title, 15, D.ink, BOLD, { Size = UDim2.new(1, 0, 1, 0) })
	if right then
		lbl(h, right, 12, D.muted, SANS, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	end
	return h
end
local function hrow(parent, order, gap)
	local f = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, parent)
	dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, gap or 14), SortOrder = Enum.SortOrder.LayoutOrder }, f)
	return f
end
local function chipBtn(parent, str, on, order, cb)
	local b = corner(dk("TextButton", {
		Text = str,
		Font = BOLD,
		TextSize = 12,
		TextColor3 = on and Color3.new(1, 1, 1) or D.muted,
		BackgroundColor3 = on and D.blue or D.card2,
		AutoButtonColor = false,
		Size = UDim2.new(0, 0, 0, 26),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = order or 0,
	}, parent), 13)
	pad(b, 12, 0)
	if not on then
		hoverable(b, D.card2, D.line)
	end
	b.Activated:Connect(cb)
	return b
end
local function sparkline(parent, vals, color)
	local f = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 90, 0, 30), AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, 0, 1, 0) }, parent)
	local n = #vals
	if n < 2 then
		return f
	end
	local lo, hi = math.huge, -math.huge
	for _, v in ipairs(vals) do
		lo, hi = math.min(lo, v), math.max(hi, v)
	end
	if hi - lo < 1e-9 then
		hi = lo + 1
	end
	local w = 90 / n
	for i, v in ipairs(vals) do
		local h = math.max(2, (v - lo) / (hi - lo) * 28 + 2)
		corner(dk("Frame", {
			BackgroundColor3 = color,
			BackgroundTransparency = i == n and 0 or 0.45,
			BorderSizePixel = 0,
			Size = UDim2.new(0, math.max(2, w - 2), 0, h),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, (i - 1) * w, 1, 0),
		}, f), 2)
	end
	return f
end
local function series(key)
	local t = {}
	for i = math.max(1, #deskHist - 23), #deskHist do
		table.insert(t, deskHist[i][key])
	end
	return t
end
local function delta(key)
	local n = #deskHist
	if n < 2 then
		return 0
	end
	local a, b = deskHist[math.max(1, n - 10)][key], deskHist[n][key]
	if math.abs(a) < 1 then
		return 0
	end
	return (b - a) / math.abs(a) * 100
end
local function kpiCard(parent, order, icon, iconBg, label, value, foot, key, color)
	local c = corner(dk("Frame", { BackgroundColor3 = D.card, Size = UDim2.new(0.25, -11, 0, 128), LayoutOrder = order }, parent), 14)
	stroke(c, D.line)
	pad(c, 16, 14)
	local ic = corner(lbl(c, icon, 18, Color3.new(1, 1, 1), SANS, {
		BackgroundTransparency = 0,
		BackgroundColor3 = iconBg,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(0, 38, 0, 38),
	}), 10)
	ic.Position = UDim2.new(0, 0, 0, 0)
	lbl(c, label, 12, D.muted, SANS, { Position = UDim2.new(0, 50, 0, 0), Size = UDim2.new(1, -110, 0, 18) })
	local d = key and delta(key) or 0
	local pillC = d > 0.05 and D.green or d < -0.05 and D.red or D.muted
	local pl = corner(lbl(c, (d >= 0 and "▲ " or "▼ ") .. string.format("%.1f%%", math.abs(d)), 11, pillC, BOLD, {
		BackgroundTransparency = 0.85,
		BackgroundColor3 = pillC,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 64, 0, 20),
	}), 10)
	pl.Visible = key ~= nil and #deskHist >= 3
	lbl(c, value, 26, color or D.ink, BOLD, { Position = UDim2.new(0, 50, 0, 18), Size = UDim2.new(1, -50, 0, 32), TextScaled = false, TextTruncate = Enum.TextTruncate.AtEnd })
	lbl(c, foot, 11, D.muted, SANS, { Position = UDim2.new(0, 0, 1, -16), Size = UDim2.new(1, -100, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd })
	if key then
		sparkline(c, series(key), color or D.blue)
	end
	return c
end
function finData()
	local rows, cats = {}, { wages = 0, hq = HQ.TotalUpkeep(state), loan = Bank.PayHr(state) }
	local byCity = {}
	local function add(ci, name, rev, wage, kind, status)
		local c = byCity[ci] or { rev = 0, exp = 0, n = 0 }
		c.rev += rev
		c.exp += wage
		c.n += 1
		byCity[ci] = c
		cats.wages += wage
		table.insert(rows, { ci = ci, n = name, rev = rev, wage = wage, net = rev - wage, kind = kind, status = status })
	end
	for _, x in ipairs(state.shops or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
		if b and c then
			local p = HQ.ShopProfit(state, x)
			local w = Retail.Wage(b, c, x.level or 1, state, x.city, x) * (x.um or 1)
			add(x.city, (b.name or b.n or x.k) .. " L" .. (x.level or 1), math.max(0, p + w), w, "Shop", x.nostaff and "Unstaffed" or "Running")
		end
	end
	for _, b in ipairs(state.biz or {}) do
		local p = bizProfit(b)
		local op = Data.Ops and Data.Ops[b.op or b.type or ""]
		add(b.city, op and op.name or tostring(b.op or b.type or "Site"), math.max(0, p), math.max(0, -p), "Land", "Running")
	end
	local rev, exp = 0, cats.hq + cats.loan
	for _, r in ipairs(rows) do
		rev += r.rev
		exp += r.wage
	end
	return { rows = rows, cats = cats, byCity = byCity, rev = rev, exp = exp, net = rev - exp }
end
local function goPage(p)
	deskPage = p
	deskBody.CanvasPosition = Vector2.zero
	render()
end
local function finPage(body, d)
	-- KPIs
	local k = hrow(body, 1)
	local unst = 0
	for _, r in ipairs(d.rows) do
		if r.status == "Unstaffed" then
			unst += 1
		end
	end
	kpiCard(k, 1, "$", D.green, "Revenue / hr", money(d.rev), #d.rows .. " businesses selling", "rev", D.green)
	kpiCard(k, 2, "🧾", D.red, "Expenses / hr", money(d.exp), "incl. " .. money(d.cats.wages) .. " wages", "exp", D.red)
	kpiCard(k, 3, "🏢", D.blue, "Businesses", tostring(#d.rows), (#d.rows - unst) .. " staffed · " .. unst .. " unstaffed", nil, D.ink)
	kpiCard(k, 4, "◔", D.amber, "Net profit / hr", money(d.net), d.rev > 0 and (math.floor(d.net / d.rev * 100) .. "% margin") or "No sales yet", "net", d.net >= 0 and D.amber or D.red)
	-- account + chart
	local mid = hrow(body, 2)
	local acc = dcard(mid, 1, 0.3, -10)
	cardHead(acc, "Account overview")
	local bankCard = corner(dk("Frame", { BackgroundColor3 = D.blue, Size = UDim2.new(1, 0, 0, 96), LayoutOrder = 1 }, acc), 12)
	dk("UIGradient", { Rotation = 20, Color = ColorSequence.new(Color3.fromHex("2563eb"), Color3.fromHex("7c3aed")) }, bankCard)
	pad(bankCard, 16, 12)
	lbl(bankCard, "🏦  Business account", 12, Color3.new(1, 1, 1), BOLD, { Size = UDim2.new(1, 0, 0, 16) })
	lbl(bankCard, "Meridia Bank · cash", 11, Color3.fromHex("dbeafe"), SANS, { Position = UDim2.new(0, 0, 0, 18), Size = UDim2.new(1, 0, 0, 14) })
	lbl(bankCard, money(state.cash), 28, Color3.new(1, 1, 1), BOLD, { Position = UDim2.new(0, 0, 1, -34), Size = UDim2.new(1, 0, 0, 32) })
	for i, kv in ipairs({ { "Net worth", money(netWorth()), D.ink }, { "Inflow / hr", "+" .. money(d.rev), D.green }, { "Outflow / hr", "-" .. money(d.exp), D.red } }) do
		local r = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 1 + i }, acc)
		lbl(r, kv[1], 13, D.muted, SANS, { Size = UDim2.new(1, 0, 1, 0) })
		lbl(r, kv[2], 13, kv[3], BOLD, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		dk("Frame", { BackgroundColor3 = D.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0) }, r)
	end
	local qb = hrow(acc, 6, 8)
	for i, q in ipairs({ { "🏦", "Bank", "bank" }, { "🌐", "Empire", "biz" }, { "☰", "HQ list", "hq:net" } }) do
		local b = corner(dk("TextButton", { Text = q[1] .. "\n" .. q[2], Font = BOLD, TextSize = 11, TextColor3 = D.ink, BackgroundColor3 = D.card2, AutoButtonColor = false, Size = UDim2.new(0.333, -6, 0, 52), LayoutOrder = i }, qb), 10)
		hoverable(b, D.card2, D.line)
		b.Activated:Connect(function()
			goPage(q[3])
		end)
	end
	local ch = dcard(mid, 2, 0.7, -4)
	local chHead = cardHead(ch, "Income vs expenses")
	local tg = dk("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, -2), Size = UDim2.new(0, 260, 0, 26) }, chHead)
	dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tg)
	for i, m in ipairs({ { "rev", "By revenue" }, { "net", "By profit" }, { "n", "By count" } }) do
		chipBtn(tg, m[2], deskChart == m[1], i, function()
			deskChart = m[1]
			render()
		end)
	end
	local cities = {}
	for ci, v in pairs(d.byCity) do
		table.insert(cities, { ci = ci, rev = v.rev, exp = v.exp, n = v.n, net = v.rev - v.exp })
	end
	table.sort(cities, function(a, b)
		return a[deskChart] > b[deskChart]
	end)
	local mx = 1
	for _, c in ipairs(cities) do
		mx = math.max(mx, c.rev, c.exp)
	end
	local legend = hrow(ch, 1, 16)
	for i, l in ipairs({ { "Income", D.blue }, { "Expenses", D.amber } }) do
		lbl(legend, ("<font color=\"#%s\">●</font> %s"):format(l[2]:ToHex(), l[1]), 12, D.muted, SANS, { Size = UDim2.new(0, 90, 0, 16), LayoutOrder = i })
	end
	local plot = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 220), LayoutOrder = 2 }, ch)
	for g = 0, 4 do
		local y = 1 - g / 4
		dk("Frame", { BackgroundColor3 = D.line, BackgroundTransparency = 0.4, BorderSizePixel = 0, Size = UDim2.new(1, -60, 0, 1), Position = UDim2.new(0, 60, y, -24 * y) }, plot)
		lbl(plot, money(mx * g / 4), 10, D.muted, MONO, { Size = UDim2.new(0, 54, 0, 12), Position = UDim2.new(0, 0, y, -24 * y - 6), TextXAlignment = Enum.TextXAlignment.Right })
	end
	local bars = dk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 70, 0, 0), Size = UDim2.new(1, -74, 1, 0) }, plot)
	dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, bars)
	local shown = math.min(10, #cities)
	for i = 1, shown do
		local c = cities[i]
		local name = Data.Cities[c.ci] and Data.Cities[c.ci].name or "?"
		local col = dk("TextButton", { Text = "", BackgroundTransparency = 1, AutoButtonColor = false, Size = UDim2.new(1 / math.max(shown, 6), -6, 1, 0), LayoutOrder = i }, bars)
		local hl = corner(dk("Frame", { BackgroundColor3 = D.card2, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, -22) }, col), 6)
		local function bar(xs, v, color)
			corner(dk("Frame", {
				BackgroundColor3 = color,
				BorderSizePixel = 0,
				Size = UDim2.new(0.3, 0, (1 - 24 / 220) * math.clamp(v / mx, 0.01, 1), 0),
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(xs, 0, 1, -24),
			}, col), 4)
		end
		bar(0.16, c.rev, D.blue)
		bar(0.54, c.exp, D.amber)
		lbl(col, name, 11, D.muted, SANS, { Position = UDim2.new(0, 0, 1, -18), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd })
		col.MouseEnter:Connect(function()
			hl.BackgroundTransparency = 0.3
		end)
		col.MouseLeave:Connect(function()
			hl.BackgroundTransparency = 1
		end)
		tipOn(col, ("<b>%s</b>\nIncome %s/hr\nExpenses %s/hr\nProfit %s/hr · %d businesses"):format(name, money(c.rev), money(c.exp), money(c.net), c.n))
		col.Activated:Connect(function()
			openCity(c.ci)
		end)
	end
	if shown == 0 then
		lbl(plot, "No businesses yet. Tap a city on the planet to open one.", 13, D.muted, SANS, { Position = UDim2.new(0, 70, 0.4, 0), Size = UDim2.new(1, -80, 0, 18) })
	end
	-- breakdown, transactions, actions
	local low = hrow(body, 3)
	local ex = dcard(low, 1, 0.3, -10)
	cardHead(ex, "Expense breakdown", money(d.exp) .. " / hr")
	local tot = math.max(1, d.exp)
	local stack = corner(dk("Frame", { BackgroundColor3 = D.card2, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 1, ClipsDescendants = true }, ex), 7)
	dk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder }, stack)
	local parts = { { "Wages", d.cats.wages, D.blue }, { "Loan payments", d.cats.loan, D.amber }, { "HQ upkeep", d.cats.hq, D.pink } }
	for i, kv in ipairs(parts) do
		local seg = dk("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = kv[3], BorderSizePixel = 0, Size = UDim2.new(kv[2] / tot, 0, 1, 0), LayoutOrder = i }, stack)
		tipOn(seg, ("%s · %s/hr · %d%%"):format(kv[1], money(kv[2]), math.floor(kv[2] / tot * 100 + 0.5)))
	end
	for i, kv in ipairs(parts) do
		local r = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 1 + i }, ex)
		lbl(r, ("<font color=\"#%s\">●</font>  %s"):format(kv[3]:ToHex(), kv[1]), 13, D.ink, SANS, { Size = UDim2.new(1, 0, 1, 0) })
		lbl(r, ("%s · <b>%d%%</b>"):format(money(kv[2]), math.floor(kv[2] / tot * 100 + 0.5)), 12, D.muted, SANS, { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	end
	local tx = dcard(low, 2, 0.42, -8)
	cardHead(tx, "Recent transactions", "<font color=\"#22c55e\">●</font> Live ledger")
	local th = dk("Frame", { BackgroundColor3 = D.card2, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 1 }, tx)
	corner(th, 6)
	for _, h in ipairs({ { "When", 0, 0.18 }, { "Description", 0.18, 0.5 }, { "Type", 0.68, 0.14 }, { "Amount", 0.82, 0.18 } }) do
		lbl(th, h[1], 11, D.muted, BOLD, { Position = UDim2.new(h[2], 8, 0, 0), Size = UDim2.new(h[3], -16, 1, 0), TextXAlignment = h[1] == "Amount" and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left })
	end
	if #deskLedger == 0 then
		lbl(tx, "Cash movements appear here as they happen.", 12, D.muted, SANS, { LayoutOrder = 2 })
	end
	for i, e in ipairs(deskLedger) do
		if i > 7 then
			break
		end
		local r = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 1 + i }, tx)
		local ago = os.time() - e.t
		lbl(r, ago < 10 and "just now" or ago < 60 and (ago .. "s ago") or (math.floor(ago / 60) .. "m ago"), 12, D.muted, SANS, { Position = UDim2.new(0, 8, 0, 0), Size = UDim2.new(0.18, -8, 1, 0) })
		lbl(r, e.d, 12, D.ink, SANS, { Position = UDim2.new(0.18, 8, 0, 0), Size = UDim2.new(0.5, -16, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd })
		local ty = e.a >= 0 and "Income" or "Expense"
		local tc = e.a >= 0 and D.green or D.red
		corner(lbl(r, ty, 10, tc, BOLD, { BackgroundTransparency = 0.85, BackgroundColor3 = tc, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0.68, 4, 0.5, -10), Size = UDim2.new(0.14, -8, 0, 20) }), 10)
		lbl(r, (e.a >= 0 and "+" or "") .. money(e.a), 12, tc, BOLD, { Position = UDim2.new(0.82, 0, 0, 0), Size = UDim2.new(0.18, -8, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		dk("Frame", { BackgroundColor3 = D.line, BackgroundTransparency = 0.5, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0) }, r)
	end
	local qa = dcard(low, 3, 0.28, -10)
	cardHead(qa, "Quick actions")
	local grid = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, qa)
	dk("UIGridLayout", { CellSize = UDim2.new(0.5, -5, 0, 64), CellPadding = UDim2.new(0, 10, 0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	for i, q in ipairs({ { "👷", "Staff & tax", "hq:staff", D.blue }, { "📦", "Restock depots", "hq:depots", D.red }, { "🏢", "My companies", "hq:dash", D.green }, { "🏛", "Government", "govt", D.purple } }) do
		local b = corner(dk("TextButton", { Text = "", BackgroundColor3 = D.card2, AutoButtonColor = false, LayoutOrder = i }, grid), 10)
		stroke(b, D.line)
		hoverable(b, D.card2, D.line)
		corner(lbl(b, q[1], 14, Color3.new(1, 1, 1), SANS, { BackgroundTransparency = 0.2, BackgroundColor3 = q[4], TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.new(0, 26, 0, 26) }), 8)
		lbl(b, q[2], 11, D.ink, BOLD, { Position = UDim2.new(0, 0, 0, 38), Size = UDim2.new(1, 0, 0, 16), TextXAlignment = Enum.TextXAlignment.Center })
		b.Activated:Connect(function()
			goPage(q[3])
		end)
	end
	local cs = HQ.Countries(state)
	lbl(qa, ("<b>HQ network</b> · %d HQs · %d links · %s/hr"):format(#cs, #HQ.Links(state), money(HQ.TotalUpkeep(state))), 12, D.muted, SANS, { LayoutOrder = 2, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })
end
local function bizPage(body, d)
	local c = dcard(body, 1)
	cardHead(c, "All businesses", #d.rows .. " total · click a column to sort, a row to open its city")
	local cols = { { "n", "Business", 0, 0.3 }, { "ci", "City", 0.3, 0.16 }, { "kind", "Type", 0.46, 0.1 }, { "status", "Status", 0.56, 0.12 }, { "rev", "Revenue/hr", 0.68, 0.11 }, { "wage", "Wages/hr", 0.79, 0.1 }, { "net", "Profit/hr", 0.89, 0.11 } }
	local th = corner(dk("Frame", { BackgroundColor3 = D.card2, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 1 }, c), 6)
	for _, h in ipairs(cols) do
		local b = dk("TextButton", { Text = h[2] .. (deskSort == h[1] and (deskSortDesc and " ▼" or " ▲") or ""), Font = BOLD, TextSize = 11, TextColor3 = deskSort == h[1] and D.ink or D.muted, BackgroundTransparency = 1, Position = UDim2.new(h[3], 8, 0, 0), Size = UDim2.new(h[4], -12, 1, 0), TextXAlignment = h[3] >= 0.68 and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left }, th)
		b.Activated:Connect(function()
			if deskSort == h[1] then
				deskSortDesc = not deskSortDesc
			else
				deskSort, deskSortDesc = h[1], h[3] >= 0.68
			end
			render()
		end)
	end
	table.sort(d.rows, function(a, b)
		local x, y = a[deskSort], b[deskSort]
		if deskSort == "ci" then
			x, y = Data.Cities[a.ci] and Data.Cities[a.ci].name or "", Data.Cities[b.ci] and Data.Cities[b.ci].name or ""
		end
		if deskSortDesc then
			return x > y
		end
		return x < y
	end)
	for i, r in ipairs(d.rows) do
		if i > 120 then
			break
		end
		local row = dk("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = i % 2 == 0 and D.card2 or D.card, BackgroundTransparency = i % 2 == 0 and 0.4 or 1, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 1 + i }, c)
		row.MouseEnter:Connect(function()
			row.BackgroundTransparency = 0
			row.BackgroundColor3 = D.line
		end)
		row.MouseLeave:Connect(function()
			row.BackgroundColor3 = i % 2 == 0 and D.card2 or D.card
			row.BackgroundTransparency = i % 2 == 0 and 0.4 or 1
		end)
		row.Activated:Connect(function()
			openCity(r.ci)
		end)
		local vals = { r.n, Data.Cities[r.ci] and Data.Cities[r.ci].name or "?", r.kind, nil, money(r.rev), money(r.wage), money(r.net) }
		for j, h in ipairs(cols) do
			if h[1] == "status" then
				local sc = r.status == "Running" and D.green or D.amber
				corner(lbl(row, r.status, 10, sc, BOLD, { BackgroundTransparency = 0.85, BackgroundColor3 = sc, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(h[3], 8, 0.5, -10), Size = UDim2.new(0, 76, 0, 20) }), 10)
			else
				lbl(row, vals[j], 12, h[1] == "net" and (r.net >= 0 and D.green or D.red) or (j == 1 and D.ink or D.muted), j == 1 and BOLD or SANS, { Position = UDim2.new(h[3], 8, 0, 0), Size = UDim2.new(h[4], -12, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd, TextXAlignment = h[3] >= 0.68 and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left })
			end
		end
	end
	if #d.rows == 0 then
		lbl(c, "No businesses yet.", 13, D.muted, SANS, { LayoutOrder = 2 })
	end
end
-- Business dashboard (web "Business dashboard"): one city or all, KPIs, problems, one row per type with its actions.
local function bdPage(body) -- web bzdRender: Shared/BizDash.lua
	require(Shared:WaitForChild("BizDash")).Page(body, { state = state, act = act, render = render, Retail = Retail, HQ = HQ, money = money, D = D, BOLD = BOLD, SANS = SANS, lbl = lbl, card = dcard, chip = chipBtn, kpi = kpiCard, row = function(p, o)
		return hrow(p, o, 6)
	end })
end
-- Presidential computer (web pcDesk): flag wallpaper, lock screen, app icons, info widgets, taskbar and one app window.
local PC = { lock = true, img = {} }
PC.apps = {
	{ "cos", "🏢", "My Companies", "1d4ed8", "hq:dash" }, { "fin", "📊", "Finance", "2563eb", "fin" }, { "mny", "💸", "Money", "dc2626", "bank" },
	{ "off", "👥", "Office", "0e7490", "hq:staff" }, { "log", "📦", "Logistics", "b45309", "logi" }, { "mcl", "📒", "Contracts log", "7c3aed", "rig" },
	{ "truck", "🚚", "Trucking", "15803d", "truck" }, { "air", "✈️", "Airline", "0369a1", "air" }, { "ind", "🏭", "Industrial Shop", "7c3aed", "market" },
	{ "stocks", "📈", "Stocks", "16a34a", "stocks" }, { "props", "🏠", "Properties", "166534", "props" }, { "msg", "💬", "Messages", "0891b2", "news" },
	{ "govt", "🏛", "Government", "7c2d12", "govt" }, { "th", "🎨", "Themes", "475569", "th" },
	{ "eo", "🖋", "Executive Orders", "7c2d12", "govt", 1 }, { "bud", "💰", "Budget", "a16207", "govt", 1 }, { "poll", "🗳", "Polls & Elections", "1d4ed8", "govt", 1 },
	{ "dip", "🤝", "Diplomacy", "047857", "army", 1 }, { "red", "☎️", "Red Phone", "b91c1c", "army", 1 }, { "nuke", "☢️", "Nuclear Briefcase", "3f3f46", "army", 1 },
	{ "cc", "🚨", "Command Center", "7f1d1d", "army", 1 }, { "mba", "🏰", "Military Base", "365314", "army", 1 }, { "spy", "🛰", "Spy Feed", "1e3a8a", "spy", 1 },
	{ "space", "🚀", "Space Agency", "312e81", "space", 1 }, { "pol", "🗳", "Politics", "1e40af", "govt", 1 }, { "mil", "🪖", "Military", "991b1b", "army", 1 },
	{ "int", "🕵️", "Intelligence", "4338ca", "spy", 1 }, { "cab", "🏛️", "Cabinet", "9a3412", "govt", 1 }, { "wcl", "🌍", "World Council", "0f766e", "council", 1 },
	{ "wf", "🕶", "Anonymous Funding", "6d28d9", "ug", 1 },
	{ "cal", "📅", "Calendar", "0e7490", "govt", 1 }, { "ad", "🛡", "Air Defence", "1e40af", "army", 1 }, { "ars", "🚀", "Arsenal & WMD", "7f1d1d", "army", 1 },
}
PC.flags = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Flags"))
PC.gov = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("GovApps"))
-- web-style government window (PCW): dark #0b1220 body, #141d30 header with – and ×
PC.govWin = function(g, a, sy)
	local k = a[1]
	local sz = PC.gov.SIZE[k] or Vector2.new(440, 640)
	local C = PC.gov.COL
	local w = corner(make("Frame", { BackgroundColor3 = C.win, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, -150, 0.5, -22), Size = UDim2.new(0, sz.X, 0, sz.Y), ZIndex = 5, ClipsDescendants = true }, g), 14)
	make("UISizeConstraint", { MaxSize = sz }, w)
	w.Size = UDim2.new(1, -40, 1, -110)
	make("UIStroke", { Color = Color3.new(1, 1, 1), Transparency = 0.88, Thickness = 1 }, w)
	local hd = make("Frame", { BackgroundColor3 = C.hd, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 44), ZIndex = 5 }, w)
	PC.text(hd, PC.gov.MX[k] and ("🎯  " .. PC.country() .. " Military Command") or (a[2] .. "  " .. (PC.gov.TITLE[k] or a[3])), 15, C.ink, BOLD, { Position = UDim2.new(0, 14, 0, 12), ZIndex = 6 })
	for _, bt in ipairs({ { "–", 64 }, { "×", 34 } }) do
		local b = corner(make("TextButton", { Text = bt[1], Font = BOLD, TextSize = 15, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = C.hdb, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -(bt[2] - 28), 0, 9), Size = UDim2.new(0, 28, 0, 26), ZIndex = 6 }, hd), 7)
		b.Activated:Connect(function()
			PC.win = nil
			PC.paint()
		end)
	end
	local body = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 44), Size = UDim2.new(1, 0, 1, -44), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, ZIndex = 5 }, w)
	pad(body, 12, 12)
	vlist(body, 8)
	PC.body = body
	PC.gov.Render(body, k, {
		state = state,
		act = act,
		toast = showToast,
		isDev = isDev,
		repaint = function()
			PC.paint()
		end,
		room = function(k, t) -- 🗺 Visit base (W.mba): walk in like a room; the computer closes once inside
			enterRoom(k, t)
			PC.gui.Enabled = Interior.Key() ~= "base"
		end,
		phoneCard = function(parent, key)
			local inner = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 999 }, PC.gov.card(parent))
			vlist(inner, 8)
			renderPhone(inner, key)
		end,
		open = function(key)
			for _, x in ipairs(PC.apps) do
				if x[1] == key then
					PC.openApp(x)
					return
				end
			end
		end,
	})
	if sy then
		body.CanvasPosition = sy
	end
end
PC.country = function()
	return (state.pol and state.pol.c) or "Canada"
end
PC.wall = function(parent)
	local cn = PC.country()
	local w = make("Frame", { BackgroundColor3 = Color3.fromHex("0b1220"), BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), ZIndex = 0 }, parent)
	if PC.plain then
		return w
	end
	local fd = PC.flags[cn]
	if fd and PC.img[cn] == nil then
		PC.img[cn] = Interior.Image(fd) or false
	end
	if fd and PC.img[cn] then
		make("ImageLabel", { BackgroundTransparency = 1, ImageContent = Content.fromObject(PC.img[cn]), ScaleType = Enum.ScaleType.Crop, Size = UDim2.new(1, 0, 1, 0) }, w)
	end
	local sh = make("Frame", { BackgroundColor3 = Color3.fromHex("030712"), BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0) }, w)
	make("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.65), NumberSequenceKeypoint.new(0.7, 0.4), NumberSequenceKeypoint.new(1, 0.15) }) }, sh)
	return w
end
PC.text = function(parent, str, size, color, font, props)
	local t = make("TextLabel", { BackgroundTransparency = 1, Text = str, TextSize = size, TextColor3 = color or Color3.new(1, 1, 1), Font = font or SANS, RichText = true, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, size + 6) }, parent)
	for k, v in pairs(props or {}) do
		t[k] = v
	end
	return t
end
PC.openApp = function(a)
	if a[5] == "th" then
		PC.plain = not PC.plain
	else
		PC.win = a
	end
	PC.paint()
end
PC.paint = function()
	local g = PC.gui
	if not g or not g.Enabled then
		return
	end
	local sy = PC.body and PC.body.CanvasPosition
	clear(g)
	PC.wall(g)
	local cn = PC.country()
	if PC.lock then
		local c = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0), Size = UDim2.new(0, 520, 0, 220) }, g)
		PC.text(c, string.upper(cn) .. "  ·  PRESIDENTIAL OFFICE  ·  SECURE TERMINAL", 13, Color3.fromHex("e5e7eb"), MONO, { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 0, 0) })
		PC.text(c, os.date("%I:%M %p"):gsub("^0", ""), 64, nil, Enum.Font.Gotham, { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 0, 26), Size = UDim2.new(1, 0, 0, 72) })
		PC.text(c, os.date("%A, %B ") .. tonumber(os.date("%d")), 15, nil, SANS, { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 0, 104) })
		local u = corner(make("TextButton", { Text = "🔐 President · tap or press Enter to unlock", Font = BOLD, TextSize = 14, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.85, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 150), Size = UDim2.new(0, 330, 0, 36) }, c), 18)
		stroke(u, Color3.fromHex("6b7280"), 1)
		u.Activated:Connect(function()
			PC.lock = false
			PC.paint()
		end)
		return
	end
	-- icon grid
	local main = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 12, 0, 12), Size = UDim2.new(1, -320, 1, -70), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4 }, g)
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, main)
	for si, sec in ipairs({ { "COMPANIES", nil }, { "GOVERNMENT  ·  " .. string.upper(cn), 1 } }) do
		PC.text(main, sec[1], 12, Color3.fromHex("e5e7eb"), BOLD, { LayoutOrder = si * 2 - 1 })
		local grid = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = si * 2 }, main)
		make("UIGridLayout", { CellSize = UDim2.new(0, 96, 0, 104), CellPadding = UDim2.new(0, 6, 0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
		for i, a in ipairs(PC.apps) do
			if (a[6] or nil) == sec[2] then
				local b = corner(make("TextButton", { Text = "", BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = (PC.win == a) and 0.85 or 1, AutoButtonColor = false, LayoutOrder = i }, grid), 10)
				b.MouseEnter:Connect(function()
					b.BackgroundTransparency = 0.88
				end)
				b.MouseLeave:Connect(function()
					b.BackgroundTransparency = (PC.win == a) and 0.85 or 1
				end)
				local ic = corner(make("TextLabel", { Text = a[2], TextSize = 28, Font = SANS, BackgroundColor3 = Color3.fromHex(a[4]), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.new(0, 54, 0, 54) }, b), 12)
				stroke(ic, Color3.fromHex("6b7280"), 1)
				make("TextLabel", { Text = a[3], TextSize = 12, Font = BOLD, TextColor3 = Color3.new(1, 1, 1), TextStrokeTransparency = 0.6, TextWrapped = true, BackgroundTransparency = 1, TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.new(0, 2, 0, 66), Size = UDim2.new(1, -4, 0, 34) }, b)
				b.Activated:Connect(function()
					PC.openApp(a)
				end)
			end
		end
	end
	-- widgets
	local side = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 16), Size = UDim2.new(0, 280, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, g)
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 12) }, side)
	local fd = finData()
	local gs = (state.gov or {})[cn] or {}
	local myWars, allWars = 0, #(state.wars or {})
	for _, w in ipairs(state.wars or {}) do
		if w.a == cn or w.b == cn then
			myWars += 1
		end
	end
	for i, wd in ipairs({
		{ "TREASURY", { { "Cash", money(state.cash) }, { "Net worth", money(netWorth()) }, { "Income / hr", money(fd.net) } } },
		{ string.upper(cn) .. " GOVERNMENT", { { "Approval", math.floor((gs.appr or 0) + 0.5) .. "%" }, { "Your wars", tostring(myWars) }, { "Wars in the world", tostring(allWars) } } },
		{ "WORLD TENSION BOARD", allWars == 0 and { { "All calm", "" } } or { { allWars .. " active conflict" .. (allWars > 1 and "s" or ""), "" } } },
	}) do
		local c = corner(make("Frame", { BackgroundColor3 = Color3.fromHex("1a0b12"), BackgroundTransparency = 0.1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = i }, side), 12)
		stroke(c, Color3.fromHex("6b7280"), 1)
		pad(c, 14, 12)
		make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, c)
		PC.text(c, wd[1], 11, Color3.fromHex("9ca3af"), BOLD, { LayoutOrder = 0 })
		for j, kv in ipairs(wd[2]) do
			local r = PC.text(c, kv[1], 14, Color3.fromHex("e5e7eb"), SANS, { LayoutOrder = j })
			PC.text(r, kv[2], 14, Color3.new(1, 1, 1), BOLD, { TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 1, 0) })
		end
	end
	-- app window
	PC.body = nil
	if PC.win then
		local a = PC.win
		if a[6] and PC.gov.Has(a[1]) then
			PC.govWin(g, a, sy)
		else
		local w = corner(make("Frame", { BackgroundColor3 = D.bg, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, -150, 0.5, -22), Size = UDim2.new(1, -380, 1, -110), ZIndex = 5 }, g), 12)
		stroke(w, D.line)
		local tb = corner(make("Frame", { BackgroundColor3 = D.card, Size = UDim2.new(1, 0, 0, 40), ZIndex = 5 }, w), 12)
		PC.text(tb, a[2] .. "  " .. a[3], 15, D.ink, BOLD, { Position = UDim2.new(0, 14, 0, 8), ZIndex = 6 })
		local x = corner(make("TextButton", { Text = "×", Font = BOLD, TextSize = 16, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex("dc2626"), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), Size = UDim2.new(0, 28, 0, 28), ZIndex = 6 }, tb), 14)
		x.Activated:Connect(function()
			PC.win = nil
			PC.paint()
		end)
		local body = make("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 44), Size = UDim2.new(1, 0, 1, -48), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, ZIndex = 5 }, w)
		pad(body, 16, 10)
		vlist(body, 10)
		PC.body = body
		if a[5] == "fin" then
			finPage(body, finData())
		elseif require(Shared:WaitForChild("Dash")).Has(a[5]) then
			renderPhone(body, a[5])
		else
			local c = dcard(body, 1)
			local key, sub = string.match(a[5], "^(%w+):?(%w*)$")
			if key == "hq" and sub ~= "" then
				hqTab = sub
			end
			local inner = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, c)
			vlist(inner, 8)
			renderPhone(inner, key)
		end
		if sy then
			body.CanvasPosition = sy
		end
		end
	end
	-- taskbar
	local bar = make("Frame", { BackgroundColor3 = Color3.fromHex("0b1220"), BackgroundTransparency = 0.05, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 44), ZIndex = 8 }, g)
	local function tbtn(str, xpos, wd, cb, col)
		local b = corner(make("TextButton", { Text = str, Font = BOLD, TextSize = 13, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = col or Color3.fromHex("1f2937"), Position = xpos, Size = UDim2.new(0, wd, 0, 30), ZIndex = 9 }, bar), 8)
		b.Activated:Connect(cb)
		return b
	end
	tbtn("🏛 Start", UDim2.new(0, 10, 0, 7), 76, function()
		PC.win = nil
		PC.paint()
	end)
	if PC.win then
		tbtn(PC.win[2] .. " " .. PC.win[3], UDim2.new(0, 94, 0, 7), 170, function() end, Color3.fromHex("1e3a8a"))
	end
	PC.text(bar, os.date("%I:%M %p"):gsub("^0", ""), 13, Color3.fromHex("e5e7eb"), MONO, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -110, 0, 13), Size = UDim2.new(0, 80, 0, 18), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 9 })
	tbtn("Shut down", UDim2.new(1, -92, 0, 7), 84, function()
		g.Enabled = false
	end, Color3.fromHex("dc2626"))
end
openPresPC = function()
	if not PC.gui then
		PC.gui = make("ScreenGui", { Name = "MeridiaPresPC", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 70, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Enabled = false }, player:WaitForChild("PlayerGui"))
		-- free the mouse while the computer is open (first-person in the 3D office locks it to the centre)
		do
			local mg = make("ScreenGui", { Name = "MeridiaPCMouse", ResetOnSpawn = false, Enabled = false }, player:WaitForChild("PlayerGui"))
			make("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(0, 0, 0, 0), Modal = true }, mg)
			PC.gui:GetPropertyChangedSignal("Enabled"):Connect(function()
				mg.Enabled = PC.gui.Enabled
				game:GetService("UserInputService").MouseIconEnabled = true
			end)
		end
		game:GetService("UserInputService").InputBegan:Connect(function(io)
			if PC.gui.Enabled and PC.lock and io.KeyCode == Enum.KeyCode.Return then
				PC.lock = false
				PC.paint()
			end
		end)
		task.spawn(function()
			while true do
				task.wait(5)
				if PC.gui.Enabled then
					PC.paint()
				end
			end
		end)
	end
	PC.lock, PC.win = true, nil
	PC.gui.Enabled = true
	PC.paint()
end
function renderDesk()
	if PC.gui and PC.gui.Enabled and PC.win then
		PC.paint()
	end
	if not desk.Visible then
		return
	end
	local y = deskBody.CanvasPosition
	clear(deskNav)
	clear(deskSeg)
	clear(deskBody)
	tip.Visible = false
	-- theme the chrome
	desk.BackgroundColor3, deskStroke.Color = D.bg, D.line
	deskBar.BackgroundColor3, deskBarLine.BackgroundColor3 = D.card, D.line
	brand.TextColor3 = D.ink
	deskSeg.BackgroundColor3, deskTabsBg.BackgroundColor3 = D.card2, D.card2
	for _, b in ipairs({ deskMoon, deskX }) do
		b.BackgroundColor3, b.TextColor3 = D.card, D.ink2
	end
	moonStroke.Color, xStroke.Color, dateStroke.Color = D.line, D.line, D.line
	deskMoon.Text = deskDark and "☀️" or "🌙"
	deskTitle.TextColor3, deskSub.TextColor3 = D.ink, D.muted
	deskDate.BackgroundColor3, deskDate.TextColor3 = D.card, D.ink2
	deskBody.ScrollBarImageColor3 = D.line
	local co = Companies.State(state).l[1]
	local coName = co and co.n or "My Company"
	brand.Text = ("<font color=\"#eab308\">%s</font> Holdings"):format(coName)
	-- segment: Business / Government / Personal (web: Registered / All owned)
	for gi, grp in ipairs(DESK) do
		local on = gi == deskGroup
		local b = corner(dk("TextButton", { Text = grp[1], Font = BOLD, TextSize = 12, AutoButtonColor = false, TextColor3 = on and D.ink or D.muted, BackgroundColor3 = D.card, BackgroundTransparency = on and 0 or 1, Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = gi }, deskSeg), 12)
		pad(b, 12, 0)
		b.Activated:Connect(function()
			deskGroup = gi
			goPage(grp[3][1][1])
		end)
	end
	-- page tabs
	local pageName, pageIcon = "", ""
	for i, pg in ipairs(DESK[deskGroup][3]) do
		local on = pg[1] == deskPage
		if on then
			pageName, pageIcon = pg[2], pg[3]
		end
		local b = corner(dk("TextButton", { Text = pg[2], Font = BOLD, TextSize = 12, AutoButtonColor = false, TextColor3 = on and D.ink or D.ink2, BackgroundColor3 = on and D.card or D.card2, Size = UDim2.new(0, 0, 0, 32), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = i }, deskNav), 16)
		pad(b, 14, 0)
		if on then
			stroke(b, D.line)
		else
			hoverable(b, D.card2, D.hov)
		end
		b.Activated:Connect(function()
			goPage(pg[1])
		end)
	end
	local cb = corner(dk("TextButton", { Text = "▣ My Companies", Font = BOLD, TextSize = 12, AutoButtonColor = false, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex("1d4ed8"), Size = UDim2.new(0, 0, 0, 32), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 99 }, deskNav), 16)
	pad(cb, 14, 0)
	stroke(cb, Color3.fromHex("60a5fa"))
	cb.Activated:Connect(function()
		goPage("hq:dash")
	end)
	if deskPage == "hq:dash" then
		pageName, pageIcon = "My Companies", "🏢"
	end
	local hr = tonumber(os.date("%H")) or 12
	if deskPage == "fin" then
		deskTitle.Text = ("%s <font color=\"#eab308\">%s</font> 👋"):format(hr < 12 and "Good morning" or hr < 18 and "Good afternoon" or "Good evening", coName)
		deskSub.Text = "Here's how your empire is doing this hour"
	else
		deskTitle.Text = pageIcon .. "  " .. pageName
		deskSub.Text = DESK[deskGroup][1] .. " · " .. coName .. " Holdings"
	end
	deskDate.Text = ("<font color=\"#16a34a\">●</font>  📅 Day %d · next day in %d min"):format((state.days or 0) + 1, 60 - (tonumber(os.date("%M")) or 0))
	if deskPage == "bdash" then
		bdPage(deskBody)
	elseif deskPage == "fin" or deskPage == "biz" then
		local d = finData()
		if deskPage == "fin" then
			finPage(deskBody, d)
		else
			bizPage(deskBody, d)
		end
	else
		local c = dcard(deskBody, 1)
		local key, sub = string.match(deskPage, "^(%w+):?(%w*)$")
		if key == "hq" and sub ~= "" then
			hqTab = sub
		end
		local inner = dk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, c)
		vlist(inner, 8)
		renderPhone(inner, key)
	end
	deskBody.CanvasPosition = y
end
openBizDash = function(ci)
	if type(ci) == "string" and ci:sub(1, 4) == "app:" then
		-- a phone app (dashboards' Trade / Open buttons)
		desk.Visible = false
		phone.Visible = true
		phoneApp = ci:sub(5)
		render()
		return
	end
	if type(ci) == "string" and ci:sub(1, 5) == "desk:" then
		-- a Desk page, e.g. "desk:exch" = the stock exchange dashboard (web exOpen)
		local pg = ci:sub(6)
		for gi, g in ipairs(DESK) do
			for _, p in ipairs(g[3]) do
				if p[1] == pg then
					deskGroup, deskPage = gi, pg
				end
			end
		end
	else
		require(Shared:WaitForChild("BizDash")).city = ci
		deskGroup, deskPage = 1, "bdash"
	end
	if phone then
		phone.Visible = false
	end
	desk.Visible = true
	render()
end
function openDesk(group)
	desk.Visible = true
	if group then
		deskGroup = group
		deskPage = DESK[group][3][1][1]
	end
	render()
end
-- Using things inside the 3D rooms (computer, dashboard, shop, staff office...) opens the same pages as the web game.
do
	local function pageGroup(page)
		for gi, g in ipairs(DESK) do
			for _, p in ipairs(g[3]) do
				if p[1] == page then
					return gi
				end
			end
		end
		return 1
	end
	-- manager's office upstairs in the Logistics Center: shop kiosk, placed furniture, office computer
	roomUI.office = function()
		local model = workspace:FindFirstChild("MeridiaInterior_Lc")
		local ci = Interior.lcCity
		if not (model and ci) then
			return
		end
		require(Shared:WaitForChild("OfficeShop")).Mount({
			gui = roomUI.gui,
			model = model,
			origin = Interior.ORIGIN,
			get = function()
				return LC.Get(state, ci)
			end,
			cash = function()
				return state.cash
			end,
			money = money,
			act = function(a, k, x, z)
				return act("lcoffice", ci, a, k, x, z)
			end,
			pos = function()
				local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if not hrp then
					return nil, nil
				end
				local p = hrp.Position - Interior.ORIGIN
				return p.X / 3.5, p.Z / 3.5
			end,
			openPC = function()
				Interior.OnUse("desk:hq:logi", "🖥 Office computer")
			end,
		})
	end
	require(Shared:WaitForChild("BaseView")).Toast = showToast -- e.g. "Your military base is gone" while visiting it
	Interior.OnUse = function(a, label)
		if a == "pc" then
			openPresPC()
			return
		end
		if a == "lcjob" then -- web lcJobDone: the forklift job board pays a job and ships a pallet
			act("lcjob", Interior.lcCity)
			return
		end
		if a == "exit" then
			Interior.Exit()
			if roomUI.gui then
				roomUI.gui.Enabled = false
			end
			gui.Enabled = true
			return
		end
		gui.Enabled = true
		if a:sub(1, 5) == "desk:" then
			local page = a:sub(6)
			phone.Visible = false
			deskGroup = pageGroup(page)
			deskPage = page
			desk.Visible = true
			render()
		elseif a:sub(1, 4) == "app:" then
			desk.Visible = false
			phone.Visible = true
			phoneApp = a:sub(5)
			render()
		end
		showToast(label)
	end
	-- back in the room once the Desk or phone is closed
	RunService.Heartbeat:Connect(function()
		if Interior.Active() and gui.Enabled and not desk.Visible and not phone.Visible then
			gui.Enabled = false
		end
	end)
end
end
-- Small screens (phones in landscape): panels were sized for a desktop window, so refit them to the viewport.
do
	local dScale = make("UIScale", {}, desk)
	local function fit()
		local vp = workspace.CurrentCamera.ViewportSize
		local compact = vp.Y < 700 or vp.X < 900
		APPS.compact = compact
		-- narrow screens: the clock line would run under the cash figure
		clockLabel.Size = UDim2.new(0, vp.X < 1000 and 92 or 320, 0, 16)
		clockLabel.TextTruncate = vp.X < 1000 and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None
		if compact then
			-- sheet and phone: full height, scrolling inside, drawn over the top bar and nav
			sheet.Size = UDim2.new(0, math.min(430, math.floor(vp.X * 0.56)), 0, vp.Y - 12)
			sheet.Position = UDim2.new(0, 6, 1, -6)
			sheet.ZIndex = 6
			phone.Size = UDim2.new(0, math.min(420, math.floor(vp.X * 0.56)), 0, vp.Y - 12)
			phone.Position = UDim2.new(1, -6, 1, -6)
			phone.ZIndex = 7
			-- Desk: whole screen, scaled down just enough to keep its 760x460 layout
			local sc = math.min(1, vp.X / 760, vp.Y / 460)
			dScale.Scale = sc
			desk.Size = UDim2.new(0, math.floor(vp.X / sc), 0, math.floor(vp.Y / sc))
			desk.Position = UDim2.new(0.5, 0, 0, 0)
			desk.ZIndex = 8
		else
			sheet.Size = UDim2.new(0, 430, 1, -(inset + 72 + 64 + 70))
			sheet.Position = UDim2.new(0, 16, 1, -72)
			sheet.ZIndex = 1
			phone.Size = UDim2.new(0, 340, 0, 600)
			phone.Position = UDim2.new(1, -24, 1, -76)
			phone.ZIndex = 1
			dScale.Scale = 1
			desk.Size = UDim2.new(0.9, 0, 1, -(inset + 72 + 70))
			desk.Position = UDim2.new(0.5, 0, 0, inset + 60)
			desk.ZIndex = 5
		end
	end
	fit()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
end

-- Getting started guide: a small card that walks a new player through the first steps, then goes away for good.
do
	local card = corner(make("Frame", {
		Name = "Guide",
		BackgroundColor3 = T.card,
		Size = UDim2.new(0, 300, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -104),
		Visible = false,
		ZIndex = 4,
	}, gui), 12)
	make("UIStroke", { Color = T.accent, Thickness = 1.5 }, card)
	make("UISizeConstraint", { MaxSize = Vector2.new(300, 400) }, card)
	-- Short screens (phone landscape): the card would reach up into the news ticker (web #974).
	-- Hide the ticker while the card is up there; news stays in the phone's News app.
	APPS.guidePlace = function()
		local top = workspace.CurrentCamera.ViewportSize.Y - 104 - card.AbsoluteSize.Y
		local tk = card.Parent and card.Parent:FindFirstChild("Ticker")
		if tk then
			tk.Visible = not (card.Visible and top < inset + 100 + 8)
		end
	end
	card:GetPropertyChangedSignal("Visible"):Connect(APPS.guidePlace)
	card:GetPropertyChangedSignal("AbsoluteSize"):Connect(APPS.guidePlace)
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(APPS.guidePlace)
	pad(card, 14, 12)
	vlist(card, 6)
	local hidden = false
	local STEPS = {
		{ "Get a job", "A job pays you every hour while you build your first business. Open the Life tab in your city and pick one.", "Life", function(s)
			return s.job ~= nil
		end },
		{ "Find a place to live", "A home keeps your health, food and mood from running out. Rent one on the same Life tab.", "Life", function(s)
			return s.home ~= nil
		end },
		{ "Open your first shop", "Open the Business tab and buy a shop. A street cart is the cheapest way to start earning.", "Business", function(s)
			return #(s.shops or {}) > 0
		end },
		{ "Upgrade your shop", "When you have the cash, press Upgrade on your shop. Each level sells more.", "Business", function(s)
			for _, x in ipairs(s.shops or {}) do
				if x.level >= 2 then
					return true
				end
			end
			return #(s.shops or {}) > 1
		end },
	}
	APPS.guide = function()
		local s = state
		-- players who are already established never see it
		if hidden or s.tut or #(s.biz or {}) > 0 or (s.cash or 0) > 5e6 or desk.Visible or Interior.Active() or (APPS.compact and (sheet.Visible or phone.Visible)) then
			card.Visible = false
			return
		end
		clear(card)
		local n, step = 0, nil
		for i, st in ipairs(STEPS) do
			if st[4](s) then
				n += 1
			elseif not step then
				step = i
			end
		end
		local here = (s.loc and s.loc.city) or Travel.Loc(table.clone(s))
		if step then
			local st = STEPS[step]
			text(card, ("GETTING STARTED  ·  %d of %d"):format(step, #STEPS), 11, T.accent, BOLD, 1)
			text(card, st[1], 16, T.ink, BOLD, 2)
			text(card, st[2], 12, T.muted, SANS, 3).TextWrapped = true
			local row = buttonRow(card, 4)
			pill(row, "Show me", "solid", function()
				cityTab = st[3]
				phone.Visible = false
				openCity(here)
			end)
			pill(row, "Skip guide", "ghost", function()
				hidden = true
				act("tut")
				render()
			end)
		else
			text(card, "YOU'RE SET", 11, T.accent, BOLD, 1)
			text(card, "That's the basics", 16, T.ink, BOLD, 2)
			text(card, "Spin the globe and tap any city to expand. The Phone has every app (bank, market, stocks, travel), and the Desk shows the same things as full dashboards.", 12, T.muted, SANS, 3).TextWrapped = true
			local row = buttonRow(card, 4)
			pill(row, "Got it", "solid", function()
				hidden = true
				act("tut")
				render()
			end)
		end
		card.Visible = true
	end
end

render = function()
	cityIncome = {}
	for _, b in ipairs(state.biz) do
		cityIncome[b.city] = (cityIncome[b.city] or 0) + bizProfit(b)
	end
	-- Per real hour like the web map labels: land businesses plus shops in that city.
	for _, x in ipairs(state.shops or {}) do
		cityIncome[x.city] = (cityIncome[x.city] or 0) + HQ.ShopProfit(state, x)
	end
	cashLabel.Text = money(state.cash)
	local total = 0
	for _, b in ipairs(state.biz) do
		total += bizProfit(b)
	end
	-- Per real hour, like the web HUD: business days (one per Config.DaySeconds) plus job and rent.
	local hourly = total + Life.Income(state) + HQ.ShopsHr(state) + Mars.Eco(state).day + Galaxy.Hr(state) + Exchange.Hr(state, exActC())
	incomeLabel.Text = (hourly >= 0 and "+" or "-") .. money(math.abs(hourly))
	incomeLabel.TextColor3 = hourly >= 0 and T.good or T.bad
	worthLabel.Text = money(netWorth())
	clear(statsBox)
	text(statsBox, ("Net worth  <b>%s</b>"):format(money(netWorth())), 13, T.ink, MONO, 1)
	text(statsBox, ("Businesses <b>%d</b>"):format(#state.biz), 13, T.ink, MONO, 2)
	text(statsBox, ("Day        <b>%d</b>"):format((state.days or 0) + 1), 13, T.ink, MONO, 3)
	-- nav
	for _, b in pairs(navButtons) do
		b:Destroy()
	end
	navButtons = {}
	for i, n in ipairs(NAV) do
		local on = (n[1] == "Desk" and desk.Visible) or (n[1] == "Phone" and phone.Visible) or (n[1] ~= "Phone" and n[1] == navTab)
		local b = make("TextButton", {
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 110, 1, 0),
			LayoutOrder = i,
		}, navInner)
		make("TextLabel", {
			BackgroundTransparency = 1,
			Text = n[2],
			TextSize = 20,
			Font = SANS,
			TextColor3 = on and T.accent or T.ink,
			Size = UDim2.new(1, 0, 0, 24),
			Position = UDim2.new(0, 0, 0, 10),
		}, b)
		make("TextLabel", {
			BackgroundTransparency = 1,
			Text = n[1],
			TextSize = 12,
			Font = SANS,
			TextColor3 = on and T.accent or T.ink,
			Size = UDim2.new(1, 0, 0, 14),
			Position = UDim2.new(0, 0, 0, 38),
		}, b)
		b.Activated:Connect(function()
			if n[1] == "Phone" then
				phone.Visible = not phone.Visible
			elseif n[1] == "Desk" then
				if desk.Visible then
					desk.Visible = false
					render()
				else
					openDesk()
				end
				return
			elseif n[1] == "Research" then
				-- the research tree lives in the phone app
				phoneApp = "research"
				phone.Visible = true
			elseif n[1] == "Map" then
				navTab = "Map"
				sheet.Visible = false
			else
				navTab = n[1]
				sheetMode = string.lower(n[1])
				sheet.Visible = true
			end
			render()
		end)
		table.insert(navButtons, b)
	end
	if sheet.Visible then
		local y = sheetBody.CanvasPosition
		renderSheet()
		sheetBody.CanvasPosition = y
		local by, bh = sheetBody:GetAttribute("buyY"), sheetBody:GetAttribute("buyH")
		if by and bh then
			sheetBody:SetAttribute("buyY", nil)
			sheetBody:SetAttribute("buyH", nil)
			-- layout settles a frame later: shift the scroll by how much the page grew above the Buy button
			task.defer(function()
				local grew = sheetBody.AbsoluteCanvasSize.Y - bh
				if grew > 0 then
					sheetBody.CanvasPosition = Vector2.new(y.X, by + grew)
				end
			end)
		end
	end
	if phone.Visible then
		renderPhone()
	end
	renderDesk()
	APPS.guide()
end

local function updateNeeds()
	local n = state.need or { h = 100, f = 100, m = 100 }
	for i, k in ipairs({ "h", "f", "m" }) do
		local f = needs:FindFirstChild("N" .. i)
		if f then
			f.Fill.Size = UDim2.new(math.clamp(n[k] / 100, 0, 1), 0, 1, 0)
			f.Fill.BackgroundColor3 = needColor(n[k])
		end
	end
end
Remotes:WaitForChild("State").OnClientEvent:Connect(function(s, dev, light)
	if s and s.cash and deskLastCash and math.abs(s.cash - deskLastCash) >= 1 then
		table.insert(deskLedger, 1, { t = os.time(), a = s.cash - deskLastCash, d = (s.log and s.log[1]) and string.sub(tostring(s.log[1]), 1, 60) or "Cash change" })
		if #deskLedger > 30 then
			table.remove(deskLedger)
		end
	end
	if s and s.cash then
		deskLastCash = s.cash
	end
	if s and s.cash then
		local ok, d = pcall(function()
			state = s
			return finData()
		end)
		if ok and d then
			table.insert(deskHist, { rev = d.rev, exp = d.exp, net = d.net, cash = s.cash })
			if #deskHist > 40 then
				table.remove(deskHist, 1)
			end
		end
	end
	state = s
	isDev = dev
	roomUI.ready = true
	updateNeeds()
	pcall(function() -- ☠ GAME OVER card while s.dead (Shared/GameOver.lua, web showGameOver)
		require(Shared:WaitForChild("GameOver")).Sync(s, dev)
	end)
	pcall(function() -- the 🏰 base pin follows s.mbase (BasePin.Sync rebuilds only when lat/lon change)
		require(Shared:WaitForChild("BasePin")).Sync(s)
	end)
	pcall(Interior.SyncRide, s) -- logistics center: a vehicle change while inside re-applies its speed
	pcall(function() -- 🏪 pins over your shops in the city district you walk (Shared/ShopPos.lua, web S.pos / renderPins)
		require(Shared:WaitForChild("ShopPos")).Sync(s)
	end)
	pcall(function() -- logistics center: pallets on the racks follow the stock (Shared/LcRacks.lua, web buildRacks)
		require(Shared:WaitForChild("LcRacks")).Sync(s, Interior.Key() == "lc" and Interior.Model() or nil, Interior.ORIGIN, Interior.lcCity)
	end)
	if Interior.Key() == "base" then -- at the base: rebuild its buildings only if levels / builds changed (BaseView.Sync)
		pcall(function() -- an error in the base view must not stop render() below
			require(Shared:WaitForChild("BaseView")).Sync(s)
		end)
	end
	if light or UIS:GetFocusedTextBox() then
		cashLabel.Text = money(state.cash)
		return
	end
	render()
end)

-- Clock and date follow your real clock, like the web game.
local SEASONS = { "❄ Winter", "❄ Winter", "🌱 Spring", "🌱 Spring", "🌱 Spring", "☀ Summer", "☀ Summer", "☀ Summer", "🍂 Autumn", "🍂 Autumn", "🍂 Autumn", "❄ Winter" }
local lastSec = -1
RunService.Heartbeat:Connect(function()
	local now = os.time()
	if now == lastSec then
		return
	end
	lastSec = now
	if roomUI.ready then
		-- sound settings and which loop plays (music on the globe, ambience in rooms)
		local X, sn = require(Shared:WaitForChild("Sfx")), state.snd or {}
		X.off, X.musicOff = sn.m == true, sn.mu == true
		X.Scene(Interior.Active() and Interior.Key() or nil)
	end
	local t = os.date("*t", now)
	local h12 = t.hour % 12 == 0 and 12 or t.hour % 12
	local ampm = t.hour < 12 and "AM" or "PM"
	local where = state.home and Data.Cities[state.home.city] and (" · in " .. Data.Cities[state.home.city].name) or ""
	local str = ("%d:%02d %s · %s%s"):format(h12, t.min, ampm, SEASONS[t.month], where)
	if clockLabel.Text ~= str then
		clockLabel.Text = str
		local c = screen:FindFirstChild("Clock")
		if c then
			c.Text = ("%d:%02d"):format(h12, t.min)
		end
	end
	datePill.Text = ('<font color="#fbbf24">Day %d</font>   %s   <b>%d:%02d:%02d %s</b>'):format((state.days or 0) + 1, os.date("%a, %b %d, %Y", now), h12, t.min, t.sec, ampm)
end)

-- Smooth map globe: two textured hemisphere meshes drawn from the web game's
-- country shapes (MapImage), so coastlines and country borders show.
task.spawn(function()
	local planetFolder = workspace:WaitForChild("Planet")
	local ok, err = pcall(function()
		local AssetService = game:GetService("AssetService")
		local Map = require(Shared:WaitForChild("MapImage"))
		-- Colours measured from Mark's web screenshot (land #2f3333, sea #0f1619 on screen),
		-- scaled for how the planet light dims each channel.
		local PAL = {
			-- fitted in Studio: screen = ~0.55 * texture (web on screen: land 47,51,51 sea 15,22,25)
			[0] = { 27, 40, 45 }, -- ocean
			{ 85, 93, 93 }, -- land
			{ 124, 142, 138 }, -- borders and coasts
		}
		local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
		local dec = {}
		for i = 1, 64 do
			dec[string.byte(B64, i)] = i - 1
		end
		-- 3072x1536 map in 6 tiles of 1024x768: 3 across, 2 down. 8 tiles of 1024x1024 ran out
		-- of Roblox's EditableImage memory budget (the 6th failed), and streets need some too.
		local W, H, T, TH = 3072, 1536, 1024, 768
		local NX, NY = W // T, H // TH
		local bufs = {}
		for t = 1, NX * NY do
			bufs[t] = buffer.create(T * TH * 4)
		end
		for row = 1, H do
			local line = Map[row]
			local ty = (row - 1) // TH
			local ry = (row - 1) % TH
			local x = 0
			for i = 1, #line, 2 do
				local v = dec[string.byte(line, i)] * 64 + dec[string.byte(line, i + 1)]
				local col = PAL[bit32.rshift(v, 10)]
				local len = bit32.band(v, 1023)
				local r, g, b = col[1], col[2], col[3]
				for k = x, x + len - 1 do
					local buf = bufs[ty * NX + k // T + 1]
					local off = (ry * T + (k % T)) * 4
					buffer.writeu8(buf, off, r)
					buffer.writeu8(buf, off + 1, g)
					buffer.writeu8(buf, off + 2, b)
					buffer.writeu8(buf, off + 3, 255)
				end
				x += len
			end
			if row % 64 == 0 then
				task.wait()
			end
		end
		local R, C = Config.GlobeRadius, Config.GlobeCenter
		local function dir(lat, lon)
			local la, lo = math.rad(lat), math.rad(lon)
			return Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
		end
		local SEG = 36
		for t = 1, NX * NY do
			local tx, ty = (t - 1) % NX, (t - 1) // NX
			local lon0, lat0 = -180 + 360 / NX * tx, 90 - 180 / NY * ty
			local em = AssetService:CreateEditableMesh()
			local vid, uid, nid = {}, {}, {}
			-- Vertices are kept around the tile's own centre, so the part sits at C + ctr.
			local ctr = dir(lat0 - 90 / NY, lon0 + 180 / NX) * R * 0.7
			for i = 0, SEG do
				local lat = lat0 - (180 / NY) * i / SEG
				for j = 0, SEG do
					local lon = lon0 + (360 / NX) * j / SEG
					local n = dir(lat, lon)
					local k = i * (SEG + 1) + j
					vid[k] = em:AddVertex(n * R - ctr)
					nid[k] = em:AddNormal(n)
					uid[k] = em:AddUV(Vector2.new(j / SEG, i / SEG))
				end
			end
			local function tri(a, b, c)
				local pa, pb, pc = em:GetPosition(vid[a]), em:GetPosition(vid[b]), em:GetPosition(vid[c])
				if (pb - pa):Cross(pc - pa).Magnitude < 1e-6 then
					return
				end
				if (pb - pa):Cross(pc - pa):Dot(pa + pb + pc + ctr * 3) < 0 then
					b, c = c, b
				end
				local f = em:AddTriangle(vid[a], vid[b], vid[c])
				em:SetFaceUVs(f, { uid[a], uid[b], uid[c] })
				em:SetFaceNormals(f, { nid[a], nid[b], nid[c] })
			end
			for i = 0, SEG - 1 do
				for j = 0, SEG - 1 do
					local a = i * (SEG + 1) + j
					local b, c, d = a + 1, a + SEG + 1, a + SEG + 2
					tri(a, c, b)
					tri(b, c, d)
				end
			end
			local img = AssetService:CreateEditableImage({ Size = Vector2.new(T, TH) })
			img:WritePixelsBuffer(Vector2.zero, Vector2.new(T, TH), bufs[t])
			bufs[t] = nil
			-- an editable mesh reserves the biggest size a mesh may have; the fixed copy only what it uses, which leaves
			-- memory for the base's unit models (Shared/UnitMesh)
			local fixed = AssetService:CreateEditableMeshAsync(Content.fromObject(em), { FixedSize = true })
			if fixed then
				em:Destroy()
				em = fixed
			end
			local part = AssetService:CreateMeshPartAsync(Content.fromObject(em))
			part.Name = "Globe" .. t
			part.Anchored = true
			part.CanCollide = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.CFrame = CFrame.new(C + ctr)
			part.TextureContent = Content.fromObject(img)
			part.Parent = planetFolder
			task.wait()
		end
		workspace.Terrain:Clear()
	end)
	if not ok then
		warn("Map globe unavailable, using the plain planet: " .. tostring(err))
	end
end)

-- Planet view ----------------------------------------------------------------------------------------------------------------------
local camera = workspace.CurrentCamera

-- Space backdrop like the web planet view (#gl): near-black navy (#04060d) with a soft
-- blue glow top-left, a purple glow bottom-right, stars, and the globe's cyan halo.
-- It is a big flat panel behind the planet that always faces the camera.
local backdrop = make("Part", {
	Name = "Backdrop",
	Anchored = true,
	CanCollide = false,
	CanQuery = false,
	CanTouch = false,
	CastShadow = false,
	Transparency = 1,
	Size = Vector3.new(10, 10, 1),
}, workspace)
local bgGui = make("SurfaceGui", {
	Face = Enum.NormalId.Front,
	LightInfluence = 0,
	Brightness = 1,
	MaxDistance = 100000,
	SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
	CanvasSize = Vector2.new(1600, 1000),
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Adornee = backdrop,
}, gui.Parent)
local bgRoot = make("Frame", { BackgroundColor3 = Color3.fromHex("04060d"), BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }, bgGui)
-- Soft radial blobs: stacked rounded ellipses, faint in the middle of each ring.
local function blob(cx, cy, w, h, color, alpha)
	for i = 12, 1, -1 do
		local k = i / 12
		corner(make("Frame", {
			BackgroundColor3 = color,
			BackgroundTransparency = 1 - alpha / 12,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(cx, cy),
			Size = UDim2.fromScale(w * k, h * k),
		}, bgRoot), 2000)
	end
end
blob(0.22, 0.18, 1.2, 0.9, Color3.fromRGB(70, 90, 190), 0.3)
blob(0.82, 0.88, 1.0, 0.8, Color3.fromRGB(140, 60, 170), 0.25)
local rng = Random.new(7)
local STAR = { Color3.new(1, 1, 1), Color3.fromHex("cfe3ff"), Color3.fromHex("ffe9c4"), Color3.fromHex("9fb6ff") }
for _ = 1, 260 do
	local sz = rng:NextNumber() < 0.15 and 2 or 1
	corner(make("Frame", {
		BackgroundColor3 = STAR[rng:NextInteger(1, #STAR)],
		BackgroundTransparency = rng:NextNumber(0, 0.5),
		BorderSizePixel = 0,
		Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber()),
		Size = UDim2.fromOffset(sz, sz),
		ZIndex = 2,
	}, bgRoot), 2)
end
-- Cyan atmosphere halo right behind the globe (box-shadow glow on the web).
local halo = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.3, 0.48), ZIndex = 3 }, bgRoot)
make("UIAspectRatioConstraint", { AspectRatio = 1 }, halo)
for i = 10, 1, -1 do
	local k = 1 + (i - 1) * 0.016
	corner(make("Frame", {
		BackgroundColor3 = Color3.fromRGB(120, 190, 210),
		BackgroundTransparency = 1 - 0.035,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(k, k),
		ZIndex = 3,
	}, halo), 2000)
end
local function placeBackdrop()
	local R = Config.GlobeRadius
	local center = Config.GlobeCenter
	local camPos = camera.CFrame.Position
	local toCam = (camPos - center).Unit
	-- Just behind the planet's centre: the near half of the globe still draws in front, and the
	-- panel stays close enough for Roblox to draw its SurfaceGui (far panels vanish).
	local far = R * 0.05
	local d = (camPos - center).Magnitude + far
	local hgt = 2 * d * math.tan(math.rad(camera.FieldOfView / 2)) * 1.05
	local vp = camera.ViewportSize
	local wid = hgt * (vp.X / math.max(1, vp.Y))
	backdrop.Size = Vector3.new(math.min(wid, 2048), math.min(hgt, 2048), 1)
	backdrop.CFrame = CFrame.lookAt(center - toCam * far, camPos, camera.CFrame.UpVector)
	bgGui.CanvasSize = Vector2.new(1000 * wid / hgt, 1000)
	-- The halo sits behind the globe: its size on the panel grows with how far back the panel is.
	local glow = R * d / (camPos - center).Magnitude * 2.1
	halo.Size = UDim2.fromScale(glow / wid, glow / hgt)
end
local planet = workspace:WaitForChild("Planet")
do
	-- The server's neon shell tinted the whole globe blue and drew a hard ring; the web glow
	-- is only outside the rim (the halo above), so hide the shell.
	local sh = planet:FindFirstChild("Atmosphere")
	if sh then
		sh.Transparency = 1
	end
end
local cityParts = planet:WaitForChild("Cities")
-- City markers drawn like the web planet view (index.html drawCities/drawCityLights):
-- a small flat dot in screen pixels (r = 2.5 + size*0.9, ink, teal when owned) with a
-- thin dark outline, fading toward the horizon, plus a soft warm glow only on the night side.
-- The server's Part stays as an invisible anchor for picking and labels.
local cityDots = {}
for _, p in ipairs(cityParts:GetChildren()) do
	p.Transparency = 1
	local c = Data.Cities[p:GetAttribute("CityIndex")]
	local r = 2.5 + (c and c.size or 3) * 0.9
	local glow = make("BillboardGui", { Name = "Glow", Size = UDim2.fromOffset(1, 1), LightInfluence = 0, AlwaysOnTop = false, ResetOnSpawn = false, Adornee = p }, gui)
	local gr = make("Frame", { BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(255, 214, 140), Size = UDim2.fromScale(1, 1) }, glow)
	corner(gr, 999)
	make("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(0.5, 0.75), NumberSequenceKeypoint.new(1, 1) }) }, gr)
	local bb = make("BillboardGui", { Name = "Dot", Size = UDim2.fromOffset(1, 1), LightInfluence = 0, AlwaysOnTop = false, ResetOnSpawn = false, Adornee = p }, gui)
	local dot = make("Frame", { BorderSizePixel = 0, BackgroundColor3 = T.ink, Size = UDim2.fromScale(1, 1) }, bb)
	corner(dot, 999)
	local st = make("UIStroke", { Color = T.panel, Thickness = 1.2, Transparency = 0.2 }, dot)
	local ring = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 18, 1, 18), Visible = false }, dot)
	corner(ring, 999)
	make("UIStroke", { Color = T.accent, Thickness = 2.5 }, ring)
	local lr = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(18, 18), Visible = false }, dot)
	corner(lr, 999)
	make("UIStroke", { Color = Color3.fromRGB(245, 158, 11), Thickness = 2.2, Transparency = 0.15 }, lr)
	-- red ring: a country you are at war with (solid) or occupy (thinner), like the web
	local wr = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(22, 22), Visible = false }, dot)
	corner(wr, 999)
	local wrs = make("UIStroke", { Color = Color3.fromRGB(220, 38, 38), Thickness = 2.4, Transparency = 0.1 }, wr)
	cityDots[p] = { wr = wr, wrs = wrs, lrs = lr:FindFirstChildOfClass("UIStroke"), lr = lr, r = r, bb = bb, dot = dot, st = st, ring = ring, glow = glow, gr = gr, c = c }
end
-- Sun's subsolar point from UTC time, like the web sunPoint(): night = more than 90° away.
local function sunDir()
	local t = DateTime.now():ToUniversalTime()
	local hours = t.Hour + t.Minute / 60
	local doy = os.date("!*t").yday
	local lon = math.rad(-(hours - 12) * 15)
	local lat = math.rad(23.44 * math.sin(2 * math.pi * (doy - 81) / 365))
	return Vector3.new(math.cos(lat) * math.sin(lon), math.sin(lat), math.cos(lat) * math.cos(lon))
end
local yaw, pitch, dist = math.rad(-73), math.rad(30), Config.GlobeRadius * 2.6
local dragging, dragMoved = false, 0

-- Floating city names like the web map.
local cityLabels = {}
-- profit per day of the cities you own, shown on their labels like the web map

for _, p in ipairs(cityParts:GetChildren()) do
	local bb = make("BillboardGui", {
		Size = UDim2.new(0, 140, 0, 20),
		StudsOffsetWorldSpace = Vector3.new(0, 0, 0),
		SizeOffset = Vector2.new(0.55, 0),
		AlwaysOnTop = true,
		MaxDistance = Config.GlobeRadius * 3.2,
		LightInfluence = 0,
		Adornee = p,
	}, gui)
	bb.Size = UDim2.new(0, 220, 0, 20)
	bb.SizeOffset = Vector2.new(0.55, 0)
	make("TextLabel", {
		Name = "L",
		BackgroundTransparency = 1,
		Text = p:GetAttribute("CityName") or "",
		Font = SANS,
		TextSize = 14,
		TextColor3 = T.ink,
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 1, 0),
	}, bb)
	cityLabels[p] = bb
end

local function focusCity(i)
	local c = type(i) == "table" and i or Data.Cities[i] -- a city index, or any { lat, lon } (the 🏰 base pin)
	local goalYaw, goalPitch = math.rad(c.lon), math.rad(c.lat)
	-- spin the short way round
	local d = (goalYaw - yaw + math.pi) % (2 * math.pi) - math.pi
	local startYaw, startPitch = yaw, pitch
	local t0 = os.clock()
	task.spawn(function()
		while os.clock() - t0 < 0.6 do
			local a = TweenService:GetValue((os.clock() - t0) / 0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			yaw = startYaw + d * a
			pitch = startPitch + (goalPitch - startPitch) * a
			task.wait()
		end
	end)
end

function openCity(i)
	selectedCity = i
	sheetMode = "city"
	navTab = "Map"
	sheet.Visible = true
	focusCity(i)
	render()
end
-- 🏰 base pin on the globe (web mbaSync; Shared/BasePin.lua): tap it to turn the globe there and get "Visit base"
pcall(require(Shared:WaitForChild("BasePin")).Init, { planet = planet, gui = gui, T = T, inset = inset, toast = showToast, fly = focusCity, visit = function(m)
	-- web mbaView fly-in: the globe turns to the base, then you walk in at the gate
	pcall(focusCity, m)
	showToast("🏰 Flying to your military base")
	task.delay(0.7, function()
		enterRoom("base", ("🏰 %s military base"):format(m.cty or ""))
	end)
end })

-- Tapping the needs bars opens Life in your home city (like the web game).
make("TextButton", { BackgroundTransparency = 1, Text = "", Size = UDim2.new(1, 0, 1, 0), ZIndex = 5 }, needs).Activated:Connect(function()
	cityTab = "Life"
	openCity(state.home and state.home.city or (state.job and state.job.city) or selectedCity or 1)
end)

-- Street view: keep zooming into a city and the camera flies down to its 3D streets,
-- like the web game's planet-to-streets zoom. Zoom back out to return to the planet.
local panStreet
local street = nil -- { city, yaw, pitch, dist, fly = { from, t0 } }
local STREET_MAX, STREET_MIN = 650, 25 -- Roblox auto quality only draws a few hundred studs out
local backPill
-- Lit 3D buildings for street view, built here from the server's OpenFreeMap footprints:
-- walls extruded from each footprint with the web game's night window textures (winTex),
-- flat roofs, all merged into a few meshes per city.
local AssetService = game:GetService("AssetService")
local streetMeshes = {} -- city index → Folder
local winImgs = {}
local function winImage(kind)
	if winImgs[kind] then
		return winImgs[kind]
	end
	local S = 256
	local buf = buffer.create(S * S * 4)
	local function rect(x, y, w, h, c)
		for yy = y, math.min(S - 1, y + h - 1) do
			for xx = x, math.min(S - 1, x + w - 1) do
				local o = (yy * S + xx) * 4
				buffer.writeu8(buf, o, c[1])
				buffer.writeu8(buf, o + 1, c[2])
				buffer.writeu8(buf, o + 2, c[3])
				buffer.writeu8(buf, o + 3, 255)
			end
		end
	end
	local LW = { { 255, 217, 138 }, { 255, 207, 120 }, { 255, 230, 176 }, { 255, 194, 102 }, { 255, 241, 210 }, { 255, 217, 138 }, { 207, 224, 255 } }
	local rng = Random.new(#kind * 97)
	local function win(x, y, w, h)
		rect(x, y, w, h, rng:NextNumber() < 0.42 and LW[rng:NextInteger(1, #LW)] or { 42, 50, 61 })
	end
	local dark, line = { 29, 36, 45 }, { 18, 23, 29 }
	rect(0, 0, S, S, kind == "glass" and { 38, 50, 63 } or dark)
	for i = 0, 3 do
		for j = 0, 3 do
			local x, y = i * 64, j * 64
			if kind == "glass" then
				win(x + 8, y + 8, 48, 40)
				rect(x, y, 2, 64, line)
				rect(x, y + 60, 64, 4, line)
			elseif kind == "concrete" then
				win(x + 3, y + 14, 28, 22)
				win(x + 34, y + 14, 27, 22)
				rect(x, y + 36, 64, 3, line)
				rect(x + 30, y + 14, 3, 22, line)
			elseif kind == "apt" then
				win(x + 12, y + 8, 40, 26)
				rect(x + 6, y + 40, 52, 16, { 22, 27, 34 })
				rect(x + 6, y + 40, 52, 2, { 14, 18, 23 })
			else
				win(x + 14, y + 10, 36, 34)
				rect(x, y + 60, 64, 4, line)
			end
		end
	end
	local img = AssetService:CreateEditableImage({ Size = Vector2.new(S, S) })
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(S, S), buf)
	winImgs[kind] = img
	return img
end
local function bldKind(h, k)
	if h >= 40 then
		return "glass"
	elseif h >= 14 then
		return k % 2 == 0 and "concrete" or "apt"
	end
	return "home"
end
-- Ear-clipping triangulation of a simple polygon (list of Vector2), for roofs.
local function triangulate(P)
	local n = #P
	local idx = {}
	local area = 0
	for i = 1, n do
		local a, b = P[i], P[i % n + 1]
		area += a.X * b.Y - b.X * a.Y
	end
	for i = 1, n do
		idx[i] = area > 0 and i or n + 1 - i
	end
	local out = {}
	local function cross(o, a, b)
		return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
	end
	local guard = 0
	while #idx > 3 and guard < n * n do
		guard += 1
		local m = #idx
		local clipped = false
		for i = 1, m do
			local i0, i1, i2 = idx[(i - 2) % m + 1], idx[i], idx[i % m + 1]
			local a, b, c = P[i0], P[i1], P[i2]
			if cross(a, b, c) > 0 then
				local inside = false
				for _, j in ipairs(idx) do
					if j ~= i0 and j ~= i1 and j ~= i2 then
						local p = P[j]
						if cross(a, b, p) >= 0 and cross(b, c, p) >= 0 and cross(c, a, p) >= 0 then
							inside = true
							break
						end
					end
				end
				if not inside then
					table.insert(out, { i0, i1, i2 })
					table.remove(idx, i)
					clipped = true
					break
				end
			end
		end
		if not clipped then
			break
		end
	end
	if #idx == 3 then
		table.insert(out, { idx[1], idx[2], idx[3] })
	end
	return out
end
local function buildStreetMeshes(i)
	if streetMeshes[i] then
		streetMeshes[i].Parent = workspace
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "StreetBuildings"
	streetMeshes[i] = folder
	folder.Parent = workspace
	local all, page, total = {}, 1, nil
	for _ = 1, 40 do -- the server may still be loading tiles
		local list, n = Action:InvokeServer("streetsBld", i, page)
		if list then
			total = n
			for _, b in ipairs(list) do
				table.insert(all, b)
			end
			if #all >= total then
				break
			end
			page += 1
		else
			task.wait(1.5)
		end
	end
	if #all == 0 then
		return
	end
	local O = CityWorld.Origin(i)
	-- Plain parts made here on the client (nothing to replicate), with the web night-window
	-- pattern as tiled Textures that all share one image per style. No EditableMesh memory needed.
	local function box(size, cf, color, parent)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
		p.Material = Enum.Material.SmoothPlastic
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Size, p.CFrame, p.Color = size, cf, color
		p.Parent = parent
		return p
	end
	local roads = Action:InvokeServer("streetsRoads", i) or {}
	local roadCol = Color3.fromRGB(62, 56, 48)
	for k, r in ipairs(roads) do
		local a, b = Vector3.new(O.X + r[1], 0.2, O.Z + r[2]), Vector3.new(O.X + r[3], 0.2, O.Z + r[4])
		local len = (b - a).Magnitude
		if len > 0.5 then
			box(Vector3.new(r[5], 0.3, len + r[5] * 0.5), CFrame.lookAt((a + b) / 2, b), roadCol, folder)
		end
		if k % 400 == 0 then
			task.wait()
		end
	end
	local imgs = {}
	for k, b in ipairs(all) do
		local flat, mh, h = b[1], b[2], b[3]
		local kind = bldKind(h, k)
		local pts = {}
		for q = 1, #flat - 1, 2 do
			table.insert(pts, Vector3.new(O.X + flat[q], 0, O.Z + flat[q + 1]))
		end
		-- Oriented box along the footprint's longest edge.
		local best, axis = 0, Vector3.xAxis
		for q = 1, #pts - 1 do
			local e = pts[q + 1] - pts[q]
			if e.Magnitude > best then
				best, axis = e.Magnitude, e.Unit
			end
		end
		local side = Vector3.yAxis:Cross(axis)
		local a0, a1, s0, s1 = math.huge, -math.huge, math.huge, -math.huge
		for _, p in ipairs(pts) do
			local pa, ps = p:Dot(axis), p:Dot(side)
			a0, a1 = math.min(a0, pa), math.max(a1, pa)
			s0, s1 = math.min(s0, ps), math.max(s1, ps)
		end
		local L, W = a1 - a0, s1 - s0
		if L * W >= 12 and L < 600 and W < 600 then
			local c = axis * (a0 + a1) / 2 + side * (s0 + s1) / 2
			local part = box(Vector3.new(L, h - mh, W), CFrame.fromMatrix(Vector3.new(c.X, mh + (h - mh) / 2, c.Z), axis, Vector3.yAxis), Color3.fromRGB(29, 36, 45), folder)
			imgs[kind] = imgs[kind] or Content.fromObject(winImage(kind))
			for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right }) do
				local t = Instance.new("Texture")
				t.Face = face
				t.ColorMapContent = imgs[kind]
				t.StudsPerTileU, t.StudsPerTileV = 14.4, 12.8
				t.OffsetStudsU = (k * 5.3) % 14.4
				t.Parent = part
			end
		end
		if k % 150 == 0 then
			task.wait()
		end
	end
end
local function nearestFacingCity()
	local camDir = (camera.CFrame.Position - Config.GlobeCenter).Unit
	local best, bestDot = nil, -1
	for i, c in ipairs(Data.Cities) do
		local la, lo = math.rad(c.lat), math.rad(c.lon)
		local d = Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
		local dot = d:Dot(camDir)
		if dot > bestDot then
			best, bestDot = i, dot
		end
	end
	return best
end
local function enterStreets(i)
	if street then
		return
	end
	pcall(require(Shared:WaitForChild("BasePin")).Close)
	task.spawn(function()
		Action:InvokeServer("streets", i)
	end)
	task.spawn(buildStreetMeshes, i)
	workspace:SetAttribute("StreetCity", i)
	street = { pan = Vector3.zero, city = i, yaw = math.rad(35), pitch = math.rad(50), dist = 320, fly = { from = camera.CFrame, t0 = os.clock() } }
	sheet.Visible = false
	if backPill then
		backPill.Visible = true
		backPill.Text = "🌍  Back to planet · " .. Data.Cities[i].name
	end
	bgGui.Enabled = false
	planet.Parent = nil
	-- Brighter night light in the streets so buildings read clearly.
	local L = game:GetService("Lighting")
	L.Ambient, L.OutdoorAmbient, L.Brightness = Color3.fromRGB(150, 160, 175), Color3.fromRGB(150, 160, 175), 2
end
local function leaveStreets()
	if not street then
		return
	end
	local i = street.city
	street = nil
	workspace:SetAttribute("StreetCity", nil)
	if streetMeshes[i] then
		streetMeshes[i].Parent = nil
	end
	planet.Parent = workspace
	bgGui.Enabled = true
	local L = game:GetService("Lighting")
	L.Ambient, L.OutdoorAmbient, L.Brightness = Color3.fromRGB(128, 128, 128), Color3.fromRGB(128, 128, 128), 1
	if backPill then
		backPill.Visible = false
	end
	dist = Config.GlobeRadius * 1.5
	focusCity(i)
end
require(Shared:WaitForChild("StreetLook")).Start() -- night haze and window glow while the streets are open
require(Shared:WaitForChild("ShopPos")).Enter = function(i) -- "📍 Place on map" from another city flies to its street view
	if street and street.city ~= i then
		leaveStreets()
	end
	enterStreets(i)
end
backPill = corner(make("TextButton", {
	Text = "",
	Font = BOLD,
	TextSize = 14,
	TextColor3 = T.ink,
	BackgroundColor3 = T.panel,
	AutomaticSize = Enum.AutomaticSize.X,
	Size = UDim2.new(0, 0, 0, 38),
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, inset + 72),
	Visible = false,
}, gui), 19)
stroke(backPill)
pad(backPill, 16, 0)
backPill.Activated:Connect(leaveStreets)

RunService:BindToRenderStep("MeridiaPlanet", Enum.RenderPriority.Camera.Value + 1, function()
	if Interior.Active() then
		return
	end
	if street then
		camera.CameraType = Enum.CameraType.Scriptable
		local target = CityWorld.Origin(street.city) + street.pan + Vector3.new(0, 4, 0)
		local dir = Vector3.new(math.cos(street.pitch) * math.sin(street.yaw), math.sin(street.pitch), math.cos(street.pitch) * math.cos(street.yaw))
		local goal = CFrame.lookAt(target + dir * street.dist, target)
		if street.fly then
			local a = math.clamp((os.clock() - street.fly.t0) / 0.9, 0, 1)
			camera.CFrame = street.fly.from:Lerp(goal, TweenService:GetValue(a, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut))
			if a >= 1 then
				street.fly = nil
			end
		else
			camera.CFrame = goal
		end
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	local center = Config.GlobeCenter
	local dir = Vector3.new(math.cos(pitch) * math.sin(yaw), math.sin(pitch), math.cos(pitch) * math.cos(yaw))
	camera.CFrame = CFrame.lookAt(center + dir * dist, center)
	placeBackdrop()
	-- Only label cities on the near side, and small towns only when zoomed in,
	-- so names don't pile up at the planet's edge.
	local zoom = dist / Config.GlobeRadius
	local sun = sunDir()
	local labelCands = {}
	for _, p in ipairs(cityParts:GetChildren()) do
		local i = tonumber(p.Name)
		local sel = i == selectedCity and sheet.Visible
		local d = cityDots[p]
		if d then
			local up = (p.Position - center).Unit
			local facing0 = up:Dot(dir)
			if facing0 < 0.05 then
				d.bb.Enabled, d.glow.Enabled = false, false
			else
				local k = math.min(1.6, 0.85 + 0.08 * (2.6 / zoom) * 3)
				local px = d.r * k * 2
				local fade = math.max(0.35, 1 - (1 - facing0) * 0.6)
				local owned = cityIncome[i] ~= nil
				d.bb.Enabled = true
				d.bb.Size = UDim2.fromOffset(px, px)
				d.dot.BackgroundColor3 = owned and T.own or T.ink
				d.dot.BackgroundTransparency = 1 - fade
				d.st.Transparency = 1 - fade * 0.8
				d.ring.Visible = sel
				local pol = state.pol
				local cn = d.c and d.c.country
				local mine = pol ~= nil and (pol.r or -1) >= 0 and cn == pol.c
				local inf = pol ~= nil and pol.ctrl ~= nil and cn ~= nil and pol.ctrl[cn] ~= nil
				d.lr.Visible = mine or inf
				if d.lrs then
					-- web: #f59e0b for the country you lead, thinner #fb923c for countries you control
					d.lrs.Color = mine and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(251, 146, 60)
					d.lrs.Thickness = mine and 2.2 or 1.6
				end
				local mil = pol and pol.mil
				local war = mil ~= nil and mil.wars ~= nil and cn ~= nil and mil.wars[cn] ~= nil
				local occ = mil ~= nil and mil.occ ~= nil and cn ~= nil and mil.occ[cn] ~= nil
				d.wr.Visible = war or occ
				d.wrs.Thickness = war and 2.4 or 1.8
				local night = up:Dot(sun) < -0.02
				d.glow.Enabled = night
				if night then
					local tw = 0.75 + 0.25 * math.sin(os.clock() * 1.7 + i)
					d.glow.Size = UDim2.fromOffset(px * 2.4 * 2 / 2, px * 2.4 * 2 / 2)
					d.gr.BackgroundTransparency = 1 - tw * fade
				end
			end
		end
		local bb = cityLabels[p]
		if bb then
			local facing = (p.Position - center).Unit:Dot(dir)
			local size = Data.Cities[i] and Data.Cities[i].size or 3
			local inc = cityIncome[i]
			bb.Enabled = sel or inc ~= nil or (facing > 0.35 and (size >= 5 or 2.6 / zoom > 1.8))
			if facing < 0.1 then
				bb.Enabled = false
			end
			local l = bb:FindFirstChild("L")
			if l then
				if inc then
					l.Text = ("%s  %s/hr"):format(Data.Cities[i].name, money(inc))
					l.TextColor3 = T.own
				else
					l.Text = Data.Cities[i].name
					l.TextColor3 = Color3.fromRGB(200, 205, 210)
				end
			end
			if bb.Enabled then
				table.insert(labelCands, { bb = bb, p = p, pri = (sel and 1e9 or 0) + (inc and 1e6 + inc / 1e6 or 0) + size * 10 + facing })
			end
		end
	end
	-- No overlapping names: keep the most important (selected, owned, biggest) and hide
	-- any label whose box on screen would hit one already placed.
	table.sort(labelCands, function(a, b)
		return a.pri > b.pri
	end)
	local placed = {}
	for _, c in ipairs(labelCands) do
		local v = camera:WorldToViewportPoint(c.p.Position)
		local l = c.bb:FindFirstChild("L")
		local w = (l and l.TextBounds.X or 80) + 10
		local x0, y0 = v.X + 6, v.Y - 10
		local ok = true
		for _, r in ipairs(placed) do
			if x0 < r[3] and x0 + w > r[1] and y0 < r[4] and y0 + 20 > r[2] then
				ok = false
				break
			end
		end
		c.bb.Enabled = ok
		if ok then
			table.insert(placed, { x0, y0, x0 + w, y0 + 20 })
		end
	end
end)

-- Roblox's default camera and movement scripts mark mouse input as "processed",
-- so we decide ourselves whether the pointer is over our UI.
pcall(function()
	local pm = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
	pm:GetControls():Disable()
end)
local function overUi(pos)
	for _, o in ipairs(player.PlayerGui:GetGuiObjectsAtPosition(pos.X, pos.Y)) do
		-- city dots, glows and labels are BillboardGuis inside gui: they are part of the map, not UI,
		-- so a click right on a dot must still reach pickCity
		if o:IsDescendantOf(gui) and o.Visible and not o:FindFirstAncestorWhichIsA("BillboardGui") and (o:IsA("GuiButton") or o:IsA("TextBox") or o:IsA("ScrollingFrame") or o.BackgroundTransparency < 1) then
			return true
		end
	end
	return false
end
local function isPress(t)
	return t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
end

-- One zoom path for wheel and pinch: planet → (at the closest zoom) city streets → back out.
local lastTap = nil
local pickCity
-- The city on screen nearest the pointer (within 22 px), on the planet's near side.
pickCity = function(pos)
	pos = Vector2.new(pos.X, pos.Y)
	if street then
		return nil
	end
	local best, bestD = nil, 22
	local camPos = camera.CFrame.Position
	for _, p in ipairs(cityParts:GetChildren()) do
		local ci = p:GetAttribute("CityIndex")
		if ci and (p.Position - Config.GlobeCenter):Dot(camPos - p.Position) > 0 then
			local v, on = camera:WorldToScreenPoint(p.Position) -- same space as input.Position (no top-bar inset)
			if on then
				local d = (Vector2.new(v.X, v.Y) - pos).Magnitude
				if d < bestD then
					best, bestD = ci, d
				end
			end
		end
	end
	return best
end
local function zoomBy(f)
	local minD, maxD = Config.GlobeRadius * 1.25, Config.GlobeRadius * 5
	if street then
		if street.fly then
			return
		end
		street.dist = math.clamp(street.dist / f, STREET_MIN, STREET_MAX)
		return
	end
	dist = math.clamp(dist / f, minD, maxD)
end
UIS.InputBegan:Connect(function(input)
	if isPress(input.UserInputType) and lastTap and os.clock() - lastTap.t < 0.45 then
		local ci = lastTap.city -- the globe may have turned to it after the first click
		if (Vector2.new(input.Position.X, input.Position.Y) - lastTap.pos).Magnitude < 30 then
			lastTap = nil
			enterStreets(ci)
			return
		end
	end
	if isPress(input.UserInputType) and not overUi(input.Position) then
		dragging, dragMoved = true, 0
	end
end)
UIS.InputEnded:Connect(function(input)
	if not (isPress(input.UserInputType) and dragging) then
		return
	end
	dragging = false
	if dragMoved > 6 then
		return
	end
	local okT, hitT = pcall(require(Shared:WaitForChild("BasePin")).Tap, input.Position, street)
	if okT and hitT then
		return -- the 🏰 base pin took the tap (not the city under it)
	end
	local ci = pickCity(Vector2.new(input.Position.X, input.Position.Y))
	if ci then
		lastTap = { city = ci, t = os.clock(), pos = Vector2.new(input.Position.X, input.Position.Y) }
		-- Start building this city's streets on the server now, so a double-click finds them ready.
		task.spawn(function()
			Action:InvokeServer("streets", ci)
		end)
		openCity(ci)
	end
end)
-- Mouse drags are read every frame from the pointer position, which works even
-- when Roblox's own scripts swallow the movement events.
local lastMouse = nil
-- Street view like the web map: drag to move around, right-drag to turn and tilt.
panStreet = function(d)
	local k = street.dist / 700
	local fwd = Vector3.new(math.sin(street.yaw), 0, math.cos(street.yaw))
	local right = Vector3.new(fwd.Z, 0, -fwd.X)
	street.pan -= (right * d.X + fwd * d.Y) * k
	if street.pan.Magnitude > 2600 then
		street.pan = street.pan.Unit * 2600
	end
end
local rdrag, lastR = false, nil
UIS.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 and not overUi(input.Position) then
		rdrag = true
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		rdrag, lastR = false, nil
	end
end)
RunService.RenderStepped:Connect(function()
	if rdrag and street and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		local m = UIS:GetMouseLocation()
		if lastR then
			local d = m - lastR
			street.yaw -= d.X * 0.006
			street.pitch = math.clamp(street.pitch + d.Y * 0.006, 0.08, 1.45)
		end
		lastR = m
	else
		lastR = nil
	end
end)
-- Planes between big cities and cargo ships on ocean lanes, like the web drawTraffic():
-- fixed loops so they are always somewhere. Markers are BillboardGuis on tiny anchor parts,
-- so the far side of the globe hides them. (A function, not a do-block: the main chunk
-- is at Luau's 200-register limit.)
task.spawn(function()
	local function unit(c)
		local la, lo = math.rad(c.lat), math.rad(c.lon)
		return Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
	end
	local function slerp(a, b, t)
		local w = math.acos(math.clamp(a:Dot(b), -1, 1))
		if w < 1e-4 then
			return a
		end
		return (a * math.sin((1 - t) * w) + b * math.sin(t * w)) / math.sin(w)
	end
	local big, byName = {}, {}
	for _, c in ipairs(Data.Cities) do
		byName[c.name] = c
		if (c.size or 0) >= 4 then
			table.insert(big, c)
		end
	end
	local folder = make("Folder", { Name = "Traffic" }, planet)
	local items = {}
	-- Small 3D models built from parts, nose toward -Z (the way CFrame.lookAt faces), +Y up.
	-- Neon at about half brightness stays crisp (full Neon blooms) and ignores the dim planet light.
	local function piece(model, size, cf, col, shape)
		local p = make("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			Material = Enum.Material.Neon, Color = Color3.new(col.R * 0.55, col.G * 0.55, col.B * 0.55),
			Size = size, CFrame = cf, Shape = shape or Enum.PartType.Block,
		}, model)
		return p
	end
	local function marker(plane)
		local m = make("Model", { Name = plane and "Plane" or "Ship" })
		local root
		if plane then
			local body, wing, tail = Color3.fromRGB(235, 240, 250), Color3.fromRGB(150, 180, 255), Color3.fromRGB(70, 110, 235)
			-- fuselage (a cylinder lies along X, so turn it to run nose to tail)
			root = piece(m, Vector3.new(5.6, 0.8, 0.8), CFrame.Angles(0, math.rad(90), 0), body, Enum.PartType.Cylinder)
			piece(m, Vector3.new(0.8, 0.8, 0.8), CFrame.new(0, 0, -2.8), body, Enum.PartType.Ball) -- nose
			piece(m, Vector3.new(0.6, 0.6, 0.6), CFrame.new(0, 0.05, 2.8), body, Enum.PartType.Ball) -- tail cone
			for _, sx in ipairs({ -1, 1 }) do
				-- swept main wing, tailplane and an engine under each wing
				piece(m, Vector3.new(3.4, 0.14, 1.1), CFrame.new(sx * 1.8, -0.1, 0.35) * CFrame.Angles(0, math.rad(-sx * 28), 0), wing)
				piece(m, Vector3.new(1.3, 0.12, 0.6), CFrame.new(sx * 0.75, 0.1, 2.5) * CFrame.Angles(0, math.rad(-sx * 25), 0), wing)
				piece(m, Vector3.new(0.9, 0.36, 0.36), CFrame.new(sx * 1.4, -0.4, -0.1) * CFrame.Angles(0, math.rad(90), 0), tail, Enum.PartType.Cylinder)
			end
			piece(m, Vector3.new(0.14, 1.1, 0.9), CFrame.new(0, 0.7, 2.45) * CFrame.Angles(math.rad(-25), 0, 0), tail) -- fin
		else
			local hull, deck = Color3.fromRGB(70, 100, 150), Color3.fromRGB(230, 235, 240)
			root = piece(m, Vector3.new(1.3, 0.5, 5), CFrame.new(), hull)
			piece(m, Vector3.new(0.9, 0.5, 0.9), CFrame.new(0, 0, -2.6) * CFrame.Angles(0, math.rad(45), 0), hull) -- bow
			piece(m, Vector3.new(1.1, 0.9, 0.8), CFrame.new(0, 0.7, 1.9), deck) -- bridge
			local box = { Color3.fromRGB(220, 90, 70), Color3.fromRGB(240, 180, 60), Color3.fromRGB(80, 170, 120) }
			for i = 1, 3 do
				piece(m, Vector3.new(1.05, 0.45, 0.95), CFrame.new(0, 0.48, -1.9 + (i - 1) * 1.05), box[i]) -- containers
			end
		end
		m.PrimaryPart = root
		root.PivotOffset = root.CFrame:Inverse() -- pivot at the model's origin, facing -Z
		m.Parent = folder
		return m
	end
	local rng = Random.new(424242)
	if #big >= 2 then
		for _ = 1, 28 do
			local a, b = big[rng:NextInteger(1, #big)], big[rng:NextInteger(1, #big)]
			if a ~= b then
				local ua, ub = unit(a), unit(b)
				local km = math.acos(math.clamp(ua:Dot(ub), -1, 1)) * 6371
				table.insert(items, { a = ua, b = ub, per = 40 + km / 120, ph = rng:NextNumber(), m = marker(true), plane = true })
			end
		end
	end
	local LANES = { { "New York", "London" }, { "Los Angeles", "Tokyo" }, { "Shanghai", "Singapore" }, { "Singapore", "Dubai" }, { "Dubai", "Rotterdam" }, { "São Paulo", "Lagos" }, { "Houston", "Rotterdam" }, { "Sydney", "Shanghai" }, { "Mumbai", "Cairo" }, { "Vancouver", "Shanghai" }, { "Buenos Aires", "Johannesburg" }, { "Miami", "Lagos" } }
	for i, l in ipairs(LANES) do
		local a, b = byName[l[1]], byName[l[2]]
		if a and b then
			table.insert(items, { a = unit(a), b = unit(b), per = 260 + (i - 1) * 17, ph = ((i - 1) * 0.137) % 1, m = marker(false) })
		end
	end
	RunService.RenderStepped:Connect(function()
		if planet.Parent == nil or Interior.Active() then
			return
		end
		local C, R = Config.GlobeCenter, Config.GlobeRadius
		local t = os.clock()
		for _, it in ipairs(items) do
			local u = (t / it.per + it.ph) % 1
			local du = 0.004
			if not it.plane then
				-- ships sail there and back, so they turn round at each end
				if u < 0.5 then
					u = u * 2
				else
					u, du = 2 - u * 2, -0.004
				end
			end
			local h = it.plane and 2.2 or 0.45
			local d0 = slerp(it.a, it.b, u)
			local d1 = slerp(it.a, it.b, math.clamp(u + du, 0, 1))
			if (d1 - d0).Magnitude < 1e-5 then
				d1 = slerp(it.a, it.b, math.clamp(u - du, 0, 1))
				d1 = d0 + (d0 - d1)
			end
			it.m:PivotTo(CFrame.lookAt(C + d0 * (R + h), C + d1 * (R + h), d0))
		end
	end)
end)
-- Country outlines and oil rigs on the planet (web drawAllies, drawConflicts, drawRigs):
-- green round your allies, the conflict colour (WARC) round countries in a conflict, and a
-- barrel marker on each of your rigs. Outlines are thin neon parts along Shared/Borders rings.
task.spawn(function()
	local Borders = require(Shared:WaitForChild("Borders"))
	local WARC = { Color3.fromHex("b9961c"), Color3.fromHex("e07a2a"), Color3.fromHex("d84a4a"), Color3.fromHex("9b1111") }
	local ALLY = Color3.fromHex("22c55e")
	local C, R = Config.GlobeCenter, Config.GlobeRadius
	local function unit(lon, lat)
		local la, lo = math.rad(lat), math.rad(lon)
		return Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
	end
	local root = make("Folder", { Name = "Outlines" }, planet)
	local built = {} -- key "Country|kind" → { folder, sig }
	local function seg(parent, a, b, col, w, lift)
		local pa, pb = C + a * (R + lift), C + b * (R + lift)
		local len = (pb - pa).Magnitude
		if len < 1e-3 then
			return
		end
		make("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			-- Neon at full colour blooms into a thick glow; at 0.55 it reads as a crisp bright line
			Material = Enum.Material.Neon, Color = Color3.new(col.R * 0.55, col.G * 0.55, col.B * 0.55), Size = Vector3.new(w, w, len + w * 0.5),
			CFrame = CFrame.lookAt((pa + pb) / 2, pb, (pa + pb).Unit),
		}, parent)
	end
	local function outline(name, col, w, lift)
		local f = Instance.new("Folder")
		f.Name = name
		local n = 0
		for _, ring in ipairs(Borders[name] or {}) do
			local cnt = #ring // 2
			for i = 1, cnt do
				local j = i % cnt + 1
				local a, b = unit(ring[i * 2 - 1], ring[i * 2]), unit(ring[j * 2 - 1], ring[j * 2])
				local ang = math.acos(math.clamp(a:Dot(b), -1, 1))
				-- long edges are cut so they follow the curve of the planet
				local parts = math.max(1, math.ceil(ang / math.rad(2)))
				local prev = a
				for k = 1, parts do
					local nx = k == parts and b or a:Lerp(b, k / parts).Unit
					seg(f, prev, nx, col, w, lift)
					prev = nx
					n += 1
					if n % 300 == 0 then
						task.wait()
					end
				end
			end
		end
		f.Parent = root
		return f
	end
	local rigGui = {} -- rig id → { part, bb }
	while true do
		if roomUI.ready then
			local want = {}
			local pol, me = state.pol, nil
			if pol and (pol.r or -1) >= 0 then
				me = pol.c
			end
			for _, w in ipairs(state.wars or {}) do
				local l = tonumber(w.l) or 0
				if l > 0 and WARC[l] then
					for _, n in ipairs({ w.a, w.b }) do
						local k = n .. "|war"
						if not want[k] or want[k].l < l then
							want[k] = { n = n, l = l, sig = "w" .. l, col = WARC[l], w = l >= 4 and 0.45 or 0.35, lift = 0.35 }
						end
					end
				end
			end
			if me and state.pres and type(state.pres.ally) == "table" then
				for n in pairs(state.pres.ally) do
					if n ~= me then
						want[n .. "|ally"] = { n = n, sig = "a", col = ALLY, w = 0.5, lift = 0.55 }
					end
				end
			end
			for k, b in pairs(built) do
				if not want[k] or want[k].sig ~= b.sig then
					b.folder:Destroy()
					built[k] = nil
				end
			end
			for k, x in pairs(want) do
				if not built[k] and Borders[x.n] then
					built[k] = { sig = x.sig, folder = outline(x.n, x.col, x.w, x.lift) }
				end
			end
			-- oil rigs
			local seen = {}
			for _, r in ipairs(state.rigs or {}) do
				if r.id and r.lat and r.lon then
					seen[r.id] = true
					if not rigGui[r.id] then
						local part = make("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 1, Size = Vector3.one * 0.2, CFrame = CFrame.new(C + unit(r.lon, r.lat) * (R + 1)) }, root)
						local bb = make("BillboardGui", { Size = UDim2.fromOffset(22, 22), LightInfluence = 0, AlwaysOnTop = false, ResetOnSpawn = false, Adornee = part }, gui)
						local dot = make("TextLabel", { BackgroundColor3 = Color3.fromRGB(17, 17, 17), BackgroundTransparency = 0.15, Text = "🛢", TextSize = 12, Font = SANS, TextColor3 = Color3.new(1, 1, 1), Size = UDim2.fromScale(1, 1) }, bb)
						corner(dot, 999)
						make("UIStroke", { Color = Color3.fromRGB(245, 158, 11), Thickness = 1.8, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, dot)
						rigGui[r.id] = { part = part, bb = bb }
					end
				end
			end
			for id, g in pairs(rigGui) do
				if not seen[id] then
					g.part:Destroy()
					g.bb:Destroy()
					rigGui[id] = nil
				else
					g.bb.Enabled = planet.Parent ~= nil and not Interior.Active()
				end
			end
		end
		task.wait(1)
	end
end)
RunService.RenderStepped:Connect(function()
	if dragging and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		local m = UIS:GetMouseLocation()
		if lastMouse then
			local d = m - lastMouse
			if d.Magnitude > 0 then
				dragMoved += d.Magnitude
				if street then
					panStreet(d)
				else
					local k = 0.005 * (dist / (Config.GlobeRadius * 2.6))
					yaw -= d.X * k
					pitch = math.clamp(pitch + d.Y * k, -1.4, 1.4)
				end
			end
		end
		lastMouse = m
	else
		lastMouse = nil
	end
end)
UIS.InputChanged:Connect(function(input)
	local t = input.UserInputType
	if dragging and t == Enum.UserInputType.Touch then
		dragMoved += input.Delta.Magnitude
		if street then
			panStreet(Vector2.new(input.Delta.X, input.Delta.Y))
			return
		end
		local k = 0.005 * (dist / (Config.GlobeRadius * 2.6))
		yaw -= input.Delta.X * k
		pitch = math.clamp(pitch + input.Delta.Y * k, -1.4, 1.4)
	elseif t == Enum.UserInputType.MouseWheel and not overUi(UIS:GetMouseLocation() - Vector2.new(0, 0)) then
		zoomBy(input.Position.Z > 0 and 1.12 or 1 / 1.12)
	end
end)
UIS.TouchPinch:Connect(function(_, scale, _, st)
	if st == Enum.UserInputState.Change then
		zoomBy(scale)
	end
end)

render()

-- Test hook: setting the local player's attribute "OpenApp" opens that phone app (used for Studio checks; UI only).
game:GetService("Players").LocalPlayer:GetAttributeChangedSignal("OpenApp"):Connect(function()
	local k = game:GetService("Players").LocalPlayer:GetAttribute("OpenApp")
	-- dev test kit (Studio checks): "desk:<tab>" opens a Desk dashboard tab, "galaxy" the 3D galaxy map, "mars" the Mars globe
	if type(k) == "string" and k:sub(1, 5) == "desk:" then
		openBizDash(k)
		return
	elseif type(k) == "string" and k:sub(1, 5) == "city:" then -- "city:<index>:<tab>" opens a city sheet tab
		local ci, tb = k:match("^city:(%d+):?(%a*)")
		if ci and Data.Cities[tonumber(ci)] then
			selectedCity, sheetMode, cityTab = tonumber(ci), "city", tb ~= "" and tb or "Land"
			sheet.Visible = true
			render()
			if tb == "Dash" then
				local PD = require(Shared:WaitForChild("ProdDash"))
				cityTab = "Land"
				render()
				if PD.lastKit then
					PD.Open(PD.lastKit, tonumber(ci))
				end
			end
		end
		return
	elseif k == "galaxy" then
		pcall(function() require(Shared:WaitForChild("GalaxyMap")).Open({ state = state, act = act, money = money, T = T, repaint = render }) end)
		return
	elseif k == "mars" then
		pcall(function() require(Shared:WaitForChild("MarsGlobe")).Open({ get = function() return state end, act = act, money = money }) end)
		return
	end
	if type(k) == "string" and APP_BY_KEY[k] then
		desk.Visible = false
		phone.Visible = true
		phoneApp = k
		render()
	end
end)
task.spawn(function() -- shared strike feed + government announcements (Shared/Pulse.lua, web sfShow / gaShow)
	require(Shared:WaitForChild("Pulse")).Client({ toast = showToast, state = function() return state end, seen = function(id) Action:InvokeServer("more", "cmn", "gaseen", id) end }) -- persisted gaSeen
	require(Shared:WaitForChild("Commons")).Client({ toast = showToast, state = function() return state end }) -- launch warnings, shared terraforming
	pcall(function() require(Shared:WaitForChild("GlobeFx")).Client({ state = function() return state end, Data = Data, Config = Config, GX = require(Shared:WaitForChild("WorldExtras")), Deep = require(Shared:WaitForChild("Deep")) }) end) -- storms, strike flights, war marks, rain, bunker pill
	pcall(function() require(Shared:WaitForChild("GovMove")).Client({ state = function() return state end, Config = Config, toast = showToast, act = function(...) return Action:InvokeServer("more", "gmv", ...) end, bunk = function() Action:InvokeServer("more", "deep", "benter") end }) end) -- evac alert, shared motorcades, routes, tension lines
end)

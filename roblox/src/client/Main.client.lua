-- Meridia client: the phone UI and the planet camera.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local Shared = RS:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))
local Remotes = RS:WaitForChild("Remotes")
local Action = Remotes:WaitForChild("Action")

local state = { cash = 0, stock = {}, biz = {}, autoSell = {} }
local isDev = false
local selectedCity = 1
local tab = "City"

-- Formatting ----------------------------------------------------------------------
local function money(n)
	n = math.floor(n or 0)
	local neg = n < 0
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (neg and "-$" or "$") .. s
end
local function qty(n)
	if n >= 100 then
		return tostring(math.floor(n))
	end
	return string.format("%.1f", n)
end

-- UI building blocks -------------------------------------------------------------
local INK = Color3.fromRGB(235, 238, 245)
local MUTED = Color3.fromRGB(150, 158, 175)
local BG = Color3.fromRGB(18, 22, 30)
local CARD = Color3.fromRGB(30, 36, 48)
local ACCENT = Color3.fromRGB(255, 196, 60)
local GOOD = Color3.fromRGB(74, 222, 128)

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function corner(o, r)
	make("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o)
	return o
end
local function label(parent, text, size, color, bold)
	return make("TextLabel", {
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size or 14,
		TextColor3 = color or INK,
		Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
	}, parent)
end
local function button(parent, text, color, onClick)
	local b = make("TextButton", {
		Text = text,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.new(0.08, 0.08, 0.1),
		BackgroundColor3 = color or ACCENT,
		AutoButtonColor = true,
		Size = UDim2.new(0, 0, 0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
	}, parent)
	make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, b)
	corner(b, 6)
	b.Activated:Connect(onClick)
	return b
end

-- Our phone shows cash and net worth, so hide Roblox's player list that would cover it.
pcall(function()
	game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end)

local gui = make("ScreenGui", { Name = "MeridiaPhone", ResetOnSpawn = false, IgnoreGuiInset = false }, player:WaitForChild("PlayerGui"))

-- Top bar: cash and planet toggle
local top = corner(make("Frame", {
	BackgroundColor3 = BG,
	BackgroundTransparency = 0.1,
	Size = UDim2.new(0, 360, 0, 44),
	Position = UDim2.new(0, 12, 0, 64),
}, gui), 10)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10) }, top)
make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, top)
local cashLabel = label(top, "$0", 20, GOOD, true)
cashLabel.Size = UDim2.new(0, 170, 0, 24)
cashLabel.AutomaticSize = Enum.AutomaticSize.None
local planetBtn

-- Toasts
local toast = make("TextLabel", {
	BackgroundColor3 = BG,
	TextColor3 = INK,
	Font = Enum.Font.GothamMedium,
	TextSize = 14,
	Size = UDim2.new(0, 420, 0, 36),
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -20),
	Visible = false,
	Text = "",
}, gui)
corner(toast, 8)
local toastId = 0
local function showToast(text)
	toastId += 1
	local my = toastId
	toast.Text = text
	toast.Visible = true
	task.delay(3, function()
		if toastId == my then
			toast.Visible = false
		end
	end)
end
Remotes:WaitForChild("Notice").OnClientEvent:Connect(showToast)

local function act(kind, ...)
	local ok, msg = Action:InvokeServer(kind, ...)
	if msg then
		showToast(msg)
	end
	return ok
end

-- Phone
local phone = corner(make("Frame", {
	Name = "Phone",
	BackgroundColor3 = BG,
	Size = UDim2.new(0, 380, 1, -80),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 12),
}, gui), 16)
make("UIStroke", { Color = Color3.fromRGB(60, 68, 86), Thickness = 2 }, phone)
local tabs = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 0, 8) }, phone)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, tabs)
local body = make("ScrollingFrame", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, -16, 1, -54),
	Position = UDim2.new(0, 8, 0, 48),
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 4,
	BorderSizePixel = 0,
}, phone)

local render -- forward

local function row(parent)
	local f = corner(make("Frame", {
		BackgroundColor3 = CARD,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, parent), 8)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, f)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, f)
	return f
end
local function buttons(parent)
	local f = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 99 }, parent)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, f)
	return f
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

-- Optional 3D item models: put Models named by good key (e.g. "cattle") in ReplicatedStorage.ItemModels.
local itemModels = RS:FindFirstChild("ItemModels")
local function itemPreview(parent, good)
	local src = itemModels and itemModels:FindFirstChild(good)
	if not src then
		return
	end
	local vp = make("ViewportFrame", { Size = UDim2.new(0, 56, 0, 56), BackgroundTransparency = 1, LayoutOrder = -1 }, parent)
	local m = src:Clone()
	m.Parent = vp
	local cf, size = (m:IsA("Model") and m:GetBoundingBox()) or m.CFrame, (m:IsA("Model") and select(2, m:GetBoundingBox())) or m.Size
	local cam = make("Camera", { FieldOfView = 40 }, vp)
	vp.CurrentCamera = cam
	cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(1, 0.7, 1).Unit * size.Magnitude * 1.4, cf.Position)
end

-- Pages ------------------------------------------------------------------------------
local pages = {}

function pages.City()
	local c = Data.Cities[selectedCity]
	local head = row(body)
	label(head, c.name .. ", " .. c.country, 18, ACCENT, true)
	local dep = #c.deposits > 0 and ("Deposits: " .. table.concat(c.deposits, ", ")) or "No special deposits (mines run at half speed here)"
	label(head, ("City size %d · %s"):format(c.size, dep), 12, MUTED)
	label(head, "Tap a gold dot on the planet, or pick a city below.", 12, MUTED)
	local mine = 0
	for _, b in ipairs(state.biz) do
		if b.city == selectedCity then
			mine += 1
		end
	end
	label(head, ("You own %d businesses here."):format(mine), 13)
	local bb = buttons(head)
	button(bb, "Build here", ACCENT, function()
		tab = "Build"
		render()
	end)
	local list = row(body)
	label(list, "All cities", 14, INK, true)
	local sorted = {}
	for i, cc in ipairs(Data.Cities) do
		table.insert(sorted, { i = i, c = cc })
	end
	table.sort(sorted, function(a, b)
		return a.c.name < b.c.name
	end)
	for _, e in ipairs(sorted) do
		local b = make("TextButton", {
			Text = e.c.name .. " · " .. e.c.country,
			TextXAlignment = Enum.TextXAlignment.Left,
			Font = Enum.Font.Gotham,
			TextSize = 13,
			TextColor3 = e.i == selectedCity and ACCENT or INK,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 22),
		}, list)
		b.Activated:Connect(function()
			selectedCity = e.i
			render()
		end)
	end
end

local CATS = { "Farm", "Ranch", "Mine", "Factory" }
local buildCat = "Farm"
function pages.Build()
	local c = Data.Cities[selectedCity]
	local head = row(body)
	label(head, "Build in " .. c.name, 16, ACCENT, true)
	local bb = buttons(head)
	for _, cat in ipairs(CATS) do
		button(bb, cat, cat == buildCat and ACCENT or Color3.fromRGB(90, 98, 115), function()
			buildCat = cat
			render()
		end)
	end
	for _, op in ipairs(Data.Ops) do
		if op.cat == buildCat then
			local r = row(body)
			label(r, op.name, 14, INK, true)
			label(r, recipe(op), 12, MUTED)
			local rate = Economy.OutputRate(op, c)
			label(r, ("Cost %s · upkeep %s a day%s"):format(
				money(Economy.BuildCost(op, c)),
				money(Economy.Upkeep(op, c)),
				rate < 1 and " · no deposit here, half output" or ""
			), 12, rate < 1 and Color3.fromRGB(250, 160, 90) or MUTED)
			local b = buttons(r)
			local btn = button(b, "Build", ACCENT, function()
				act("build", op.key, selectedCity)
			end)
			if state.cash < Economy.BuildCost(op, c) then
				btn.BackgroundColor3 = Color3.fromRGB(80, 84, 94)
			end
		end
	end
end

function pages.Mine()
	if #state.biz == 0 then
		label(row(body), "You don't own any businesses yet. Pick a city and build one.", 14)
		return
	end
	local total = 0
	for _, b in ipairs(state.biz) do
		total += Economy.Upkeep(Economy.OpByKey[b.op], Data.Cities[b.city]) * (b.level or 1)
	end
	label(row(body), ("%d businesses · upkeep %s a day"):format(#state.biz, money(total)), 14, INK, true)
	for _, b in ipairs(state.biz) do
		local op = Economy.OpByKey[b.op]
		local c = Data.Cities[b.city]
		if op and c then
			local r = row(body)
			label(r, ("%s · Lv %d"):format(op.name, b.level or 1), 14, INK, true)
			label(r, c.name .. " · " .. recipe(op) .. " per level", 12, MUTED)
			local bb = buttons(r)
			button(bb, "Upgrade " .. money(Economy.UpgradeCost(b)), ACCENT, function()
				act("upgrade", b.id)
			end)
			button(bb, "Sell", Color3.fromRGB(240, 120, 110), function()
				act("demolish", b.id)
			end)
			button(bb, "Go to city", Color3.fromRGB(140, 170, 255), function()
				selectedCity = b.city
				tab = "City"
				render()
			end)
		end
	end
end

local marketMode = "Stock"
function pages.Market()
	local head = row(body)
	local bb = buttons(head)
	for _, m in ipairs({ "Stock", "Buy" }) do
		button(bb, m == "Stock" and "My stock" or "Buy inputs", m == marketMode and ACCENT or Color3.fromRGB(90, 98, 115), function()
			marketMode = m
			render()
		end)
	end
	if marketMode == "Stock" then
		local keys = {}
		for g, n in pairs(state.stock) do
			if n >= 0.01 and Data.Goods[g] then
				table.insert(keys, g)
			end
		end
		table.sort(keys, function(a, b)
			return Data.Goods[a].name < Data.Goods[b].name
		end)
		if #keys == 0 then
			label(head, "Your warehouse is empty. Businesses fill it every game day.", 13, MUTED)
		end
		for _, g in ipairs(keys) do
			local n = state.stock[g]
			local r = row(body)
			itemPreview(r, g)
			label(r, ("%s · %s"):format(Data.Goods[g].name, qty(n)), 14, INK, true)
			label(r, ("Sells for %s each · %s total"):format(money(Economy.SellPrice(g)), money(Economy.SellPrice(g) * n)), 12, MUTED)
			local b = buttons(r)
			button(b, "Sell all", GOOD, function()
				act("sell", g, n)
			end)
			local on = state.autoSell[g]
			button(b, on and "Auto-sell: on" or "Auto-sell: off", on and GOOD or Color3.fromRGB(90, 98, 115), function()
				act("autosell", g, not on)
			end)
		end
	else
		label(head, "Buy inputs for your factories at market price plus 15%.", 12, MUTED)
		local keys = {}
		for g in pairs(Data.Goods) do
			table.insert(keys, g)
		end
		table.sort(keys, function(a, b)
			return Data.Goods[a].name < Data.Goods[b].name
		end)
		for _, g in ipairs(keys) do
			local r = row(body)
			label(r, ("%s · %s each"):format(Data.Goods[g].name, money(Economy.BuyPrice(g))), 13, INK, true)
			local b = buttons(r)
			for _, n in ipairs({ 1, 10, 100 }) do
				button(b, "Buy " .. n, ACCENT, function()
					act("buy", g, n)
				end)
			end
		end
	end
end

function pages.Import()
	local r = row(body)
	label(r, "Import your web save", 16, ACCENT, true)
	label(r, "In the web game open the Dev tab, press Copy save for Roblox, then paste the code here. This replaces your Roblox save.", 12, MUTED)
	local box = corner(make("TextBox", {
		Text = "",
		PlaceholderText = "MRB1:…",
		ClearTextOnFocus = false,
		TextColor3 = INK,
		BackgroundColor3 = BG,
		Font = Enum.Font.Code,
		TextSize = 12,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 80),
		LayoutOrder = 50,
	}, r), 6)
	button(buttons(r), "Import", ACCENT, function()
		act("import", box.Text)
	end)
end

local TAB_NAMES = { "City", "Build", "Mine", "Market" }
render = function()
	cashLabel.Text = money(state.cash)
	for _, ch in ipairs(tabs:GetChildren()) do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
	local names = table.clone(TAB_NAMES)
	if isDev then
		table.insert(names, "Import")
	end
	for _, n in ipairs(names) do
		button(tabs, n == "Mine" and "My biz" or n, n == tab and ACCENT or Color3.fromRGB(70, 78, 95), function()
			tab = n
			render()
		end)
	end
	local y = body.CanvasPosition
	for _, ch in ipairs(body:GetChildren()) do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end
	if not body:FindFirstChildOfClass("UIListLayout") then
		make("UIListLayout", { Padding = UDim.new(0, 6) }, body)
	end
	pages[tab]()
	body.CanvasPosition = y
end

-- Don't rebuild the page while the player types in a box.
Remotes:WaitForChild("State").OnClientEvent:Connect(function(s, dev)
	state = s
	isDev = dev
	if UIS:GetFocusedTextBox() then
		cashLabel.Text = money(state.cash)
		return
	end
	render()
end)

-- Planet view ------------------------------------------------------------------------------
local camera = workspace.CurrentCamera
local planet = workspace:WaitForChild("Planet")
local cityParts = planet:WaitForChild("Cities")
local planetOn = false
local yaw, pitch, dist = math.rad(75), math.rad(25), Config.GlobeRadius * 2.6
local dragging = false

local function cityDir(i)
	local c = Data.Cities[i]
	local la, lo = math.rad(c.lat), math.rad(c.lon)
	return la, lo
end

local function focusCity(i)
	local la, lo = cityDir(i)
	local goal = { yaw = lo, pitch = la }
	local start = { yaw = yaw, pitch = pitch }
	local t0 = os.clock()
	task.spawn(function()
		while os.clock() - t0 < 0.5 do
			local a = TweenService:GetValue((os.clock() - t0) / 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			yaw = start.yaw + (goal.yaw - start.yaw) * a
			pitch = start.pitch + (goal.pitch - start.pitch) * a
			task.wait()
		end
	end)
end

local function setPlanet(on)
	planetOn = on
	planetBtn.Text = on and "Leave planet view" or "Planet view"
	camera.CameraType = on and Enum.CameraType.Scriptable or Enum.CameraType.Custom
end
planetBtn = button(top, "Planet view", Color3.fromRGB(140, 170, 255), function()
	setPlanet(not planetOn)
end)

RunService.RenderStepped:Connect(function()
	if not planetOn then
		return
	end
	local center = Config.GlobeCenter
	local dir = Vector3.new(math.cos(pitch) * math.sin(yaw), math.sin(pitch), math.cos(pitch) * math.cos(yaw))
	camera.CFrame = CFrame.lookAt(center + dir * dist, center)
	for _, p in ipairs(cityParts:GetChildren()) do
		local sel = tonumber(p.Name) == selectedCity
		p.Color = sel and Color3.fromRGB(80, 255, 140) or Color3.fromRGB(255, 196, 60)
	end
end)

UIS.InputBegan:Connect(function(input, processed)
	if processed or not planetOn then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		local pos = input.Position
		local ray = camera:ViewportPointToRay(pos.X, pos.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { cityParts }
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
		if hit and hit.Instance:GetAttribute("CityIndex") then
			selectedCity = hit.Instance:GetAttribute("CityIndex")
			tab = "City"
			render()
			showToast(Data.Cities[selectedCity].name)
		end
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)
UIS.InputChanged:Connect(function(input, processed)
	if not planetOn then
		return
	end
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		yaw -= input.Delta.X * 0.006
		pitch = math.clamp(pitch + input.Delta.Y * 0.006, -1.4, 1.4)
	elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
		dist = math.clamp(dist - input.Position.Z * 8, Config.GlobeRadius * 1.25, Config.GlobeRadius * 5)
	end
end)
UIS.TouchPinch:Connect(function(_, scale, _, st, processed)
	if planetOn and not processed and st == Enum.UserInputState.Change then
		dist = math.clamp(dist / scale, Config.GlobeRadius * 1.25, Config.GlobeRadius * 5)
	end
end)

-- Clicking a city in the list spins the planet to it.
local lastCity = selectedCity
RunService.Heartbeat:Connect(function()
	if selectedCity ~= lastCity then
		lastCity = selectedCity
		if planetOn then
			focusCity(selectedCity)
		end
	end
end)

render()
task.defer(function()
	setPlanet(true)
	focusCity(selectedCity)
end)

-- Manager's office in the Logistics Center (web parts/logistics.js: OFI, OF, ofItem, offBuild, offNear, ofsPanel, ofAct).
-- Furniture is bought at the office shop kiosk, kept in storage, placed in the office, turned, moved, put back or sold.
-- A placed computer opens the office computer. State per center: s.lc[ci].of = { own = {id = count}, pl = { {i, x, z, r} } },
-- x/z relative to the office centre (web units).
-- Difference from the web: "Place here" puts the item where you stand (the web carries a ghost and places with E).
local OS = {}
local SC = 3.5
local FY = 4.8
-- level 1 hall (the exported room): HW 17.5, zEnd 24
OS.B = { x0 = 7.6, x1 = 17.05, z0 = 3.2, z1 = 11.8, cx = 12.325, cz = 7.5 }
OS.CATS = { "Desks", "Computers", "Chairs", "Decorations" }
OS.ORDER = { "desk", "deskg", "deskx", "lap", "pc", "pc3", "chair", "chairx", "sofa", "plant", "lamp", "rug", "shelf", "paint", "globe", "neon", "trophy", "fish" }
OS.I = {
	desk = { n = "Basic desk", e = "🪵", p = 2500, c = "Desks", d = "Simple wooden desk." },
	deskg = { n = "Glass desk", e = "🔷", p = 12000, c = "Desks", d = "Modern glass top on steel legs." },
	deskx = { n = "Executive desk", e = "🏛", p = 25000, c = "Desks", d = "Big walnut desk for the boss." },
	lap = { n = "Laptop", e = "💻", p = 1500, c = "Computers", d = "Opens the office computer apps. Put it on a desk." },
	pc = { n = "Desktop PC", e = "🖥", p = 4000, c = "Computers", d = "Tower and monitor. Opens the office computer apps." },
	pc3 = { n = "Triple-screen workstation", e = "🖥", p = 18000, c = "Computers", d = "Three screens. Opens the office computer apps." },
	chair = { n = "Office chair", e = "🪑", p = 800, c = "Chairs", d = "Swivel chair." },
	chairx = { n = "Leather boss chair", e = "💺", p = 6000, c = "Chairs", d = "High-back leather chair." },
	sofa = { n = "Sofa", e = "🛋", p = 9000, c = "Chairs", d = "Three-seat sofa for visitors." },
	plant = { n = "Potted plant", e = "🪴", p = 300, c = "Decorations", d = "A bit of green." },
	lamp = { n = "Floor lamp", e = "💡", p = 600, c = "Decorations", d = "Warm light." },
	rug = { n = "Rug", e = "🟥", p = 1200, c = "Decorations", d = "Soft rug." },
	shelf = { n = "Bookshelf", e = "📚", p = 3500, c = "Decorations", d = "Full of books." },
	paint = { n = "Painting", e = "🖼", p = 5000, c = "Decorations", d = "Framed art on a stand." },
	globe = { n = "Globe", e = "🌍", p = 7500, c = "Decorations", d = "Antique world globe." },
	neon = { n = "Neon sign", e = "✨", p = 15000, c = "Decorations", d = "Glowing sign." },
	trophy = { n = "Gold trophy", e = "🏆", p = 40000, c = "Decorations", d = "For the tycoon who has everything." },
	fish = { n = "Aquarium", e = "🐠", p = 60000, c = "Decorations", d = "Big tropical fish tank." },
}
OS.PCS = { lap = true, pc = true, pc3 = true }
OS.DESKS = { desk = true, deskg = true, deskx = true }

-- shapes: { w, h, d, colour, x, y(base), z, opts } with opts.t transparency, opts.n neon, opts.ball, opts.ry yaw
local SHAPES = {
	desk = { { 1.4, 0.05, 0.7, "9a6b3f", 0, 0.73, 0 }, { 0.05, 0.73, 0.05, "5b3a1e", -0.65, 0, -0.3 }, { 0.05, 0.73, 0.05, "5b3a1e", 0.65, 0, -0.3 }, { 0.05, 0.73, 0.05, "5b3a1e", -0.65, 0, 0.3 }, { 0.05, 0.73, 0.05, "5b3a1e", 0.65, 0, 0.3 } },
	deskg = { { 1.5, 0.03, 0.75, "bae6fd", 0, 0.74, 0, { t = 0.5 } }, { 0.05, 0.74, 0.7, "94a3b8", -0.7, 0, 0 }, { 0.05, 0.74, 0.7, "94a3b8", 0.7, 0, 0 } },
	deskx = { { 2, 0.08, 0.9, "5b3a1e", 0, 0.7, 0 }, { 0.5, 0.7, 0.85, "4a2f17", -0.72, 0, 0 }, { 0.5, 0.7, 0.85, "4a2f17", 0.72, 0, 0 }, { 0.9, 0.5, 0.05, "4a2f17", 0, 0.2, 0.42 } },
	lap = { { 0.36, 0.02, 0.25, "334155", 0, 0, 0 }, { 0.36, 0.24, 0.015, "1d4ed8", 0, 0.02, -0.12, { n = true } } },
	pc = { { 0.18, 0.42, 0.4, "111827", 0.45, 0, 0 }, { 0.06, 0.18, 0.06, "111827", 0, 0, 0 }, { 0.55, 0.34, 0.04, "0e7490", 0, 0.18, 0, { n = true } }, { 0.4, 0.02, 0.14, "1f2937", 0, 0, 0.2 } },
	pc3 = { { 0.5, 0.32, 0.04, "15803d", -0.5, 0.2, -0.08, { n = true, ry = 0.35 } }, { 0.5, 0.32, 0.04, "15803d", 0, 0.2, 0, { n = true } }, { 0.5, 0.32, 0.04, "15803d", 0.5, 0.2, -0.08, { n = true, ry = -0.35 } }, { 0.06, 0.2, 0.06, "111827", 0, 0, 0 }, { 0.45, 0.02, 0.15, "1f2937", 0, 0, 0.2 } },
	chair = { { 0.5, 0.05, 0.5, "111827", 0, 0.05, 0 }, { 0.05, 0.4, 0.05, "6b7280", 0, 0.05, 0 }, { 0.5, 0.1, 0.5, "1f2937", 0, 0.45, 0 }, { 0.5, 0.5, 0.08, "1f2937", 0, 0.55, 0.24 } },
	chairx = { { 0.5, 0.05, 0.5, "111827", 0, 0.05, 0 }, { 0.05, 0.4, 0.05, "6b7280", 0, 0.05, 0 }, { 0.5, 0.1, 0.5, "3f1d0b", 0, 0.45, 0 }, { 0.5, 0.85, 0.08, "3f1d0b", 0, 0.55, 0.24 } },
	sofa = { { 2, 0.4, 0.85, "1e3a8a", 0, 0, 0 }, { 2, 0.5, 0.2, "1e3a8a", 0, 0.4, 0.33 }, { 0.15, 0.6, 0.85, "1e40af", -0.95, 0, 0 }, { 0.15, 0.6, 0.85, "1e40af", 0.95, 0, 0 } },
	plant = { { 0.36, 0.35, 0.36, "b45309", 0, 0, 0 }, { 0.12, 0.6, 0.04, "15803d", 0.08, 0.3, 0.02, { ry = 0.5 } }, { 0.12, 0.6, 0.04, "15803d", -0.06, 0.3, 0.06, { ry = 1.6 } }, { 0.12, 0.6, 0.04, "15803d", 0, 0.3, -0.08, { ry = 2.8 } } },
	lamp = { { 0.36, 0.03, 0.36, "111827", 0, 0, 0 }, { 0.03, 1.5, 0.03, "111827", 0, 0, 0 }, { 0.36, 0.25, 0.36, "fde68a", 0, 1.45, 0, { n = true } } },
	rug = { { 2.4, 0.015, 1.6, "991b1b", 0, 0, 0 } },
	shelf = { { 1.1, 1.9, 0.35, "6b4423", 0, 0, 0 }, { 0.95, 0.32, 0.25, "b91c1c", 0, 0.12, 0.06 }, { 0.95, 0.32, 0.25, "1d4ed8", 0, 0.57, 0.06 }, { 0.95, 0.32, 0.25, "15803d", 0, 1.02, 0.06 }, { 0.95, 0.32, 0.25, "ca8a04", 0, 1.47, 0.06 } },
	paint = { { 0.05, 1, 0.05, "5b3a1e", -0.35, 0, 0 }, { 0.05, 1, 0.05, "5b3a1e", 0.35, 0, 0 }, { 1, 0.75, 0.05, "ca8a04", 0, 1, 0 }, { 0.9, 0.65, 0.06, "0e7490", 0, 1.05, 0 }, { 0.5, 0.25, 0.065, "f97316", 0.1, 1.2, 0 } },
	globe = { { 0.05, 0.8, 0.05, "5b3a1e", 0, 0, 0 }, { 0.6, 0.6, 0.6, "1d4ed8", 0, 0.8, 0, { ball = true } } },
	neon = { { 0.05, 1.2, 0.05, "111827", 0, 0, 0 }, { 1.2, 0.4, 0.06, "ec4899", 0, 1.2, 0, { n = true } } },
	trophy = { { 0.4, 0.9, 0.4, "111827", 0, 0, 0 }, { 0.16, 0.27, 0.16, "facc15", 0, 0.9, 0 }, { 0.36, 0.3, 0.36, "facc15", 0, 1.17, 0 } },
	fish = { { 1.6, 0.7, 0.5, "111827", 0, 0, 0 }, { 1.6, 0.7, 0.5, "38bdf8", 0, 0.7, 0, { t = 0.45 } }, { 0.1, 0.05, 0.03, "f97316", -0.5, 0.9, 0.05, { n = true } }, { 0.1, 0.05, 0.03, "facc15", -0.18, 1.1, 0.05, { n = true } }, { 0.1, 0.05, 0.03, "f97316", 0.14, 0.9, 0.05, { n = true } }, { 0.1, 0.05, 0.03, "facc15", 0.46, 1.1, 0.05, { n = true } } },
}

function OS.Get(L)
	if type(L.of) ~= "table" then
		L.of = {}
	end
	local O = L.of
	if type(O.own) ~= "table" then
		O.own = {}
	end
	if type(O.pl) ~= "table" then
		O.pl = {}
	end
	return O
end
function OS.Clamp(x, z)
	local b = OS.B
	return math.clamp(x, b.x0 + 0.6, b.x1 - 0.6) - b.cx, math.clamp(z, b.z0 + 0.6, b.z1 - 0.6) - b.cz
end

-- server: L = s.lc[ci]; x/z are absolute web coordinates of where the player stands
function OS.Act(s, L, act, k, x, z)
	local O = OS.Get(L)
	if act == "buy" then
		local it = OS.I[k]
		if not it then
			return false, "Unknown item"
		end
		if s.cash < it.p then
			return false, "Not enough cash"
		end
		s.cash -= it.p
		O.own[k] = (O.own[k] or 0) + 1
		return true, it.n .. " bought. It's in your storage"
	elseif act == "put" then
		if not (OS.I[k] and (O.own[k] or 0) > 0) then
			return false, "Not in storage"
		end
		if #O.pl >= 60 then
			return false, "The office is full"
		end
		if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then
			return false, "Stand in the office first"
		end
		local px, pz = OS.Clamp(x, z)
		O.own[k] -= 1
		if O.own[k] <= 0 then
			O.own[k] = nil
		end
		table.insert(O.pl, { i = k, x = px, z = pz, r = 0 })
		return true, OS.I[k].n .. " placed"
	elseif act == "sell" then
		if not (OS.I[k] and (O.own[k] or 0) > 0) then
			return false, "Not in storage"
		end
		O.own[k] -= 1
		if O.own[k] <= 0 then
			O.own[k] = nil
		end
		s.cash += math.floor(OS.I[k].p / 2 + 0.5)
		return true, OS.I[k].n .. " sold"
	end
	-- actions on a placed item (k = index)
	local p = type(k) == "number" and O.pl[k]
	if not p then
		return false, "Item not found"
	end
	if act == "rot" then
		p.r = ((p.r or 0) + 1) % 4
		return true
	elseif act == "mov" then
		if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then
			return false, "Stand in the office first"
		end
		p.x, p.z = OS.Clamp(x, z)
		return true
	elseif act == "pick" then
		table.remove(O.pl, k)
		O.own[p.i] = (O.own[p.i] or 0) + 1
		return true, OS.I[p.i].n .. " put back in storage"
	elseif act == "sellp" then
		table.remove(O.pl, k)
		s.cash += math.floor(OS.I[p.i].p / 2 + 0.5)
		return true, OS.I[p.i].n .. " sold"
	end
	return false, "Unknown action"
end

-- client ---------------------------------------------------------------------------------------------
local function prompt(parent, cf, label, fn)
	local a = Instance.new("Part")
	a.Name = "Use"
	a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch, a.Transparency = true, false, false, false, 1
	a.Size = Vector3.new(1, 1, 1)
	a.CFrame = cf
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText, pp.ObjectText = "Use", label
	pp.KeyboardKeyCode = Enum.KeyCode.E
	pp.HoldDuration, pp.RequiresLineOfSight, pp.MaxActivationDistance = 0, false, 8
	pp.Parent = a
	pp.Triggered:Connect(fn)
	a.Parent = parent
	return a
end

-- (re)build the placed furniture
function OS.Render(model, origin, O, onPC)
	local old = model:FindFirstChild("Office")
	if old then
		old:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = "Office"
	local b = OS.B
	for _, p in ipairs(O and O.pl or {}) do
		local sh = SHAPES[p.i]
		if sh then
			local y = FY
			if OS.PCS[p.i] then
				for _, q in ipairs(O.pl) do
					if OS.DESKS[q.i] and math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2) < 0.95 then
						y += p.i == "lap" and 0.78 or 0.76
						break
					end
				end
			end
			local base = CFrame.new(origin + Vector3.new((b.cx + p.x) * SC, y * SC + (p.i == "rug" and 0.05 or 0), (b.cz + p.z) * SC)) * CFrame.Angles(0, (p.r or 0) * math.pi / 2, 0)
			for _, q in ipairs(sh) do
				local o = q[8] or {}
				local part = Instance.new("Part")
				part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = true, false, false, false, false
				part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
				part.Material = o.n and Enum.Material.Neon or Enum.Material.SmoothPlastic
				part.Color = Color3.fromHex(q[4])
				part.Transparency = o.t or 0
				if o.ball then
					part.Shape = Enum.PartType.Ball
				end
				part.Size = Vector3.new(q[1] * SC, q[2] * SC, q[3] * SC)
				part.CFrame = base * CFrame.new(q[5] * SC, (q[6] + q[2] / 2) * SC, q[7] * SC) * CFrame.Angles(0, o.ry or 0, 0)
				part.Parent = f
			end
			if OS.PCS[p.i] and onPC then
				prompt(f, base * CFrame.new(0, 1.5, 0), "🖥 Use the office computer", onPC)
			end
		end
	end
	f.Parent = model
end

local function mk(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function label(parent, str, size, color, bold, order)
	return mk("TextLabel", { BackgroundTransparency = 1, Text = str, TextSize = size, TextColor3 = color, Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, RichText = true, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0 }, parent)
end
local function btn(parent, str, color, fn, order)
	local b = mk("TextButton", { Text = str, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(color), AutoButtonColor = true, Size = UDim2.new(0, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = order or 0 }, parent)
	mk("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, b)
	b.Activated:Connect(fn)
	return b
end

-- ctx: gui (ScreenGui), model, origin, get() -> s.lc[ci] or nil, cash() -> number, money(n) -> string,
--      act(action, k, x, z) -> ok, pos() -> web x, z of the player, openPC()
function OS.Mount(ctx)
	local tab = "buy"
	local panel
	local function redraw3d()
		local L = ctx.get()
		OS.Render(ctx.model, ctx.origin, L and OS.Get(L), ctx.openPC)
	end
	local paint
	local function run(a, k)
		local x, z = ctx.pos()
		ctx.act(a, k, x, z)
		task.wait(0.15)
		if ctx.model.Parent then
			redraw3d()
			if panel then
				paint()
			end
		end
	end
	local function close()
		if panel then
			panel:Destroy()
			panel = nil
		end
	end
	paint = function()
		local L = ctx.get()
		if not (panel and L) then
			return
		end
		local O = OS.Get(L)
		local body = panel:FindFirstChild("Body")
		for _, ch in ipairs(body:GetChildren()) do
			if ch:IsA("GuiObject") then
				ch:Destroy()
			end
		end
		panel.Head.Cash.Text = "Cash " .. ctx.money(ctx.cash())
		panel.Head.Buy.BackgroundColor3 = Color3.fromHex(tab == "buy" and "7c3aed" or "334155")
		panel.Head.Mine.BackgroundColor3 = Color3.fromHex(tab == "mine" and "7c3aed" or "334155")
		local n = 0
		local function row(title, sub)
			n += 1
			local r = mk("Frame", { BackgroundColor3 = Color3.fromHex("1e293b"), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, body)
			mk("UICorner", { CornerRadius = UDim.new(0, 8) }, r)
			mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, r)
			mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, r)
			label(r, title, 14, Color3.fromHex("f1f5f9"), true, 1)
			if sub then
				label(r, sub, 12, Color3.fromHex("94a3b8"), false, 2)
			end
			local br = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }, r)
			mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, br)
			return br
		end
		local function head(str)
			n += 1
			label(body, str, 13, Color3.fromHex("cbd5e1"), true, n)
		end
		if tab == "buy" then
			for _, c in ipairs(OS.CATS) do
				head(c)
				for _, k in ipairs(OS.ORDER) do
					local v = OS.I[k]
					if v.c == c then
						local have = O.own[k] or 0
						for _, q in ipairs(O.pl) do
							if q.i == k then
								have += 1
							end
						end
						local br = row(("%s  %s  ·  %s%s"):format(v.e, v.n, ctx.money(v.p), have > 0 and ('  <font color="#4ade80">· you have ' .. have .. "</font>") or ""), v.d)
						btn(br, "Buy", ctx.cash() >= v.p and "15803d" or "475569", function()
							run("buy", k)
						end)
					end
				end
			end
		else
			head("In storage")
			local any = false
			for _, k in ipairs(OS.ORDER) do
				local c = O.own[k] or 0
				if c > 0 then
					any = true
					local v = OS.I[k]
					local br = row(("%s  %s ×%d"):format(v.e, v.n, c))
					btn(br, "Place here", "15803d", function()
						run("put", k)
					end, 1)
					btn(br, "💰 Sell " .. ctx.money(math.floor(v.p / 2 + 0.5)), "475569", function()
						run("sell", k)
					end, 2)
				end
			end
			if not any then
				n += 1
				label(body, "Nothing in storage. Buy furniture in the shop tab.", 12, Color3.fromHex("94a3b8"), false, n)
			end
			head("In the office")
			if #O.pl == 0 then
				n += 1
				label(body, "Nothing placed yet.", 12, Color3.fromHex("94a3b8"), false, n)
			end
			for i, q in ipairs(O.pl) do
				local v = OS.I[q.i]
				if v then
					local br = row(v.e .. "  " .. v.n)
					btn(br, "↻ Turn", "475569", function()
						run("rot", i)
					end, 1)
					btn(br, "Move here", "7c3aed", function()
						run("mov", i)
					end, 2)
					btn(br, "📦 Put back", "475569", function()
						run("pick", i)
					end, 3)
					btn(br, "💰 Sell " .. ctx.money(math.floor(v.p / 2 + 0.5)), "475569", function()
						run("sellp", i)
					end, 4)
				end
			end
			n += 1
			label(body, '"Place here" and "Move here" put the item where you are standing. Close this, walk to the spot, then open My furniture again. A computer placed next to a desk sits on it.', 12, Color3.fromHex("94a3b8"), false, n)
		end
	end
	local function open()
		close()
		panel = mk("Frame", { Name = "OfficeShop", BackgroundColor3 = Color3.fromHex("0f172a"), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.new(0, 400, 0.86, 0) }, ctx.gui)
		mk("UICorner", { CornerRadius = UDim.new(0, 14) }, panel)
		mk("UIStroke", { Color = Color3.fromHex("334155") }, panel)
		mk("UISizeConstraint", { MaxSize = Vector2.new(400, 640) }, panel)
		local hd = mk("Frame", { Name = "Head", BackgroundTransparency = 1, Size = UDim2.new(1, -24, 0, 70), Position = UDim2.new(0, 12, 0, 10) }, panel)
		mk("TextLabel", { BackgroundTransparency = 1, Text = "OFFICE SHOP", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Color3.fromHex("f1f5f9"), TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0.5, 0, 0, 28) }, hd)
		mk("TextLabel", { Name = "Cash", BackgroundTransparency = 1, Text = "", Font = Enum.Font.Code, TextSize = 13, TextColor3 = Color3.fromHex("4ade80"), TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0.5, -40, 0, 28), Position = UDim2.new(0.5, 0, 0, 0) }, hd)
		local x = btn(hd, "✕", "dc2626", close)
		x.AnchorPoint, x.Position = Vector2.new(1, 0), UDim2.new(1, 0, 0, 0)
		local b1 = btn(hd, "🛍 Shop", "7c3aed", function()
			tab = "buy"
			paint()
		end)
		b1.Name, b1.Position = "Buy", UDim2.new(0, 0, 0, 36)
		local b2 = btn(hd, "🪑 My furniture", "334155", function()
			tab = "mine"
			paint()
		end)
		b2.Name, b2.Position = "Mine", UDim2.new(0, 96, 0, 36)
		local body = mk("ScrollingFrame", { Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 12, 0, 88), Size = UDim2.new(1, -24, 1, -100), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 5 }, panel)
		mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, body)
		paint()
	end
	local b = OS.B
	prompt(ctx.model, CFrame.new(ctx.origin + Vector3.new((b.x1 - 1.2) * SC, (FY + 0.9) * SC, b.cz * SC)), "🛍 Office shop & my furniture", open)
	redraw3d()
	ctx.model.Destroying:Connect(close)
	return { open = open, close = close }
end

return OS

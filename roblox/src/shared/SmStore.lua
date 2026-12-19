-- Walk-in 3D supermarket and build mode (web parts/supermarket.js: build, bmToggle, palRender, ghost, bmMove, bmClick, bmKey).
-- Client only, required lazily from the city Business tab. The store floor comes from Shared/Supermarket.lua (SM_DIM, smFxR, smZones):
-- walls, front windows and door, checkout lanes (one per cashier), the yellow checkout line, the back counters of bought add-ons,
-- the office PC corner and every fixture at its saved spot with its goods. Build mode: pick a fixture, the ghost follows the mouse or tap
-- on a 0.5 m grid (green fits, red blocked, the same smFits check the server runs), click to buy there; click a fixture to pick it up and
-- click again to drop it; Turn and Sell (50% back) act on the picked fixture. The server prices, checks and stores everything
-- (Supermarket.Act fxbuy / fxmove / fxsell); this module only draws and sends requests. Low graphics: no goods blocks, labels or lights.
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Shared = script.Parent
local SM = require(Shared:WaitForChild("Supermarket"))
local Data = require(Shared:WaitForChild("GameData"))

local S = {}
S.SC = 3.5 -- studs per metre (as the presidential office)
local W = { ci = nil, model = nil, fx = nil, conns = {}, bm = nil, panel = nil, sig = "" }

local function low()
	local ok, q = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	q = ok and tonumber(q) or 0
	return q >= 1 and q <= 3
end
local KC = { shelf = "e2e8f0", fridge = "bae6fd", freezer = "f8fafc", endcap = "facc15", produce = "a16207" }
local function part(parent, size, pos, col, o)
	local p = Instance.new("Part")
	p.Anchored, p.CanTouch, p.CastShadow = true, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material = (o and o.mat) or Enum.Material.SmoothPlastic
	p.Color = Color3.fromHex(col)
	p.Size = size
	p.CFrame = pos
	p.CanCollide = not (o and o.ghost)
	p.CanQuery = (o and o.q) or false
	p.Transparency = (o and o.tr) or 0
	p.Parent = parent
	return p
end
local function label(p, txt, h)
	local bb = Instance.new("BillboardGui")
	bb.Size, bb.StudsOffset, bb.MaxDistance, bb.AlwaysOnTop = UDim2.fromOffset(150, 34), Vector3.new(0, h, 0), 45, false
	local t = Instance.new("TextLabel")
	t.Size, t.BackgroundTransparency, t.Text, t.TextScaled, t.Font = UDim2.fromScale(1, 1), 1, txt, true, Enum.Font.GothamBold
	t.TextColor3, t.TextStrokeTransparency = Color3.new(1, 1, 1), 0.3
	t.Parent = bb
	bb.Adornee, bb.Parent = p, p
end
-- world CFrame of a floor point (metres from the store centre)
local function at(origin, x, y, z, r)
	return CFrame.new(origin + Vector3.new(x * S.SC, y * S.SC, z * S.SC)) * CFrame.Angles(0, -(r or 0) * math.pi / 2, 0)
end
local function goodCol(g)
	local h = 0
	for i = 1, #g do
		h = (h * 31 + g:byte(i)) % 360
	end
	return Color3.fromHSV(h / 360, 0.65, 0.9):ToHex()
end

-- one fixture (web drawFx, simplified): body by kind, slot goods on top, a name tag; the hit box carries the fixture id
function S.DrawFx(parent, origin, f, lo)
	local d = SM.FX[f.k]
	if not d then
		return
	end
	local h = f.k == "freezer" and 0.9 or f.k == "endcap" and 1.2 or f.k == "produce" and 0.85 or 1.8
	local body = part(parent, Vector3.new(d.w * S.SC, h * S.SC, d.d * S.SC), at(origin, f.x, h / 2, f.z, f.r), KC[f.k], { q = true, tr = f.k == "fridge" and 0.15 or 0 })
	body.Name = "Fx"
	body:SetAttribute("fx", f.i)
	if lo then
		return body
	end
	local names = {}
	for j, g in ipairs(f.g or {}) do
		if g then
			table.insert(names, Data.Goods[g] and Data.Goods[g].name or g)
			local n = #f.g
			local off = (j - (n + 1) / 2) * (d.d / n)
			part(parent, Vector3.new(d.w * 0.8 * S.SC, 0.18 * S.SC, d.d / n * 0.8 * S.SC), at(origin, f.x, h + 0.09, f.z, f.r) * CFrame.new(0, 0, off * S.SC), goodCol(g), { ghost = true })
		end
	end
	label(body, d.ic .. " " .. (#names > 0 and table.concat(names, " · ") or "empty"), h * S.SC / 2 + 1.4)
	return body
end

-- the fixed room: floor, walls with a door gap, windows, checkout line and lanes, back counters, PC corner
function S.Build(s, ci, origin)
	local t = type(s.smkt) == "table" and s.smkt[tostring(ci)]
	if type(t) ~= "table" then
		return nil
	end
	local tier = math.clamp(math.floor(tonumber(t.tier) or 1), 1, 3)
	local dm = SM.DIM[tier]
	local w, d = dm[1], dm[2]
	local hw, hd = w / 2, d / 2
	local lo = low()
	local m = Instance.new("Model")
	m.Name = "MeridiaInterior_Sm"
	part(m, Vector3.new(w * S.SC, 1, d * S.SC), CFrame.new(origin + Vector3.new(0, -0.5, 0)), "e7e5e4", { mat = Enum.Material.Marble })
	part(m, Vector3.new((w + 30) * S.SC, 1, 12 * S.SC), CFrame.new(origin + Vector3.new(0, -0.6, (hd + 6) * S.SC)), "9ca3af", { mat = Enum.Material.Concrete })
	local WH, WC = 3.6, "f5efe3"
	part(m, Vector3.new(w * S.SC, WH * S.SC, 0.2 * S.SC), at(origin, 0, WH / 2, -hd), WC)
	part(m, Vector3.new(0.2 * S.SC, WH * S.SC, d * S.SC), at(origin, -hw, WH / 2, 0), WC)
	part(m, Vector3.new(0.2 * S.SC, WH * S.SC, d * S.SC), at(origin, hw, WH / 2, 0), WC)
	part(m, Vector3.new(w * S.SC, 0.22 * S.SC, 0.24 * S.SC), at(origin, 0, 2.4, -hd + 0.02), "0f766e", { ghost = true })
	local sw = (w - 3) / 2
	for _, sd in ipairs({ -1, 1 }) do -- front: low wall + glass on both sides of a 3 m door
		local cx = sd * (1.5 + sw / 2)
		part(m, Vector3.new(sw * S.SC, 0.6 * S.SC, 0.2 * S.SC), at(origin, cx, 0.3, hd), WC)
		part(m, Vector3.new(sw * S.SC, 2.4 * S.SC, 0.05 * S.SC), at(origin, cx, 1.8, hd), "bfdbfe", { tr = 0.6, mat = Enum.Material.Glass })
		part(m, Vector3.new(sw * S.SC, 0.6 * S.SC, 0.2 * S.SC), at(origin, cx, 3.3, hd), WC)
	end
	part(m, Vector3.new(3 * S.SC, 0.6 * S.SC, 0.2 * S.SC), at(origin, 0, 3.3, hd), WC)
	local sign = part(m, Vector3.new(6.4 * S.SC, 1.3 * S.SC, 0.12 * S.SC), at(origin, 0, 4.05, hd + 0.16), "14532d")
	if not lo then
		label(sign, "🛒 " .. SM.TIER[tier].n:upper(), 1)
	end
	-- checkout strip (web smZones front, zc = hd - 3): the yellow line and one lane per cashier, split around a 3 m walkway
	part(m, Vector3.new((w - 0.4) * S.SC, 0.05, 0.08 * S.SC), at(origin, 0, 0.005, hd - 4.2), "fbbf24", { ghost = true })
	local nc = math.clamp(math.floor(tonumber(t.st and t.st.cash) or 0), 0, 12)
	local per = math.max(1, math.floor((hw - 2.3) / 1.6))
	for i = 0, math.min(nc, per * 2) - 1 do
		local sd = i % 2 == 1 and 1 or -1
		local x = sd * (1.5 + 0.8 + math.floor(i / 2) * 1.6)
		part(m, Vector3.new(0.7 * S.SC, 0.9 * S.SC, 1.7 * S.SC), at(origin, x, 0.45, hd - 3), "334155")
		part(m, Vector3.new(0.72 * S.SC, 0.05 * S.SC, 1.72 * S.SC), at(origin, x, 0.92, hd - 3), "111827", { ghost = true })
	end
	-- back counters of bought add-ons and the PC corner (web smZones rectangles)
	local Z = SM.Zones(t)
	local cols = { "d97706", "be123c", "0369a1", "475569" }
	for i, r in ipairs(Z.z) do
		local cx, cz = (r[1] + r[2]) / 2, (r[3] + r[4]) / 2
		local c = part(m, Vector3.new((r[2] - r[1]) * S.SC * 0.9, 0.95 * S.SC, (r[4] - r[3]) * S.SC * 0.6), at(origin, cx, 0.475, cz), i == #Z.z and cols[4] or cols[i] or "d97706")
		if not lo and i == #Z.z then
			label(c, "🖥 Office PC", 2)
		end
	end
	if not lo then
		local lt = Instance.new("PointLight")
		lt.Range, lt.Brightness = math.max(w, d) * S.SC, 0.6
		lt.Parent = part(m, Vector3.new(1, 1, 1), at(origin, 0, 3.4, 0), "ffffff", { ghost = true, tr = 1 })
	end
	W.fx = Instance.new("Folder")
	W.fx.Name = "Fixtures"
	W.fx.Parent = m
	S.Fixtures(s, ci, origin)
	return m, origin + Vector3.new(0, 0, (hd - 1) * S.SC)
end

local function sig(t)
	local o = { tostring(t.tier), tostring(t.st and t.st.cash) }
	for k in pairs(t.add or {}) do
		table.insert(o, k)
	end
	for _, f in ipairs(t.lay or {}) do
		table.insert(o, ("%s:%s:%s:%s:%s:%s"):format(f.i, f.k, tostring(f.x), tostring(f.z), tostring(f.r), table.concat((function()
			local g = {}
			for j, x in ipairs(f.g or {}) do
				g[j] = x or "-"
			end
			return g
		end)(), ",")))
	end
	return table.concat(o, "|")
end
S.Sig = sig
-- redraw only the fixtures (cheap); the whole room when tier, cashiers or counters changed (Exit + Enter again by the caller)
function S.Fixtures(s, ci, origin)
	local t = type(s.smkt) == "table" and s.smkt[tostring(ci)]
	if not (W.fx and type(t) == "table") then
		return
	end
	W.fx:ClearAllChildren()
	local lo = low()
	for _, f in ipairs(type(t.lay) == "table" and t.lay or {}) do
		if type(f) == "table" and tonumber(f.x) and tonumber(f.z) then
			pcall(S.DrawFx, W.fx, origin, f, lo)
		end
	end
	W.sig = sig(t)
end

-- register the builder with Shared/Interior.lua (Interior.CUSTOM.sm) for the store in city ci
function S.Prep(Interior, ci)
	W.ci = ci
	Interior.CUSTOM = Interior.CUSTOM or {}
	Interior.CUSTOM.sm = function(s)
		local m, spawn = S.Build(s, W.ci, Interior.ORIGIN)
		W.model = m
		return m, spawn
	end
end

-- build mode: what the mouse / tap points at on the floor (metres, snapped to 0.5 like web bmMove)
local function floorAt(origin, pos)
	local cam = workspace.CurrentCamera
	local ray = cam:ViewportPointToRay(pos.X, pos.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return nil
	end
	local k = (origin.Y - ray.Origin.Y) / ray.Direction.Y
	if k <= 0 then
		return nil
	end
	local p = ray.Origin + ray.Direction * k - origin
	return math.floor(p.X / S.SC * 2 + 0.5) / 2, math.floor(p.Z / S.SC * 2 + 0.5) / 2
end
local function fxAt(pos)
	local cam = workspace.CurrentCamera
	local ray = cam:ViewportPointToRay(pos.X, pos.Y)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { W.fx }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 500, rp)
	return hit and hit.Instance and hit.Instance:GetAttribute("fx")
end

-- ctx: gui (room overlay), state() -> s, act(a, x, y) -> ok, msg (the sm remote for this city), money(n), origin, rebuild()
function S.Mount(ctx)
	for _, c in ipairs(W.conns) do
		c:Disconnect()
	end
	W.conns = {}
	if W.panel then
		W.panel:Destroy()
	end
	W.bm = nil
	local model = W.model
	if not model then
		return
	end
	local ghost = part(model, Vector3.new(1, 1, 1), CFrame.new(ctx.origin), "22c55e", { ghost = true, tr = 0.55 })
	ghost.Name = "Ghost"
	ghost.Transparency = 1
	local function tbl()
		local s = ctx.state()
		return s, type(s) == "table" and type(s.smkt) == "table" and s.smkt[tostring(W.ci)] or nil
	end
	local function mk(c, props, parent)
		local o = Instance.new(c)
		for k, v in pairs(props) do
			o[k] = v
		end
		o.Parent = parent
		return o
	end
	local panel = mk("Frame", { Name = "SmBuild", BackgroundColor3 = Color3.fromHex("0f172a"), BackgroundTransparency = 0.08, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(0.96, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, ctx.gui)
	W.panel = panel
	mk("UICorner", { CornerRadius = UDim.new(0, 12) }, panel)
	mk("UISizeConstraint", { MaxSize = Vector2.new(760, 400) }, panel)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, panel)
	mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, panel)
	local paint
	local function btn(p, txt, col, fn, n)
		local b = mk("TextButton", { Text = txt, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(col), Size = UDim2.new(0, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = n or 0 }, p)
		mk("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, b)
		b.Activated:Connect(fn)
		return b
	end
	local function lbl(txt, n, col)
		return mk("TextLabel", { BackgroundTransparency = 1, Text = txt, TextSize = 12, TextColor3 = Color3.fromHex(col or "94a3b8"), Font = Enum.Font.Gotham, RichText = true, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, panel)
	end
	local function redraw()
		local s, t = tbl()
		if t and model.Parent then
			if sig(t) ~= W.sig then
				S.Fixtures(s, W.ci, ctx.origin)
			end
		end
	end
	local function send(a, x, y)
		local ok = ctx.act(a, x, y)
		task.delay(0.25, function()
			redraw()
			paint()
		end)
		return ok
	end
	local function ghostAt()
		local b = W.bm
		local _, t = tbl()
		if not (b and t and (b.k or b.mv)) then
			ghost.Transparency = 1
			return
		end
		local k = b.k
		if b.mv then
			for _, f in ipairs(t.lay or {}) do
				if f.i == b.mv then
					k = f.k
				end
			end
		end
		if not (k and SM.FX[k]) then
			ghost.Transparency = 1
			return
		end
		local f = { i = b.mv or -1, k = k, x = b.x, z = b.z, r = b.r }
		b.ok = SM.Fits(t, f)
		local x0, x1, z0, z1 = SM.FxR(f)
		ghost.Color = Color3.fromHex(b.ok and "22c55e" or "ef4444")
		ghost.Size = Vector3.new((x1 - x0 + 0.04) * S.SC, 2.3 * S.SC, (z1 - z0 + 0.04) * S.SC)
		ghost.CFrame = at(ctx.origin, (x0 + x1) / 2, 1.15, (z0 + z1) / 2)
		ghost.Transparency = 0.55
	end
	paint = function()
		if not panel.Parent then
			return
		end
		for _, c in ipairs(panel:GetChildren()) do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		local s, t = tbl()
		if not t then
			return
		end
		local tr = SM.TIER[t.tier] or SM.TIER[1]
		local n = #(t.lay or {})
		local r1 = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, panel)
		mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, r1)
		local b = W.bm
		if not b then
			btn(r1, "🔨 Build mode", "1d4ed8", function()
				W.bm = { x = 0, z = 0, r = 0 }
				paint()
			end, 1)
			lbl(("%s · %d/%d fixtures · %d slots · walk the aisles, or open build mode to place, move, turn or sell fixtures"):format(tr.n, n, tr.fx, SM.Slots(t)), 2)
			ghostAt()
			return
		end
		local full = n >= tr.fx
		for i, k in ipairs(SM.FXK) do
			local d = SM.FX[k]
			local cost = SM.FxCost(W.ci, k)
			btn(r1, ("%s %s · %s"):format(d.ic, d.n, ctx.money(cost)), b.k == k and "7c3aed" or ((full or (s.cash or 0) < cost) and "475569" or "334155"), function()
				b.k, b.mv = (b.k ~= k) and k or nil, nil
				paint()
			end, i)
		end
		btn(r1, "↻ Turn", "334155", function()
			if b.k or b.mv then
				b.r = (b.r + 1) % 4
				ghostAt()
			elseif b.pick then
				for _, f in ipairs(t.lay or {}) do
					if f.i == b.pick then
						if not send("fxmove", f.i, { f.x, f.z, f.r + 1 }) then
							ctx.toast("No room to turn it here")
						end
					end
				end
			end
		end, 10)
		if b.pick or b.mv then
			local id = b.mv or b.pick
			local fk
			for _, f in ipairs(t.lay or {}) do
				if f.i == id then
					fk = f.k
				end
			end
			if fk then
				btn(r1, ("💰 Sell · %s back"):format(ctx.money(math.floor(SM.FxCost(W.ci, fk) * SM.FX_REFUND + 0.5))), "b91c1c", function()
					send("fxsell", id)
					b.pick, b.mv = nil, nil
					ghostAt()
				end, 11)
			end
		end
		btn(r1, "✓ Done", "15803d", function()
			W.bm = nil
			paint()
		end, 12)
		local hv = ""
		if b.mv then
			hv = "Moving: click the floor to drop it there."
		elseif b.k then
			hv = ("Placing %s: %s. Click the floor."):format(SM.FX[b.k].n, SM.FX[b.k].tip)
		elseif b.pick then
			for _, f in ipairs(t.lay or {}) do
				if f.i == b.pick then
					local gs = {}
					for _, g in ipairs(f.g) do
						table.insert(gs, g and Data.Goods[g] and Data.Goods[g].name or "empty")
					end
					hv = ("%s %s: %s · click it again to move it"):format(SM.FX[f.k].ic, SM.FX[f.k].n, table.concat(gs, ", "))
				end
			end
		end
		lbl(("%d/%d fixtures · %d slots%s · click the floor to place · click a fixture to pick it · Sell gives %d%% back"):format(n, tr.fx, SM.Slots(t), full and " · full: upgrade the store for more" or "", math.floor(SM.FX_REFUND * 100)), 2)
		if hv ~= "" then
			lbl(hv, 3, "e2e8f0")
		end
		ghostAt()
	end
	paint()
	table.insert(W.conns, UIS.InputChanged:Connect(function(io)
		if W.bm and io.UserInputType == Enum.UserInputType.MouseMovement then
			local x, z = floorAt(ctx.origin, io.Position)
			if x then
				W.bm.x, W.bm.z = x, z
				ghostAt()
			end
		end
	end))
	table.insert(W.conns, UIS.InputBegan:Connect(function(io, gp)
		local b = W.bm
		if gp or not b then
			return
		end
		if io.UserInputType ~= Enum.UserInputType.MouseButton1 and io.UserInputType ~= Enum.UserInputType.Touch then
			if io.KeyCode == Enum.KeyCode.R and (b.k or b.mv) then
				b.r = (b.r + 1) % 4
				ghostAt()
			end
			return
		end
		local x, z = floorAt(ctx.origin, io.Position)
		if not x then
			return
		end
		b.x, b.z = x, z
		if b.k then
			send("fxbuy", b.k, { x, z, b.r })
		elseif b.mv then
			if send("fxmove", b.mv, { x, z, b.r }) then
				b.mv = nil
			end
		else
			local id = fxAt(io.Position)
			local _, t = tbl()
			if id and b.pick == id and t then
				for _, f in ipairs(t.lay or {}) do
					if f.i == id then
						b.mv, b.r = id, f.r or 0
					end
				end
			else
				b.pick = id
			end
		end
		ghostAt()
		paint()
	end))
	-- keep the store in step with the save (web sigOf poll every 2 s); a new tier / cashiers / counter rebuilds the room
	local acc = 0
	local roomSig = (function()
		local _, t = tbl()
		return t and (tostring(t.tier) .. tostring(t.st and t.st.cash) .. tostring(t.add and t.add.bakery) .. tostring(t.add and t.add.deli) .. tostring(t.add and t.add.freezer)) or ""
	end)()
	table.insert(W.conns, RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 1 then
			return
		end
		acc = 0
		if not model.Parent then
			for _, c in ipairs(W.conns) do
				c:Disconnect()
			end
			W.conns = {}
			if panel.Parent then
				panel:Destroy()
			end
			W.bm, W.model = nil, nil
			return
		end
		local _, t = tbl()
		if not t then
			return
		end
		local rs = tostring(t.tier) .. tostring(t.st and t.st.cash) .. tostring(t.add and t.add.bakery) .. tostring(t.add and t.add.deli) .. tostring(t.add and t.add.freezer)
		if rs ~= roomSig and ctx.rebuild then
			roomSig = rs
			pcall(ctx.rebuild)
			return
		end
		pcall(redraw)
	end))
end
return S

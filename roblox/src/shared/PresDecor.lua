-- Presidential office decor (web PRES_ITEMS kind "decor", presData items/inv, presBuy, presSpotOk, presAutoPlace, presWallSnap,
-- ofPlace / ofStore / ofInvSell). Data: MoreData.PRES_ITEMS (tools/export_more.js; the 3D build() functions are not exported).
-- s.poff = {tools, items = {{type, x, z, rot}}, inv = {k = n}}; old saves get empty items / inv. Room: x -8..8, z -6..6 (web units).
-- Registered in Shared/More.lua (KEY "pdec"). Server rules: only a Leader buys (web presBuy); a purchase goes to the first free set
-- spot (web presAutoPlace) or to storage; place / move put the item where you stand (like OfficeShop: the web carries a ghost), wall
-- items snap to the nearest wall (web snaps to the wall you face); storage sells for 50% (web ofInvSell). Footprints must sit in the
-- room and not overlap the fixtures (desk, kiosk, tool shelf) or other items of the same layer (rugs / wall / floor). The server does
-- not know where your character stands, so the web "never on top of the player" check is skipped. Each item is a Blender model
-- (Mark, 2026-12-22; shapes: roblox/tools/blender/build_decor.py, data: BaseUnits/Mesh_d_<item>.lua). Until that is ready, on low
-- graphics or when a device can't build meshes, it is a coloured block of its footprint with its icon.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("MoreData"))
local P = { KEY = "pdec" }
P.ROOM = { w = 16, d = 12 }
P.FIX = { { -1.45, 1.45, -5.4, -2.9 }, { 7.15, 8, 2.55, 4.45 }, { -8, -7.2, -3.95, -0.45 } } -- web presFixtures: desk, kiosk, tool shelf
P.H = { plant_s = 1, plant_l = 2.4, flag_stand = 1.8, flag_gold = 2.2, bust = 1.5, statue = 2, eagle = 1.6, globe = 1.3, vase = 1.3, sofa = 0.9, armchair = 1.2, coffee = 0.45, bookcase = 2.4, clock = 2.1, drinks = 1.1, conf = 0.75, fountain = 1.2 }
P.COL = { plant_s = "2f855a", plant_l = "2f855a", rug_red = "991b1b", rug_gold = "1e40af", paint_land = "d4af37", paint_port = "d4af37", paint_abs = "d4af37", paint_old = "d4af37", flag_stand = "b8892b", flag_gold = "d4af37", bust = "e9e4d8", statue = "8a5a2b", eagle = "d4af37", globe = "1d4ed8", vase = "f1f5f9", sofa = "7f1d1d", armchair = "1e3a8a", coffee = "bfdbfe", bookcase = "5b2c1a", clock = "5b3a22", drinks = "4a2c1a", conf = "5b3a22", fountain = "e5e7eb" }
function P.Items()
	local o, keys = {}, {}
	for k, v in pairs(Data.PRES_ITEMS or {}) do
		if v.kind == "decor" then
			o[k] = v
			table.insert(keys, k)
		end
	end
	table.sort(keys, function(a, b)
		return o[a].price < o[b].price
	end)
	return o, keys
end
local IT, ORDER = P.Items()
P.IT, P.ORDER = IT, ORDER
function P.St(s)
	local d = type(s.poff) == "table" and s.poff or {}
	s.poff = d
	d.tools = type(d.tools) == "table" and d.tools or {}
	local items = {}
	for _, o in ipairs(type(d.items) == "table" and d.items or {}) do
		if type(o) == "table" and IT[o.type] and tonumber(o.x) and tonumber(o.z) then
			table.insert(items, { type = o.type, x = tonumber(o.x), z = tonumber(o.z), rot = math.floor(tonumber(o.rot) or 0) % 4 })
		end
	end
	d.items = items
	local inv = {}
	for k, n in pairs(type(d.inv) == "table" and d.inv or {}) do
		if IT[k] and (tonumber(n) or 0) >= 1 then
			inv[k] = math.floor(n)
		end
	end
	d.inv = inv
	return d
end
-- web ofFoot: footprint box of an item (odd quarter turns swap width and depth)
function P.Foot(o)
	local v = IT[o.type]
	local w, d = v.size[1], v.size[2]
	if o.rot % 2 == 1 then
		w, d = d, w
	end
	return { x0 = o.x - w / 2, x1 = o.x + w / 2, z0 = o.z - d / 2, z1 = o.z + d / 2 }
end
local function over(a, b, m)
	m = m or 0
	return a.x0 < b.x1 - m and a.x1 > b.x0 + m and a.z0 < b.z1 - m and a.z1 > b.z0 + m
end
-- web presSpotOk (without the player check)
function P.SpotOk(o, items, skip)
	local v, R = IT[o.type], P.ROOM
	local f = P.Foot(o)
	if not (f.x0 >= -R.w / 2 - 0.001 and f.x1 <= R.w / 2 + 0.001 and f.z0 >= -R.d / 2 - 0.001 and f.z1 <= R.d / 2 + 0.001) then
		return false
	end
	for i, q in ipairs(items) do
		local qv = IT[q.type]
		if i ~= skip and ((v.wall and qv.wall) or (v.walk and qv.walk) or (not v.wall and not v.walk and not qv.wall and not qv.walk)) and over(f, P.Foot(q), 0.01) then
			return false
		end
	end
	if not v.wall and not v.walk then
		for _, b in ipairs(P.FIX) do
			if over(f, { x0 = b[1], x1 = b[2], z0 = b[3], z1 = b[4] }) then
				return false
			end
		end
	end
	return true
end
function P.AutoPlace(k, items)
	for _, sp in ipairs(IT[k].spots or {}) do
		local o = { type = k, x = sp[1], z = sp[2], rot = sp[3] or 0 }
		if P.SpotOk(o, items) then
			return o
		end
	end
	return nil
end
-- where you stand -> an item position (wall items snap to the nearest wall, web presWallSnap)
function P.At(k, x, z, rot)
	local v, R = IT[k], P.ROOM
	x, z = math.clamp(x, -R.w / 2, R.w / 2), math.clamp(z, -R.d / 2, R.d / 2)
	if not v.wall then
		return { type = k, x = math.floor(x * 4 + 0.5) / 4, z = math.floor(z * 4 + 0.5) / 4, rot = rot % 4 }
	end
	local dp, hw = v.size[2] / 2 + 0.01, v.size[1] / 2
	local dx, dz = R.w / 2 - math.abs(x), R.d / 2 - math.abs(z)
	if dz <= dx then
		return { type = k, x = math.clamp(math.floor(x * 4 + 0.5) / 4, -R.w / 2 + hw, R.w / 2 - hw), z = z < 0 and -R.d / 2 + dp or R.d / 2 - dp, rot = z < 0 and 0 or 2 }
	end
	return { type = k, x = x < 0 and -R.w / 2 + dp or R.w / 2 - dp, z = math.clamp(math.floor(z * 4 + 0.5) / 4, -R.d / 2 + hw, R.d / 2 - hw), rot = x < 0 and 1 or 3 }
end
local function money(v)
	for _, u in ipairs({ { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if v >= u[1] then
			return ("$%.2f%s"):format(v / u[1], u[2])
		end
	end
	return ("$%.2f"):format(v)
end
function P.Act(s, ctx, a, k, x, z, r)
	local d = P.St(s)
	if a == "buy" then
		local v = IT[k]
		if not v then
			return false, "Pick an item"
		end
		if not (type(s.pol) == "table" and s.pol.r == 3) then
			return false, "Only a Leader can shop for the office"
		end
		if (s.cash or 0) < v.price then
			return false, ("Need %s for that"):format(money(v.price))
		end
		s.cash -= v.price
		local o = P.AutoPlace(k, d.items)
		if o then
			table.insert(d.items, o)
			return true, ("Bought %s. It's already in the office."):format(v.name)
		end
		d.inv[k] = (d.inv[k] or 0) + 1
		return true, ("Bought %s. No free spot left: place it yourself."):format(v.name)
	end
	x, z, r = tonumber(x), tonumber(z), math.floor(tonumber(r) or 0)
	if a == "place" then
		if not IT[k] or (d.inv[k] or 0) < 1 or not x or not z or x ~= x or z ~= z then
			return false, "Nothing to place"
		end
		local o = P.At(k, x, z, r)
		if not P.SpotOk(o, d.items) then
			return false, "No room there: move a little and try again"
		end
		d.inv[k] -= 1
		if d.inv[k] < 1 then
			d.inv[k] = nil
		end
		table.insert(d.items, o)
		return true, IT[k].name .. " placed"
	elseif a == "sell" then
		if not IT[k] or (d.inv[k] or 0) < 1 then
			return false, "Not in storage"
		end
		d.inv[k] -= 1
		if d.inv[k] < 1 then
			d.inv[k] = nil
		end
		local v = math.floor(IT[k].price * 0.5 + 0.5)
		s.cash = (s.cash or 0) + v
		return true, ("Sold %s for %s"):format(IT[k].name, money(v))
	end
	local i = tonumber(k)
	local o = i and d.items[i]
	if not o then
		return false, "Pick an item"
	end
	if a == "store" then
		table.remove(d.items, i)
		d.inv[o.type] = (d.inv[o.type] or 0) + 1
		return true, IT[o.type].name .. " moved to storage"
	elseif a == "move" or a == "rot" then
		local n = a == "rot" and { type = o.type, x = o.x, z = o.z, rot = (o.rot + 1) % 4 } or (x and z and x == x and z == z and P.At(o.type, x, z, o.rot))
		if IT[o.type].wall and a == "rot" then
			return false, "Paintings hang flat on the wall"
		end
		if not n or not P.SpotOk(n, d.items, i) then
			return false, "No room there"
		end
		d.items[i] = n
		return true, IT[o.type].name .. (a == "rot" and " turned" or " moved")
	end
	return false, "Unknown action"
end

-- ===== client =====
local SC = 3.5
-- the cloth on the two flag stands: metres { width, height, height of the top edge }
P.CLOTH = { flag_stand = { 0.9, 0.6, 1.92 }, flag_gold = { 1.14, 0.76, 2.38 } }
local shown = {} -- { model, items } of the office on show
-- Pure: is a wall lamp (metres) behind one of the paintings?
function P.Covered(items, x, z)
	for _, o in ipairs(items) do
		if IT[o.type] and IT[o.type].wall then
			local f = P.Foot(o)
			if x > f.x0 - 0.2 and x < f.x1 + 0.2 and z > f.z0 - 0.2 and z < f.z1 + 0.2 then
				return true
			end
		end
	end
	return false
end
-- wall lamps (RoomLook) make way for a painting that hangs there
function P.Lamps(model, origin)
	for _, p in ipairs(model:GetChildren()) do
		if p.Name == "WallLamp" then
			local c = (p.Position - origin) / SC
			p.Transparency = P.Covered(shown.model == model and shown.items or {}, c.X, c.Z) and 1 or 0
		end
	end
end
local function cloth(k, cf, img, parent)
	local c, n = P.CLOTH[k], 6
	local w = c[1] * SC / n
	local z = 0
	for i = 0, n - 1 do -- strips in a soft wave
		local z2 = math.sin((i + 1) * 1.15) * 0.05 * SC
		local L = math.sqrt(w * w + (z2 - z) ^ 2)
		local p = Instance.new("Part")
		p.Name = "Cloth"
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
		p.Material, p.Color = Enum.Material.SmoothPlastic, Color3.fromHex("cccccc")
		p.Size = Vector3.new(L, c[2] * SC, 0.05)
		p.CFrame = cf * CFrame.new((i + 0.5) * w + 0.1, (c[3] - c[2] / 2) * SC, (z + z2) / 2) * CFrame.Angles(0, -math.atan2(z2 - z, w), 0)
		for _, f in ipairs({ { Enum.NormalId.Back, i }, { Enum.NormalId.Front, n - 1 - i } }) do
			local t = Instance.new("Texture")
			t.Face = f[1]
			t.ColorMapContent = Content.fromObject(img)
			t.Color3 = Color3.new(0.8, 0.8, 0.8)
			t.StudsPerTileU, t.StudsPerTileV = L * n, c[2] * SC
			t.OffsetStudsU = -f[2] * L
			t.Parent = p
		end
		p.Parent = parent
		z = z2
	end
end
-- s = the player's state for the flag; without it (or low = true) the items stay simple blocks
function P.Render(model, origin, d, s, low)
	local old = model:FindFirstChild("PresDecor")
	if old then
		old:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = "PresDecor"
	local UM = s and not low and require(Shared:WaitForChild("UnitMesh")) or nil
	local function dress(p, o, cf)
		for _, q in ipairs(UM.Stretch(UM.Ready("d_" .. o.type), cf, Vector3.one, f)) do
			q.CastShadow = false
		end
		if P.CLOTH[o.type] then
			local img = require(Shared:WaitForChild("RoomLook")).Flag(s)
			if img then
				cloth(o.type, cf, img, f)
			end
		end
		p.Transparency = 1 -- stays as the box you bump into
		local bb = p:FindFirstChildOfClass("BillboardGui")
		if bb then
			bb:Destroy()
		end
	end
	local todo, items = {}, {}
	for _, o in ipairs(d and d.items or {}) do
		local v = IT[o.type]
		if v then
			table.insert(items, o)
			local w, dd = v.size[1], v.size[2]
			local h = v.walk and 0.03 or v.wall and 1.1 or (P.H[o.type] or 1)
			local y = v.wall and 0.7 or 0
			local at = CFrame.new(origin + Vector3.new(o.x * SC, 0, o.z * SC)) * CFrame.Angles(0, o.rot * math.pi / 2, 0) -- web rotation.y
			local p = Instance.new("Part")
			p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, not v.walk and not v.wall, false, false, false
			p.Material, p.Color = Enum.Material.SmoothPlastic, Color3.fromHex(P.COL[o.type] or "999999")
			p.Size = Vector3.new(w * SC, math.max(0.05, h * SC), dd * SC)
			p.CFrame = at * CFrame.new(0, (y + h / 2) * SC + 0.02, 0)
			p.Parent = f
			local bb = Instance.new("BillboardGui")
			bb.Size, bb.StudsOffset, bb.MaxDistance = UDim2.fromOffset(40, 40), Vector3.new(0, h * SC / 2 + 1.2, 0), 60
			local t = Instance.new("TextLabel", bb)
			t.Size, t.BackgroundTransparency, t.Text, t.TextScaled = UDim2.fromScale(1, 1), 1, v.icon, true
			bb.Adornee, bb.Parent = p, p
			if UM and UM.Ready("d_" .. o.type) then
				dress(p, o, at)
			elseif UM then
				table.insert(todo, { p, o, at })
			end
		end
	end
	f.Parent = model
	shown = { model = model, items = items }
	P.Lamps(model, origin)
	if #todo > 0 then
		task.spawn(function()
			for _, q in ipairs(todo) do
				if not (f.Parent and model.Parent) then -- redrawn, or left the office
					return
				end
				local list = UM.Get("d_" .. q[2].type, SC, "room")
				if not (f.Parent and model.Parent) then
					return
				end
				if list then
					dress(q[1], q[2], q[3])
				end
			end
		end)
	end
end
-- ctx: gui, model, origin, state() -> s, act(a, k, x, z, r), pos() -> web x, z, money(n)
function P.Mount(ctx)
	local panel
	local function redraw()
		local s = ctx.state()
		if ctx.model.Parent and type(s) == "table" then
			P.Render(ctx.model, ctx.origin, type(s.poff) == "table" and s.poff or nil, s, require(Shared:WaitForChild("BaseView")).Low(s))
		end
	end
	local paint
	local function run(a, k)
		local x, z = ctx.pos()
		ctx.act(a, k, x, z, 0)
		task.wait(0.2)
		redraw()
		if panel then
			paint()
		end
	end
	local function mk(c, props, parent)
		local o = Instance.new(c)
		for k, v in pairs(props) do
			o[k] = v
		end
		o.Parent = parent
		return o
	end
	local function lbl(p, t, size, col, n)
		return mk("TextLabel", { BackgroundTransparency = 1, Text = t, TextSize = size, TextColor3 = Color3.fromHex(col), Font = Enum.Font.Gotham, RichText = true, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, p)
	end
	local function btn(p, t, col, fn, n)
		local b = mk("TextButton", { Text = t, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(col), Size = UDim2.new(0, 0, 0, 26), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = n or 0 }, p)
		mk("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, b)
		b.Activated:Connect(fn)
		return b
	end
	paint = function()
		local s = ctx.state()
		local body = panel and panel:FindFirstChild("Body")
		if not (body and type(s) == "table") then
			return
		end
		for _, c in ipairs(body:GetChildren()) do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		local d = type(s.poff) == "table" and s.poff or {}
		local n = 0
		local function row(t)
			n += 1
			local r = mk("Frame", { BackgroundColor3 = Color3.fromHex("1e293b"), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, body)
			mk("UICorner", { CornerRadius = UDim.new(0, 8) }, r)
			mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, r)
			mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, r)
			lbl(r, t, 13, "f1f5f9", 1)
			local br = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 }, r)
			mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, br)
			return br
		end
		n += 1
		lbl(body, "Cash " .. ctx.money(s.cash or 0) .. " · Decor appears in the office; move or remove it any time.", 12, "94a3b8", n)
		for i, o in ipairs(type(d.items) == "table" and d.items or {}) do
			local v = IT[o.type]
			if v then
				local br = row(("%s %s <font color=\"#4ade80\">· placed</font>"):format(v.icon, v.name))
				if not v.wall then
					btn(br, "↻ Turn", "475569", function() run("rot", i) end, 1)
				end
				btn(br, "Move here", "7c3aed", function() run("move", i) end, 2)
				btn(br, "📦 Store", "475569", function() run("store", i) end, 3)
			end
		end
		for _, k in ipairs(ORDER) do
			local v = IT[k]
			local c = type(d.inv) == "table" and tonumber(d.inv[k]) or 0
			local br = row(("%s %s · %s%s<br/><font color=\"#94a3b8\">%s</font>"):format(v.icon, v.name, ctx.money(v.price), c > 0 and (" · ×" .. c .. " in storage") or "", v.desc or ""))
			btn(br, "Buy", (s.cash or 0) >= v.price and "15803d" or "475569", function() run("buy", k) end, 1)
			if c > 0 then
				btn(br, "Place here", "7c3aed", function() run("place", k) end, 2)
				btn(br, "💰 Sell " .. ctx.money(math.floor(v.price / 2 + 0.5)), "475569", function() run("sell", k) end, 3)
			end
		end
	end
	local function open()
		if panel then
			panel:Destroy()
		end
		panel = mk("Frame", { Name = "PresDecor", BackgroundColor3 = Color3.fromHex("0f172a"), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.new(0, 400, 0.86, 0) }, ctx.gui)
		mk("UICorner", { CornerRadius = UDim.new(0, 14) }, panel)
		mk("UISizeConstraint", { MaxSize = Vector2.new(400, 640) }, panel)
		lbl(panel, "  🏛 PRESIDENTIAL DECOR", 15, "f1f5f9", 0).Size = UDim2.new(1, -60, 0, 36)
		local x = btn(panel, "×", "334155", function()
			panel:Destroy()
			panel = nil
		end)
		x.Position = UDim2.new(1, -44, 0, 6)
		local body = mk("ScrollingFrame", { Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 10, 0, 44), Size = UDim2.new(1, -20, 1, -54), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 5 }, panel)
		mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, body)
		paint()
	end
	-- a prompt by the office shop kiosk (web 🛒 Office shop at 7.6, 3.5) opens the decor panel
	local a = mk("Part", { Name = "DecorUse", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, CFrame = CFrame.new(ctx.origin + Vector3.new(7.6 * SC, 3, 1.8 * SC)) }, ctx.model)
	local pp = mk("ProximityPrompt", { ActionText = "Open", ObjectText = "🏛 Presidential decor", KeyboardKeyCode = Enum.KeyCode.F, HoldDuration = 0, RequiresLineOfSight = false, MaxActivationDistance = 8 }, a)
	pp.Triggered:Connect(open)
	redraw()
end

return P

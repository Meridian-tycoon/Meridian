-- Mars globe (web parts/mars-globe.js: mgOpen / mgSync / mgHud / mgBar / mgCard / mgFly / mgStorm / mgSun / mgAtmo).
-- Client only, opened lazily from the Space phone Mars base card. A 3D Mars in a ViewportFrame:
--   your buildings (s.mb.b lng/lat, Shared/Mars.lua) bright, other players' bases from the shared SpaceNet list (attribute MARSB,
--   p = "k|lng|lat", web marsb/{uid}.b) and AI government bases (Mars.AiObs b) dimmed, the 16 Mars sites (web COLP.mars sites),
--   a green terraform tint (web layer "terra": opacity min(.25, tf/400)), the sun side lit (web mgSun), dust storms (web mgStorm,
--   about one sol in six) as a haze, the base status panel (web mgHud) and the building bar (web mgBar): pick a kind, tap the
--   planet to build there ("kind@lng,lat", the server checks the spot with Mars.Spot and the price). Tap a building for its card
--   (web mgCard: level, output, invested, refund, Upgrade / Demolish by index@at). Drag to turn, wheel or -/+ to zoom.
-- Parts are pooled and recoloured on refresh; low graphics: no sites, no other players' buildings past 300, no haze or tint shells.
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local Shared = script.Parent
local Mars = require(Shared:WaitForChild("Mars"))

local M = {}
M.R = 50
M.DAY = 3600 -- one game day (web DAYMS) = one real hour on Roblox
-- web COLP.mars sites [name, ore, x, y] -> lng = (x - .5) * 360, lat = (.5 - y) * 170 (web mgStyle sites)
M.SITES = { { "Olympus Mons", 0.15, 0.4 }, { "Valles Marineris", 0.45, 0.53 }, { "Hellas Basin", 0.75, 0.72 }, { "Jezero Crater", 0.68, 0.38 }, { "Gale Crater", 0.86, 0.53 }, { "Utopia Planitia", 0.72, 0.24 },
	{ "Elysium", 0.9, 0.4 }, { "Arcadia Planitia", 0.2, 0.24 }, { "Tharsis", 0.28, 0.45 }, { "Syrtis Major", 0.6, 0.47 }, { "Argyre", 0.45, 0.82 }, { "Noctis Labyrinthus", 0.34, 0.58 },
	{ "Acidalia Planitia", 0.52, 0.17 }, { "Chryse Planitia", 0.4, 0.32 }, { "Isidis Planitia", 0.8, 0.6 }, { "Amazonis Planitia", 0.08, 0.55 } }
-- marker colours per kind (web MG3 parts main colour)
M.COL = { hab = "7dd3fc", green = "4ade80", lander = "fbbf24", solar = "1e3a8a", ice = "f97316", lab = "e2e8f0", mast = "ef4444", oxy = "38bdf8", food = "d97706", rover = "cbd5e1", ics = "818cf8" }

local V = { yaw = 1, pitch = 0.3, zoom = 1, sel = nil, pick = nil, gui = nil, pool = {}, conns = {} }

local function low()
	local ok, q = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	q = ok and tonumber(q) or 0
	return q >= 1 and q <= 3
end
local function imul(a, b) -- Math.imul as unsigned 32-bit
	local lo = (a % 65536) * b
	local hi = ((a // 65536) * (b % 65536)) % 65536 * 65536
	return (lo + hi) % 4294967296
end
-- web mgStorm: 0 on most sols, else a storm strength 0..1 across the sol
function M.Storm(now)
	local n = math.floor(now / M.DAY)
	local h = imul(bit32.bxor(n % 4294967296, 0x5bd1e995), 2654435761)
	if h % 6 ~= 0 then
		return 0
	end
	return math.sin(math.pi * (now % M.DAY) / M.DAY) ^ 0.6
end
-- web mgSun: the longitude under the sun
function M.SunLng(now)
	return ((180 - (now % M.DAY) / M.DAY * 360) % 360 + 540) % 360 - 180
end
function M.P(lng, lat, r)
	local a, b = math.rad(lng), math.rad(lat)
	r = r or M.R
	return Vector3.new(r * math.cos(b) * math.sin(a), r * math.sin(b), r * math.cos(b) * math.cos(a))
end
function M.LL(v)
	local u = v.Unit
	return math.deg(math.atan2(u.X, u.Z)), math.deg(math.asin(math.clamp(u.Y, -1, 1)))
end
-- web mbO list: other players' bases (capped positions copy MARSP, SpaceNet.MarsPack) and the AI government bases,
-- each {c, n, b = {{k, lng, lat}}}. The decode is cached and refreshed only when the attribute changes.
local mpCache
function M.MarsP()
	if not mpCache then
		local ok, l = pcall(function()
			return require(Shared:WaitForChild("SpaceNet")).MarsUnpack(RS:GetAttribute("MARSP") or "")
		end)
		mpCache = ok and l or {}
		if not M.mpSig then
			M.mpSig = RS:GetAttributeChangedSignal("MARSP"):Connect(function()
				mpCache = nil
			end)
		end
	end
	return mpCache
end
function M.Others(s, me)
	local out = {}
	for _, r in ipairs(M.MarsP()) do
		if type(r) == "table" and r.u ~= me and type(r.p) == "table" then
			table.insert(out, { c = tostring(r.c or "?"), n = tostring(r.n or ""), b = r.p })
		end
	end
	for _, o in ipairs(Mars.AiObs(s)) do
		table.insert(out, { c = o.c, n = "AI government", b = o.b or {}, ai = true })
	end
	return out
end

local function mk(c, props, parent)
	local o = Instance.new(c)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function cam()
	local d = 170 / V.zoom
	return CFrame.lookAt(M.P(math.deg(V.yaw), math.deg(V.pitch), d), Vector3.zero)
end
local function part(i)
	local p = V.pool[i]
	if not p then
		p = mk("Part", { Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Material = Enum.Material.SmoothPlastic }, V.world)
		V.pool[i] = p
	end
	p.Parent = V.world
	return p
end

-- redraw: every marker from the pool (web mgSync + mg3Data), the tint and haze shells (web terra / dust layers), the light (web mgAtmo)
function M.Draw(kit)
	if not (V.vp and V.vp.Parent) then
		return
	end
	local s = kit.get()
	local now = os.time()
	local lo = low()
	local mb = Mars.S(table.clone(s))
	local n = 0
	V.marks = {}
	local function mark(lng, lat, col, sz, tr, info)
		lng, lat = tonumber(lng), tonumber(lat)
		if not (lng and lat) then
			return
		end
		n += 1
		local p = part(n)
		p.Shape = Enum.PartType.Block
		p.Size = Vector3.new(sz, sz * 1.4, sz)
		local pos = M.P(lng, lat, M.R + sz * 0.6)
		p.CFrame = CFrame.lookAt(pos, pos * 2) * CFrame.Angles(-math.pi / 2, 0, 0)
		p.Color = Color3.fromHex(col)
		p.Transparency = tr
		p.Material = tr > 0 and Enum.Material.SmoothPlastic or Enum.Material.Neon
		if info then
			info.pos = pos
			table.insert(V.marks, info)
		end
	end
	-- the 16 Mars sites (web layer "site": small pale dots)
	if not lo then
		for _, q in ipairs(M.SITES) do
			mark((q[2] - 0.5) * 360, (0.5 - q[3]) * 170, "fef3c7", 0.5, 0.35)
		end
	end
	local me = Players.LocalPlayer and Players.LocalPlayer.UserId
	local cap = lo and 300 or 3000
	for _, o in ipairs(M.Others(s, me)) do
		for _, b in ipairs(o.b) do
			if n >= cap then
				break
			end
			local K = Mars.K[b.k]
			mark(b.lng, b.lat, M.COL[b.k] or "94a3b8", 1.1, 0.45, { o = o, b = b, name = K and K[1] or "Command Station" })
		end
	end
	for i, b in ipairs(mb.b) do
		local big = b.k == "ics"
		local sel = V.sel and V.sel.i == i
		mark(b.lng, b.lat, sel and "ffffff" or (M.COL[b.k] or "e2e8f0"), (big and 2.6 or 1.5) + (sel and 0.6 or 0), 0, { i = i, b = b })
	end
	for i = n + 1, #V.pool do
		V.pool[i].Parent = nil
	end
	-- terraform tint and dust haze (web "terra" opacity min(.25, tf/400), "dust" .06 + .3 x storm)
	local tf = Mars.Pct(s)
	local st = M.Storm(now)
	V.terra.Transparency = lo and 1 or (1 - math.min(0.25, tf / 400))
	V.dust.Transparency = lo and 1 or (1 - (0.06 + 0.3 * st))
	local sun = M.P(M.SunLng(now), 0, 1)
	V.vp.LightDirection = -sun
	V.vp.LightColor = Color3.fromHex(st > 0.15 and "e0a070" or "ffe2c4")
	V.cam.CFrame = cam()
	-- base status (web mgHud)
	local L, e = Mars.Life(s), Mars.Eco(s)
	local lines = {
		("🏗️ Buildings %d / %d"):format(#mb.b, Mars.C.max),
		("👩‍🚀 Colonists %d"):format(L.pop),
		("💰 Income %s/day"):format(kit.money(e.day)),
		("🔆 Power %d / %d"):format(e.pw, e.need),
		("🏠 Habitability %s"):format(L.hab > 0 and (math.floor(100 * L.ok / L.hab) .. "%") or "–"),
		("💨 Air %d/%d · 🥫 Food %d/%d · 🧊 Water %d/%d"):format(math.floor(L.cap.air), math.floor(L.hab), math.floor(L.cap.food), math.floor(L.hab), math.floor(L.cap.water), math.floor(L.hab)),
		("🌱 Terraformed %d%%"):format(math.floor(tf)),
		(math.cos(math.rad(math.deg(V.yaw) - M.SunLng(now))) > -0.05 and "☀️ Daytime" or "🌙 Night") .. " · " .. (st > 0.15 and ("🌪️ Dust storm " .. math.floor(st * 100 + 0.5) .. "%") or "Clear sky"),
	}
	for _, b in ipairs(mb.b) do
		if b.k == "solar" then
			table.insert(lines, ("🧹 Panel dust %d%%"):format(math.floor(Mars.DustAvg(s) * 100 + 0.5)))
			break
		end
	end
	if V.pick then
		table.insert(lines, ("👆 Tap the planet to place your %s (tap it again below to cancel)"):format(Mars.K[V.pick][1]))
	end
	V.hud.Text = table.concat(lines, "\n")
end

-- nearest marker within 20 px, else the planet spot under the tap (ray against the sphere)
local function rayAt(px, py)
	local sz = V.vp.AbsoluteSize
	local cf = V.cam.CFrame
	local tanH = math.tan(math.rad(V.cam.FieldOfView) / 2)
	local x = (px - sz.X / 2) / (sz.Y / 2) * tanH
	local y = -(py - sz.Y / 2) / (sz.Y / 2) * tanH
	return cf.Position, cf:VectorToWorldSpace(Vector3.new(x, y, -1)).Unit
end
local function pickMark(px, py)
	local sz = V.vp.AbsoluteSize
	local cf = V.cam.CFrame
	local tanH = math.tan(math.rad(V.cam.FieldOfView) / 2)
	local best, bd = nil, 20
	for _, m in ipairs(V.marks or {}) do
		local lp = cf:PointToObjectSpace(m.pos)
		-- only the near side of the planet
		if lp.Z < -1 and m.pos:Dot(cf.Position - m.pos) > 0 then
			local sx = sz.X / 2 + (lp.X / -lp.Z) / tanH * (sz.Y / 2)
			local sy = sz.Y / 2 - (lp.Y / -lp.Z) / tanH * (sz.Y / 2)
			local d = math.sqrt((sx - px) ^ 2 + (sy - py) ^ 2)
			if d < bd then
				best, bd = m, d
			end
		end
	end
	return best
end
function M.Hit(o, d, r)
	local b = o:Dot(d)
	local c = o:Dot(o) - r * r
	local disc = b * b - c
	if disc < 0 then
		return nil
	end
	local t = -b - math.sqrt(disc)
	return t > 0 and o + d * t or nil
end

-- the card (web mgCard / mgCardO)
local function card(kit)
	local c = V.card
	for _, ch in ipairs(c:GetChildren()) do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
	local m = V.sel
	if not m then
		c.Visible = false
		return
	end
	local n = 0
	local function t(txt, col, size)
		n += 1
		mk("TextLabel", { BackgroundTransparency = 1, Text = txt, TextWrapped = true, TextSize = size or 12, Font = size and Enum.Font.GothamBold or Enum.Font.Gotham, TextColor3 = Color3.fromHex(col or "e5e7eb"), TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, c)
	end
	local function b(txt, col, fn)
		n += 1
		local x = mk("TextButton", { Text = txt, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(col), Size = UDim2.new(1, 0, 0, 30), LayoutOrder = n }, c)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, x)
		x.Activated:Connect(fn)
	end
	c.Visible = true
	local bd = m.b
	if m.o then
		t(("%s %s"):format(Mars.K[bd.k] and Mars.K[bd.k][2] or "🛰️", m.name), "ffffff", 14)
		t(m.o.c .. (m.o.n ~= "" and (" · " .. m.o.n) or ""), "fdba74")
		t(("%.1f°, %.1f°"):format(tonumber(bd.lat) or 0, tonumber(bd.lng) or 0), "cbd5e1")
		return
	end
	if bd.k == "ics" then
		t("🛰️ Interplanetary Command Station", "c4b5fd", 14)
		t(("Level %d · %.1f°, %.1f°"):format(bd.lv or 1, tonumber(bd.lat) or 0, tonumber(bd.lng) or 0), "cbd5e1")
		t("Upgrade it, send probes and open the galaxy map from the Galaxy app.", "cbd5e1")
		return
	end
	local K = Mars.K[bd.k]
	if not K then
		return
	end
	t(K[2] .. " " .. K[1], "ffffff", 14)
	t(K[4])
	t(("Built %s · %.1f°, %.1f°"):format(tonumber(bd.at) and os.date("%Y-%m-%d", bd.at) or "long ago", tonumber(bd.lat) or 0, tonumber(bd.lng) or 0), "cbd5e1")
	t(("Level %d / %d · output ×%.1f · invested %s · demolish refund %s"):format(bd.lv or 1, Mars.UP.max, Mars.W(bd), kit.money(Mars.Spent(bd)), kit.money(math.floor(Mars.Spent(bd) * Mars.C.refund + 0.5))), "cbd5e1")
	local id = m.i .. "@" .. math.floor(tonumber(bd.at) or 0)
	if (bd.lv or 1) < Mars.UP.max then
		b(("⬆ Upgrade to level %d · %s"):format((bd.lv or 1) + 1, kit.money(Mars.UpCost(bd))), "7c3aed", function()
			kit.act("mars", "up", id)
		end)
	end
	b("🧨 Demolish", "b91c1c", function()
		kit.act("mars", "demo", id)
		V.sel = nil
	end)
end

-- kit = {get = function() return state end, act = act (remote), money = money}
function M.Open(kit)
	M.Close()
	local gui = mk("ScreenGui", { Name = "MeridiaMars", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60 }, Players.LocalPlayer:WaitForChild("PlayerGui"))
	V.gui = gui
	local vp = mk("ViewportFrame", { BackgroundColor3 = Color3.fromHex("05060d"), Size = UDim2.fromScale(1, 1), Ambient = Color3.fromHex("3a2430"), LightColor = Color3.fromHex("ffe2c4") }, gui)
	V.vp = vp
	V.world = mk("WorldModel", {}, vp)
	V.cam = mk("Camera", { FieldOfView = 45 }, vp)
	vp.CurrentCamera = V.cam
	mk("Part", { Shape = Enum.PartType.Ball, Size = Vector3.one * M.R * 2, Anchored = true, Color = Color3.fromHex("c1653a"), Material = Enum.Material.Sand }, V.world)
	V.terra = mk("Part", { Shape = Enum.PartType.Ball, Size = Vector3.one * (M.R * 2 + 0.3), Anchored = true, Color = Color3.fromHex("22c55e"), Material = Enum.Material.SmoothPlastic, Transparency = 1 }, V.world)
	V.dust = mk("Part", { Shape = Enum.PartType.Ball, Size = Vector3.one * (M.R * 2 + 3), Anchored = true, Color = Color3.fromHex("b0602f"), Material = Enum.Material.SmoothPlastic, Transparency = 1 }, V.world)
	-- start over your base (web mgFly)
	local mb = Mars.S(table.clone(kit.get()))
	local b0 = mb.b[1]
	if b0 and tonumber(b0.lng) then
		V.yaw, V.pitch = math.rad(b0.lng), math.rad(b0.lat)
	end
	local top = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 48), Size = UDim2.new(1, -16, 0, 30) }, gui)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, top)
	local function btn(parent, txt, col, fn)
		local x = mk("TextButton", { Text = txt, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(col), Size = UDim2.new(0, 0, 0, 30), AutomaticSize = Enum.AutomaticSize.X }, parent)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, x)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, x)
		x.Activated:Connect(fn)
		return x
	end
	mk("TextLabel", { BackgroundTransparency = 1, Text = "🔴 Mars", TextSize = 18, Font = Enum.Font.GothamBold, TextColor3 = Color3.fromHex("fde68a"), Size = UDim2.new(0, 70, 0, 30) }, top)
	btn(top, "🎯 My base", "c2410c", function()
		local l = Mars.S(table.clone(kit.get())).b[1]
		if l and tonumber(l.lng) then
			V.yaw, V.pitch, V.zoom = math.rad(l.lng), math.rad(l.lat), 2.2
		end
		M.Draw(kit)
	end)
	btn(top, "−", "1f2937", function()
		V.zoom = math.max(0.6, V.zoom / 1.25)
		M.Draw(kit)
	end)
	btn(top, "+", "1f2937", function()
		V.zoom = math.min(5, V.zoom * 1.25)
		M.Draw(kit)
	end)
	btn(top, "× Close", "374151", function()
		M.Close()
	end)
	V.hud = mk("TextLabel", { BackgroundColor3 = Color3.fromHex("120c10"), BackgroundTransparency = 0.38, Position = UDim2.new(0, 8, 0, 86), Size = UDim2.new(0, 260, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextColor3 = Color3.fromHex("fde68a"), TextSize = 12, Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Text = "" }, gui)
	mk("UICorner", { CornerRadius = UDim.new(0, 12) }, V.hud)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, V.hud)
	V.card = mk("Frame", { BackgroundColor3 = Color3.fromHex("120c10"), BackgroundTransparency = 0.18, Position = UDim2.new(1, -8, 0, 86), AnchorPoint = Vector2.new(1, 0), Size = UDim2.new(0, 260, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false }, gui)
	mk("UICorner", { CornerRadius = UDim.new(0, 12) }, V.card)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, V.card)
	mk("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, V.card)
	-- the building bar (web mgBar)
	local bar = mk("ScrollingFrame", { BackgroundColor3 = Color3.fromHex("120c10"), BackgroundTransparency = 0.38, Position = UDim2.new(0, 8, 1, -10), AnchorPoint = Vector2.new(0, 1), Size = UDim2.new(1, -16, 0, 48), CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X, ScrollBarThickness = 3 }, gui)
	mk("UICorner", { CornerRadius = UDim.new(0, 14) }, bar)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 8) }, bar)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, bar)
	local function bars()
		for _, ch in ipairs(bar:GetChildren()) do
			if ch:IsA("TextButton") then
				ch:Destroy()
			end
		end
		local cnt = {}
		for _, b in ipairs(Mars.S(table.clone(kit.get())).b) do
			cnt[b.k] = (cnt[b.k] or 0) + 1
		end
		for _, k in ipairs(Mars.ORDER) do
			local K = Mars.K[k]
			btn(bar, ("%s %s%s · %s"):format(K[2], K[1], cnt[k] and (" ×" .. cnt[k]) or "", kit.money(K[3])), V.pick == k and "c2410c" or "2a1d24", function()
				V.pick = V.pick ~= k and k or nil
				bars()
				M.Draw(kit)
			end)
		end
	end
	V.bars = bars
	bars()
	local drag, moved, last = false, 0, nil
	table.insert(V.conns, vp.InputBegan:Connect(function(io)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			drag, moved, last = true, 0, io.Position
		elseif io.UserInputType == Enum.UserInputType.MouseWheel then
			V.zoom = math.clamp(V.zoom * (io.Position.Z > 0 and 1.15 or 1 / 1.15), 0.6, 5)
			V.cam.CFrame = cam()
		end
	end))
	table.insert(V.conns, UIS.InputChanged:Connect(function(io)
		if drag and last and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
			local d = io.Position - last
			last = io.Position
			moved += math.abs(d.X) + math.abs(d.Y)
			V.yaw -= d.X * 0.006 / V.zoom
			V.pitch = math.clamp(V.pitch + d.Y * 0.006 / V.zoom, -1.4, 1.4)
			V.cam.CFrame = cam()
		end
	end))
	table.insert(V.conns, UIS.InputEnded:Connect(function(io)
		if drag and (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then
			drag = false
			if moved < 6 then
				local p = io.Position - Vector3.new(vp.AbsolutePosition.X, vp.AbsolutePosition.Y, 0)
				if V.pick then
					-- web map click with MG.pick: mbBuild(lng, lat); the server re-checks spot, kind and cash
					local o, d = rayAt(p.X, p.Y)
					local hit = M.Hit(o, d, M.R)
					if hit then
						local lng, lat = M.LL(hit)
						kit.act("mars", "build", ("%s@%.3f,%.3f"):format(V.pick, lng, lat))
						V.pick = nil
						task.delay(0.6, function()
							pcall(bars)
							pcall(M.Draw, kit)
						end)
					end
				else
					V.sel = pickMark(p.X, p.Y)
					card(kit)
				end
				M.Draw(kit)
			end
		end
	end))
	M.Draw(kit)
	-- follow the save and the shared list while open (web mgFxTick / MBO onSnapshot)
	local alive = gui
	task.spawn(function()
		while V.gui == alive do
			task.wait(2)
			if V.gui ~= alive then
				break
			end
			pcall(M.Draw, kit)
			if V.sel and V.sel.i then
				local b = Mars.S(table.clone(kit.get())).b[V.sel.i]
				V.sel = b and { i = V.sel.i, b = b } or nil
				pcall(card, kit)
			end
		end
	end)
end
function M.Close()
	for _, c in ipairs(V.conns) do
		c:Disconnect()
	end
	V.conns = {}
	if V.gui then
		V.gui:Destroy()
	end
	V.gui, V.vp, V.pool, V.marks, V.sel, V.pick = nil, nil, {}, {}, nil, nil
end
return M

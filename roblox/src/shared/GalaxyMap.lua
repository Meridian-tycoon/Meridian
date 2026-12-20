-- 3D galaxy map for the Command Station (web glxOpen / glxDraw / glxProj / glxPick / glxCard / glxMk / glxGate / glxShow).
-- Client only, opened lazily from the Galaxy app. Draws the 150 systems of a galaxy (Shared/Deep.lua D.GAL, ids gi*1000+index, Sol = 0)
-- in a ViewportFrame: star colour by class (web GLXCL), scouted systems bright with a ring (green when surveyed), unscouted dim,
-- outposts (amber cube), alien species (purple ring), the gate system (web glxGate: farthest from the core), probes and ships in flight
-- (lines with a marker at their progress), known routes (faint lines). Drag to rotate, wheel or +/- to zoom, tap a star for its card:
-- the same actions as the Systems list (probe, outpost, send a docked ship), sent through the deep remote, so the server checks
-- everything. Parts are pooled per galaxy (one set, recoloured on refresh); low graphics: no route/flight lines and no glow.
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local Shared = script.Parent
local D = require(Shared:WaitForChild("Deep"))

local M = {}
M.CL = { O = "9bb0ff", B = "aabfff", A = "cad7ff", F = "f8f7ff", G = "fff4ea", K = "ffd2a1", M = "ffad6b" } -- web GLXCL colours
local V = { gi = 1, yaw = 0.6, pitch = 0.55, zoom = 1, f = "all", sel = nil, gui = nil, vp = nil, pool = {}, lines = {}, conns = {} }

local function low()
	local ok, q = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	q = ok and tonumber(q) or 0
	return q >= 1 and q <= 3
end
-- web glxGate: the system farthest from the galactic core is the gate
local GATE = {}
function M.Gate(gi)
	if GATE[gi] then
		return GATE[gi]
	end
	local b, bd = nil, -1
	for _, sy in ipairs(D.GAL[gi] or {}) do
		local d = math.sqrt(sy.x * sy.x + sy.z * sy.z)
		if d > bd then
			b, bd = sy.id, d
		end
	end
	GATE[gi] = b
	return b
end
-- every system of a galaxy, Sol included in the first (web glxGen(0).sys has "0:0")
function M.Systems(gi)
	local out = {}
	if gi == 1 then
		table.insert(out, { id = 0, gi = 1, name = "Sol", cl = "G", x = D.SOL[1], h = D.SOL[2], z = D.SOL[3], d = 0 })
	end
	for _, sy in ipairs(D.GAL[gi] or {}) do
		table.insert(out, sy)
	end
	return out
end
-- web glxShow filter: all / scouted / unscouted / has species
function M.Show(g, sy, f)
	local st = sy.id == 0 and 2 or ((g.sys or {})[tostring(sy.id)] or 0)
	if f == "s" then
		return st > 0
	elseif f == "u" then
		return st == 0
	elseif f == "a" then
		return st > 0 and sy.sp ~= nil
	end
	return true
end
-- position of a system on the map (galaxy units, Y up)
function M.Pos(id)
	if id == 0 then
		return Vector3.new(D.SOL[1], D.SOL[2], D.SOL[3])
	end
	local sy = D.BY[id]
	return sy and Vector3.new(sy.x, sy.h, sy.z) or nil
end
-- flight progress 0..1 (Roblox keeps eta only: fraction from the trip time at the current distance)
function M.Prog(s, k, from, to, eta, now)
	local ok, _, sec = pcall(D.Trip, k, from, to, s)
	sec = ok and tonumber(sec) or 0
	if sec <= 0 then
		return 1
	end
	return math.clamp(1 - ((eta or now) - now) / sec, 0, 1)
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
	local d = 260 / V.zoom
	local cp, sp, cy, sy = math.cos(V.pitch), math.sin(V.pitch), math.cos(V.yaw), math.sin(V.yaw)
	local eye = Vector3.new(d * cp * sy, d * sp, d * cp * cy)
	return CFrame.lookAt(eye, Vector3.zero)
end
local function line(a, b, col, w, tr)
	local p = table.remove(V.free) or mk("Part", { Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Material = Enum.Material.Neon }, V.world)
	local len = (b - a).Magnitude
	p.Shape = Enum.PartType.Block
	p.Size = Vector3.new(w, w, math.max(0.01, len))
	p.CFrame = CFrame.lookAt((a + b) / 2, b)
	p.Color = Color3.fromHex(col)
	p.Transparency = tr or 0.4
	p.Parent = V.world
	table.insert(V.lines, p)
	return p
end

-- redraw the galaxy: stars recoloured from the pool, flights and routes as pooled lines
function M.Draw(kit)
	if not (V.vp and V.vp.Parent) then
		return
	end
	local s = kit.state
	local g = type(s.deep) == "table" and s.deep or {}
	local lo = low()
	V.free = V.free or {}
	for _, p in ipairs(V.lines) do
		p.Parent = nil
		table.insert(V.free, p)
	end
	V.lines = {}
	local list = M.Systems(V.gi)
	local gate = M.Gate(V.gi)
	for i, sy in ipairs(list) do
		local p = V.pool[i]
		if not p then
			p = mk("Part", { Shape = Enum.PartType.Ball, Anchored = true, CanCollide = false, CanTouch = false, CastShadow = false, Material = Enum.Material.Neon }, V.world)
			p.Name = "Star"
			V.pool[i] = p
		end
		local st = sy.id == 0 and 2 or ((g.sys or {})[tostring(sy.id)] or 0)
		local on = M.Show(g, sy, V.f)
		local r = st > 0 and 3.2 or 1.8
		if V.sel == sy.id then
			r += 1.6
		end
		p.Size = Vector3.one * r
		p.Position = Vector3.new(sy.x, sy.h, sy.z)
		p.Color = st > 0 and Color3.fromHex(M.CL[sy.cl] or "ffffff") or Color3.fromHex("94a3b8")
		p.Transparency = on and (st > 0 and 0 or 0.6) or 0.93
		p:SetAttribute("id", sy.id)
		p.Parent = V.world
		-- marks (web glxMk + rings): outpost amber, surveyed green / scouted cyan, species purple, gate blue, selected indigo
		local function ring(col, rr)
			local q = line(p.Position + Vector3.new(-rr, 0, 0), p.Position + Vector3.new(rr, 0, 0), col, 0.5, 0.1)
			q.Size = Vector3.new(0.5, rr * 2, rr * 2)
			q.Shape = Enum.PartType.Cylinder
			q.Material = Enum.Material.Neon
			q.Transparency = 0.75
		end
		if on then
			if (g.op or {})[tostring(sy.id)] then
				line(p.Position + Vector3.new(2.5, 2.5, 0), p.Position + Vector3.new(2.5, 4.5, 0), "f59e0b", 2, 0)
			end
			if st > 0 and sy.sp then
				ring("a855f7", r + 1.6)
			end
			if sy.id == gate then
				ring("38bdf8", r + 2.6)
			end
			if V.sel == sy.id then
				ring("818cf8", r + 3.4)
			end
		end
	end
	for i = #list + 1, #V.pool do
		V.pool[i].Parent = nil
	end
	if not lo then
		local now = os.time()
		local function inG(id)
			return id == 0 and V.gi == 1 or (D.BY[id] and D.BY[id].gi == V.gi)
		end
		-- known routes (web RTS, rt key "a-b")
		for k in pairs(type(g.rt) == "table" and g.rt or {}) do
			local a, b = tostring(k):match("^(%d+)%D+(%d+)$")
			a, b = tonumber(a), tonumber(b)
			if a and b and inG(a) and inG(b) then
				line(M.Pos(a), M.Pos(b), "334155", 0.3, 0.5)
			end
		end
		-- probes in flight from Sol (Roblox keeps no probe origin)
		for _, pr in ipairs(type(g.pr) == "table" and g.pr or {}) do
			local b = M.Pos(tonumber(pr.id) or -1)
			if b and inG(pr.id) and V.gi == 1 then
				line(M.Pos(0), b, "22d3ee", 0.35, 0.5)
			end
		end
		-- ships: in flight a line from -> to with the ship at its progress; docked, a small marker
		for _, sh in ipairs(type(g.ships) == "table" and g.ships or {}) do
			if sh.to ~= nil and sh.from ~= nil and inG(sh.to) and inG(sh.from) then
				local a, b = M.Pos(sh.from), M.Pos(sh.to)
				if a and b then
					line(a, b, "4ade80", 0.35, 0.45)
					local f = M.Prog(s, sh.k, sh.from, sh.to, sh.eta, now)
					local q = line(a:Lerp(b, f), a:Lerp(b, f) + Vector3.new(0, 0.01, 0), "facc15", 2.4, 0)
					q.Size = Vector3.new(2.4, 2.4, 2.4)
				end
			elseif sh.loc ~= nil and inG(sh.loc) then
				local a = M.Pos(sh.loc)
				if a then
					line(a + Vector3.new(-3, 3, 0), a + Vector3.new(-3, 4.5, 0), "4ade80", 1.5, 0)
				end
			end
		end
	end
	V.cam.CFrame = cam()
end

-- web glxProj + glxPick: nearest visible star within 22 px of the tap
local function pick(px, py)
	local sz = V.vp.AbsoluteSize
	local cf = V.cam.CFrame
	local tanH = math.tan(math.rad(V.cam.FieldOfView) / 2)
	local best, bd = nil, 22
	for _, p in ipairs(V.pool) do
		if p.Parent and p.Transparency < 0.9 then
			local lp = cf:PointToObjectSpace(p.Position)
			if lp.Z < -1 then
				local sx = sz.X / 2 + (lp.X / -lp.Z) / tanH * (sz.Y / 2)
				local sy = sz.Y / 2 - (lp.Y / -lp.Z) / tanH * (sz.Y / 2)
				local d = math.sqrt((sx - px) ^ 2 + (sy - py) ^ 2)
				if d < bd then
					best, bd = p:GetAttribute("id"), d
				end
			end
		end
	end
	return best
end

-- the card for the selected system (web glxCard / glxCardX), actions through the deep remote
local function card(kit)
	local c = V.card
	for _, ch in ipairs(c:GetChildren()) do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
	local id = V.sel
	if id == nil then
		c.Visible = false
		return
	end
	c.Visible = true
	local s, T = kit.state, kit.T
	local g = type(s.deep) == "table" and s.deep or {}
	local sy = id == 0 and { id = 0, name = "Sol", cl = "G", d = 0 } or D.BY[id]
	if not sy then
		c.Visible = false
		return
	end
	local st = id == 0 and 2 or ((g.sys or {})[tostring(id)] or 0)
	local n = 0
	local function t(txt, col, size)
		n += 1
		return mk("TextLabel", { BackgroundTransparency = 1, Text = txt, RichText = true, TextWrapped = true, TextSize = size or 12, Font = size and Enum.Font.GothamBold or Enum.Font.Gotham, TextColor3 = col or Color3.fromHex("e2e8f0"), TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, c)
	end
	local row
	local function b(txt, col, fn)
		if not row then
			n += 1
			row = mk("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, c)
			mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6) }, row)
		end
		local x = mk("TextButton", { Text = txt, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromHex(col), Size = UDim2.new(0, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.X }, row)
		mk("UICorner", { CornerRadius = UDim.new(1, 0) }, x)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, x)
		x.Activated:Connect(fn)
	end
	local function act(...)
		kit.act("more", "deep", ...)
		task.delay(0.3, function()
			M.Draw(kit)
			card(kit)
		end)
	end
	t((st > 0 and sy.name or "Unknown system") .. (st > 0 and "" or " (unscouted)"), Color3.new(1, 1, 1), 15)
	t(("Class %s star · %s · %d ly from Sol"):format(sy.cl or "?", D.GLXN[V.gi] or "", sy.d or 0), T.muted)
	if id ~= 0 then
		local u = "<i>Unknown — scout with a probe</i>"
		t("Species: " .. (st > 0 and (sy.sp and ("👽 " .. D.SP[sy.sp].n .. " (" .. D.SP[sy.sp].t .. ")") or "none") or u))
		t("Resources: " .. (st >= 2 and (sy.res .. " · outpost " .. kit.money(D.OpDay(id)) .. "/day") or st == 1 and "<i>Send a second probe to survey</i>" or u))
		if id == M.Gate(V.gi) then
			t("🌀 Gate system of " .. (D.GLXN[V.gi] or ""), Color3.fromHex("38bdf8"))
		end
		local flying
		for _, p in ipairs(g.pr or {}) do
			if p.id == id then
				flying = p
			end
		end
		local op = (g.op or {})[tostring(id)]
		if flying then
			t(("🛰 Probe arrives in %.1f days"):format(math.max(0, (flying.due - os.time()) / 86400)), Color3.fromHex("a5b4fc"))
		elseif st < 2 and (tonumber(g.lv) or 0) > 0 then
			b(("🛰 Send probe · %s"):format(kit.money(D.PrbCost())), "4338ca", function()
				act("probe", id)
			end)
		elseif not op then
			b(("🏗 Build outpost · %s"):format(kit.money(D.OP.cost)), "b45309", function()
				act("op", id)
			end)
		else
			t("🏗 Your outpost · paid " .. kit.money(op.paid or 0), Color3.fromHex("f59e0b"))
		end
	end
	-- docked ships can be sent here (web shpPick)
	if st >= 1 then
		for _, sh in ipairs(g.ships or {}) do
			if sh.to == nil and sh.loc ~= id then
				local okT, fu, sec = pcall(D.Trip, sh.k, sh.loc, id, s)
				if okT then
					b(("🚀 %s · fuel %s · %.1f d"):format(sh.n, kit.money(fu), (tonumber(sec) or 0) / 86400), "15803d", function()
						act("send", sh.id, id)
					end)
				end
			end
		end
	end
end

-- open the map (kit = the phone app kit: state, act, money, T, repaint)
function M.Open(kit)
	if V.gui then
		V.gui:Destroy()
	end
	for _, c in ipairs(V.conns) do
		c:Disconnect()
	end
	V.conns, V.pool, V.lines, V.free = {}, {}, {}, {}
	local g = type(kit.state.deep) == "table" and kit.state.deep or {}
	V.gi = math.clamp(V.gi, 1, math.max(1, g.gx or 1))
	local gui = mk("ScreenGui", { Name = "MeridiaGalaxy", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60 }, Players.LocalPlayer:WaitForChild("PlayerGui"))
	V.gui = gui
	local vp = mk("ViewportFrame", { BackgroundColor3 = Color3.fromHex("03040a"), Size = UDim2.fromScale(1, 1), Ambient = Color3.new(1, 1, 1), LightColor = Color3.new(1, 1, 1) }, gui)
	V.vp = vp
	V.world = mk("WorldModel", {}, vp)
	V.cam = mk("Camera", { FieldOfView = 50 }, vp)
	vp.CurrentCamera = V.cam
	local bar = mk("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 48), Size = UDim2.new(1, -16, 0, 30), AutomaticSize = Enum.AutomaticSize.Y }, gui)
	mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 6) }, bar)
	local function btn(txt, fn, on)
		local x = mk("TextButton", { Text = txt, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.fromHex("e2e8f0"), BackgroundColor3 = Color3.fromHex(on and "312e81" or "0f172a"), Size = UDim2.new(0, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.X }, bar)
		mk("UICorner", { CornerRadius = UDim.new(0, 8) }, x)
		mk("UIStroke", { Color = Color3.fromHex(on and "818cf8" or "334155") }, x)
		mk("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, x)
		x.Activated:Connect(fn)
		return x
	end
	V.card = mk("Frame", { BackgroundColor3 = Color3.fromHex("0f172a"), BackgroundTransparency = 0.06, Position = UDim2.new(0, 8, 1, -8), AnchorPoint = Vector2.new(0, 1), Size = UDim2.new(0, 340, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false }, gui)
	mk("UICorner", { CornerRadius = UDim.new(0, 12) }, V.card)
	mk("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, V.card)
	mk("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, V.card)
	mk("TextLabel", { BackgroundTransparency = 1, Text = "Drag to rotate · wheel or −/+ to zoom · tap a star", TextSize = 11, Font = Enum.Font.Gotham, TextColor3 = Color3.fromHex("64748b"), AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -10, 1, -10), Size = UDim2.new(0, 300, 0, 16), TextXAlignment = Enum.TextXAlignment.Right }, gui)
	local function bars()
		for _, ch in ipairs(bar:GetChildren()) do
			if ch:IsA("GuiObject") then
				ch:Destroy()
			end
		end
		btn("× Close", function()
			M.Close()
		end)
		btn("Recenter", function()
			V.yaw, V.pitch, V.zoom = 0.6, 0.55, 1
			M.Draw(kit)
		end)
		btn("−", function()
			V.zoom = math.max(0.4, V.zoom / 1.25)
			M.Draw(kit)
		end)
		btn("+", function()
			V.zoom = math.min(6, V.zoom * 1.25)
			M.Draw(kit)
		end)
		for gi, nm in ipairs(D.GLXN) do
			local reached = gi <= (g.gx or 1)
			btn((reached and "" or "🔒 ") .. nm, function()
				if not reached then
					return
				end
				V.gi, V.sel = gi, nil
				bars()
				card(kit)
				M.Draw(kit)
			end, V.gi == gi)
		end
		for _, f in ipairs({ { "all", "All systems" }, { "s", "Scouted" }, { "u", "Unscouted" }, { "a", "Has species" } }) do
			btn(f[2], function()
				V.f = f[1]
				bars()
				M.Draw(kit)
			end, V.f == f[1])
		end
	end
	bars()
	local drag, moved, last = false, 0, nil
	table.insert(V.conns, vp.InputBegan:Connect(function(io)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			drag, moved, last = true, 0, io.Position
		elseif io.UserInputType == Enum.UserInputType.MouseWheel then
			V.zoom = math.clamp(V.zoom * (io.Position.Z > 0 and 1.15 or 1 / 1.15), 0.4, 6)
			M.Draw(kit)
		end
	end))
	table.insert(V.conns, UIS.InputChanged:Connect(function(io)
		if drag and last and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
			local d = io.Position - last
			last = io.Position
			moved += math.abs(d.X) + math.abs(d.Y)
			V.yaw -= d.X * 0.008
			V.pitch = math.clamp(V.pitch + d.Y * 0.008, -1.5, 1.5)
			V.cam.CFrame = cam()
		end
	end))
	table.insert(V.conns, UIS.InputEnded:Connect(function(io)
		if drag and (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then
			drag = false
			if moved < 6 then
				local p = io.Position - Vector3.new(vp.AbsolutePosition.X, vp.AbsolutePosition.Y, 0)
				V.sel = pick(p.X, p.Y)
				card(kit)
				M.Draw(kit)
			end
		end
	end))
	M.Draw(kit)
	card(kit)
	-- the Galaxy app calls this on every repaint while the map is open, so the map follows the save
	D.gmap = function(k)
		if V.gui and type(k) == "table" and type(k.state) == "table" then
			kit.state = k.state
			pcall(M.Draw, kit)
			pcall(card, kit)
		end
	end
end
function M.Close()
	D.gmap = nil
	for _, c in ipairs(V.conns) do
		c:Disconnect()
	end
	V.conns = {}
	if V.gui then
		V.gui:Destroy()
	end
	V.gui, V.vp, V.pool, V.lines, V.free = nil, nil, {}, {}, {}
end
return M

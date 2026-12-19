-- Walk-in 3D military base compound (web build.mbase 3177, mbaModel 15744, MBA_HALF 15743).
-- Client only and view only: it reads s.mbase = {cty, lat, lon, km, near, sz, cap, pl, b, at}, never writes the save and
-- sends nothing to the server. The compound is built locally at its own ORIGIN (far from the globe, the Interior rooms
-- and the CityWorld districts), the character walks in like an Interior room, and Exit destroys everything.
-- PR 1 of 4 (roblox-plan/military-units.md): ground, ring road, access road, fence, gate, 4 watchtowers, Command Post.
-- PR 2: the seven base buildings (BaseModels.lua) on their pads, scaffolding and countdown labels while being built,
-- rebuilt only when BV.Sig changes. Unit models (PR 3) and the globe pin (PR 4) come later; part budget 1,500 for all four.
local BV = {}

-- web MBA_HALF: half-width of the fenced compound in metres, by land size (web default 80)
BV.HALF = { Small = 70, Medium = 95, Large = 125, Vast = 150 }
BV.SC = 3.5 -- studs per web metre: the same scale as the Interior rooms (export_interiors: 1 web unit = 3.5 studs)
BV.O = { 0, 1500, 30000 } -- origin (studs). Interior rooms sit at (0, 1500, 9000), CityWorld districts at y 0, x/z >= 10000
BV.CAP = 600 -- parts this PR may build at most (Vast, full detail)
BV.APRON = 34 -- metres of open ground outside the fence (the access road runs H+20 m out of the gate)

-- web colours (build.mbase): only plain olive, grey, concrete and tarmac; no insignia
local COL = {
	D = "6b7d5a", fe = "9aa3ad", con = "a8a29e", ol = "4d5d3a", dk = "2f3640", wh = "e5e7eb", rd = "b91c1c",
	tar = "3f4247", sand = "c8b27a", pav = "7d8086", ln = "f1f1e6", rf = "55606b", win = "5d7a96", door = "3b3f45",
	lamp = "fff6d6", flag = "1f6f3f",
}

function BV.Half(sz)
	return BV.HALF[sz] or 80
end

-- graphics trim, like the web's m.low (S.set.gfx === "low"). Roblox saves have no gfx setting yet, so the player's own
-- Roblox graphics quality (levels 1-3) also counts as low.
function BV.Low(s)
	if type(s) == "table" and type(s.set) == "table" and s.set.gfx == "low" then
		return true
	end
	local ok, low = pcall(function()
		local q = UserSettings():GetService("UserGameSettings").SavedQualityLevel
		return q ~= Enum.SavedQualitySetting.Automatic and q.Value <= 3
	end)
	return ok and low == true
end

-- Pure layout in web metres, relative to the compound centre: { w, h, d, x, y (bottom), z, colour, solid, kind }.
-- kind: nil box, "cyl" upright cylinder, "neon" lamp, "glass" see-through fence panel, "wall" invisible boundary.
-- The box helper matches the web's box(w,h,d,x,y,z): y is the bottom of the box.
function BV.Layout(sz, low)
	local H = BV.Half(sz)
	local P = {}
	local function bx(w, h, d, x, y, z, c, solid, kind)
		table.insert(P, { w, h, d, x, y, z, c, solid == true, kind })
	end
	-- ground (solid) with an apron outside the fence, and invisible walls round the apron so nobody walks off the edge
	local G = H + BV.APRON
	bx(2 * G, 1, 2 * G, 0, -0.8, 0, COL.D, true)
	for _, w in ipairs({ { 2 * G, 1, 0, -G }, { 2 * G, 1, 0, G }, { 1, 2 * G, -G, 0 }, { 1, 2 * G, G, 0 } }) do
		bx(w[1], 12, w[2], w[3], 0, w[4], COL.D, true, "wall")
	end
	-- ring road and the access road out through the gate (web: R = H-7, 6 m wide; access 8 m wide, H+20 long)
	local R = H - 7
	for _, r in ipairs({ { 2 * R + 6, 6, 0, -R }, { 2 * R + 6, 6, 0, R }, { 6, 2 * R, -R, 0 }, { 6, 2 * R, R, 0 } }) do
		bx(r[1], 0.24, r[2], r[3], 0, r[4], COL.tar)
	end
	bx(8, 0.25, H + 20, 0, 0, H / 2 + 10, COL.tar)
	if not low then
		-- centre-line dashes (web every 8 m; every 16 m here to save parts)
		for i = -R + 4, R - 4, 16 do
			bx(2.4, 0.05, 0.2, i, 0.24, -R, COL.ln)
			bx(2.4, 0.05, 0.2, i, 0.24, R, COL.ln)
			bx(0.2, 0.05, 2.4, -R, 0.24, i, COL.ln)
			bx(0.2, 0.05, 2.4, R, 0.24, i, COL.ln)
		end
		for z = 14, H + 18, 16 do
			bx(0.2, 0.05, 2.4, 0, 0.25, z, COL.ln)
		end
	end
	-- fence: posts (web every 8 m, lo 16; here 16 / 32), rails, and a solid see-through mesh panel per side; gate gap |x| < 6
	local st = low and 32 or 16
	local n = math.floor(2 * H / st)
	for j = 1, n - 1 do -- corners are the watchtowers
		local i = -H + j * (2 * H / n)
		for _, q in ipairs({ { i, -H }, { i, H }, { -H, i }, { H, i } }) do
			if not (q[2] == H and math.abs(q[1]) < 6) then
				bx(0.25, 3.2, 0.25, q[1], 0, q[2], COL.fe)
			end
		end
	end
	for _, y in ipairs(low and { 2.6 } or { 1, 2.6, 3.2 }) do
		local c, t = y > 3 and COL.dk or COL.fe, y > 3 and 0.2 or 0.12
		bx(2 * H, t, t, 0, y, -H, c)
		bx(t, t, 2 * H, -H, y, 0, c)
		bx(t, t, 2 * H, H, y, 0, c)
		bx(H - 6, t, t, -(H + 6) / 2, y, H, c)
		bx(H - 6, t, t, (H + 6) / 2, y, H, c)
	end
	for _, f in ipairs({ { 2 * H, 0.1, 0, -H }, { 0.1, 2 * H, -H, 0 }, { 0.1, 2 * H, H, 0 }, { H - 6, 0.1, -(H + 6) / 2, H }, { H - 6, 0.1, (H + 6) / 2, H } }) do
		bx(f[1], 3.2, f[2], f[3], 0, f[4], COL.fe, true, "glass")
	end
	-- corner watchtowers: 4 legs, platform, sandbag walls and posts (full detail), roof, searchlight
	for _, c in ipairs({ { -H, -H }, { H, -H }, { -H, H }, { H, H } }) do
		local x, z = c[1], c[2]
		for _, a in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
			bx(0.3, 9, 0.3, x + a[1] * 1.3, 0, z + a[2] * 1.3, COL.ol)
		end
		bx(3.6, 0.3, 3.6, x, 9, z, COL.con)
		if not low then
			bx(3.6, 1.1, 0.2, x, 9.3, z - 1.7, COL.sand)
			bx(3.6, 1.1, 0.2, x, 9.3, z + 1.7, COL.sand)
			bx(0.2, 1.1, 3.6, x - 1.7, 9.3, z, COL.sand)
			bx(0.2, 1.1, 3.6, x + 1.7, 9.3, z, COL.sand)
			for _, a in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
				bx(0.15, 2, 0.15, x + a[1] * 1.6, 10.4, z + a[2] * 1.6, COL.ol)
			end
		end
		bx(4, 0.35, 4, x, 12.4, z, COL.rf)
		bx(0.7, 0.5, 0.7, x - math.sign(x) * 1.3, 12.75, z - math.sign(z) * 1.3, COL.lamp, false, "neon")
	end
	-- floodlights along the fence (full detail): pole and lamp head
	local function flood(x, z, h)
		bx(0.25, h, 0.25, x, 0, z, COL.fe, false, "cyl")
		bx(1.4, 0.45, 0.5, x, h, z, COL.lamp, false, "neon")
	end
	if not low then
		for i = -H + H / 2, H - 1, H / 2 do
			for _, q in ipairs({ { i, -H + 2 }, { -H + 2, i }, { H - 2, i } }) do
				flood(q[1], q[2], 9)
			end
		end
	end
	-- plain flags (no insignia): pole and cloth
	local function flag(x, z, h)
		bx(0.16, h, 0.16, x, 0, z, COL.fe, false, "cyl")
		bx(2.4, 1.5, 0.05, x + 1.2, h - 1.55, z, COL.flag)
	end
	-- sandbag arc: a few short segments (web 8 bags x 2 layers)
	local function sbag(x, z, r, a0, a1)
		local k = low and 3 or 5
		for i = 0, k do
			local a = a0 + (a1 - a0) * i / k
			bx(1.6, 0.9, 0.55, x + math.sin(a) * r, 0, z + math.cos(a) * r, COL.sand, true)
		end
	end
	-- gate: guard house, boom barrier, lights, flags, sandbags, jersey barriers
	bx(3, 3.4, 3, -8, 0, H - 1, COL.con, true)
	bx(3.4, 0.4, 3.4, -8, 3.4, H - 1, COL.rf)
	bx(2.6, 1, 0.15, -8, 1.4, H + 0.55, COL.win)
	bx(0.3, 1.2, 0.3, 4.2, 0, H, COL.rd)
	for i = 0, 3 do
		bx(0.9, 0.25, 0.25, 3.5 - i * 0.9 - 0.45, 1.1, H, i % 2 == 1 and COL.rd or COL.wh)
	end
	for _, s in ipairs({ -1, 1 }) do
		flood(s * 6.5, H - 3, 8)
		flag(s * 11, H - 2, 9)
		sbag(s * 7, H + 4, 2.2, s < 0 and -0.5 or -0.5 + math.pi, s < 0 and 1.8 or 1.8 + math.pi)
	end
	if not low then
		for _, q in ipairs({ { -2.2, H + 10 }, { 2.2, H + 15 }, { -2.2, H + 20 } }) do
			bx(3, 0.9, 0.6, q[1], 0, q[2], COL.con, true)
		end
	end
	-- Command Post (web bldg(0,0,18,14,7,con,dk)) on a parade ground, with antennas, flags and a sandbag arc
	bx(30, 0.22, 10, 0, 0, 12, COL.pav)
	do
		local x, z, w, d, h = 0, 0, 18, 14, 7
		bx(w, h, d, x, 0, z, COL.con, true)
		bx(w + 0.6, 0.5, d + 0.6, x, h, z, COL.dk)
		local nf, nw = math.max(1, math.floor(h / 3.4 + 0.5)), math.max(1, math.floor(w / 3.6))
		for f = 0, nf - 1 do
			for j = 0, nw - 1 do
				local wx = x - w / 2 + (j + 0.5) * w / nw
				if not (f == 0 and math.abs(wx - x) < 1.8) then
					for _, s in ipairs(low and { 1 } or { 1, -1 }) do
						bx(1.4, 1.1, 0.15, wx, f * 3.4 + 1.1, z + s * (d / 2 + 0.05), COL.win)
					end
				end
			end
		end
		bx(1.8, 2.3, 0.15, x, 0, z + d / 2 + 0.06, COL.door)
		bx(2.8, 0.2, 1.3, x, 2.5, z + d / 2 + 0.65, COL.dk)
		bx(0.4, 0.4, 0.3, x, 2.75, z + d / 2 + 0.2, COL.lamp, false, "neon")
		if not low then
			bx(1.8, 0.9, 1.3, x - w / 4, h + 0.5, z, COL.fe)
			bx(0.6, 1.3, 0.6, x + w / 4, h + 0.5, z - d / 5, COL.fe)
			bx(0.5, 0.3, 0.5, x + w / 4, h + 1.8, z - d / 5, COL.dk)
		end
	end
	bx(0.3, 9, 0.3, 6, 7.5, 4, COL.fe)
	bx(0.2, 5, 0.2, -6, 7.5, -4, COL.fe)
	if not low then
		bx(3, 0.15, 0.15, -6, 11.5, -4, COL.fe)
	end
	for _, x in ipairs({ -4, 0, 4 }) do
		flag(x, 15.5, low and 8 or (x ~= 0 and 9 or 11))
	end
	sbag(0, 7, 4.2, -1.2, 1.2)
	return P, H
end

-- Where the character appears (web metres): on the access road just inside the gate, facing the Command Post.
function BV.Spawn(sz)
	local H = BV.Half(sz)
	return { 0, 0, H - 12 }, { 0, 0, 0 }
end

-- Server time for the build timers and finish checks, so the view agrees with the server's Office.BaseTick
-- (workspace:GetServerTimeNow(), as Main.client uses for server time); os.time() if it is unavailable (tests inject a clock).
function BV.Now()
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	if ok and type(t) == "number" and t == t then
		return t
	end
	return os.time()
end

-- Can the player visit right now? Pure apart from BV.Busy (another Interior room open).
BV.Busy = function()
	local ok, I = pcall(function()
		return require(script.Parent:WaitForChild("Interior"))
	end)
	return ok and I.InRoom ~= nil and I.InRoom() == true
end
function BV.Can(s, now)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" then
		return false, "You have no military base yet"
	end
	local tr = s.trip
	if type(tr) == "table" and (tonumber(tr.arr) or 0) > (now or BV.Now()) then
		return false, "You're travelling. Visit the base once you land"
	end
	if BV.Busy() then
		return false, "Leave this room first, then visit the base"
	end
	return true
end

local cur = nil -- { model, back, light, zoom, s, sig, sz, bld, labels, th }
function BV.Active()
	return cur ~= nil
end

-- One part tuple (web metres, see BV.Layout / BaseModels) -> an anchored Part under parent.
local function mk(p, parent, O, SC)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	part.Size = Vector3.new(p[1] * SC, p[2] * SC, p[3] * SC)
	local pos = O + Vector3.new(p[4] * SC, (p[5] + p[2] / 2) * SC, p[6] * SC)
	local cf = CFrame.new(pos)
	if p[10] then
		cf = cf * CFrame.Angles(p[10][1], p[10][2], p[10][3])
	end
	if p[9] == "cyl" then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(p[2] * SC, p[1] * SC, p[1] * SC)
		cf = cf * CFrame.Angles(0, 0, math.pi / 2)
	elseif p[9] == "xcyl" then
		part.Shape = Enum.PartType.Cylinder -- Roblox cylinders lie along x already
	elseif p[9] == "ball" then
		part.Shape = Enum.PartType.Ball
	end
	part.CFrame = cf
	part.Color = Color3.fromHex(p[7])
	part.Material = p[9] == "neon" and Enum.Material.Neon or (p[7] == COL.D and Enum.Material.Grass or Enum.Material.SmoothPlastic)
	part.Transparency = p[9] == "wall" and 1 or (p[9] == "glass" and 0.75 or 0)
	part.CanCollide = p[8]
	part.Parent = parent
	return part
end

-- The seven base buildings (PR 2; models and pad layout in BaseModels.lua, web build.mbase B{}).
local BMmod = nil
local function BM()
	BMmod = BMmod or require(script.Parent:WaitForChild("BaseModels"))
	return BMmod
end
BV.CAPB = 700 -- parts the buildings may add at most (all seven at level 10, Vast, full detail)

-- Rebuild key (web mbaSig): land size, graphics trim, each building's shown level and whether it is being built.
function BV.Sig(s, now)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" then
		return ""
	end
	return BM().Sig(m, now or BV.Now(), BV.Low(s))
end

-- Builds the buildings into a new Model "Buildings" (not parented). Returns model, part count and the timer labels
-- { k, label } of the builds in progress (a BillboardGui over the scaffolding, counting down from b.to; no server calls),
-- and the part tuples (web metres, for BV.Unstick).
function BV.Buildings(s, now)
	now = now or BV.Now()
	local m = s.mbase
	local low = BV.Low(s)
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local P, L = BM().Layout(m, BV.Half(m.sz), now, low)
	local model = Instance.new("Model")
	model.Name = "Buildings"
	for _, p in ipairs(P) do
		mk(p, model, O, SC)
	end
	local labels = {}
	for _, l in ipairs(L) do
		local a = Instance.new("Part")
		a.Name = "Timer"
		a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch = true, false, false, false
		a.Transparency = 1
		a.Size = Vector3.new(1, 1, 1)
		a.CFrame = CFrame.new(O + Vector3.new(l[2] * SC, l[3] * SC, l[4] * SC))
		local g = Instance.new("BillboardGui")
		g.Size = UDim2.fromOffset(200, 46)
		g.AlwaysOnTop = true
		g.MaxDistance = 400
		g.Adornee = a
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundColor3 = Color3.fromHex("111b2e")
		t.BackgroundTransparency = 0.2
		t.TextColor3 = Color3.fromHex("f59e0b")
		t.Font = Enum.Font.GothamBold
		t.TextSize = 15
		t.Text = BM().Timer(l[1], m.b[l[1]], now)
		t.Parent = g
		g.Parent = a
		a.Parent = model
		table.insert(labels, { k = l[1], label = t })
	end
	return model, #P + #L, labels, P
end

-- Builds the compound and its buildings into a new Model (not parented). Returns model, spawn position, part count,
-- the Buildings model and the timer labels.
function BV.Build(s, now)
	local m = s.mbase
	local low = BV.Low(s)
	local L = BV.Layout(m.sz, low)
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local model = Instance.new("Model")
	model.Name = "MeridiaBase"
	local cnt = 0
	for _, p in ipairs(L) do
		mk(p, model, O, SC)
		cnt += 1
	end
	local bld, nb, labels = BV.Buildings(s, now)
	bld.Parent = model
	cnt += nb
	-- "Leave the base" at the gate: the client's room handler (Interior.OnUse "exit") takes the player back
	local H = BV.Half(m.sz)
	local a = Instance.new("Part")
	a.Name = "Use"
	a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch = true, false, false, false
	a.Transparency = 1
	a.Size = Vector3.new(1, 1, 1)
	a.CFrame = CFrame.new(O + Vector3.new(0, 3, (H - 4) * SC))
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Use"
	pp.ObjectText = "🚪 Leave the base"
	pp.KeyboardKeyCode = Enum.KeyCode.E
	pp.HoldDuration = 0
	pp.RequiresLineOfSight = false
	pp.MaxActivationDistance = 12
	pp.Parent = a
	pp.Triggered:Connect(function()
		BV.Leave()
	end)
	a.Parent = model
	cnt += 1
	local sp = BV.Spawn(m.sz)
	return model, O + Vector3.new(sp[1] * SC, 0, sp[3] * SC), cnt, bld, labels
end

-- Leave through the client's room handler (Interior.OnUse "exit": Interior.Exit, the room bar hidden, the HUD back), or
-- straight through BV.Exit if the client has not set one (or its handler left the base open).
function BV.Leave()
	local ok, I = pcall(function()
		return require(script.Parent:WaitForChild("Interior"))
	end)
	if ok and type(I) == "table" and I.OnUse then
		I.OnUse("exit", "🚪 Leave the base")
	end
	if cur then
		BV.Exit()
	end
end
BV.Toast = nil -- set by the client: function(msg) shows a short toast

local function controls(on)
	pcall(function()
		local pm = require(game:GetService("Players").LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
		local c = pm:GetControls()
		if on then
			c:Enable()
		else
			c:Disable()
		end
	end)
end

-- Same as Interior.Enter: save where the character was, build, move in, walking on. Reads s only.
function BV.Enter(s)
	local ok, why = BV.Can(s)
	if not ok then
		return false, why
	end
	if cur then
		BV.Exit()
	end
	local Players, Lighting = game:GetService("Players"), game:GetService("Lighting")
	local plr = Players.LocalPlayer
	local ch = plr.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum) then
		return false, "Your character hasn't loaded yet. Try again in a moment"
	end
	local now = BV.Now()
	local model, spawn, _, bld, labels = BV.Build(s, now)
	model.Parent = workspace
	cur = {
		model = model,
		back = hrp.CFrame,
		light = { Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd },
		zoom = { plr.CameraMaxZoomDistance, plr.CameraMinZoomDistance },
		s = s,
		sig = BV.Sig(s, now),
		sz = s.mbase.sz,
		bld = bld,
		labels = labels,
	}
	-- one loop while inside: once a second, count the timers down and swap a finished build to its model (no per-frame work)
	local c = cur
	c.th = task.spawn(function()
		while cur == c do
			task.wait(1)
			if cur ~= c then
				break
			end
			pcall(BV.Tick, BV.Now()) -- an error in one tick must not kill the timer thread
		end
	end)
	Lighting.Ambient = Color3.fromRGB(150, 150, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(170, 170, 170)
	Lighting.Brightness = 2
	Lighting.ClockTime = 12
	Lighting.FogEnd = 100000
	plr.CameraMaxZoomDistance = 40
	plr.CameraMinZoomDistance = 0.5
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(spawn + Vector3.new(0, 4, 0), spawn + Vector3.new(0, 4, -10))
	hrp.Anchored = false
	hum.PlatformStand = false
	hum.Sit = false
	if hum.WalkSpeed < 8 then
		hum.WalkSpeed = 16
	end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.CameraSubject = hum
	controls(true)
	return true
end

-- Same as Interior.Exit: character back where it was, lighting and zoom restored, everything built is destroyed.
function BV.Exit()
	if not cur then
		return
	end
	local c = cur
	cur = nil
	if c.th then
		pcall(task.cancel, c.th)
		c.th = nil
	end
	local plr = game:GetService("Players").LocalPlayer
	local Lighting = game:GetService("Lighting")
	local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
	if hrp then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = c.back
	end
	Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = table.unpack(c.light)
	plr.CameraMaxZoomDistance, plr.CameraMinZoomDistance = c.zoom[1], c.zoom[2]
	c.model:Destroy()
	workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	controls(false)
end

-- The character's HumanoidRootPart, or nil.
local function root()
	local ch = game:GetService("Players").LocalPlayer.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- Puts the character at BV.Spawn the way Enter does: 4 studs up, facing the Command Post.
local function toSpawn(sz)
	local hrp = root()
	if not hrp then
		return
	end
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local sp = BV.Spawn(sz)
	local p = O + Vector3.new(sp[1] * SC, 4, sp[3] * SC)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(p, p + Vector3.new(0, 0, -10))
end

-- The character's body around the HumanoidRootPart centre, in studs: half-width (plus a small margin) and how far the
-- body reaches down (feet: R15 hip height + half the root) and up. A part counts only if it cuts into this box, so
-- standing on top of a part (feet at its top) or brushing a wall that did not move does not count.
BV.BODY = { r = 0.4, margin = 0.1, down = 2.5, up = 2 }
BV.LIFT = 3 -- studs from a top surface up to the root centre when the character is lifted onto it

-- Pure: is a character whose root is at pos (studs, world) inside a solid part of P (part tuples in web metres, relative
-- to the compound centre, as BaseModels.Layout returns them)? Returns nil if it is clear; else the free root position,
-- lifted onto the tallest solid part it is in (+ BV.LIFT), again while that spot is inside another part; or "spawn" if
-- no free spot is found within 6 lifts.
function BV.Unstick(P, pos)
	local SC, O = BV.SC, BV.O
	local B = BV.BODY
	local r = B.r + B.margin
	local function over(x, y, z)
		local top = nil
		for _, p in ipairs(P) do
			if p[8] then
				local x0, x1, y0, y1, z0, z1 = BM().PartBox(p)
				x0, x1 = O[1] + x0 * SC, O[1] + x1 * SC
				y0, y1 = O[2] + y0 * SC, O[2] + y1 * SC
				z0, z1 = O[3] + z0 * SC, O[3] + z1 * SC
				if x + r > x0 and x - r < x1 and z + r > z0 and z - r < z1 and y - B.down < y1 - 0.05 and y + B.up > y0 then
					top = math.max(top or -math.huge, y1)
				end
			end
		end
		return top
	end
	local x, y, z = pos.X, pos.Y, pos.Z
	local top = over(x, y, z)
	if not top then
		return nil
	end
	for _ = 1, 6 do
		y = top + BV.LIFT
		top = over(x, y, z)
		if not top then
			return Vector3.new(x, y, z)
		end
	end
	return "spawn"
end

-- After the buildings were rebuilt: move the character out if it now stands inside one of the new solid parts.
local function unstick(P, sz)
	local hrp = root()
	if not hrp then
		return
	end
	local to = BV.Unstick(P, hrp.CFrame.Position)
	if to == "spawn" then
		toSpawn(sz)
	elseif to then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(to) * hrp.CFrame.Rotation
	end
end

-- New state from the server (Main.client's State handler) or the 1-second loop: rebuild only if BV.Sig changed. Only the
-- buildings are rebuilt; a different land size rebuilds the whole compound in place and moves the character to the new
-- spawn. After a rebuild a character caught inside a new solid part is lifted out (BV.Unstick). If the base is gone from
-- the save, the visit ends (BV.Leave) with a toast. Returns true if anything was rebuilt.
function BV.Sync(s, now)
	if not cur or type(s) ~= "table" then
		return false
	end
	if type(s.mbase) ~= "table" then
		BV.Leave()
		if BV.Toast then
			pcall(BV.Toast, "Your military base is gone, so you've left it")
		end
		return false
	end
	now = now or BV.Now()
	cur.s = s
	local sig = BV.Sig(s, now)
	if sig == cur.sig then
		return false
	end
	cur.sig = sig
	if s.mbase.sz ~= cur.sz then
		local model, _, _, bld, labels = BV.Build(s, now)
		model.Parent = workspace
		cur.model:Destroy()
		cur.model, cur.bld, cur.labels, cur.sz = model, bld, labels, s.mbase.sz
		toSpawn(s.mbase.sz)
	else
		cur.bld:Destroy()
		local bld, _, labels, P = BV.Buildings(s, now)
		bld.Parent = cur.model
		cur.bld, cur.labels = bld, labels
		unstick(P, s.mbase.sz)
	end
	return true
end

-- Once a second while inside: rebuild if a build finished (Sync), then refresh every timer label from the saved b.to.
function BV.Tick(now)
	if not cur then
		return
	end
	now = now or BV.Now()
	BV.Sync(cur.s, now)
	if not cur then
		return
	end
	local b = cur.s.mbase.b or {}
	for _, l in ipairs(cur.labels) do
		l.label.Text = BM().Timer(l.k, b[l.k], now)
	end
end

return BV

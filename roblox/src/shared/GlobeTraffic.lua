-- Planes between big cities and ships on ocean lanes over the globe, like the web drawTraffic(): fixed loops, so they are
-- always somewhere. Decoration only, client only. Moved here from Main.client (2026-12-22) with the Blender-built models:
-- three planes and three ships (roblox/tools/blender/build_globe.py), each one MeshPart, with a faint trail behind it.
-- Until those are ready, or on a device that can't build meshes, the simple part models fly the same loops.
local GT = {}
local Config = require(script.Parent:WaitForChild("Config"))

-- each lane = model, { lat, lon, lat, lon, ... } round the coasts (the straight lines used before went over land)
GT.LANES = {
	{ "g_box", { 40.4, -73.6, 40, -68, 43, -48, 49.3, -7, 49.9, -3, 50.7, 1, 51.6, 1.8 } }, -- New York - London
	{ "g_box", { 33.5, -118.6, 34, -121.5, 41, -150, 42, -180, 38, 155, 34.7, 140.4 } }, -- Los Angeles - Tokyo
	{ "g_box", { 31, 122.8, 27.5, 122, 23.5, 118.8, 21, 115, 12, 111, 6, 106.5, 1.6, 104.8 } }, -- Shanghai - Singapore
	{ "g_tank", { 1.15, 103.5, 2.8, 100.9, 6.2, 97.5, 6.3, 94.5, 5.3, 80.5, 7.5, 75, 17, 65, 24.5, 59.5, 25.3, 57.4, 26.5, 56.6, 25.7, 55 } }, -- Singapore - Dubai
	{ "g_tank", { 25.7, 55, 26.5, 56.6, 25.3, 57.4, 24.5, 59.5, 21.5, 60.5, 16.5, 57.5, 14, 52, 12.2, 45, 12.6, 43.3, 15.5, 41.3, 21, 38, 27.3, 34.3, 27.9, 33.8, 28.9, 32.9, 29.7, 32.5, 31.7, 32.4, 33.8, 27, 35.5, 18, 37.4, 11, 37.4, 4, 36, -3, 35.95, -5.6, 36.4, -9.7, 43.6, -10, 48.8, -6, 49.9, -3, 50.7, 1, 52.4, 4 } }, -- Dubai - Amsterdam (Suez)
	{ "g_box", { -24.4, -46, -23.8, -41, 2, -5, 6, 3.3 } }, -- São Paulo - Lagos
	{ "g_tank", { 29, -94.5, 25.5, -88, 24, -83.5, 24.2, -80.8, 26, -79.7, 31, -78, 40, -55, 49.3, -7, 49.9, -3, 50.7, 1, 52.4, 4 } }, -- Houston - Amsterdam
	{ "g_box", { -33.9, 151.7, -28, 154.8, -13, 163.5, -3, 163.5, 15, 144, 29, 126.5, 31, 122.8 } }, -- Sydney - Shanghai
	{ "g_box", { 18.8, 72.4, 15, 60, 14, 52, 12.2, 45, 12.6, 43.3, 15.5, 41.3, 21, 38, 27.3, 34.3, 27.9, 33.8, 28.9, 32.9, 29.7, 32.5 } }, -- Mumbai - Cairo
	{ "g_box", { 48.4, -125.3, 50, -140, 50, -170, 46, 170, 40, 150, 33, 141, 29.6, 131.5, 29.6, 127, 31, 122.8 } }, -- Vancouver - Shanghai
	{ "g_cruise", { -35.3, -56.5, -36.5, -52, -35, 0, -35.6, 18, -35.4, 22, -34.8, 25.5, -33.2, 28.8, -30.2, 31.6 } }, -- Buenos Aires - Durban
	{ "g_cruise", { 25.7, -79.8, 27.6, -79.1, 27.6, -77, 24, -65, 12, -28, 3.8, -9, 4, 0, 6, 3.3 } }, -- Miami - Lagos
}
-- most planes are airliners, every fourth a freighter, every seventh a business jet
function GT.PlaneKind(i)
	return i % 7 == 0 and "g_jet" or i % 4 == 0 and "g_cargo" or "g_air"
end
-- size in the game, and Neon strength: brighter blooms into a white blur
GT.SIZE = { g_air = 1.2, g_cargo = 1.3, g_jet = 1.1, g_box = 1.05, g_tank = 1.05, g_cruise = 1.05 }
GT.TINT = 0.45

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

-- Pure: where a traveller is on its loop at time t: how far along (0..1) and the step to look ahead by. Planes start over
-- at the first city; ships sail there and back, so they turn round at each end.
function GT.Along(t, per, ph, plane)
	local u = (t / per + ph) % 1
	if plane then
		return u, 0.01
	elseif u < 0.5 then
		return u * 2, 0.01
	end
	return 2 - u * 2, -0.01
end

-- Pure: the length of a route of points on the unit globe (radians) with the length up to each point
function GT.Measure(path)
	local at = { 0 }
	for i = 2, #path do
		at[i] = at[i - 1] + math.acos(math.clamp(path[i - 1]:Dot(path[i]), -1, 1))
	end
	return at[#path], at
end
-- the point at u (0..1) along the route
local function along(it, u)
	local d, at, path = math.clamp(u, 0, 1) * it.len, it.at, it.path
	for i = 2, #path do
		if d <= at[i] or i == #path then
			return slerp(path[i - 1], path[i], (d - at[i - 1]) / math.max(at[i] - at[i - 1], 1e-6))
		end
	end
	return path[1]
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

-- The simple models: nose toward -Z (the way CFrame.lookAt faces), +Y up.
-- Neon at about half brightness stays crisp (full Neon blooms) and ignores the dim planet light.
local function piece(model, size, cf, col, shape)
	return new("Part", {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
		Material = Enum.Material.Neon, Color = Color3.new(col.R * 0.55, col.G * 0.55, col.B * 0.55),
		Size = size, CFrame = cf, Shape = shape or Enum.PartType.Block,
	}, model)
end
local function simple(plane, folder)
	local m = new("Model", { Name = plane and "Plane" or "Ship" })
	local root
	if plane then
		local body, wing, tail = Color3.fromRGB(235, 240, 250), Color3.fromRGB(150, 180, 255), Color3.fromRGB(70, 110, 235)
		-- fuselage (a cylinder lies along X, so turn it to run nose to tail)
		root = piece(m, Vector3.new(5.6, 0.8, 0.8), CFrame.Angles(0, math.rad(90), 0), body, Enum.PartType.Cylinder)
		for _, sx in ipairs({ -1, 1 }) do
			piece(m, Vector3.new(3.4, 0.14, 1.1), CFrame.new(sx * 1.8, -0.1, 0.35) * CFrame.Angles(0, math.rad(-sx * 28), 0), wing)
			piece(m, Vector3.new(1.3, 0.12, 0.6), CFrame.new(sx * 0.75, 0.1, 2.5) * CFrame.Angles(0, math.rad(-sx * 25), 0), wing)
		end
		piece(m, Vector3.new(0.14, 1.1, 0.9), CFrame.new(0, 0.7, 2.45) * CFrame.Angles(math.rad(-25), 0, 0), tail) -- fin
	else
		root = piece(m, Vector3.new(1.3, 0.5, 5), CFrame.new(), Color3.fromRGB(70, 100, 150))
		piece(m, Vector3.new(1.1, 0.9, 0.8), CFrame.new(0, 0.7, 1.9), Color3.fromRGB(230, 235, 240)) -- bridge
		piece(m, Vector3.new(1.05, 0.45, 3.05), CFrame.new(0, 0.48, -0.85), Color3.fromRGB(220, 90, 70)) -- containers
	end
	m.PrimaryPart = root
	root.PivotOffset = root.CFrame:Inverse() -- pivot at the model's origin, facing -Z
	m.Parent = folder
	return m
end

-- One Blender model with its trail: the plane's thin and high, the ship's a wake that opens up behind it
local function mesh(list, it, folder)
	local k = GT.SIZE[it.kind]
	local m = new("Model", { Name = it.plane and "Plane" or "Ship" })
	for _, t in ipairs(list) do
		local p = t.part:Clone()
		p.Size *= k
		p.CastShadow = false
		p.Color = Color3.new(GT.TINT, GT.TINT, GT.TINT)
		p.CFrame = CFrame.new(t.mid * k)
		p.PivotOffset = CFrame.new(-t.mid * k)
		p.Parent = m
		m.PrimaryPart = m.PrimaryPart or p
	end
	local root = m.PrimaryPart
	local z = (it.plane and 3.2 or 3.3) * k
	local half = it.plane and 0.16 or 0.45
	local y = it.plane and 0 or -0.3
	local a = new("Attachment", {}, root)
	local b = new("Attachment", {}, root)
	a.WorldPosition, b.WorldPosition = Vector3.new(-half, y, z), Vector3.new(half, y, z)
	it.trail = new("Trail", {
		Attachment0 = a, Attachment1 = b, Lifetime = it.plane and 3.5 or 6, MinLength = 0.05, LightInfluence = 0,
		Color = ColorSequence.new(it.plane and Color3.fromRGB(120, 150, 200) or Color3.fromRGB(90, 130, 150)),
		Transparency = NumberSequence.new(it.plane and 0.55 or 0.6, 1),
		WidthScale = it.plane and NumberSequence.new(1, 0.4) or NumberSequence.new(1, 2.4),
	}, root)
	m.Parent = folder
	return m
end

function GT.Start(planet, cities, busy)
	local big = {}
	for _, c in ipairs(cities) do
		if (c.size or 0) >= 4 then
			table.insert(big, c)
		end
	end
	local folder = new("Folder", { Name = "Traffic" }, planet)
	local items = {}
	local rng = Random.new(424242)
	if #big >= 2 then
		for i = 1, 28 do
			local a, b = big[rng:NextInteger(1, #big)], big[rng:NextInteger(1, #big)]
			if a ~= b then
				local ua, ub = unit(a), unit(b)
				local km = math.acos(math.clamp(ua:Dot(ub), -1, 1)) * 6371
				table.insert(items, { path = { ua, ub }, per = 40 + km / 120, ph = rng:NextNumber(), kind = GT.PlaneKind(i), plane = true })
			end
		end
	end
	for i, l in ipairs(GT.LANES) do
		local path = {}
		for j = 1, #l[2], 2 do
			table.insert(path, unit({ lat = l[2][j], lon = l[2][j + 1] }))
		end
		table.insert(items, { path = path, per = 300 * GT.Measure(path) + (i - 1) * 7, ph = ((i - 1) * 0.137) % 1, kind = l[1] })
	end
	for _, it in ipairs(items) do
		it.len, it.at = GT.Measure(it.path)
	end
	for _, it in ipairs(items) do
		it.m = simple(it.plane, folder)
	end
	game:GetService("RunService").RenderStepped:Connect(function()
		if planet.Parent == nil or busy() then
			return
		end
		local C, R = Config.GlobeCenter, Config.GlobeRadius
		local t = os.clock()
		for _, it in ipairs(items) do
			local u, du = GT.Along(t, it.per, it.ph, it.plane)
			local h = it.plane and 2.2 or 0.45
			local d0 = along(it, u)
			local d1 = along(it, u + du)
			if (d1 - d0).Magnitude < 1e-5 then
				d1 = along(it, u - du)
				d1 = d0 + (d0 - d1)
			end
			it.m:PivotTo(CFrame.lookAt(C + d0 * (R + h), C + d1 * (R + h), d0))
			-- a jump (back to the first city, or the globe shown again) must not draw a line across the planet
			if it.trail and (not it.u or math.abs(u - it.u) > 0.05) then
				it.trail:Clear()
			end
			it.u = u
		end
	end)
	-- the Blender models, one kind at a time (yields)
	local UM = require(script.Parent:WaitForChild("UnitMesh"))
	for kind in pairs(GT.SIZE) do
		local list = UM.Get(kind, 1, "globe")
		for _, it in ipairs(list and items or {}) do
			if it.kind == kind then
				local old = it.m
				it.u = nil
				it.m = mesh(list, it, folder)
				old:Destroy()
			end
		end
	end
end

return GT

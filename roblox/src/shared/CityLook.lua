-- Blender-built detail for the street view (Mark, 2026-12-22): rooftops, house roofs, tower crowns, lit shop fronts and the
-- landmarks on top of the map's plain building boxes (StreetBuild), and the model of your own shops (ShopPos). Shapes:
-- roblox/tools/blender/build_city.py. Client only, view only. Roblox gives a game a fixed amount of mesh memory, so the kit
-- is small, every roof is a copy of the same few meshes, and it is given back when the street view closes.
local CL = {}
CL.TAG = "city"
CL.MAX = 1300 -- buildings (nearest the centre first) that get a roof; towers, and the streets round a landmark, always do
CL.FRONTS = 450 -- and a lit shop front at street level
CL.KIT = { "cap", "gable", "crown", "plant", "tank", "antenna" }

-- Pure: what goes on building k, a box of L x W (L along its longest edge) whose top is h metres up and which stands on mh:
-- a list of { unit, x, y (above the top), z, scale x, y, z }.
function CL.Roof(L, W, h, mh, k)
	local out = {}
	local small = math.min(L, W)
	if h < 14 and mh < 1 and L <= 30 and W <= 17 then
		table.insert(out, { "gable", 0, 0, 0, L, math.clamp(W * 0.38, 1.4, 5), W })
		return out
	end
	if h >= 40 and small >= 13 then
		local ch = math.clamp(small * 0.32, 5, 13)
		table.insert(out, { "crown", 0, 0, 0, L, ch, W })
		if h >= 80 and k % 2 == 0 then
			table.insert(out, { "antenna", -0.1 * L, ch, 0, 1, 1, 1 })
		end
		return out
	end
	local ph = h >= 14 and 1.3 or 0.9
	table.insert(out, { "cap", 0, 0, 0, L, ph, W })
	if small >= 9 and L >= 12 then
		if k % 4 == 0 and h >= 12 then
			table.insert(out, { "tank", L * 0.22, 0.3, 0, 1, 1, 1 })
		else
			table.insert(out, { "plant", (k % 3 - 1) * (L / 2 - 6) * 0.6, 0.3, 0, 1, 1, 1 })
		end
	end
	return out
end

-- Pure: does building number n (nearest first) get a shop front?
function CL.Front(L, W, h, mh, n)
	return n <= CL.FRONTS and mh < 1 and h >= 9 and L >= 9 and W >= 7
end

-- Pure: does the map's own box of a landmark (dx, dz from its middle, top at h) stand where the Blender one goes?
CL.ROOM = { eiffel = 75, cn = 40, burj = 60 }
function CL.Under(name, dx, dz, h)
	return h > 30 and dx * dx + dz * dz < CL.ROOM[name] ^ 2
end

local WARM = { 128, 116, 96 } -- neon much brighter than this drowns the street in glow
local TILES = { "ffffff", "d8c4b8", "b9c0cc", "e8d0c0", "a8aeb8" } -- tints of the house roofs
local placed = {} -- parts put up by Dress
local hidden = {} -- the simple landmark parts under the new ones
local away = {} -- { box, folder }: the map's boxes of those landmarks
local run = 0

local function UM()
	return require(script.Parent:WaitForChild("UnitMesh"))
end

local function landmarks(o)
	local city
	for _, m in ipairs(workspace:GetDescendants()) do
		local n = m:IsA("Model") and m.Name:match("^Landmark_(%w+)$")
		if n and CL.ROOM[n] then
			local ps, sum = {}, Vector3.zero
			for _, p in ipairs(m:GetDescendants()) do
				if p:IsA("BasePart") then
					table.insert(ps, p)
					sum += p.Position
				end
			end
			if #ps > 0 then
				local at = sum / #ps -- the simple models are symmetrical round their middle
				if (at - o).Magnitude < 7000 then
					city = city or {}
					table.insert(city, { n, Vector3.new(at.X, o.Y, at.Z), ps })
				end
			end
		end
	end
	return city or {}
end

-- list = { { part, k, mh } } nearest the city centre first (StreetBuild); o = the city's origin; front = the image content of
-- the shop fronts, or nil. Yields. Stops by itself when the street view closes meanwhile.
function CL.Dress(list, o, front)
	run += 1
	local me = run
	local um = UM()
	local kit = {}
	for _, u in ipairs(CL.KIT) do
		kit[u] = um.Get(u, 1, CL.TAG)
		if me ~= run then
			return
		end
	end
	local marks = landmarks(o)
	for _, lm in ipairs(marks) do
		local t = um.Get(lm[1], 1, CL.TAG)
		if me ~= run then
			return
		end
		if t then
			for _, p in ipairs(um.Stretch(t, CFrame.new(lm[2]), Vector3.one, workspace)) do
				if p.Name == "Lit" then
					p.Color = Color3.fromRGB(table.unpack(WARM))
				end
				table.insert(placed, p)
			end
			for _, p in ipairs(lm[3]) do
				p.LocalTransparencyModifier = 1
				table.insert(hidden, p)
			end
			for _, b in ipairs(list) do
				local p = b[1]
				local d = p.Position - lm[2]
				if p.Parent and CL.Under(lm[1], d.X, d.Z, b[3] + p.Size.Y) then
					table.insert(away, { p, p.Parent })
					p.Parent = nil
				end
			end
		end
	end
	local last = 0
	for n, b in ipairs(list) do
		local part, k, mh = b[1], b[2], b[3]
		local L, H, W = part.Size.X, part.Size.Y, part.Size.Z
		local want = n <= CL.MAX or mh + H >= 40
		for _, lm in ipairs(marks) do
			want = want or (part.Position - lm[2]).Magnitude < 650
		end
		if not part.Parent or not want then
			continue
		end
		local top = part.CFrame * CFrame.new(0, H / 2, 0)
		for _, r in ipairs(CL.Roof(L, W, mh + H, mh, k)) do
			if kit[r[1]] then
				for _, p in ipairs(um.Stretch(kit[r[1]], top * CFrame.new(r[2], r[3], r[4]), Vector3.new(r[5], r[6], r[7]), part)) do
					p.CastShadow = false
					if p.Name == "Lit" then
						p.Color = Color3.fromRGB(table.unpack(WARM))
					end
					if r[1] == "gable" then
						p.Color = Color3.fromHex(TILES[k % #TILES + 1])
					end
					table.insert(placed, p)
				end
			end
		end
		if front and CL.Front(L, W, mh + H, mh, n) then
			local p = Instance.new("Part")
			p.Name = "Front"
			p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
			p.Material = Enum.Material.SmoothPlastic
			p.Color = Color3.fromRGB(58, 56, 54)
			p.Size = Vector3.new(L + 0.4, 4, W + 0.4)
			p.CFrame = part.CFrame * CFrame.new(0, 2 - H / 2, 0)
			for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right }) do
				local t = Instance.new("Texture")
				t.Face = face
				t.ColorMapContent = front
				t.StudsPerTileU, t.StudsPerTileV = 32, 4
				t.OffsetStudsU = (k * 8) % 32
				t.Parent = p
			end
			p.Parent = part
			table.insert(placed, p)
		end
		if #placed - last > 120 then
			last = #placed
			task.wait()
			if me ~= run then
				return
			end
		end
	end
end

-- Takes everything down again and gives the mesh memory back.
function CL.Strip()
	run += 1
	for _, p in ipairs(placed) do
		p:Destroy()
	end
	for _, p in ipairs(hidden) do
		p.LocalTransparencyModifier = 0
	end
	for _, a in ipairs(away) do
		a[1].Parent = a[2]
	end
	placed, hidden, away = {}, {}, {}
	UM().Free(CL.TAG)
end

-- Your shop: swaps the simple parts of model m (standing at pos, its front to +z) for the Blender one in colour c. Solid as before.
function CL.Shop(m, pos, floors, c, night)
	local um = UM()
	local function swap(list)
		m:ClearAllChildren()
		local box = Instance.new("Part")
		box.Name = "Walls"
		box.Anchored, box.CanQuery, box.CanTouch, box.CastShadow = true, false, false, false
		box.Transparency = 1
		box.Size = Vector3.new(14, 4.4 * floors + 0.6, 10)
		box.CFrame = CFrame.new(pos + Vector3.new(0, box.Size.Y / 2, 0))
		box.Parent = m
		for _, p in ipairs(um.Stretch(list, CFrame.new(pos), Vector3.one, m)) do
			if p.Name == "Accent" then
				p.Color = c
			elseif p.Name == "Lit" then -- lit like the windows of the street, not neon
				p.Material, p.Color = Enum.Material.SmoothPlastic, Color3.fromHex(night and "ffe0a0" or "5d7a96")
			end
		end
	end
	local list = um.Ready("shop" .. floors)
	if list then
		swap(list)
		return
	end
	task.defer(function()
		list = um.Get("shop" .. floors, 1, CL.TAG)
		if list and m.Parent then
			swap(list)
		end
	end)
end

return CL

-- Walkable 3D cities. Each city gets its own district far from the planet, generated from a
-- seed (the city index), so it is the same for everyone. Bigger cities get more blocks and
-- taller downtowns. Built once on the server the first time someone enters.
local Data = require(script.Parent:WaitForChild("GameData"))

local CityWorld = {}
CityWorld.BLOCK = 64 -- block size in studs
CityWorld.ROAD = 26

function CityWorld.Origin(i)
	return Vector3.new(10000 + ((i - 1) % 10) * 9000, 0, 10000 + math.floor((i - 1) / 10) * 9000)
end
function CityWorld.Grid(i)
	return 3 + Data.Cities[i].size * 2 -- blocks per side: 5..13
end
function CityWorld.Spawn(i)
	return CityWorld.Origin(i) + Vector3.new(CityWorld.ROAD / 2, 4, CityWorld.ROAD / 2)
end
-- Centre of block (bx, bz), 1-based, relative to the city origin.
function CityWorld.BlockCentre(i, bx, bz)
	local n = CityWorld.Grid(i)
	local step = CityWorld.BLOCK + CityWorld.ROAD
	local half = (n * step) / 2
	return CityWorld.Origin(i) + Vector3.new(-half + (bx - 0.5) * step + CityWorld.ROAD / 2, 0, -half + (bz - 0.5) * step + CityWorld.ROAD / 2)
end

local PALETTE = {
	Color3.fromRGB(70, 78, 88),
	Color3.fromRGB(96, 102, 110),
	Color3.fromRGB(120, 112, 100),
	Color3.fromRGB(150, 140, 126),
	Color3.fromRGB(60, 72, 84),
	Color3.fromRGB(170, 160, 146),
	Color3.fromRGB(88, 96, 104),
}

local function part(props, parent)
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

function CityWorld.Build(i, parent)
	local c = Data.Cities[i]
	local rng = Random.new(i * 7919)
	local n = CityWorld.Grid(i)
	local step = CityWorld.BLOCK + CityWorld.ROAD
	local o = CityWorld.Origin(i)
	local model = Instance.new("Model")
	model.Name = "City" .. i
	-- Asphalt ground under the whole district, with a grass margin around it.
	local span = n * step + CityWorld.ROAD
	part({ Name = "Grass", Size = Vector3.new(span + 400, 2, span + 400), CFrame = CFrame.new(o + Vector3.new(0, -1.2, 0)), Color = Color3.fromRGB(46, 70, 44), Material = Enum.Material.Grass }, model)
	part({ Name = "Roads", Size = Vector3.new(span, 2, span), CFrame = CFrame.new(o + Vector3.new(0, -1, 0)), Color = Color3.fromRGB(38, 40, 44), Material = Enum.Material.Asphalt }, model)
	local mid = (n + 1) / 2
	local maxH = ({ 40, 70, 120, 200, 320 })[c.size]
	for bx = 1, n do
		for bz = 1, n do
			local centre = CityWorld.BlockCentre(i, bx, bz)
			-- Sidewalk slab for the block.
			part({ Size = Vector3.new(CityWorld.BLOCK, 0.6, CityWorld.BLOCK), CFrame = CFrame.new(centre + Vector3.new(0, 0.3, 0)), Color = Color3.fromRGB(120, 122, 126), Material = Enum.Material.Concrete }, model)
			-- Downtown is tallest in the middle.
			local d = math.max(math.abs(bx - mid), math.abs(bz - mid)) / math.max(1, mid - 1)
			local park = rng:NextNumber() < 0.08 and d > 0.2
			if park then
				part({ Size = Vector3.new(CityWorld.BLOCK - 6, 0.8, CityWorld.BLOCK - 6), CFrame = CFrame.new(centre + Vector3.new(0, 0.7, 0)), Color = Color3.fromRGB(60, 110, 60), Material = Enum.Material.Grass }, model)
				for _ = 1, 5 do
					local tp = centre + Vector3.new(rng:NextNumber(-24, 24), 0, rng:NextNumber(-24, 24))
					part({ Size = Vector3.new(1.6, 8, 1.6), CFrame = CFrame.new(tp + Vector3.new(0, 4.6, 0)), Color = Color3.fromRGB(90, 64, 44), Material = Enum.Material.Wood }, model)
					part({ Shape = Enum.PartType.Ball, Size = Vector3.one * 9, CFrame = CFrame.new(tp + Vector3.new(0, 11, 0)), Color = Color3.fromRGB(50, 100, 52), Material = Enum.Material.Grass }, model)
				end
			else
				-- 1 to 4 buildings per block.
				local split = rng:NextInteger(1, 2)
				local cell = (CityWorld.BLOCK - 8) / split
				for sx = 1, split do
					for sz = 1, split do
						local h = math.max(10, maxH * (1 - d * 0.85) * rng:NextNumber(0.35, 1))
						local w = cell - rng:NextNumber(2, 6)
						local pos = centre + Vector3.new(-((CityWorld.BLOCK - 8) / 2) + (sx - 0.5) * cell, 0.6 + h / 2, -((CityWorld.BLOCK - 8) / 2) + (sz - 0.5) * cell)
						local glassy = h > 60 and rng:NextNumber() < 0.6
						local b = part({
							Name = "Building",
							Size = Vector3.new(w, h, w),
							CFrame = CFrame.new(pos),
							Color = glassy and Color3.fromRGB(70, 96, 120) or PALETTE[rng:NextInteger(1, #PALETTE)],
							Material = glassy and Enum.Material.Glass or Enum.Material.Concrete,
							Reflectance = glassy and 0.15 or 0,
						}, model)
						-- Lit windows: a few neon bands on the street sides.
						if h > 16 then
							for f = 1, math.min(12, math.floor(h / 14)) do
								if rng:NextNumber() < 0.55 then
									part({
										Size = Vector3.new(w + 0.2, 1.2, w + 0.2),
										CFrame = CFrame.new(pos + Vector3.new(0, -h / 2 + f * 12, 0)),
										Color = Color3.fromRGB(255, 214, 150),
										Material = Enum.Material.Neon,
										Transparency = 0.35,
										CanCollide = false,
										CastShadow = false,
									}, b)
								end
							end
						end
					end
				end
			end
			-- Street lamp at the block corner.
			local lp = centre + Vector3.new(CityWorld.BLOCK / 2 + 2, 0, CityWorld.BLOCK / 2 + 2)
			part({ Size = Vector3.new(0.8, 14, 0.8), CFrame = CFrame.new(lp + Vector3.new(0, 7, 0)), Color = Color3.fromRGB(40, 42, 46), Material = Enum.Material.Metal }, model)
			local bulb = part({ Size = Vector3.new(2, 1, 2), CFrame = CFrame.new(lp + Vector3.new(0, 14.5, 0)), Color = Color3.fromRGB(255, 220, 160), Material = Enum.Material.Neon, CanCollide = false }, model)
			local light = Instance.new("PointLight")
			light.Range = 40
			light.Brightness = 1.4
			light.Color = Color3.fromRGB(255, 214, 160)
			light.Shadows = false
			light.Parent = bulb
		end
	end
	-- City name sign at the spawn corner.
	local sign = part({ Size = Vector3.new(1, 1, 1), Transparency = 1, CanCollide = false, CFrame = CFrame.new(CityWorld.Spawn(i) + Vector3.new(0, 10, 0)) }, model)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(300, 50)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 300
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.5
	t.Text = c.name .. ", " .. c.country
	t.Parent = bb
	bb.Parent = sign
	model.Parent = parent
	return model
end
return CityWorld

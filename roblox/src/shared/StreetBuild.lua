-- The street view's roads and buildings (moved out of Main.client.lua, which is at its limit of local variables).
-- SB.Show(city index, Action remote) builds them the first time and shows them again later; SB.Hide(i) takes them away.
local Shared = script.Parent
local CityWorld = require(Shared:WaitForChild("CityWorld"))
local AssetService = game:GetService("AssetService")

local SB = {}
local folders = {} -- city index → Folder
local boxes = {} -- city index → { { part, k, mh } }, nearest the centre first
local shown -- the city on show

-- Lit 3D buildings for street view, built here from the server's OpenFreeMap footprints:
-- walls extruded from each footprint with the web game's night window textures (winTex),
-- flat roofs, all merged into a few meshes per city.
local winImgs = {}
local function winImage(kind)
	if winImgs[kind] then
		return winImgs[kind]
	end
	local S = 256
	local buf = buffer.create(S * S * 4)
	local function rect(x, y, w, h, c)
		for yy = y, math.min(S - 1, y + h - 1) do
			for xx = x, math.min(S - 1, x + w - 1) do
				local o = (yy * S + xx) * 4
				buffer.writeu8(buf, o, c[1])
				buffer.writeu8(buf, o + 1, c[2])
				buffer.writeu8(buf, o + 2, c[3])
				buffer.writeu8(buf, o + 3, 255)
			end
		end
	end
	local LW = { { 255, 217, 138 }, { 255, 207, 120 }, { 255, 230, 176 }, { 255, 194, 102 }, { 255, 241, 210 }, { 255, 217, 138 }, { 207, 224, 255 } }
	local rng = Random.new(#kind * 97)
	local function win(x, y, w, h)
		rect(x, y, w, h, rng:NextNumber() < 0.42 and LW[rng:NextInteger(1, #LW)] or { 42, 50, 61 })
	end
	local dark, line = { 29, 36, 45 }, { 18, 23, 29 }
	rect(0, 0, S, S, kind == "glass" and { 38, 50, 63 } or dark)
	for i = 0, 3 do
		for j = 0, 3 do
			local x, y = i * 64, j * 64
			if kind == "shop" then -- four shop fronts, 8 m each: awning colour, lit window, door
				if j == 0 then
					local aw = ({ { 176, 58, 46 }, { 38, 110, 96 }, { 196, 140, 48 }, { 52, 84, 140 } })[i + 1]
					rect(x, 0, 64, S, { 44, 42, 40 })
					rect(x + 2, 24, 60, 44, aw)
					for q = 0, 5 do
						rect(x + 2 + q * 10, 72, 5, 28, aw)
						rect(x + 7 + q * 10, 72, 5, 28, { 220, 214, 200 })
					end
					rect(x + 4, 108, 38, 108, LW[i + 1])
					rect(x + 22, 108, 2, 108, line)
					rect(x + 46, 108, 14, 140, i % 2 == 0 and LW[2] or { 60, 48, 38 })
				end
			elseif kind == "glass" then
				win(x + 8, y + 8, 48, 40)
				rect(x, y, 2, 64, line)
				rect(x, y + 60, 64, 4, line)
			elseif kind == "concrete" then
				win(x + 3, y + 14, 28, 22)
				win(x + 34, y + 14, 27, 22)
				rect(x, y + 36, 64, 3, line)
				rect(x + 30, y + 14, 3, 22, line)
			elseif kind == "apt" then
				win(x + 12, y + 8, 40, 26)
				rect(x + 6, y + 40, 52, 16, { 22, 27, 34 })
				rect(x + 6, y + 40, 52, 2, { 14, 18, 23 })
			else
				win(x + 14, y + 10, 36, 34)
				rect(x, y + 60, 64, 4, line)
			end
		end
	end
	local img = AssetService:CreateEditableImage({ Size = Vector2.new(S, S) })
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(S, S), buf)
	winImgs[kind] = img
	return img
end
local function bldKind(h, k)
	if h >= 40 then
		return "glass"
	elseif h >= 14 then
		return k % 2 == 0 and "concrete" or "apt"
	end
	return "home"
end
local function dress(i, low)
	if low or shown ~= i or not boxes[i] then
		return
	end
	local ok, e = pcall(function()
		require(Shared:WaitForChild("CityLook")).Dress(boxes[i], CityWorld.Origin(i), Content.fromObject(winImage("shop")))
	end)
	if not ok then
		warn("Street detail unavailable: " .. tostring(e)) -- the plain buildings stay
	end
	if shown == i then
		workspace:SetAttribute("StreetReady", (workspace:GetAttribute("StreetReady") or 0) + 1) -- ShopPos hides what stands under your shops
	end
end
-- low = low graphics: the plain buildings only
function SB.Show(i, Action, low)
	shown = i
	if folders[i] then
		folders[i].Parent = workspace
		dress(i, low)
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "StreetBuildings"
	folders[i] = folder
	folder.Parent = workspace
	local all, page, total = {}, 1, nil
	for _ = 1, 40 do -- the server may still be loading tiles
		local list, n = Action:InvokeServer("streetsBld", i, page)
		if list then
			total = n
			for _, b in ipairs(list) do
				table.insert(all, b)
			end
			if #all >= total then
				break
			end
			page += 1
		else
			task.wait(1.5)
		end
	end
	if #all == 0 then
		return
	end
	local O = CityWorld.Origin(i)
	-- Plain parts made here on the client (nothing to replicate), with the web night-window
	-- pattern as tiled Textures that all share one image per style. No EditableMesh memory needed.
	local function box(size, cf, color, parent)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
		p.Material = Enum.Material.SmoothPlastic
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Size, p.CFrame, p.Color = size, cf, color
		p.Parent = parent
		return p
	end
	local roads = Action:InvokeServer("streetsRoads", i) or {}
	local roadCol = Color3.fromRGB(62, 56, 48)
	for k, r in ipairs(roads) do
		local a, b = Vector3.new(O.X + r[1], 0.2, O.Z + r[2]), Vector3.new(O.X + r[3], 0.2, O.Z + r[4])
		local len = (b - a).Magnitude
		if len > 0.5 then
			box(Vector3.new(r[5], 0.3, len + r[5] * 0.5), CFrame.lookAt((a + b) / 2, b), roadCol, folder)
		end
		if k % 400 == 0 then
			task.wait()
		end
	end
	local imgs, list = {}, {}
	for k, b in ipairs(all) do
		local flat, mh, h = b[1], b[2], b[3]
		local kind = bldKind(h, k)
		local pts = {}
		for q = 1, #flat - 1, 2 do
			table.insert(pts, Vector3.new(O.X + flat[q], 0, O.Z + flat[q + 1]))
		end
		-- Oriented box along the footprint's longest edge.
		local best, axis = 0, Vector3.xAxis
		for q = 1, #pts - 1 do
			local e = pts[q + 1] - pts[q]
			if e.Magnitude > best then
				best, axis = e.Magnitude, e.Unit
			end
		end
		local side = Vector3.yAxis:Cross(axis)
		local a0, a1, s0, s1 = math.huge, -math.huge, math.huge, -math.huge
		for _, p in ipairs(pts) do
			local pa, ps = p:Dot(axis), p:Dot(side)
			a0, a1 = math.min(a0, pa), math.max(a1, pa)
			s0, s1 = math.min(s0, ps), math.max(s1, ps)
		end
		local L, W = a1 - a0, s1 - s0
		if L * W >= 12 and L < 600 and W < 600 then
			local c = axis * (a0 + a1) / 2 + side * (s0 + s1) / 2
			local part = box(Vector3.new(L, h - mh, W), CFrame.fromMatrix(Vector3.new(c.X, mh + (h - mh) / 2, c.Z), axis, Vector3.yAxis), Color3.fromRGB(29, 36, 45), folder)
			imgs[kind] = imgs[kind] or Content.fromObject(winImage(kind))
			for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right }) do
				local t = Instance.new("Texture")
				t.Face = face
				t.ColorMapContent = imgs[kind]
				t.StudsPerTileU, t.StudsPerTileV = 14.4, 12.8
				t.OffsetStudsU = (k * 5.3) % 14.4
				t.Parent = part
			end
			table.insert(list, { part, k, mh })
		end
		if k % 150 == 0 then
			task.wait()
		end
	end
	boxes[i] = list
	dress(i, low)
end
function SB.Hide(i)
	shown = nil
	require(Shared:WaitForChild("CityLook")).Strip()
	if folders[i] then
		folders[i].Parent = nil
	end
end

return SB

-- Map placement of shops (web entities / autoPos 3029 / ensurePositions 3046 / pickSpot / confirmPlace 3747, S.pos).
-- s.spos[shop id] = {lat, lon}: where you put a shop. A shop without one sits at the web autoPos spot (hash01 of its key,
-- 0.3-2.5 km from the centre, the web biz r). Placing: "📍 Place on map" on the shop row, then click the ground of that city's
-- streets (you must be in the city's 3D district); the server checks the shop is yours and the spot is within 40 km of the
-- city (web pickSpot) and stores it. Pins: a BillboardGui over each of your shops in the city district you are standing in.
-- Differs from web: web places a shop while buying it (street view opens first); Roblox places or moves it after buying, any
-- time. Street address (web lookupAddr, OpenStreetMap Nominatim): deliberate deviation, the pin shows the distance and direction
-- from the city centre instead (SP.Addr). Other players' placed shops (web pinsPub / obPins) come from Shared/ShopPins.lua (blue pins).
-- Coordinates: the city district is the Web Mercator zoom-14 tile map of MapTiles.lua (1 stud = 1 m) around CityWorld.Origin.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local SP = {}
SP.R = { 0.3, 2.5 } -- web entities(): biz r [.3, 2.5] km
SP.MAXKM = 40 -- web pickSpot
SP.Z = 14

local function Retail()
	return require(Shared:WaitForChild("Retail"))
end
local function hash01(str)
	return require(Shared:WaitForChild("Travel")).Hash01(str)
end
-- web autoPos(key, c, rmin, rmax), KM_LAT = 1/111
function SP.Auto(key, c)
	local a, r = hash01(key .. "a") * math.pi * 2, SP.R[1] + hash01(key .. "r") * (SP.R[2] - SP.R[1])
	return c.lat + math.sin(a) * r / 111, c.lon + math.cos(a) * r / 111 / math.cos(math.rad(c.lat))
end
function SP.Key(x)
	return x.lc and tostring(x.id) or "shop:" .. tostring(x.id)
end
-- your shops plus your logistics centers (web entities: key lc:<city>, r [2, 5] km; lcmove moves it), as pin items
function SP.Items(s)
	local out = {}
	for _, x in ipairs(s.shops or {}) do
		table.insert(out, x)
	end
	for k, L in pairs(type(s.lc) == "table" and s.lc or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] and type(L) == "table" then
			table.insert(out, { id = "lc:" .. ci, city = ci, lc = true, level = tonumber(L.lv) or 1 })
		end
	end
	return out
end
-- where shop x sits: {lat, lon, placed}
function SP.Get(s, x)
	local p = type(s.spos) == "table" and s.spos[tostring(x.id)]
	local c = Data.Cities[x.city]
	if type(p) == "table" and tonumber(p.lat) and tonumber(p.lon) then
		return p.lat, p.lon, true
	end
	if not c then
		return nil
	end
	local la, lo
	if x.lc then
		local a, r = hash01(SP.Key(x) .. "a") * math.pi * 2, 2 + hash01(SP.Key(x) .. "r") * 3
		la, lo = c.lat + math.sin(a) * r / 111, c.lon + math.cos(a) * r / 111 / math.cos(math.rad(c.lat))
	else
		la, lo = SP.Auto(SP.Key(x), c)
	end
	return la, lo, false
end
function SP.Km(c, lat, lon)
	return math.sqrt(((lat - c.lat) * 111) ^ 2 + ((lon - c.lon) * 111 * math.cos(math.rad(c.lat))) ^ 2)
end

-- server: action shoppos (id, lat, lon). Never trusts the client: own shop (or "lc:<city>" for your logistics center there),
-- finite numbers, within 40 km of its city.
function SP.Set(s, id, lat, lon)
	local lcId = type(id) == "string" and #id < 12 and id:match("^lc:(%d+)$")
	id, lat, lon = lcId and id or tonumber(id), tonumber(lat), tonumber(lon)
	if not (id and lat and lon) or lat ~= lat or lon ~= lon or math.abs(lat) > 90 or math.abs(lon) > 180 then
		return false, "Pick a spot on the map"
	end
	local x
	for _, y in ipairs(SP.Items(s)) do
		if y.id == id then
			x = y
		end
	end
	local c = x and Data.Cities[x.city]
	if not c then
		return false, "That shop isn't yours"
	end
	if SP.Km(c, lat, lon) > SP.MAXKM then
		return false, ("That's outside %s. Pick a spot within about 40 km of the city."):format(c.name)
	end
	s.spos = type(s.spos) == "table" and s.spos or {}
	s.spos[tostring(id)] = { lat = math.floor(lat * 1e6 + 0.5) / 1e6, lon = math.floor(lon * 1e6 + 0.5) / 1e6 }
	if x.lc then
		return true, ("Logistics center moved in %s"):format(c.name) -- web lcmove
	end
	return true, ("%s placed"):format(Retail().ByKey[x.k] and (x.cn or Retail().ByKey[x.k].name) or "Shop")
end
-- drop positions of shops you no longer own (called with the action)
function SP.Tidy(s)
	if type(s.spos) ~= "table" then
		return
	end
	local own = {}
	for _, y in ipairs(SP.Items(s)) do
		own[tostring(y.id)] = true
	end
	for k in pairs(s.spos) do
		if not own[k] then
			s.spos[k] = nil
		end
	end
end

-- Web Mercator: lat/lon <-> metres (studs) from the city's centre point, the projection MapTiles builds the streets with
local function tile(lon, lat)
	local n = 2 ^ SP.Z
	local la = math.rad(lat)
	return (lon + 180) / 360 * n, (1 - math.log(math.tan(la) + 1 / math.cos(la)) / math.pi) / 2 * n
end
local function metres(c)
	return 40075016.686 * math.cos(math.rad(c.lat)) / 2 ^ SP.Z
end
function SP.XZ(c, lat, lon)
	local cx, cy = tile(c.lon, c.lat)
	local x, y = tile(lon, lat)
	local m = metres(c)
	return (x - cx) * m, (y - cy) * m
end
function SP.LL(c, x, z)
	local cx, cy = tile(c.lon, c.lat)
	local m, n = metres(c), 2 ^ SP.Z
	local tx, ty = cx + x / m, cy + z / m
	local lon = tx / n * 360 - 180
	local lat = math.deg(math.atan(math.sinh(math.pi * (1 - 2 * ty / n))))
	return lat, lon
end

-- client --------------------------------------------------------------------------------------------------------------------
local pins, folder, sig, placing = {}, nil, nil, nil
local function cityAt(pos)
	local CW = require(Shared:WaitForChild("CityWorld"))
	for i in ipairs(Data.Cities) do
		local o = CW.Origin(i)
		if math.abs(pos.X - o.X) < 4000 and math.abs(pos.Z - o.Z) < 4000 then
			return i, o
		end
	end
	return nil
end
local function charPos()
	local ch = game:GetService("Players").LocalPlayer.Character
	local h = ch and ch:FindFirstChild("HumanoidRootPart")
	return h and h.Position
end

-- "📍 Place on map": the next click on the ground of that city's district places shop x
function SP.Start(x, act, toast)
	local p = charPos()
	local ci = p and cityAt(p)
	local c = Data.Cities[x.city]
	if ci ~= x.city and workspace:GetAttribute("StreetCity") ~= x.city then
		-- not there yet: open that city's street view (camera only) and place from it
		if SP.Enter then
			SP.Enter(x.city)
		else
			toast(("Open the streets of %s first, then tap 📍 Place on map."):format(c and c.name or "its city"))
			return
		end
	end
	if placing then
		placing:Disconnect()
	end
	toast("Click the street where it should go (Esc cancels)")
	local UIS = game:GetService("UserInputService")
	placing = UIS.InputBegan:Connect(function(io, gp)
		if io.KeyCode == Enum.KeyCode.Escape then
			placing:Disconnect()
			placing = nil
			toast("Placement cancelled")
			return
		end
		if gp or not (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then
			return
		end
		local cam = workspace.CurrentCamera
		local ray = cam:ViewportPointToRay(io.Position.X, io.Position.Y)
		local params = RaycastParams.new()
		local ch = game:GetService("Players").LocalPlayer.Character
		params.FilterDescendantsInstances = { ch, folder }
		params.FilterType = Enum.RaycastFilterType.Exclude
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 5000, params)
		if not hit then
			return
		end
		local cj, o = cityAt(hit.Position)
		if cj ~= x.city then
			return
		end
		placing:Disconnect()
		placing = nil
		local la, lo = SP.LL(c, hit.Position.X - o.X, hit.Position.Z - o.Z)
		act("shoppos", x.id, la, lo)
	end)
end

-- pins over your shops in the district you are standing in (called on every state render; rebuilt only on change)

-- web makeModelLayer shop(m): your shop as its own building over the street building at its spot (floors 1-3 by level,
-- colour by key hash, awning, lit sign, windows, roof sign). The street building under it is hidden while the model stands.
local PAL = { "c2410c", "2563eb", "16a34a", "9333ea", "d97706", "db2777", "0891b2" }
local hidden = {}
local function unhide()
	for p, t in pairs(hidden) do
		if p.Parent then
			p.Transparency = t
		end
	end
	hidden = {}
end
local function hideUnder(pos)
	for _, f in ipairs(workspace:GetChildren()) do
		if f.Name == "StreetBuildings" then
			for _, p in ipairs(f:GetChildren()) do
				if p:IsA("BasePart") and p.Size.Y > 1 and not hidden[p] then
					local q = p.CFrame:PointToObjectSpace(pos)
					if math.abs(q.X) <= p.Size.X / 2 + 4 and math.abs(q.Z) <= p.Size.Z / 2 + 4 then
						hidden[p] = p.Transparency
						p.Transparency = 1
						for _, t in ipairs(p:GetDescendants()) do -- its windows, roof and shop front (CityLook)
							if t:IsA("Texture") or t:IsA("BasePart") then
								hidden[t] = t.Transparency
								t.Transparency = 1
							end
						end
					end
				end
			end
		end
	end
end
local function hashKey(str)
	local h = 0
	for i = 1, #str do
		h = (h * 31 + string.byte(str, i)) % 4294967296
	end
	return h
end
local lastS
local function shopModel(parent, pos, key, lv)
	local m = Instance.new("Model")
	m.Name = "ShopBuilding"
	local fl = math.min(3, 1 + math.floor((lv or 1) / 4))
	local h = 4.4 * fl + 0.6
	local c = Color3.fromHex(PAL[hashKey(key) % #PAL + 1])
	local night = (game:GetService("Lighting").ClockTime < 6.5 or game:GetService("Lighting").ClockTime > 18.5)
	local function b(sx, sy, sz, x, y, z, col, neon)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, true, false, false, true
		p.Material = neon and Enum.Material.Neon or Enum.Material.SmoothPlastic
		p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(pos + Vector3.new(x, y + sy / 2, z))
		p.Color = col
		p.Parent = m
		return p
	end
	b(14, h, 10, 0, 0, 0, night and Color3.fromHex("3a3f48") or Color3.fromHex("d9cfc0"))
	b(14.8, 0.7, 10.8, 0, h, 0, c)
	for i = 0, 6 do -- striped awning
		local a = b(2, 0.25, 2.6, -6 + i * 2, 3, 5.9, i % 2 == 1 and Color3.new(1, 1, 1) or c)
		a.CFrame = a.CFrame * CFrame.Angles(0.25, 0, 0)
	end
	b(10.4, 1.5, 0.5, 0, 3.7, 5.2, c, night)
	local win = night and Color3.fromHex("ffe7a8") or Color3.fromHex("5d7a96")
	for f = 0, fl - 1 do
		for j = 0, 2 do
			b(2.6, 1.7, 0.2, -4.4 + j * 4.4, f * 4.4 + (f > 0 and 1.7 or 0.9), 5.05, win, night)
		end
	end
	b(2, 2.6, 0.2, 0, 0, 5.05, night and Color3.fromHex("ffe7a8") or Color3.fromHex("3b2a1e"), night)
	b(0.5, 2.4, 0.5, 6.4, h - 0.4, 5.9, Color3.fromHex("444a52"))
	b(0.3, 1.8, 2.6, 6.4, h + 2, 5.9, c, true)
	m.Parent = parent
	if not require(Shared:WaitForChild("BaseView")).Low(lastS) then
		require(Shared:WaitForChild("CityLook")).Shop(m, pos, fl, c, night) -- the Blender shop; these parts stay if it can't be built
	end
	return m
end
workspace:GetAttributeChangedSignal("StreetReady"):Connect(function() -- the street's buildings and roofs are up
	if lastS then
		sig = nil
		SP.Sync(lastS)
	end
end)
workspace:GetAttributeChangedSignal("StreetCity"):Connect(function() -- entering or leaving street view redraws the pins
	if lastS then
		sig = nil
		task.defer(SP.Sync, lastS)
		task.delay(8, function() -- street buildings load a few seconds later: hide the ones under your shops then
			if lastS then
				sig = nil
				SP.Sync(lastS)
			end
		end)
	end
end)
function SP.Sync(s)
	local p = charPos()
	local ci, o = nil, nil
	if p then
		ci, o = cityAt(p)
	end
	local sc = workspace:GetAttribute("StreetCity") -- street view (camera only, the character stays put) shows that city's pins too
	if type(sc) == "number" and Data.Cities[sc] and sc ~= ci then
		ci, o = sc, require(Shared:WaitForChild("CityWorld")).Origin(sc)
	end
	lastS = s
	local parts = {}
	if ci then
		for _, x in ipairs(SP.Items(s)) do
			if x.city == ci then
				local la, lo = SP.Get(s, x)
				table.insert(parts, ("%s:%s:%s:%s:%s"):format(x.id, tostring(x.k), x.level or 1, la, lo))
			end
		end
	end
	local others = ci and SP.Others(ci) or {}
	for _, o in ipairs(others) do
		table.insert(parts, ("o%s:%s:%s:%s"):format(o.n, o.k, o.lat, o.lon))
	end
	local ns = tostring(ci) .. "|" .. table.concat(parts, ",")
	if ns == sig then
		return
	end
	sig = ns
	for _, e in ipairs(pins) do
		e:Destroy()
	end
	pins = {}
	unhide()
	if not ci then
		return
	end
	if not (folder and folder.Parent) then
		folder = Instance.new("Folder")
		folder.Name = "ShopPins"
		folder.Parent = workspace
	end
	local c = Data.Cities[ci]
	for _, x in ipairs(SP.Items(s)) do
		if x.city == ci and #pins < 60 then -- web XMAP: extra buildings beyond 50 a city stay list-only
			local la, lo, placed = SP.Get(s, x)
			local dx, dz = SP.XZ(c, la, lo)
			local a = Instance.new("Part")
			a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch, a.CastShadow = true, false, false, false, false
			a.Transparency = 1
			a.Size = Vector3.new(0.2, 0.2, 0.2)
			a.Position = o + Vector3.new(dx, 6 + 4.4 * math.min(3, 1 + math.floor((x.level or 1) / 4)) + 4, dz)
			a.Parent = folder
			if not x.lc then -- web shop model over the street building (the LC keeps its own pin only)
				local base = Vector3.new(o.X + dx, 0, o.Z + dz) -- street ground is y = 0 (Main.client buildStreetMeshes)
				hideUnder(base)
				table.insert(pins, shopModel(folder, base, SP.Key(x), x.level))
			end
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(150, 24)
			bb.SizeOffset = Vector2.new(0, 0.5)
			bb.MaxDistance = 2500
			bb.AlwaysOnTop = true -- not hidden inside the 3D buildings
			bb.LightInfluence = 0
			bb.Adornee = a
			bb.Parent = a
			local l = Instance.new("TextLabel")
			l.Size = UDim2.fromScale(1, 1)
			l.BackgroundColor3 = Color3.fromHex(placed and "16a34a" or "334155")
			l.TextColor3 = Color3.new(1, 1, 1)
			l.Font = Enum.Font.GothamBold
			l.TextSize = 12
			l.TextTruncate = Enum.TextTruncate.AtEnd
			local b = Retail().ByKey[x.k]
			l.Text = ("%s %s · Lv %d · %s"):format(x.lc and "📦" or "🏪", x.lc and "Logistics center" or x.cn or (b and b.name) or x.k, x.level or 1, SP.Addr(c, la, lo))
			bb.Size = UDim2.fromOffset(230, 24)
			l.Parent = bb
			local cr = Instance.new("UICorner")
			cr.CornerRadius = UDim.new(0, 8)
			cr.Parent = l
			table.insert(pins, a)
		end
	end
	local o3 = o
	for _, o in ipairs(others) do -- web obPins: other players' placed shops (Shared/ShopPins.lua), blue
		if #pins >= 120 then
			break
		end
		local dx, dz = SP.XZ(c, o.lat, o.lon)
		local a = Instance.new("Part")
		a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch, a.CastShadow = true, false, false, false, false
		a.Transparency = 1
		a.Size = Vector3.new(0.2, 0.2, 0.2)
		a.Position = o3 + Vector3.new(dx, 6, dz)
		a.Parent = folder
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(190, 22)
		bb.SizeOffset = Vector2.new(0, 0.5)
		bb.MaxDistance = 1500
		bb.LightInfluence = 0
		bb.Adornee = a
		bb.Parent = a
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(1, 1)
		l.BackgroundColor3 = Color3.fromHex("2563eb")
		l.TextColor3 = Color3.new(1, 1, 1)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 11
		l.TextTruncate = Enum.TextTruncate.AtEnd
		local b = Retail().ByKey[o.k]
		l.Text = ("🏪 %s · %s"):format(o.n, b and b.name or o.k)
		l.Parent = bb
		local cr = Instance.new("UICorner")
		cr.CornerRadius = UDim.new(0, 8)
		cr.Parent = l
		table.insert(pins, a)
	end
end
-- other players' pins in city ci from ReplicatedStorage.ShopPins (not mine)
function SP.Others(ci)
	local v = game:GetService("ReplicatedStorage"):FindFirstChild("ShopPins")
	if not (v and v:IsA("StringValue")) then
		return {}
	end
	local ok, all = true, SP.pcache
	if SP.pkey ~= v.Value then
		ok, all = pcall(function()
			return game:GetService("HttpService"):JSONDecode(v.Value)
		end)
		SP.pkey, SP.pcache = v.Value, ok and all or nil
	end
	if not ok or type(all) ~= "table" then
		return {}
	end
	local me = tostring(game:GetService("Players").LocalPlayer.UserId)
	local PN = require(Shared:WaitForChild("ShopPins"))
	local out = {}
	for uid, e in pairs(all) do
		if uid ~= me and type(e) == "table" then
			for _, p in ipairs(PN.Parse(e.p, ci, function(k)
				return Retail().ByKey[k] ~= nil
			end)) do
				p.n = tostring(e.n or "Player")
				table.insert(out, p)
			end
		end
	end
	return out
end
-- Address under a pin. Web lookupAddr asks OpenStreetMap Nominatim for the street; Roblox can't call it from the client and the
-- server would need HttpService plus Nominatim's usage policy, so the pin shows the distance and direction from the city centre.
function SP.Addr(c, lat, lon)
	local dy = (lat - c.lat) * 111
	local dx = (lon - c.lon) * 111 * math.cos(math.rad(c.lat))
	local km = math.sqrt(dx * dx + dy * dy)
	if km < 0.15 then
		return c.name .. " centre"
	end
	local dirs = { "E", "NE", "N", "NW", "W", "SW", "S", "SE" }
	local i = math.floor((math.deg(math.atan2(dy, dx)) % 360 + 22.5) / 45) % 8 + 1
	return ("%.1f km %s of %s centre"):format(km, dirs[i], c.name)
end

return SP

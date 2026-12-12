-- Real city streets from OpenFreeMap (the same vector tiles the web game's street view uses).
-- Downloads zoom-14 Mapbox Vector Tiles around a city, decodes buildings (with heights),
-- roads and water, and builds them as parts. 1 stud = 1 metre.
local HttpService = game:GetService("HttpService")

local MapTiles = {}
local Z = 14
local RADIUS = 1 -- tiles around the centre tile: 3x3
local MAX_BUILDINGS = 7000
local tileTemplate

local function templateUrl()
	if tileTemplate then
		return tileTemplate
	end
	local tj = HttpService:JSONDecode(HttpService:GetAsync("https://tiles.openfreemap.org/planet"))
	tileTemplate = tj.tiles[1]
	return tileTemplate
end

-- Protobuf reader ---------------------------------------------------------------------
local function reader(s, i, j)
	return { s = s, i = i or 1, j = j or #s }
end
local function varint(r)
	local v, mul = 0, 1
	while true do
		local b = string.byte(r.s, r.i)
		r.i += 1
		v += (b % 128) * mul
		if b < 128 then
			return v
		end
		mul *= 128
	end
end
local function zigzag(n)
	return n % 2 == 0 and n / 2 or -(n + 1) / 2
end
local function fields(r)
	return function()
		if r.i > r.j then
			return nil
		end
		local key = varint(r)
		local f, wt = math.floor(key / 8), key % 8
		if wt == 0 then
			return f, wt, varint(r)
		elseif wt == 2 then
			local len = varint(r)
			local a = r.i
			r.i += len
			return f, wt, a, a + len - 1
		elseif wt == 5 then
			local a = r.i
			r.i += 4
			return f, wt, a
		elseif wt == 1 then
			local a = r.i
			r.i += 8
			return f, wt, a
		else
			error("bad wire type " .. wt)
		end
	end
end
local function packed(s, a, b)
	local out, r = {}, reader(s, a, b)
	while r.i <= r.j do
		table.insert(out, varint(r))
	end
	return out
end
local function value(s, a, b)
	for f, wt, x, y in fields(reader(s, a, b)) do
		if f == 1 then
			return string.sub(s, x, y)
		elseif f == 2 then
			return (string.unpack("<f", s, x))
		elseif f == 3 then
			return (string.unpack("<d", s, x))
		elseif f == 4 or f == 5 then
			return x
		elseif f == 6 then
			return zigzag(x)
		elseif f == 7 then
			return x ~= 0
		end
		local _ = wt
		local _ = y
	end
end

-- Roblox hands binary HTTP bodies back with every byte >= 0x80 re-encoded as UTF-8
-- (Latin-1 -> UTF-8). Undo that so the protobuf bytes are exact again.
local function unLatin1(body)
	if not utf8.len(body) then
		return body -- already raw bytes
	end
	local out, n = table.create(#body), 0
	for _, cp in utf8.codes(body) do
		if cp > 255 then
			return body
		end
		n += 1
		out[n] = cp
	end
	local parts = {}
	for k = 1, n, 4096 do
		table.insert(parts, string.char(table.unpack(out, k, math.min(n, k + 4095))))
	end
	return table.concat(parts)
end

-- Decode one tile into { layerName = { {props=..., type=1|2|3, rings={{x,y,...}}}, ... } } (only wanted layers).
local WANT = { building = true, transportation = true, water = true, park = true }
local function decodeTile(s)
	local out = {}
	for f, _, a, b in fields(reader(s)) do
		if f == 3 then
			local name, extent, keys, vals, feats = nil, 4096, {}, {}, {}
			for lf, _, la, lb in fields(reader(s, a, b)) do
				if lf == 1 then
					name = string.sub(s, la, lb)
				elseif lf == 2 then
					table.insert(feats, { la, lb })
				elseif lf == 3 then
					table.insert(keys, string.sub(s, la, lb))
				elseif lf == 4 then
					table.insert(vals, value(s, la, lb))
				elseif lf == 5 then
					extent = la
				end
			end
			if name and WANT[name] then
				local list = {}
				for _, fr in ipairs(feats) do
					local props, gtype, geom = {}, 0, nil
					for ff, _, fa, fb in fields(reader(s, fr[1], fr[2])) do
						if ff == 2 then
							local t = packed(s, fa, fb)
							for k = 1, #t - 1, 2 do
								props[keys[t[k] + 1]] = vals[t[k + 1] + 1]
							end
						elseif ff == 3 then
							gtype = fa
						elseif ff == 4 then
							geom = packed(s, fa, fb)
						end
					end
					if geom then
						local rings, cur, x, y, k = {}, nil, 0, 0, 1
						while k <= #geom do
							local cmd, count = geom[k] % 8, math.floor(geom[k] / 8)
							k += 1
							if cmd == 1 or cmd == 2 then
								for _ = 1, count do
									x += zigzag(geom[k])
									y += zigzag(geom[k + 1])
									k += 2
									if cmd == 1 then
										cur = {}
										table.insert(rings, cur)
									end
									table.insert(cur, x / extent)
									table.insert(cur, y / extent)
								end
							end
						end
						table.insert(list, { props = props, type = gtype, rings = rings })
					end
				end
				out[name] = list
			end
		end
	end
	return out
end

local function lonLatToTile(lon, lat, z)
	local n = 2 ^ z
	local x = (lon + 180) / 360 * n
	local la = math.rad(lat)
	local y = (1 - math.log(math.tan(la) + 1 / math.cos(la)) / math.pi) / 2 * n
	return x, y
end

local function part(props, parent)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

local ROAD_W = { motorway = 18, trunk = 16, primary = 14, secondary = 12, tertiary = 10, minor = 8 } -- service lanes and paths are skipped (too many parts)

-- Builds the city into `parent` around `origin`. Returns the model (errors if tiles can't be fetched).
function MapTiles.Build(city, origin, parent)
	local url = templateUrl()
	local cx, cy = lonLatToTile(city.lon, city.lat, Z)
	local tx0, ty0 = math.floor(cx), math.floor(cy)
	local metres = 40075016.686 * math.cos(math.rad(city.lat)) / 2 ^ Z -- tile width in metres
	local model = Instance.new("Model")
	model.Name = "City"
	local span = metres * (2 * RADIUS + 1)
	part({ Name = "Ground", Size = Vector3.new(span + 400, 2, span + 400), CFrame = CFrame.new(origin + Vector3.new(0, -1, 0)), Color = Color3.fromRGB(40, 48, 56), Material = Enum.Material.SmoothPlastic }, model)
	model.Parent = parent
	local function toWorld(tx, ty, u, v)
		return origin + Vector3.new((tx + u - cx) * metres, 0, (ty + v - cy) * metres)
	end
	local count, n = 0, 0
	for dy = -RADIUS, RADIUS do
		for dx = -RADIUS, RADIUS do
			local tx, ty = tx0 + dx, ty0 + dy
			local tileUrl = url:gsub("{z}", tostring(Z)):gsub("{x}", tostring(tx)):gsub("{y}", tostring(ty))
			local ok, body = pcall(HttpService.GetAsync, HttpService, tileUrl, false)
			if ok and body and #body > 0 then
				body = unLatin1(body)
				local okD, layers = pcall(decodeTile, body)
				if okD then
					print(("Meridia map tile %d/%d: %d bytes, %d buildings, %d roads"):format(tx, ty, #body, #(layers.building or {}), #(layers.transportation or {})))
				end
				if not okD then
					warn("Meridia map tile decode failed", tileUrl, layers)
					layers = {}
				end
				for _, f in ipairs(layers.water or {}) do
					for _, ring in ipairs(f.rings) do
						local minx, miny, maxx, maxy = math.huge, math.huge, -math.huge, -math.huge
						for k = 1, #ring, 2 do
							minx, maxx = math.min(minx, ring[k]), math.max(maxx, ring[k])
							miny, maxy = math.min(miny, ring[k + 1]), math.max(maxy, ring[k + 1])
						end
						local a, b = toWorld(tx, ty, math.max(0, minx), math.max(0, miny)), toWorld(tx, ty, math.min(1, maxx), math.min(1, maxy))
						local size = b - a
						if size.X > 4 and size.Z > 4 and size.X * size.Z < metres * metres * 0.6 then
							part({ Size = Vector3.new(size.X, 0.4, size.Z), CFrame = CFrame.new((a + b) / 2 + Vector3.new(0, 0.05, 0)), Color = Color3.fromRGB(14, 32, 52), Material = Enum.Material.SmoothPlastic, CanCollide = false }, model)
						end
					end
				end
				for _, f in ipairs(layers.transportation or {}) do
					if f.type == 2 and ROAD_W[f.props.class] then
						local w = ROAD_W[f.props.class]
						for _, ring in ipairs(f.rings) do
							for k = 1, #ring - 3, 2 do
								local a = toWorld(tx, ty, ring[k], ring[k + 1])
								local b = toWorld(tx, ty, ring[k + 2], ring[k + 3])
								local len = (b - a).Magnitude
								if len > 2 then
									part({ Size = Vector3.new(w, 0.3, len + w * 0.5), CFrame = CFrame.lookAt((a + b) / 2 + Vector3.new(0, 0.2, 0), b + Vector3.new(0, 0.2, 0)), Color = Color3.fromRGB(70, 78, 88), Material = Enum.Material.SmoothPlastic, CanCollide = false }, model)
								end
							end
						end
					end
				end
				for _, f in ipairs(layers.building or {}) do
					if count >= MAX_BUILDINGS then
						break
					end
					local h = tonumber(f.props.render_height) or 8
					local mh = tonumber(f.props.render_min_height) or 0
					-- OpenFreeMap merges buildings of the same height into one multipolygon feature,
					-- so every outer ring is its own building (holes wind the other way and are skipped).
					for _, ring in ipairs(f.rings) do
					local area = 0
					for k = 1, #ring - 2, 2 do
						local k2 = k + 2 <= #ring - 1 and k + 2 or 1
						area += ring[k] * ring[k2 + 1] - ring[k2] * ring[k + 1]
					end
					if count < MAX_BUILDINGS and area > 0 and #ring >= 6 and h - mh >= 1 then
						-- Oriented box along the ring's longest edge.
						local pts = {}
						for k = 1, #ring, 2 do
							table.insert(pts, toWorld(tx, ty, ring[k], ring[k + 1]))
						end
						local best, axis = 0, Vector3.xAxis
						for k = 1, #pts - 1 do
							local e = pts[k + 1] - pts[k]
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
							local base = Vector3.new(c.X, mh + (h - mh) / 2, c.Z)
							local tall = h >= 40
							-- Dark street-view colours like the web game's dark 3D style.
							local shade = math.clamp(1 - h / 260, 0.35, 1)
							local b = part({
								Name = "Building",
								Size = Vector3.new(L, h - mh, W),
								CFrame = CFrame.fromMatrix(base, axis, Vector3.yAxis),
								Color = tall and Color3.fromRGB(40 * shade + 20, 52 * shade + 22, 66 * shade + 26) or Color3.fromRGB(70 * shade + 18, 76 * shade + 18, 86 * shade + 20),
								Material = tall and Enum.Material.Glass or Enum.Material.SmoothPlastic,
							}, model)
							if h >= 20 then
								for fl = 1, math.min(6, math.floor((h - mh) / 12)) do
									if (count + fl) % 3 ~= 0 then
										part({ Size = Vector3.new(L + 0.15, 0.8, W + 0.15), CFrame = CFrame.fromMatrix(Vector3.new(c.X, mh + fl * 11, c.Z), axis, Vector3.yAxis), Color = Color3.fromRGB(255, 210, 140), Material = Enum.Material.Neon, Transparency = 0.45, CanCollide = false }, b)
									end
								end
							end
							count += 1
							if count % 150 == 0 then
								task.wait()
							end
						end
					end
					end
					n += 1
					if n % 300 == 0 then
						task.wait()
					end
				end
			else
				warn("Meridia map tile failed", tileUrl, body)
			end
		end
	end
	if count == 0 then
		model:Destroy()
		error("no buildings loaded")
	end
	return model
end
return MapTiles

-- Real city streets from OpenFreeMap (the same vector tiles the web game's street view uses).
-- Downloads zoom-14 Mapbox Vector Tiles around a city, decodes buildings (with heights),
-- roads and water, and builds them as parts. 1 stud = 1 metre. Famous towers (web LANDMARKS) are built from parts nearby.
local HttpService = game:GetService("HttpService")

local MapTiles = {}
local Z = 14
local RADIUS = 1 -- tiles around the centre tile: 3x3
local MAX_BUILDINGS = 20000 -- candidates read from the tiles
local KEEP_BUILDINGS = 2500 -- downtown core actually sent to players (nearest the centre)
local ROAD_RADIUS = 1600 -- studs from the centre
-- A landmark just off the 3x3 tiles (in the next ring out, like the Eiffel Tower ~4 km west of Paris's centre point) gets its own
-- tile added to the map: one more download, one ground part, its water, the roads within LM_ROADS of the landmark and at most
-- LM_KEEP buildings nearest it (footprints, extruded on the client like the core)
local LM_RING = 2 -- tiles from the centre tile
local LM_ROADS = 800
local LM_KEEP = 300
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

-- Street view landmarks (web LANDMARKS index.html 3378 and landmark() after it): the Eiffel Tower, CN Tower, Space Needle and
-- Burj Khalifa built from plain parts at their real positions when they are within 1.5 km of the city centre. Same sizes in metres
-- as the web's procedural meshes; tapered pieces are a few stacked slices (about 20-30 parts per landmark). Daytime colours only.
MapTiles.LANDMARKS = {
	{ n = "eiffel", lat = 48.85837, lon = 2.29448 },
	{ n = "cn", lat = 43.64257, lon = -79.38714 },
	{ n = "needle", lat = 47.62054, lon = -122.34929 },
	{ n = "burj", lat = 25.19720, lon = 55.27440 },
}
local function hex(h)
	return Color3.fromRGB(bit32.rshift(h, 16) % 256, bit32.rshift(h, 8) % 256, h % 256)
end
local function landmark(name, base, parent)
	local m = Instance.new("Model")
	m.Name = "Landmark_" .. name
	local function pp(size, cf, col, glow)
		return part({ Size = size, CFrame = cf, Color = col, Material = glow and Enum.Material.Neon or Enum.Material.SmoothPlastic, CastShadow = true }, m)
	end
	-- web bx: box w x d, from height y up h
	local function bx(x, z, w, d, y, h, col, glow)
		pp(Vector3.new(math.max(0.2, w), math.max(0.2, h), math.max(0.2, d)), CFrame.new(base + Vector3.new(x, y + h / 2, z)), col, glow)
	end
	-- web cylv: round section from y up h, radius rb at the bottom to rt at the top (stacked slices for the taper)
	local function cylv(x, z, y, h, rb, rt, col, glow)
		local n = math.clamp(math.ceil(math.abs(rb - rt) / 3), 1, 4)
		for i = 0, n - 1 do
			local r = rb + (rt - rb) * (i + 0.5) / n
			local hh = h / n
			pp(Vector3.new(hh, math.max(0.2, 2 * r), math.max(0.2, 2 * r)), CFrame.new(base + Vector3.new(x, y + hh * (i + 0.5), z)) * CFrame.Angles(0, 0, math.pi / 2), col, glow).Shape = Enum.PartType.Cylinder
		end
	end
	-- web fr: square leg from (x0, y0, z0) to (x1, y1, z1), half-width s0 to s1 (two slices)
	local function fr(x0, z0, y0, x1, z1, y1, s0, s1, col)
		local a, b = base + Vector3.new(x0, y0, z0), base + Vector3.new(x1, y1, z1)
		for i = 0, 1 do
			local p0, p1 = a:Lerp(b, i / 2), a:Lerp(b, (i + 1) / 2)
			local w = 2 * (s0 + (s1 - s0) * (i + 0.5) / 2)
			local dir = (p1 - p0).Unit
			pp(Vector3.new(math.max(0.2, w), math.max(0.2, w), (p1 - p0).Magnitude), CFrame.lookAt((p0 + p1) / 2, p1, math.abs(dir.Y) > 0.99 and Vector3.xAxis or Vector3.yAxis), col)
		end
	end
	if name == "eiffel" then
		local rc = hex(0x6e5b49)
		for _, sg in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
			local sx, sz = sg[1], sg[2]
			fr(sx * 50, sz * 50, 0, sx * 21, sz * 21, 57, 9, 6, rc)
			fr(sx * 21, sz * 21, 57, sx * 7, sz * 7, 115, 6, 3.2, rc)
		end
		bx(0, 0, 48, 48, 56, 3, rc)
		bx(0, 0, 20, 20, 114, 3, rc)
		fr(0, 0, 115, 0, 0, 276, 7.5, 2.4, rc)
		bx(0, 0, 9, 9, 200, 2.5, rc)
		fr(0, 0, 276, 0, 0, 330, 2.4, 0.3, rc)
		bx(0, 0, 1, 1, 326, 6, hex(0xff5a4a), true)
	elseif name == "cn" then
		local cc = hex(0xc3c6ca)
		cylv(0, 0, 0, 340, 10, 4.2, cc)
		cylv(0, 0, 340, 10, 15, 15, cc)
		cylv(0, 0, 350, 6, 15, 7, hex(0x9aa0a6))
		cylv(0, 0, 356, 200, 3.6, 0.5, cc)
		bx(0, 0, 0.8, 0.8, 550, 5, hex(0xff4a3a), true)
	elseif name == "needle" then
		local wc = hex(0xeef0f2)
		cylv(0, 0, 0, 92, 13, 2.4, wc)
		cylv(0, 0, 92, 56, 2.4, 6.5, wc)
		cylv(0, 0, 146, 5, 14, 21.5, hex(0xcdb677))
		cylv(0, 0, 151, 5, 21.5, 13, wc)
		cylv(0, 0, 156, 14, 10, 0.8, wc)
		cylv(0, 0, 170, 14, 0.8, 0.4, wc)
	elseif name == "burj" then
		local gc = hex(0x9fb4c7)
		local y = 0
		for _, t in ipairs({ { 190, 19, 15 }, { 200, 15, 11 }, { 170, 11, 7 }, { 120, 7, 4 } }) do
			cylv(0, 0, y, t[1], t[2], t[3], gc)
			y += t[1]
		end
		cylv(0, 0, y, 150, 1.8, 0.3, gc)
		bx(0, 0, 0.8, 0.8, y + 120, 4, hex(0xff4a3a), true)
	end
	m.Parent = parent
	return m
end
-- web: a landmark is drawn within 1500 m of the street view camera. Roblox players walk the whole built map, so a landmark is built
-- when it stands on the map's ground: the 3x3 tiles around the city centre (Toronto, Dubai), or its own extra tile when it is in the
-- next ring out (the Eiffel Tower, ~4 km from Paris's centre point). Seattle is not a Roblox city.
-- Returns x, z (metres from the centre point), on (built), and the extra tile offset {dx, dy} when it needs one.
function MapTiles.LandmarkPos(city, lm)
	local cx, cy = lonLatToTile(city.lon, city.lat, Z)
	local metres = 40075016.686 * math.cos(math.rad(city.lat)) / 2 ^ Z
	local lx, ly = lonLatToTile(lm.lon, lm.lat, Z)
	local x, z = (lx - cx) * metres, (ly - cy) * metres
	local dx, dy = math.floor(lx) - math.floor(cx), math.floor(ly) - math.floor(cy)
	if math.abs(dx) <= RADIUS and math.abs(dy) <= RADIUS then
		-- inside the 3x3 tiles, away from the ground's edge: the tiles run from floor(c) - RADIUS to floor(c) + RADIUS + 1,
		-- so the ground is not centred on the city (TODO.md:197)
		local x0, x1 = (math.floor(cx) - RADIUS - cx) * metres, (math.floor(cx) + RADIUS + 1 - cx) * metres
		local z0, z1 = (math.floor(cy) - RADIUS - cy) * metres, (math.floor(cy) + RADIUS + 1 - cy) * metres
		return x, z, x > x0 + 60 and x < x1 - 60 and z > z0 + 60 and z < z1 - 60, nil
	end
	if math.abs(dx) <= LM_RING and math.abs(dy) <= LM_RING then
		return x, z, true, { dx, dy }
	end
	return x, z, false, nil
end
-- tile offsets (dx, dy from the centre tile) added to the 3x3 for landmarks in the next ring, and those landmarks' positions
-- (each tile once, even when two landmarks stand on the same ring-2 tile; every landmark's position is kept)
function MapTiles.Extra(city)
	local tiles, near, seen = {}, {}, {}
	for _, lm in ipairs(MapTiles.LANDMARKS) do
		local x, z, on, tile = MapTiles.LandmarkPos(city, lm)
		if on and tile then
			local key = tile[1] .. "/" .. tile[2]
			if not seen[key] then
				seen[key] = true
				table.insert(tiles, tile)
			end
			table.insert(near, { x, z })
		end
	end
	return tiles, near
end
function MapTiles.Landmarks(city, origin, parent)
	local out = {}
	for _, lm in ipairs(MapTiles.LANDMARKS) do
		local x, z, on = MapTiles.LandmarkPos(city, lm)
		if on then
			table.insert(out, landmark(lm.n, origin + Vector3.new(x, 0, z), parent))
		end
	end
	return out
end
-- Builds the city into `parent` around `origin`. Returns the model (errors if tiles can't be fetched).
MapTiles.Buildings = setmetatable({}, { __mode = "k" })
function MapTiles.Build(city, origin, parent)
	local url = templateUrl()
	local cx, cy = lonLatToTile(city.lon, city.lat, Z)
	local tx0, ty0 = math.floor(cx), math.floor(cy)
	local metres = 40075016.686 * math.cos(math.rad(city.lat)) / 2 ^ Z -- tile width in metres
	local model = Instance.new("Model")
	model.Name = "City"
	local span = metres * (2 * RADIUS + 1)
	part({ Name = "Ground", Size = Vector3.new(span + 400, 2, span + 400), CFrame = CFrame.new(origin + Vector3.new(0, -1, 0)), Color = Color3.fromRGB(40, 48, 56), Material = Enum.Material.SmoothPlastic }, model)
	local tiles = {}
	for dy = -RADIUS, RADIUS do
		for dx = -RADIUS, RADIUS do
			table.insert(tiles, { dx, dy })
		end
	end
	local extra, near = MapTiles.Extra(city)
	local isExtra = {}
	for _, e in ipairs(extra) do
		table.insert(tiles, e)
		isExtra[(tx0 + e[1]) .. "/" .. (ty0 + e[2])] = true
		-- its own ground (one part): the tile plus a 200 m margin, stretched to overlap the core ground so there is no gap
		local core = span / 2 + 200
		local function axis(lo)
			local a, b = lo * metres - 200, (lo + 1) * metres + 200
			return math.min(a, core - 50), math.max(b, -core + 50)
		end
		local x0, x1 = axis(tx0 + e[1] - cx)
		local z0, z1 = axis(ty0 + e[2] - cy)
		part({ Name = "GroundExtra", Size = Vector3.new(x1 - x0, 2, z1 - z0), CFrame = CFrame.new(origin + Vector3.new((x0 + x1) / 2, -1.01, (z0 + z1) / 2)), Color = Color3.fromRGB(40, 48, 56), Material = Enum.Material.SmoothPlastic }, model)
	end
	local function nearLm(p)
		for _, q in ipairs(near) do
			local ddx, ddz = p.X - origin.X - q[1], p.Z - origin.Z - q[2]
			if ddx * ddx + ddz * ddz < LM_ROADS * LM_ROADS then
				return true
			end
		end
		return false
	end
	local xblds = {} -- buildings from the extra tiles, kept apart from the downtown core
	model.Parent = parent
	local function toWorld(tx, ty, u, v)
		return origin + Vector3.new((tx + u - cx) * metres, 0, (ty + v - cy) * metres)
	end
	local count, n = 0, 0
	local blds, roads = {}, {}
	-- Download all tiles at once instead of one after another.
	local fetched, pending = {}, 0
	for _, td in ipairs(tiles) do
		do
			local tx, ty = tx0 + td[1], ty0 + td[2]
			local tileUrl = url:gsub("{z}", tostring(Z)):gsub("{x}", tostring(tx)):gsub("{y}", tostring(ty))
			pending += 1
			task.spawn(function()
				fetched[tileUrl] = { pcall(HttpService.GetAsync, HttpService, tileUrl, false) }
				pending -= 1
			end)
		end
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 30 do
		task.wait(0.1)
	end
	for _, td in ipairs(tiles) do
		do
			local tx, ty = tx0 + td[1], ty0 + td[2]
			local ext = isExtra[tx .. "/" .. ty]
			local tileUrl = url:gsub("{z}", tostring(Z)):gsub("{x}", tostring(tx)):gsub("{y}", tostring(ty))
			local ok, body = table.unpack(fetched[tileUrl] or { false, "timed out" })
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
								if len > 2 and (((a + b) / 2 - origin).Magnitude < ROAD_RADIUS or (ext and nearLm((a + b) / 2))) then
									-- Sent to the client, which merges roads into a few meshes (no thousands of parts to replicate).
									local r1 = function(v)
										return math.floor(v * 10 + 0.5) / 10
									end
									table.insert(roads, { r1(a.X - origin.X), r1(a.Z - origin.Z), r1(b.X - origin.X), r1(b.Z - origin.Z), w })
								end
							end
						end
					end
				end
				for _, f in ipairs(layers.building or {}) do
					if (ext and #xblds or count) >= MAX_BUILDINGS then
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
					if (ext and #xblds or count) < MAX_BUILDINGS and area > 0 and #ring >= 6 and h - mh >= 1 and math.abs(area) * metres * metres * 0.5 >= 25 then -- skip sheds under 25 m²
						-- Oriented box along the ring's longest edge.
						local pts = {}
						for k = 1, #ring, 2 do
							table.insert(pts, toWorld(tx, ty, ring[k], ring[k + 1]))
						end
						-- Footprint is sent to the client, which extrudes it with lit window textures (web style).
						local flat = table.create(#pts * 2)
						for _, p in ipairs(pts) do
							table.insert(flat, math.floor((p.X - origin.X) * 10 + 0.5) / 10)
							table.insert(flat, math.floor((p.Z - origin.Z) * 10 + 0.5) / 10)
						end
						if ext then
							table.insert(xblds, { flat, mh, h })
						else
							table.insert(blds, { flat, mh, h })
							count += 1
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
	-- Light version: keep only the downtown core, nearest the city centre.
	local function d2(b)
		return b[1][1] * b[1][1] + b[1][2] * b[1][2]
	end
	table.sort(blds, function(a, b)
		return d2(a) < d2(b)
	end)
	for k = #blds, KEEP_BUILDINGS + 1, -1 do
		blds[k] = nil
	end
	-- the extra tiles: the LM_KEEP buildings nearest their landmark
	if #xblds > 0 then
		local function dl(b)
			local best = math.huge
			for _, q in ipairs(near) do
				local ddx, ddz = b[1][1] - q[1], b[1][2] - q[2]
				best = math.min(best, ddx * ddx + ddz * ddz)
			end
			return best
		end
		table.sort(xblds, function(a, b)
			return dl(a) < dl(b)
		end)
		for k = 1, math.min(LM_KEEP, #xblds) do
			table.insert(blds, xblds[k])
		end
	end
	MapTiles.Buildings[model] = blds
	local okL, eL = pcall(MapTiles.Landmarks, city, origin, model)
	if not okL then
		warn("Meridia landmarks failed", eL)
	end
	return model, blds, roads
end
return MapTiles

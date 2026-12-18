-- Stub tests for the street view landmarks in server/MapTiles.lua (web LANDMARKS index.html 3378 and landmark() after it).
-- MapTiles.lua uses Roblox globals (game, Instance, Vector3, CFrame, Color3, Enum), so its source is passed in as an argument and
-- loaded with loadstring + setfenv into a stub environment with tiny stand-ins for them.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_landmarks.luau -a "$(cat roblox/src/server/MapTiles.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass MapTiles.lua source as an argument (see header)")

local Data = require("../src/shared/GameData")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end

-- ---------- minimal Roblox stand-ins ----------
local V3 = {}
V3.__index = function(v, k)
	if k == "Magnitude" then
		return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
	elseif k == "Unit" then
		local m = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
		return V3.new(v.X / m, v.Y / m, v.Z / m)
	elseif k == "Lerp" then
		return function(a, b, t)
			return a + (b - a) * t
		end
	end
	return nil
end
function V3.new(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V3)
end
V3.__add = function(a, b)
	return V3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
V3.__sub = function(a, b)
	return V3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
V3.__mul = function(a, b)
	return V3.new(a.X * b, a.Y * b, a.Z * b)
end
V3.__div = function(a, b)
	return V3.new(a.X / b, a.Y / b, a.Z / b)
end
local Vector3 = { new = V3.new, xAxis = V3.new(1, 0, 0), yAxis = V3.new(0, 1, 0) }
local CFm = {}
CFm.__mul = function(a, _)
	return a
end
local CFrame = {
	new = function(p)
		return setmetatable({ Position = p }, CFm)
	end,
	lookAt = function(p, at, up)
		local d = (at - p).Unit
		assert(math.abs(d.X * up.X + d.Y * up.Y + d.Z * up.Z) < 0.999, "lookAt up vector parallel to the look direction")
		return setmetatable({ Position = p }, CFm)
	end,
	Angles = function()
		return setmetatable({ Position = V3.new() }, CFm)
	end,
}
local parts = {}
local Instance = {
	new = function(cls)
		local o = { ClassName = cls }
		if cls == "Part" then
			table.insert(parts, o)
		end
		return o
	end,
}
local Enum = setmetatable({}, {
	__index = function(_, k)
		return setmetatable({}, { __index = function(_, k2)
			return k .. "." .. k2
		end })
	end,
})
local game = { GetService = function() return {} end }
local env = setmetatable({ game = game, Instance = Instance, Vector3 = Vector3, CFrame = CFrame, Color3 = { fromRGB = function(r, g, b) return { r, g, b } end }, Enum = Enum }, { __index = getfenv(1) })
local f = assert(loadstring(src, "MapTiles"))
setfenv(f, env)
local M = f()

check("LANDMARKS: four towers at their web positions", M.LANDMARKS and #M.LANDMARKS == 4 and M.LANDMARKS[1].n == "eiffel" and M.LANDMARKS[2].lat == 43.64257 and M.LANDMARKS[4].lon == 55.27440)
if not (M.LANDMARKS and M.LandmarkPos and M.Landmarks) then
	print(("landmarks: %d passed, %d failed"):format(pass, fail))
	error("landmark API missing")
end

local function city(n)
	for _, c in ipairs(Data.Cities) do
		if c.name == n then
			return c
		end
	end
end
local Toronto, Dubai, Paris = city("Toronto"), city("Dubai"), city("Paris")
local function topOf(p)
	-- a cylinder lies along X and is turned upright, so its length is Size.X
	local h = p.Shape == "PartType.Cylinder" and p.Size.X or p.Size.Y
	return p.CFrame.Position.Y + h / 2 - 5
end
local function build(c)
	parts = {}
	local holder = {}
	local out = M.Landmarks(c, V3.new(1000, 5, -2000), holder)
	return out, parts
end
do
	local x, z, on = M.LandmarkPos(Toronto, M.LANDMARKS[2])
	check("CN Tower on Toronto's map, about 1 km out", on and math.sqrt(x * x + z * z) > 500 and math.sqrt(x * x + z * z) < 1500, x .. "," .. z)
	local ex, ez, onP, tileP = M.LandmarkPos(Paris, M.LANDMARKS[1])
	check("Eiffel Tower ~4 km west of Paris's centre point", ex < -3800 and ex > -4400 and math.abs(ez) < 500, ex .. "," .. ez)
	check("Eiffel Tower is built on an extra tile next to the 3x3", onP and tileP and tileP[1] == -2 and tileP[2] == 0, tileP and (tileP[1] .. "," .. tileP[2]))
	local xt, xn = M.Extra(Paris)
	check("Paris map gets exactly one extra tile", #xt == 1 and #xn == 1 and xn[1][1] == ex)
	-- two landmarks on the same ring-2 tile: the tile is added once, both positions kept
	table.insert(M.LANDMARKS, { n = "eiffel2", lat = M.LANDMARKS[1].lat + 0.0005, lon = M.LANDMARKS[1].lon + 0.0005 })
	local dt, dn = M.Extra(Paris)
	table.remove(M.LANDMARKS)
	check("shared extra tile added once", #dt == 1 and #dn == 2 and dt[1][1] == -2 and dt[1][2] == 0, #dt .. "/" .. #dn)
	check("Toronto and Dubai need no extra tile", #M.Extra(Toronto) == 0 and #M.Extra(Dubai) == 0)
	-- a landmark three tiles out stays unbuilt (the map grows by one ring at most)
	local far = { name = "Far", lat = 48.85837, lon = 2.29448 + 0.09 }
	local _, _, onF = M.LandmarkPos(far, M.LANDMARKS[1])
	check("three tiles out: not built", not onF and #M.Extra(far) == 0)
	local out, ps = build(Toronto)
	check("Toronto builds one landmark", #out == 1 and out[1].Name == "Landmark_cn")
	check("CN Tower part count modest", #ps > 4 and #ps <= 30, #ps)
	local top = 0
	for _, p in ipairs(ps) do
		top = math.max(top, topOf(p))
		check("parts anchored", p.Anchored == true)
	end
	check("CN Tower reaches ~555 m above the ground (web 550 + 5 light)", top > 550 and top < 560, top)
	local out2, ps2 = build(Dubai)
	check("Dubai builds the Burj Khalifa", #out2 == 1 and out2[1].Name == "Landmark_burj")
	local top2 = 0
	for _, p in ipairs(ps2) do
		top2 = math.max(top2, topOf(p))
	end
	check("Burj height ~830 m (680 + 150 spire)", top2 > 820 and top2 < 840, top2)
	check("Burj part count modest", #ps2 <= 30, #ps2)
	local out3, ps3 = build(Paris)
	check("Paris builds the Eiffel Tower", #out3 == 1 and out3[1].Name == "Landmark_eiffel")
	check("Eiffel part count modest", #ps3 > 4 and #ps3 <= 30, #ps3)
	local top3 = 0
	for _, p in ipairs(ps3) do
		top3 = math.max(top3, topOf(p))
	end
	check("Eiffel Tower ~330 m (web 326 + 6 light)", top3 > 325 and top3 < 335, top3)
end
-- every landmark, built on its own at the origin: legs, neon light, sizes positive
do
	for _, lm in ipairs(M.LANDMARKS) do
		parts = {}
		local fake = { name = "X", lat = lm.lat, lon = lm.lon }
		local out = M.Landmarks(fake, V3.new(0, 0, 0), {})
		local okSize, neon = true, 0
		for _, p in ipairs(parts) do
			okSize = okSize and p.Size.X > 0 and p.Size.Y > 0 and p.Size.Z > 0
			if p.Material == "Material.Neon" then
				neon += 1
			end
		end
		check(lm.n .. " built at its own spot", #out == 1)
		check(lm.n .. " sizes positive", okSize)
		check(lm.n .. " parts modest", #parts <= 30, #parts)
		check(lm.n .. " light count", neon == (lm.n == "needle" and 0 or 1), neon)
	end
end

print(("landmarks: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

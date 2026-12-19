-- Stub tests for the weather storms in Shared/WorldExtras.lua (web WEEK, rng, stormsOfWeek, activeStorms, stormCenter, stormAt,
-- stormMult, index.html 3784-3801) and the x0.85 storm cut in World.EvMult (web _evMult).
-- Expected values were made by running the web functions in node (week 2900, 2901 and 2950; times in seconds).
-- WorldExtras.lua and World.lua read `script.Parent` at load and the luau CLI sandboxes required modules, so their sources are passed
-- in as arguments and loaded with loadstring + setfenv into a stub environment.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_weather.luau -a "$(cat roblox/src/shared/WorldExtras.lua)" "$(cat roblox/src/shared/World.lua)"
local gxSrc, worldSrc = ...
assert(type(gxSrc) == "string" and #gxSrc > 1000, "pass WorldExtras.lua source as an argument (see header)")
assert(type(worldSrc) == "string" and #worldSrc > 500, "pass World.lua source as the 2nd argument (see header)")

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
local function near(a, b, eps)
	return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6)
end

local clock = 1.8e9
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })
local Stubs = { GameData = Data, Civil = {
	CityMult = function()
		return 1
	end,
} }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
local GX = load(gxSrc, "WorldExtras")
Stubs.WorldExtras = GX
local World = load(worldSrc, "World")

check("GX.Storms exists", type(GX.Storms) == "function" and type(GX.StormAt) == "function" and type(GX.StormsOfWeek) == "function")
if type(GX.Rng) ~= "function" or type(GX.StormsOfWeek) ~= "function" then
	-- wave 5: wxNews (3838): one line per storm, once
do
	local x = GX.StormsOfWeek(2900)[1]
	local now = x.start + 60
	local s, log = {}, {}
	GX.WxNews(s, log, now)
	local n = #log
	check("wxNews: a line for the new storm", n >= 1 and log[1]:find("^Storm system forming") ~= nil and log[1]:find(("· %dh"):format(math.floor((x["end"] - now) / 3600 + 0.5)), 1, true) ~= nil, log[1])
	GX.WxNews(s, log, now + 30)
	check("wxNews: not repeated", #log == n)
	GX.WxNews(s, log, now + 30 * 86400)
	check("wxNews: old ids dropped", s.wxs[x.id] == nil)
end
print(("weather: %d passed, %d failed"):format(pass, fail))
	error("tests failed")
end

-- mulberry32 matches the web rng
do
	local r = GX.Rng(12345)
	local a, b, c = r(), r(), r()
	check("rng 1", near(a, 0.979728267761, 1e-11), a)
	check("rng 2", near(b, 0.3067522645, 1e-11), b)
	check("rng 3", near(c, 0.484205421526, 1e-11), c)
end

-- the storms of a week match the web (week number, start/end in seconds, position, radius, drifted centre half-way)
local REF = {
	{ w = 2900, id = "2900-0.096", start = 1753978112.9196506, e = 1753995965.1258135, lat = -24.24801677, lon = 54.033141425, rad = 5.462396648, spin = 1, clon = 53.800514171, clat = -23.617245438 },
	{ w = 2900, id = "2900-0.604", start = 1754285265.0422363, e = 1754306111.717371, lat = 19.121743338, lon = 42.313936986, rad = 7.390496515, spin = 1, clon = 41.520057131, clat = 19.080841857 },
	{ w = 2901, id = "2901-0.211", start = 1754652414.642196, e = 1754670003.4870248, lat = -11.945752478, lon = 71.918475414, rad = 6.578661298, spin = -1, clon = 71.569293701, clat = -11.805210424 },
	{ w = 2901, id = "2901-0.780", start = 1754996401.9528613, e = 1755012711.0218632, lat = 46.795925214, lon = -62.720681895, rad = 8.262032423, spin = 1, clon = -63.435571454, clat = 46.918289899 },
	{ w = 2950, id = "2950-0.064", start = 1784198555.0562556, e = 1784214343.190782, lat = -42.935719439, lon = -107.999948887, rad = 6.016435017, spin = -1, clon = -108.527121151, clat = -43.220317207 },
	{ w = 2950, id = "2950-0.802", start = 1784645192.9110293, e = 1784665873.1548097, lat = 21.898918152, lon = -91.294809747, rad = 6.831600858, spin = 1, clon = -90.914923966, clat = 22.239105425 },
}
local byW = {}
for _, R in ipairs(REF) do
	byW[R.w] = byW[R.w] or 0
	byW[R.w] += 1
	local x = GX.StormsOfWeek(R.w)[byW[R.w]]
	local tag = R.id
	check("storm id " .. tag, x and x.id == R.id, x and x.id)
	if x then
		check("storm start " .. tag, near(x.start, R.start, 1e-3), x.start)
		check("storm end " .. tag, near(x["end"], R.e, 1e-3), x["end"])
		check("storm lat/lon " .. tag, near(x.lat, R.lat) and near(x.lon, R.lon))
		check("storm radius " .. tag, near(x.rad, R.rad) and x.spin == R.spin)
		local lon, lat = GX.StormCenter(x, (x.start + x["end"]) / 2)
		check("storm centre " .. tag, near(lon, R.clon) and near(lat, R.clat), ("%f,%f"):format(lon, lat))
	end
end
check("two storms a week", #GX.StormsOfWeek(2950) == 2)
check("4-6 hours each", (function()
	for w = 2800, 3000 do
		for _, x in ipairs(GX.StormsOfWeek(w)) do
			local h = (x["end"] - x.start) / 3600
			if h < 4 or h > 6 then
				return false
			end
		end
	end
	return true
end)())

-- activeStorms: blowing between start and end, also last week's storm on a week boundary
do
	local R = REF[5]
	check("active inside", #GX.Storms(R.start + 10) == 1 and GX.Storms(R.start + 10)[1].id == R.id)
	check("not active before", #GX.Storms(R.start - 10) == 0)
	check("not active at end", #GX.Storms(R.e) == 0)
	local wk = { id = "edge", start = 2951 * GX.WEEK - 3600, ["end"] = 2951 * GX.WEEK + 3600, lat = 0, lon = 0, hd = 0, spd = 0, rad = 5, spin = 1 }
	local prev = GX.StormsOfWeek(2950)
	table.insert(prev, wk)
	local found = false
	for _, s in ipairs(GX.Storms(2951 * GX.WEEK + 60)) do
		found = found or s.id == "edge"
	end
	check("last week's storm still blowing after the week turns", found)
	table.remove(prev)
end

-- stormAt over a city, great-circle radius
do
	local R = REF[6]
	local mid = (R.start + R.e) / 2
	check("stormAt centre", GX.StormAt({ lon = R.clon, lat = R.clat }, mid) ~= nil)
	check("stormAt just inside radius", GX.StormAt({ lon = R.clon, lat = R.clat + R.rad - 0.05 }, mid) ~= nil)
	check("stormAt just outside radius", GX.StormAt({ lon = R.clon, lat = R.clat + R.rad + 0.05 }, mid) == nil)
	check("stormAt after it ends", GX.StormAt({ lon = R.clon, lat = R.clat }, R.e + 1) == nil)
	check("great circle wraps the date line", near(GX.GeoDeg(179.5, 0, -179.5, 0), 1, 1e-9))
	check("bad city is no storm", GX.StormAt(nil, mid) == nil and GX.StormAt({}, mid) == nil)
end

-- stormMult / World.EvMult: x0.85 for a city under a storm, 1 elsewhere
do
	local hit, miss
	local t
	for w = 2860, 3000 do
		for _, x in ipairs(GX.StormsOfWeek(w)) do
			local m = (x.start + x["end"]) / 2
			for i, c in ipairs(Data.Cities) do
				if not hit and GX.StormAt(c, m) then
					hit, t = i, m
				end
			end
			if hit then
				break
			end
		end
		if hit then
			break
		end
	end
	check("some city gets a storm", hit ~= nil)
	if hit then
		for i, c in ipairs(Data.Cities) do
			if not GX.StormAt(c, t) then
				miss = i
				break
			end
		end
		clock = t
		check("stormMult 0.85 under a storm", GX.StormMult(hit, t) == 0.85)
		check("stormMult 1 elsewhere", GX.StormMult(miss, t) == 1)
		check("EvMult x0.85 under a storm", near(World.EvMult({}, hit), 0.85, 1e-12), World.EvMult({}, hit))
		check("EvMult with a boom and a storm", near(World.EvMult({ events = { [tostring(hit)] = { m = 1.6, d = 2 } } }, hit), 1.6 * 0.85, 1e-12))
		check("EvMult 1 without a storm", World.EvMult({}, miss) == 1)
		check("StormNear names a city", type(GX.StormNear(GX.Storms(t)[1], t)) == "string")
	end
end

-- wave 5: wxNews (3838): one line per storm, once
do
	local x = GX.StormsOfWeek(2900)[1]
	local now = x.start + 60
	local s, log = {}, {}
	GX.WxNews(s, log, now)
	local n = #log
	check("wxNews: a line for the new storm", n >= 1 and log[1]:find("^Storm system forming") ~= nil and log[1]:find(("· %dh"):format(math.floor((x["end"] - now) / 3600 + 0.5)), 1, true) ~= nil, log[1])
	GX.WxNews(s, log, now + 30)
	check("wxNews: not repeated", #log == n)
	GX.WxNews(s, log, now + 30 * 86400)
	check("wxNews: old ids dropped", s.wxs[x.id] == nil)
end
print(("weather: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

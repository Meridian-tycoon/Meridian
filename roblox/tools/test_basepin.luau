-- Stub tests for Shared/BasePin.lua (the 🏰 base pin on the globe, web mbaSync 15764; PR 4 of roblox-plan/military-units.md)
-- and the PR 4 polish in Shared/BaseView.lua: the pin's lat/lon -> globe maths against the server's own latLonToVector (read
-- from Main.server.lua, the function that places the city parts), hidden with no base, rebuilt only when the base moves, the
-- tap routing (flies the globe, offers "Visit base" with W.mba's guards: refused on a trip / inside another room), the whole
-- base's part count at low trim (< 400) and full detail (< 1,500) at all four land sizes with every building at level 10 and
-- the largest unit display, a change of graphics trim rebuilding the whole compound, and a full visit (compound, buildings,
-- units, timers) leaving no instances or threads behind. The modules read `script.Parent` and Roblox globals at load and
-- the luau CLI sandboxes required modules, so their sources are passed in. Main.server.lua / Main.client.lua are too big
-- for one argument, so only the server's latLonToVector and the client's BasePin lines are passed.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_basepin.luau -a "$(cat roblox/src/shared/BasePin.lua)" "$(cat roblox/src/shared/BaseView.lua)" "$(cat roblox/src/shared/Army.lua)" "$(cat roblox/src/shared/Office.lua)" "$(sed -n '/^local function latLonToVector/,/^end/p' roblox/src/server/Main.server.lua)" "$(grep -n 'BasePin\|local ci = pickCity(Vector2\|local c = type(i)\|^local function focusCity\|^local street\b' roblox/src/client/Main.client.lua)"
local bpSrc, bvSrc, armySrc, offSrc, llSrc, clientLines = ...
assert(type(bpSrc) == "string" and #bpSrc > 1000 and type(bvSrc) == "string" and #bvSrc > 1000 and type(armySrc) == "string" and type(offSrc) == "string", "pass BasePin.lua, BaseView.lua, Army.lua and Office.lua sources (see header)")
assert(type(llSrc) == "string" and llSrc:find("latLonToVector"), "pass the server's latLonToVector (see header)")
assert(type(clientLines) == "string" and #clientLines > 0, "pass the client's BasePin lines (see header)")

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

-- ---------- Roblox stubs ----------
local V = {}
V.__index = V
local function vec(x, y, z)
	return setmetatable({ X = x, Y = y, Z = z }, V)
end
V.__add = function(a, b)
	return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
V.__sub = function(a, b)
	return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
V.__mul = function(a, b)
	if type(a) == "number" then
		a, b = b, a
	end
	return vec(a.X * b, a.Y * b, a.Z * b)
end
V.__div = function(a, b)
	return vec(a.X / b, a.Y / b, a.Z / b)
end
function V.Dot(a, b)
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
V.__index = function(t, k)
	if k == "Magnitude" then
		return math.sqrt(t.X * t.X + t.Y * t.Y + t.Z * t.Z)
	end
	return V[k]
end
local Vector3 = { new = vec, zero = vec(0, 0, 0), one = vec(1, 1, 1) }
local CF = {}
CF.__index = CF
CF.__mul = function(a)
	return a
end
local function cf(p)
	return setmetatable({ Position = p, Rotation = 0 }, CF)
end
local CFrame = {
	new = function(p)
		return cf(type(p) == "table" and p or vec(0, 0, 0))
	end,
	lookAt = function(p)
		return cf(p)
	end,
	Angles = function()
		return cf(vec(0, 0, 0))
	end,
}
local any = setmetatable({}, {
	__index = function(t)
		return t
	end,
})

local created, destroyed, live = 0, 0, {}
local function signal()
	local sg = {}
	function sg:Connect(fn)
		self.fn = fn
		return {}
	end
	function sg:Fire(...)
		if self.fn then
			self.fn(...)
		end
	end
	return sg
end
local Inst = {}
Inst.__index = function(t, k)
	local raw = rawget(t, "_p")
	if raw[k] ~= nil then
		return raw[k]
	end
	if k == "Position" and raw.CFrame then
		return raw.CFrame.Position
	end
	return Inst[k]
end
Inst.__newindex = function(t, k, v)
	local raw = rawget(t, "_p")
	if k == "Parent" then
		local old = raw.Parent
		if old and rawget(old, "_kids") then
			old._kids[t] = nil
		end
		if v and rawget(v, "_kids") then
			v._kids[t] = true
		end
	end
	raw[k] = v
end
function Inst:Destroy()
	if rawget(self, "_dead") then
		return
	end
	for c in pairs(self._kids) do
		c:Destroy()
	end
	rawset(self, "_dead", true)
	live[self] = nil
	destroyed += 1
	self.Parent = nil
end
function Inst:GetChildren()
	local out = {}
	for c in pairs(self._kids) do
		table.insert(out, c)
	end
	return out
end
local function newInst(cls)
	local o = setmetatable({ _p = { ClassName = cls }, _kids = {} }, Inst)
	if cls == "ProximityPrompt" then
		o._p.Triggered = signal()
	elseif cls == "TextButton" then
		o._p.Activated = signal()
	end
	created += 1
	live[o] = true
	return o
end
local Instance = { new = newInst }
local function folder(name)
	return setmetatable({ _p = { Name = name }, _kids = {} }, Inst)
end
local workspaceStub = folder("Workspace")
workspaceStub._p.CurrentCamera = { CameraType = "Scriptable" }
local planet, gui = folder("Planet"), folder("MeridiaUI")

local hrp = { CFrame = cf(vec(5, 260, 5)), AssemblyLinearVelocity = vec(0, 0, 0), Anchored = true }
local hum = { WalkSpeed = 0, PlatformStand = true, Sit = false }
local character = {
	FindFirstChild = function(_, n)
		return n == "HumanoidRootPart" and hrp or nil
	end,
	FindFirstChildOfClass = function(_, n)
		return n == "Humanoid" and hum or nil
	end,
}
local player = { Character = character, CameraMaxZoomDistance = 400, CameraMinZoomDistance = 2, WaitForChild = function()
	error("no PlayerModule in the stub")
end }
local Lighting = { Ambient = "amb", OutdoorAmbient = "oamb", Brightness = 1, ClockTime = 3, FogEnd = 500 }
local game = {
	GetService = function(_, n)
		if n == "Players" then
			return { LocalPlayer = player }
		elseif n == "Lighting" then
			return Lighting
		elseif n == "RunService" then -- BaseView.Enter radar spin hook
			return { Heartbeat = { Connect = function()
				return { Disconnect = function() end }
			end } }
		end
		return any
	end,
}
-- task stub: threads (BaseView's 1-second loop, BasePin's offer timer) are kept so tests can see what is left and run them
local threads, delays = {}, {}
local Task = {
	spawn = function(fn)
		local t = { fn = fn }
		threads[t] = true
		return t
	end,
	cancel = function(t)
		threads[t] = nil
	end,
	delay = function(sec, fn)
		local t = { sec = sec, fn = fn }
		table.insert(delays, t)
		return t
	end,
	wait = function() end,
}
local Config = { GlobeRadius = 160, GlobeCenter = vec(0, 260, 0) }
local Mods = { GameData = Data, BaseModels = require("../src/shared/BaseModels"), Config = Config }
local inRoom = false -- another Interior room open (BaseView.Busy)
Mods.Interior = {
	InRoom = function()
		return inRoom
	end,
	Active = function()
		return inRoom or (Mods.BaseView ~= nil and Mods.BaseView.Active())
	end,
}
local Units = {
	WaitForChild = function(_, n)
		return { _unit = n }
	end,
}
local Shared = {
	WaitForChild = function(_, n)
		if n == "BaseUnits" then
			return Units
		end
		return n
	end,
}
local env = setmetatable({
	script = { Parent = Shared },
	game = game,
	workspace = workspaceStub,
	Instance = Instance,
	Vector3 = Vector3,
	Vector2 = { new = function(x, y)
		return { X = x, Y = y }
	end },
	CFrame = CFrame,
	Color3 = { fromHex = function(h)
		return h
	end, fromRGB = function(r, g, b)
		return { r, g, b }
	end, new = function(r, g, b)
		return { r, g, b }
	end },
	Enum = any,
	UDim = { new = function(a, b)
		return { a, b }
	end },
	UDim2 = { fromOffset = function(x, y)
		return { 0, x, 0, y }
	end, fromScale = function(x, y)
		return { x, 0, y, 0 }
	end, new = function(a, b, c, d)
		return { a, b, c, d }
	end },
	task = Task,
}, { __index = getfenv(1) })
env.require = function(n)
	if type(n) == "table" and n._unit then
		return require("../src/shared/BaseUnits/" .. n._unit)
	end
	local m = Mods[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	Mods[name] = f()
	return Mods[name]
end
Mods.Office = load(offSrc, "Office")
Mods.Army = load(armySrc, "Army")
local BV = load(bvSrc, "BaseView")
local BP = load(bpSrc, "BasePin")
local BM = Mods.BaseModels
local latLonToVector
do
	local f, err = loadstring(llSrc .. "\nreturn latLonToVector", "=latLonToVector")
	assert(f, err)
	setfenv(f, env)
	latLonToVector = f()
end

local SIZES = { "Small", "Medium", "Large", "Vast" }
local NOW = os.time()
local function base(sz, b, units, extra)
	local s = { cash = 5e9, pol = { c = "Canada", r = 3, mil = { units = units or { inf = 240, arm = 12, air = 5, log = 10 } } }, wars = {}, set = { gfx = "high" },
		mbase = { cty = "Canada", lat = 55, lon = -100, km = 300, near = 1, sz = sz, cap = 20, pl = 20, b = b or {}, at = NOW - 99 } }
	for k, v in pairs(extra or {}) do
		s[k] = v
	end
	return s
end
local function all(lv)
	local b = {}
	for _, k in ipairs(BM.KEYS) do
		b[k] = { lv = lv }
	end
	return b
end
local function copy(t)
	if type(t) ~= "table" then
		return t
	end
	local o = {}
	for k, v in pairs(t) do
		o[k] = copy(v)
	end
	return o
end
local function deep(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not deep(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end
local function nlive()
	local n = 0
	for _ in pairs(live) do
		n += 1
	end
	return n
end
local function nthreads()
	local n = 0
	for _ in pairs(threads) do
		n += 1
	end
	return n
end
local function find(root, name)
	local out = {}
	local function walk(o)
		for c in pairs(rawget(o, "_kids")) do
			if c.Name == name or c.ClassName == name then
				table.insert(out, c)
			end
			walk(c)
		end
	end
	walk(root)
	return out
end
local function close(a, b)
	return (a - b).Magnitude < 1e-9
end

-- ---------- pin maths: the server's latLonToVector (the city parts) ----------
do
	local C, R = Config.GlobeCenter, Config.GlobeRadius
	local okAll, worst = true, 0
	for lat = -85, 85, 17 do
		for lon = -180, 180, 15 do
			local a, b = BP.Dir(lat, lon), latLonToVector(lat, lon, 1)
			worst = math.max(worst, (a - b).Magnitude)
			okAll = okAll and close(a, b)
		end
	end
	check("Dir == server latLonToVector(lat, lon, 1) on a lat/lon grid", okAll, worst)
	local m = { lat = 55.5, lon = -100.25 }
	check("Pos == C + latLonToVector(lat, lon, R + 1) (the rig markers' lift)", close(BP.Pos(m, C, R), C + latLonToVector(m.lat, m.lon, R + 1)))
	-- the pin over a city sits on the same ray as that city's part (server: C + latLonToVector(c.lat, c.lon, R + 1.2))
	local okC = true
	for _, c in ipairs(Data.Cities) do
		local cityPart = C + latLonToVector(c.lat, c.lon, R + 1.2)
		local pin = BP.Pos({ lat = c.lat, lon = c.lon }, C, R)
		okC = okC and close((cityPart - C) / (R + 1.2), (pin - C) / (R + 1))
	end
	check("a pin at a city's lat/lon lies on that city part's ray, for every city (" .. #Data.Cities .. ")", okC)
	check("the pin floats 1 stud above the surface", math.abs((BP.Pos(m, C, R) - C).Magnitude - (R + 1)) < 1e-9)
end

-- ---------- Sig ----------
check("sig: no state", BP.Sig(nil) == "")
check("sig: no base", BP.Sig({}) == "")
check("sig: lat,lon", BP.Sig(base("Small")) == "55,-100")
check("sig: junk lat", BP.Sig({ mbase = { lat = "x", lon = 3 } }) == "")
check("sig: NaN lon", BP.Sig({ mbase = { lat = 1, lon = 0 / 0 } }) == "")
check("sig: inf lat", BP.Sig({ mbase = { lat = math.huge, lon = 3 } }) == "")
check("sig: lat out of range", BP.Sig({ mbase = { lat = 200, lon = 3 } }) == "")
check("sig: lon out of range", BP.Sig({ mbase = { lat = 10, lon = -181 } }) == "")
check("sig: edge values ok", BP.Sig({ mbase = { lat = -90, lon = 180 } }) == "-90,180")
check("close hides the offer", type(BP.Close) == "function")
check("sig: missing lon", BP.Sig({ mbase = { lat = 1 } }) == "")

-- ---------- Hit (pure) ----------
do
	local v = { X = 200, Y = 300 }
	check("hit: on the pill", BP.Hit(v, true, { X = 200, Y = 290 }))
	check("hit: the anchor point itself", BP.Hit(v, true, { X = 200, Y = 300 }))
	check("hit: pill edge + slop", BP.Hit(v, true, { X = 200 + BP.W / 2 + BP.SLOP, Y = 300 - BP.H - BP.SLOP }))
	check("hit: just outside", not BP.Hit(v, true, { X = 200 + BP.W / 2 + BP.SLOP + 1, Y = 300 }))
	check("hit: below the anchor (the pill stands on it)", not BP.Hit(v, true, { X = 200, Y = 300 + BP.SLOP + 1 }))
	check("hit: behind the camera", not BP.Hit(v, false, { X = 200, Y = 290 }))
end

-- ---------- Sync: hidden with no base, rebuilt only when the base moves ----------
local flown, visited, toasts = {}, {}, {}
local deps = {
	planet = planet, gui = gui, C = Config.GlobeCenter, R = Config.GlobeRadius,
	fly = function(m)
		table.insert(flown, m)
	end,
	visit = function(m)
		table.insert(visited, m)
	end,
	toast = function(msg)
		table.insert(toasts, msg)
	end,
}
do
	local c0 = created
	check("sync before Init keeps the state only", BP.Sync(base("Small")) == false and created == c0 and not BP.Shown())
	BP.Sync({ cash = 1 }) -- no base yet when the globe is set up
	check("Init with no base: no pin", BP.Init(deps) == false and not BP.Shown() and created == c0)
	local s = base("Medium")
	local before = copy(s)
	check("base sited: pin made", BP.Sync(s) == true and BP.Shown())
	local pins = find(planet, "BasePin")
	local bbs = find(gui, "BillboardGui")
	check("one anchor part in the Planet and one BillboardGui", #pins == 1 and #bbs == 1 and bbs[1].Adornee == pins[1])
	local p = pins[1]
	check("anchor: invisible, anchored, no collide / query / touch", p.Transparency == 1 and p.Anchored and not p.CanCollide and not p.CanQuery and not p.CanTouch)
	check("anchor at the base's lat/lon", close(p.CFrame.Position, BP.Pos(s.mbase, deps.C, deps.R)))
	local bb = bbs[1]
	check("pill: not always on top (the globe hides the far side), max distance 6 radii", bb.AlwaysOnTop == false and bb.MaxDistance == deps.R * 6)
	local tl = find(bb, "TextLabel")[1]
	check("pill text is the web's '🏰 Base', olive with a gold border", tl and tl.Text == "🏰 Base" and tl.BackgroundColor3 == "4d5d3a" and find(bb, "UIStroke")[1].Color == "facc15")
	check("nothing per frame: no thread started by the pin", nthreads() == 0)
	-- same base: nothing rebuilt
	local c1 = created
	local s2 = copy(s)
	s2.cash = 1
	s2.mbase.b = all(3)
	check("cash / buildings change: no rebuild", BP.Sync(s2) == false and created == c1 and BP.Anchor() == p)
	-- moved base (new site)
	local s3 = copy(s)
	s3.mbase.lat, s3.mbase.lon = -33.9, 151.2
	local n0 = nlive()
	check("moved base: rebuilt", BP.Sync(s3) == true and BP.Anchor() ~= p)
	check("moved base: at the new lat/lon", close(BP.Anchor().CFrame.Position, BP.Pos(s3.mbase, deps.C, deps.R)))
	check("moved base: the old pin is destroyed (no leak)", rawget(p, "_dead") == true and nlive() == n0 and #find(gui, "BillboardGui") == 1)
	-- base gone
	local s4 = copy(s3)
	s4.mbase = nil
	check("base gone: pin removed", BP.Sync(s4) == true and not BP.Shown() and #find(planet, "BasePin") == 0 and #find(gui, "BillboardGui") == 0)
	check("base gone: nothing left", nlive() == 0, nlive())
	check("no base again: no work", BP.Sync(s4) == false)
	check("pin never wrote the state", deep(before, s))
end

-- ---------- tap routing ----------
local cam = {
	CFrame = cf(Config.GlobeCenter + vec(0, 0, 500)),
	pt = { X = 300, Y = 400 }, on = true,
	WorldToScreenPoint = function(self)
		return vec(self.pt.X, self.pt.Y, 1), self.on
	end,
}
do
	-- a base on the near side (lon 0 faces +Z, where the camera is)
	local s = base("Small", nil, nil)
	s.mbase.lat, s.mbase.lon = 0, 0
	BP.Sync(s)
	local tap = { X = 300, Y = 392 }
	check("no tap with no pin", (function()
		local s0 = copy(s)
		s0.mbase = nil
		BP.Sync(s0)
		local r = BP.Tap(tap, nil, cam)
		BP.Sync(s)
		return r == false
	end)())
	check("tap misses", BP.Tap({ X = 10, Y = 10 }, nil, cam) == false and #flown == 0)
	check("tap in street view: ignored", BP.Tap(tap, { city = 1 }, cam) == false and #flown == 0)
	inRoom = true
	check("tap inside a room: ignored", BP.Tap(tap, nil, cam) == false and #flown == 0)
	inRoom = false
	cam.on = false
	check("tap with the pin behind the camera: ignored", BP.Tap(tap, nil, cam) == false)
	cam.on = true
	local farCam = { CFrame = cf(Config.GlobeCenter + vec(0, 0, -500)), pt = cam.pt, on = true, WorldToScreenPoint = cam.WorldToScreenPoint }
	check("tap with the pin on the far side of the globe: ignored", BP.Tap(tap, nil, farCam) == false)
	check("tap on the pin: taken (pickCity is skipped)", BP.Tap(tap, nil, cam) == true)
	check("tap flies the globe to the base", #flown == 1 and flown[1].lat == 0 and flown[1].lon == 0)
	local o = BP.Offer()
	check("tap offers 'Visit base'", o and o.f.Visible == true and o.go.Visible == true and o.go.Text == "🗺 Visit base" and o.title.Text == "🏰 Canada military base")
	check("offer bar is in the main ScreenGui (so the globe drag ignores presses on it) and fits a 390 px phone", o.f.Parent == gui and find(o.f, "UISizeConstraint")[1].MaxSize.X <= 390 - 24)
	check("offer closes itself after a few seconds", #delays >= 1 and delays[#delays].sec == BP.OFFER)
	delays[#delays].fn()
	check("offer timer hides it", o.f.Visible == false)
	-- a stale timer from an earlier tap does not close a newer offer
	BP.Tap(tap, nil, cam)
	local first = delays[#delays]
	BP.Tap(tap, nil, cam)
	first.fn()
	check("stale timer keeps the newer offer", o.f.Visible == true)
	o.x.Activated:Fire()
	check("× closes the offer", o.f.Visible == false)
	-- Visit pressed: ok
	BP.Tap(tap, nil, cam)
	o.go.Activated:Fire()
	check("Visit base: goes through the client's room path with the base", #visited == 1 and visited[1] == s.mbase and o.f.Visible == false)
	-- on a trip: the offer says why, the visit is refused
	local t = copy(s)
	t.trip = { arr = os.time() + 3600 }
	BP.Sync(t)
	BP.Tap(tap, nil, cam)
	check("on a trip: offer shows why, no Visit button", o.go.Visible == false and o.why.Visible == true and o.why.Text:find("travelling") ~= nil, o.why.Text)
	check("on a trip: Visit refused with the reason toasted", BP.Visit() == false and #visited == 1 and toasts[#toasts]:find("travelling") ~= nil)
	-- a landed trip doesn't block
	local t2 = copy(s)
	t2.trip = { arr = os.time() - 5 }
	BP.Sync(t2)
	check("landed trip: allowed", (BP.Route(t2)) == true)
	-- inside another room (Interior.InRoom): refused, same as W.mba
	inRoom = true
	local ok, why = BP.Route(s)
	check("inside a room: refused", ok == false and why:find("Leave this room") ~= nil)
	BP.Sync(s)
	check("inside a room: Visit refused", BP.Visit() == false and #visited == 1)
	inRoom = false
	check("route = BaseView.Can (no base)", select(2, BP.Route({})) == select(2, BV.Can({})))
	-- the pin's base went away while the offer was open: the offer closes
	BP.Tap(tap, nil, cam)
	local s0 = copy(s)
	s0.mbase = nil
	BP.Sync(s0)
	check("base gone: offer closed", o.f.Visible == false)
	check("Visit with no base: refused", BP.Visit() == false and #visited == 1)
end

-- ---------- part budget: whole base, every size, max levels, max unit display ----------
local report = {}
local keep = nlive() -- the offer bar (built once by the first tap, then reused) stays in the ScreenGui
check("offer bar: 9 instances, built once", keep == 9, keep)
do
	for _, z in ipairs(SIZES) do
		for _, low in ipairs({ false, true }) do
			local s = base(z, all(10), { inf = 999, arm = 99, air = 99 })
			s.set.gfx = low and "low" or "high"
			check("BV.Low follows s.set.gfx " .. z, BV.Low(s) == low)
			BV.Enter(s)
			local m = workspaceStub:GetChildren()[1]
			local n = #find(m, "Part")
			local lim = low and 400 or 1500
			check(("whole base %s %s under %d parts"):format(z, low and "low" or "full", lim), n < lim, n)
			check("max unit display shown " .. z, #find(m, "UnitLabel") == 3)
			table.insert(report, ("%s %s %d"):format(z, low and "low" or "full", n))
			BV.Exit()
			check("clean exit " .. z, nlive() == keep and nthreads() == 0, nlive())
		end
	end
	-- buildings under construction (scaffolding + timer labels) are not bigger than built ones
	for _, z in ipairs(SIZES) do
		local up = {}
		for _, k in ipairs(BM.KEYS) do
			up[k] = { lv = 9, to = NOW + 9999 }
		end
		for _, low in ipairs({ false, true }) do
			local s = base(z, up, { inf = 999, arm = 99, air = 99 })
			s.set.gfx = low and "low" or "high"
			BV.Enter(s)
			local n = #find(workspaceStub:GetChildren()[1], "Part")
			check(("building everything %s %s under limit"):format(z, low and "low" or "full"), n < (low and 400 or 1500), n)
			BV.Exit()
		end
	end
end

-- ---------- a full visit: compound + buildings + units + timers, trim change, exit leaves nothing ----------
do
	local b = all(6)
	b.air = { lv = 4, to = NOW + 120 } -- one timer running
	local s = base("Large", b, { inf = 50, arm = 3, air = 4 })
	local before = copy(s)
	local c0, d0 = created, destroyed
	check("visit: Enter ok", BV.Enter(s) == true)
	check("visit: the 1-second loop runs", nthreads() == 1)
	local m = workspaceStub:GetChildren()[1]
	check("visit: timer label and units built", #find(m, "Timer") == 1 and #find(m, "UnitLabel") == 3)
	local nFull = #find(m, "Part")
	-- the player turns graphics down while inside: the whole compound follows the trim, not only the buildings
	local s2 = copy(s)
	s2.set.gfx = "low"
	local pos0 = hrp.CFrame
	check("trim change: rebuilt", BV.Sync(s2, NOW) == true)
	local m2 = workspaceStub:GetChildren()[1]
	local nLow = #find(m2, "Part")
	check("trim change: one compound, the old one destroyed", #workspaceStub:GetChildren() == 1 and rawget(m, "_dead") == true)
	check("trim change: compound trimmed too (fewer parts than buildings alone would save)", nLow < 400 and nLow < nFull - (#BV.Layout("Large", false) - #BV.Layout("Large", true)), nLow .. " vs " .. nFull)
	check("trim change: not sent back to the gate", hrp.CFrame == pos0)
	check("trim change: same trim again is no rebuild", BV.Sync(copy(s2), NOW) == false)
	-- timers tick, the build finishes
	BV.Tick(NOW + 1)
	local s3 = copy(s2)
	s3.mbase.b.air = { lv = 5 }
	check("build finished: rebuilt", BV.Sync(s3, NOW + 2) == true and #find(workspaceStub:GetChildren()[1], "Timer") == 0)
	BV.Exit()
	check("visit: Exit leaves no instances", nlive() == keep and created - c0 == destroyed - d0, nlive())
	check("visit: Exit stops the 1-second loop", nthreads() == 0)
	check("visit: workspace empty", #workspaceStub:GetChildren() == 0)
	check("visit never wrote the state", deep(before, s))
end

-- ---------- the client wiring (Main.client.lua lines passed in) ----------
do
	local function line(pat)
		for l in clientLines:gmatch("[^\n]+") do
			local n, txt = l:match("^(%d+):(.*)$")
			if txt and txt:find(pat) then
				return tonumber(n)
			end
		end
		return nil
	end
	local tapL, pickL = line("BasePin\"%)%)%.Tap, input%.Position, street%)"), line("local ci = pickCity%(Vector2")
	check("client: the pin's tap is checked before pickCity", tapL and pickL and tapL < pickL and pickL - tapL <= 4)
	check("client: State handler syncs the pin", line("BasePin\"%)%)%.Sync%(s%)") ~= nil)
	local initL, focusL = line("BasePin\"%)%)%.Init, {"), line("^local function focusCity")
	check("client: Init after focusCity, flying with focusCity and visiting through enterRoom", initL and focusL and initL > focusL and clientLines:find("fly = focusCity", 1, true) ~= nil)
	check("client: focusCity takes a { lat, lon }", line("local c = type%(i%) == \"table\" and i or Data%.Cities%[i%]") ~= nil)
	check("client: no new top-level local for the pin", clientLines:find("\nlocal BasePin", 1, true) == nil and clientLines:find(":local [%w_]+ = require%(Shared:WaitForChild%(\"BasePin\"") == nil)
end

print("whole base (compound + buildings L10 + max units), parts: " .. table.concat(report, " · "))
print(("test_basepin: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

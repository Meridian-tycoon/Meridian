-- Stub tests for Shared/BaseView.lua (3D military base compound, PR 1 of roblox-plan/military-units.md; web build.mbase 3177,
-- mbaModel 15744, MBA_HALF 15743) and its hook in Shared/Interior.lua (the base counts as a room; Enter("base") / Exit()).
-- BaseView, Interior and CityWorld read `script.Parent` and Roblox globals at load and the luau CLI sandboxes required modules, so
-- their sources are passed in and loaded with loadstring + setfenv into a stub environment with a counting Instance stub.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_baseview.luau -a "$(cat roblox/src/shared/BaseView.lua)" "$(cat roblox/src/shared/Interior.lua)" "$(cat roblox/src/shared/CityWorld.lua)"
local bvSrc, inSrc, cwSrc = ...
assert(type(bvSrc) == "string" and #bvSrc > 1000 and type(inSrc) == "string" and #inSrc > 1000 and type(cwSrc) == "string", "pass BaseView.lua, Interior.lua and CityWorld.lua sources (see header)")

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
local Vector3 = { new = vec, zero = vec(0, 0, 0), one = vec(1, 1, 1) }
local CF = {}
CF.__index = CF
CF.__mul = function(a)
	return a
end
local function cf(p)
	return setmetatable({ Position = p }, CF)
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
	return { Connect = function(self, fn)
		self.fn = fn
		return {}
	end }
end
local Inst = {}
Inst.__index = function(t, k)
	local raw = rawget(t, "_p")
	if raw[k] ~= nil then
		return raw[k]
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
	end
	created += 1
	live[o] = true
	return o
end
local Instance = { new = newInst }
local workspaceStub = setmetatable({ _p = { Name = "Workspace", CurrentCamera = { CameraType = "Scriptable" } }, _kids = {} }, Inst)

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
HB = nil
local Lighting = { Ambient = "amb", OutdoorAmbient = "oamb", Brightness = 1, ClockTime = 3, FogEnd = 500, FindFirstChildOfClass = function() end }
local game = {
	GetService = function(_, n)
		if n == "Players" then
			return { LocalPlayer = player }
		elseif n == "Lighting" then
			return Lighting
		elseif n == "RunService" then
			-- radar spin hook (BaseView.Enter): records the Heartbeat function, Disconnect counted
			return { Heartbeat = { Connect = function(_, fn)
				HB = { fn = fn, on = true }
				return { Disconnect = function()
					HB.on = false
				end }
			end } }
		end
		return any
	end,
}

local Mods = { GameData = Data, BaseModels = require("../src/shared/BaseModels") }
local Rooms = { Hq = { parts = {}, spawn = { 0, 0, 0 } } }
local Interiors = {
	WaitForChild = function(_, n)
		return { _room = n }
	end,
}
local Shared = {
	WaitForChild = function(_, n)
		if n == "Interiors" then
			return Interiors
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
	CFrame = CFrame,
	Color3 = { fromHex = function(h)
		return h
	end, fromRGB = function(r, g, b)
		return { r, g, b }
	end },
	Enum = any,
	Content = any,
	UDim2 = any,
	task = { spawn = function()
		return {}
	end, defer = function(fn)
		fn()
	end, cancel = function() end, wait = function() end },
}, { __index = getfenv(1) })
env.require = function(n)
	if type(n) == "table" and n._room then
		return Rooms[n._room]
	end
	if n == "UnitMesh" and Mods[n] == nil then -- a device that can't build meshes: the simple part models stay
		return { Ready = function() end, Get = function() end, Free = function() end }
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
local BV = load(bvSrc, "BaseView")
local I = load(inSrc, "Interior")
local CW = load(cwSrc, "CityWorld")

local SIZES = { "Small", "Medium", "Large", "Vast" }
local WEB = { Small = 70, Medium = 95, Large = 125, Vast = 150 }

-- ---------- sizes (web MBA_HALF) ----------
for _, z in ipairs(SIZES) do
	check("half " .. z, BV.Half(z) == WEB[z], BV.Half(z))
end
check("half default 80 (web m.half||80)", BV.Half(nil) == 80 and BV.Half("Huge") == 80)

-- ---------- part counts, cap, low trim, everything inside the compound ----------
local counts = {}
for _, z in ipairs(SIZES) do
	for _, low in ipairs({ false, true }) do
		local L, H = BV.Layout(z, low)
		local n = #L + 1 -- + the "Leave the base" prompt anchor
		counts[z .. (low and " low" or "")] = n
		check(("count under cap %s%s"):format(z, low and " low" or ""), n <= BV.CAP, n)
		local G = H + BV.APRON
		local inside, onGround, solidGround = true, true, false
		for _, p in ipairs(L) do
			local hx, hz = p[1] / 2, p[3] / 2
			if math.abs(p[4]) + hx > G + 0.6 or math.abs(p[6]) + hz > G + 0.6 then
				inside = false
			end
			if p[5] < -1 then
				onGround = false
			end
			if p[8] and p[5] < 0 and p[1] >= 2 * G then
				solidGround = true
			end
		end
		check("all parts inside the apron " .. z .. tostring(low), inside)
		check("nothing below the ground " .. z .. tostring(low), onGround)
		check("solid ground " .. z .. tostring(low), solidGround)
		-- the Command Post and towers sit inside / on the fence
		local cp, towers = false, 0
		for _, p in ipairs(L) do
			if p[1] == 18 and p[2] == 7 and p[3] == 14 and p[4] == 0 and p[6] == 0 and p[8] then
				cp = true
			end
			if p[1] == 3.6 and p[2] == 0.3 and math.abs(p[4]) == H and math.abs(p[6]) == H then
				towers += 1
			end
		end
		check("command post in the middle " .. z, cp)
		check("4 tower platforms at the corners " .. z, towers == 4, towers)
		-- fence: every post on the fence line, none in the gate gap
		local gateClear = true
		for _, p in ipairs(L) do
			if p[1] == 0.25 and p[2] == 3.2 and p[6] == H and math.abs(p[4]) < 6 then
				gateClear = false
			end
		end
		check("gate gap has no posts " .. z, gateClear)
	end
	check("low graphics builds fewer parts " .. z, counts[z .. " low"] < counts[z])
end
check("bigger land never builds fewer parts", counts.Small <= counts.Medium and counts.Medium <= counts.Large and counts.Large <= counts.Vast)
check("budget: Vast leaves room for PR 2-4 (<= 600 of 1,500)", counts.Vast <= 600, counts.Vast)
-- the solid boundary: 4 invisible walls and solid fence panels on all 4 sides (+ the 2 gate halves)
do
	local L = BV.Layout("Medium", false)
	local walls, glass = 0, 0
	for _, p in ipairs(L) do
		walls += (p[9] == "wall" and p[8]) and 1 or 0
		glass += (p[9] == "glass" and p[8]) and 1 or 0
	end
	check("4 solid invisible walls", walls == 4, walls)
	check("5 solid fence panels", glass == 5, glass)
	-- parts that a Blender model replaces: one group for the Command Post, the gate and each watchtower, never a flag
	local _, _, G = BV.Layout("Medium", false)
	local n, once, plain, door = {}, true, true, true
	local seen = {}
	for _, g in ipairs(G) do
		n[g.unit] = (n[g.unit] or 0) + 1
		for _, i in ipairs(g.parts) do
			once = once and not seen[i] and L[i] ~= nil
			seen[i] = true
			plain = plain and L[i][9] ~= "wall" and L[i][9] ~= "glass" and not (L[i][1] == 2.4 and L[i][2] == 1.5)
		end
	end
	check("mesh groups: Command Post, gate, 4 watchtowers", n.cp == 1 and n.gate == 1 and n.wtower == 4 and #G == 6)
	check("mesh groups: each part in one group at most", once)
	check("mesh groups: no boundary walls, fence or flags", plain)
	for _, p in ipairs(L) do -- the sandbags leave the way to the Command Post door open
		door = door and not (p[8] and math.abs(p[4]) - p[1] / 2 < 1 and p[6] > 7.5 and p[6] < 14)
	end
	check("Command Post door can be reached", door)
	local sp = BV.Spawn("Medium")
	check("spawn inside the fence, on the access road", math.abs(sp[1]) < 4 and sp[3] < BV.Half("Medium") and sp[3] > 0)
end

-- ---------- origin: no overlap with the Interior rooms or the CityWorld districts ----------
do
	local ox, oy, oz = inSrc:match("local ORIGIN = Vector3%.new%(%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*%)")
	ox, oy, oz = tonumber(ox), tonumber(oy), tonumber(oz)
	check("found Interior ORIGIN", ox ~= nil)
	local R = (BV.Half("Vast") + BV.APRON) * BV.SC * math.sqrt(2) -- base radius in studs
	local O = BV.O
	-- Interior rooms: safety floor at most 2000 studs wide (Interior.lua), so radius <= ~1414
	local dI = math.sqrt((O[1] - ox) ^ 2 + (O[3] - oz) ^ 2)
	check("clear of the Interior rooms", dI > R + 1500, dI)
	-- CityWorld districts: same y 0 plane far below, and horizontally at least 5000 studs clear of every city origin
	local minD = math.huge
	for i = 1, #Data.Cities do
		local c = CW.Origin(i)
		minD = math.min(minD, math.sqrt((O[1] - c.X) ^ 2 + (O[3] - c.Z) ^ 2))
	end
	check("clear of every city district", minD > R + 5000, minD)
	check("above the globe and cities", O[2] >= 1000)
end

-- ---------- Can / Enter / Exit ----------
local NOW = os.time()
local function save()
	return {
		cash = 5e9,
		pol = { c = "Canada", r = 5 },
		mbase = { cty = "Canada", lat = 55, lon = -100, km = 120, near = 1, sz = "Large", cap = 14, pl = 3, b = { bar = { lv = 2 } }, at = NOW - 99 },
	}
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

check("no base: refused", BV.Can({}) == false)
check("no base: Enter refused", BV.Enter({}) == false and not BV.Active())
do
	local s = save()
	s.trip = { to = 2, arr = NOW + 600 }
	local ok, why = BV.Can(s, NOW)
	check("travelling: refused", ok == false and type(why) == "string")
	s.trip.arr = NOW - 5
	check("landed trip: allowed", BV.Can(s, NOW) == true)
end

-- enter and exit: the character comes back, lighting and zoom restored, the save untouched, nothing left behind
do
	local s = save()
	local before = copy(s)
	local back = hrp.CFrame
	local c0, d0 = created, destroyed
	local ok = BV.Enter(s)
	check("Enter ok", ok == true)
	check("Active after Enter", BV.Active() and I.Active() and I.Key() == "base")
	check("InRoom stays false at the base", I.InRoom() == false)
	check("model in workspace", #workspaceStub:GetChildren() == 1)
	local made = created - c0
	check("built part count matches the layout", made >= #BV.Layout("Large", false) + 1, made)
	check("character moved to the base", hrp.CFrame.Position.Z > 29000 and hrp.CFrame.Position.Y > 1400)
	check("walking on", hum.PlatformStand == false and hum.WalkSpeed >= 8 and hrp.Anchored == false)
	check("daylight while inside", Lighting.ClockTime == 12)
	check("Enter wrote nothing to the save", deep(s, before))
	-- another room can't open on top of the base
	local okR = I.Enter("hq", s)
	check("room refused while at the base", okR == false and I.Key() == "base")
	-- gate prompt leaves through Interior.OnUse("exit")
	local used
	I.OnUse = function(a)
		used = a
		I.Exit()
	end
	local prompt
	for o in pairs(live) do
		if o.ClassName == "ProximityPrompt" then
			prompt = o
		end
	end
	check("gate has a Leave prompt", prompt ~= nil and prompt.Triggered.fn ~= nil)
	prompt.Triggered.fn()
	I.OnUse = nil
	check("prompt asked the client to exit", used == "exit")
	check("not Active after Exit", not BV.Active() and not I.Active() and I.Key() == nil)
	check("everything destroyed (created == destroyed)", created - c0 == destroyed - d0, ("%d/%d"):format(created - c0, destroyed - d0))
	local left = 0
	for _ in pairs(live) do
		left += 1
	end
	check("no live instances left", left == 0, left)
	check("workspace empty", #workspaceStub:GetChildren() == 0)
	check("character back", hrp.CFrame == back)
	check("lighting restored", Lighting.ClockTime == 3 and Lighting.FogEnd == 500 and Lighting.Ambient == "amb")
	check("zoom restored", player.CameraMaxZoomDistance == 400 and player.CameraMinZoomDistance == 2)
	check("Exit wrote nothing to the save", deep(s, before))
	BV.Exit() -- second Exit is a no-op
	check("double Exit harmless", created - c0 == destroyed - d0)
end

-- through Interior (what the client's enterRoom calls): Enter("base", s) and the room's × Exit
do
	local s = save()
	local c0, d0 = created, destroyed
	check("Interior.Enter base", I.Enter("base", s) == true and I.Key() == "base")
	I.Exit()
	check("Interior.Exit leaves the base", not I.Active() and created - c0 == destroyed - d0)
end

-- refused while inside another room (HQ)
do
	local s = save()
	check("enter HQ", I.Enter("hq") == true and I.InRoom())
	local c0 = created
	local ok, why = BV.Enter(s)
	check("BaseView refuses inside another room", ok == false and type(why) == "string" and not BV.Active())
	local ok2 = I.Enter("base", s)
	check("Interior.Enter base refuses inside another room", ok2 == false and I.Key() == "hq")
	check("refusal built nothing", created == c0)
	I.Exit()
	check("HQ left", not I.Active())
end

-- no character yet: refused, nothing built
do
	local s = save()
	player.Character = nil
	local c0 = created
	local ok = BV.Enter(s)
	check("no character: refused", ok == false and created == c0 and not BV.Active())
	player.Character = character
end

-- the base disappears from the save mid-visit: BaseView.Sync leaves through the client's room handler (Interior.OnUse
-- "exit", which also brings the HUD back), with a toast; everything is restored as Exit does
do
	local s = save()
	local back = hrp.CFrame
	local c0, d0 = created, destroyed
	check("enter for base-gone", I.Enter("base", s) == true)
	local used, toast
	I.OnUse = function(a)
		used = a
		I.Exit()
	end
	BV.Toast = function(m)
		toast = m
	end
	local s2 = copy(s)
	s2.mbase = nil
	check("base gone: Sync leaves", BV.Sync(s2) == false and not I.Active() and I.Key() == nil)
	check("base gone: through Interior.OnUse exit", used == "exit")
	check("base gone: toast", type(toast) == "string")
	check("base gone: restored", hrp.CFrame == back and Lighting.ClockTime == 3 and created - c0 == destroyed - d0)
	-- a client handler that does not close the base still ends the visit
	I.OnUse = function() end
	BV.Enter(s)
	BV.Sync({ cash = 1 })
	check("base gone: left even if OnUse kept it open", not BV.Active() and created - c0 == destroyed - d0)
	I.OnUse, BV.Toast = nil, nil
end

-- every land size builds and cleans up fully
for _, z in ipairs(SIZES) do
	local s = save()
	s.mbase.sz = z
	local c0, d0 = created, destroyed
	BV.Enter(s)
	BV.Exit()
	check("clean exit " .. z, created - c0 == destroyed - d0 and created > c0)
end

local function fmt(t)
	return ("Small %d/%d · Medium %d/%d · Large %d/%d · Vast %d/%d (full/low)"):format(t.Small, t["Small low"], t.Medium, t["Medium low"], t.Large, t["Large low"], t.Vast, t["Vast low"])
end
print("parts: " .. fmt(counts))
print(("test_baseview: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

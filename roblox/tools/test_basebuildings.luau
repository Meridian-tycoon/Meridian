-- Stub tests for the seven military base buildings (PR 2 of roblox-plan/military-units.md): Shared/BaseModels.lua (models,
-- web pad layout, level scale, scaffolding, timer text, signature) and the BaseView hooks (Buildings, Sig, Sync, Tick, the
-- 1-second loop). Web: build.mbase B{} ~3177, mbaModel / mbaSig 15744, MBACFG 15687-15695.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_basebuildings.luau -a "$(cat roblox/src/shared/BaseView.lua)"
local bvSrc = ...
assert(type(bvSrc) == "string" and #bvSrc > 1000, "pass BaseView.lua source (see header)")

local Data = require("../src/shared/GameData")
local BMx = require("../src/shared/BaseModels")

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
local Lighting = { Ambient = "amb", OutdoorAmbient = "oamb", Brightness = 1, ClockTime = 3, FogEnd = 500 }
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

-- task stub: counts threads started by BaseView and the ones it cancels (the 1-second loop)
local threads = {}
local Task = {
	spawn = function(fn)
		local t = { fn = fn }
		threads[t] = true
		return t
	end,
	defer = function(fn) -- one-shot work (mesh loading), not a loop
		fn()
	end,
	cancel = function(t)
		threads[t] = nil
	end,
	wait = function() end,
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
	UDim2 = { fromOffset = function(x, y)
		return { x, y }
	end, fromScale = function(x, y)
		return { x, y }
	end },
	task = Task,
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
local BM = Mods.BaseModels

local SIZES = { "Small", "Medium", "Large", "Vast" }
local NOW = os.time()
local function base(sz, b)
	return { cash = 5e9, pol = { c = "Canada", r = 5 }, set = { gfx = "high" }, mbase = { cty = "Canada", lat = 55, lon = -100, km = 300, near = 1, sz = sz, cap = 20, pl = 20, b = b or {}, at = NOW - 99 } }
end
local function all(lv, extra)
	local b = {}
	for _, k in ipairs(BM.KEYS) do
		b[k] = { lv = lv }
	end
	for k, v in pairs(extra or {}) do
		b[k] = v
	end
	return b
end
local function box(p)
	local x0, x1, y0, y1, z0, z1 = BM.PartBox(p)
	return { x0, x1, z0, z1, y0, y1 }
end
local function overlap3(a, b)
	return a[1] < b[2] - 1e-6 and b[1] < a[2] - 1e-6 and a[3] < b[4] - 1e-6 and b[3] < a[4] - 1e-6
end
-- the Command Post block (building, parade ground, flags, sandbags) and the access road from the parade ground to the gate
local CP = { -15.5, 15.5, -8, 18.5 }
local function road(H)
	return { -4.5, 4.5, 18.5, H + 1 }
end

-- every part inside the fence, clear of the Command Post and the access road, and no two buildings touching
local function layoutOK(tag, m, H, low, now)
	local P, L, own = BM.Layout(m, H, now or NOW, low)
	local inside, cp, rd, cross, bad = true, true, true, true, nil
	local bxs = {}
	for i, p in ipairs(P) do
		local b = box(p)
		bxs[i] = b
		if math.abs(b[1]) > H - 0.5 or math.abs(b[2]) > H - 0.5 or math.abs(b[3]) > H - 0.5 or math.abs(b[4]) > H - 0.5 then
			inside, bad = false, own[i]
		end
		if overlap3(b, CP) then
			cp, bad = false, own[i]
		end
		if overlap3(b, road(H)) then
			rd, bad = false, own[i]
		end
	end
	for i = 1, #P do
		for j = i + 1, #P do
			if own[i] ~= own[j] and overlap3(bxs[i], bxs[j]) then
				cross, bad = false, own[i] .. "/" .. own[j]
			end
		end
	end
	check(tag .. " inside the fence", inside, bad)
	check(tag .. " clear of the Command Post", cp, bad)
	check(tag .. " clear of the access road", rd, bad)
	check(tag .. " buildings don't overlap", cross, bad)
	for _, l in ipairs(L) do
		check(tag .. " label inside", math.abs(l[2]) < H and math.abs(l[4]) < H)
	end
	return P, L
end

-- ---------- layout: all sizes, both trims, levels 1 / 5 / 10, all seven ----------
for _, z in ipairs(SIZES) do
	local H = BV.Half(z)
	for _, low in ipairs({ false, true }) do
		for _, lv in ipairs({ 1, 5, 10 }) do
			layoutOK(("%s %s lv%d"):format(z, low and "low" or "full", lv), base(z, all(lv)).mbase, H, low)
		end
		-- everything being built at once: level 0 scaffolds, and upgrades to 10
		layoutOK(z .. " all scaffolds", base(z, all(0, { air = { lv = 0, to = NOW + 9 }, bar = { lv = 0, to = NOW + 9 }, sil = { lv = 0, to = NOW + 9 }, rad = { lv = 0, to = NOW + 9 }, pat = { lv = 0, to = NOW + 9 }, dep = { lv = 0, to = NOW + 9 }, lab = { lv = 0, to = NOW + 9 } })).mbase, H, low)
		local up = {}
		for _, k in ipairs(BM.KEYS) do
			up[k] = { lv = 9, to = NOW + 99 }
		end
		layoutOK(z .. " all upgrading to 10", base(z, up).mbase, H, low)
	end
	-- every subset of the seven (web packs the shown buildings into the pads in order), at level 10 and level 1
	for run = 1, 254 do
		local mask, lvl = (run - 1) % 127 + 1, run <= 127 and 10 or 3
		local b = {}
		for i, k in ipairs(BM.KEYS) do
			if bit32.band(mask, bit32.lshift(1, i - 1)) ~= 0 then
				b[k] = { lv = lvl }
			end
		end
		local P = BM.Layout(base(z, b).mbase, H, NOW, false)
		local ok, own2 = true, nil
		local _, _, own = BM.Layout(base(z, b).mbase, H, NOW, false)
		for i = 1, #P do
			local bi = box(P[i])
			if math.abs(bi[1]) > H - 0.5 or math.abs(bi[2]) > H - 0.5 or math.abs(bi[3]) > H - 0.5 or math.abs(bi[4]) > H - 0.5 or overlap3(bi, CP) or overlap3(bi, road(H)) then
				ok, own2 = false, own[i]
			end
			for j = i + 1, #P do
				if own[i] ~= own[j] and overlap3(bi, box(P[j])) then
					ok, own2 = false, own[i] .. "/" .. own[j]
				end
			end
		end
		if not ok then
			check(("subset %s mask %d lv %d"):format(z, mask, lvl), false, own2)
		end
	end
	check("all 127 subsets at levels 10 and 3 checked " .. z, true)
end

-- web pad order: the airfield on the back strip, the rest packed into GR in web order
do
	local H = 95
	local pads = BM.Pads(base("Medium", { lab = { lv = 2 }, air = { lv = 1 }, sil = { lv = 3 } }).mbase, H, NOW, false)
	check("3 pads", #pads == 3)
	check("airfield on the back strip", pads[1].k == "air" and pads[1].x == 0 and pads[1].z == -H + 14)
	check("silo takes the first pad", pads[2].k == "sil" and pads[2].x == -0.6 * H and pads[2].z == -0.4 * H)
	check("lab takes the second pad", pads[3].k == "lab" and pads[3].x == 0.6 * H and pads[3].z == -0.4 * H)
	check("scale 1 + .04 lv", math.abs(pads[2].s - 1.12) < 1e-9)
	-- small land, level-10 airfield: the right-hand first pad moves out to clear the hangar (web would overlap)
	local sp = BM.Pads(base("Small", all(10)).mbase, 70, NOW, false)
	check("small land: right first pad nudged outward", sp[3].k == "sil" and sp[3].x > 0.6 * 70, sp[3].x)
	check("small land: left first pad unchanged", sp[2].x == -0.6 * 70)
end

-- ---------- models grow with level ----------
local counts = {}
for _, k in ipairs(BM.KEYS) do
	counts[k] = {}
	local lastW, lastT, lastN = 0, 0, 0
	local grow, never = true, true
	for lv = 1, 10 do
		local P = BM.Layout(base("Vast", { [k] = { lv = lv } }).mbase, 150, NOW, false)
		local x0, x1, top = math.huge, -math.huge, 0
		for _, p in ipairs(P) do
			local b = box(p)
			x0, x1, top = math.min(x0, b[1]), math.max(x1, b[2]), math.max(top, b[6])
		end
		if not (x1 - x0 > lastW and top > lastT) then
			grow = false
		end
		if #P < lastN then
			never = false
		end
		lastW, lastT, lastN = x1 - x0, top, #P
		counts[k][lv] = #P
		counts[k]["L" .. lv] = #BM.Layout(base("Vast", { [k] = { lv = lv } }).mbase, 150, NOW, true)
	end
	check("model grows every level (footprint and height) " .. k, grow)
	check("part count never drops with level " .. k, never)
	check("low graphics has fewer or equal parts " .. k, counts[k].L10 <= counts[k][10])
end
check("low graphics trims the set", (function()
	local a, b = 0, 0
	for _, k in ipairs(BM.KEYS) do
		a += counts[k][10]
		b += counts[k].L10
	end
	return b < a
end)())

-- ---------- content rules ----------
do
	local okC = true
	for _, k in ipairs(BM.KEYS) do
		for _, low in ipairs({ false, true }) do
			for _, p in ipairs(BM.Model(k, low)) do
				if not BM.COL then
					okC = false
				end
				local found = false
				for _, v in pairs(BM.COL) do
					found = found or v == p[7]
				end
				okC = okC and found
			end
		end
	end
	check("only the plain palette is used", okC)
	-- silo: a closed hatch, nothing taller than 3 m (no missile standing up)
	local top = 0
	for _, p in ipairs(BM.Model("sil", false)) do
		top = math.max(top, p[5] + p[2])
	end
	check("silo is a low closed hatch", top <= 3.0, top)
	check("names match the web MBACFG", BM.NAME.sil == "Missile Silo" and BM.NAME.air == "Airfield & Hangar" and BM.NAME.lab == "Research Lab")
end

-- ---------- effective level, scaffolding iff building, timer text ----------
do
	local lv, up, left = BM.Eff({ lv = 2, to = NOW + 50 }, NOW)
	check("in progress", lv == 2 and up and left == 50)
	lv, up = BM.Eff({ lv = 2, to = NOW + 50 }, NOW + 50)
	check("finished counts as lv + 1 (Office.BaseTick)", lv == 3 and not up)
	check("level capped at 10", BM.Eff({ lv = 10, to = NOW - 1 }, NOW) == 10 and BM.Eff({ lv = 99 }, NOW) == 10)
	check("junk level is 0", BM.Eff({ lv = "x" }, NOW) == 0 and BM.Eff({ lv = 0 / 0 }, NOW) == 0 and BM.Eff(nil, NOW) == 0)
	local function scaf(P)
		local n = 0
		for _, p in ipairs(P) do
			if p[7] == BM.COL.sc and ((p[1] == 3 and p[2] == 10 and p[3] == 3) or (p[1] == 0.3 and p[2] == 8 and p[3] == 0.3)) then
				n += 1
			end
		end
		return n
	end
	for _, low in ipairs({ false, true }) do
		for _, k in ipairs(BM.KEYS) do
			for _, case in ipairs({ { { lv = 3 }, false }, { { lv = 3, to = NOW + 9 }, true }, { { lv = 0, to = NOW + 9 }, true }, { { lv = 3, to = NOW - 9 }, false }, { { lv = 0, to = NOW - 9 }, false } }) do
				local P, L = BM.Layout(base("Large", { [k] = case[1] }).mbase, 125, NOW, low)
				local tag = ("%s lv%d to%s %s"):format(k, case[1].lv, tostring(case[1].to and case[1].to - NOW), low and "low" or "")
				check("scaffold iff building " .. tag, (scaf(P) > 0) == case[2], scaf(P))
				check("one timer label iff building " .. tag, #L == (case[2] and 1 or 0), #L)
			end
		end
	end
	check("nothing shown for an empty plot entry", #BM.Layout(base("Large", { bar = { lv = 0 } }).mbase, 125, NOW, false) == 0)
	check("timer text", BM.Timer("bar", { lv = 2, to = NOW + 3725 }, NOW) == "🏗 Barracks → Lv 3\n1:02:05 left", BM.Timer("bar", { lv = 2, to = NOW + 3725 }, NOW))
	check("timer text under an hour", BM.Timer("sil", { lv = 0, to = NOW + 65 }, NOW) == "🏗 Missile Silo → Lv 1\n1:05 left")
	check("timer text when done", BM.Timer("lab", { lv = 4, to = NOW - 1 }, NOW) == "✅ Research Lab · Lv 5")
	check("clock", BM.Clock(0) == "0:00" and BM.Clock(44 * 3600) == "44:00:00" and BM.Clock(-5) == "0:00")
end

-- ---------- signature ----------
do
	local s = base("Medium", { bar = { lv = 2 }, sil = { lv = 1, to = NOW + 600 } })
	local s0 = BV.Sig(s, NOW)
	check("sig non-empty", #s0 > 0 and BV.Sig({}, NOW) == "")
	s.cash, s.mbase.pl, s.mbase.at, s.mbase.lat, s.mbase.cap = 1, 3, NOW, 1, 4
	check("money, plots, place and time stamps don't change the sig", BV.Sig(s, NOW) == s0)
	check("time passing (still building) doesn't change the sig", BV.Sig(s, NOW + 599) == s0)
	s.mbase.b.sil.to = NOW + 9999
	check("a different finish time alone doesn't change the sig", BV.Sig(s, NOW) == s0)
	check("a build finishing changes the sig", BV.Sig(s, NOW + 9999) ~= s0)
	s.mbase.b.bar.lv = 3
	check("a level change changes the sig", BV.Sig(s, NOW) ~= s0)
	s.mbase.b.bar.lv = 2
	s.mbase.b.bar.to = NOW + 5
	check("a new build changes the sig", BV.Sig(s, NOW) ~= s0)
	s.mbase.b.bar.to = nil
	check("back to the same", BV.Sig(s, NOW) == s0)
	s.mbase.sz = "Vast"
	check("land size changes the sig", BV.Sig(s, NOW) ~= s0)
	s.mbase.sz = "Medium"
	s.set.gfx = "low"
	check("graphics trim changes the sig", BV.Sig(s, NOW) ~= s0)
end

-- ---------- part budget at max levels, all 4 land sizes ----------
local totals = {}
for _, z in ipairs(SIZES) do
	for _, low in ipairs({ false, true }) do
		local up = all(10)
		local P, L = BM.Layout(base(z, up).mbase, BV.Half(z), NOW, low)
		local up2 = {}
		for _, k in ipairs(BM.KEYS) do
			up2[k] = { lv = 9, to = NOW + 99 }
		end
		local P2, L2 = BM.Layout(base(z, up2).mbase, BV.Half(z), NOW, low)
		local n = math.max(#P + #L, #P2 + #L2)
		local comp = #BV.Layout(z, low) + 1
		totals[z .. (low and " low" or "")] = { n, comp }
		check(("buildings under %d %s %s"):format(BV.CAPB, z, tostring(low)), n <= BV.CAPB, n)
		check(("compound + buildings leave room for units and pin (<= 1,200) %s %s"):format(z, tostring(low)), n + comp <= 1200, n + comp)
	end
end

-- ---------- visit: Build / Enter / Tick / Sync / Exit ----------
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
local function nthreads()
	local n = 0
	for _ in pairs(threads) do
		n += 1
	end
	return n
end
local function nlive()
	local n = 0
	for _ in pairs(live) do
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

do
	local s = base("Large", { bar = { lv = 2, to = NOW + 5 }, sil = { lv = 0, to = NOW + 3725 }, lab = { lv = 4 } })
	local before = copy(s)
	local c0, d0 = created, destroyed
	check("Enter ok", BV.Enter(s) == true)
	check("one loop thread running", nthreads() == 1)
	local model = workspaceStub:GetChildren()[1]
	local blds = find(model, "Buildings")
	check("one Buildings model", #blds == 1)
	local labels = find(model, "TextLabel")
	check("two timer labels (barracks upgrade, silo scaffold)", #labels == 2, #labels)
	local texts = {}
	for _, l in ipairs(labels) do
		texts[l.Text] = true
	end
	local silo = false
	for t in pairs(texts) do -- Enter reads its own os.time(), which may be a second past NOW
		local h, mi, se = t:match("^🏗 Missile Silo → Lv 1\n(%d+):(%d%d):(%d%d) left$")
		local left = h and tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
		silo = silo or (left ~= nil and left <= 3725 and left >= 3715)
	end
	check("silo label counts down", silo)
	-- the loop's tick a second later: text moves, nothing is rebuilt
	local cB = created
	BV.Tick(NOW + 1)
	check("tick: no rebuild while still building", created == cB)
	local t2 = {}
	for _, l in ipairs(find(workspaceStub:GetChildren()[1], "TextLabel")) do
		t2[l.Text] = true
	end
	check("tick: label counts down", t2["🏗 Missile Silo → Lv 1\n1:02:04 left"] == true and t2["🏗 Barracks → Lv 3\n0:04 left"] == true)
	-- the barracks upgrade finishes mid-visit: rebuild, its scaffold tower and label go, the model is now level 3
	BV.Tick(NOW + 5)
	check("tick: rebuild when a build finishes", created > cB)
	local m2 = workspaceStub:GetChildren()[1]
	check("same compound kept", m2 == model and #workspaceStub:GetChildren() == 1)
	check("old Buildings destroyed, one new", #find(m2, "Buildings") == 1 and find(m2, "Buildings")[1] ~= blds[1] and rawget(blds[1], "_dead") == true)
	local l3 = find(m2, "TextLabel")
	check("only the silo label left", #l3 == 1 and l3[1].Text:find("Missile Silo") ~= nil, #l3)
	-- the silo finishes too: the scaffold becomes the hatch model, no labels left
	BV.Tick(NOW + 3725)
	check("silo finished: no labels", #find(workspaceStub:GetChildren()[1], "TextLabel") == 0)
	local P = BM.Layout(s.mbase, 125, NOW + 3725, false)
	local nk = 0
	for _, c in ipairs(find(workspaceStub:GetChildren()[1], "Buildings")[1]:GetChildren()) do
		nk += (c.Name == "Units" or c.Name == "Support") and 0 or 1 -- PR 3: the parked units sit in their own "Units" model inside Buildings
	end
	check("built part count matches the finished layout", nk == #P, #P)
	-- the server's state arrives: same sig -> nothing rebuilt; a new level -> rebuilt
	local s2 = copy(s)
	s2.mbase.b.bar, s2.mbase.b.sil = { lv = 3 }, { lv = 1 }
	s2.cash = 1
	local cS = created
	check("Sync with the same picture: no rebuild", BV.Sync(s2, NOW + 3726) == false and created == cS)
	s2.mbase.b.dep = { lv = 0, to = NOW + 99999 }
	check("Sync with a new build: rebuilt", BV.Sync(s2, NOW + 3726) == true and #find(workspaceStub:GetChildren()[1], "TextLabel") == 1)
	-- land size change rebuilds the whole compound in place
	local s3 = copy(s2)
	s3.mbase.sz = "Vast"
	local old = workspaceStub:GetChildren()[1]
	check("Sync with a new land size: rebuilt", BV.Sync(s3, NOW + 3726) == true)
	check("one compound in the workspace, old one destroyed", #workspaceStub:GetChildren() == 1 and workspaceStub:GetChildren()[1] ~= old and rawget(old, "_dead") == true)
	check("Sync with no save does nothing", BV.Sync(nil, NOW) == false and BV.Active())
	BV.Exit()
	check("Exit: loop cancelled", nthreads() == 0)
	check("Exit: everything destroyed", created - c0 == destroyed - d0, ("%d/%d"):format(created - c0, destroyed - d0))
	check("Exit: no live instances", nlive() == 0, nlive())
	check("Exit: workspace empty", #workspaceStub:GetChildren() == 0)
	check("view only: the save is untouched", deep(s, before))
	check("Tick / Sync after Exit are no-ops", (function()
		local c = created
		BV.Tick(NOW + 99)
		return BV.Sync(s, NOW) == false and created == c
	end)())
end

-- the loop body: the spawned function waits a second and ticks, and stops once the player has left
do
	local s = base("Medium", { rad = { lv = 0, to = NOW + 3 } })
	BV.Enter(s)
	local th = next(threads)
	check("loop thread has a body", th and type(th.fn) == "function")
	BV.Exit()
	check("no thread after Exit", nthreads() == 0)
	local c = created
	th.fn() -- a stale loop that wakes after Exit exits at once
	check("stale loop builds nothing", created == c)
end

-- wave 11: radar dish spin (web dyn "spin"): the dish and arm turn on one Heartbeat hook while inside, none in low graphics
do
	local s = base("Medium", { rad = { lv = 3 } })
	BV.Enter(s)
	local bld = find(workspaceStub:GetChildren()[1], "Buildings")[1]
	check("radar: dish and arm registered to spin", BV.SPIN[bld] ~= nil and #BV.SPIN[bld] == 2)
	check("radar: Heartbeat hook on", HB ~= nil and HB.on == true and type(HB.fn) == "function")
	check("radar: a step turns both parts", BV.SpinStep(bld, 0.1) == 2)
	HB.fn(1 / 60) -- the hook runs without error
	BV.Exit()
	check("radar: Exit disconnects the hook", HB.on == false)
	check("radar: a stale step does nothing", BV.SpinStep(bld, 0.1) == 0)
	local lo = base("Medium", { rad = { lv = 3 } })
	lo.set.gfx = "low"
	BV.Enter(lo)
	local b2 = find(workspaceStub:GetChildren()[1], "Buildings")[1]
	check("radar: no spin in low graphics", BV.SPIN[b2] == nil and BV.SpinStep(b2, 0.1) == 0)
	BV.Exit()
	local nr = base("Medium", { bar = { lv = 3 } })
	BV.Enter(nr)
	check("no radar: nothing spins", BV.SPIN[find(workspaceStub:GetChildren()[1], "Buildings")[1]] == nil)
	BV.Exit()
end

-- every size, max levels with every build in progress: clean enter / exit
for _, z in ipairs(SIZES) do
	local b = {}
	for _, k in ipairs(BM.KEYS) do
		b[k] = { lv = 9, to = NOW + 999 }
	end
	local s = base(z, b)
	local c0, d0 = created, destroyed
	check("enter " .. z, BV.Enter(s) == true)
	local n = #find(workspaceStub:GetChildren()[1], "Part")
	check(("total parts under 1,500 at %s"):format(z), n <= 1500, n)
	BV.Exit()
	check("clean exit " .. z, created - c0 == destroyed - d0 and nthreads() == 0 and nlive() == 0)
end

-- ---------- review fixes: character caught in a rebuild, land size change, base gone, loop errors, clock, server time ----------
local SCv, Ov = BV.SC, BV.O
local function world(x, y, z) -- compound metres -> studs
	return vec(Ov[1] + x * SCv, Ov[2] + y * SCv, Ov[3] + z * SCv)
end
local GROUND = Ov[2] + 0.2 * SCv -- top of the compound's ground slab (studs)
-- independent check: does the character's body (root centre pos, studs) cut into any solid part of P?
local function inSolid(P, pos)
	local r, down, up = 0.4, 2.5, 2
	for _, p in ipairs(P) do
		if p[8] then
			local x0, x1, y0, y1, z0, z1 = BM.PartBox(p)
			local a = world(x0, y0, z0)
			local b = world(x1, y1, z1)
			if pos.X + r > a.X and pos.X - r < b.X and pos.Z + r > a.Z and pos.Z - r < b.Z and pos.Y - down < b.Y - 0.05 and pos.Y + up > a.Y then
				return true
			end
		end
	end
	return false
end
local function padOf(m, H, now, k)
	for _, pd in ipairs(BM.Pads(m, H, now, false)) do
		if pd.k == k then
			return pd
		end
	end
end
local T = NOW + 100000 -- server clock far from os.time(), so a view still on os.time() would fail these checks
workspaceStub._p.GetServerTimeNow = function()
	return T
end
check("BV.Now reads workspace:GetServerTimeNow()", BV.Now() == T)

-- standing on a scaffold slab when the build finishes: lifted out of the new building
for _, k in ipairs(BM.KEYS) do
	if k ~= "air" then
		T = NOW + 100000
		local s = base("Large", { [k] = { lv = 0, to = T + 5 } })
		BV.Enter(s)
		local pd = padOf(s.mbase, 125, T, k)
		local pos = world(pd.x, 0.4, pd.z) + vec(0, 3, 0) -- feet on the slab top
		hrp.CFrame = cf(pos)
		local P0 = BM.Layout(s.mbase, 125, T, false)
		check("scaffold: standing on the slab is not inside it " .. k, not inSolid(P0, pos))
		local P1 = BM.Layout(s.mbase, 125, T + 5, false)
		local caught = inSolid(P1, pos)
		T = T + 5
		BV.Tick(BV.Now())
		local now = hrp.CFrame.Position
		check("scaffold: outside every solid part after the build finishes " .. k, not inSolid(P1, now), ("%.1f %.1f %.1f"):format(now.X, now.Y, now.Z))
		if caught then
			check("scaffold: moved up, not sideways " .. k, now.Y > pos.Y and now.X == pos.X and now.Z == pos.Z)
		else
			check("scaffold: not moved when the new building leaves the spot free " .. k, now == pos)
		end
		BV.Exit()
	end
end
do -- at least the barracks covers its slab centre, so the lift is really exercised
	local s = base("Large", { bar = { lv = 0, to = NOW } })
	local pd = padOf(s.mbase, 125, NOW, "bar")
	check("scaffold case is real: the finished barracks covers the slab centre", inSolid(BM.Layout(s.mbase, 125, NOW, false), world(pd.x, 0.4, pd.z) + vec(0, 3, 0)))
end

-- hugging a wall during an upgrade: the building grows 4 % when it finishes and the character is moved out
do
	T = NOW + 200000
	local s = base("Large", { bar = { lv = 5, to = T + 5 } })
	BV.Enter(s)
	local P5, _, own = BM.Layout(s.mbase, 125, T, false)
	local best
	for i, p in ipairs(P5) do -- the solid barracks wall reaching furthest out in +x, standing on the ground
		if own[i] == "bar" and p[8] and p[5] == 0 and p[2] > 2 and not p[10] and (not best or p[4] + p[1] / 2 > best[4] + best[1] / 2) then
			best = p
		end
	end
	local pos = world(best[4] + best[1] / 2, 0, best[6]) + vec(0.6, GROUND - Ov[2] + 3, 0) -- 0.6 studs off the wall
	hrp.CFrame = cf(pos)
	local P6 = BM.Layout(s.mbase, 125, T + 5, false)
	check("wall case is real: not inside before, inside the grown barracks", not inSolid(P5, pos) and inSolid(P6, pos))
	T = T + 5
	BV.Tick(BV.Now())
	local now = hrp.CFrame.Position
	check("wall: moved out of the grown building", now ~= pos and not inSolid(P6, now))
	BV.Exit()
end

-- not overlapping anything: a build finishing elsewhere leaves the character where it is
do
	T = NOW + 300000
	local s = base("Large", { bar = { lv = 2, to = T + 5 }, lab = { lv = 0, to = T + 5 } })
	BV.Enter(s)
	local at = cf(world(0, 0, 40) + vec(0, GROUND - Ov[2] + 3, 0)) -- on the access road
	hrp.CFrame = at
	local c = created
	T = T + 5
	BV.Tick(BV.Now())
	check("clear: rebuilt but not moved", created > c and hrp.CFrame == at)
	BV.Exit()
end

-- pure BV.Unstick: clear -> nil; buried under a stack -> "spawn"
do
	local P = { { 4, 2, 4, 0, 0, 0, "x", true } }
	check("Unstick: clear spot", BV.Unstick(P, world(10, 0, 0) + vec(0, 3, 0)) == nil)
	check("Unstick: non-solid parts don't count", BV.Unstick({ { 4, 2, 4, 0, 0, 0, "x", false } }, world(0, 0, 0) + vec(0, 3, 0)) == nil)
	local up = BV.Unstick(P, world(0, 0, 0) + vec(0, 3, 0))
	check("Unstick: lifted onto the top + 3 studs", typeof(up) == "table" and math.abs(up.Y - (Ov[2] + 2 * SCv + 3)) < 1e-6, up and up.Y)
	local tower = {}
	for i = 0, 20 do
		table.insert(tower, { 4, 1, 4, 0, i * 0.9, 0, "x", true })
	end
	check("Unstick: no free spot within 6 lifts -> spawn", BV.Unstick(tower, world(0, 0, 0) + vec(0, 3, 0)) == "spawn")
end

-- (a) a new land size rebuilds the compound and moves the character to the new spawn
do
	T = NOW + 400000
	local s = base("Small", { bar = { lv = 2 } })
	BV.Enter(s)
	hrp.CFrame = cf(world(20, 0, 20) + vec(0, 5, 0))
	local s2 = copy(s)
	s2.mbase.sz = "Vast"
	check("size change: rebuilt", BV.Sync(s2) == true)
	local sp = BV.Spawn("Vast")
	local want = world(sp[1], 0, sp[3]) + vec(0, 4, 0)
	local p = hrp.CFrame.Position
	check("size change: moved to the new spawn", p.X == want.X and p.Y == want.Y and p.Z == want.Z, ("%.1f %.1f"):format(p.X, p.Z))
	BV.Exit()
end

-- (b) the base disappears from the save mid-visit: the visit ends like Exit, with a toast
do
	local s = base("Medium", { bar = { lv = 1, to = T + 99 } })
	hrp.CFrame = cf(vec(5, 260, 5))
	local back = hrp.CFrame
	local c0, d0 = created, destroyed
	local msg
	BV.Toast = function(m)
		msg = m
	end
	BV.Enter(s)
	local s2 = copy(s)
	s2.mbase = nil
	check("base gone: Sync returns false", BV.Sync(s2) == false)
	check("base gone: visit ended", not BV.Active() and nthreads() == 0)
	check("base gone: everything destroyed", created - c0 == destroyed - d0 and #workspaceStub:GetChildren() == 0)
	check("base gone: character back, lighting and zoom restored", hrp.CFrame == back and Lighting.ClockTime == 3 and player.CameraMaxZoomDistance == 400)
	check("base gone: toast shown", type(msg) == "string" and #msg > 0)
	BV.Toast = nil
	BV.Enter(s)
	check("base gone without a toast helper: still leaves", BV.Sync({ cash = 1 }) == false and not BV.Active())
	check("not a table: ignored", (function()
		BV.Enter(s)
		local r = BV.Sync(nil) == false and BV.Active()
		BV.Exit()
		return r
	end)())
end

-- (c) an error inside a tick does not kill the 1-second loop
do
	T = NOW + 500000
	local s = base("Medium", { rad = { lv = 0, to = T + 3 } })
	BV.Enter(s)
	local th = next(threads)
	local timer = BM.Timer
	local calls, waits = 0, 0
	BM.Timer = function()
		calls += 1
		error("boom")
	end
	local wait0 = Task.wait
	Task.wait = function()
		waits += 1
		if waits > 3 then
			BV.Exit()
		end
	end
	local ok, err = pcall(th.fn)
	Task.wait, BM.Timer = wait0, timer
	check("loop survives errors in a tick", ok and calls == 3 and waits == 4, err)
	check("loop ended with the visit", not BV.Active() and nthreads() == 0)
end

-- (d) the countdown is capped at 99 h and the top level never shows "Lv 11"
do
	check("clock capped at 99 h", BM.Clock(1e9) == "99:00:00" and BM.Clock(99 * 3600 + 1) == "99:00:00" and BM.Clock(math.huge) == "99:00:00")
	check("clock junk is 0", BM.Clock(0 / 0) == "0:00" and BM.Clock(nil) == "0:00" and BM.Clock(-math.huge) == "0:00")
	check("clock just under the cap", BM.Clock(99 * 3600 - 1) == "98:59:59")
	local t = BM.Timer("bar", { lv = 10, to = NOW + 65 }, NOW)
	check("max level timer has no → Lv 11", t:find("Lv 11") == nil and t:find("→") == nil and t:find("Lv 10") ~= nil and t:find("1:05 left") ~= nil, t)
	check("below max still shows → Lv N", BM.Timer("bar", { lv = 9, to = NOW + 65 }, NOW):find("→ Lv 10") ~= nil)
	check("far finish shows 99 h", BM.Timer("bar", { lv = 2, to = NOW + 1e9 }, NOW):find("99:00:00 left") ~= nil)
end

-- (e) timers and finish checks follow server time, through Enter and the loop
do
	T = NOW + 600000
	local s = base("Medium", { sil = { lv = 0, to = T + 50 } })
	BV.Enter(s)
	local l = find(workspaceStub:GetChildren()[1], "TextLabel")
	check("server clock: label from GetServerTimeNow", #l == 1 and l[1].Text:find("0:50 left") ~= nil, l[1] and l[1].Text)
	local th = next(threads)
	local waits = 0
	local wait0 = Task.wait
	Task.wait = function()
		waits += 1
		T += 30
		if waits > 2 then
			BV.Exit()
		end
	end
	local seen = {}
	local tick0 = BV.Tick
	BV.Tick = function(now)
		table.insert(seen, now)
		tick0(now)
		if BV.Active() then
			local ls = find(workspaceStub:GetChildren()[1], "TextLabel")
			seen[#seen] = { now, #ls, ls[1] and ls[1].Text }
		end
	end
	th.fn()
	BV.Tick, Task.wait = tick0, wait0
	check("loop ticks with server time", type(seen[1]) == "table" and seen[1][1] == NOW + 600030 and seen[1][3]:find("0:20 left") ~= nil)
	check("loop: build finishes on the server clock", type(seen[2]) == "table" and seen[2][1] == NOW + 600060 and seen[2][2] == 0)
	workspaceStub._p.GetServerTimeNow = nil
	check("BV.Now falls back to os.time()", math.abs(BV.Now() - os.time()) <= 1)
end
check("review block: clean", nlive() == 0 and nthreads() == 0 and not BV.Active(), nlive())

local order = { "bar", "air", "sil", "rad", "pat", "dep", "lab" }
local line = {}
for _, k in ipairs(order) do
	local c = counts[k]
	table.insert(line, ("%s %d/%d/%d (low %d/%d/%d)"):format(k, c[1], c[5], c[10], c.L1, c.L5, c.L10))
end
print("parts per building, lv 1/5/10: " .. table.concat(line, " · "))
local tl = {}
for _, z in ipairs(SIZES) do
	table.insert(tl, ("%s %d+%d / low %d+%d"):format(z, totals[z][1], totals[z][2], totals[z .. " low"][1], totals[z .. " low"][2]))
end
print("buildings + compound at max levels: " .. table.concat(tl, " · "))
-- wave 14: support buildings (web DEC fillers), waving flags, helicopter rotors
do
	local cells = BV.FillCells(80, { { -20, 20, -20, 20 } })
	check("fill cells skip used ground", #cells > 0 and not (math.abs(cells[1].x) < 29.5 and math.abs(cells[1].z) < 29.5))
	local w = BV.FillWant(5, false)
	check("fill list: 9 fixed + ceil(bar/2) barracks + 8 tents/parks", #w == 9 + 3 + 8 and w[1] == "admin" and w[10] == "bx" and w[13] == "park" and w[14] == "tent")
	check("fill list low: 2 tents/parks", #BV.FillWant(0, true) == 11)
	local P, R = BV.Fillers({ b = { bar = { lv = 2 } } }, 125, { BV.CPRECT }, false)
	check("fillers built with lots", #P > 40 and #R >= 9)
	local PL = BV.Fillers({ b = {} }, 125, { BV.CPRECT }, true)
	check("low: fewer filler parts", #PL < #P)
	check("rotor blade detected", BV.IsRotor({ 6.8, 0.03, 0.22 }) and not BV.IsRotor({ 2.6, 1.2, 1.7 }))
	local s = base("Medium", { rad = { lv = 3 } })
	BV.Enter(s)
	local bld = find(workspaceStub:GetChildren()[1], "Buildings")[1]
	check("flags registered to wave", BV.FLAGS[bld] ~= nil and BV.WaveStep(bld, 1) >= 4)
	BV.Exit()
end
-- Blender meshes (Shared/UnitMesh): solid parts stay as invisible walls, the rest goes, scaffold towers stay, the dish turns
do
	local placed, lots = {}, {} -- the seven buildings, and the support lots
	Mods.UnitMesh = {
		Free = function() end,
		Ready = function(u)
			return { unit = u }
		end,
		Place = function(list, at, _, k)
			table.insert(BM.NAME[list.unit] and placed or lots, list.unit .. ("%.2f"):format(k))
			return list.unit == "rad" and { { hub = at, axis = "y", parts = { Instance.new("Part") } } } or {}
		end,
	}
	local s = base("Vast", { bar = { lv = 5, to = NOW + 99 }, rad = { lv = 1 }, dep = { lv = 0, to = NOW + 99 } })
	local model = BV.Buildings(s, NOW)
	table.sort(placed)
	check("mesh: finished buildings only, at their level's size", table.concat(placed, " ") == "bar1.20 rad1.04", table.concat(placed, " "))
	local _, FR = BV.Fillers(s.mbase, 150, {}, false)
	check("mesh: one model per support lot", #lots > 5 and #lots <= #FR, #lots .. "/" .. #FR)
	check("mesh: the dish of the mesh turns", BV.SPIN[model] and #BV.SPIN[model] == 1 and BV.SPIN[model].at ~= nil)
	local want, hidden, seen, tower = 0, 0, 0, 0
	for _, k in ipairs({ "bar", "rad" }) do
		for _, q in ipairs(BM.Model(k, false)) do
			want += q[8] and 1 or 0
		end
	end
	for _, q in ipairs(model:GetChildren()) do
		if q.Transparency == 1 and q.CanCollide then
			hidden += 1
		elseif q.Name == "Part" or q.Name == nil then
			seen += 1
		end
	end
	for _, q in ipairs(BM.Layout(s.mbase, 150, NOW, false)) do
		tower += (q[1] == 3 and q[2] == 10) and 1 or 0
	end
	check("mesh: every solid part is kept as an invisible wall", hidden == want, hidden .. "/" .. want)
	check("mesh: one scaffold tower for the upgrade", tower == 1)
	local n, nl = #placed, #lots
	s.set = { gfx = "low" }
	BV.Buildings(s, NOW)
	check("mesh: low graphics keeps the simple buildings", #placed == n and #lots == nl)
	Mods.UnitMesh = nil
end

print(("test_basebuildings: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

-- Walk-in 3D military base compound (web build.mbase 3177, mbaModel 15744, MBA_HALF 15743).
-- Client only and view only: it reads s.mbase = {cty, lat, lon, km, near, sz, cap, pl, b, at}, never writes the save and
-- sends nothing to the server. The compound is built locally at its own ORIGIN (far from the globe, the Interior rooms
-- and the CityWorld districts), the character walks in like an Interior room, and Exit destroys everything.
-- PR 1 of 4 (roblox-plan/military-units.md): ground, ring road, access road, fence, gate, 4 watchtowers, Command Post.
-- PR 2: the seven base buildings (BaseModels.lua) on their pads, scaffolding and countdown labels while being built,
-- rebuilt only when BV.Sig changes. PR 3: parked unit models (Shared/BaseUnits/*.lua from roblox/tools/export_mil.py) with a
-- count / strength label per group, shown by the web rule (BV.UnitSet). PR 4: the 🏰 globe pin (BasePin.lua) and a change of
-- graphics trim rebuilding the whole compound. Part budget: whole base under 1,500 at full detail, under 400 at low trim.
local BV = {}

-- web MBA_HALF: half-width of the fenced compound in metres, by land size (web default 80)
BV.HALF = { Small = 70, Medium = 95, Large = 125, Vast = 150 }
BV.SC = 3.5 -- studs per web metre: the same scale as the Interior rooms (export_interiors: 1 web unit = 3.5 studs)
BV.O = { 0, 1500, 30000 } -- origin (studs). Interior rooms sit at (0, 1500, 9000), CityWorld districts at y 0, x/z >= 10000
BV.CAP = 600 -- parts this PR may build at most (Vast, full detail)
BV.APRON = 34 -- metres of open ground outside the fence (the access road runs H+20 m out of the gate)

-- web colours (build.mbase): only plain olive, grey, concrete and tarmac; no insignia
local COL = {
	D = "6b7d5a", fe = "9aa3ad", con = "a8a29e", ol = "4d5d3a", dk = "2f3640", wh = "e5e7eb", rd = "b91c1c",
	tar = "3f4247", sand = "c8b27a", pav = "7d8086", ln = "f1f1e6", rf = "55606b", win = "5d7a96", door = "3b3f45",
	lamp = "fff6d6", flag = "1f6f3f",
}

function BV.Half(sz)
	return BV.HALF[sz] or 80
end

-- graphics trim, like the web's m.low (S.set.gfx === "low"). Roblox saves have no gfx setting yet, so the player's own
-- Roblox graphics quality (levels 1-3) also counts as low.
function BV.Low(s)
	if type(s) == "table" and type(s.set) == "table" and s.set.gfx == "low" then
		return true
	end
	local ok, low = pcall(function()
		local q = UserSettings():GetService("UserGameSettings").SavedQualityLevel
		return q ~= Enum.SavedQualitySetting.Automatic and q.Value <= 3
	end)
	return ok and low == true
end

-- Pure layout in web metres, relative to the compound centre: { w, h, d, x, y (bottom), z, colour, solid, kind }.
-- kind: nil box, "cyl" upright cylinder, "neon" lamp, "glass" see-through fence panel, "wall" invisible boundary.
-- The box helper matches the web's box(w,h,d,x,y,z): y is the bottom of the box.
function BV.Layout(sz, low)
	local H = BV.Half(sz)
	local P, GR, grp = {}, {}, nil
	local function bx(w, h, d, x, y, z, c, solid, kind)
		table.insert(P, { w, h, d, x, y, z, c, solid == true, kind })
		if grp then
			table.insert(grp.parts, #P)
		end
	end
	-- the parts built by fn belong to one Blender model (BV.DressGroups): unit at x, z, turned by turn (radians)
	local function group(unit, x, z, turn, fn)
		grp = { unit = unit, x = x, z = z, turn = turn, parts = {} }
		table.insert(GR, grp)
		fn()
		grp = nil
	end
	-- ground (solid) with an apron outside the fence, and invisible walls round the apron so nobody walks off the edge
	local G = H + BV.APRON
	bx(2 * G, 1, 2 * G, 0, -0.8, 0, COL.D, true)
	for _, w in ipairs({ { 2 * G, 1, 0, -G }, { 2 * G, 1, 0, G }, { 1, 2 * G, -G, 0 }, { 1, 2 * G, G, 0 } }) do
		bx(w[1], 12, w[2], w[3], 0, w[4], COL.D, true, "wall")
	end
	-- ring road and the access road out through the gate (web: R = H-7, 6 m wide; access 8 m wide, H+20 long)
	local R = H - 7
	for _, r in ipairs({ { 2 * R + 6, 6, 0, -R }, { 2 * R + 6, 6, 0, R }, { 6, 2 * R, -R, 0 }, { 6, 2 * R, R, 0 } }) do
		bx(r[1], 0.24, r[2], r[3], 0, r[4], COL.tar)
	end
	bx(8, 0.25, H + 20, 0, 0, H / 2 + 10, COL.tar)
	if not low then
		-- centre-line dashes (web every 8 m; every 16 m here to save parts)
		for i = -R + 4, R - 4, 16 do
			bx(2.4, 0.05, 0.2, i, 0.24, -R, COL.ln)
			bx(2.4, 0.05, 0.2, i, 0.24, R, COL.ln)
			bx(0.2, 0.05, 2.4, -R, 0.24, i, COL.ln)
			bx(0.2, 0.05, 2.4, R, 0.24, i, COL.ln)
		end
		for z = 14, H + 18, 16 do
			bx(0.2, 0.05, 2.4, 0, 0.25, z, COL.ln)
		end
	end
	-- fence: posts (web every 8 m, lo 16; here 16 / 32), rails, and a solid see-through mesh panel per side; gate gap |x| < 6
	local st = low and 32 or 16
	local n = math.floor(2 * H / st)
	for j = 1, n - 1 do -- corners are the watchtowers
		local i = -H + j * (2 * H / n)
		for _, q in ipairs({ { i, -H }, { i, H }, { -H, i }, { H, i } }) do
			if not (q[2] == H and math.abs(q[1]) < 6) then
				bx(0.25, 3.2, 0.25, q[1], 0, q[2], COL.fe)
			end
		end
	end
	for _, y in ipairs(low and { 2.6 } or { 1, 2.6, 3.2 }) do
		local c, t = y > 3 and COL.dk or COL.fe, y > 3 and 0.2 or 0.12
		bx(2 * H, t, t, 0, y, -H, c)
		bx(t, t, 2 * H, -H, y, 0, c)
		bx(t, t, 2 * H, H, y, 0, c)
		bx(H - 6, t, t, -(H + 6) / 2, y, H, c)
		bx(H - 6, t, t, (H + 6) / 2, y, H, c)
	end
	for _, f in ipairs({ { 2 * H, 0.1, 0, -H }, { 0.1, 2 * H, -H, 0 }, { 0.1, 2 * H, H, 0 }, { H - 6, 0.1, -(H + 6) / 2, H }, { H - 6, 0.1, (H + 6) / 2, H } }) do
		bx(f[1], 3.2, f[2], f[3], 0, f[4], COL.fe, true, "glass")
	end
	-- corner watchtowers: 4 legs, platform, sandbag walls and posts (full detail), roof, searchlight
	for _, c in ipairs({ { -H, -H }, { H, -H }, { -H, H }, { H, H } }) do
		local x, z = c[1], c[2]
		-- the model's searchlight points to +x +z: turn it to the middle of the base
		group("wtower", x, z, math.atan2(-x, -z) - math.pi / 4, function()
			for _, a in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
				bx(0.3, 9, 0.3, x + a[1] * 1.3, 0, z + a[2] * 1.3, COL.ol)
			end
			bx(3.6, 0.3, 3.6, x, 9, z, COL.con)
			if not low then
				bx(3.6, 1.1, 0.2, x, 9.3, z - 1.7, COL.sand)
				bx(3.6, 1.1, 0.2, x, 9.3, z + 1.7, COL.sand)
				bx(0.2, 1.1, 3.6, x - 1.7, 9.3, z, COL.sand)
				bx(0.2, 1.1, 3.6, x + 1.7, 9.3, z, COL.sand)
				for _, a in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
					bx(0.15, 2, 0.15, x + a[1] * 1.6, 10.4, z + a[2] * 1.6, COL.ol)
				end
			end
			bx(4, 0.35, 4, x, 12.4, z, COL.rf)
			bx(0.7, 0.5, 0.7, x - math.sign(x) * 1.3, 12.75, z - math.sign(z) * 1.3, COL.lamp, false, "neon")
		end)
	end
	-- floodlights along the fence (full detail): pole and lamp head
	local function flood(x, z, h)
		bx(0.25, h, 0.25, x, 0, z, COL.fe, false, "cyl")
		bx(1.4, 0.45, 0.5, x, h, z, COL.lamp, false, "neon")
	end
	if not low then
		for i = -H + H / 2, H - 1, H / 2 do
			for _, q in ipairs({ { i, -H + 2 }, { -H + 2, i }, { H - 2, i } }) do
				flood(q[1], q[2], 9)
			end
		end
	end
	-- plain flags (no insignia): pole and cloth
	local function flag(x, z, h)
		bx(0.16, h, 0.16, x, 0, z, COL.fe, false, "cyl")
		bx(2.4, 1.5, 0.05, x + 1.2, h - 1.55, z, COL.flag)
	end
	-- sandbag arc: a few short segments (web 8 bags x 2 layers)
	local function sbag(x, z, r, a0, a1, gap)
		local k = low and 3 or 5
		for i = 0, k do
			local a = a0 + (a1 - a0) * i / k
			if not (gap and math.abs(a) < 0.5) then
				bx(1.6, 0.9, 0.55, x + math.sin(a) * r, 0, z + math.cos(a) * r, COL.sand, true)
			end
		end
	end
	-- gate: guard house, boom barrier, lights, flags, sandbags, jersey barriers
	group("gate", 0, H, 0, function()
		bx(3, 3.4, 3, -8, 0, H - 1, COL.con, true)
		bx(3.4, 0.4, 3.4, -8, 3.4, H - 1, COL.rf)
		bx(2.6, 1, 0.15, -8, 1.4, H + 0.55, COL.win)
		bx(0.3, 1.2, 0.3, 4.2, 0, H, COL.rd)
		for i = 0, 3 do
			bx(0.9, 0.25, 0.25, 3.5 - i * 0.9 - 0.45, 1.1, H, i % 2 == 1 and COL.rd or COL.wh)
		end
		for _, s in ipairs({ -1, 1 }) do
			sbag(s * 7, H + 4, 2.2, s < 0 and -0.5 or -0.5 + math.pi, s < 0 and 1.8 or 1.8 + math.pi)
		end
		if not low then
			for _, q in ipairs({ { -2.2, H + 10 }, { 2.2, H + 15 }, { -2.2, H + 20 } }) do
				bx(3, 0.9, 0.6, q[1], 0, q[2], COL.con, true)
			end
		end
	end)
	for _, s in ipairs({ -1, 1 }) do
		flood(s * 6.5, H - 3, 8)
		flag(s * 11, H - 2, 9)
	end
	-- Command Post (web bldg(0,0,18,14,7,con,dk)) on a parade ground, with antennas, flags and a sandbag arc
	group("cp", 0, 0, 0, function()
		bx(30, 0.22, 10, 0, 0, 12, COL.pav)
		do
			local x, z, w, d, h = 0, 0, 18, 14, 7
			bx(w, h, d, x, 0, z, COL.con, true)
			bx(w + 0.6, 0.5, d + 0.6, x, h, z, COL.dk)
			local nf, nw = math.max(1, math.floor(h / 3.4 + 0.5)), math.max(1, math.floor(w / 3.6))
			for f = 0, nf - 1 do
				for j = 0, nw - 1 do
					local wx = x - w / 2 + (j + 0.5) * w / nw
					if not (f == 0 and math.abs(wx - x) < 1.8) then
						for _, s in ipairs(low and { 1 } or { 1, -1 }) do
							bx(1.4, 1.1, 0.15, wx, f * 3.4 + 1.1, z + s * (d / 2 + 0.05), COL.win)
						end
					end
				end
			end
			bx(1.8, 2.3, 0.15, x, 0, z + d / 2 + 0.06, COL.door)
			bx(2.8, 0.2, 1.3, x, 2.5, z + d / 2 + 0.65, COL.dk)
			bx(0.4, 0.4, 0.3, x, 2.75, z + d / 2 + 0.2, COL.lamp, false, "neon")
			if not low then
				bx(1.8, 0.9, 1.3, x - w / 4, h + 0.5, z, COL.fe)
				bx(0.6, 1.3, 0.6, x + w / 4, h + 0.5, z - d / 5, COL.fe)
				bx(0.5, 0.3, 0.5, x + w / 4, h + 1.8, z - d / 5, COL.dk)
			end
		end
		bx(0.3, 9, 0.3, 6, 7.5, 4, COL.fe)
		bx(0.2, 5, 0.2, -6, 7.5, -4, COL.fe)
		if not low then
			bx(3, 0.15, 0.15, -6, 11.5, -4, COL.fe)
		end
		sbag(0, 7, 4.2, -1.2, 1.2, true) -- open in front of the door
	end)
	for _, x in ipairs({ -4, 0, 4 }) do
		flag(x, 15.5, low and 8 or (x ~= 0 and 9 or 11))
	end
	return P, H, GR
end

-- Where the character appears (web metres): on the access road just inside the gate, facing the Command Post.
function BV.Spawn(sz)
	local H = BV.Half(sz)
	return { 0, 0, H - 12 }, { 0, 0, 0 }
end

-- Server time for the build timers and finish checks, so the view agrees with the server's Office.BaseTick
-- (workspace:GetServerTimeNow(), as Main.client uses for server time); os.time() if it is unavailable (tests inject a clock).
function BV.Now()
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	if ok and type(t) == "number" and t == t then
		return t
	end
	return os.time()
end

-- Can the player visit right now? Pure apart from BV.Busy (another Interior room open).
BV.Busy = function()
	local ok, I = pcall(function()
		return require(script.Parent:WaitForChild("Interior"))
	end)
	return ok and I.InRoom ~= nil and I.InRoom() == true
end
function BV.Can(s, now)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" then
		return false, "You have no military base yet"
	end
	local tr = s.trip
	if type(tr) == "table" and (tonumber(tr.arr) or 0) > (now or BV.Now()) then
		return false, "You're travelling. Visit the base once you land"
	end
	if BV.Busy() then
		return false, "Leave this room first, then visit the base"
	end
	return true
end

local cur = nil -- { model, back, light, zoom, s, sig, sz, bld, labels, th }
function BV.Active()
	return cur ~= nil
end

-- One part tuple (web metres, see BV.Layout / BaseModels) -> an anchored Part under parent.
local function mk(p, parent, O, SC)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	part.Size = Vector3.new(p[1] * SC, p[2] * SC, p[3] * SC)
	local pos = O + Vector3.new(p[4] * SC, (p[5] + p[2] / 2) * SC, p[6] * SC)
	local cf = CFrame.new(pos)
	if p[10] then
		cf = cf * CFrame.Angles(p[10][1], p[10][2], p[10][3])
	end
	if p[9] == "cyl" then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(p[2] * SC, p[1] * SC, p[1] * SC)
		cf = cf * CFrame.Angles(0, 0, math.pi / 2)
	elseif p[9] == "xcyl" then
		part.Shape = Enum.PartType.Cylinder -- Roblox cylinders lie along x already
	elseif p[9] == "ball" then
		part.Shape = Enum.PartType.Ball
	elseif p[9] == "ell" then -- ellipsoid (a Ball is always round): a block shown through a sphere mesh that fills its size
		local sm = Instance.new("SpecialMesh")
		sm.MeshType = Enum.MeshType.Sphere
		sm.Parent = part
	end
	part.CFrame = cf
	part.Color = Color3.fromHex(p[7])
	part.Material = p[9] == "neon" and Enum.Material.Neon or (p[7] == COL.D and Enum.Material.Grass or Enum.Material.SmoothPlastic)
	part.Transparency = p[9] == "wall" and 1 or (p[9] == "glass" and 0.75 or 0)
	part.CanCollide = p[8]
	part.Parent = parent
	return part
end

-- ---------- wave 14: support buildings on the free ground (web build.mbase DEC: admin, mess, yard, fuel, motor, heli, water,
-- mast, range, extra barracks blocks by Barracks level, tents / vehicle parks), nearest the centre first on a ~20 m lot grid.
-- Plain boxes and cylinders (the web's quonset huts, cones and parked vehicles are boxes here). obs = {x0, x1, z0, z1} rects in use.
BV.FILLLOW = 2
BV.FILLK = { "admin", "mess", "yard", "fuel", "motor", "heli", "water", "mast", "range" }
function BV.FillCells(H, obs)
	local E = H - 22
	local stp = math.max(22, H / 4.6)
	local nC = math.floor(2 * E / stp) + 1
	local cells = {}
	for a = 0, nC - 1 do
		for b = 0, nC - 1 do
			local x = -E + a * 2 * E / math.max(1, nC - 1)
			local z = -E + b * 2 * E / math.max(1, nC - 1)
			local hit = false
			for _, o in ipairs(obs) do
				if x > o[1] - 9.5 and x < o[2] + 9.5 and z > o[3] - 9.5 and z < o[4] + 9.5 then
					hit = true
					break
				end
			end
			if not hit then
				table.insert(cells, { x = x, z = z })
			end
		end
	end
	table.sort(cells, function(p, q)
		local dp, dq = p.x * p.x + p.z * p.z, q.x * q.x + q.z * q.z
		if dp ~= dq then
			return dp < dq
		end
		return p.x < q.x or (p.x == q.x and p.z < q.z)
	end)
	return cells
end
function BV.FillWant(barLv, low)
	local want = table.clone(BV.FILLK)
	for _ = 1, math.min(6, math.ceil((tonumber(barLv) or 0) / 2)) do
		table.insert(want, "bx")
	end
	for j = 0, (low and 2 or 8) - 1 do
		table.insert(want, j % 2 == 1 and "tent" or "park")
	end
	return want
end
-- returns part tuples and the rects the fillers use (for the unit layout)
function BV.Fillers(m, H, obs, low)
	local P, R, G, grp = {}, {}, {}, nil
	local function bx(w, h, d, x, y, z, c, solid, kind)
		table.insert(P, { w, h, d, x, y, z, c, solid == true, kind })
		if grp and c ~= COL.flag and not (kind == "cyl" and w == 0.16) then -- flags keep waving on their own poles
			table.insert(grp.parts, #P)
		end
	end
	local function bldg(x, z, w, d, h, c, r)
		bx(w, h, d, x, 0, z, c, true)
		bx(w + 0.4, 0.4, d + 0.4, x, h, z, r)
		if not low then
			for j = 0, math.max(0, math.floor(w / 4) - 1) do
				bx(1.4, 1.1, 0.15, x - w / 2 + (j + 0.5) * w / math.max(1, math.floor(w / 4)), 1.4, z + d / 2 + 0.05, COL.win)
			end
		end
	end
	local function flag(x, z, h)
		bx(0.16, h, 0.16, x, 0, z, COL.fe, false, "cyl")
		bx(2.4, 1.5, 0.05, x + 1.2, h - 1.55, z, COL.flag)
	end
	local olive, brick, dirt, camo, beac = COL.ol, "8c6b55", "9b8461", "56683f", "ef4444"
	local DEC = {
		admin = function(x, z)
			bldg(x, z - 2, 14, 9, 7, COL.con, COL.dk)
			bx(14, 0.22, 6, x, 0, z + 6, COL.pav)
			flag(x + 6, z + 3, 7)
		end,
		mess = function(x, z)
			bldg(x, z, 16, 10, 4.2, brick, COL.rf)
			bx(0.8, 2.5, 0.8, x - 5, 4.2, z - 2, COL.dk, false, "cyl")
		end,
		yard = function(x, z)
			bx(19, 0.22, 19, x, 0, z, dirt)
			if not low then
				bx(4, 2.2, 0.3, x + 6, 0.2, z - 7, "8b6a43", true)
				bx(0.25, 4, 0.25, x + 8, 0.2, z - 2, COL.fe)
				bx(0.25, 4, 0.25, x + 8, 0.2, z + 2, COL.fe)
				bx(0.25, 0.25, 4, x + 8, 4.2, z, COL.fe)
			end
		end,
		fuel = function(x, z)
			bx(14, 0.22, 12, x, 0, z, COL.pav)
			for _, q in ipairs({ { -4, -3 }, { 4, -3 }, { -4, 3 }, { 4, 3 } }) do
				bx(0.4, 4.5, 0.4, x + q[1], 0, z + q[2], COL.fe)
			end
			bx(10, 0.5, 8, x, 4.5, z, "e4e4e4")
			bx(10.1, 0.4, 8.1, x, 4.4, z, COL.rd)
			bx(3, 2.6, 3, x, 0, z - 5, COL.con, true)
			bx(6, 2.8, 2.8, x, 0.2, z + 5, COL.wh, true)
		end,
		motor = function(x, z)
			bx(14, 4, 8, x, 0, z - 4, olive, true)
			bx(14, 4, 8, x, 0, z + 4.5, olive, true)
			if not low then
				bx(4, 0.6, 2, x + 9.5, 0, z, COL.dk)
			end
		end,
		heli = function(x, z)
			bx(16, 0.24, 16, x, 0, z, COL.con)
			bx(0.8, 0.05, 4.6, x - 1.6, 0.24, z, COL.ln)
			bx(0.8, 0.05, 4.6, x + 1.6, 0.24, z, COL.ln)
			bx(2.4, 0.05, 0.8, x, 0.24, z, COL.ln)
		end,
		water = function(x, z)
			for _, q in ipairs({ { -2, -2 }, { 2, -2 }, { -2, 2 }, { 2, 2 } }) do
				bx(0.35, 12, 0.35, x + q[1], 0, z + q[2], COL.fe)
			end
			bx(6.8, 4, 6.8, x, 12, z, COL.wh, false, "cyl")
			bx(5, 1.6, 5, x, 16, z, COL.rf)
			bx(0.5, 0.5, 0.5, x, 17.6, z, beac, false, "neon")
		end,
		mast = function(x, z)
			bx(5, 2.6, 4, x + 4, 0, z, COL.con, true)
			bx(0.8, 28, 0.8, x - 2, 0, z, COL.fe)
			if not low then
				for y = 4, 24, 8 do
					bx(2.2 - y / 16, 0.12, 2.2 - y / 16, x - 2, y, z, COL.fe)
				end
			end
			bx(0.5, 0.5, 0.5, x - 2, 28, z, beac, false, "neon")
		end,
		range = function(x, z)
			bx(8, 0.22, 19, x, 0, z, dirt)
			bx(9, 2.6, 1.6, x, 0, z - 9, "7a6a4a", true)
			for j = 0, 3 do
				bx(1, 1, 0.08, x - 3 + j * 2, 1.4, z - 7.5, j % 2 == 1 and COL.wh or COL.rd)
			end
			bx(8, 0.2, 2.6, x, 2.4, z + 8, COL.rf)
		end,
		bx = function(x, z)
			bldg(x, z, 16, 7, 4.2, olive, COL.dk)
		end,
		park = function(x, z)
			bx(14, 0.22, 12, x, 0, z, COL.pav)
			bx(13, 0.12, 11, x, 3.4, z, camo)
			for _, q in ipairs({ { -6, -5 }, { 6, -5 }, { -6, 5 }, { 6, 5 } }) do
				bx(0.2, 3.4, 0.2, x + q[1], 0, z + q[2], COL.fe)
			end
			bx(4.5, 1.8, 2.2, x - 3, 0.22, z, olive, true)
		end,
		tent = function(x, z)
			for _, a in ipairs({ -4, 4 }) do
				bx(4.2, 2.6, 4.2, x + a, 0, z, camo, true)
			end
		end,
	}
	local b = type(m) == "table" and type(m.b) == "table" and m.b or {}
	local cells = BV.FillCells(H, obs)
	local want = BV.FillWant(type(b.bar) == "table" and b.bar.lv or 0, low)
	-- Roblox: low graphics keeps the whole base under 400 parts, so only the first BV.FILLLOW lots are built there
	for j = 1, math.min(#cells, #want, low and BV.FILLLOW or #want) do
		local c = cells[j]
		grp = { unit = want[j], x = c.x, z = c.z, turn = 0, parts = {} }
		table.insert(G, grp)
		DEC[want[j]](c.x, c.z)
		table.insert(R, { c.x - 9.5, c.x + 9.5, c.z - 9.5, c.z + 9.5 })
	end
	return P, R, G
end
-- waving flags and turning rotors (web dyn "flag" / "rotor"): parts per Buildings model, moved by the Heartbeat in BV.Enter
BV.FLAGS = setmetatable({}, { __mode = "k" })
BV.ROTORS = setmetatable({}, { __mode = "k" })
BV.ROTORRATE = 14 -- radians per second
function BV.IsRotor(p) -- helicopter main/tail rotor blades: a very thin, long plate (generated BaseUnits/helicopter.lua)
	return p[2] <= 0.05 and math.max(p[1], p[3]) >= 5
end
function BV.WaveStep(bld, t)
	local list = BV.FLAGS[bld]
	if not list then
		return 0
	end
	for _, f in ipairs(list) do
		if f.p.Parent then
			-- the cloth hangs 1.2 m out from its pole (flag(): cloth centre x + 1.2)
			f.p.CFrame = f.pole * CFrame.Angles(0, 0.35 * math.sin(t * 2.2 + f.ph), 0) * CFrame.new(1.2 * BV.SC, 0, 0)
		end
	end
	return #list
end
function BV.RotorStep(bld, a)
	local list = BV.ROTORS[bld]
	if not list then
		return 0
	end
	for _, r in ipairs(list) do
		local hub = CFrame.new(r.hub)
		local turn = r.axis == "z" and CFrame.Angles(0, 0, a) or CFrame.Angles(0, a, 0) -- the tail rotor turns around z
		for _, part in ipairs(r.parts) do
			if part.Parent then
				part.CFrame = hub * turn * hub:Inverse() * part.CFrame
			end
		end
	end
	return #list
end
-- radar dish parts per Buildings model (weak keys: a destroyed model drops out); turned by the spin loop in BV.Enter
BV.SPIN = setmetatable({}, { __mode = "k" })
BV.SPINRATE = 0.8 -- radians per second
-- turn the radar parts of one Buildings model by angle a around the dish's own vertical axis (the mast)
function BV.SpinStep(bld, a)
	local list = BV.SPIN[bld]
	if not list or not list[1].Parent then
		return 0
	end
	local pv = list.at or list[1].CFrame.Position -- the simple dish sits centred on the mast
	local r = CFrame.new(pv) * CFrame.Angles(0, a, 0) * CFrame.new(Vector3.zero - pv)
	for _, part in ipairs(list) do
		part.CFrame = r * part.CFrame
	end
	return #list
end
-- The seven base buildings (PR 2; models and pad layout in BaseModels.lua, web build.mbase B{}).
local BMmod = nil
local function BM()
	BMmod = BMmod or require(script.Parent:WaitForChild("BaseModels"))
	return BMmod
end
BV.CAPB = 700 -- parts the buildings may add at most (all seven at level 10, Vast, full detail)
BV.CAPU = 250 -- parts the parked units may add at most (models, helipad, labels)

-- ---------- PR 3: parked units (web milShowSet 15750, milUnitsInto 15752; Mark, 2026-12-09) ----------
-- Models: the Blender meshes of Shared/UnitMesh.lua (BaseUnits/Mesh_<unit>.lua); the part lists in BaseUnits/<unit>.lua give
-- the footprint and the invisible hitbox, and are what low graphics (or a device that can't build the meshes) shows.
BV.UNITS = { "infantry", "armored", "helicopter", "jet" }
local umods = {}
BV.UnitModel = function(k)
	umods[k] = umods[k] or require(script.Parent:WaitForChild("BaseUnits"):WaitForChild(k))
	return umods[k]
end
-- Is the base's country at war? Web milShowSet: (S.wars || []).some(w => w.l >= 4 && (w.a === m.cty || w.b === m.cty)),
-- War.lua's level 4 "War" (the same s.wars test as Intel's atWar for a country).
function BV.AtWar(s)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" or type(s.wars) ~= "table" then
		return false
	end
	for _, w in ipairs(s.wars) do
		if type(w) == "table" and (tonumber(w.l) or 0) >= 4 and (w.a == m.cty or w.b == m.cty) then
			return true
		end
	end
	return false
end
-- Do you govern the base's country? The same test as Office.BLv (the building bonuses): an office (r >= 1) in m.cty.
function BV.GovHome(s)
	local m, p = type(s) == "table" and s.mbase, type(s) == "table" and s.pol
	return type(m) == "table" and type(p) == "table" and (tonumber(p.r) or -1) >= 1 and p.c ~= nil and p.c == m.cty
end
-- Pure (web milShowSet + milUnitsInto): nil while at war or when you don't govern the base's country, or with no
-- infantry, armour or air wings. Else the real counts and what is shown: 3 infantry if you have any, 1 armoured vehicle
-- (2 from 2 up), a jet with any air wings and a helicopter from 3 air wings. Logistics units are never shown (web).
function BV.UnitSet(s, atWar, govHome)
	if atWar or not govHome then
		return nil
	end
	local p = type(s) == "table" and s.pol
	local u = type(p) == "table" and type(p.mil) == "table" and p.mil.units
	if type(u) ~= "table" then
		return nil
	end
	local function n(v)
		v = tonumber(v) or 0
		return v == v and math.max(0, math.floor(v)) or 0
	end
	local inf, arm, air = n(u.inf), n(u.arm), n(u.air)
	if inf + arm + air == 0 then
		return nil
	end
	return { inf = inf, arm = arm, air = air, ninf = inf > 0 and 3 or 0, narm = arm >= 2 and 2 or (arm > 0 and 1 or 0), jet = air > 0, heli = air >= 3 }
end
BV.ICON = { inf = "🪖", arm = "🛡", air = "✈" }
-- Label text for one group: the real count and Army.Str for that unit type (web milStr; garrisons left out, Barracks bonus).
function BV.UnitText(k, count, str)
	local ok, A = pcall(function()
		return require(script.Parent:WaitForChild("Army"))
	end)
	local name = ok and A.C.units[k] and A.C.units[k].n or k
	return ("%s %s ×%d · str %d"):format(BV.ICON[k] or "", name, count, math.floor(str))
end
-- Labels for the shown groups: { inf = text, arm = text, air = text }. Army.Str fills defaults into what it is given, so it
-- reads a private copy of the army and never touches the state (view only).
function BV.UnitLabels(s, set)
	local out = {}
	if not set then
		return out
	end
	local A = require(script.Parent:WaitForChild("Army"))
	local p, mil = s.pol, s.pol.mil
	local units = {}
	for k, v in pairs(mil.units) do
		units[k] = tonumber(v) or 0
	end
	for k in pairs(A.C.units) do
		units[k] = math.max(0, math.floor(units[k] or 0))
	end
	local cp = { pol = { r = p.r, c = p.c, mil = { units = units, occ = type(mil.occ) == "table" and mil.occ or {}, agar = mil.agar } }, mbase = s.mbase }
	for _, k in ipairs({ "inf", "arm", "air" }) do
		if set[k] > 0 then
			out[k] = BV.UnitText(k, set[k], A.Str(cp, nil, k))
		end
	end
	return out
end

-- Free spot search: the nearest point (rings of 1.5 m round the wanted spot) where the group's rect r (relative to its
-- anchor) fits inside +-B and, grown by mg, touches no obstacle rect { x0, x1, z0, z1 }.
local function findSpot(r, px, pz, B, obs, mg)
	local st = 1.5
	local function ok(x, z)
		local a = { x + r[1], x + r[2], z + r[3], z + r[4] }
		if a[1] < -B or a[2] > B or a[3] < -B or a[4] > B then
			return false
		end
		local g = { a[1] - mg, a[2] + mg, a[3] - mg, a[4] + mg }
		for _, o in ipairs(obs) do
			if BM().Hit(g, o) then
				return false
			end
		end
		return true
	end
	for k = 0, math.ceil(4 * B / st) do
		for i = -k, k do
			for _, j in ipairs(k == 0 and { 0 } or { -k, k }) do
				if ok(px + i * st, pz + j * st) then
					return px + i * st, pz + j * st
				end
			end
		end
		for j = -k + 1, k - 1 do
			for _, i in ipairs({ -k, k }) do
				if ok(px + i * st, pz + j * st) then
					return px + i * st, pz + j * st
				end
			end
		end
	end
	return nil
end
BV.CPRECT = { -15.5, 15.5, -8, 18.5 } -- Command Post, parade ground, flags and sandbags (BV.Layout)
BV.HELIPAD = 11 -- metres square
BV.GROUND = 0.2 -- top of the compound's grass (BV.Layout: bx(2G, 1, 2G, 0, -0.8, 0)): units on open ground stand here
BV.PADH, BV.MARKH = 0.15, 0.03 -- helipad slab and H marking thickness
-- Pure: the unit parts in compound metres (BV.Layout tuples), the label anchors { k, x, y, z }, the owner of every part
-- ("inf", "arm", "jet", "heli"), the group rects { k, x0, x1, z0, z1 } and the single units { model name, x, y, z, first part,
-- last part } (BV.Dress). Spots: the web's (infantry -0.45H, armour 0,
-- helicopter 0.3H, all at z -0.5H; jet 0.3H, -0.7H), moved to the nearest free ground inside the ring road, clear of the
-- buildings (BaseModels pads), the Command Post block, the access road and each other. The jet parks on the airfield's
-- runway when the airfield stands (left end of the strip). Models keep the web's orientation (vehicles face +X, the
-- soldiers face +/-Z); the armour stands side by side along z, the infantry squad in a row along x 2.2 m apart (web
-- milUnitsInto: -0.45H + i * 2.2), shoulder to shoulder.
-- Heights: open-ground units, the helipad and its marking stand on the grass top (BV.GROUND, BV.Layout's ground slab);
-- the jet on the runway stands on the tarmac top.
function BV.UnitLayout(m, set, H, now, low, getModel, extra)
	local P, L, own, groups, one = {}, {}, {}, {}, {}
	if not set then
		return P, L, own, groups, one
	end
	getModel = getModel or BV.UnitModel
	local obs = { BV.CPRECT, { -4.5, 4.5, 18.5, H + 1 } }
	for _, r in ipairs(extra or {}) do -- wave 14: the support buildings' lots
		table.insert(obs, r)
	end
	local strip
	for _, pd in ipairs(BM().Pads(m, H, now, low)) do
		for i, r in ipairs(BM().Rects(pd, low)) do
			table.insert(obs, r)
			if pd.k == "air" and pd.lv > 0 and i == 1 then
				strip = { pd = pd, r = r }
			end
		end
	end
	local function put(k, name, mdl, ax, ay, az)
		table.insert(one, { name, ax, ay, az, #P + 1, #P + #mdl.parts })
		for _, p in ipairs(mdl.parts) do
			table.insert(P, { p[1], p[2], p[3], ax + p[4], ay + p[5], az + p[6], p[7], p[8], p[9], p[10] })
			own[#P] = k
		end
	end
	local function place(k, r, x, z)
		local g = { x + r[1], x + r[2], z + r[3], z + r[4] }
		table.insert(obs, g)
		table.insert(groups, { k, g[1], g[2], g[3], g[4] })
	end
	local B = H - 10.5 -- inside the ring road (R = H - 7, 6 m wide)
	-- jet: on the runway, else open ground near the web spot
	if set.jet then
		local J = getModel("jet")
		local r = { J.box[1], J.box[2], J.box[3], J.box[4] }
		local x, z, y = nil, nil, BV.GROUND
		if strip then
			local pd = strip.pd
			local tx, tz = pd.x - 22 * pd.s, pd.z
			local c = { tx + r[1] - 1, tx + r[2] + 1, tz + r[3] - 1, tz + r[4] + 1 }
			local clear = c[1] > -(H - 1.5) and c[2] < H - 1.5 and c[3] > -(H - 1.5) and c[4] < H - 1.5 -- inside the fence
			for _, o in ipairs(obs) do
				if o ~= strip.r and BM().Hit(c, o) then
					clear = false
				end
			end
			if clear then
				x, z, y = tx, tz, 0.25 * pd.s -- on the runway tarmac (BaseModels B.air: 0.25 m, scaled with the level)
			end
		end
		if not x then
			x, z = findSpot(r, 0.3 * H, -0.7 * H, B, obs, 1.5)
		end
		if x then
			put("jet", "jet", J, x, y, z)
			place("jet", r, x, z)
			table.insert(L, { "air", x, y + J.box[5] + 2.5, z })
		end
	end
	-- helicopter on its own pad
	if set.heli then
		local Hm = getModel("helicopter")
		local hp = BV.HELIPAD / 2
		local cx = (Hm.box[1] + Hm.box[2]) / 2
		local r = { cx - hp, cx + hp, -hp, hp }
		local x, z = findSpot(r, 0.3 * H, -0.5 * H, B, obs, 1.5)
		if x then
			local px = x + cx
			local g0 = BV.GROUND
			local mk0, top = g0 + BV.PADH, g0 + BV.PADH + BV.MARKH -- 0.35 marking, 0.38 helicopter
			table.insert(P, { BV.HELIPAD, BV.PADH, BV.HELIPAD, px, g0, z, "7d8086", false })
			own[#P] = "heli"
			for _, q in ipairs({ { 0.6, 4, -1.4 }, { 0.6, 4, 1.4 }, { 2.2, 0.6, 0 } }) do -- a plain white H marking
				table.insert(P, { q[1], BV.MARKH, q[2], px + q[3], mk0, z, "e5e7eb", false })
				own[#P] = "heli"
			end
			put("heli", "helicopter", Hm, x, top, z)
			place("heli", r, x, z)
			if not set.jet then
				table.insert(L, { "air", x, top + Hm.box[5] + 2.5, z })
			end
		end
	end
	-- a line of armour side by side along z (the tanks face +X), then the infantry squad in a row along x (the soldiers
	-- face +/-Z with their shoulders along X, so a row along x puts them shoulder to shoulder, not in single file)
	-- { owner, model, count, step x, step z, web spot x / H }
	for _, g in ipairs({ { "arm", "armored", set.narm, 0, 4.5, 0 }, { "inf", "infantry", set.ninf, 2.2, 0, -0.45 } }) do
		local n = g[3]
		if n > 0 then
			local M = getModel(g[2])
			local r = { M.box[1], M.box[2] + (n - 1) * g[4], M.box[3], M.box[4] + (n - 1) * g[5] }
			local x, z = findSpot(r, g[6] * H, -0.5 * H, B, obs, 1.5)
			if x then
				for i = 0, n - 1 do
					put(g[1], g[2], M, x + i * g[4], BV.GROUND, z + i * g[5])
				end
				place(g[1], r, x, z)
				table.insert(L, { g[1], x + (r[1] + r[2]) / 2, BV.GROUND + M.box[5] + 2.5, z + (r[3] + r[4]) / 2 })
			end
		end
	end
	return P, L, own, groups, one
end

-- Swaps the simple part models of the parked units for the Blender meshes: at once when they are already built, else as soon
-- as each is ready. parts = the Parts of BV.UnitLayout's P in order; the invisible hitbox ("wall") stays. If a mesh can't
-- be built the simple model stays. bld = the Buildings model (its rotors), units = the model the parts are in.
function BV.Dress(bld, units, one, P, parts)
	local UM = require(script.Parent:WaitForChild("UnitMesh"))
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local function swap(u, list)
		local rot = UM.Place(list, O + Vector3.new(u[2] * SC, u[3] * SC, u[4] * SC), units)
		for i = u[5], u[6] do
			if P[i][9] ~= "wall" then
				parts[i]:Destroy()
			end
		end
		if #rot > 0 then
			BV.ROTORS[bld] = rot -- one helicopter at most
		end
	end
	for _, u in ipairs(one) do
		local list = UM.Ready(u[1])
		if list then
			swap(u, list)
		else
			task.defer(function()
				list = UM.Get(u[1], SC)
				if list and units.Parent == bld and bld.Parent then -- not rebuilt or left meanwhile
					swap(u, list)
				end
			end)
		end
	end
end

-- The same for the base buildings: pads = BM.Pads, P / own / parts = BM.Layout's part tuples, their building and Parts.
-- Solid parts stay as invisible walls, so walking, Unstick and the footprints don't change; scaffolding stays visible.
function BV.DressPads(bld, pads, P, own, parts, low)
	local UM = require(script.Parent:WaitForChild("UnitMesh"))
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	for _, pd in ipairs(pads) do
		if pd.lv > 0 then
			local function swap(list)
				local rot = UM.Place(list, O + Vector3.new(pd.x * SC, 0, pd.z * SC), bld, pd.s)
				local left = #BM().Model(pd.k, low) -- an upgrade's scaffold tower comes after the model's own parts
				for i = 1, #P do
					if own[i] == pd.k and left > 0 then
						left -= 1
						if P[i][8] then
							parts[i].Transparency = 1
						else
							parts[i]:Destroy()
						end
					end
				end
				if rot[1] then -- the radar dish
					rot[1].parts.at = rot[1].hub
					BV.SPIN[bld] = rot[1].parts
				end
			end
			local list = UM.Ready(pd.k)
			if list then
				swap(list)
			else
				task.defer(function()
					list = UM.Get(pd.k, SC)
					if list and bld.Parent then
						swap(list)
					end
				end)
			end
		end
	end
end

-- The same for the Command Post, gate, watchtowers and support lots: G = the groups of BV.Layout / BV.Fillers, whose
-- parts are indices into P and parts. Solid parts stay as invisible walls here too.
function BV.DressGroups(model, G, P, parts)
	local UM = require(script.Parent:WaitForChild("UnitMesh"))
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	for _, g in ipairs(G) do
		local function swap(list)
			UM.Place(list, O + Vector3.new(g.x * SC, 0, g.z * SC), model, 1, g.turn)
			for _, i in ipairs(g.parts) do
				if P[i][8] then
					parts[i].Transparency = 1
				else
					parts[i]:Destroy()
				end
			end
		end
		local list = UM.Ready(g.unit)
		if list then
			swap(list)
		else
			task.defer(function()
				list = UM.Get(g.unit, SC)
				if list and model.Parent then
					swap(list)
				end
			end)
		end
	end
end

-- What the units add to the rebuild key: the shown set and each label's text (counts and strength), or "-" when hidden.
function BV.UnitSig(s)
	local set = BV.UnitSet(s, BV.AtWar(s), BV.GovHome(s))
	if not set then
		return "-"
	end
	local lb = BV.UnitLabels(s, set)
	return ("%d,%d,%s,%s|%s|%s|%s"):format(set.ninf, set.narm, tostring(set.jet), tostring(set.heli), lb.inf or "", lb.arm or "", lb.air or "")
end

-- Rebuild key (web mbaSig): land size, graphics trim, each building's shown level and whether it is being built, and the
-- parked units (BV.UnitSig: what is shown and the label texts, so a war, losing office or a recruit batch rebuilds).
function BV.Sig(s, now)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" then
		return ""
	end
	return BM().Sig(m, now or BV.Now(), BV.Low(s)) .. "#" .. BV.UnitSig(s)
end

-- Builds the buildings into a new Model "Buildings" (not parented). Returns model, part count and the timer labels
-- { k, label } of the builds in progress (a BillboardGui over the scaffolding, counting down from b.to; no server calls),
-- the part tuples (web metres, for BV.Unstick; the parked units included) and the parts the units added.
function BV.Buildings(s, now)
	now = now or BV.Now()
	local m = s.mbase
	local low = BV.Low(s)
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local P, L, own = BM().Layout(m, BV.Half(m.sz), now, low)
	local model = Instance.new("Model")
	model.Name = "Buildings"
	local spin, bparts = {}, {}
	for i, p in ipairs(P) do
		local part = mk(p, model, O, SC)
		bparts[i] = part
		if not low and BM().Spin(p, own and own[i]) then
			table.insert(spin, part)
		end
	end
	BV.SPIN[model] = #spin > 0 and spin or nil
	if not low then
		BV.DressPads(model, BM().Pads(m, BV.Half(m.sz), now, low), table.clone(P), own, bparts, low)
	end
	local function board(name, l, w, h, col, text, parent)
		local a = Instance.new("Part")
		a.Name = name
		a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch = true, false, false, false
		a.Transparency = 1
		a.Size = Vector3.new(1, 1, 1)
		a.CFrame = CFrame.new(O + Vector3.new(l[2] * SC, l[3] * SC, l[4] * SC))
		local g = Instance.new("BillboardGui")
		g.Size = UDim2.fromOffset(w, h)
		g.AlwaysOnTop = true
		g.MaxDistance = 400
		g.Adornee = a
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundColor3 = Color3.fromHex("111b2e")
		t.BackgroundTransparency = 0.2
		t.TextColor3 = Color3.fromHex(col)
		t.Font = Enum.Font.GothamBold
		t.TextSize = 15
		t.Text = text
		t.Parent = g
		g.Parent = a
		a.Parent = parent or model
		return t
	end
	local labels = {}
	for _, l in ipairs(L) do
		table.insert(labels, { k = l[1], label = board("Timer", l, 200, 46, "f59e0b", BM().Timer(l[1], m.b[l[1]], now)) })
	end
	-- PR 3: the parked units and one count / strength label per group (static: the rebuild key holds the label texts)
	-- wave 14: support buildings on the free ground (web DEC fillers), placed before the units so they avoid them
	local Hh = BV.Half(m.sz)
	local fobs = { BV.CPRECT, { -4.5, 4.5, 18.5, Hh + 1 } }
	for _, pd in ipairs(BM().Pads(m, Hh, now, low)) do
		for _, r in ipairs(BM().Rects(pd, low)) do
			table.insert(fobs, r)
		end
	end
	local FP, FR, FG = BV.Fillers(m, Hh, fobs, low)
	local fm = Instance.new("Model")
	fm.Name = "Support"
	local flags, fparts = {}, {}
	for i, p in ipairs(FP) do
		local part = mk(p, fm, O, SC)
		fparts[i] = part
		table.insert(P, p)
		if not low and p[7] == COL.flag then
			local pole = CFrame.new(O + Vector3.new((p[4] - 1.2) * SC, (p[5] + p[2] / 2) * SC, p[6] * SC))
			table.insert(flags, { p = part, pole = pole, ph = i })
		end
	end
	fm.Parent = model
	if not low then
		BV.DressGroups(fm, FG, FP, fparts)
	end
	BV.FLAGS[model] = #flags > 0 and flags or nil
	local set = BV.UnitSet(s, BV.AtWar(s), BV.GovHome(s))
	local UP, UL, uown, _, one = BV.UnitLayout(m, set, Hh, now, low, nil, FR)
	local texts = BV.UnitLabels(s, set)
	local units = Instance.new("Model")
	units.Name = "Units"
	local rot, uparts = {}, {}
	for i, p in ipairs(UP) do
		local part = mk(p, units, O, SC)
		uparts[i] = part
		table.insert(P, p)
		if not low and uown and uown[i] == "heli" and BV.IsRotor(p) then
			local key = ("%.2f/%.2f"):format(p[4], p[6])
			rot[key] = rot[key] or { hub = part.Position, parts = {} }
			table.insert(rot[key].parts, part)
		end
	end
	local rl = {}
	for _, r in pairs(rot) do
		table.insert(rl, r)
	end
	BV.ROTORS[model] = #rl > 0 and rl or nil
	units.Parent = model
	if not low then
		BV.Dress(model, units, one, UP, uparts)
	end
	local nu = 0
	for _, l in ipairs(UL) do
		if texts[l[1]] then
			board("UnitLabel", l, 220, 30, "e5e7eb", texts[l[1]], units)
			nu += 1
		end
	end
	return model, #P + #L + nu, labels, P, #UP + nu
end

-- Builds the compound and its buildings into a new Model (not parented). Returns model, spawn position, part count,
-- the Buildings model, the timer labels and every part tuple (compound, buildings and units; web metres, for BV.Unstick).
function BV.Build(s, now)
	local m = s.mbase
	local low = BV.Low(s)
	local L, _, G = BV.Layout(m.sz, low)
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local model = Instance.new("Model")
	model.Name = "MeridiaBase"
	local cnt = 0
	local cflags, lparts = {}, {}
	for i, p in ipairs(L) do
		local part = mk(p, model, O, SC)
		lparts[i] = part
		cnt += 1
		if not low and p[7] == COL.flag then -- gate and Command Post flags wave too
			local pole = CFrame.new(O + Vector3.new((p[4] - 1.2) * SC, (p[5] + p[2] / 2) * SC, p[6] * SC))
			table.insert(cflags, { p = part, pole = pole, ph = i })
		end
	end
	local bld, nb, labels, BP = BV.Buildings(s, now)
	if #cflags > 0 then
		local fl = BV.FLAGS[bld] or {}
		for _, f in ipairs(cflags) do
			table.insert(fl, f)
		end
		BV.FLAGS[bld] = fl
	end
	bld.Parent = model
	cnt += nb
	if not low then
		BV.DressGroups(model, G, L, lparts)
	end
	-- "Leave the base" at the gate: the client's room handler (Interior.OnUse "exit") takes the player back
	local H = BV.Half(m.sz)
	local a = Instance.new("Part")
	a.Name = "Use"
	a.Anchored, a.CanCollide, a.CanQuery, a.CanTouch = true, false, false, false
	a.Transparency = 1
	a.Size = Vector3.new(1, 1, 1)
	a.CFrame = CFrame.new(O + Vector3.new(0, 3, (H - 4) * SC))
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Use"
	pp.ObjectText = "🚪 Leave the base"
	pp.KeyboardKeyCode = Enum.KeyCode.E
	pp.HoldDuration = 0
	pp.RequiresLineOfSight = false
	pp.MaxActivationDistance = 12
	pp.Parent = a
	pp.Triggered:Connect(function()
		BV.Leave()
	end)
	a.Parent = model
	cnt += 1
	local sp = BV.Spawn(m.sz)
	local all = table.clone(L)
	table.move(BP, 1, #BP, #all + 1, all)
	return model, O + Vector3.new(sp[1] * SC, 0, sp[3] * SC), cnt, bld, labels, all
end

-- Leave through the client's room handler (Interior.OnUse "exit": Interior.Exit, the room bar hidden, the HUD back), or
-- straight through BV.Exit if the client has not set one (or its handler left the base open).
function BV.Leave()
	local ok, I = pcall(function()
		return require(script.Parent:WaitForChild("Interior"))
	end)
	if ok and type(I) == "table" and I.OnUse then
		I.OnUse("exit", "🚪 Leave the base")
	end
	if cur then
		BV.Exit()
	end
end
BV.Toast = nil -- set by the client: function(msg) shows a short toast

local function controls(on)
	pcall(function()
		local pm = require(game:GetService("Players").LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
		local c = pm:GetControls()
		if on then
			c:Enable()
		else
			c:Disable()
		end
	end)
end

-- Same as Interior.Enter: save where the character was, build, move in, walking on. Reads s only.
function BV.Enter(s)
	local ok, why = BV.Can(s)
	if not ok then
		return false, why
	end
	if cur then
		BV.Exit()
	end
	local Players, Lighting = game:GetService("Players"), game:GetService("Lighting")
	local plr = Players.LocalPlayer
	local ch = plr.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum) then
		return false, "Your character hasn't loaded yet. Try again in a moment"
	end
	local now = BV.Now()
	local model, spawn, _, bld, labels = BV.Build(s, now)
	model.Parent = workspace
	cur = {
		model = model,
		back = hrp.CFrame,
		light = { Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd },
		zoom = { plr.CameraMaxZoomDistance, plr.CameraMinZoomDistance },
		s = s,
		sig = BV.Sig(s, now),
		sz = s.mbase.sz,
		low = BV.Low(s),
		bld = bld,
		labels = labels,
	}
	-- one loop while inside: once a second, count the timers down and swap a finished build to its model (no per-frame work)
	local c = cur
	c.th = task.spawn(function()
		while cur == c do
			task.wait(1)
			if cur ~= c then
				break
			end
			pcall(BV.Tick, BV.Now()) -- an error in one tick must not kill the timer thread
		end
	end)
	-- radar dish spin (web dyn "spin"): one Heartbeat hook while inside, a couple of parts per frame; none in low graphics
	c.hb = game:GetService("RunService").Heartbeat:Connect(function(dt)
		if cur == c and c.bld then
			BV.SpinStep(c.bld, math.min(dt, 0.1) * BV.SPINRATE)
			BV.RotorStep(c.bld, math.min(dt, 0.1) * BV.ROTORRATE)
			BV.WaveStep(c.bld, os.clock())
		end
	end)
	Lighting.Ambient = Color3.fromRGB(150, 150, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(170, 170, 170)
	Lighting.Brightness = 2
	Lighting.ClockTime = 12
	Lighting.FogEnd = 100000
	plr.CameraMaxZoomDistance = 40
	plr.CameraMinZoomDistance = 0.5
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(spawn + Vector3.new(0, 4, 0), spawn + Vector3.new(0, 4, -10))
	hrp.Anchored = false
	hum.PlatformStand = false
	hum.Sit = false
	if hum.WalkSpeed < 8 then
		hum.WalkSpeed = 16
	end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.CameraSubject = hum
	controls(true)
	return true
end

-- Same as Interior.Exit: character back where it was, lighting and zoom restored, everything built is destroyed.
function BV.Exit()
	if not cur then
		return
	end
	local c = cur
	cur = nil
	if c.th then
		pcall(task.cancel, c.th)
		c.th = nil
	end
	if c.hb then
		c.hb:Disconnect()
		c.hb = nil
	end
	local plr = game:GetService("Players").LocalPlayer
	local Lighting = game:GetService("Lighting")
	local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
	if hrp then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = c.back
	end
	Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = table.unpack(c.light)
	plr.CameraMaxZoomDistance, plr.CameraMinZoomDistance = c.zoom[1], c.zoom[2]
	c.model:Destroy()
	require(script.Parent:WaitForChild("UnitMesh")).Free()
	workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	controls(false)
end

-- The character's HumanoidRootPart, or nil.
local function root()
	local ch = game:GetService("Players").LocalPlayer.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- Puts the character at BV.Spawn the way Enter does: 4 studs up, facing the Command Post.
local function toSpawn(sz)
	local hrp = root()
	if not hrp then
		return
	end
	local SC, O = BV.SC, Vector3.new(BV.O[1], BV.O[2], BV.O[3])
	local sp = BV.Spawn(sz)
	local p = O + Vector3.new(sp[1] * SC, 4, sp[3] * SC)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.lookAt(p, p + Vector3.new(0, 0, -10))
end

-- The character's body around the HumanoidRootPart centre, in studs: half-width (plus a small margin) and how far the
-- body reaches down (feet: R15 hip height + half the root) and up. A part counts only if it cuts into this box, so
-- standing on top of a part (feet at its top) or brushing a wall that did not move does not count.
BV.BODY = { r = 0.4, margin = 0.1, down = 2.5, up = 2 }
BV.LIFT = 3 -- studs from a top surface up to the root centre when the character is lifted onto it

-- Pure: is a character whose root is at pos (studs, world) inside a solid part of P (part tuples in web metres, relative
-- to the compound centre, as BaseModels.Layout returns them)? Returns nil if it is clear; else the free root position,
-- lifted onto the tallest solid part it is in (+ BV.LIFT), again while that spot is inside another part; or "spawn" if
-- no free spot is found within 6 lifts.
function BV.Unstick(P, pos)
	local SC, O = BV.SC, BV.O
	local B = BV.BODY
	local r = B.r + B.margin
	local function over(x, y, z)
		local top = nil
		for _, p in ipairs(P) do
			if p[8] then
				local x0, x1, y0, y1, z0, z1 = BM().PartBox(p)
				x0, x1 = O[1] + x0 * SC, O[1] + x1 * SC
				y0, y1 = O[2] + y0 * SC, O[2] + y1 * SC
				z0, z1 = O[3] + z0 * SC, O[3] + z1 * SC
				if x + r > x0 and x - r < x1 and z + r > z0 and z - r < z1 and y - B.down < y1 - 0.05 and y + B.up > y0 then
					top = math.max(top or -math.huge, y1)
				end
			end
		end
		return top
	end
	local x, y, z = pos.X, pos.Y, pos.Z
	local top = over(x, y, z)
	if not top then
		return nil
	end
	for _ = 1, 6 do
		y = top + BV.LIFT
		top = over(x, y, z)
		if not top then
			return Vector3.new(x, y, z)
		end
	end
	return "spawn"
end

-- After the buildings were rebuilt: move the character out if it now stands inside one of the new solid parts.
local function unstick(P, sz)
	local hrp = root()
	if not hrp then
		return
	end
	local to = BV.Unstick(P, hrp.CFrame.Position)
	if to == "spawn" then
		toSpawn(sz)
	elseif to then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(to) * hrp.CFrame.Rotation
	end
end

-- New state from the server (Main.client's State handler) or the 1-second loop: rebuild only if BV.Sig changed. Only the
-- buildings are rebuilt; a different land size rebuilds the whole compound in place and moves the character to the new
-- spawn. After a rebuild a character caught inside a new solid part is lifted out (BV.Unstick). If the base is gone from
-- the save, the visit ends (BV.Leave) with a toast. Returns true if anything was rebuilt.
function BV.Sync(s, now)
	if not cur or type(s) ~= "table" then
		return false
	end
	if type(s.mbase) ~= "table" then
		BV.Leave()
		if BV.Toast then
			pcall(BV.Toast, "Your military base is gone, so you've left it")
		end
		return false
	end
	now = now or BV.Now()
	cur.s = s
	local sig = BV.Sig(s, now)
	if sig == cur.sig then
		return false
	end
	cur.sig = sig
	local low = BV.Low(s)
	if s.mbase.sz ~= cur.sz or low ~= cur.low then
		-- a new land size, or the graphics trim changed (Roblox graphics quality / s.set.gfx): the whole compound is
		-- rebuilt, so the fence, towers and Command Post follow the trim too, not only the buildings
		local resize = s.mbase.sz ~= cur.sz
		local model, _, _, bld, labels, P = BV.Build(s, now)
		model.Parent = workspace
		cur.model:Destroy()
		cur.model, cur.bld, cur.labels, cur.sz, cur.low = model, bld, labels, s.mbase.sz, low
		if resize then
			toSpawn(s.mbase.sz)
		else
			unstick(P, s.mbase.sz)
		end
	else
		cur.bld:Destroy()
		local bld, _, labels, P = BV.Buildings(s, now)
		bld.Parent = cur.model
		cur.bld, cur.labels = bld, labels
		unstick(P, s.mbase.sz)
	end
	return true
end

-- Once a second while inside: rebuild if a build finished (Sync), then refresh every timer label from the saved b.to.
function BV.Tick(now)
	if not cur then
		return
	end
	now = now or BV.Now()
	BV.Sync(cur.s, now)
	if not cur then
		return
	end
	local b = cur.s.mbase.b or {}
	for _, l in ipairs(cur.labels) do
		l.label.Text = BM().Timer(l.k, b[l.k], now)
	end
end

return BV

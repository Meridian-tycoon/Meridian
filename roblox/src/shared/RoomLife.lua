-- Warehouse life for the walk-in Logistics Center (web parts/logistics.js: person, veh, freeSpot, route, crew, lifeStep).
-- Workers walk the aisles, forklifts drive and back out of stops, the manager waits by the staff office.
-- Not ported: delivery trucks at the docks, robots, conveyor, break room, sounds, night shift.
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local R = {}
local SC = 3.5 -- 1 web unit = 3.5 studs (same as Interior)
-- web constants for a level 1 hall (the exported room): BAYS 10, BW 2.6, DOCK 24, one row
local HW, ZEND, ZBACK, LANE = 17.5, 24, -6.8, 14.7

local function box(list, w, h, d, col, x, y, z, shape)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Color3.fromHex(col)
	if shape then
		p.Shape = shape
	end
	p.Size = Vector3.new(w * SC, h * SC, d * SC)
	local e = { p = p, o = CFrame.new(x * SC, (y + h / 2) * SC, z * SC) }
	table.insert(list, e)
	return e
end

-- web person(): legs, body, hi-vis band, head, hard hat
local function person(list, suit, dy, noLegs)
	local legs
	if not noLegs then
		legs = { box(list, 0.13, 0.5, 0.15, "111827", -0.1, dy, 0), box(list, 0.13, 0.5, 0.15, "111827", 0.1, dy, 0) }
	end
	box(list, 0.42, 0.55, 0.26, suit, 0, dy + 0.5, 0)
	box(list, 0.44, 0.12, 0.28, "facc15", 0, dy + 0.78, 0)
	box(list, 0.34, 0.34, 0.34, "f1c27d", 0, dy + 1.05, 0, Enum.PartType.Ball)
	box(list, 0.38, 0.12, 0.38, "f59e0b", 0, dy + 1.3, 0)
	return legs
end

-- a simple forklift: body, mast, forks, wheels (web veh "fork")
local function forklift(list)
	box(list, 1.0, 0.5, 1.6, "facc15", 0, 0.2, 0.1)
	box(list, 0.9, 0.5, 0.5, "1f2937", 0, 0.7, 0.65)
	for _, x in ipairs({ -0.35, 0.35 }) do
		box(list, 0.08, 2.0, 0.08, "334155", x, 0.2, -0.75)
		box(list, 0.1, 0.05, 1.0, "94a3b8", x, 0.12, -1.3)
	end
	for _, w in ipairs({ { -0.5, -0.45 }, { 0.5, -0.45 }, { -0.5, 0.6 }, { 0.5, 0.6 } }) do
		box(list, 0.18, 0.4, 0.4, "111111", w[1], 0, w[2])
	end
end

-- crew size: the web follows the payroll; Roblox has no warehouse staff yet, so it follows the center's level
function R.Start(model, origin, level)
	local rng = Random.new()
	-- obstacles: anything solid standing on the floor (racks, desks, crates), as world-axis boxes in web units
	local obs = {}
	for _, q in ipairs(model:GetChildren()) do
		if q:IsA("BasePart") and q.CanCollide and q.Name ~= "SafetyFloor" then
			local cf, sz = q.CFrame, q.Size
			local rx, _, rz = cf.RightVector, cf.UpVector, cf.LookVector
			local up = cf.UpVector
			local hx = (math.abs(rx.X) * sz.X + math.abs(up.X) * sz.Y + math.abs(rz.X) * sz.Z) / 2
			local hy = (math.abs(rx.Y) * sz.X + math.abs(up.Y) * sz.Y + math.abs(rz.Y) * sz.Z) / 2
			local hz = (math.abs(rx.Z) * sz.X + math.abs(up.Z) * sz.Y + math.abs(rz.Z) * sz.Z) / 2
			local c = cf.Position - origin
			-- taller than a kerb, and reaching below head height
			if c.Y + hy > 1 and c.Y - hy < 6 and hx < 40 and hz < 40 then
				table.insert(obs, { (c.X - hx) / SC, (c.X + hx) / SC, (c.Z - hz) / SC, (c.Z + hz) / SC })
			end
		end
	end
	local function blocked(x, z)
		for _, o in ipairs(obs) do
			if x > o[1] - 0.45 and x < o[2] + 0.45 and z > o[3] - 0.45 and z < o[4] + 0.45 then
				return true
			end
		end
		return false
	end
	local function freeSpot()
		for _ = 1, 40 do
			local x, z = (rng:NextNumber() * 2 - 1) * (HW - 2), ZBACK + 2 + rng:NextNumber() * (ZEND - ZBACK - 5)
			if not blocked(x, z) then
				return x, z
			end
		end
		return 0, ZEND - 6
	end
	local function route(w)
		local tx, tz = freeSpot()
		local lx = math.abs(w.x - LANE) < math.abs(w.x + LANE) and LANE or -LANE
		if math.abs(tz - w.z) > 2 then
			w.path = { { lx, w.z }, { lx, tz }, { tx, tz } }
		else
			w.path = { { tx, tz } }
		end
		w.wait = 0
	end

	local folder = Instance.new("Folder")
	folder.Name = "Crew"
	folder.Parent = model
	local n = math.clamp(3 + (level or 1), 4, 12)
	local nf = math.min(4, math.floor(n / 3))
	local crew = {}
	for i = 1, n do
		local fork = i <= nf
		local w = { list = {}, fork = fork, sp = fork and 3.2 or 1.5 + rng:NextNumber() * 0.4, ph = rng:NextNumber() * 6, yaw = 0, wait = 0 }
		if fork then
			forklift(w.list)
			person(w.list, "334155", 0.55, true)
		else
			w.legs = person(w.list, "ea580c", 0, false)
		end
		w.x, w.z = freeSpot()
		for _, e in ipairs(w.list) do
			e.p.Parent = folder
		end
		route(w)
		table.insert(crew, w)
	end
	R.crew = { origin = origin, folder = folder, list = crew }
	-- the manager waits by the staff office door
	do
		local m = { list = {}, x = HW - 7.5, z = ZEND - 11.5, yaw = -math.pi / 2 }
		person(m.list, "1e3a8a", 0, false)
		local base = CFrame.new(origin + Vector3.new(m.x * SC, 0, m.z * SC)) * CFrame.Angles(0, m.yaw, 0)
		for _, e in ipairs(m.list) do
			e.p.CFrame = base * e.o
			e.p.Parent = folder
		end
		R.crew.boss = { list = m.list, base = base }
	end

	local parts, cfs = {}, {}
	local conn
	conn = RunService.Heartbeat:Connect(function(dt)
		if not folder.Parent then
			conn:Disconnect()
			return
		end
		dt = math.min(dt, 0.1)
		table.clear(parts)
		table.clear(cfs)
		for _, w in ipairs(crew) do
			local swing = 0
			if w.wait > 0 then
				w.wait -= dt
				if w.wait <= 0 and w.fork and w.fx then
					w.back = 1.2
				end
			elseif w.back and w.back > 0 then
				-- forklift backs out of a stop before driving on
				w.back -= dt
				w.x -= w.fx * 1.2 * dt
				w.z -= w.fz * 1.2 * dt
				-- reversing alarm, louder the closer you stand (web: within 14 units)
				w.beep = (w.beep or 0) - dt
				if w.beep < 0 then
					w.beep = 0.5
					local ch = Players.LocalPlayer.Character
					local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
					if hrp then
						local p = hrp.Position - origin
						local dd = math.sqrt((p.X / SC - w.x) ^ 2 + (p.Z / SC - w.z) ^ 2)
						if dd < 14 then
							Sfx.Play("beep", 1 - dd / 14)
						end
					end
				end
				if w.back <= 0 then
					route(w)
				end
			else
				local p = w.path[1]
				if not p then
					route(w)
				else
					local dx, dz = p[1] - w.x, p[2] - w.z
					local d = math.sqrt(dx * dx + dz * dz)
					if d < 0.15 then
						table.remove(w.path, 1)
						if #w.path == 0 then
							w.wait = 2 + rng:NextNumber() * 5
						end
					else
						local st = math.min(d, w.sp * dt)
						w.x += dx / d * st
						w.z += dz / d * st
						w.yaw = math.atan2(-dx, -dz)
						w.fx, w.fz = dx / d, dz / d
						if w.legs then
							w.ph += dt * 9
							swing = math.sin(w.ph) * 0.5
						end
					end
				end
			end
			local base = CFrame.new(origin + Vector3.new(w.x * SC, 0, w.z * SC)) * CFrame.Angles(0, w.yaw, 0)
			for _, e in ipairs(w.list) do
				local cf = base * e.o
				if w.legs and swing ~= 0 and (e == w.legs[1] or e == w.legs[2]) then
					-- swing from the hip (top of the leg)
					local hip = CFrame.new(0, 0.25 * SC, 0)
					cf = cf * hip * CFrame.Angles(e == w.legs[1] and swing or -swing, 0, 0) * hip:Inverse()
				end
				table.insert(parts, e.p)
				table.insert(cfs, cf)
			end
		end
		workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end)
	return folder
end

-- Swaps the box people and forklifts for the Blender ones (RoomLook). kit = unit -> templates of UnitMesh, tune(parts) sets the
-- lamp colours. The walkers keep their two box legs, which swing.
function R.Swap(kit, tune)
	local c = R.crew
	if not (c and c.folder.Parent) then
		return
	end
	local function add(list, unit, k, o)
		for _, t in ipairs(kit[unit]) do
			local p = t.part:Clone()
			p.Size *= k
			p.CastShadow = false
			p.Parent = c.folder
			tune({ p })
			table.insert(list, { p = p, o = o * CFrame.new(t.mid * k) })
		end
	end
	local function drop(list, keep)
		for i, e in ipairs(list) do
			if i > keep then
				e.p:Destroy()
			end
		end
	end
	for _, w in ipairs(c.list) do
		local list = {}
		if w.fork then
			drop(w.list, 0)
			add(list, "r_fork", 0.87, CFrame.identity)
			add(list, "r_driver", 0.9, CFrame.new(0, 0.37 * SC, 0.2 * SC))
		else
			drop(w.list, 2)
			for i = 1, 2 do
				list[i] = w.list[i]
				list[i].p.Color = Color3.fromHex("38424f")
			end
			add(list, "r_crew", 1, CFrame.identity)
			w.legs = { list[1], list[2] }
		end
		w.list = list
	end
	local list = {}
	drop(c.boss.list, 0)
	add(list, "r_staff", 1, CFrame.Angles(0, math.pi, 0))
	for _, e in ipairs(list) do
		e.p.CFrame = c.boss.base * e.o
	end
end

return R

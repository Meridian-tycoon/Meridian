-- Blender-built look of the walk-in rooms (Mark, 2026-12-22): the HQ office, the vehicles and crew of the logistics center,
-- and the store's checkouts, trolleys and plants. Shapes: roblox/tools/blender/build_rooms.py. Client only, view only.
-- The rooms are built as before (Interior, SmStore); once a new piece is ready the simple parts under it are hidden and stay
-- as the walls you bump into. Low graphics, or a device that can't build meshes, keeps the simple rooms.
local RL = {}
RL.TAG = "room"
local SC = 3.5 -- studs per metre in the rooms

-- hide = boxes { x0, y0, z0, x1, y1, z1 } in studs from the room's middle: the simple parts whose centre is inside make way.
-- put = { unit, x, y, z in metres, turn in degrees, { solid box w, h, d in metres } or false, stretch }; off = the hidden parts stop being solid
RL.ROOMS = {
	hq = {
		{ hide = { { -30, 2, -30, 30, 22, -21.5 } }, put = { { "r_sky", 0, 1.8, -6.2, 0 }, { "r_win", 0, 0, -6, 0 }, { "r_win", 0, 3.4, -6, 0 } } },
		{ put = { { "r_floor", 0, 0, 0, 0 }, { "r_floor", 0.85, 3.4, 0, 0, false, { 0.894, 1, 1 } } } },
		{ hide = { { -20, 11.05, -11, 20, 11.15, -10 }, { -20, 11.05, 5, 20, 11.15, 6 }, { -20, 22.8, -11, 20, 23.2, -10 }, { -20, 22.8, 5, 20, 23.2, 6 } }, put = { { "r_ceil", 0, 3.18, 0, 0 }, { "r_ceil", 0, 6.6, 0, 0 } } },
		{ hide = { { -4, 0, -13, 4, 5.5, -9 }, { 13, 12.05, -15.6, 22, 16, -12.5 } }, put = { { "r_desk", 0, 0, -3.2, 0 }, { "r_desk", 5, 3.42, -4.1, 0 } } },
		{ hide = { { 16, 12.05, -19.2, 19, 17, -17.5 } }, put = { { "r_chair", 0, 0, -4.05, 0 }, { "r_chair", 5, 3.42, -4.95, 0 } } },
		-- the exported office was caught in the middle of a party: cake, confetti, the simple people
		{ off = true, hide = { { -11, 0, -4.6, 11, 5, 13.2 } }, put = { { "r_staff", -1.75, 0, -2.5, 15 } } },
		{ put = { { "r_dog", 1.6, 0, -2.3, -20 } } },
		{ hide = { { 23, 12, -10.8, 28, 15, -7 } }, put = { { "r_sofa", 4.2, 0, -3.6, 90, { 2.2, 0.8, 0.9 } }, { "r_sofa", 7.3, 3.42, -2.7, 180 } } },
		{ put = { { "r_rug", 5.6, 0, -3.6, 90 }, { "r_rug", 0, 0, -3.3, 0 }, { "r_ctable", 5.6, 0, -3.6, 90, { 1.2, 0.4, 0.6 } } } },
		{ put = { { "r_meet", -4.4, 0, 0.9, 90, { 3, 0.75, 1.2 } } } },
		{ hide = { { 7.5, 12, -20.8, 15, 20.5, -19.5 } }, put = { { "r_shelf", -7.93, 0, -4.1, 90, { 2, 2.3, 0.8 } }, { "r_shelf", 3.2, 3.42, -5.9, 0 } } },
		{ off = true, hide = { { -27.5, 0, 18, -25, 3.5, 20 }, { 25, 0, -20.5, 27.6, 3.5, -18 }, { 25, 12, -20.5, 27.6, 17, -18 } },
			put = { { "r_plant", 7.4, 0, -5.4, 0, { 0.5, 1, 0.5 } }, { "r_plant", -7.4, 0, -5.5, 70 }, { "r_plant", -1.7, 0, 5.5, 140, { 0.5, 1, 0.5 } }, { "r_plant", 1.7, 0, 5.5, 200, { 0.5, 1, 0.5 } }, { "r_plant", 7.4, 3.42, -5.4, 30 } } },
		{ hide = { { 24, 0, -6, 28, 5.2, -3 } }, put = { { "r_coffee", 7.93, 0, -0.6, -90, { 1.9, 0.95, 1.2 } } } },
		{ hide = { { 24, 0, 3, 28, 5.2, 6 } }, put = { { "r_cooler", 7.65, 0, 1.4, -90 } } },
		{ put = { { "r_slats", -7.95, 0, 0, 90 }, { "r_art", 4.7, 1.1, 5.95, 180 } } },
	},
	lc = {
		{ hide = { { 13, 0.1, 51.5, 21.5, 10, 61.5 } }, put = { { "r_fork", 4.98, 0, 16.55, 22.6 } } },
		{ hide = { { -46.5, 0.1, 15.5, -41.5, 6.5, 21.5 } }, put = { { "r_jack", -12.75, 0, 5.55, -34 } } },
		{ hide = { { -47.6, 0.1, 38, -41, 7, 45.5 } }, put = { { "r_cart", -12.7, 0, 11.9, 208 } } },
		{ hide = { { -1, 2, 62, 1, 5.5, 64 } }, put = { { "r_crew", 0, 0, 18, 0 } } },
	},
	sm = {},
}
-- supermarket pieces: SmLook puts each one in a model "Swap_<name>" that knows where it stands
RL.SWAP = { trolley = "r_trolley", check = "r_check", plant = "r_plant" }

-- Pure: is a point (studs from the middle of the room) in one of the boxes?
function RL.In(boxes, x, y, z)
	for _, b in ipairs(boxes) do
		if x >= b[1] and x <= b[4] and y >= b[2] and y <= b[5] and z >= b[3] and z <= b[6] then
			return true
		end
	end
	return false
end
-- Pure: $1.2M
function RL.Money(v)
	v = tonumber(v) or 0
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a))
end

-- Pure: capitals, also for the accents in our city names (string.upper leaves é as it is)
function RL.Upper(t)
	t = t:upper()
	for a, b in pairs({ ["é"] = "É", ["è"] = "È", ["ã"] = "Ã", ["ó"] = "Ó", ["í"] = "Í", ["á"] = "Á", ["ü"] = "Ü", ["ö"] = "Ö", ["ç"] = "Ç" }) do
		t = t:gsub(a, b)
	end
	return t
end

-- Pure: a colour (0..1 each) that would glare under the bloom, taken down to at most 0.8
function RL.Calm(r, g, b)
	local m = (r + g) / 2
	local k = m > 0.8 and 0.8 / m or 1
	return r * k, g * k, b * k
end

local run = 0
local function hide(p, off)
	p.Transparency = 1
	if off then
		p.CanCollide = false
	end
	for _, t in ipairs(p:GetChildren()) do
		if t:IsA("Texture") then
			t.Transparency = 1
		end
	end
end
local function tune(parts)
	for _, p in ipairs(parts) do
		if p.Name == "Lit" then
			p.Color = Color3.fromRGB(150, 170, 215) -- over the warm face colour this neon is a soft white, without a glow
		elseif p.Name == "Screen" then
			p.Material = Enum.Material.SmoothPlastic
			p.Color = Color3.fromHex("5b93bd")
		end
	end
	return parts
end

-- signs that were pictures of a demo save: the player's own name, money and city
local function signs(key, model, origin, s, city)
	local L = require(script.Parent:WaitForChild("SmLook"))
	local cf = CFrame.new(origin)
	local parts = model:GetChildren()
	local function clear(b)
		for _, p in ipairs(parts) do
			if p:IsA("BasePart") then
				local c = p.Position - origin
				if RL.In({ b }, c.X, c.Y, c.Z) then
					hide(p)
				end
			end
		end
	end
	if key == "hq" then
		local name = tostring(s.name or s.co or "Meridian")
		name = RL.Upper(#name > 22 and "Meridian" or name)
		local n = type(s.shops) == "table" and #s.shops or 0
		clear({ -28.02, 7, -0.5, -27.9, 7.6, 0.5 })
		L.sg(model, cf, { name, "HEADQUARTERS" }, 2.9, 0.75, -7.83, 2.05, 0, math.pi / 2, "14181f", "e8d9b5")
		clear({ 27.6, 7, -13, 27.85, 7.6, -12 })
		L.sg(model, cf, { "MERIDIAN NEWS · LIVE", name .. " holds " .. RL.Money(s.cash) .. " in cash", n .. (n == 1 and " business open" or " businesses open") .. " worldwide" }, 2.4, 1.3, 7.9, 2.09, -3.6, -math.pi / 2, "101a2c", "ffffff")
		clear({ -17, 5, -19.15, -15, 6, -19 })
		L.sg(model, cf, { "COMPANY DASHBOARD", "Cash " .. RL.Money(s.cash), "Businesses " .. n }, 1.94, 1.08, -4.6, 1.59, -5.45, 0, "0f1b2d", "8fd0ff")
	elseif key == "lc" and city then
		clear({ -0.5, 28, 83, 0.5, 28.8, 83.5 })
		L.sg(model, cf, { RL.Upper(city) .. " LOGISTICS CENTER" }, 10, 1.3, 0, 8.1, 23.78, math.pi, "14181f", "f2c14e")
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("SurfaceGui") then
			d.LightInfluence = 0 -- readable in the softer light
		end
	end
end

-- Puts the new pieces in the room, one by one (yields); s = the player's state, city = the center's city name.
function RL.Dress(key, model, origin, s, city)
	local room = RL.ROOMS[key]
	if not room then
		return
	end
	run += 1
	local me = run
	local UM = require(script.Parent:WaitForChild("UnitMesh"))
	local function gone()
		return me ~= run or not model.Parent
	end
	local old = model:GetChildren()
	if key == "hq" then
		-- Mark 12-20 found this office too bright, so only a step up from the old light: the new pieces have no glare to add
		local Lighting = game:GetService("Lighting")
		Lighting.Brightness = 1.3
		Lighting.Ambient = Color3.fromRGB(165, 160, 152)
		Lighting.OutdoorAmbient = Color3.fromRGB(175, 170, 164)
		local roof = Instance.new("Part") -- the upper floor had no ceiling
		roof.Name = "Roof"
		roof.Anchored, roof.CanTouch, roof.CanQuery, roof.CastShadow = true, false, false, false
		roof.Material = Enum.Material.SmoothPlastic
		roof.Color = Color3.fromHex("e6e2da")
		roof.Size = Vector3.new(56, 0.3, 42)
		roof.CFrame = CFrame.new(origin + Vector3.new(0, 23.25, 0))
		roof.Parent = model
	end
	if key ~= "sm" then
		for _, p in ipairs(old) do
			if p:IsA("BasePart") and p.Transparency < 1 then
				if key == "hq" and p.Color == Color3.fromHex("b98a5a") and p.Position.Y - origin.Y > 11 then
					p.Color = Color3.fromHex("9c7f60") -- the strip by the stairs, next to the new planks
				end
				if p.Material == Enum.Material.Neon and key == "hq" then
					p.Material = Enum.Material.SmoothPlastic
				elseif p.Material ~= Enum.Material.Neon then
					p.Color = Color3.new(RL.Calm(p.Color.R, p.Color.G, p.Color.B))
					for _, t in ipairs(p:GetChildren()) do
						if t:IsA("Texture") then
							t.Color3 = Color3.new(RL.Calm(t.Color3.R, t.Color3.G, t.Color3.B))
						end
					end
				end
			end
		end
	end
	pcall(signs, key, model, origin, type(s) == "table" and s or {}, city)
	if key == "lc" then
		for _, p in ipairs(old) do -- daylight through the skylights
			if p:IsA("BasePart") and p.Position.Y - origin.Y > 34 and p.Size.X < 20 and p.Size.X > 10 then
				p.Color = Color3.fromHex("a9c9e2")
				for _, t in ipairs(p:GetChildren()) do
					if t:IsA("Texture") then
						t.Color3 = p.Color
					end
				end
			end
		end
	end
	for _, step in ipairs(room) do
		local ok = true
		local kit = {}
		for _, q in ipairs(step.put) do
			kit[q[1]] = kit[q[1]] or UM.Get(q[1], SC, RL.TAG)
			if gone() then
				return
			end
			ok = ok and kit[q[1]] ~= nil
		end
		if ok then
			if step.hide then
				for _, p in ipairs(old) do
					if p:IsA("BasePart") and p.Name ~= "SafetyFloor" and p.Name ~= "Use" then
						local c = p.Position - origin
						if RL.In(step.hide, c.X, c.Y, c.Z) then
							hide(p, step.off)
						end
					end
				end
			end
			for _, q in ipairs(step.put) do
				local at = CFrame.new(origin + Vector3.new(q[2], q[3], q[4]) * SC) * CFrame.Angles(0, math.rad(q[5]), 0)
				for _, p in ipairs(tune(UM.Stretch(kit[q[1]], at, q[7] and Vector3.new(table.unpack(q[7])) or Vector3.one, model))) do
					p.CastShadow = false
				end
				if q[6] then
					local b = Instance.new("Part")
					b.Name = "Solid"
					b.Anchored, b.CanTouch, b.CanQuery, b.CastShadow = true, false, false, false
					b.Transparency = 1
					b.Size = Vector3.new(q[6][1], q[6][2], q[6][3]) * SC
					b.CFrame = at * CFrame.new(0, b.Size.Y / 2, 0)
					b.Parent = model
				end
			end
		end
	end
	if key == "lc" then
		local kit = {}
		for _, u in ipairs({ "r_fork", "r_driver", "r_crew", "r_staff" }) do
			kit[u] = UM.Get(u, SC, RL.TAG)
			if gone() or not kit[u] then
				return
			end
		end
		require(script.Parent:WaitForChild("RoomLife")).Swap(kit, tune)
	elseif key == "sm" then
		for _, m in ipairs(old) do
			local u = m:IsA("Model") and RL.SWAP[m.Name:match("^Swap_(%w+)$") or ""]
			local list = u and UM.Get(u, SC, RL.TAG)
			if gone() then
				return
			end
			if list then
				m:ClearAllChildren()
				for _, p in ipairs(tune(UM.Stretch(list, m:GetAttribute("At"), Vector3.one, m))) do
					p.CastShadow = false
				end
			end
		end
	end
end

-- Leaving: the room itself is destroyed by Interior; give the mesh memory back.
function RL.Strip()
	run += 1
	require(script.Parent:WaitForChild("UnitMesh")).Free(RL.TAG)
end

return RL

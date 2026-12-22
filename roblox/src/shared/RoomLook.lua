-- Blender-built look of the walk-in rooms (Mark, 2026-12-22): the HQ office, the vehicles and crew of the logistics center,
-- the store's checkouts, trolleys and plants (its shelves and goods: SmLook), the president's office and the Antarctic bunker. Shapes: roblox/tools/blender/build_rooms.py. Client only, view only.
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
	pres = {
		{ hide = { { -30, 2, -30, 30, 16, -23 }, { -25.5, 3.5, -21.7, -13.5, 10.95, -20.1 }, { 13.5, 3.5, -21.7, 25.5, 10.95, -20.1 } },
			put = { { "r_sky", 0, 1.8, -6.2, 0 }, { "p_win", -5.6, 0, -6.01, 0 }, { "p_win", 5.6, 0, -6.01, 0 } } },
		{ hide = { { -30, -0.1, -21, 30, 3.8, -20.7 }, { -30, 0, 20.7, -4, 3.8, 21 }, { 4, 0, 20.7, 30, 3.8, 21 }, { -28, 0, -21, -27.7, 3.8, 21 }, { 27.7, 0, -21, 28, 3.8, 21 },
				{ -30, 10.5, -21, 30, 11.05, -20.7 }, { -30, 10.5, 20.7, 30, 11.05, 21 }, { -28, 10.5, -1, -27.7, 11.05, 1 }, { 27.7, 10.5, -1, 28, 11.05, 1 } }, put = { { "p_shell", 0, 0, 0, 0 } } },
		{ put = { { "p_lamp", -8, 1.86, -3.25, 90 }, { "p_lamp", -8, 1.86, 0, 90 }, { "p_lamp", -8, 1.86, 3.25, 90 }, { "p_lamp", 8, 1.86, -3.25, -90 }, { "p_lamp", 8, 1.86, 0, -90 },
			{ "p_lamp", -5.1, 1.86, 6, 180 }, { "p_lamp", 5.1, 1.86, 6, 180 } } }, -- a painting may take their place (PresDecor.Lamps)
		{ hide = { { -4, 0.1, 20.6, 4, 8.4, 21.2 } }, put = { { "p_door", 0, 0, 6.0, 180 } } },
		{ hide = { { -6, 0, -1, 6, 0.2, 20.7 } }, put = { { "p_floor", 0, 0, 0, 0 }, { "p_carpet", 0, 0, 1.55, 0 }, { "p_medal", 0, 0.034, 0.26, 0, false, { 1.25, 1, 1.25 } } } },
		{ hide = { { -1, 6, -21, 1, 8, -20.5 } }, put = { { "p_seal", 0, 2.0, -5.99, 0, false, { 0.76, 0.76, 1 } } } },
		{ hide = { { -10.4, 0, -19, -10, 10, -18.4 }, { 10, 0, -19, 10.4, 10, -18.4 } }, put = { { "p_flag", -2.914, 0, -5.314, 0 }, { "p_flag", 2.914, 0, -5.314, 0 } } },
		{ hide = { { -14, 0, -4.5, -10.5, 11, -1 }, { 10.5, 0, -4.5, 14, 11, -1 }, { -14, 0, 10, -10.5, 11, 14 }, { 10.5, 0, 10, 14, 11, 14 } },
			put = { { "p_col", -3.49, 0, -0.8, 0 }, { "p_col", 3.49, 0, -0.8, 0 }, { "p_col", -3.49, 0, 3.4, 0 }, { "p_col", 3.49, 0, 3.4, 0 } } },
		{ hide = { { -20, 11.05, -12, 20, 11.2, 7 } }, put = { { "p_ceil", 0, 3.2, 0, 0 } } },
		{ hide = { { -1.5, 9.8, -1, 1.5, 10.9, 2.3 } }, put = { { "p_chand", 0, 3.12, 0.26, 0 } } },
		{ hide = { { -5.2, 0, -16, 5.2, 5, -11.3 } }, put = { { "p_desk", 0, 0, -3.91, 0 } } },
		{ hide = { { -1.5, 0, -18, 1.5, 5.2, -16 } }, put = { { "p_chair", 0, 0, -4.85, 0 } } },
		{ hide = { { -27.2, 0, -14.2, -25, 3.3, -1.2 } }, put = { { "p_cab", -7.96, 0, -2.2, 90 } } },
		{ hide = { { 25, 0, 9, 27.6, 8, 15.5 } }, put = { { "p_shop", 7.93, 0, 3.49, -90 } } },
		{ off = true, hide = { { -1, 0, 7.5, 1, 5, 9 } }, put = { { "r_staff", 3.6, 0, -1.75, -15 } } }, -- the simple aide stood in the way in
	},
	bunker = {
		{ hide = { { -43, 0, -28.5, 43, 0.025, 28.5 }, { -43, 6.9, -31.2, 43, 7.1, -31.05 }, { -45.3, 6.9, -22, -45, 7.1, 22 }, { 45, 6.9, -22, 45.3, 7.1, 22 } }, put = { { "b_shell", 0, 0, 0, 0 } } },
		{ hide = { { -30, 13.8, -19, 30, 14, 19 } }, put = { { "b_ceil", 0, 3.98, 0, 0 } } },
		{ hide = { { -5, 0.1, 31.2, 5, 10, 31.8 } }, put = { { "b_door", 0, 0, 9.0, 180 } } },
		{ hide = { { -1, 7.5, -31.05, 1, 8, -30.5 } }, put = { { "b_board", 0, 0, -9.0, 0 } } },
		{ hide = { { -16, 0.1, -11, 16, 3.5, 0.6 } }, put = { { "b_table", 0, 0, -1.486, 0 } } },
		{ hide = { { -1, 5, -6, 1, 6, -4 } }, put = { { "b_holo", 0, 1.56, -1.486, 0 } } },
		{ hide = { { -13.5, 0.1, -13.7, 13.5, 4, -11.8 }, { -13.5, 0.1, 1.3, 13.5, 4, 3.2 }, { -19, 0.1, -6, -17.5, 4, -4.5 }, { 17.5, 0.1, -6, 19, 4, -4.5 } }, put = {} },
		{ hide = { { -45.2, 0, -23, -42, 5, 3 }, { 42, 0, -23, 45.2, 5, 3 } }, put = {} },
		{ hide = { { -45.5, 0, 10, -41, 8, 24 }, { 41, 0, 10, 45.5, 8, 24 } }, put = {} },
		{ hide = { { -30.5, 1, 24, -20, 4.5, 29 }, { 24, 1, 24, 28.5, 4.5, 28.5 } }, put = { { "b_crate", -8, 0, 7.49, 0 }, { "b_crate", -6.4, 0, 7.8, 0, false, { 0.8, 0.8, 0.8 } }, { "b_crate", 7.49, 0, 7.49, 90 } } },
		{ hide = { { -30, 7, 30.5, -16, 8.5, 31.6 }, { 16, 7, 30.5, 30, 8.5, 31.6 } }, put = { { "b_win", -6.51, 0, 8.92, 180 }, { "b_win", 6.51, 0, 8.92, 180 } } },
		{ hide = { { 33, 1, 30, 41, 5.5, 31.3 } }, put = { { "b_air", 10.51, 0, 9.0, 180 } } },
	},
}
-- the bunker's rows: ten chairs along the table and one at each end, three desks and three racks on both sides, four operators
do
	local b = RL.ROOMS.bunker
	for i = -2, 2 do
		table.insert(b[7].put, { "b_chair", i * 1.8, 0, -3.62, 0 })
		table.insert(b[7].put, { "b_chair", i * 1.8, 0, 0.65, 180 })
	end
	table.insert(b[7].put, { "b_chair", -5.05, 0, -1.486, 90 })
	table.insert(b[7].put, { "b_chair", 5.05, 0, -1.486, -90 })
	for _, s in ipairs({ -1, 1 }) do
		for i, z in ipairs({ -5.8, -2.8, 0.2 }) do
			table.insert(b[8].put, { "b_desk", 13 * s, 0, z, -90 * s })
			table.insert(b[8].put, { i == 2 + s and "b_chair" or "b_op", 11.72 * s, 0, z, 90 * s })
		end
		for _, z in ipairs({ 3.66, 4.95, 6.25 }) do
			table.insert(b[9].put, { "b_rack", 13 * s, 0, z, -90 * s })
		end
	end
end
-- light in a room: brightness, ambient, outdoor ambient. Mark 12-20 found the office too bright, so only a step up from the old light.
RL.LIGHT = {
	hq = { 1.3, { 165, 160, 152 }, { 175, 170, 164 } },
	pres = { 1.4, { 172, 163, 150 }, { 180, 172, 160 } },
	bunker = { 1.4, { 164, 170, 178 }, { 172, 178, 186 } },
}
RL.ROOF = { hq = 23.25, pres = 11.36 } -- studs: rooms that had no ceiling get one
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
local flagImg = nil -- the flag picture of the president's office while it is open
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

-- the picture of the player's flag while the president's office is open (also for the flag stands of PresDecor), or nil
function RL.Flag(s)
	local fd = require(script.Parent:WaitForChild("Flags"))[type(s.pol) == "table" and s.pol.c or "Canada"]
	if fd and not flagImg then
		flagImg = require(script.Parent:WaitForChild("Interior")).Image(fd)
	end
	return flagImg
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
	elseif key == "pres" then
		-- both flags were Canada's for everyone: the player's own country now
		RL.Flag(s)
		for _, p in ipairs(flagImg and parts or {}) do
			local c = p:IsA("BasePart") and p.Position - origin
			if c and RL.In({ { -13, 8, -19, 13, 9, -18 } }, math.abs(c.X), c.Y, c.Z) and p.Size.X > 4 then
				for _, x in ipairs(p:GetChildren()) do
					if x:IsA("Texture") then
						x.ColorMapContent = Content.fromObject(flagImg)
					end
				end
			end
		end
		L.sg(model, cf, { "THE LEADER" }, 0.62, 0.1, 0, 0.9, -3.37, 0, "b8923f", "2a1a0c")
		L.sg(model, cf, { "OFFICE SHOP" }, 1.1, 0.09, 7.31, 2.15, 3.49, -math.pi / 2, "46301f", "e8d9b5")
	elseif key == "bunker" then
		L.sg(model, cf, { "MISSION BOARD" }, 2.4, 0.22, 0, 3.75, -8.62, 0, "22292f", "8fd0ff")
		L.sg(model, cf, { "AIRFIELD", "SR-71 · C-130 · B-2" }, 1.4, 0.76, 10.51, 1.47, 8.885, math.pi, "10293b", "8fd0ff")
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
	local light, top = RL.LIGHT[key], RL.ROOF[key]
	if light then
		local Lighting = game:GetService("Lighting")
		Lighting.Brightness = light[1]
		Lighting.Ambient = Color3.fromRGB(table.unpack(light[2]))
		Lighting.OutdoorAmbient = Color3.fromRGB(table.unpack(light[3]))
	end
	if top then
		local roof = Instance.new("Part")
		roof.Name = "Roof"
		roof.Anchored, roof.CanTouch, roof.CanQuery, roof.CastShadow = true, false, false, false
		roof.Material = Enum.Material.SmoothPlastic
		roof.Color = Color3.fromHex("e6e2da")
		roof.Size = Vector3.new(56, 0.3, 42)
		roof.CFrame = CFrame.new(origin + Vector3.new(0, top, 0))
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
					if q[1] == "p_lamp" then
						p.Name = "WallLamp"
					end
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
	if key == "pres" then
		require(script.Parent:WaitForChild("PresDecor")).Lamps(model, origin)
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
		-- fixtures and goods: SmLook asks for the meshes of what stands in the store, also for goods put on a shelf later
		local L = require(script.Parent:WaitForChild("SmLook"))
		L.Kit(function(u)
			task.spawn(function()
				local list = UM.Get(u, SC, RL.TAG)
				if list and not gone() then
					for _, t in ipairs(list) do
						tune({ t.part })
					end
					L.Ready(u, list)
				end
			end)
		end)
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
	require(script.Parent:WaitForChild("SmLook")).Kit(nil)
	require(script.Parent:WaitForChild("UnitMesh")).Free(RL.TAG)
	if flagImg then
		flagImg:Destroy()
		flagImg = nil
	end
end

return RL

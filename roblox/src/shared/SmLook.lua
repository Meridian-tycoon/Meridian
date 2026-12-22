-- Supermarket interior look, ported from web parts/supermarket.js (build, drawFx0, checkout, cartParts) so the Roblox store looks like
-- the web one: warm white walls with dark skirting and a teal band, section-coloured wall panels with stripes and banners (PRODUCE, DAIRY,
-- HOUSEHOLD, BAKERY, FROZEN, DELI), coloured aisle runners, welcome mat, potted plants, flower stand, window mullions, sliding doors, the
-- green brand sign, ceiling troffers and security domes, checkout lanes (green top, belt, scanner, card reader, numbered lane pole),
-- trolley corral, ATM, hanging aisle signs, bakery / deli / freezer back counters, office PC corner, bunting, hanging promo signs, flyer
-- posters, wet-floor sign, and detailed fixtures (shelves with 4 levels of goods in their web pack colours, glass-door fridges, freezer
-- chests, red stepped end-caps, wooden produce crates) with slot signs; goods and fixtures become Blender models once loaded. Client only; parts are anchored and mostly non-colliding.
-- Coordinates are metres from the store centre like the web; y is the bottom of a box (web bx). SC studs per metre.
local L = {}
L.SC = 3.5
local SC = L.SC
local PI = math.pi

-- web GC (pack colour, text colour) and PT (product shape) per good
L.GC = {
	softdrinks = { "dc2626", "fde047" }, water = { "0ea5e9", "ffffff" }, juice = { "f97316", "fef08a" }, wine = { "7f1d1d", "fde68a" },
	canned = { "15803d", "ffffff" }, cbeans = { "ea580c", "ffffff" }, ccorn = { "eab308", "14532d" }, cmeat = { "9f1239", "ffffff" },
	cbeef = { "7c2d12", "ffffff" }, soup = { "b91c1c", "ffffff" }, pasta = { "1d4ed8", "fde047" }, rice = { "f5f5f4", "b91c1c" },
	flour = { "fafaf9", "1e3a8a" }, sugar = { "e0f2fe", "0c4a6e" }, salt = { "1e40af", "ffffff" }, coffee = { "3f2a1d", "fbbf24" },
	snacks = { "facc15", "b91c1c" }, eggs = { "d6c7a1", "78350f" }, milk = { "eff6ff", "1d4ed8" }, cheese = { "fde047", "7c2d12" },
	butter = { "fef3c7", "b45309" }, yoghurt = { "fdf2f8", "be185d" }, beef = { "7f1d1d", "ffffff" }, pork = { "f9a8d4", "831843" },
	chicken = { "fde68a", "7c2d12" }, burgers = { "991b1b", "fde047" }, bread = { "d97706", "ffffff" }, fruit = { "16a34a", "ffffff" },
	veg = { "65a30d", "ffffff" }, detergent = { "7c3aed", "ffffff" }, tpaper = { "f8fafc", "0369a1" }, soap = { "ec4899", "ffffff" },
	paper = { "f1f5f9", "334155" }, clothes = { "475569", "ffffff" }, batteries = { "111827", "facc15" },
}
local PT = {
	softdrinks = "bot", water = "bot", juice = "crt", wine = "wine", canned = "can", cbeans = "can", ccorn = "can", cmeat = "can", cbeef = "can",
	soup = "can", pasta = "pbx", rice = "bag", flour = "bag", sugar = "bag", coffee = "bag", salt = "salt", snacks = "chip", eggs = "egg",
	milk = "jug", cheese = "chz", butter = "but", yoghurt = "yog", beef = "tray", pork = "tray", chicken = "tray", burgers = "tray",
	bread = "loaf", fruit = "pile", veg = "pile", detergent = "det", tpaper = "tp", soap = "soap", paper = "ream", clothes = "clo", batteries = "bat",
}
-- product footprint width and height (web FP widths, prod() heights)
local PH = { bot = { 0.09, 0.27 }, wine = { 0.085, 0.33 }, crt = { 0.09, 0.21 }, can = { 0.085, 0.22 }, pbx = { 0.13, 0.19 }, bag = { 0.13, 0.21 },
	salt = { 0.09, 0.13 }, chip = { 0.17, 0.21 }, egg = { 0.17, 0.13 }, jug = { 0.115, 0.22 }, chz = { 0.2, 0.14 }, but = { 0.12, 0.09 },
	yog = { 0.1, 0.07 }, tray = { 0.22, 0.1 }, loaf = { 0.13, 0.12 }, pile = { 0.2, 0.15 }, det = { 0.16, 0.25 }, tp = { 0.22, 0.2 },
	soap = { 0.1, 0.08 }, ream = { 0.23, 0.17 }, clo = { 0.3, 0.16 }, bat = { 0.1, 0.13 }, box = { 0.12, 0.15 } }
local VIV = { "e53935", "fb8c00", "fdd835", "43a047", "00acc1", "1e88e5", "8e24aa", "d81b60" }
L.VIV = VIV

local MAT = { m = Enum.Material.Metal, g = Enum.Material.Glass, e = Enum.Material.SmoothPlastic, f = Enum.Material.Glass, b = Enum.Material.Fabric, w = Enum.Material.Wood }
-- box: size (sx, sy, sz) metres, bottom-centre at (x, y, z) in the frame cf (studs, rotation)
local function bx(par, cf, sx, sy, sz, col, x, y, z, k, rot)
	local p = Instance.new("Part")
	p.Anchored, p.CanTouch, p.CanCollide, p.CanQuery, p.CastShadow = true, false, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material = (k and MAT[k]) or Enum.Material.SmoothPlastic
	p.Color = Color3.fromHex(col)
	if k == "g" then
		p.Transparency = 0.65
	elseif k == "f" then
		p.Transparency = 0.8
	end
	p.Size = Vector3.new(math.max(sx * SC, 0.02), math.max(sy * SC, 0.02), math.max(sz * SC, 0.02))
	p.CFrame = cf * CFrame.new(x * SC, (y + sy / 2) * SC, z * SC) * (rot or CFrame.identity)
	p.Parent = par
	return p
end
L.bx = bx
-- cylinder standing up (web cy: radius, height, bottom y)
local function cy(par, cf, r, h, col, x, y, z, k, rot)
	local p = bx(par, cf, h, r * 2, r * 2, col, x, y, z, k)
	p.Shape = Enum.PartType.Cylinder
	p.CFrame = cf * CFrame.new(x * SC, (y + h / 2) * SC, z * SC) * (rot or CFrame.identity) * CFrame.Angles(0, 0, PI / 2)
	return p
end
local function sp(par, cf, r, col, x, y, z)
	local p = bx(par, cf, r * 2, r * 2, r * 2, col, x, y - r, z)
	p.Shape = Enum.PartType.Ball
	return p
end
-- sign: a flat panel with text, facing +z of its frame (web sg plane), two = text on both sides
local function sg(par, cf, lines, w, h, x, y, z, ry, bg, fg, two)
	local p = bx(par, cf * CFrame.new(x * SC, 0, z * SC) * CFrame.Angles(0, ry or 0, 0), w, h, 0.02, bg or "14532d", 0, y - h / 2, 0)
	for _, face in ipairs(two and { Enum.NormalId.Back, Enum.NormalId.Front } or { Enum.NormalId.Back }) do
		local g = Instance.new("SurfaceGui")
		g.Face, g.SizingMode, g.PixelsPerStud, g.LightInfluence, g.Brightness = face, Enum.SurfaceGuiSizingMode.PixelsPerStud, 40, 1, 1
		local fr = Instance.new("Frame")
		fr.Size, fr.BackgroundColor3, fr.BorderSizePixel = UDim2.fromScale(1, 1), Color3.fromHex(bg or "14532d"), 0
		fr.Parent = g
		local st = Instance.new("UIStroke")
		st.Color, st.Transparency, st.Thickness = Color3.new(1, 1, 1), 0.65, 3
		st.Parent = fr
		local n = #lines
		for j, t in ipairs(lines) do
			local tl = Instance.new("TextLabel")
			tl.BackgroundTransparency, tl.TextScaled, tl.Font, tl.Text = 1, true, j == 1 and Enum.Font.GothamBlack or Enum.Font.GothamMedium, t
			tl.TextColor3 = Color3.fromHex(fg or "ffffff")
			local hh = n == 1 and 0.8 or (j == 1 and 0.55 or 0.35 / (n - 1))
			local yy = n == 1 and 0.1 or (j == 1 and 0.06 or 0.62 + (j - 2) * hh)
			tl.Size, tl.Position = UDim2.fromScale(0.92, hh), UDim2.fromScale(0.04, yy)
			tl.Parent = fr
		end
		g.Parent = p
	end
	return p
end
L.sg = sg

-- Blender-built goods and fixtures (tools/blender/build_store.py, Shared/BaseUnits/Mesh_s_<name>.lua; Mark's own goods models). Every
-- piece is drawn simple first, in a model of its own, and redrawn from its mesh when that is ready; Shared/RoomLook.lua loads the
-- meshes the store needs (L.Kit) and hands each one over (L.Ready). Low graphics never gets that far.
L.BLOCK = { clothes = 0.6, paper = 0.46, beef = 0.4, pork = 0.4, chicken = 0.4, burgers = 0.4, fruit = 0.34, veg = 0.34 } -- width of a block of a good (m), 0.36 when left out
L.DEEP = { fruit = 0.29, veg = 0.29 } -- and its depth, 0.37 when left out
local FIXED = { "s_shelf", "s_fridge", "s_freezer", "s_endcap", "s_produce", "s_crate" }
local kits, waiting, want = {}, {}, nil -- unit -> templates; unit -> pieces still simple; asks for a mesh

-- one copy of a mesh in a frame (sx = stretch along x)
local function put(par, list, cf, sx)
	for _, t in ipairs(list) do
		local p = t.part:Clone()
		p.CastShadow = false
		local s = Vector3.new(sx or 1, 1, 1)
		p.Size *= s
		p.CFrame = cf * CFrame.new(t.mid * s)
		p.Parent = par
	end
end
local function piece(par, unit, simple, nice)
	local m = Instance.new("Model")
	m.Name = "Kit_" .. unit
	m.Parent = par
	if kits[unit] then
		nice(m, kits[unit])
		return
	end
	simple(m)
	local first = not waiting[unit]
	waiting[unit] = waiting[unit] or {}
	table.insert(waiting[unit], { m, nice })
	if first and want then
		want(unit)
	end
end
-- fn(unit) loads a mesh and calls L.Ready; it is asked for everything on show now (fixtures first) and for what comes later.
-- L.Kit(nil) = the player left the store.
function L.Kit(fn)
	want = fn
	if not fn then
		kits, waiting = {}, {}
		return
	end
	local list = {}
	for unit in pairs(waiting) do
		table.insert(list, unit)
	end
	table.sort(list, function(a, b)
		local x, y = table.find(FIXED, a) or 99, table.find(FIXED, b) or 99
		return x < y or x == y and a < b
	end)
	for _, unit in ipairs(list) do
		fn(unit)
	end
end
function L.Ready(unit, list)
	kits[unit] = list
	local w = waiting[unit]
	waiting[unit] = nil
	for _, q in ipairs(w or {}) do
		if q[1].Parent then
			q[1]:ClearAllChildren()
			q[2](q[1], list)
		end
	end
end
-- Pure: where the blocks of a row stand: { x, z, stretch } in metres, fewer when the stock is low but always one
function L.Blocks(g, len, dep, fr, rnd)
	local w, deep = L.BLOCK[g] or 0.36, L.DEEP[g] or 0.37
	local nx, nz = math.max(1, math.floor(len / w + 0.15)), math.max(1, math.floor(dep / deep + 0.2))
	local sx = math.min(1, len / nx / w)
	local out = {}
	for i = 0, nx - 1 do
		for j = 0, nz - 1 do
			if rnd(i, j) <= fr * 1.08 or (i == nx - 1 and j == nz - 1 and #out == 0) then
				table.insert(out, { -len / 2 + len / nx * (i + 0.5), -j * math.max(deep, dep / nz), sx })
			end
		end
	end
	return out
end

-- a row of goods along local x (length len) with the front at z = 0 going back to -dep; fr = how full (web fillRow, packs merged per item)
local function rnd(a, b, c)
	local v = math.sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
	return v - math.floor(v)
end
local function simpleRow(par, cf, g, len, dep, fr, seed)
	local ty = PT[g] or "box"
	local fw, ph = PH[ty][1], PH[ty][2]
	local cc = L.GC[g] or { "64748b", "ffffff" }
	if ty == "pile" then
		local cols = g == "fruit" and { "dc2626", "f97316", "facc15" } or { "65a30d", "ef4444", "4d7c0f" }
		local r = g == "veg" and 0.075 or 0.05
		local nx, nz = math.floor(len / (2 * r)), math.floor(dep / (2 * r))
		for i = 0, nx - 1, 2 do
			for j = 0, nz - 1, 2 do
				if rnd(seed, i, j) <= fr * 1.1 then
					sp(par, cf, r * 1.6, cols[(i + j) % 3 + 1], -len / 2 + r * (2 * i + 2), r * 1.6, -r * (2 * j + 2))
				end
			end
		end
		return
	end
	-- runs of the same good: one part per ~4 facings, with a white label band like the web packs
	local nf = math.max(1, math.floor(len / fw))
	local grp = math.max(1, math.floor(0.36 / fw))
	local i = 0
	while i < nf do
		local n = math.min(grp, nf - i)
		if rnd(seed, i, 1) <= fr * 1.08 then
			local x = -len / 2 + fw * (i + n / 2) + (len - nf * fw) / 2
			local d = dep * math.clamp(fr + 0.15, 0.3, 1)
			bx(par, cf, fw * n - 0.012, ph, d, cc[1], x, 0, -d / 2)
			if ty ~= "pile" and ty ~= "tray" then
				bx(par, cf, fw * n - 0.008, ph * 0.38, 0.01, cc[2] == "ffffff" and "ffffff" or cc[2], x, ph * 0.3, 0.002)
			end
		end
		i = i + n
	end
end
local function fillRow(par, cf, g, len, dep, fr, seed)
	if not g or fr <= 0 then
		return
	end
	piece(par, "s_" .. g, function(m)
		simpleRow(m, cf, g, len, dep, fr, seed)
	end, function(m, list)
		for _, b in ipairs(L.Blocks(g, len, dep, fr, function(i, j)
			return rnd(seed, i, j + 1)
		end)) do
			put(m, list, cf * CFrame.new(b[1] * SC, 0, (b[2] - 0.015) * SC), b[3])
		end
	end)
end
L.fillRow = fillRow

-- slot sign: good name + stock, blue when stocked, red when empty, slate when unassigned (web slotSign)
local function slotSign(par, cf, t, f, s, x, y, z, ry, w, two, gname)
	local g = f.g and f.g[s]
	local lines, bg
	if not g then
		lines, bg = { "EMPTY SLOT", "Press build to stock" }, "475569"
	else
		local q = (t and t.sh and t.sh[g]) or 0
		lines = { gname(g), q >= 0.5 and ("%d in stock"):format(math.floor(q)) or "EMPTY" }
		bg = q >= 0.5 and (f.k == "endcap" and "a16207" or "1e3a8a") or "7f1d1d"
	end
	sg(par, cf, lines, w or 1.2, 0.38, x, y, z, ry, bg, "ffffff", two)
end

-- one fixture in detail (web drawFx0). cf = fixture frame on the floor. fr(g) = fill 0..1. promo = flyer week.
function L.Fixture(par, cf, f, d, t, fr, gname, promo)
	local seed = (tonumber(f.i) or 1) * 131 + 7
	local G = f.g or {}
	-- the body of a fixture: simple parts, or its mesh
	local function body(simple)
		piece(par, "s_" .. f.k, simple, function(m, list)
			put(m, list, cf)
		end)
	end
	if f.k == "shelf" then
		local Ln = d.d - 0.08
		body(function(m)
			bx(m, cf, 0.9, 0.12, d.d, "1e293b", 0, 0, 0)
			bx(m, cf, 0.05, 1.8, d.d, "e2e8f0", 0, 0.12, 0)
			for _, z in ipairs({ -1, 1 }) do
				bx(m, cf, 0.9, 1.95, 0.05, "94a3b8", 0, 0, z * (d.d / 2 - 0.025), "m")
			end
			bx(m, cf, 0.92, 0.06, d.d + 0.02, "f8fafc", 0, 1.93, 0)
			for s, sd in ipairs({ -1, 1 }) do
				for li, y in ipairs({ 0.12, 0.55, 0.98, 1.41 }) do
					if li > 1 then
						bx(m, cf, 0.4, 0.025, Ln, "cbd5e1", sd * 0.225, y - 0.025, 0, "m")
					end
					bx(m, cf, 0.015, 0.05, Ln, G[s] and "1e3a8a" or "475569", sd * 0.448, y - 0.05, 0)
					if G[s] then
						bx(m, cf, 0.012, 0.045, Ln * 0.9, "fde047", sd * 0.457, y - 0.045, 0)
					end
				end
			end
		end)
		for s, sd in ipairs({ -1, 1 }) do
			local g = G[s]
			for li, y in ipairs({ 0.12, 0.55, 0.98, 1.41 }) do
				fillRow(par, cf * CFrame.new(sd * 0.44 * SC, y * SC, 0) * CFrame.Angles(0, sd * PI / 2, 0), g, Ln - 0.06, 0.38, fr(g), seed + s * 17 + li * 5)
			end
			slotSign(par, cf, t, f, s, sd * 0.47, 2.2, 0, sd * PI / 2, 1.15, false, gname)
		end
	elseif f.k == "fridge" then
		local Ln, nd = d.d - 0.1, 3
		local dw = d.d / nd
		body(function(m)
			bx(m, cf, 0.9, 0.15, d.d, "334155", 0, 0, 0)
			bx(m, cf, 0.9, 0.28, d.d, "f8fafc", 0, 1.95, 0)
			for _, z in ipairs({ -1, 1 }) do
				bx(m, cf, 0.9, 2.1, 0.06, "e2e8f0", 0, 0, z * (d.d / 2 - 0.03))
			end
			bx(m, cf, 0.06, 1.8, Ln, "e0f2fe", 0, 0.15, 0, "e")
			for _, sd in ipairs({ -1, 1 }) do
				bx(m, cf, 0.02, 0.07, d.d, "38bdf8", sd * 0.455, 2.08, 0, "e")
				for _, y in ipairs({ 0.2, 0.62, 1.04, 1.46 }) do
					bx(m, cf, 0.38, 0.02, Ln, "94a3b8", sd * 0.23, y - 0.02, 0, "m")
				end
				for k = 0, nd - 1 do
					bx(m, cf, 0.025, 0.55, 0.025, "cbd5e1", sd * 0.465, 0.85, -d.d / 2 + dw * (k + 1) - 0.12, "m")
				end
				for k = 0, nd do
					bx(m, cf, 0.04, 1.8, 0.05, "94a3b8", sd * 0.44, 0.15, -d.d / 2 + dw * k, "m")
				end
			end
		end)
		for s, sd in ipairs({ -1, 1 }) do
			local g = G[s]
			for li, y in ipairs({ 0.2, 0.62, 1.04, 1.46 }) do
				fillRow(par, cf * CFrame.new(sd * 0.41 * SC, y * SC, 0) * CFrame.Angles(0, sd * PI / 2, 0), g, Ln - 0.06, 0.36, fr(g), seed + s * 17 + li * 5)
			end
			for k = 0, nd - 1 do
				bx(par, cf, 0.025, 1.76, dw - 0.06, "e0f2fe", sd * 0.44, 0.17, -d.d / 2 + dw * (k + 0.5), "f")
			end
			slotSign(par, cf, t, f, s, sd * 0.46, 2.45, 0, sd * PI / 2, 1.15, false, gname)
		end
	elseif f.k == "freezer" then
		body(function(m)
			bx(m, cf, d.w, 0.45, d.d, "f8fafc", 0, 0, 0)
			bx(m, cf, d.w + 0.02, 0.07, d.d + 0.02, "0284c7", 0, 0.32, 0)
			for _, sd in ipairs({ -1, 1 }) do
				bx(m, cf, 0.06, 0.42, d.d, "f1f5f9", sd * (d.w / 2 - 0.03), 0.45, 0)
				bx(m, cf, d.w, 0.42, 0.06, "f1f5f9", 0, 0.45, sd * (d.d / 2 - 0.03))
				cy(m, cf, 0.01, 0.5, "64748b", 0, 0.87, sd * d.d / 4, "m")
			end
			bx(m, cf, d.w - 0.12, 0.01, d.d - 0.12, "bae6fd", 0, 0.45, 0, "e")
			bx(m, cf, 0.04, 0.4, d.d - 0.12, "e0f2fe", 0, 0.45, 0, "e")
			bx(m, cf, d.w, 0.025, 0.04, "94a3b8", 0, 0.87, 0, "m")
		end)
		for s, sd in ipairs({ -1, 1 }) do
			local g = G[s]
			fillRow(par, cf * CFrame.new(0, 0.46 * SC, sd * (d.d / 2 - 0.07) * SC) * CFrame.Angles(0, sd > 0 and 0 or PI, 0), g, d.w - 0.16, d.d / 2 - 0.1, fr(g), seed + s * 17)
			bx(par, cf, d.w - 0.06, 0.02, d.d / 2 - 0.05, "e0f2fe", 0, 0.86, sd * d.d / 4, "f")
			slotSign(par, cf, t, f, s, 0, 1.55, sd * d.d / 4, 0, 0.95, true, gname)
		end
	elseif f.k == "endcap" then
		local g = G[1]
		body(function(m)
			bx(m, cf, d.w, 0.5, d.d, "b91c1c", 0, 0, 0)
			bx(m, cf, d.w - 0.1, 0.42, d.d - 0.3, "dc2626", 0, 0.5, -0.15)
			bx(m, cf, d.w - 0.2, 0.42, d.d - 0.6, "ef4444", 0, 0.92, -0.3)
			bx(m, cf, d.w, 1.9, 0.05, "991b1b", 0, 0, -d.d / 2 + 0.025)
		end)
		for k, yz in ipairs({ { 0.5, d.d / 2 }, { 0.92, d.d / 2 - 0.3 }, { 1.34, d.d / 2 - 0.6 } }) do
			fillRow(par, cf * CFrame.new(0, yz[1] * SC, (yz[2] - 0.02) * SC), g, d.w - 0.12 - (k - 1) * 0.1, 0.26, fr(g), seed + k)
		end
		if promo then
			sg(par, cf, { "🔥 FLYER DEAL", "This week only" }, d.w - 0.04, 0.38, 0, 1.62, -d.d / 2 + 0.06, 0, "dc2626", "fef08a")
		else
			sg(par, cf, { "⭐ SPECIAL", "Great value" }, d.w - 0.04, 0.38, 0, 1.62, -d.d / 2 + 0.06, 0, "facc15", "7f1d1d")
		end
		slotSign(par, cf, t, f, 1, 0, 2.12, -d.d / 2 + 0.06, 0, 1.1, false, gname)
	elseif f.k == "produce" then
		body(function(m)
			bx(m, cf, d.w, 0.55, d.d, "78350f", 0, 0, 0)
			bx(m, cf, d.w + 0.04, 0.04, d.d + 0.04, "92400e", 0, 0.55, 0)
		end)
		for s, sd in ipairs({ -1, 1 }) do
			local g = G[s]
			local sc = cf * CFrame.new(0, 0.6 * SC, sd * d.d / 4 * SC) * CFrame.Angles(0, sd > 0 and 0 or PI, 0)
			for k, cx in ipairs({ -0.4, 0.4 }) do
				local cc = sc * CFrame.new(cx * SC, 0.05 * SC, 0.02 * SC) * CFrame.Angles(0.22, 0, 0)
				piece(par, "s_crate", function(m)
					bx(m, cc, 0.72, 0.02, 0.62, "a16207", 0, 0, 0)
					for _, yy in ipairs({ 0.02, 0.09 }) do
						bx(m, cc, 0.72, 0.05, 0.02, "b45309", 0, yy, 0.3)
						bx(m, cc, 0.72, 0.05, 0.02, "b45309", 0, yy, -0.3)
						bx(m, cc, 0.02, 0.05, 0.62, "b45309", 0.35, yy, 0)
						bx(m, cc, 0.02, 0.05, 0.62, "b45309", -0.35, yy, 0)
					end
				end, function(m, list)
					put(m, list, cc)
				end)
				fillRow(par, cc * CFrame.new(0, 0.02 * SC, 0.29 * SC), g, 0.68, 0.58, fr(g), seed + s * 17 + k * 3)
			end
			slotSign(par, cf, t, f, s, 0, 1.5, sd * d.d / 4, 0, 1.1, true, gname)
			cy(par, cf, 0.01, 0.7, "64748b", 0, 0.6, sd * d.d / 4, "m")
		end
	end
end

-- a piece that Shared/RoomLook.lua swaps for its Blender model once that is ready
local function swap(par, cf, name)
	local m = Instance.new("Model")
	m.Name = "Swap_" .. name
	m:SetAttribute("At", cf)
	m.Parent = par
	return m
end

-- shopping trolley (web cartParts, handle toward -z)
function L.Trolley(par, cf)
	par = swap(par, cf, "trolley")
	local M = "cbd5e1"
	for _, ab in ipairs({ { -0.2, -0.3 }, { 0.2, -0.3 }, { -0.2, 0.3 }, { 0.2, 0.3 } }) do
		bx(par, cf, 0.04, 0.1, 0.1, "111827", ab[1] + 0.02, 0, ab[2])
	end
	bx(par, cf, 0.03, 0.03, 0.72, M, -0.21, 0.1, 0, "m")
	bx(par, cf, 0.03, 0.03, 0.72, M, 0.21, 0.1, 0, "m")
	bx(par, cf, 0.42, 0.015, 0.6, "94a3b8", 0, 0.14, 0, "m")
	for _, a in ipairs({ -0.24, 0.24 }) do
		bx(par, cf, 0.025, 0.36, 0.025, M, a, 0.1, -0.36, "m")
	end
	bx(par, cf, 0.54, 0.015, 0.78, M, 0, 0.46, 0, "m")
	bx(par, cf, 0.54, 0.4, 0.015, M, 0, 0.46, 0.39, "m")
	bx(par, cf, 0.5, 0.4, 0.015, M, 0, 0.46, -0.39, "m")
	bx(par, cf, 0.015, 0.4, 0.78, M, 0.27, 0.46, 0, "m")
	bx(par, cf, 0.015, 0.4, 0.78, M, -0.27, 0.46, 0, "m")
	bx(par, cf, 0.6, 0.035, 0.035, "dc2626", 0, 0.93, -0.45)
	for _, a in ipairs({ -0.26, 0.26 }) do
		bx(par, cf, 0.02, 0.1, 0.06, M, a, 0.84, -0.43, "m")
	end
end

-- one checkout lane (web checkout): counter, green top, belt, scanner, card reader, screen, bagging area, numbered lane pole
function L.Checkout(room, cf, n)
	local par = swap(room, cf, "check")
	bx(par, cf, 0.6, 0.7, 1.6, "1e293b", 0, 0, 0)
	bx(par, cf, 0.62, 0.1, 1.62, "16a34a", 0, 0.7, 0)
	bx(par, cf, 0.64, 0.04, 1.64, "cbd5e1", 0, 0.8, 0, "m")
	bx(par, cf, 0.44, 0.025, 0.95, "1f2937", 0, 0.84, -0.3, "b")
	for _, zz in ipairs({ -0.78, 0.18 }) do
		bx(par, cf, 0.46, 0.06, 0.06, "94a3b8", 0.0, 0.84, zz, "m")
	end
	bx(par, cf, 0.04, 0.04, 0.3, "facc15", 0.14, 0.865, -0.45)
	bx(par, cf, 0.32, 0.012, 0.22, "7f1d1d", 0, 0.84, 0.3, "e")
	bx(par, cf, 0.32, 0.2, 0.05, "111827", 0, 0.84, 0.44)
	bx(par, cf, 0.26, 0.12, 0.01, "ef4444", 0, 0.88, 0.41, "e")
	cy(par, cf, 0.015, 0.22, "334155", 0.25, 0.84, 0.12)
	bx(par, cf, 0.09, 0.14, 0.045, "111827", 0.25, 1.04, 0.12, nil, CFrame.Angles(-0.4, 0, 0))
	bx(par, cf, 0.06, 0.05, 0.005, "22c55e", 0.25, 1.1, 0.15, "e", CFrame.Angles(-0.4, 0, 0))
	cy(par, cf, 0.02, 0.2, "334155", -0.2, 0.84, 0.25)
	bx(par, cf, 0.04, 0.22, 0.32, "111827", -0.2, 1.04, 0.25)
	bx(par, cf, 0.006, 0.18, 0.27, "38bdf8", -0.225, 1.06, 0.25, "e")
	bx(par, cf, 0.36, 0.1, 0.36, "0f172a", -0.12, 0.84, -0.15)
	bx(par, cf, 0.56, 0.03, 0.5, "94a3b8", 0, 0.7, 0.62, "m")
	for _, a in ipairs({ -0.16, 0.14 }) do
		bx(par, cf, 0.2, 0.24, 0.13, a < 0 and "f8fafc" or "16a34a", a, 0.73, 0.66)
	end
	par = room -- the numbered pole stays
	cy(par, cf, 0.025, 1.65, "94a3b8", 0.28, 0.82, 0.74, "m")
	bx(par, cf, 0.36, 0.36, 0.04, "14532d", 0.28, 2.47, 0.74)
	sg(par, cf, { tostring(n) }, 0.32, 0.32, 0.28, 2.82, 0.765, 0, "16a34a", "ffffff", true)
end

-- the whole room decor (web build) around the fixtures. o = {w, d, tier name, brand, city, add, nc (cashiers), promo, hi, zc}
function L.Room(m, origin, o)
	local cf = CFrame.new(origin)
	local w, d = o.w, o.d
	local hw, hd = w / 2, d / 2
	local hi = o.hi
	-- floor tiles (checker like web floorTex), pavement and kerb outside
	local fl = bx(m, cf, w, 0.2, d, "f5f5f4", 0, -0.2, 0)
	fl.CanCollide, fl.Material = true, Enum.Material.Marble
	local pv = bx(m, cf, w + 30, 0.2, 12, "9ca3af", 0, -0.26, hd + 6, "m")
	pv.Material, pv.CanCollide = Enum.Material.Concrete, true
	bx(m, cf, w + 30, 0.14, 0.3, "d6d3d1", 0, -0.06, hd + 11.8)
	-- walls: warm white, dark skirting, teal accent band
	local WC, SK, AC = "f5efe3", "475569", "0f766e"
	for _, wl in ipairs({ { w, 0.2, 0, -hd }, { 0.2, d, -hw, 0 }, { 0.2, d, hw, 0 } }) do
		bx(m, cf, wl[1], 3.6, wl[2], WC, wl[3], 0, wl[4]).CanCollide = true
	end
	bx(m, cf, w, 0.14, 0.24, SK, 0, 0, -hd)
	bx(m, cf, 0.24, 0.14, d, SK, -hw, 0, 0)
	bx(m, cf, 0.24, 0.14, d, SK, hw, 0, 0)
	bx(m, cf, w, 0.22, 0.23, AC, 0, 2.3, -hd)
	bx(m, cf, 0.23, 0.22, d, AC, -hw, 2.3, 0)
	bx(m, cf, 0.23, 0.22, d, AC, hw, 2.3, 0)
	-- section-coloured wall panels with stripes
	local function pnl(col, col2, x, z, ry, len)
		local pc = cf * CFrame.new(x * SC, 0, z * SC) * CFrame.Angles(0, ry, 0)
		bx(m, pc, len, 2.05, 0.03, col, 0, 0.14, 0)
		for i = 0, 2 do
			bx(m, pc, len, 0.06, 0.035, col2, 0, 0.4 + i * 0.12, 0)
		end
		bx(m, pc, len, 0.1, 0.04, "ffffff", 0, 2.15, 0, "e")
	end
	pnl("2e7d32", "9ccc65", -hw + 0.12, hd * 0.15 - 1, PI / 2, d * 0.55)
	pnl("1565c0", "64b5f6", -hw + 0.12, -hd * 0.6, PI / 2, d * 0.35)
	pnl("6a1b9a", "ce93d8", hw - 0.12, 0, -PI / 2, d * 0.8)
	pnl("ef6c00", "ffcc80", -hw / 2, -hd + 0.12, 0, w / 3 - 0.2)
	pnl("c62828", "ef9a9a", 0, -hd + 0.12, 0, w / 3 - 0.2)
	pnl("0277bd", "81d4fa", hw / 2, -hd + 0.12, 0, w / 3 - 0.2)
	-- floor runners and welcome mat
	for _, r in ipairs({ { -hw * 0.55, "c8e6c9" }, { 0, "fff3e0" }, { hw * 0.55, "e1f5fe" } }) do
		bx(m, cf, 2.2, 0.004, d - 8, r[2], r[1], 0.002, -2)
	end
	bx(m, cf, 3, 0.01, 1.6, "1b5e20", 0, 0.003, hd - 1, "b")
	-- potted plants in the corners and the flower stand by the door
	for _, xz in ipairs({ { -hw + 0.6, hd - 0.6 }, { hw - 0.6, hd - 0.6 }, { -hw + 0.6, -hd + 0.6 }, { hw - 0.6, -hd + 0.6 } }) do
		local pm = swap(m, cf * CFrame.new(xz[1] * SC, 0, xz[2] * SC), "plant")
		cy(pm, cf, 0.22, 0.45, "8d6e63", xz[1], 0, xz[2])
		for i = 0, 6 do
			sp(pm, cf, 0.24, i % 2 == 1 and "2e7d32" or "43a047", xz[1] + 0.14 * math.cos(i), 0.75 + 0.1 * (i % 3), xz[2] + 0.14 * math.sin(i))
		end
	end
	do
		local fc = cf * CFrame.new(-2.3 * SC, 0, (hd - 1.2) * SC)
		bx(m, fc, 1.2, 0.5, 0.5, "5d4037", 0, 0, 0, "w")
		local FL = { "ff4081", "ffeb3b", "ff7043", "ba68c8", "f44336" }
		for i = 0, 9 do
			local xx, zz = -0.45 + (i % 5) * 0.22, (i < 5 and -0.1 or 0.12)
			cy(m, fc, 0.08, 0.18, "37474f", xx, 0.5, zz)
			if hi then
				for k = 0, 3 do
					sp(m, fc, 0.06, FL[(i + k) % 5 + 1], xx + 0.05 * math.cos(k * 1.6), 0.78 + 0.04 * k, zz + 0.05 * math.sin(k * 1.6))
				end
			else
				sp(m, fc, 0.09, FL[i % 5 + 1], xx, 0.8, zz)
			end
		end
		sg(m, fc, { "💐 Fresh flowers" }, 1.1, 0.26, 0, 0.95, -0.3, 0, "d81b60", "ffffff", true)
	end
	-- front: low wall, big windows with mullions, door frame and brand sign
	local sw = (w - 3) / 2
	for _, s in ipairs({ -1, 1 }) do
		local cx = s * (1.5 + sw / 2)
		bx(m, cf, sw, 0.6, 0.2, WC, cx, 0, hd).CanCollide = true
		bx(m, cf, sw, 0.6, 0.2, WC, cx, 3, hd)
		bx(m, cf, sw, 2.4, 0.04, "bfdbfe", cx, 0.6, hd, "g").CanCollide = true
		bx(m, cf, sw, 0.05, 0.16, "64748b", cx, 0.58, hd, "m")
		local x = 1.5
		while x < hw + 0.01 do
			bx(m, cf, 0.08, 2.4, 0.14, "64748b", s * math.min(x, hw - 0.06), 0.6, hd, "m")
			x = x + 1.5
		end
	end
	bx(m, cf, 3, 0.6, 0.2, WC, 0, 3, hd)
	for _, s in ipairs({ -1, 1 }) do
		bx(m, cf, 0.12, 3, 0.2, "64748b", s * 1.5, 0, hd, "m")
	end
	bx(m, cf, 3.2, 0.14, 0.22, "475569", 0, 2.86, hd - 0.12, "m")
	bx(m, cf, 0.12, 0.05, 0.06, "ef4444", 0, 2.8, hd - 0.24, "e")
	bx(m, cf, 6.4, 1.3, 0.12, "14532d", 0, 3.4, hd + 0.16)
	sg(m, cf, { "🛒 " .. o.brand, o.tn:upper() }, 6, 1.1, 0, 4.05, hd + 0.23, 0, "166534", "fef08a")
	sg(m, cf, { o.brand .. " " .. o.tn:upper(), o.city .. " · thanks for shopping with us" }, 2.9, 0.5, 0, 3.3, hd - 0.11, PI, "166534", "ffffff")
	sg(m, cf, { "📹 CCTV in operation" }, 0.9, 0.24, -2.2, 2.1, hd - 0.11, PI, "facc15", "111827")
	-- sliding doors, shown parted open
	for _, s in ipairs({ -1, 1 }) do
		local dc = cf * CFrame.new(s * 1.85 * SC, 0, (hd - 0.08) * SC)
		bx(m, dc, 1.5, 0.06, 0.06, "94a3b8", 0, 0, 0, "m")
		bx(m, dc, 1.5, 0.06, 0.06, "94a3b8", 0, 2.6, 0, "m")
		bx(m, dc, 0.06, 2.66, 0.06, "94a3b8", -0.72, 0, 0, "m")
		bx(m, dc, 0.06, 2.66, 0.06, "94a3b8", 0.72, 0, 0, "m")
		bx(m, dc, 1.38, 2.54, 0.02, "e0f2fe", 0, 0.06, 0, "g")
		sg(m, dc, { "WELCOME" }, 0.5, 0.24, 0, 1.47, 0.02, 0, "16a34a", "ffffff")
		sg(m, dc, { s < 0 and "⇠ AUTO" or "AUTO ⇢" }, 0.5, 0.24, 0, 1.47, -0.02, PI, "16a34a", "ffffff")
	end
	-- ceiling, light troffers, security domes, wall cameras
	bx(m, cf, w, 0.05, d, "f1f5f9", 0, 3.6, 0)
	local z = -hd + 1.6
	local nl = 0
	while z < hd - 0.4 do
		local x = -hw + 1.8
		while x < hw - 1 do
			bx(m, cf, 2.5, 0.05, 0.34, "94a3b8", x, 3.53, z, "m")
			local p = bx(m, cf, 2.4, 0.02, 0.26, "ffffff", x, 3.515, z, "e")
			nl = nl + 1
			if hi and nl % 3 == 1 then
				local lt = Instance.new("PointLight")
				lt.Range, lt.Brightness, lt.Color, lt.Shadows = 6 * SC, 0.25, Color3.fromHex("fff7ed"), false
				lt.Parent = p
			end
			x = x + 3.4
		end
		z = z + 2.6
	end
	for _, xz in ipairs({ { -hw + 1, -hd + 1 }, { hw - 1, -hd + 1 }, { -hw + 1, hd - 1.2 }, { hw - 1, hd - 1.2 }, { 0, 0 } }) do
		cy(m, cf, 0.12, 0.04, "f1f5f9", xz[1], 3.55, xz[2])
		sp(m, cf, 0.16, "0f172a", xz[1], 3.5, xz[2])
	end
	for _, s in ipairs({ -1, 1 }) do
		local cc = cf * CFrame.new(s * (hw - 0.25) * SC, 2.95 * SC, (-hd + 0.25) * SC) * CFrame.Angles(0, s < 0 and PI * 0.75 or -PI * 0.75, 0)
		bx(m, cc, 0.06, 0.2, 0.06, "e5e7eb", 0, 0, -0.1)
		bx(m, cc, 0.12, 0.1, 0.28, "f8fafc", 0, 0.12, 0, nil, CFrame.Angles(0.3, 0, 0))
		bx(m, cc, 0.02, 0.02, 0.02, "ef4444", 0.04, 0.2, -0.05, "e")
	end
	-- checkouts: one lane per cashier, split around the 3 m walkway; yellow line
	local zc, lw = hd - 3, 1.6
	local per = math.max(1, math.floor((hw - 2.3) / lw))
	local shown = math.min(o.nc, per * 2)
	for i = 0, shown - 1 do
		local sd = i % 2 == 1 and 1 or -1
		local x = sd * (1.5 + lw / 2 + math.floor(i / 2) * lw)
		local lc = cf * CFrame.new(x * SC, 0, zc * SC)
		L.Checkout(m, lc, i + 1)
		local hb = bx(m, lc, 0.6, 0.9, 1.6, "1e293b", 0, 0, 0)
		hb.Transparency, hb.CanCollide = 1, true
	end
	if o.nc <= 0 then
		sg(m, cf, { "No cashiers", "Hire some on the PC" }, 2.4, 0.9, -3, 1.6, zc, 0, "7f1d1d", "ffffff", true)
	end
	bx(m, cf, w - 0.4, 0.01, 0.08, "fbbf24", 0, 0, hd - 4.2)
	-- trolley corral by the door
	local ncar = math.max(2, math.min(hi and 6 or 3, math.floor((hw - 3.4) / 0.28)))
	for k = 0, ncar - 1 do
		L.Trolley(m, cf * CFrame.new((2.4 + k * 0.26) * SC, 0, (hd - 0.75) * SC) * CFrame.Angles(0, PI / 2, 0))
	end
	local cr1 = 2.4 + ncar * 0.26 + 0.5
	for _, zz in ipairs({ hd - 1.15, hd - 0.35 }) do
		bx(m, cf, cr1 - 1.9, 0.04, 0.04, "94a3b8", (cr1 + 1.9) / 2, 0.85, zz, "m")
		for _, x in ipairs({ 1.95, cr1 }) do
			cy(m, cf, 0.025, 0.9, "64748b", x, 0, zz, "m")
		end
	end
	sg(m, cf, { "🛒 Trolleys" }, 0.7, 0.22, 1.95, 1.05, hd - 0.75, PI / 2, "1d4ed8", "ffffff", true)
	-- ATM
	do
		local ac = cf * CFrame.new((-hw + 0.45) * SC, 0, (hd - 1.35) * SC) * CFrame.Angles(0, PI / 2, 0)
		bx(m, ac, 0.6, 1.55, 0.5, "334155", 0, 0, 0).CanCollide = true
		bx(m, ac, 0.62, 0.2, 0.52, "1d4ed8", 0, 1.55, 0)
		sg(m, ac, { "🏧 ATM", "Cash 24/7" }, 0.56, 0.18, 0, 1.74, 0.27, 0, "1d4ed8", "ffffff")
		bx(m, ac, 0.38, 0.28, 0.02, "38bdf8", 0, 1.08, 0.26, "e", CFrame.Angles(-0.15, 0, 0))
		bx(m, ac, 0.3, 0.04, 0.18, "94a3b8", 0, 0.92, 0.3, "m")
		bx(m, ac, 0.12, 0.02, 0.02, "22c55e", 0.16, 1.0, 0.26, "e")
		bx(m, ac, 0.2, 0.03, 0.02, "111827", 0, 0.75, 0.26)
	end
	-- section banners on the walls
	local function ban(lines, col, x, z, ry, bw)
		sg(m, cf, lines, bw or 3, 0.7, x, 3.3, z, ry, col, "ffffff")
	end
	ban({ "🍎 PRODUCE", "Fresh fruit & veg" }, "15803d", -hw + 0.14, hd * 0.15, PI / 2)
	ban({ "🥛 DAIRY", "Milk · cheese · yoghurt" }, "1d4ed8", -hw + 0.14, -hd * 0.45, PI / 2)
	ban({ "🧴 HOUSEHOLD", "Cleaning · paper · soap" }, "7c3aed", hw - 0.14, -hd * 0.05, -PI / 2, 3.4)
	ban({ "🥖 BAKERY", "Baked every morning" }, "b45309", -hw / 2, -hd + 0.14, 0)
	ban({ "🧊 FROZEN", "Meat · burgers · ice" }, "0369a1", hw / 2, -hd + 0.14, 0)
	if o.add.deli then
		ban({ "🧀 DELI", "Cut to order" }, "be123c", 0, -hd + 0.14, 0, 2.4)
	end
	-- fresh counters on the back wall
	local bx3 = { -hw / 2, 0, hw / 2 }
	if o.add.bakery then
		local x0, z0 = bx3[1], -hd
		for _, a in ipairs({ -0.4, 0.4 }) do
			for _, b in ipairs({ 0.2, 0.68 }) do
				bx(m, cf, 0.04, 1.9, 0.04, "78350f", x0 - 1.05 + a, 0, z0 + b)
			end
		end
		for k, y in ipairs({ 0.35, 0.75, 1.15, 1.55 }) do
			local rc = cf * CFrame.new((x0 - 1.05) * SC, y * SC, (z0 + 0.44) * SC) * CFrame.Angles(0.25, 0, 0)
			bx(m, rc, 0.84, 0.03, 0.5, "a16207", 0, 0, 0, "w")
			for i = 0, 3 do
				if k % 2 == 0 then
					bx(m, rc, 0.5, 0.06, 0.06, "d97706", 0.25 - 0.25, 0.03 + (i % 2) * 0.06, -0.15 + i * 0.1)
				else
					bx(m, rc, 0.16, 0.08, 0.12, "b45309", -0.3 + i * 0.2, 0.03, 0)
				end
			end
		end
		bx(m, cf, 2.2, 0.9, 0.8, "d97706", x0 + 0.4, 0, z0 + 1.0).CanCollide = true
		bx(m, cf, 2.24, 0.04, 0.84, "78350f", x0 + 0.4, 0.9, z0 + 1.0)
		bx(m, cf, 2.1, 0.38, 0.5, "ffffff", x0 + 0.4, 0.94, z0 + 1.12, "g")
		bx(m, cf, 2.08, 0.02, 0.48, "fef3c7", x0 + 0.4, 0.95, z0 + 1.12, "e")
		for i = 0, 11 do
			sp(m, cf, 0.05, ({ "f472b6", "92400e", "fbbf24" })[i % 3 + 1], x0 - 0.55 + (i % 6) * 0.38, 1.02, z0 + 1.0 + math.floor(i / 6) * 0.22)
		end
		cy(m, cf, 0.15, 0.25, "a16207", x0 + 1.3, 0.94, z0 + 0.75)
	end
	if o.add.deli then
		local x0, z0 = bx3[2], -hd
		bx(m, cf, 3, 0.75, 0.85, "be123c", x0, 0, z0 + 1.05).CanCollide = true
		bx(m, cf, 2.9, 0.03, 0.75, "fef3c7", x0, 0.75, z0 + 1.05, "e")
		for i = 0, 6 do
			local xx = x0 - 1.25 + i * 0.42
			if i % 3 == 0 then
				cy(m, cf, 0.12, 0.1, "facc15", xx, 0.78, z0 + 1.05)
			elseif i % 3 == 1 then
				for k = 0, 2 do
					bx(m, cf, 0.06, 0.06, 0.3, k % 2 == 1 and "7f1d1d" or "9f1239", xx - 0.1 + k * 0.08, 0.78, z0 + 1.05)
				end
			else
				sp(m, cf, 0.1, "fda4af", xx, 0.86, z0 + 1.0)
			end
		end
		bx(m, cf, 2.95, 0.5, 0.02, "e0f2fe", x0, 0.75, z0 + 1.47, "g", CFrame.Angles(-0.35, 0, 0))
		bx(m, cf, 2.95, 0.02, 0.55, "e0f2fe", x0, 1.22, z0 + 1.0, "g")
		bx(m, cf, 2.6, 0.03, 0.22, "78350f", x0, 1.7, z0 + 0.22, "w")
		for i = 0, 5 do
			sp(m, cf, 0.08, i % 2 == 1 and "b45309" or "7f1d1d", x0 - 1.1 + i * 0.44, 1.55, z0 + 0.22)
		end
		cy(m, cf, 0.02, 1.2, "dc2626", x0 - 1.75, 0, z0 + 1.1)
		sg(m, cf, { "🎟 Take a number" }, 0.7, 0.22, x0 - 1.75, 1.41, z0 + 1.2, 0, "be123c", "ffffff")
	end
	if o.add.freezer then
		local x0, z0 = bx3[3], -hd
		for _, s in ipairs({ -1, 1 }) do
			local xc = x0 + s * 0.75
			bx(m, cf, 1.4, 0.8, 0.9, "f8fafc", xc, 0, z0 + 0.9).CanCollide = true
			bx(m, cf, 1.42, 0.08, 0.92, "0284c7", xc, 0.6, z0 + 0.9)
			bx(m, cf, 1.3, 0.01, 0.8, "bae6fd", xc, 0.8, z0 + 0.9, "e")
			for i = 0, 9 do
				local xx, zz = xc - 0.5 + (i % 5) * 0.25, z0 + 0.72 + math.floor(i / 5) * 0.36
				if s < 0 then
					cy(m, cf, 0.07, 0.12, ({ "f9a8d4", "92400e", "fef3c7" })[i % 3 + 1], xx, 0.81, zz)
				else
					bx(m, cf, 0.22, 0.04, 0.3, ({ "dc2626", "1d4ed8" })[i % 2 + 1], xx, 0.81, zz)
				end
			end
			bx(m, cf, 1.36, 0.025, 0.86, "e0f2fe", xc, 0.98, z0 + 0.9, "f")
			bx(m, cf, 1.4, 0.18, 0.04, "cbd5e1", xc, 0.8, z0 + 1.33, "m")
		end
	end
	-- office PC in the back-right corner
	do
		local px, pz = hw - 1.2, -hd + 2.2
		bx(m, cf, 1.4, 0.05, 0.8, "6b4a33", px, 0.72, pz, "w")
		for _, a in ipairs({ -0.65, 0.65 }) do
			bx(m, cf, 0.05, 0.72, 0.75, "57534e", px + a, 0, pz)
		end
		bx(m, cf, 0.72, 0.44, 0.04, "111827", px, 0.83, pz + 0.06)
		bx(m, cf, 0.05, 0.12, 0.05, "111827", px, 0.72, pz + 0.02)
		sg(m, cf, { "🖥 STORE PC", "Manage" }, 0.66, 0.38, px, 1.24, pz + 0.085, 0, "0b1220", "38bdf8")
		bx(m, cf, 0.42, 0.02, 0.14, "334155", px, 0.77, pz + 0.3)
		cy(m, cf, 0.03, 0.42, "111827", px + 0.2, 0, pz + 0.85)
		bx(m, cf, 0.45, 0.08, 0.45, "1e293b", px + 0.2, 0.42, pz + 0.85)
		bx(m, cf, 0.45, 0.5, 0.06, "1e293b", px + 0.2, 0.5, pz + 1.07)
		sg(m, cf, { "🔒 STAFF ONLY · OFFICE" }, 1.5, 0.28, hw - 0.14, 2.19, pz, -PI / 2, "334155", "ffffff")
	end
	-- bunting and hanging promo signs
	if hi then
		for _, bz in ipairs({ -hd * 0.55, -hd * 0.05, hd * 0.35 }) do
			bx(m, cf, w - 1, 0.012, 0.012, "334155", 0, 3.45, bz)
			local x, n = -hw + 1, 0
			while x < hw - 0.8 do
				bx(m, cf, 0.14, 0.14, 0.01, VIV[n % #VIV + 1], x, 3.33, bz, nil, CFrame.Angles(0, 0, PI / 4))
				x, n = x + 0.32, n + 1
			end
		end
	end
	for _, h in ipairs({ { -hw * 0.5, -hd * 0.3, "🍓 FRESH DAILY", "e53935" }, { hw * 0.5, -hd * 0.3, "💰 LOW PRICES", "fb8c00" }, { 0, hd * 0.05, "😊 WELCOME!", "43a047" } }) do
		cy(m, cf, 0.006, 0.3, "64748b", h[1], 3.3, h[2], "m")
		sg(m, cf, { h[3] }, 1.3, 0.4, h[1], 3.3, h[2], 0, h[4], "ffffff", true)
	end
	if o.promo then
		for _, s in ipairs({ -1, 1 }) do
			local x = s * (1.5 + sw / 2)
			sg(m, cf, { "🔥 FLYER DEALS", "Up to 30% off this week" }, math.min(2, sw - 0.4), 1.1, x, 2.3, hd - 0.05, PI, "dc2626", "fef08a")
			sg(m, cf, { "🔥 FLYER DEALS", "Up to 30% off" }, math.min(2, sw - 0.4), 1.1, x, 2.3, hd + 0.05, 0, "dc2626", "fef08a")
		end
		sg(m, cf, { "SALE", "Flyer prices inside" }, 2.2, 0.7, hw - 0.14, 1.95, hd * 0.35, -PI / 2, "dc2626", "fef08a")
	end
	-- wet floor sign in an open spot near the middle-left
	do
		local wc = cf * CFrame.new(-hw * 0.45 * SC, 0, 0) * CFrame.Angles(0, 0.6, 0)
		bx(m, wc, 0.32, 0.62, 0.015, "facc15", 0, 0, 0.08, nil, CFrame.Angles(-0.13, 0, 0))
		bx(m, wc, 0.32, 0.62, 0.015, "facc15", 0, 0, -0.08, nil, CFrame.Angles(0.13, 0, 0))
		sg(m, wc, { "⚠ CAUTION", "WET FLOOR" }, 0.26, 0.36, 0, 0.5, 0.1, 0, "facc15", "111827")
	end
end

-- hanging aisle signs over shelves, fridges and freezers, numbered left to right (web AC2 colours)
function L.AisleSigns(par, origin, lay, at, gname)
	local AC2 = { "1d4ed8", "0f766e", "7c3aed", "b45309", "be123c", "0369a1" }
	local list = {}
	for _, f in ipairs(lay) do
		if type(f) == "table" and (f.k == "shelf" or f.k == "fridge" or f.k == "freezer") and tonumber(f.x) and tonumber(f.z) then
			table.insert(list, f)
		end
	end
	table.sort(list, function(a, b)
		if a.x ~= b.x then
			return a.x < b.x
		end
		return a.z < b.z
	end)
	for i, f in ipairs(list) do
		local cf = at(origin, f.x, 0, f.z, f.r)
		local names = {}
		for _, g in ipairs(f.g or {}) do
			if g then
				table.insert(names, gname(g))
			end
		end
		for _, a in ipairs({ -0.55, 0.55 }) do
			cy(par, cf, 0.008, 0.1, "64748b", a, 3.5, 0, "m")
		end
		sg(par, cf, { "AISLE " .. i, #names > 0 and table.concat(names, " · ") or "Empty" }, 1.3, 0.4, 0, 3.5, 0, 0, AC2[(i - 1) % #AC2 + 1], "ffffff", true)
	end
end

return L

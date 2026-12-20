-- Rack layout drawn from stock in the walk-in Logistics Center (web lcLayout index.html 15478 + buildRacks parts/logistics.js 407).
-- Client-only, lazily required. Layout: products fill the bays in list order (web L.ord = LC.Order: the auto-sorter files raw, parts,
-- finished), each bay holds LCBAY t (200 t, +25% per High-bay racking tier), a product that needs several bays takes the next free
-- ones; Roblox has no pins (web lcPin), so nothing is pinned. Drawing: every filled bay gets 1-3 shelf levels (fill f x 3), two pallet
-- positions a level (the second only when that level is at least half full), wrapped cartons / bulk bags / 4 drums / crates by kind
-- (web kindOf, tintOf), and a label over the first bay of each product. The hall grows with the level like the web (W.rows =
-- min(MAXR 130, lv), 26 rows a block, blocks side by side): R.Hall draws the bigger floor, roof, walls and the rack frames of rows B+
-- around the exported level-1 room (whose back / side walls R.HideOld hides); past 130 rows the back wall carries the annex sign.
-- Parts are pooled and reused between redraws, redrawn only when the layout changes, and none are drawn in low graphics
-- (BaseView.Low: s.set.gfx low or Roblox graphics quality 1-3).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local R = {}
R.SC = 3.5 -- 1 web unit = 3.5 studs (Interior / RoomLife)
R.BW, R.BAYS, R.ROWP, R.RACKD, R.RACKH, R.LVH = 2.6, 10, 4.8, 1.3, 4.5, 1.45
R.ROWS = 1 -- rows in the exported hall (web lv 1 scene)

local function tpu(g)
	local ok, v = pcall(function()
		return require(Shared:WaitForChild("Fleet")).Tpu(g)
	end)
	return ok and tonumber(v) or 1
end
local function gn(g)
	return string.lower(g .. " " .. tostring(Data.Goods[g] and Data.Goods[g].name or ""))
end
local function any(n, words)
	for _, w in ipairs(words) do
		if string.find(n, w, 1, true) then
			return true
		end
	end
	return false
end

-- web lcLayout: bays = {g, row, bay, f}, items = {g, q, t, row, bay}
function R.Layout(L, ord, tpuF)
	tpuF = tpuF or tpu
	local items, bays = {}, {}
	if type(L) ~= "table" or type(L.inv) ~= "table" then
		return { items = items, bays = bays }
	end
	local tot = math.max(0, math.floor(tonumber(L.lv) or 0)) * R.BAYS
	local BY = 200 * (1 + 0.25 * ((type(L.upg) == "table" and tonumber(L.upg.rack)) or 0))
	local s = 0
	for _, g in ipairs(ord) do
		local q = tonumber(L.inv[g]) or 0
		if q > 0 then
			local t = q * tpuF(g)
			local need = math.max(1, math.ceil(t / BY - 1e-9))
			local a = {}
			while #a < need and s < tot do
				table.insert(a, s)
				s += 1
			end
			for i, sl in ipairs(a) do
				table.insert(bays, { g = g, row = sl // R.BAYS, bay = sl % R.BAYS, f = math.min(1, (t - (i - 1) * BY) / BY) })
			end
			if #a > 0 then
				table.insert(items, { g = g, q = q, t = t, row = a[1] // R.BAYS, bay = a[1] % R.BAYS })
			end
		end
	end
	return { items = items, bays = bays }
end

-- web kindOf
function R.Kind(g, tpuF)
	local n, w = gn(g), (tpuF or tpu)(g)
	if any(n, { "oil", "fuel", "chem", "gas", "petro", "water", "wine", "beer", "milk", "juice", "ethanol", "thc", "paint", "acid", "lubric" }) then
		return "drum"
	end
	if (Data.Goods[g] and Data.Goods[g].tier) == "raw" and w < 2 then
		return "bag"
	end
	if w >= 2 or any(n, { "steel", "iron", "copper", "alum", "metal", "ore", "machin", "engine", "car", "aero", "arm", "weapon", "tank", "part" }) then
		return "crate"
	end
	return "carton"
end
-- web tintOf
function R.Tint(g)
	local n = gn(g)
	if any(n, { "coal", "carbon", "oil", "crude" }) then
		return "3f3f46"
	elseif any(n, { "fuel", "petrol" }) then
		return "dc2626"
	elseif any(n, { "chem", "acid" }) then
		return "f59e0b"
	elseif any(n, { "water", "milk" }) then
		return "2563eb"
	elseif any(n, { "sand", "wheat", "corn", "grain", "rice", "flour" }) then
		return "f5f0e1"
	elseif any(n, { "ore", "iron" }) then
		return "d6c7b0"
	end
	local h = 0
	for i = 1, #g do
		h = (h * 31 + string.byte(g, i)) % 4294967296
	end
	return ({ "f8fafc", "e7e5e4", "16a34a", "2563eb", "0f766e" })[h % 5 + 1]
end

-- boxes for the drawn bays (web units): {shape, w, h, d, col, x, yBottom, z, transparency}
-- web: rows A-Z run down the middle block, AA-AZ start a block on the right, BA-BZ on the left, ... (blkX, rowX, bayX, rowZ)
R.MAXR, R.RPB, R.WH, R.DOCK = 130, 26, 10, 24
R.BPITCH = R.BAYS * R.BW + 5
function R.BlkX(b)
	return b == 0 and 0 or (b % 2 == 1 and 1 or -1) * math.ceil(b / 2) * R.BPITCH
end
local function bayX(b, r)
	return R.BlkX((r or 0) // R.RPB) - R.BAYS * R.BW / 2 + R.BW / 2 + b * R.BW
end
local function rowZ(r)
	return -((r % R.RPB) * R.ROWP) - R.ROWP / 2
end
R.BayX, R.RowZ = bayX, rowZ
-- rows drawn in the hall for a center level (web W.rows = min(MAXR, lv))
function R.Rows(lv)
	return math.clamp(math.floor(tonumber(lv) or 1), 1, R.MAXR)
end
-- web hall size: HW = BAYS*BW/2 + 4.5 + max |blkX| over the blocks, back wall zBack = -(min(rows, RPB) * ROWP) - 2
function R.HallSize(lv)
	local rows = R.Rows(lv)
	local nb = math.max(1, math.ceil(rows / R.RPB))
	local m = 0
	for b = 0, nb - 1 do
		m = math.max(m, math.abs(R.BlkX(b)))
	end
	return R.BAYS * R.BW / 2 + 4.5 + m, -(math.min(rows, R.RPB) * R.ROWP) - 2, rows, nb
end
-- the hall grown past the exported level-1 room (web units): {w, h, d, col, x, yBottom, z, solid}. The exported room covers
-- x = +-HW1, z = zBack1 .. DOCK; this adds the floor, roof, side / back / front walls of the bigger hall and a steel frame
-- (uprights and three beam levels, web buildRacks rack frames) for every row the exported room doesn't have (row B on, and row A of
-- the side blocks). Pure, so the test checks it.
function R.Hall(lv)
	local out = {}
	local HW1, z01 = R.HallSize(1)
	local HW, z0, rows = R.HallSize(lv)
	if rows <= 1 then
		return out
	end
	local z1 = R.DOCK
	local function box(w, h, d, col, x, y, z, solid)
		table.insert(out, { w, h, d, col, x, y, z, solid })
	end
	-- floor and roof over the new area: the deeper strip behind the old back wall, and the side strips for wider halls
	if z0 < z01 then
		box(HW * 2, 0.1, z01 - z0, "9ca3af", 0, -0.1, (z0 + z01) / 2, true)
		box(HW * 2, 0.3, z01 - z0, "374151", 0, R.WH, (z0 + z01) / 2, true)
	end
	if HW > HW1 then
		for _, sg in ipairs({ -1, 1 }) do
			local w, x = HW - HW1, sg * (HW1 + HW) / 2
			box(w, 0.1, z1 - z01, "9ca3af", x, -0.1, (z01 + z1) / 2, true)
			box(w, 0.3, z1 - z01, "374151", x, R.WH, (z01 + z1) / 2, true)
			box(w, R.WH, 0.3, "e5e7eb", x, 0, z1 + 0.15, true) -- entrance wall carried to the new corner
		end
	end
	-- walls: sides over the full length, the back wall
	for _, sg in ipairs({ -1, 1 }) do
		box(0.3, R.WH, z1 - z0, "e5e7eb", sg * (HW + 0.15), 0, (z0 + z1) / 2, true)
	end
	box(HW * 2 + 0.6, R.WH, 0.3, "e5e7eb", 0, 0, z0 - 0.15, true)
	-- rack frames for every new row: 11 uprights (front and back in one post), 3 beam levels
	for r = 1, rows - 1 do
		local z = rowZ(r)
		for b = 0, R.BAYS do
			box(0.12, R.RACKH, R.RACKD, "1d4ed8", bayX(0, r) - R.BW / 2 + b * R.BW, 0, z, false)
		end
		for l = 0, 2 do
			box(R.BAYS * R.BW, 0.12, R.RACKD, "f97316", bayX(0, r) - R.BW / 2 + R.BAYS * R.BW / 2, 0.08 + l * R.LVH, z, false)
		end
	end
	return out
end
-- the exported room's parts that the bigger hall replaces (studs, relative to the room origin): its back wall and plinth when the
-- hall is deeper, its side walls and plinths when it is wider
function R.HideOld(rel, size, lv)
	local HW1, z01 = R.HallSize(1)
	local HW, z0 = R.HallSize(lv)
	local SC = R.SC
	if z0 < z01 and size.X > HW1 * SC and size.Z < 2 and math.abs(rel.Z - z01 * SC) < 2 then
		return true
	end
	if HW > HW1 and size.Z > 60 and size.X < 2 and math.abs(math.abs(rel.X) - HW1 * SC) < 2 then
		return true
	end
	return false
end
function R.Boxes(lay, tpuF, rows)
	local out = {}
	rows = rows or R.ROWS
	for _, B in ipairs(lay.bays) do
		if B.row < rows then
			local kd, lv = R.Kind(B.g, tpuF), math.max(1, math.ceil(B.f * 3 - 1e-9))
			local x, z, tint = bayX(B.bay, B.row), rowZ(B.row), R.Tint(B.g)
			for l = 0, lv - 1 do
				local y = 0.2 + l * R.LVH
				local part = l == lv - 1 and math.max(0.34, B.f * 3 - (lv - 1)) or 1
				for _, dx in ipairs({ -0.62, 0.62 }) do
					if not (dx > 0 and part < 0.5) then
						local px = x + dx
						table.insert(out, { "b", 1.2, 0.144, 1.0, "a16207", px, y, z, 0 })
						local y1 = y + 0.144
						if kd == "carton" then
							local h = 0.5 + 0.6 * math.min(1, part)
							table.insert(out, { "b", 1.1, h, 0.95, "c8a165", px, y1, z, 0 })
						elseif kd == "bag" then
							table.insert(out, { "b", 1.05, 0.95, 0.92, tint, px, y1, z, 0 })
						elseif kd == "crate" then
							table.insert(out, { "b", 1.12, 0.85, 0.95, "92400e", px, y1, z, 0 })
						else
							for _, o in ipairs({ { -0.25, -0.25 }, { 0.25, -0.25 }, { -0.25, 0.25 }, { 0.25, 0.25 } }) do
								table.insert(out, { "c", 0.5, 0.88, 0.5, tint, px + o[1], y1, z + o[2], 0 })
							end
						end
					end
				end
			end
		end
	end
	return out
end

-- pooled drawing ------------------------------------------------------------------------------------------------------------
local pool, labels, folder, sig = {}, {}, nil, nil
local hall, hallSig = {}, nil
-- web lcRowName: A..Z, AA..AZ, BA..
function R.RowName(r)
	local function nm(i)
		return i < 26 and string.char(65 + i) or (nm(i // 26 - 1) .. string.char(65 + i % 26))
	end
	return nm(r)
end
local function getPart(i)
	local p = pool[i]
	if not p then
		p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Material = Enum.Material.SmoothPlastic
		pool[i] = p
	end
	return p
end
local function getLabel(i)
	local e = labels[i]
	if not e then
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
		p.Color = Color3.fromHex("f8fafc")
		p.Material = Enum.Material.SmoothPlastic
		local g = Instance.new("SurfaceGui")
		g.Face = Enum.NormalId.Front
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 40
		g.Parent = p
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(1, 1)
		t.TextScaled = true
		t.Font = Enum.Font.GothamBold
		t.TextColor3 = Color3.fromHex("0f172a")
		t.Parent = g
		e = { p = p, t = t }
		labels[i] = e
	end
	return e
end
local function hide()
	for _, p in ipairs(pool) do
		p.Parent = nil
	end
	for _, e in ipairs(labels) do
		e.p.Parent = nil
	end
end
local function qty(q)
	return q >= 1000 and ("%.1fk"):format(q / 1000) or tostring(math.floor(q + 0.5))
end

-- called on every state render; redraws only when the layout (or the room) changes
function R.Sync(s, model, origin, ci)
	if not model or not model.Parent then
		if sig ~= nil then
			sig = nil
			hide()
		end
		if hallSig then
			hallSig = nil
			for _, p in ipairs(hall) do
				p:Destroy()
			end
			hall = {}
		end
		return
	end
	local low = false
	pcall(function()
		low = require(Shared:WaitForChild("BaseView")).Low(s)
	end)
	local LC = require(Shared:WaitForChild("LogiCenter"))
	local L = LC.Get(s, ci)
	if low or not L then
		if sig ~= "off" then
			hide()
			sig = "off"
		end
		return
	end
	local lay = R.Layout(L, LC.Order(s, ci))
	local parts = {}
	for _, it in ipairs(lay.items) do
		table.insert(parts, it.g .. "=" .. math.floor(it.q))
	end
	local ns = tostring(model) .. "|" .. tostring(L.lv) .. "|" .. tostring((L.upg or {}).rack) .. "|" .. table.concat(parts, ",")
	if ns == sig and folder and folder.Parent then
		return
	end
	sig = ns
	if not (folder and folder.Parent) then
		-- kept outside the room model: Interior destroys the model on exit, which would lock the pooled parts
		folder = Instance.new("Folder")
		folder.Name = "LcRacks"
		folder.Parent = workspace
	end
	hide()
	local SC, base = R.SC, CFrame.new(origin)
	local rows = R.Rows(L.lv)
	-- the hall grows with the level (web W.rows / HW / zBack): hide the exported walls it replaces, draw the bigger hall once per level
	if hallSig ~= tostring(model) .. "|" .. rows then
		hallSig = tostring(model) .. "|" .. rows
		for _, p in ipairs(hall) do
			p:Destroy()
		end
		hall = {}
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") and R.HideOld(d.Position - origin, d.Size, L.lv) then
				d.Transparency, d.CanCollide, d.CanQuery = 1, false, false
			end
		end
		for _, b in ipairs(R.Hall(L.lv)) do
			local p = Instance.new("Part")
			p.Anchored, p.CanTouch, p.CastShadow = true, false, false
			p.CanCollide, p.CanQuery = b[8], b[8]
			p.Material = b[8] and Enum.Material.Concrete or Enum.Material.Metal
			p.Size = Vector3.new(b[1] * SC, b[2] * SC, b[3] * SC)
			p.CFrame = base * CFrame.new(b[5] * SC, (b[6] + b[2] / 2) * SC, b[7] * SC)
			p.Color = Color3.fromHex(b[4])
			p.Parent = folder
			table.insert(hall, p)
		end
	end
	for i, b in ipairs(R.Boxes(lay, nil, rows)) do
		local p = getPart(i)
		p.Shape = b[1] == "c" and Enum.PartType.Cylinder or Enum.PartType.Block
		p.Color = Color3.fromHex(b[5])
		p.Transparency = b[9]
		local cf = base * CFrame.new(b[6] * SC, (b[7] + b[3] / 2) * SC, b[8] * SC)
		if b[1] == "c" then
			p.Size = Vector3.new(b[3] * SC, b[2] * SC, b[4] * SC) -- cylinder axis is X: stand it up
			p.CFrame = cf * CFrame.Angles(0, 0, math.pi / 2)
		else
			p.Size = Vector3.new(b[2] * SC, b[3] * SC, b[4] * SC)
			p.CFrame = cf
		end
		p.Parent = folder
	end
	local n = 0
	for _, it in ipairs(lay.items) do
		if it.row < rows then
			n += 1
			local e = getLabel(n)
			e.p.Size = Vector3.new((R.BW - 0.2) * SC, 0.62 * SC, 0.05 * SC)
			e.p.CFrame = base * CFrame.new(bayX(it.bay, it.row) * SC, (R.RACKH - 0.35) * SC, (rowZ(it.row) + R.RACKD / 2 + 0.08) * SC)
			e.p.Color = Color3.fromHex("f8fafc")
			e.t.TextColor3 = Color3.fromHex("0f172a")
			e.t.Text = ("%s\n%s · %d t"):format(Data.Goods[it.g] and Data.Goods[it.g].name or it.g, qty(it.q), math.floor(it.t + 0.5))
			e.p.Parent = folder
		end
	end
	if (tonumber(L.lv) or 1) > R.MAXR then
		-- web: past MAXR rows the rest is in the annex (sign on the back wall)
		n += 1
		local e = getLabel(n)
		local _, z0 = R.HallSize(L.lv)
		e.p.Size = Vector3.new(8 * SC, 1.3 * SC, 0.05 * SC)
		e.p.CFrame = base * CFrame.new(0, 6.5 * SC, (z0 + 0.3) * SC)
		e.t.Text = "Rows " .. R.RowName(R.MAXR) .. "+ in the annex\nSee the computer for every location"
		e.p.Color = Color3.fromHex("7c2d12")
		e.t.TextColor3 = Color3.new(1, 1, 1)
		e.p.Parent = folder
	end
end

return R

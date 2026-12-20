-- The seven military base buildings for the 3D compound (web build.mbase B{} and pad layout, index.html ~3177-3230;
-- mbaModel 15744 decides what is shown; MBACFG 15687-15695 names the buildings).
-- Pure and view only: no Roblox globals, never writes the save. BaseView.lua turns the part tuples into Parts.
-- PR 2 of 4 (roblox-plan/military-units.md). Part tuples are the same as BV.Layout, in web metres, relative to the
-- compound centre: { w, h, d, x, y (bottom), z, colour, solid, kind, rot }. kind: nil box, "cyl" upright cylinder (w =
-- diameter), "xcyl" cylinder lying along x (w = length, h = d = diameter), "ball", "neon"; rot = { rx, ry, rz } radians.
-- Content rules: plain olive / grey / concrete paint, no insignia; the Silo is a CLOSED HATCH only (never a missile);
-- the Radar and the Lab are simple box / dish shapes.
local BM = {}

BM.KEYS = { "air", "bar", "sil", "rad", "pat", "dep", "lab" } -- web build order: the airfield first, then the pad grid
BM.NAME = { bar = "Barracks", air = "Airfield & Hangar", sil = "Missile Silo", rad = "Radar", pat = "Patriot Site", dep = "Depot", lab = "Research Lab" }
BM.LVMAX = 10
-- web GR: the six pads either side of the access road, as fractions of the half-width H
BM.GR = { { -0.6, -0.4 }, { 0.6, -0.4 }, { -0.6, 0.15 }, { 0.6, 0.15 }, { -0.6, 0.65 }, { 0.6, 0.65 } }

-- web build.mbase colours (plain only)
local C = {
	fe = "9aa3ad", con = "a8a29e", ol = "4d5d3a", dk = "2f3640", wh = "e5e7eb", sc = "f59e0b", tar = "3f4247", sand = "c8b27a",
	pav = "7d8086", rf = "55606b", camo = "56683f", win = "5d7a96", door = "3b3f45", lamp = "fff6d6", beac = "ff3b30",
	olv = "5a6b45", grey = "6b7280", tank = "7c8a6a", navy = "1e3a5f", dish = "f0f1f3", arm = "9ca3af",
}
BM.COL = C

-- web scale per level: q.scale.setScalar(1 + .04 * lv)
function BM.Scale(lv)
	return 1 + 0.04 * lv
end

-- What the view shows for one saved building b = { lv, to } at time now (web mbaModel bl[k] = { lv, up }).
-- A build whose finish time has passed counts as done at lv + 1 (the same as Office.BaseTick), so the view swaps from
-- scaffolding to the finished model as soon as the timer runs out, without waiting for the server.
function BM.Eff(b, now)
	if type(b) ~= "table" then
		return 0, false, 0
	end
	local lv = math.floor(tonumber(b.lv) or 0)
	if lv ~= lv then
		lv = 0
	end
	lv = math.clamp(lv, 0, BM.LVMAX)
	local to = tonumber(b.to)
	if to and to == to then
		if now >= to then
			return math.min(BM.LVMAX, lv + 1), false, 0
		end
		return lv, true, to - now
	end
	return lv, false, 0
end

-- ---------- the seven models (local metres, unscaled; web B.bar .. B.lab) ----------
local function maker()
	local P = {}
	local function bx(w, h, d, x, y, z, c, solid, kind, rot)
		table.insert(P, { w, h, d, x, y, z, c, solid == true, kind, rot })
	end
	return P, bx
end

-- web bldg(x,z,w,d,h,wall,roof): walls, roof slab, windows per floor (both sides; front only in low), door, canopy, lamp, vents
local function bldg(bx, low, x, z, w, d, h, wall, roof)
	roof = roof or C.rf
	bx(w, h, d, x, 0, z, wall, true)
	bx(w + 0.6, 0.5, d + 0.6, x, h, z, roof)
	local nf, n = math.max(1, math.floor(h / 3.4 + 0.5)), math.max(1, math.floor(w / 3.6))
	for f = 0, nf - 1 do
		for j = 0, n - 1 do
			local wx = x - w / 2 + (j + 0.5) * w / n
			if not (f == 0 and math.abs(wx - x) < 1.8) then
				for _, s in ipairs(low and { 1 } or { 1, -1 }) do
					bx(1.4, 1.1, 0.15, wx, f * 3.4 + 1.1, z + s * (d / 2 + 0.05), C.win)
				end
			end
		end
	end
	bx(1.8, 2.3, 0.15, x, 0, z + d / 2 + 0.06, C.door)
	bx(2.8, 0.2, 1.3, x, 2.5, z + d / 2 + 0.65, roof)
	bx(0.4, 0.4, 0.3, x, 2.75, z + d / 2 + 0.2, C.lamp, false, "neon")
	if not low then
		bx(1.8, 0.9, 1.3, x - w / 4, h + 0.5, z, C.fe)
		bx(0.6, 1.3, 0.6, x + w / 4, h + 0.5, z - d / 5, C.fe)
		bx(0.5, 0.3, 0.5, x + w / 4, h + 1.8, z - d / 5, C.dk)
	end
end
-- web quon: a half-round hut (a cylinder half sunk into the ground), end walls and a door
local function quon(bx, x, z, r, len, c)
	bx(len, 2 * r, 2 * r, x, -r, z, c, true, "xcyl")
	for _, s in ipairs({ -1, 1 }) do
		bx(0.2, r * 0.95, 2 * r * 0.9, x + s * len / 2, 0, z, C.con)
	end
	bx(0.25, r * 0.7, r, x + len / 2 + 0.05, 0, z, C.door)
end
-- web veh: a plain truck (body, cab, cargo box, 4 wheels); ry 0 or pi/2 only (then x/z swap)
local function veh(bx, x, z, side, t)
	local c = t and C.olv or C.ol
	local function q(w, h, d, a, y, b, col)
		if side then
			bx(d, h, w, x + b, y, z - a, col)
		else
			bx(w, h, d, x + a, y, z + b, col)
		end
	end
	q(2.2, 1.1, 5.2, 0, 0.5, 0, c)
	q(2.1, 1.1, 1.6, 0, 1.6, 1.6, c)
	q(2.2, 1.5, 3.2, 0, 1.6, -0.8, t and C.camo or C.dk)
	for _, w in ipairs({ { -1.1, -1.6 }, { 1.1, -1.6 }, { -1.1, 1.6 }, { 1.1, 1.6 } }) do
		q(0.3, 0.9, 0.9, w[1], 0, w[2], C.dk)
	end
end
-- sandbag arc (web sbag: 8 bags x 2 layers; one layer of 6, or 4 in low, like BV.Layout)
local function sbag(bx, low, x, z, r, a0, a1)
	local k = low and 3 or 5
	for i = 0, k do
		local a = a0 + (a1 - a0) * i / k
		bx(1.6, 0.9, 0.55, x + math.sin(a) * r, 0, z + math.cos(a) * r, C.sand, true, nil, { 0, a, 0 })
	end
end

local B = {}
function B.bar(bx, low)
	for _, z in ipairs({ -7, 0, 7 }) do
		bldg(bx, low, 0, z, 24, 4.6, 4.5, C.ol, C.dk)
	end
	bx(26, 0.2, 2, 0, 0, 10.5, C.pav)
	if not low then
		for _, x in ipairs({ -10, 10 }) do
			bx(2, 1.2, 1, x, 0, 11.5, C.dk)
		end
	end
end
function B.air(bx, low)
	bx(74, 0.25, 10, 0, 0, 0, C.tar)
	for i = -30, 30, 10 do
		bx(4, 0.06, 0.6, i, 0.25, 0, C.wh)
	end
	for _, s in ipairs({ -1, 1 }) do
		for j = -3, 3 do
			bx(0.25, 0.06, 3, s * 34, 0.25, j * 1.2, C.wh)
		end
	end
	if not low then
		for i = -36, 36, 8 do
			for _, s in ipairs({ -1, 1 }) do
				bx(0.35, 0.35, 0.35, i, 0.25, s * 5.2, C.lamp, false, "neon")
			end
		end
	end
	bx(24, 0.22, 16, 10, 0, 13, C.pav)
	quon(bx, 10, 15, 7, 18, C.fe)
	bx(0.2, 6, 0.2, -14, 0, -8, C.fe) -- windsock pole
	if not low then
		bx(0.8, 0.6, 2.2, -14, 5, -7, C.sc, false, nil, { 0.3, 0, 0 })
	end
	-- control tower
	bx(4, 7, 4, -8, 0, 13, C.con, true)
	bx(5, 2.4, 5, -8, 7, 13, C.win)
	bx(5.6, 0.4, 5.6, -8, 9.4, 13, C.rf)
	bx(0.2, 3, 0.2, -8, 9.8, 13, C.fe)
	bx(0.4, 0.4, 0.4, -8, 12.8, 13, C.beac, false, "neon")
end
-- a closed hatch on a concrete pad: no missile is ever modelled
function B.sil(bx, low)
	bx(16, 0.6, 16, 0, 0, 0, C.con, true)
	bx(8, 0.8, 8, 0, 0.6, 0, C.dk, true, "cyl")
	bx(6.4, 0.2, 6.4, 0, 1.4, 0, C.grey, false, "cyl")
	for _, s in ipairs({ -1, 1 }) do
		bx(16, 0.05, 0.8, 0, 0.6, s * 7.4, C.sc)
	end
	if not low then
		bx(1.4, 3, 1.4, 5.6, 0, 5.6, C.ol, true)
		for _, q in ipairs({ { -6, -6 }, { -6, 6 }, { 6, -6 } }) do
			bx(0.5, 2.2, 0.5, q[1], 0.6, q[2], C.fe, false, "cyl")
		end
		for i = -8, 8, 4 do
			for _, q in ipairs({ { i, -9 }, { i, 9 }, { -9, i }, { 9, i } }) do
				bx(0.15, 2, 0.15, q[1], 0, q[2], C.fe)
			end
		end
	end
end
-- a small hut, a mast and a tilted dish; the dish and its feed arm turn around the mast (web dyn "spin": BaseView spins
-- the parts listed by BM.Spin, full graphics only)
function B.rad(bx, low)
	bldg(bx, low, 0, 0, 6, 5, 4, C.wh, C.rf)
	bx(1.2, 7, 1.2, 0, 4, 0, C.fe, false, "cyl")
	bx(9, 0.4, 9, 0, 11.3, 0, C.dish, false, "cyl", { 0.47, 0, 0 })
	bx(0.2, 0.2, 3.4, 0, 12.2, 1.8, C.arm, false, nil, { 0.47, 0, 0 })
	bx(0.4, 0.4, 0.4, 0, 10.6, 0, C.beac, false, "neon")
end
function B.pat(bx, low)
	for _, x in ipairs({ -5, 5 }) do
		bx(4, 1.4, 7, x, 0, 0, C.ol, true)
		bx(3, 3, 5, x, 1.9, 0, C.ol, false, nil, { -0.6, 0, 0 })
		for _, c in ipairs({ -0.8, 0.8 }) do
			bx(0.9, 0.05, 0.9, x + c, 5.4, 1.6, C.dk)
		end
	end
	if not low then
		bx(3, 2.4, 3, 0, 0, -7, C.dk, true)
		bx(2.4, 0.4, 2.4, 0, 2.4, -7, C.camo)
		bx(2.4, 1.4, 3, -7, 0, -7, C.olv, true)
		sbag(bx, low, 0, 0, 9.5, -2.4, 2.4)
		for _, q in ipairs({ { -9, -8 }, { 9, -8 }, { -9, 8 }, { 9, 8 } }) do
			bx(0.2, 4, 0.2, q[1], 0, q[2], C.fe)
		end
		bx(19, 0.12, 17, 0, 4, 0, C.camo, false, nil, { 0, 0, 0.04 })
	end
end
function B.dep(bx, low)
	local P = { { -6, -4 }, { 0, -4 }, { 6, -4 }, { -6, 4 }, { 0, 4 }, { 6, 4 } }
	for i = 1, low and 3 or 6 do
		local x, z = P[i][1], P[i][2]
		bx(4.8, 5, 4.8, x, 0, z, z < 0 and C.wh or C.tank, true, "cyl")
		if not low then
			bx(4.9, 0.4, 4.9, x, 3.6, z, C.sc, false, "cyl")
			bx(4.2, 0.6, 4.2, x, 5, z, C.fe, false, "cyl")
		end
	end
	if not low then
		bx(16, 0.3, 0.3, 0, 3, 0, C.fe)
		for _, x in ipairs({ -8, 8 }) do
			bx(0.3, 3, 0.3, x, 0, 0, C.fe)
		end
		bx(18, 0.2, 6, 0, 0, 10, C.pav)
		veh(bx, -4, 10, true, false)
		veh(bx, 4, 10, true, false)
	end
end
-- a plain white block with a round dome
function B.lab(bx, low)
	bldg(bx, low, 0, 0, 16, 10, 6, C.wh, C.navy)
	bx(6, 2, 6, 4, 6.4, 0, C.wh, false, "cyl")
	bx(6, 6, 6, 4, 5.4, 0, C.wh, false, "ball")
	if not low then
		bx(0.15, 5, 0.15, -5, 6.5, -3, C.fe)
		bx(0.4, 0.4, 0.4, -5, 11.5, -3, C.beac, false, "neon")
	end
end

-- part tuples of the radar dish and feed arm (owner "rad", colour dish/arm): BaseView turns them around the mast
function BM.Spin(p, owner)
	return owner == "rad" and (p[7] == C.dish or p[7] == C.arm)
end
local cache = {}
-- One building's parts in local metres (unscaled). Cached per key and graphics level; callers must not edit them.
function BM.Model(k, low)
	local key = k .. (low and "L" or "F")
	if not cache[key] then
		local P, bx = maker()
		B[k](bx, low)
		cache[key] = P
	end
	return cache[key]
end

-- axis-aligned bounds of a part tuple (rotated parts get a generous box: their largest side in every direction)
function BM.PartBox(p)
	local w, h, d = p[1], p[2], p[3]
	local y0, y1 = p[5], p[5] + h
	if p[10] then
		local m = math.max(w, h, d)
		w, d = m, m
		local cy = p[5] + h / 2
		y0, y1 = cy - m / 2, cy + m / 2
	end
	return p[4] - w / 2, p[4] + w / 2, y0, y1, p[6] - d / 2, p[6] + d / 2
end
-- local bounds of a building: { x0, x1, z0, z1, top }
local bcache = {}
function BM.Bounds(k, low)
	local key = k .. (low and "L" or "F")
	if not bcache[key] then
		local b = { math.huge, -math.huge, math.huge, -math.huge, 0 }
		for _, p in ipairs(BM.Model(k, low)) do
			local x0, x1, _, y1, z0, z1 = BM.PartBox(p)
			b[1], b[2], b[3], b[4], b[5] = math.min(b[1], x0), math.max(b[2], x1), math.min(b[3], z0), math.max(b[4], z1), math.max(b[5], y1)
		end
		bcache[key] = b
	end
	return bcache[key]
end
-- web scaffold while level 0 is being built: an 18 x 14 slab (±9, ±7 plus pole width)
local SCAF = { -9.2, 9.2, -7.2, 7.2, 8.15 }
-- the upgrade scaffold tower beside a finished building (web bx(3,10,3,xx+10,0,zz+8,sc)), unscaled
local TOWER = { 10, 8, 3, 10 }

-- footprint rectangles of a pad in compound metres: { x0, x1, z0, z1 }. The airfield gets two (the runway strip and the
-- hangar / tower block) because a single box would cover the whole back of the compound.
local AIRR = { { -37.2, 37.2, -8.3, 5.4 }, { -10.9, 22.2, 5, 22.2 } }
local function rects(pd, low)
	local out = {}
	local s = pd.s
	local list
	if pd.lv == 0 then
		list = { SCAF }
		s = 1
	elseif pd.k == "air" then
		list = AIRR
	else
		list = { BM.Bounds(pd.k, low) }
	end
	for _, r in ipairs(list) do
		table.insert(out, { pd.x + r[1] * s, pd.x + r[2] * s, pd.z + r[3] * s, pd.z + r[4] * s })
	end
	if pd.up and pd.lv > 0 then
		local hw = TOWER[3] / 2
		table.insert(out, { pd.x + TOWER[1] - hw, pd.x + TOWER[1] + hw, pd.z + TOWER[2] - hw, pd.z + TOWER[2] + hw })
	end
	return out
end
BM.Rects = rects
local function hit(a, b)
	return a[1] < b[2] and b[1] < a[2] and a[3] < b[4] and b[3] < a[4]
end
BM.Hit = hit

-- Where each shown building stands (web pad layout): the airfield on the back strip (0, -H + 14), the rest fill the 2 x 3
-- grid GR in web order, skipping buildings that are not shown. Returns a list of
-- { k, x, z, s, lv, up, left } in compound metres. One change from the web: on small land a level-6+ airfield hangar
-- would overlap the first right-hand pad, so that pad moves outward (still inside the fence) until they no longer touch.
function BM.Pads(m, H, now, low)
	local out, i = {}, 0
	local b = type(m) == "table" and type(m.b) == "table" and m.b or {}
	local air
	for _, k in ipairs(BM.KEYS) do
		local lv, up, left = BM.Eff(b[k], now)
		if lv > 0 or up then
			local x, z = 0, -H + 14
			if k ~= "air" then
				i += 1
				local g = BM.GR[(i - 1) % 6 + 1]
				x, z = g[1] * H, g[2] * H
			end
			local pd = { k = k, x = x, z = z, s = BM.Scale(lv), lv = lv, up = up, left = left }
			if k == "air" then
				air = rects(pd, low)
			elseif air then
				local sg = x < 0 and -1 or 1
				for _ = 1, 40 do
					local mine, clash = rects(pd, low), false
					for _, r in ipairs(mine) do
						for _, a in ipairs(air) do
							clash = clash or hit(r, a)
						end
					end
					local outer = sg > 0 and mine[1][2] or -mine[1][1]
					for _, r in ipairs(mine) do
						outer = math.max(outer, sg > 0 and r[2] or -r[1])
					end
					if not clash or outer + 1 > H - 1.5 then
						break
					end
					pd.x += sg
				end
			end
			table.insert(out, pd)
		end
	end
	return out
end

-- All building parts in compound metres, plus one timer label per build in progress: { k, x, y, z }, and the
-- building key of every part (owner[i] for P[i]; used by the tests).
function BM.Layout(m, H, now, low)
	local P, L, owner, ck = {}, {}, {}, nil
	local function put(w, h, d, x, y, z, c, solid, kind, rot)
		table.insert(P, { w, h, d, x, y, z, c, solid == true, kind, rot })
		owner[#P] = ck
	end
	for _, pd in ipairs(BM.Pads(m, H, now, low)) do
		ck = pd.k
		local xx, zz = pd.x, pd.z
		if pd.lv > 0 then
			local s = pd.s
			for _, p in ipairs(BM.Model(pd.k, low)) do
				put(p[1] * s, p[2] * s, p[3] * s, xx + p[4] * s, p[5] * s, zz + p[6] * s, p[7], p[8], p[9], p[10])
			end
			if pd.up then -- upgrade under way: the web's orange scaffold tower beside the building (kept in low graphics too)
				put(3, 10, 3, xx + TOWER[1], 0, zz + TOWER[2], C.sc)
				table.insert(L, { pd.k, xx + TOWER[1], 11.5, zz + TOWER[2] })
			end
		else -- level 0 under construction: a slab and an orange scaffold outline (web)
			put(18, 0.4, 14, xx, 0, zz, C.con, true)
			for _, q in ipairs({ { -9, -7 }, { 9, -7 }, { -9, 7 }, { 9, 7 } }) do
				put(0.3, 8, 0.3, xx + q[1], 0, zz + q[2], C.sc)
			end
			for _, y in ipairs(low and { 8 } or { 4, 8 }) do
				put(18, 0.25, 0.25, xx, y, zz - 7, C.sc)
				put(18, 0.25, 0.25, xx, y, zz + 7, C.sc)
				put(0.25, 0.25, 14, xx - 9, y, zz, C.sc)
				put(0.25, 0.25, 14, xx + 9, y, zz, C.sc)
			end
			table.insert(L, { pd.k, xx, 9.5, zz })
		end
	end
	return P, L, owner
end

-- Rebuild key: land size, graphics trim and, per building, the shown level and whether a build is in progress.
-- Money, plots, the finish time itself and everything else in the save are left out on purpose.
function BM.Sig(m, now, low)
	if type(m) ~= "table" then
		return ""
	end
	local b = type(m.b) == "table" and m.b or {}
	local t = { tostring(m.sz), low and "L" or "F" }
	for _, k in ipairs(BM.KEYS) do
		local lv, up = BM.Eff(b[k], now)
		table.insert(t, k .. lv .. (up and "+" or ""))
	end
	return table.concat(t, "|")
end

BM.CLOCKMAX = 99 * 3600 -- the countdown never shows more than 99 hours (a junk or far-off finish time)
-- "1:05:09" / "4:07" style countdown
function BM.Clock(sec)
	sec = tonumber(sec) or 0
	if sec ~= sec then
		sec = 0
	end
	sec = math.floor(math.clamp(sec, 0, BM.CLOCKMAX))
	local h, mi, se = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
	if h > 0 then
		return ("%d:%02d:%02d"):format(h, mi, se)
	end
	return ("%d:%02d"):format(mi, se)
end
-- the label over a building under construction (now: server time, BaseView.Now)
function BM.Timer(k, b, now)
	local lv, up, left = BM.Eff(b, now)
	if not up then
		return ("✅ %s · Lv %d"):format(BM.NAME[k] or k, lv)
	end
	if lv >= BM.LVMAX then -- already at the top level: no "→ Lv 11"
		return ("🏗 %s · Lv %d\n%s left"):format(BM.NAME[k] or k, lv, BM.Clock(left))
	end
	return ("🏗 %s → Lv %d\n%s left"):format(BM.NAME[k] or k, lv + 1, BM.Clock(left))
end

return BM

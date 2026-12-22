-- Stub tests for the Blender goods and fixtures of the walk-in supermarket (Shared/SmLook.lua, tools/blender/build_store.py).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_smlook.luau -a "$(cat roblox/src/shared/SmLook.lua)"
local src = ...
assert(type(src) == "string", "pass SmLook.lua source")
local pass, fail = 0, 0
local function check(n, c, e)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (e ~= nil and (" :: " .. tostring(e)) or ""))
	end
end
-- just enough of the engine: parts are tables with a parent, frames and vectors only have to exist
local any = {}
any.__index = function()
	return setmetatable({}, any)
end
any.__call = any.__index
any.__mul = any.__index
any.__add = any.__index
any.__unm = any.__index
local free = setmetatable({}, any)
local function new(class)
	local kids, props = {}, { ClassName = class, Size = free }
	local o = {}
	return setmetatable(o, {
		__index = function(_, k)
			if k == "GetChildren" then
				return function()
					return table.clone(kids)
				end
			elseif k == "ClearAllChildren" then
				return function()
					for _, c in ipairs(table.clone(kids)) do
						c.Parent = nil
					end
				end
			elseif k == "SetAttribute" then
				return function() end
			elseif k == "Clone" then
				return function()
					local c = new(class)
					c.Name = props.Name
					return c
				end
			elseif k == "_kids" then
				return kids
			end
			return props[k]
		end,
		__newindex = function(_, k, v)
			if k == "Parent" then
				if props.Parent then
					table.remove(props.Parent._kids, table.find(props.Parent._kids, o))
				end
				if v then
					table.insert(v._kids, o)
				end
			end
			props[k] = v
		end,
	})
end
local env = setmetatable({ Enum = free, Color3 = free, CFrame = free, Vector3 = free, Vector2 = free, UDim2 = free, UDim = free, Instance = { new = new } }, { __index = getfenv(1) })
local f = assert(loadstring(src, "=SmLook"))
setfenv(f, env)
local L = f()

-- the meshes
local total, goods = 0, 0
local function box(unit)
	local lo, hi, nt = { 9, 9, 9 }, { -9, -9, -9 }, 0
	for _, p in ipairs(require("../src/shared/BaseUnits/Mesh_" .. unit)) do
		nt += p.nt
		for i = 1, 3 do
			lo[i], hi[i] = math.min(lo[i], p.lo[i]), math.max(hi[i], p.hi[i])
		end
	end
	total += nt
	return lo, hi, nt
end
for g in pairs(L.GC) do
	goods += 1
	local lo, hi, nt = box("s_" .. g)
	local w, deep = L.BLOCK[g] or 0.36, L.DEEP[g] or 0.37
	check(g .. " is as wide as its block", hi[1] - lo[1] <= w + 0.02 and hi[1] - lo[1] > w * 0.8, hi[1] - lo[1])
	check(g .. " stays behind the shelf edge", hi[3] <= 0.02 and lo[3] >= -deep - 0.025, lo[3] .. " " .. hi[3])
	check(g .. " fits between two shelves", lo[2] > -0.01 and hi[2] < 0.36, hi[2])
	check(g .. " is light", nt < 1500, nt)
end
check("all 35 goods have a model", goods == 35, goods)
for k, d in pairs({ shelf = { 0.9, 3, 2.05 }, fridge = { 0.9, 2.4, 2.3 }, freezer = { 1.1, 2, 0.95 }, endcap = { 0.9, 1, 1.95 }, produce = { 1.6, 1.6, 0.6 }, crate = { 0.72, 0.62, 0.14 } }) do
	local lo, hi = box("s_" .. k)
	check(k .. " fits its place", hi[1] <= d[1] / 2 + 0.05 and -lo[1] <= d[1] / 2 + 0.05 and hi[3] <= d[2] / 2 + 0.03 and -lo[3] <= d[2] / 2 + 0.03 and hi[2] <= d[3] and lo[2] > -0.01, table.concat(hi, " "))
end
check("a store with every good under 32,000 triangles", total < 32000, total)

-- blocks in a row
local all = function()
	return 0
end
local none = function()
	return 1
end
check("a full shelf row", #L.Blocks("canned", 2.86, 0.38, 1, all) == 8)
check("a low row keeps one", #L.Blocks("canned", 2.86, 0.38, 0.1, none) == 1)
check("a chest side is two rows deep", #L.Blocks("beef", 0.94, 0.9, 1, all) == 4)
check("a crate holds 2 x 2", #L.Blocks("fruit", 0.68, 0.58, 1, all) == 4)
for g in pairs(L.GC) do
	for _, r in ipairs({ { 2.86, 0.38 }, { 2.24, 0.36 }, { 0.94, 0.9 }, { 0.78, 0.26 }, { 0.68, 0.26 }, { 0.58, 0.26 }, { 0.68, 0.58 } }) do
		for _, b in ipairs(L.Blocks(g, r[1], r[2], 1, all)) do
			local w = (L.BLOCK[g] or 0.36) * b[3]
			check(g .. " stays in its row", math.abs(b[1]) + w / 2 <= r[1] / 2 + 0.03 and b[3] > 0.8, r[1] .. " " .. b[3])
		end
	end
end

-- simple first, then the mesh; later goods ask for their own
local FX = { shelf = { w = 0.9, d = 3 }, fridge = { w = 0.9, d = 2.4 }, freezer = { w = 1.1, d = 2 }, endcap = { w = 0.9, d = 1 }, produce = { w = 1.6, d = 1.6 } }
local function draw(par, k, g, fr)
	L.Fixture(par, free, { k = k, i = 1, g = g }, FX[k], {}, function(x)
		return x and fr or 0
	end, function(x)
		return x
	end, false)
end
local function kits(par, unit)
	local n, parts, mesh = 0, 0, 0
	for _, m in ipairs(par._kids) do
		if m.Name == "Kit_" .. unit then
			n += 1
			for _, p in ipairs(m._kids) do
				parts += 1
				mesh += p.Name == "Mesh" and 1 or 0
			end
		end
	end
	return n, parts, mesh
end
local function tpl()
	local p = new("MeshPart")
	p.Name = "Mesh"
	return { { part = p, mid = free } }
end
local store = new("Folder")
store.Parent = new("Model")
draw(store, "shelf", { "canned", false }, 1)
draw(store, "produce", { "fruit", "veg" }, 1)
draw(store, "endcap", { "snacks" }, 0)
local n, parts, mesh = kits(store, "s_canned")
check("four simple rows of cans", n == 4 and parts > 8 and mesh == 0, n .. " " .. parts)
check("nothing on an empty end-cap", kits(store, "s_snacks") == 0)
local asked = {}
L.Kit(function(u)
	table.insert(asked, u)
end)
check("asks for what is on show, fixtures first", table.concat(asked, " ") == "s_shelf s_endcap s_produce s_crate s_canned s_fruit s_veg", table.concat(asked, " "))
for _, u in ipairs(asked) do
	L.Ready(u, tpl())
end
n, parts, mesh = kits(store, "s_canned")
check("cans are meshes now", n == 4 and parts == mesh and mesh == 32, mesh)
n, parts, mesh = kits(store, "s_shelf")
check("so is the shelf", n == 1 and mesh == 1 and parts == 1)
n, parts, mesh = kits(store, "s_crate")
check("and the four crates", n == 4 and mesh == 4 and parts == 4)
asked = {}
draw(store, "fridge", { "milk", "milk" }, 0.5)
draw(store, "shelf", { "canned", "canned" }, 1)
check("later goods are asked for once", table.concat(asked, " ") == "s_fridge s_milk", table.concat(asked, " "))
n, parts, mesh = kits(store, "s_canned")
check("known goods are drawn as meshes at once", n == 12 and mesh == 96 and parts == 96, mesh)
store:ClearAllChildren()
L.Ready("s_milk", tpl())
check("a piece that is gone stays gone", #store._kids == 0)
L.Kit(nil)
draw(store, "shelf", { "canned", false }, 1)
n, parts, mesh = kits(store, "s_canned")
check("simple again after leaving", mesh == 0 and parts > 8)
print(("test_smlook: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

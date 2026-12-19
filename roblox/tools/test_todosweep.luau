-- Stub checks for the 2026-12-19 TODO sweep: Civil.CityMult uses web dmgMult (Security head on the damage level),
-- Online Set cash adds a recipient history row, Commons ignores non-dev Scythe fields, PAuction fallback pages,
-- the Mars handler has no dev bypass for marsciv (web mbShipWhy).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_todosweep.luau -a "$(cat roblox/src/shared/Civil.lua)" "$(cat roblox/src/shared/Online.lua)" "$(cat roblox/src/shared/Commons.lua)" "$(head -c 120000 roblox/src/server/Main.server.lua | tail -c 119000)"
local civ, onl, com, main = ...
local pass, fail = 0, 0
local function ok(c, n) if c then pass += 1 else fail += 1 print("FAIL " .. n) end end
-- web dmgMult numbers: level .5, out .8 (any), sec level 2 -> sc = max(.1, 1 - .6) = .4
local function dmg(l, out, p) local sc = math.max(0.1, 1 - 0.3 * p) return math.max(0.05, 1 - out * l * sc) end
ok(math.abs(dmg(0.5, 0.8, 2) - 0.84) < 1e-9, "dmgMult sec 2")
ok(math.abs(dmg(0.5, 0.8, 4) - 0.96) < 1e-9, "dmgMult sec 4 floor .1")
ok(civ:find("m %*= C%.DmgMult%(s, ci%)") ~= nil, "CityMult uses DmgMult")
ok(civ:find("SecK") == nil, "CityMult no SecK")
ok(onl:find('note = "Set cash"', 1, true) ~= nil, "Set cash hist row")
ok(com:find("e.pk, e.pt, e.sy = nil, nil, nil", 1, true) ~= nil, "non-dev Scythe ignored")
ok(main:find("lo = { key = pg[#pg].key, sortKey = pg[#pg].sortKey }", 1, true) ~= nil, "PAuction fallback pages")
ok(main:find('Research.Has(s, "marsciv") or', 1, true) == nil, "no marsciv dev bypass")
print(("todosweep: %d passed, %d failed"):format(pass, fail))

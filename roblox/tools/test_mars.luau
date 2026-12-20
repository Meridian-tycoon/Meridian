-- Stub tests for Shared/Mars.lua: solar dust (web MBDUST/mbDust/mbDustAvg 15341-15347), demolish refund (mbDemolish 15289, mbSpent 15248)
-- and AI Mars governments (MBAICFG, MBAI, mbAiTop, mbAiObs, mbAiTick 16024-16037).
-- Mars.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (GameData and Diplomacy stubbed).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_mars.luau -a "$(cat roblox/src/shared/Mars.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Mars.lua source as an argument (see header)")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end

local H = 3600
local NOW = 1e9
local CS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T" }
local Dip = { COUNTRIES = CS }
function Dip.S(s)
	s.dip = s.dip or {}
	s.dip.gdp = s.dip.gdp or {}
	for i, c in ipairs(CS) do
		s.dip.gdp[c] = s.dip.gdp[c] or (100 - i) -- A richest
	end
	return s.dip
end
local Stubs = { GameData = { Cities = {} }, Diplomacy = Dip }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local realTime = os.time
local env = setmetatable({ script = { Parent = Shared }, os = setmetatable({ time = function()
	return NOW
end }, { __index = os }) }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Mars")
assert(f, err)
setfenv(f, env)
local M = f()
local _ = realTime

check("API exists", type(M.Dust) == "function" and type(M.DustAvg) == "function" and type(M.AiTick) == "function" and type(M.AiObs) == "function" and type(M.Spent) == "function")
if type(M.Dust) == "function" then
	-- dust
	local s = { cash = 0, mb = { crew = { at = 0 }, b = { { k = "solar", lv = 1, at = NOW - 10 * H } } } }
	check("no rover: fully dusty after 5 sols", M.Dust(s, s.mb.b[1], NOW) == 1)
	check("old building with no build time stays clean", M.Dust(s, { k = "solar", lv = 1 }, NOW) == 0)
	check("half way: 50% dust", math.abs(M.Dust(s, { k = "solar", at = NOW - 2.5 * H }, NOW) - 0.5) < 1e-9)
	check("fully dusty array gives 75% power", M.Eco(s).pw == 3, M.Eco(s).pw)
	table.insert(s.mb.b, { k = "rover", lv = 1 })
	check("rover garage: dust under 20%", M.Dust(s, s.mb.b[1], NOW) <= 0.2)
	check("rover garage: dust cycles each sol", math.abs(M.Dust(s, { k = "solar", at = NOW - 10.5 * H }, NOW) - 0.1) < 1e-9)
	check("avg over solar only", M.DustAvg(s, NOW) == M.Dust(s, s.mb.b[1], NOW))
	-- build stamps time
	local b = { cash = 1e13, pol = { r = 0, c = "C" }, mb = { crew = { at = 0 }, b = {} } }
	local ok = M.Act(b, "build", "solar", nil, true, true)
	check("build stamps the build time", ok and b.mb.b[1].at == NOW)
	-- demolish refund = 50% of mbSpent
	local d = { cash = 0, mb = { crew = { at = 0 }, b = { { k = "hab", lv = 3 } } } }
	local spent = 2e11 + 2e11 * 3 + 2e11 * 9
	check("Spent matches web mbSpent", M.Spent({ k = "hab", lv = 3 }) == spent)
	ok = M.Act(d, "demo", "hab", nil, true, true)
	check("demolish refunds 50% of spent incl. upgrades", ok and d.cash == spent / 2 and #d.mb.b == 0, d.cash)
	local again = M.Act(d, "demo", "hab", nil, true, true)
	check("second demolish of nothing gives nothing", not again and d.cash == spent / 2)
	local ok2, why = M.Act(d, "demo", "ics", nil, true, true)
	check("Command Station can't be demolished", not ok2 and why == "The Command Station can't be demolished", why)
	local ng = { cash = 0, mb = { crew = { at = 0 }, b = { { k = "hab", lv = 1 } } } }
	check("non-government can't demolish", not M.Act(ng, "demo", "hab", nil, true, false) and ng.cash == 0)
	-- wave 11: by index (web mbUpgrade/mbDemolish(id)) and the life-support warning before a demolish
	local w = { cash = 1e15, mb = { crew = { at = 0 }, b = { { k = "hab", lv = 1 }, { k = "oxy", lv = 1 }, { k = "food", lv = 1 }, { k = "ice", lv = 1 }, { k = "hab", lv = 2 } } } }
	local okU = M.Act(w, "up", 1, nil, true, true)
	check("upgrade by index picks that building", okU and w.mb.b[1].lv == 2 and w.mb.b[5].lv == 2)
	check("bad index refused", not M.Act(w, "up", 99, nil, true, true) and not M.Act(w, "demo", 0.5, nil, true, true))
	local c0 = w.cash
	local okD, msg = M.Act(w, "demo", 2, nil, true, true)
	check("demolish that leaves air short warns first", not okD and #w.mb.b == 5 and w.cash == c0 and string.find(msg, "air would run short", 1, true) ~= nil, msg)
	check("warning names habitability and colonists", string.find(msg, "Habitability drops to 0%", 1, true) ~= nil and string.find(msg, "colonists lose their homes", 1, true) ~= nil, msg)
	okD = M.Act(w, "demo", 2, nil, true, true)
	check("second tap demolishes", okD and #w.mb.b == 4 and w.mb.b[2].k == "food" and w.cash == c0 + M.Spent({ k = "oxy", lv = 1 }) / 2)
	-- wave 12: index@at checked on the server
	local v = { cash = 1e15, mb = { crew = { at = 0 }, b = { { k = "solar", lv = 1, at = 111 }, { k = "solar", lv = 1, at = 222 }, { k = "ics", lv = 3, at = 5 } } } }
	check("index@at: wrong time refused", not M.Act(v, "up", "2@111", nil, true, true) and v.mb.b[2].lv == 1)
	check("index@at: right time upgrades that one", M.Act(v, "up", "2@222", nil, true, true) and v.mb.b[2].lv == 2 and v.mb.b[1].lv == 1)
	check("old building without at matches 0", M.Act({ cash = 1e15, mb = { crew = { at = 0 }, b = { { k = "solar", lv = 1 } } } }, "up", "1@0", nil, true, true))
	check("Command Station row refused", not M.Act(v, "demo", "3@5", nil, true, true) and not M.Act(v, "up", 3, nil, true, true) and #v.mb.b == 3)
	check("no warning when nothing runs short", M.DemoWarn({ mb = { crew = { at = 0 }, b = { { k = "solar", lv = 1 } } } }, { k = "solar", lv = 1 }) == nil)
	-- AI governments
	local a = { cash = 0, pol = { r = 0, c = "A" } }
	local log = {}
	M.AiTick(a, NOW, log)
	check("first AI base lands at once, never your own country", #a.mbai.g == 1 and a.mbai.g[1].c == "B" and #log == 1, a.mbai.g[1] and a.mbai.g[1].c)
	M.AiTick(a, NOW + H, log)
	check("not before 2 game days", #a.mbai.g == 1)
	M.AiTick(a, NOW + 2 * H, log)
	check("one more after 2 game days, next richest", #a.mbai.g == 2 and a.mbai.g[2].c == "C")
	for i = 3, 10 do
		M.AiTick(a, NOW + 2 * H * i, log)
	end
	check("capped at 4", #a.mbai.g == 4 and #log == 4)
	check("only top quarter of countries", a.mbai.g[4].c == "E")
	check("no cash from AI", a.cash == 0)
	local obs = M.AiObs(a, NOW + 1000 * H)
	check("AI base starts with 3 buildings", M.AiObs(a, NOW)[1].n == 3)
	check("growth capped at 40", obs[1].n == 40 and obs[1].cnt.hab >= 1 and obs[1].cnt.lander >= 1)
	check("grows one per 2 days", M.AiObs(a, NOW + 4 * H)[1].n == 5)
	local bad = { mbai = { g = { { c = "Nowhere", at = 0 }, "junk", { c = "B", at = 0 }, { c = "C" }, { c = "D" }, { c = "E" }, { c = "F" } }, t = -5 } }
	M.AiS(bad)
	check("bad saves are cleaned and capped", #bad.mbai.g == 4 and bad.mbai.g[1].c == "B" and bad.mbai.t == 0)
	local none = {}
	check("AiObs on an old save makes nothing", #M.AiObs(none) == 0 and none.mbai == nil)
	local t = { cash = 0 }
	local tl = {}
	M.Tick(t, tl)
	check("Tick runs the AI even without a Mars base", t.mbai and #t.mbai.g == 1 and #tl == 1)
end


-- globe spots (web mbSpot / mbBuild lng,lat; Roblox AutoSpot for old saves)
do
	check("spot pole", M.Spot(0, 81, {}, {}) ~= "")
	check("spot near mine", M.Spot(0, 0, { { lng = 1, lat = 1 } }, {}) == "Too close to another building")
	check("spot near other", M.Spot(0, 0, {}, { { lng = 0.5, lat = 0 } }) == "Too close to another player's building")
	check("spot free", M.Spot(0, 0, { { lng = 3, lat = 0 } }, {}) == "")
	check("spot lng shrinks with lat (cos)", M.Spot(0, 60, { { lng = 3, lat = 60 } }, {}) ~= "")
	local s = { name = "Zed", cash = 1e13, pol = { r = 1, c = "A" }, mb = { crew = { at = 0 }, b = { { k = "hab", lv = 1 }, { k = "solar", lv = 1 } } } }
	check("old save gets spots once", M.Pos(s) == true and tonumber(s.mb.b[1].lng) and M.Pos(s) == false)
	check("old spots keep the gap", M.Spot(s.mb.b[2].lng, s.mb.b[2].lat, { s.mb.b[1] }, {}) == "")
	local l1 = s.mb.b[1].lng
	local s2 = { name = "Zed", mb = { b = { { k = "hab" } } } }
	M.Pos(s2)
	check("auto spot deterministic", s2.mb.b[1].lng == l1)
	local ok, msg = M.Act(s, "build", "hab@" .. s.mb.b[1].lng .. "," .. s.mb.b[1].lat, nil, true, true)
	check("build on a taken spot refused, no charge", not ok and s.cash == 1e13 and #s.mb.b == 2, msg)
	ok = M.Act(s, "build", "hab@40,20", nil, true, true)
	local nb = s.mb.b[3]
	check("build at a spot pays once and keeps lng/lat", ok and s.cash == 1e13 - M.K.hab[3] and nb.lng == 40 and nb.lat == 20)
	check("bad coordinates refused", not M.Act(s, "build", "hab@nan,1", nil, true, true) and not M.Act(s, "build", "hab@400,1", nil, true, true) and not M.Act(s, "build", "hab@1,85", nil, true, true) and #s.mb.b == 3)
	M.Others = function() return { { lng = -100, lat = 0 } } end
	check("other player's building blocks the spot", not M.Act(s, "build", "hab@-100.5,0", nil, true, true))
	-- no free spot: refused, nothing charged (web); a crowded neighbourhood is found through the grid
	local crowd = {}
	for i = -40, 40 do for j = -40, 40 do table.insert(crowd, { lng = s.mb.b[1].lng + j, lat = math.clamp(s.mb.b[1].lat + i, -89, 89) }) end end
	M.Others = function() return crowd end
	local c0, n0 = s.cash, #s.mb.b
	local sp = M.SPOTS
	M.SPOTS = 50
	ok, msg = M.Act(s, "build", "oxy", nil, true, true)
	M.SPOTS = sp
	check("no free spot refused, no charge", not ok and msg == "No free spot" and s.cash == c0 and #s.mb.b == n0, msg)
	local far = {}
	for i = 1, 3000 do far[i] = { lng = 170, lat = (i % 150) - 75 } end
	local al, aa = M.AutoSpot({ { lng = 0, lat = 0 } }, far, "x")
	check("auto spot ignores far others", al and M.Spot(al, aa, { { lng = 0, lat = 0 } }, far) == "")
	M.Others = nil
	ok = M.Act(s, "build", "oxy", nil, true, true)
	local ob = s.mb.b[4]
	check("bare kind gets a free spot", ok and tonumber(ob.lng) and M.Spot(ob.lng, ob.lat, { s.mb.b[1], s.mb.b[2], s.mb.b[3] }, {}) == "")
	s.mbai = { g = { { c = "B", at = NOW - 10 * H } }, t = NOW }
	local o = M.AiObs(s, NOW)[1]
	check("AI bases carry spots", o and #o.b == o.n and tonumber(o.b[1].lng) and math.abs(o.b[1].lat) <= 78)
end

print(("mars: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("tests failed")
end

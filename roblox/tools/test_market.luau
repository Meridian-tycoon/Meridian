-- Stub tests for Shared/Market.lua daily candles (web mkdHist, mkdTick 6769, mkdClose 6770, mkdCandles, mktStep day roll 6589) and the
-- RPL rally (web XRPB 6591, xrpBoomF 6658, xrpBoomGo 6660, xrpBoomStep 6661, mkwAdopt 6669).
-- Market.lua requires nothing, so it is loaded straight from its source file.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_market.luau
local M = require("../src/shared/Market")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function near(a, b, eps)
	return type(a) == "number" and math.abs(a - b) <= (eps or 1e-9) * math.max(1, math.abs(b))
end
for _, n in ipairs({ "RplF", "RplGo", "RplStep", "RplOn", "Hist", "DTick", "DClose", "DayStep", "Candles", "Enc", "Dec" }) do
	check("Market." .. n .. " exists", type(M[n]) == "function")
end
if fail > 0 then
	print(("market: %d passed, %d failed"):format(pass, fail))
	error("market API missing")
end

local function MK()
	local m = { px = {}, hist = {}, open = {} }
	for _, a in ipairs(M.ASSETS) do
		m.px[a.s] = a.p0
	end
	return m
end
local T0 = 1.8e9
local rpl = M.ByS.RPL

-- web xrpBoomF numbers: 1 + 999 x ease, up ~100 s, hold to 0.53, down to 300 s
check("rally config 5 min, peak 999", M.XRPB.dur == 300 and M.XRPB.peak == 999)
check("f at start = 1", M.RplF({ t0 = T0 }, T0) == 1)
check("f before start = 1", M.RplF({ t0 = T0 }, T0 - 5) == 1)
check("f at 100 s = 1000", near(M.RplF({ t0 = T0 }, T0 + 100), 1000))
check("f at 150 s = 1000 (hold)", near(M.RplF({ t0 = T0 }, T0 + 150), 1000))
check("f at 50 s = 1 + 999 x 0.5", near(M.RplF({ t0 = T0 }, T0 + 50), 500.5))
check("f at 300 s = 1", M.RplF({ t0 = T0 }, T0 + 300) == 1)
check("f with no rally = 1", M.RplF(nil, T0) == 1)

-- start, no restart while running, adoption rules
do
	local m = MK()
	check("go starts", M.RplGo(m, T0) and m.xb2.t0 == T0)
	check("running: no restart", not M.RplGo(m, T0 + 60) and m.xb2.t0 == T0)
	check("running: no adoption either", not M.RplGo(m, T0 + 60, T0 + 30) and m.xb2.t0 == T0)
	check("after 5 min: can start again", M.RplGo(m, T0 + 301) and m.xb2.t0 == T0 + 301)
	local m2 = MK()
	check("adopt a rally still running elsewhere", M.RplGo(m2, T0 + 40, T0) and m2.xb2.t0 == T0)
	local m3 = MK()
	check("adopt: a finished rally is ignored", not M.RplGo(m3, T0 + 400, T0) and m3.xb2 == nil)
	check("adopt: far-future start refused", not M.RplGo(m3, T0, T0 + 3600) and m3.xb2 == nil)
	check("adopt: NaN refused", not M.RplGo(m3, T0, 0 / 0) and m3.xb2 == nil)
	check("adopt: a few seconds ahead is clamped to now", M.RplGo(m3, T0, T0 + 5) and m3.xb2.t0 == T0)
end

-- step: only the RPL price moves, through the multiplier, and comes back exactly; one cool-off line
do
	local m = MK()
	m.px.RPL = 3
	local other = m.px.LUMN
	M.RplGo(m, T0)
	local lines = {}
	local peak = 0
	for t = 0, 320, 10 do
		local l = M.RplStep(m, T0 + t)
		if l then
			table.insert(lines, l)
		end
		peak = math.max(peak, m.px.RPL)
	end
	check("peak price = 1000x", near(peak, 3000), peak)
	check("price back to the walk after the rally", near(m.px.RPL, 3), m.px.RPL)
	check("other assets untouched", m.px.LUMN == other)
	check("one cool-off line", #lines == 1 and lines[1]:find("cools off") ~= nil, #lines)
	check("rally ended", m.xb2["end"] == true and not M.RplOn(m, T0 + 320))
	check("ended rally: steps do nothing", M.RplStep(m, T0 + 330) == nil and near(m.px.RPL, 3))
	-- holdings are worth only what the price says (no payout): value follows px and returns
	local s = { mkt = { hold = { RPL = { q = 100, avg = 3 } } } }
	check("holding value after = before", near(M.HoldVal(s, m.px), 300))
	-- price floor (web max(p0*0.05, ...))
	local m2 = MK()
	m2.px.RPL = rpl.p0 * 0.01
	M.RplGo(m2, T0)
	M.RplStep(m2, T0 + 1)
	check("floor at 5% of the start price", m2.px.RPL >= rpl.p0 * 0.05)
	-- a second WMD mid-rally does not restart it or stack the multiplier
	local m3 = MK()
	m3.px.RPL = 2
	M.RplGo(m3, T0)
	M.RplStep(m3, T0 + 100)
	M.RplGo(m3, T0 + 110)
	M.RplStep(m3, T0 + 120)
	check("no stacking mid-rally", near(m3.px.RPL, 2 * M.RplF(m3.xb2, T0 + 120)), m3.px.RPL)
end

-- candles: back-fill, tick, close, cap, day roll
do
	local m = MK()
	check("first day step sets the day, closes nothing", M.DayStep(m, T0) == false and m.day == M.DayOf(T0))
	local dk = M.Hist(m)
	local okFill, okShape = true, true
	for _, a in ipairs(M.ASSETS) do
		local d = dk[a.s]
		okFill = okFill and #d == 60
		for _, x in ipairs(d) do
			okShape = okShape and x.h >= math.max(x.o, x.c) - 1e-9 and x.l <= math.min(x.o, x.c) + 1e-9 and x.l > 0
		end
		okShape = okShape and near(d[#d].c, m.dd[a.s].o)
	end
	check("60 days back-filled per asset", okFill)
	check("back-filled candles are well formed and end at today's open", okShape)
	m.px.LUMN = 300
	M.DTick(m)
	m.px.LUMN = 100
	M.DTick(m)
	m.px.LUMN = 200
	check("today's high / low follow the price", m.dd.LUMN.h == 300 and m.dd.LUMN.l == 100)
	local c = M.Candles(m, "LUMN", 7)
	check("candles: 7 closed + today", #c == 8 and c[8].now and c[8].c == 200 and c[8].h == 300)
	check("same day: no close", M.DayStep(m, T0 + 60) == false and #m.dk.LUMN == 60)
	check("next day closes today", M.DayStep(m, T0 + 86400) == true and #m.dk.LUMN == 61)
	local last = m.dk.LUMN[61]
	check("closed candle o/h/l/c", last.h == 300 and last.l == 100 and last.c == 200)
	check("new day opens at the price", m.open.LUMN == 200 and m.dd.LUMN.o == 200 and m.dd.LUMN.h == 200)
	local first = m.dk.LUMN[16] -- 61 now, +19 days = 80: the 15 oldest go
	for d = 2, 20 do
		M.DayStep(m, T0 + d * 86400)
	end
	check("65 days kept", #m.dk.LUMN == 65, #m.dk.LUMN)
	check("oldest dropped by age", m.dk.LUMN[1] == first)
	check("a clock going back closes nothing", M.DayStep(m, T0) == false and #m.dk.LUMN == 65 and m.day == M.DayOf(T0 + 20 * 86400))
end

-- replicated text form
do
	local l = { { o = 1.5, h = 2, l = 1, c = 1.75 }, { o = 0.001234, h = 0.002, l = 0.001, c = 0.0015 } }
	local d = M.Dec(M.Enc(l))
	check("enc/dec round trip", #d == 2 and near(d[1].c, 1.75) and near(d[2].o, 0.001234, 1e-5))
	check("dec ignores garbage", #M.Dec("a,b,c,d;1,2,3") == 0 and #M.Dec(nil) == 0)
	local m = MK()
	M.Hist(m)
	check("65 candles fit an attribute", #M.Enc(m.dk.MRC) < 4000)
end

print(("market: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("market tests failed")
end

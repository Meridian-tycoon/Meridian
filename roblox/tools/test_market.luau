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
	check("adopt: lf = factor at adoption (web mkwAdopt, no jump)", math.abs(m2.xb2.lf - M.RplF({ t0 = T0 }, T0 + 40)) < 1e-9 and m2.xb2.lf > 1)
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

-- the walk: pulled back to the start price (Roblox only; the web keeps its +0.0002 drift, see Market.lua)
do
	check("Market.Step exists, pull config", type(M.Step) == "function" and M.REV.k0 > 0 and M.REV.kv > 0)
	-- the pull is clearly stronger than the old +0.0002 drift once a price is 1.3x its start
	local weak = math.huge
	for _, a in ipairs(M.ASSETS) do
		weak = math.min(weak, math.max(M.REV.k0, M.REV.kv * a.vol) * math.log(1.3))
	end
	check("pull at 1.3x p0 beats the old drift at least 2x on every asset", weak >= 2 * 0.0002, weak)
	-- 2x p0 trends down, 0.5x trends up (60 steps = 10 minutes, averaged over 300 runs)
	math.randomseed(20261218)
	local function trend(f)
		local sum = {}
		for _, a in ipairs(M.ASSETS) do
			sum[a.s] = 0
		end
		for _ = 1, 300 do
			local px = {}
			for _, a in ipairs(M.ASSETS) do
				px[a.s] = a.p0 * f
			end
			for _ = 1, 60 do
				M.Step(px)
			end
			for _, a in ipairs(M.ASSETS) do
				sum[a.s] += math.log(px[a.s] / a.p0)
			end
		end
		return sum
	end
	local dn, up = trend(2), trend(0.5)
	local okDn, okUp, badDn, badUp = true, true, nil, nil
	for _, a in ipairs(M.ASSETS) do
		if dn[a.s] / 300 >= math.log(2) then
			okDn, badDn = false, a.s
		end
		if up[a.s] / 300 <= math.log(0.5) then
			okUp, badUp = false, a.s
		end
	end
	check("a price at 2x p0 trends down on average (every asset)", okDn, badDn)
	check("a price at 0.5x p0 trends up on average (every asset)", okUp, badUp)
	-- 90 game days of 10 s steps (8640 a day): every asset stays within 0.3x..3x p0, the average near p0
	math.randomseed(90)
	local px, lo, hi, sum = {}, {}, {}, {}
	for _, a in ipairs(M.ASSETS) do
		px[a.s], lo[a.s], hi[a.s], sum[a.s] = a.p0, 1, 1, 0
	end
	local N, nNews = 90 * 8640, 0
	for _ = 1, N do
		nNews += #M.Step(px)
		for _, a in ipairs(M.ASSETS) do
			local r = px[a.s] / a.p0
			if r < lo[a.s] then
				lo[a.s] = r
			elseif r > hi[a.s] then
				hi[a.s] = r
			end
			sum[a.s] += r
		end
	end
	local inBand, avgOk, endSum, worst = true, true, 0, ""
	for _, a in ipairs(M.ASSETS) do
		if lo[a.s] < 0.3 or hi[a.s] > 3 then
			inBand, worst = false, ("%s %.3f..%.3f"):format(a.s, lo[a.s], hi[a.s])
		end
		local av = sum[a.s] / N
		if av < 0.7 or av > 1.6 then
			avgOk, worst = false, ("%s avg %.3f"):format(a.s, av)
		end
		endSum += px[a.s] / a.p0
	end
	check("90 days: every asset stays within 0.3x..3x p0", inBand, worst)
	check("90 days: every asset's average is within 0.7x..1.6x p0", avgOk, worst)
	check("90 days: the average end price is within 0.7x..1.6x p0", endSum / #M.ASSETS >= 0.7 and endSum / #M.ASSETS <= 1.6, endSum / #M.ASSETS)
	check("90 days: news shocks still happen (~0.4% of steps)", nNews > N * #M.ASSETS * 0.003 and nNews < N * #M.ASSETS * 0.005, nNews)
	-- volatility kept: a stock at p0 still moves a step by up to vol / 4 (plus a 4 x vol shock now and then)
	math.randomseed(7)
	local mx = 0
	for _ = 1, 2000 do
		local q = { FIZZ = M.ByS.FIZZ.p0 }
		M.Step(q)
		mx = math.max(mx, math.abs(math.log(q.FIZZ / M.ByS.FIZZ.p0)))
	end
	check("per-asset volatility kept (FIZZ step: noise up to vol / 4, shocks 4 x vol)", mx > M.ByS.FIZZ.vol * 0.2 and mx <= M.ByS.FIZZ.vol * 4.25 + 1e-6, mx)
	-- the RPL rally and the world-event factor in the price are not pulled down while they run
	math.randomseed(11)
	local m = MK()
	m.px.RPL = rpl.p0
	M.RplGo(m, T0)
	for t = 10, 330, 10 do
		M.Step(m.px, m.hist, m)
		M.RplStep(m, T0 + t)
		if t == 150 then
			check("rally with the walk: still near 1000x at the hold", m.px.RPL > rpl.p0 * 500, m.px.RPL / rpl.p0)
		end
	end
	check("rally with the walk: ends back near the start price", m.px.RPL > rpl.p0 * 0.5 and m.px.RPL < rpl.p0 * 2, m.px.RPL / rpl.p0)
	local tech = M.ByS.LUMN
	local sumE, sumN = 0, 0
	for _ = 1, 400 do
		local me = MK()
		M.WevStep(me, T0, { sec = "tech", f = 1.25 })
		for _ = 1, 30 do
			M.Step(me.px, nil, me)
		end
		sumE += math.log(me.px.LUMN / (tech.p0 * 1.25))
		local mn = MK()
		M.WevStep(mn, T0, { sec = "tech", f = 1.25 })
		for _ = 1, 30 do
			M.Step(mn.px) -- without MK the event lift is pulled back to p0
		end
		sumN += math.log(mn.px.LUMN / (tech.p0 * 1.25))
	end
	check("world-event lift is not pulled back while it runs", math.abs(sumE / 400) < 0.01, sumE / 400)
	check("(without MK the lift would be pulled back)", sumN / 400 < -0.01, sumN / 400)
	check("sparkline history still kept when given", (function()
		local h = {}
		local q = { LUMN = 230 }
		for _ = 1, 70 do
			M.Step(q, h)
		end
		return #h.LUMN == 60
	end)())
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


-- wave 17: war drift by sector (web mktStep drift with tension()) and the dev market event (web dvmF / dvmStep / dvmStop)
do
	local by = M.ByS
	check("no drift at 20% tension or unknown", M.WarDrift(by.AEGS, 20) == 0 and M.WarDrift(by.AEGS, nil) == 0)
	check("defence +0.002 x war", near(M.WarDrift(by.AEGS, 50), 0.001))
	check("energy +0.002 x war", near(M.WarDrift(by.HRBR, 100), 0.002))
	check("travel -0.003 x war", near(M.WarDrift(by.SKYW, 50), -0.0015))
	check("others -0.0008 x war", near(M.WarDrift(by.LUMN, 50), -0.0004) and near(M.WarDrift(by.MRC, 50), -0.0004))
	-- with the pull, a lasting war lifts defence and sinks travel
	M.TENS = 100
	local m = MK()
	for _ = 1, 3000 do
		M.Step(m.px, nil, m)
	end
	M.TENS = nil
	check("war: defence settles above p0", m.px.AEGS > by.AEGS.p0, m.px.AEGS)
	check("war: travel settles below p0", m.px.SKYW < by.SKYW.p0, m.px.SKYW)
	-- dvm
	check("req: crash capped at 95%", M.DvmReq("c", "*", 500, 5, T0).z == 0.95)
	check("req: boom capped at +10000%", M.DvmReq("b", "MRC", 1e9, 5, T0).z == 100)
	check("req: 1..60 min", M.DvmReq("b", "*", 50, 0, T0).dur == 60 and M.DvmReq("b", "*", 50, 600, T0).dur == 3600)
	check("req: bad symbol / kind / NaN", M.DvmReq("b", "NOPE", 50, 5, T0) == nil and M.DvmReq("x", "*", 50, 5, T0) == nil and M.DvmReq("b", "*", 0 / 0, 5, T0) == nil)
	local v = M.DvmReq("c", "*", 50, 5, T0)
	check("dvmF 1 at start", M.DvmF(v, T0) == 1)
	check("dvmF holds at -50% mid-way", near(M.DvmF(v, T0 + 0.4 * 300), 0.5))
	check("dvmF back to 1 at the end", M.DvmF(v, T0 + 300) == 1)
	local m2 = MK()
	m2.dv = v
	M.DvmStep(m2, T0 + 120)
	check("step applies the crash", near(m2.px.LUMN, by.LUMN.p0 * 0.5))
	M.DvmStep(m2, T0 + 130)
	check("step is incremental (no compounding)", near(m2.px.LUMN, by.LUMN.p0 * 0.5))
	local endLine = M.DvmStep(m2, T0 + 300)
	check("ends: news and prices back", endLine ~= nil and m2.dv == nil and near(m2.px.LUMN, by.LUMN.p0))
	local m3 = MK()
	m3.dv = M.DvmReq("b", "MRC", 100, 5, T0)
	M.DvmStep(m3, T0 + 120)
	check("one symbol only", near(m3.px.MRC, by.MRC.p0 * 2) and m3.px.LUMN == by.LUMN.p0)
	M.DvmStop(m3)
	check("stop undoes the factor", near(m3.px.MRC, by.MRC.p0) and m3.dv == nil)
end

print(("market: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("market tests failed")
end

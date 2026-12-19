-- Stub tests for live crypto prices on the shared market (Shared/SharedMarket.lua LiveURL / LiveSet / LiveFix / SM:Live, web mktLive).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_livecrypto.luau
local SMod = require("../src/shared/SharedMarket")
local Market = require("../src/shared/Market")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1; print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local function newMKT(now)
	local MKT = { px = {}, hist = {}, noFill = true }
	for _, a in ipairs(Market.ASSETS) do MKT.px[a.s] = a.p0 end
	Market.DayStep(MKT, now)
	Market.Hist(MKT)
	return MKT
end
-- mapping: every Roblox coin maps to the web coin in the same slot (same start price), and every coin is mapped
local web = { bitcoin = 100000, ethereum = 3500, solana = 180, binancecoin = 650, ripple = 2.5, cardano = 0.7, dogecoin = 0.2, litecoin = 90 }
local nc = 0
for _, a in ipairs(Market.ASSETS) do
	if a.t == "c" then
		nc += 1
		local id = SMod.CG[a.s]
		check("mapped " .. a.s, id ~= nil and web[id] == a.p0, id)
	end
end
check("8 coins", nc == 8, nc)
local url = SMod.LiveURL()
check("url ids", url:find("ids=bitcoin,ethereum,solana,binancecoin,ripple,cardano,dogecoin,litecoin&vs_currencies=usd", 1, true) ~= nil, url)

local T0 = 1800000000
local body = { bitcoin = { usd = 87000 }, ethereum = { usd = 2900 }, ripple = { usd = 2 }, dogecoin = { usd = "x" }, litecoin = { usd = -1 } }
-- fetch success on a local-fallback runner
local MK = newMKT(T0)
local calls = 0
MK.px.MRC, MK.px.ETR = 86900, 2899.5 -- within one step: lands on the quote
local sm = SMod.new({ MKT = MK, ds = nil, id = "A", http = function(u) calls += 1; return "B" end, decode = function() return body end })
sm:Tick(T0)
sm:Run(T0)
check("fetched once", calls == 1, calls)
check("MRC live", MK.px.MRC == 87000, MK.px.MRC)
check("ETR live", MK.px.ETR == 2900)
check("bad quotes ignored", MK.lraw.PUP == nil and MK.lraw.LTE == nil)
sm:Run(T0 + 10)
check("interval: no refetch at 10 s", calls == 1)
check("live coin not walked", MK.px.MRC == 87000 and MK.hist.MRC[#MK.hist.MRC] == 87000)
check("unmapped coin walks", MK.px.SUNC ~= nil)
-- RPL rally multiplies the live quote
MK.xb2 = { t0 = T0, lf = 10 }
MK.px.RPL = 19.99
SMod.LiveFix(MK, T0 + 20)
check("rally x live", MK.px.RPL == 20, MK.px.RPL)
-- sanity clamp: quotes outside [1/3, 3]x the current price are rejected; NaN / inf rejected
do
	local M3 = newMKT(T0)
	M3.px.MRC, M3.px.ETR, M3.px.RPL, M3.px.PUP = 90000, 3000, 2, 0.2
	local n = SMod.LiveSet(M3, { bitcoin = { usd = 90000 * 3.5 }, ethereum = { usd = 0 / 0 }, ripple = { usd = math.huge }, dogecoin = { usd = 0.2 / 3.2 } }, T0)
	check("clamp: wild quotes rejected", n == 0 and M3.lraw == nil and M3.px.MRC == 90000, n)
	-- in band but far: moves at most vol*0.25 (log) per tick, toward the quote, never past it
	local k = SMod.VOL.MRC * 0.25
	SMod.LiveSet(M3, { bitcoin = { usd = 150000 } }, T0)
	local p1 = M3.px.MRC
	check("clamp: one step only", math.abs(p1 - 90000 * math.exp(k)) < 1e-6, p1)
	SMod.LiveFix(M3, T0)
	check("clamp: once per tick", M3.px.MRC == p1)
	for i = 1, 400 do SMod.LiveFix(M3, T0 + i * 0.5) end
	check("clamp: converges, no overshoot", M3.px.MRC == 150000, M3.px.MRC)
end
MK.xb2 = nil
-- published in the shared record for followers
local rec = SMod.Pack(MK, nil, 1, T0 + 20, {})
check("record carries live px", rec.px.MRC == 87000, rec.px.MRC)
-- stale after 5 min: simulation resumes
SMod.LiveFix(MK, T0 + 301)
check("stale dropped", MK.lraw == nil)
sm.lastL = -math.huge
-- fetch failure (HttpService off): nothing changes, no error
local MK2 = newMKT(T0)
local p0 = MK2.px.MRC
local sm2 = SMod.new({ MKT = MK2, id = "B", http = function() error("Http requests are not enabled") end, decode = function() return body end })
sm2:Tick(T0)
local ok = pcall(sm2.Run, sm2, T0)
check("fetch failure safe", ok and MK2.lraw == nil and MK2.px.MRC ~= 87000)
-- bad JSON
local sm3 = SMod.new({ MKT = newMKT(T0), id = "C", http = function() return "<html>" end, decode = function() error("bad") end })
sm3:Tick(T0)
check("bad body safe", pcall(sm3.Run, sm3, T0) and sm3.MKT.lraw == nil)
-- no http = no live prices
local sm4 = SMod.new({ MKT = newMKT(T0), id = "D" })
sm4:Tick(T0)
check("no http", pcall(sm4.Run, sm4, T0) and sm4.MKT.lraw == nil)
-- a follower never fetches
local sm5 = SMod.new({ MKT = newMKT(T0), id = "E", http = function() calls += 100; return "B" end, decode = function() return body end })
sm5.mode = "follow"
sm5:Live(T0)
check("follower: Steps false so no apply", sm5.MKT.lraw == nil)
print(("%d passed, %d failed"):format(pass, fail))

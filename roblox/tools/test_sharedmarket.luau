-- Stub tests for Shared/SharedMarket.lua (one market for every server: DataStore record + lease) and the empty-history charts it
-- leads to (Shared/Market.lua Hist noFill / Candles, Shared/ExDash.lua AssetCandles / IdxCandles / CandleStats). The DataStore is a
-- stub with GetAsync / UpdateAsync semantics (copies in and out like JSON, a nil transform result cancels, a write that lands
-- between a transform's read and its commit makes the transform run again). Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_sharedmarket.luau
local SMod = require("../src/shared/SharedMarket")
local Market = require("../src/shared/Market")
local D = require("../src/shared/ExDash")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function finite(v)
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function copy(v)
	if type(v) ~= "table" then
		return v
	end
	local t = {}
	for k, x in pairs(v) do
		t[k] = copy(x)
	end
	return t
end

-- ---------- stub DataStore ----------
local function newStore()
	local st = { val = nil, ver = 0, fail = false, gets = 0, sets = 0, hook = nil }
	st.GetAsync = function(self, key)
		assert(key == SMod.KEY)
		if self.fail then
			error("DataStore request was rejected (stub outage)")
		end
		self.gets += 1
		return copy(self.val)
	end
	st.UpdateAsync = function(self, key, fn)
		assert(key == SMod.KEY)
		if self.fail then
			error("DataStore request was rejected (stub outage)")
		end
		for _ = 1, 5 do
			local v0 = self.ver
			local new = fn(copy(self.val))
			if self.hook then -- another server's write lands while this transform runs
				local h = self.hook
				self.hook = nil
				h()
			end
			if self.ver == v0 then
				if new == nil then
					return nil
				end
				self.val = copy(new)
				self.ver += 1
				self.sets += 1
				return copy(new)
			end
		end
		error("too many retries")
	end
	return st
end
-- a per-server view that counts its own calls
local function view(st)
	local v = { gets = 0, sets = 0 }
	v.GetAsync = function(_, k)
		v.gets += 1
		return st:GetAsync(k)
	end
	v.UpdateAsync = function(_, k, fn)
		v.sets += 1
		return st:UpdateAsync(k, fn)
	end
	return v
end
local function newMKT(now)
	local MKT = { px = {}, hist = {}, noFill = true }
	for _, a in ipairs(Market.ASSETS) do
		MKT.px[a.s] = a.p0
	end
	Market.DayStep(MKT, now)
	Market.Hist(MKT)
	return MKT
end
local function server(st, id, now, budget)
	local MKT = newMKT(now)
	local v = st and view(st) or nil
	local warns = {}
	local sm = SMod.new({ MKT = MKT, ds = v, id = id, budget = budget, warn = function(m)
		table.insert(warns, m)
	end })
	return { MKT = MKT, sm = sm, v = v, warns = warns }
end
-- the Main.server.lua market tick: SM:Run (the runner steps the real Market.Step walk, every server syncs). Returns (resend, news).
local function tick(S, now, wev)
	local news, all = S.sm:Run(now, wev)
	return all, news
end
local function samePx(a, b)
	for _, x in ipairs(Market.ASSETS) do
		if math.abs(a.px[x.s] / b.px[x.s] - 1) > 1e-7 then
			return false, x.s
		end
	end
	return true
end
-- a random Market.Step shock can add its own news line, so look through all of them
local function hasLine(list, txt)
	for _, l in ipairs(list or {}) do
		if l:find("Lumen Devices surges 5%", 1, true) and l:find(txt, 1, true) then
			return true
		end
	end
	return false
end
local function dkLen(MKT, s)
	return #(MKT.dk[s or "LUMN"] or {})
end

local DAY = 86400
local T0 = 20000 * DAY + 3600 -- 01:00 UTC

-- ---------- Clean ----------
do
	check("clean: nil is no record", SMod.Clean(nil, T0) == nil)
	check("clean: a string is no record", SMod.Clean("x", T0) == nil)
	check("clean: wrong version is no record", SMod.Clean({ v = 0 }, T0) == nil)
	check("clean: newer version is kept away", SMod.Clean({ v = 2 }, T0).future == true)
	local r = SMod.Clean({ v = 1, day = Market.DayOf(T0), ut = T0, seq = 4, px = { LUMN = 0 / 0, MCRS = 1e300, VRTX = -5, SRCH = "9", PRCL = 1e-9 }, dk = { LUMN = "1,2,0.5,1.5;nan,1,1,1;3,inf,2,2;bad", MCRS = 7 }, dd = { LUMN = { o = 0 / 0, h = 1e300, l = -1 } } }, T0)
	local A = Market.ByS
	check("clean: NaN price -> start price", r.px.LUMN == A.LUMN.p0)
	check("clean: huge price clamped", r.px.MCRS == A.MCRS.p0 * SMod.BAND[2])
	check("clean: negative price -> start price", r.px.VRTX == A.VRTX.p0)
	check("clean: string price -> start price", r.px.SRCH == A.SRCH.p0)
	check("clean: tiny price clamped to floor", r.px.PRCL == A.PRCL.p0 * SMod.BAND[1])
	check("clean: every asset has px / open / dd / dk", (function()
		for _, a in ipairs(Market.ASSETS) do
			if not (finite(r.px[a.s]) and finite(r.open[a.s]) and r.dd[a.s] and finite(r.dd[a.s].o) and type(r.dk[a.s]) == "table") then
				return false
			end
		end
		return true
	end)())
	check("clean: bad candles dropped (inf / NaN / junk), good ones clamped", #r.dk.LUMN == 1 and r.dk.LUMN[1].o == A.LUMN.p0 * SMod.BAND[1] and r.dk.LUMN[1].h >= r.dk.LUMN[1].c, #r.dk.LUMN)
	check("clean: non-string history is empty", #r.dk.MCRS == 0)
	check("clean: dd sane (h >= o >= l)", r.dd.LUMN.h >= r.dd.LUMN.o and r.dd.LUMN.o >= r.dd.LUMN.l)
	check("clean: fresh record not stale", r.stale == false)
	check("clean: day in the future -> stale, no day", (function()
		local x = SMod.Clean({ v = 1, day = Market.DayOf(T0) + 5, ut = T0 }, T0)
		return x.day == nil and x.stale
	end)())
	check("clean: fractional / NaN day -> stale", SMod.Clean({ v = 1, day = 0 / 0, ut = T0 }, T0).stale and SMod.Clean({ v = 1, day = 1.5, ut = T0 }, T0).stale)
	check("clean: record over a day old is stale", SMod.Clean({ v = 1, day = Market.DayOf(T0), ut = T0 - DAY - 1 }, T0).stale)
	check("clean: day older than yesterday is stale", SMod.Clean({ v = 1, day = Market.DayOf(T0) - 2, ut = T0 }, T0).stale)
	check("clean: yesterday's day with a fresh write is fine", SMod.Clean({ v = 1, day = Market.DayOf(T0) - 1, ut = T0 }, T0).stale == false)
	check("clean: bad lease dropped", SMod.Clean({ v = 1, lease = { id = 5, t = T0 } }, T0).lease == nil and SMod.Clean({ v = 1, lease = { id = "a", t = 0 / 0 } }, T0).lease == nil and SMod.Clean({ v = 1, lease = { id = "a", t = T0 + 9999 } }, T0).lease == nil)
	local long = {}
	for i = 1, 80 do
		table.insert(long, ("%d,%d,%d,%d"):format(100 + i, 102 + i, 99 + i, 101 + i))
	end
	check("clean: history trimmed to DKEEP", #SMod.Clean({ v = 1, dk = { LUMN = table.concat(long, ";") } }, T0).dk.LUMN == Market.DKEEP)
	check("clean: bad rally / event dropped", SMod.Clean({ v = 1, xb2 = { t0 = 0 / 0, lf = 1 }, evx = { sec = "tech", lf = 9 } }, T0).xb2 == nil and SMod.Clean({ v = 1, evx = { sec = "tech", lf = 9 } }, T0).evx == nil)
	check("clean: news capped and trimmed", (function()
		local nw = {}
		for i = 1, 30 do
			nw[i] = string.rep("x", 500)
		end
		local x = SMod.Clean({ v = 1, nw = nw }, T0)
		return #x.nw == SMod.NEWS and #x.nw[1] == 200
	end)())
end

-- ---------- a new shared market: no made-up history ----------
local st = newStore()
local A = server(st, "A", T0)
local B = server(st, "B", T0 + 1)
do
	local ch = A.sm:Tick(T0)
	check("A takes the free market", A.sm.mode == "run" and A.sm:Steps())
	check("A resends candles on start", ch == true)
	check("record has A's lease", st.val.lease.id == "A" and st.val.lease.t == T0)
	check("new market: empty history in the record", st.val.dk.LUMN == "" and st.val.dk.MRC == "")
	check("new market: empty history locally (no back-fill)", dkLen(A.MKT) == 0 and dkLen(A.MKT, "MRC") == 0)
	check("new market: starts at the current prices", st.val.px.LUMN == Market.ByS.LUMN.p0)
	check("record is v1 with the day", st.val.v == 1 and st.val.day == Market.DayOf(T0))
	B.sm:Tick(T0 + 1)
	check("B follows", B.sm.mode == "follow" and not B.sm:Steps())
	check("B made no write", B.v.sets == 0)
	check("B copies A's prices", samePx(A.MKT, B.MKT))
	-- the 14-day charts cope with no history
	local K = Market.Candles(B.MKT, "LUMN", 14)
	check("asset candles: just today", #K == 1 and K[1].now == true)
	local cs = {}
	for _, a in ipairs(Market.ASSETS) do
		cs[a.s] = Market.Candles(B.MKT, a.s, 14)
	end
	local I = D.IdxCandles(cs, 14)
	check("index candles: just today", #I == 1 and finite(I[1].c) and math.abs(I[1].c - 1000) < 1e-6, I[1] and I[1].c)
	local S1 = D.CandleStats(I)
	check("stats on one candle are finite", S1 and finite(S1.vol) and S1.days == 0 and S1.up == 0 and finite(S1.chp))
	check("index of no candles is empty", #D.IdxCandles({}, 14) == 0 and #D.IdxCandles(nil, 14) == 0)
	check("asset candles of nothing are empty", #D.AssetCandles({}, 14) == 0 and #D.AssetCandles(nil, 14) == 0 and D.CandleStats({}) == nil)
end

-- ---------- only the holder writes; followers copy on their cadence ----------
local now = T0 + 1
do
	local s0 = st.sets
	tick(A, now + 5)
	check("A doesn't write before WRITE s", st.sets == s0)
	A.sm:Queue({ "Markets: Lumen Devices surges 5% on strong earnings" })
	now = T0 + SMod.WRITE
	tick(A, now)
	check("A writes after WRITE s", st.sets == s0 + 1 and st.val.seq == 2, st.val.seq)
	check("the write renews the lease", st.val.lease.t == now)
	check("the news rides along", hasLine(st.val.nw, "strong earnings"))
	check("A's news queue is cleared after the write", #A.sm.news == 0)
	check("B still on the old price before its read", not samePx(A.MKT, B.MKT))
	local _, news = tick(B, now + 2) -- B read at T0+1, 21 s ago
	check("B copies the new price", samePx(A.MKT, B.MKT))
	check("B logs the runner's news", hasLine(news, "strong earnings"))
	local _, again = tick(B, now + 2 + SMod.READ)
	check("the same record isn't adopted twice (no repeat news)", #again == 0)
	check("B never wrote", B.v.sets == 0)
	check("B's sparkline history grows from the shared prices", #B.MKT.hist.LUMN >= 2)
	check("Queue on a follower does nothing", (function()
		B.sm:Queue({ "x" })
		return #B.sm.news == 0
	end)())
end

-- ---------- day close: once, forced write, followers get the candle ----------
do
	local d1 = T0 - 3600 + DAY + 5 -- 00:00:05 UTC the next day
	now = d1
	local s0 = st.sets
	local ch = tick(A, d1) -- DayStep closes; write forced at once
	check("day closes once on the runner", dkLen(A.MKT) == 1 and A.MKT.day == Market.DayOf(d1))
	check("day close forces a write", st.sets == s0 + 1 and st.val.day == Market.DayOf(d1))
	check("the closed candle is in the record", #Market.Dec(st.val.dk.LUMN) == 1)
	tick(A, d1 + 10)
	check("no second close the same day", dkLen(A.MKT) == 1)
	local bch = tick(B, d1 + 30)
	check("B gets the closed day", dkLen(B.MKT) == 1 and B.MKT.day == A.MKT.day)
	check("B resends its candles when the day changes", bch == true)
	check("closed candle identical on both servers", (function()
		local a, b = A.MKT.dk.LUMN[1], B.MKT.dk.LUMN[1]
		return math.abs(a.c / b.c - 1) < 1e-5 and math.abs(a.o / b.o - 1) < 1e-5 -- stored as %.6g, like the Days attribute
	end)())
	check("opens match", math.abs(A.MKT.open.LUMN / B.MKT.open.LUMN - 1) < 1e-6)
	local cs = {}
	for _, a in ipairs(Market.ASSETS) do
		cs[a.s] = Market.Candles(B.MKT, a.s, 14)
	end
	check("index chart: 1 closed day + today", #D.IdxCandles(cs, 14) == 2)
	check("never back in day: an older day with a higher seq is ignored", (function()
		local r = SMod.Clean(copy(st.val), d1 + 31)
		r.day -= 1
		r.seq += 50
		local ok = B.sm:adopt(r, d1 + 31, false)
		return ok == false and B.MKT.day == A.MKT.day and B.sm.rseq < r.seq
	end)())
	check("a new holder with a restarted seq is still followed", (function()
		local r = SMod.Clean(copy(st.val), d1 + 31)
		r.seq = 1
		r.lease = { id = "NEW", t = d1 + 31 }
		r.px.LUMN = 777
		local _ = B.sm:adopt(r, d1 + 31, false)
		local ok = B.MKT.px.LUMN == 777 and B.sm.rseq == 1
		-- put B back on A's record
		B.sm:adopt(SMod.Clean(copy(st.val), d1 + 31), d1 + 31, true)
		return ok
	end)())
	check("same seq isn't adopted", (B.sm:adopt(SMod.Clean(copy(st.val), d1 + 31), d1 + 31, false)) == false)
end

-- ---------- split brain: same day, different candles -> Days / Open are resent ----------
do
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	local F = server(s, "F", T0 + 1)
	F.sm:Tick(T0 + 1)
	local d = F.MKT.day
	-- the record (another brain's market) has the same day but a different closed history and opens
	local r = SMod.Clean(copy(s.val), T0 + 2)
	r.dk.LUMN = { { o = 200, h = 240, l = 190, c = 230 } }
	r.open.LUMN = 230
	r.seq += 1
	check("split brain: force adopt on the same day resends", (F.sm:adopt(r, T0 + 2, true)) == true and F.MKT.day == d and dkLen(F.MKT) == 1)
	local r2 = SMod.Clean(copy(s.val), T0 + 3) -- back to R's (empty) history, same day, newer seq
	r2.seq = F.sm.rseq + 1
	check("same day, different candles (no force): resends", (F.sm:adopt(r2, T0 + 3, false)) == true and dkLen(F.MKT) == 0)
	local r3 = SMod.Clean(copy(s.val), T0 + 4)
	r3.seq = F.sm.rseq + 1
	r3.px.LUMN = 321
	check("same day, same candles and opens: no resend", (F.sm:adopt(r3, T0 + 4, false)) == false and F.MKT.px.LUMN == 321)
	local r4 = SMod.Clean(copy(s.val), T0 + 5)
	r4.seq = F.sm.rseq + 1
	r4.open.MCRS = r4.open.MCRS * 1.1
	check("same day, a different open: resends", (F.sm:adopt(r4, T0 + 5, false)) == true)
end

-- ---------- lease expiry and takeover ----------
do
	-- A goes quiet (server froze / lost DataStore); B reads past LEASE and takes the market
	local last = st.val.lease.t
	local t = last + SMod.LEASE - 5
	tick(B, t)
	check("B waits while the lease is fresh", B.sm.mode == "follow")
	t = last + SMod.LEASE + 1
	B.sm.lastR = -math.huge
	tick(B, t)
	check("B takes over the expired lease", B.sm.mode == "run" and st.val.lease.id == "B")
	check("B kept the real history", dkLen(B.MKT) == 1 and #Market.Dec(st.val.dk.LUMN) == 1)
	check("takeover bumps seq", st.val.seq > 0)
	-- A wakes up and tries to write: B's lease is fresh, so A gives up and copies B
	A.MKT.px.LUMN = 12345
	local s0 = st.sets
	tick(A, t + 2)
	check("A's late write is refused", st.sets == s0 and st.val.lease.id == "B")
	check("A becomes a follower", A.sm.mode == "follow" and not A.sm:Steps())
	check("A drops its own price for the shared one", samePx(A.MKT, B.MKT))
	now = t
end

-- ---------- release on shutdown ----------
do
	B.sm:Release(now + 5)
	check("release frees the lease", st.val.lease == nil and B.sm.mode == "follow")
	A.sm.lastR = -math.huge
	tick(A, now + 6)
	check("a follower takes a released market at once", A.sm.mode == "run" and st.val.lease.id == "A")
	B.sm.lastR = -math.huge
	tick(B, now + 7)
	check("the released server follows", B.sm.mode == "follow")
	now += 7
end

-- ---------- release while the market loop keeps ticking (BindToClose) ----------
do
	-- route 1: the dying runner's loop ticks again with an old lastR -> it would read the freed lease and claim it back
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	local F = server(s, "F", T0 + 1)
	F.sm:Tick(T0 + 1)
	R.sm:Release(T0 + 5)
	check("release: lease freed", s.val.lease == nil and R.sm.closing == true)
	R.sm.lastR = -math.huge
	local sets0, gets0 = R.v.sets, R.v.gets
	local news, all = R.sm:Run(T0 + 10)
	check("closing: the dying runner's next tick stays follower", R.sm.mode == "follow" and not R.sm:Steps())
	check("closing: no lease re-claimed", s.val.lease == nil)
	check("closing: no read, no write", R.v.sets == sets0 and R.v.gets == gets0)
	check("closing: Run returns nothing to do", #news == 0 and all == false)
	local p0 = R.MKT.px.LUMN
	for i = 1, 5 do
		R.sm:Run(T0 + 10 + i * 10)
	end
	check("closing: the dying server never steps the prices", R.MKT.px.LUMN == p0 and s.val.lease == nil)
	F.sm.lastR = -math.huge
	tick(F, T0 + 11)
	check("closing: another server claims at once", F.sm.mode == "run" and s.val.lease.id == "F")
	-- route 2: a loop write is in flight when Release runs (its transform is re-run after Release's write lands)
	local s2 = newStore()
	local R2 = server(s2, "R2", T0)
	R2.sm:Tick(T0)
	local F2 = server(s2, "F2", T0 + 1)
	F2.sm:Tick(T0 + 1)
	s2.hook = function()
		R2.sm:Release(T0 + 21)
	end
	R2.sm.lastW = -math.huge
	R2.sm:Tick(T0 + 20) -- the loop's write; Release lands inside it
	check("in-flight write: the lease is not stored again", s2.val.lease == nil, s2.val.lease and s2.val.lease.id)
	check("in-flight write: runner ends as follower", R2.sm.mode == "follow" and R2.sm.closing)
	F2.sm.lastR = -math.huge
	tick(F2, T0 + 22)
	check("in-flight write: another server claims at once", F2.sm.mode == "run" and s2.val.lease.id == "F2")
	-- an in-flight claim (a follower shutting down while it takes an expired lease) doesn't take it either
	local s3 = newStore()
	local G = server(s3, "G", T0)
	s3.hook = function()
		G.sm:Release(T0)
	end
	G.sm:Tick(T0)
	check("in-flight claim: no lease taken on the way out", s3.val == nil or s3.val.lease == nil)
	check("in-flight claim: not a runner", G.sm.mode ~= "run")
	-- a follower's Release makes it inert too
	local s4 = newStore()
	local R4 = server(s4, "R4", T0)
	R4.sm:Tick(T0)
	local F4 = server(s4, "F4", T0 + 1)
	F4.sm:Tick(T0 + 1)
	F4.sm:Release(T0 + 2)
	check("follower release: no write", F4.v.sets == 0 and s4.val.lease.id == "R4")
	local g0 = F4.v.gets
	F4.sm.lastR = -math.huge
	F4.sm:Tick(T0 + SMod.LEASE + 100)
	check("follower release: never claims an expired lease while closing", F4.v.gets == g0 and F4.v.sets == 0 and s4.val.lease.id == "R4")
end

-- ---------- a claim that commits just before Release frees the lease and keeps the stored market ----------
do
	local today = Market.DayOf(T0)
	-- a real shared record: moved prices and three real candles, written by runner R whose lease has expired
	local function realRecord(st)
		local MK = newMKT(T0)
		MK.filled = nil
		MK.px.LUMN = Market.ByS.LUMN.p0 * 1.7
		MK.open.LUMN = Market.ByS.LUMN.p0 * 1.6
		local q = Market.ByS.LUMN.p0
		MK.dk.LUMN = { { o = q, h = q * 1.2, l = q * 0.9, c = q * 1.1 }, { o = q * 1.1, h = q * 1.3, l = q, c = q * 1.2 }, { o = q * 1.2, h = q * 1.4, l = q * 1.1, c = q * 1.3 } }
		st.val = copy(SMod.Pack(MK, { id = "R", t = T0 - SMod.LEASE - 10 }, 7, T0 - 30, {}))
		st.ver += 1
		return copy(st.val)
	end
	-- this server's MKT is its boot state: start prices, no day, no opens, no candles
	local function bootServer(st, id, day)
		local MKT = { px = {}, hist = {}, day = day }
		for _, a in ipairs(Market.ASSETS) do
			MKT.px[a.s] = a.p0
		end
		local v = view(st)
		return { MKT = MKT, v = v, sm = SMod.new({ MKT = MKT, ds = v, id = id }) }
	end
	local function kept(st, rec0, name)
		check(name .. ": lease freed", st.val.lease == nil, st.val.lease and st.val.lease.id)
		check(name .. ": prices kept", st.val.px.LUMN == rec0.px.LUMN and st.val.px.LUMN ~= Market.ByS.LUMN.p0 and st.val.open.LUMN == rec0.open.LUMN)
		check(name .. ": candles kept", st.val.dk.LUMN == rec0.dk.LUMN and #Market.Dec(st.val.dk.LUMN) == 3)
		check(name .. ": day kept", st.val.day == today, st.val.day)
	end
	-- the claim's commit lands, then Release runs before the claim returns
	local s = newStore()
	local rec0 = realRecord(s)
	local G = bootServer(s, "G", nil)
	s.hook = function()
		G.sm:Release(T0)
	end
	G.sm:Tick(T0)
	kept(s, rec0, "claim then release")
	check("claim then release: not a runner", G.sm.mode ~= "run")
	-- the same with a boot day older than the record's (the old write refused it and the lease stayed held for LEASE s)
	local s2 = newStore()
	local rec2 = realRecord(s2)
	local G2 = bootServer(s2, "G2", today - 1)
	s2.hook = function()
		G2.sm:Release(T0)
	end
	G2.sm:Tick(T0)
	kept(s2, rec2, "older day")
	local F = server(s2, "F", T0 + 1)
	F.sm:Tick(T0 + 1)
	check("older day: another server claims at once", F.sm.mode == "run" and s2.val.lease.id == "F")
	-- free never takes another server's lease (or a record with no lease)
	local s3 = newStore()
	realRecord(s3)
	s3.val.lease = { id = "H", t = T0 }
	local H = bootServer(s3, "G3", today)
	local sets0 = s3.sets
	H.sm:free()
	check("free: another server's lease is kept", s3.val.lease.id == "H" and s3.sets == sets0)
	s3.val.lease = nil
	H.sm:free()
	check("free: no lease, no write", s3.val.lease == nil and s3.sets == sets0)
	-- another server's lease lands while our free runs: the re-run cancels
	s3.val.lease = { id = "G3", t = T0 }
	s3.hook = function()
		s3.val.lease = { id = "H", t = T0 + 1 }
		s3.ver += 1
	end
	H.sm:free()
	check("free: a lease taken during the transform is never freed", s3.val.lease and s3.val.lease.id == "H" and s3.sets == sets0)
	-- a write lands during our free (same lease): the re-run frees the lease and keeps the newer data
	s3.val.lease = { id = "G3", t = T0 }
	s3.hook = function()
		s3.val.px.LUMN = 99
		s3.ver += 1
	end
	H.sm:free()
	check("free: re-run keeps the newest stored data", s3.val.lease == nil and s3.val.px.LUMN == 99)
	-- the transform is pure: it never changes its argument and gives the same answer each run
	local fn
	local cap = { UpdateAsync = function(_, _, f)
		fn = f
		return nil
	end }
	local P = SMod.new({ MKT = { px = {} }, ds = cap, id = "P" })
	P:free()
	local arg = { v = 1, day = today, seq = 3, px = { LUMN = 5 }, lease = { id = "P", t = T0 } }
	local a1 = fn(arg)
	local a2 = fn(arg)
	check("free transform: argument untouched", arg.lease and arg.lease.id == "P" and arg.px.LUMN == 5)
	check("free transform: same result on a re-run", a1 and a2 and a1 ~= a2 and a1.lease == nil and a2.lease == nil and a1.seq == 3 and a2.px.LUMN == 5)
	check("free transform: other lease cancels", fn({ v = 1, lease = { id = "Q", t = T0 } }) == nil and fn(nil) == nil and fn({ v = 1 }) == nil)
end

-- ---------- clock skew: a lease renewed "in the future" is held ----------
do
	local r = SMod.Clean({ v = 1, day = Market.DayOf(T0), ut = T0, lease = { id = "Z", t = T0 + 540 } }, T0)
	check("skew: a future lease time (9 min ahead) counts as now", r.lease and r.lease.id == "Z" and r.lease.t == T0)
	local rb = SMod.Clean({ v = 1, day = Market.DayOf(T0), ut = T0, lease = { id = "Z", t = T0 + SMod.SKEW } }, T0)
	check("skew: exactly SKEW s ahead is still held", SMod.SKEW == 600 and rb.lease and rb.lease.t == T0)
	check("skew: SKEW + 1 s ahead is junk (free)", SMod.Clean({ v = 1, lease = { id = "Z", t = T0 + SMod.SKEW + 1 } }, T0).lease == nil)
	check("skew: 11 min ahead is junk (free)", SMod.Clean({ v = 1, lease = { id = "Z", t = T0 + 660 } }, T0).lease == nil)
	check("skew: a junk lease time (hours ahead) is dropped", SMod.Clean({ v = 1, lease = { id = "Z", t = T0 + 4000 } }, T0).lease == nil)
	-- runner Fast's clock is 9 minutes ahead; Slow reads its record and must follow, not claim
	local s = newStore()
	local Fast = server(s, "Fast", T0 + 540)
	Fast.sm:Tick(T0 + 540)
	check("skew: fast runner holds the market", Fast.sm.mode == "run" and s.val.lease.t == T0 + 540)
	local Slow = server(s, "Slow", T0)
	Slow.sm:Tick(T0)
	check("skew: slow server follows (lease held)", Slow.sm.mode == "follow" and s.val.lease.id == "Fast", Slow.sm.mode)
	-- no ping-pong: a write by the slow server (if it ever thought it ran) is refused
	Slow.sm.lastR = -math.huge
	tick(Slow, T0 + 20)
	tick(Fast, T0 + 560)
	Slow.sm.lastR = -math.huge
	tick(Slow, T0 + 40)
	check("skew: still one runner after several ticks", Fast.sm.mode == "run" and Slow.sm.mode == "follow" and s.val.lease.id == "Fast")
	check("skew: the slow server never wrote", Slow.v.sets == 0)
	-- a crashed runner whose clock was 11 minutes ahead doesn't block a takeover for skew + LEASE s
	local s2 = newStore()
	local Far = server(s2, "Far", T0 + 660)
	Far.sm:Tick(T0 + 660)
	check("skew: far-fast runner stored its lease", Far.sm.mode == "run" and s2.val.lease.t == T0 + 660)
	local Slow2 = server(s2, "Slow2", T0)
	Slow2.sm:Tick(T0)
	check("skew: 11 min ahead counts as free, slow server takes over", Slow2.sm.mode == "run" and s2.val.lease.id == "Slow2", Slow2.sm.mode)
end

-- ---------- two servers racing for an empty market ----------
do
	local s2 = newStore()
	local P, Q = server(s2, "P", T0), server(s2, "Q", T0)
	-- both read "no record" before either claims
	check("P sees no record", P.sm:get(T0) == true and s2.val == nil)
	check("Q sees no record", Q.sm:get(T0) == true and s2.val == nil)
	P.sm:onRead(nil, T0)
	Q.sm:onRead(nil, T0)
	local runs = (P.sm.mode == "run" and 1 or 0) + (Q.sm.mode == "run" and 1 or 0)
	check("race: exactly one runner", runs == 1, P.sm.mode .. "/" .. Q.sm.mode)
	check("race: the other follows", (P.sm.mode == "follow") ~= (Q.sm.mode == "follow"))
	check("race: same prices", samePx(P.MKT, Q.MKT))
	-- a write landing between Q's transform and its commit (DataStore retries the transform)
	local s3 = newStore()
	local X, Y = server(s3, "X", T0), server(s3, "Y", T0)
	s3.hook = function()
		Y.sm:Tick(T0) -- Y claims while X's claim is in flight
	end
	X.sm:Tick(T0)
	check("interleaved race: one runner", (X.sm.mode == "run") ~= (Y.sm.mode == "run"), X.sm.mode .. "/" .. Y.sm.mode)
	check("interleaved race: lease matches the runner", s3.val.lease.id == (X.sm.mode == "run" and "X" or "Y"))
	-- both think the lease expired at the same moment
	local s4 = newStore()
	local R1 = server(s4, "R1", T0)
	R1.sm:Tick(T0)
	local F1, F2 = server(s4, "F1", T0 + 1), server(s4, "F2", T0 + 1)
	F1.sm:Tick(T0 + 1)
	F2.sm:Tick(T0 + 1)
	local tx = T0 + SMod.LEASE + 10
	F1.sm.lastR, F2.sm.lastR = -math.huge, -math.huge
	F1.sm:Tick(tx)
	F2.sm:Tick(tx)
	check("expired lease: exactly one taker", (F1.sm.mode == "run") ~= (F2.sm.mode == "run") and s4.val.lease.id == "F1", F1.sm.mode .. "/" .. F2.sm.mode)
end

-- ---------- takeover across midnight closes the day once ----------
do
	local s5 = newStore()
	local d0 = T0 + DAY * 10 -- 01:00 day N
	local R = server(s5, "R", d0)
	R.sm:Tick(d0)
	local late = d0 - 3600 + DAY - 30 -- 23:59:30 day N
	tick(R, late)
	check("runner wrote day N", s5.val.day == Market.DayOf(d0))
	-- R dies; F starts after midnight and takes over the expired lease
	local t = late + SMod.LEASE + 60
	local F = server(s5, "F", t)
	local ch = tick(F, t)
	check("F takes over and adopts day N", F.sm.mode == "run")
	tick(F, t + 10)
	check("F closes day N once", dkLen(F.MKT) == 1 and F.MKT.day == Market.DayOf(t))
	check("record carries day N+1 and one candle", s5.val.day == Market.DayOf(t) and #Market.Dec(s5.val.dk.LUMN) == 1)
	tick(F, t + 20)
	tick(F, t + 40)
	check("still one candle", dkLen(F.MKT) == 1 and #Market.Dec(s5.val.dk.LUMN) == 1)
	-- R comes back (its clock still on day N): its write is refused and it copies F
	R.MKT.day = Market.DayOf(d0)
	tick(R, t + 41)
	check("old runner can't write over the newer day", R.sm.mode == "follow" and s5.val.lease.id == "F" and #Market.Dec(s5.val.dk.LUMN) == 1)
	check("old runner adopts the newer day", R.MKT.day == F.MKT.day and dkLen(R.MKT) == 1)
	-- a stored day later than the runner's own (clock skew) is refused even with our own lease
	local s6 = newStore()
	local K = server(s6, "K", d0)
	K.sm:Tick(d0)
	s6.val.day += 1
	K.sm.lastW = -math.huge
	K.sm:Tick(d0 + 1)
	check("a later stored day stops the runner", K.sm.mode == "follow")
end

-- ---------- bad / NaN / old records ----------
do
	local s7 = newStore()
	s7.val = { v = 1, day = Market.DayOf(T0), seq = 3, ut = T0, lease = { id = "Z", t = T0 }, px = { LUMN = 0 / 0, MCRS = math.huge, VRTX = "x" }, open = 5, dd = "no", dk = { LUMN = "nan,nan,nan,nan" }, xb2 = "?", evx = { sec = 1 } }
	local F = server(s7, "F", T0 + 1)
	local ok = pcall(function()
		F.sm:Tick(T0 + 1)
	end)
	check("garbage record doesn't error", ok)
	check("follows the live lease", F.sm.mode == "follow")
	check("prices stay finite and sane", (function()
		for _, a in ipairs(Market.ASSETS) do
			local p = F.MKT.px[a.s]
			if not finite(p) or p < a.p0 * 0.05 or p > a.p0 * SMod.BAND[2] then
				return false
			end
		end
		return true
	end)())
	check("bad candles became an empty history", dkLen(F.MKT) == 0)
	-- an unreadable record (not a table) is replaced by a fresh market
	local s8 = newStore()
	s8.val = "corrupt"
	local G = server(s8, "G", T0)
	G.sm:Tick(T0)
	check("unreadable record: taken as a new market", G.sm.mode == "run" and type(s8.val) == "table" and s8.val.lease.id == "G")
	-- a record from a newer build is never overwritten
	local s9 = newStore()
	s9.val = { v = 9, keep = true }
	local H = server(s9, "H", T0)
	H.sm:Tick(T0)
	check("newer-version record: left alone, local market", s9.val.keep == true and H.sm.mode == "local" and H.sm:Steps())
	check("newer-version record: back-fill fallback", dkLen(H.MKT) == Market.DFILL)
	-- an old record (servers all down for 3 days): not followed; taken over with its real history, one day closes
	local s10 = newStore()
	local old = T0 - 3 * DAY
	local O = server(s10, "O", old)
	O.sm:Tick(old)
	tick(O, old + DAY) -- one real closed day
	check("old market has one real day", #Market.Dec(s10.val.dk.LUMN) == 1)
	local P = server(s10, "P", T0)
	tick(P, T0)
	check("old record: taken over (lease long expired)", P.sm.mode == "run")
	tick(P, T0 + 10) -- the next market tick closes the record's day
	check("old record: real history kept, its last day closed once", dkLen(P.MKT) == 2 and #Market.Dec(s10.val.dk.LUMN) == 2 and P.MKT.day == Market.DayOf(T0), dkLen(P.MKT))
	-- a stale record with a live lease (holder's clock is off) is not copied
	local s11 = newStore()
	s11.val = { v = 1, day = Market.DayOf(T0) - 5, seq = 2, ut = T0, lease = { id = "W", t = T0 }, px = { LUMN = 999 } }
	local Q = server(s11, "Q", T0)
	Q.sm:Tick(T0)
	check("stale record with a live lease: not followed", Q.sm.mode == "local" and Q.MKT.px.LUMN ~= 999)
	check("…and the local market is not blank", dkLen(Q.MKT) == Market.DFILL)
	check("…and nothing was written", s11.val.seq == 2)
end

-- ---------- DataStore failures ----------
do
	-- no DataStore at all (Studio without API access): the old local market with back-fill
	local N = server(nil, "N", T0)
	local ch = N.sm:Tick(T0)
	check("no DataStore: local market", N.sm.mode == "local" and N.sm:Steps() and ch == true)
	check("no DataStore: back-filled history (never blank)", dkLen(N.MKT) == Market.DFILL and dkLen(N.MKT, "MRC") == Market.DFILL)
	-- outage on the first read: local with back-fill; when the store comes back the made-up history is never stored
	local s = newStore()
	s.fail = true
	local L = server(s, "L", T0)
	check("outage: Tick doesn't error", pcall(function()
		L.sm:Tick(T0)
	end))
	check("outage: local market with back-fill", L.sm.mode == "local" and dkLen(L.MKT) == Market.DFILL)
	check("outage: a warning is logged", #L.warns >= 1)
	s.fail = false
	tick(L, T0 + 10)
	check("outage: no retry before RETRY s", L.sm.mode == "local")
	tick(L, T0 + SMod.RETRY + 1)
	check("store back: the server takes the market", L.sm.mode == "run")
	check("store back: made-up history not stored", s.val.dk.LUMN == "" and s.val.dk.MRC == "")
	check("store back: made-up history dropped locally", dkLen(L.MKT) == 0 and L.MKT.noFill == true and L.MKT.filled == nil)
	-- outage on a follower: keeps the last shared prices, then steps itself after STALE s, then follows again
	local s2 = newStore()
	local R = server(s2, "R", T0)
	R.sm:Tick(T0)
	local F = server(s2, "F", T0 + 1)
	F.sm:Tick(T0 + 1)
	s2.fail = true
	tick(F, T0 + 30)
	check("follower outage: still following at first", F.sm.mode == "follow")
	tick(F, T0 + 1 + SMod.STALE + 5)
	check("follower outage: steps itself after STALE s", F.sm.mode == "local" and F.sm:Steps())
	check("follower outage: keeps its real history (no back-fill)", dkLen(F.MKT) == 0)
	check("follower outage: never writes", F.v.sets == 0)
	s2.fail = false
	tick(R, T0 + 1 + SMod.STALE + 6) -- runner renews meanwhile (its writes failed too, so lease refreshed now)
	tick(F, T0 + 1 + SMod.STALE + 30)
	check("follower outage over: follows again", F.sm.mode == "follow" and samePx(F.MKT, R.MKT), F.sm.mode)
	-- runner write failures: it keeps running, warns, and nothing crashes
	s2.fail = true
	local w0 = #R.warns
	check("runner write failure doesn't error", pcall(function()
		tick(R, T0 + 1000)
	end) and R.sm.mode == "run" and #R.warns > w0)
	s2.fail = false
	-- DataStore throwing odd values
	local odd = { GetAsync = function()
		return 42
	end, UpdateAsync = function()
		error({ weird = true })
	end }
	local Wd = { MKT = newMKT(T0) }
	Wd.sm = SMod.new({ MKT = Wd.MKT, ds = odd, id = "W" })
	check("odd store: no error, local fallback", pcall(function()
		Wd.sm:Tick(T0)
	end) and Wd.sm.mode == "local" and dkLen(Wd.MKT) == Market.DFILL)
end

-- ---------- request budget ----------
do
	local s = newStore()
	local budget = 0
	local Bd = server(s, "Bd", T0, function(kind)
		check("budget kinds are Roblox enum names", kind == "GetAsync" or kind == "UpdateAsync", kind)
		return budget
	end)
	Bd.sm:Tick(T0)
	check("no GetAsync budget: no request made, still waiting", s.gets == 0 and Bd.sm.mode == "init" and not Bd.sm:Steps())
	local Bz = server(newStore(), "Bz", T0, function()
		return 0
	end)
	for i = 1, 6 do
		Bz.sm:Tick(T0 + i * 10)
	end
	check("budget never comes: local market after a minute", Bz.sm.mode == "local" and dkLen(Bz.MKT) == Market.DFILL)
	budget = 5
	Bd.sm:Tick(T0 + 1)
	check("budget back: market taken", Bd.sm.mode == "run")
	budget = 0
	local s0 = s.sets
	tick(Bd, T0 + 100)
	check("no UpdateAsync budget: write skipped", s.sets == s0)
	budget = 5
	tick(Bd, T0 + 110)
	check("budget back: write goes out", s.sets == s0 + 1)
	local Be = server(s, "Be", T0, function()
		error("no enum")
	end)
	check("a budget call that errors doesn't block", pcall(function()
		Be.sm:Tick(T0 + 111)
	end) and Be.sm.mode == "follow")
end

-- ---------- RPL rally and world-event factor across servers ----------
do
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	local F = server(s, "F", T0)
	F.sm:Tick(T0)
	Market.RplGo(R.MKT, T0, T0)
	local p0 = R.MKT.px.RPL
	tick(R, T0 + 60) -- rally a minute in
	check("runner rally moves RPL", R.MKT.px.RPL > p0 * 10)
	check("runner writes faster during the rally", R.sm:period(T0 + 60) == SMod.FAST)
	F.sm.lastR = -math.huge
	tick(F, T0 + 61)
	check("follower copies the rally price, not its own", math.abs(F.MKT.px.RPL / R.MKT.px.RPL - 1) < 1e-6)
	check("follower knows the rally (Rally attribute)", Market.RplOn(F.MKT, T0 + 61) and F.MKT.xb2.t0 == T0)
	-- the runner vanishes mid-rally; F takes over and the rally carries on without doubling
	local t = T0 + 60 + SMod.LEASE + 1
	F.sm.lastR = -math.huge
	F.sm:Tick(t)
	check("follower takes the market mid-rally", F.sm.mode == "run")
	local before, lf = F.MKT.px.RPL, F.MKT.xb2.lf
	Market.RplStep(F.MKT, t)
	local want = before * Market.RplF({ t0 = T0 }, t) / lf
	check("rally continues from the stored factor (no double)", math.abs(F.MKT.px.RPL / want - 1) < 1e-9)
	-- a follower's own WMD rally is kept until the runner's record has it
	local s2 = newStore()
	local R2 = server(s2, "R2", T0)
	R2.sm:Tick(T0)
	local F2 = server(s2, "F2", T0)
	F2.sm:Tick(T0)
	Market.RplGo(F2.MKT, T0 + 5, T0 + 5)
	tick(R2, T0 + 20)
	F2.sm.lastR = -math.huge
	tick(F2, T0 + 21)
	check("follower's fresh rally survives a record without one", Market.RplOn(F2.MKT, T0 + 21))
	tick(R2, T0 + 120)
	F2.sm.lastR = -math.huge
	tick(F2, T0 + 121)
	check("…but not forever (runner never adopted it)", F2.MKT.xb2 == nil)
end

-- ---------- a follower's fresh rally vs. an old ended rally in the record ----------
do
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	Market.RplGo(R.MKT, T0, T0) -- an earlier rally, long over by T0 + 1000
	for t = T0 + 10, T0 + 320, 10 do
		Market.RplStep(R.MKT, t)
	end
	check("runner's old rally ended", R.MKT.xb2 and R.MKT.xb2["end"] == true)
	R.sm.lastW = -math.huge
	tick(R, T0 + 1000)
	check("record carries the old ended rally", s.val.xb2 and s.val.xb2.e == true and s.val.xb2.t0 == T0)
	local F = server(s, "F", T0 + 1000)
	F.sm:Tick(T0 + 1000)
	Market.RplGo(F.MKT, T0 + 1005, T0 + 1005) -- WMD on the follower
	R.sm.lastW = -math.huge
	tick(R, T0 + 1010) -- the runner's record still has the old one
	F.sm.lastR = -math.huge
	tick(F, T0 + 1011)
	check("follower's new rally isn't overwritten by an old ended one", Market.RplOn(F.MKT, T0 + 1011) and F.MKT.xb2.t0 == T0 + 1005, F.MKT.xb2 and F.MKT.xb2.t0)
	-- the runner adopts it: the record's rally (same t0) is taken
	Market.RplGo(R.MKT, T0 + 1015, T0 + 1005)
	R.sm.lastW = -math.huge
	tick(R, T0 + 1020)
	F.sm.lastR = -math.huge
	tick(F, T0 + 1021)
	check("the runner's copy (t0 >= mine) is taken", F.MKT.xb2.t0 == T0 + 1005 and math.abs(F.MKT.xb2.lf - R.MKT.xb2.lf) < 1e-9 and F.MKT.xb2.lf > 1)
	-- a follower with no running rally takes the record's ended one as before
	local G = server(s, "G", T0 + 1022)
	G.sm:Tick(T0 + 1022)
	check("no rally here: the record's rally is copied", G.MKT.xb2 and G.MKT.xb2.t0 == T0 + 1005)
	-- the runner never adopts it: after a minute the record's (old) rally wins
	local s2 = newStore()
	local R2 = server(s2, "R2", T0)
	R2.sm:Tick(T0)
	R2.MKT.xb2 = { t0 = T0 - 1000, lf = 1, ["end"] = true }
	local F2 = server(s2, "F2", T0)
	F2.sm:Tick(T0)
	Market.RplGo(F2.MKT, T0 + 5, T0 + 5)
	R2.sm.lastW = -math.huge
	tick(R2, T0 + 80)
	F2.sm.lastR = -math.huge
	tick(F2, T0 + 81)
	check("…but only for a minute", F2.MKT.xb2 and F2.MKT.xb2.t0 == T0 - 1000)
	-- a rally running on the runner (it refused ours) is taken at once
	local s3 = newStore()
	local R3 = server(s3, "R3", T0)
	R3.sm:Tick(T0)
	Market.RplGo(R3.MKT, T0, T0)
	local F3 = server(s3, "F3", T0)
	F3.sm:Tick(T0)
	Market.RplGo(F3.MKT, T0 + 10, T0 + 10)
	R3.sm.lastW = -math.huge
	tick(R3, T0 + 20)
	F3.sm.lastR = -math.huge
	tick(F3, T0 + 21)
	check("the runner's own running rally wins over ours", F3.MKT.xb2.t0 == T0)
end

-- ---------- a kept rally of our own restarts its factor on the record's prices ----------
do
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	Market.RplGo(R.MKT, T0 + 5, T0 + 5) -- WMD on the runner, not written yet
	Market.RplStep(R.MKT, T0 + 30)
	check("own rally: stepped (lf > 1)", R.MKT.xb2.lf > 1)
	-- another server holds a fresh lease: R's write is refused and it adopts the record (no rally there), keeping its own
	s.val.lease = { id = "B", t = T0 + 30 }
	s.ver += 1
	R.sm.lastW = -math.huge
	R.sm:Tick(T0 + 31)
	check("own rally: demoted, rally kept", R.sm.mode == "follow" and R.MKT.xb2.t0 == T0 + 5)
	check("own rally: factor restarts at 1 on the record's price", R.MKT.xb2.lf == 1 and R.MKT.px.RPL == SMod.Clean(s.val, T0 + 31).px.RPL)
	-- B vanishes; R re-claims mid-rally and its next step applies the whole factor to the stored price
	local t = T0 + 5 + 59 -- still inside the minute a rally of our own is kept; B's lease is backdated so it has expired
	s.val.lease = { id = "B", t = t - SMod.LEASE - 1 }
	s.ver += 1
	R.sm.lastR = -math.huge
	R.sm:Tick(t)
	check("own rally: re-claimed mid-rally", R.sm.mode == "run" and R.MKT.xb2.t0 == T0 + 5 and R.MKT.xb2.lf == 1)
	local before = R.MKT.px.RPL
	Market.RplStep(R.MKT, t)
	local want = math.max(Market.ByS.RPL.p0 * 0.05, before * Market.RplF({ t0 = T0 + 5 }, t))
	check("own rally: re-claim keeps the full rally (RPL not dropped by lf)", math.abs(R.MKT.px.RPL / want - 1) < 1e-9 and R.MKT.px.RPL > before, R.MKT.px.RPL / before)
end

-- ---------- world-event factor: applied once, by the runner ----------
do
	local s = newStore()
	local R = server(s, "R", T0)
	R.sm:Tick(T0)
	local F = server(s, "F", T0)
	F.sm:Tick(T0)
	local wev = function()
		return { sec = "tech", f = 1.2 }
	end
	local calls = 0
	local fwev = function()
		calls += 1
		return { sec = "tech", f = 1.2 }
	end
	tick(R, T0 + 10, wev)
	check("runner applies the event rally", R.MKT.evx and R.MKT.evx.lf == 1.2 and R.MKT.px.LUMN > Market.ByS.LUMN.p0 * 1.1)
	tick(R, T0 + 30, wev)
	F.sm.lastR = -math.huge
	tick(F, T0 + 31, fwev)
	check("follower doesn't step the event rally itself", calls == 0)
	check("follower has the runner's price (factor once)", samePx(F.MKT, R.MKT) and F.MKT.evx.lf == 1.2)
end

-- ---------- record size ----------
do
	local MK = newMKT(T0)
	MK.noFill = nil
	Market.Hist(MK)
	for _ = 1, 10 do
		Market.DClose(MK)
	end
	local rec = SMod.Pack(MK, { id = string.rep("j", 36), t = T0 }, 1, T0, { "a", "b" })
	local n = 0
	local function walk(v)
		if type(v) == "table" then
			for k, x in pairs(v) do
				n += #tostring(k) + 4
				walk(x)
			end
		else
			n += #tostring(v) + 2
		end
	end
	walk(rec)
	check("a full record (65 days x every asset) is small", n < 200000 and #Market.Dec(rec.dk.LUMN) == Market.DKEEP, n)
	check("filled history is never packed", (function()
		MK.filled = true
		return SMod.Pack(MK, nil, 1, T0, {}).dk.LUMN == ""
	end)())
	check("pack -> clean round trip", (function()
		MK.filled = nil
		local r = SMod.Clean(SMod.Pack(MK, nil, 1, T0, {}), T0)
		return #r.dk.LUMN == Market.DKEEP and math.abs(r.px.LUMN / MK.px.LUMN - 1) < 1e-7
	end)())
end


-- wave 17: dev market event (web dvm) through the lease path: a follower queues it in the record (dvq), the runner applies it once
-- on its next write and stores dv; followers adopt dv; a stop from the follower undoes it
do
	local st = newStore()
	local now = 1.9e9
	local A = server(st, "A", now)
	tick(A, now)
	local B = server(st, "B", now + 1)
	tick(B, now + 1)
	check("dvm: A runs, B follows", A.sm.mode == "run" and B.sm.mode == "follow", A.sm.mode .. "/" .. B.sm.mode)
	local q = Market.DvmReq("b", "MRC", 100, 5, now + 2)
	q.id = "q1"
	local ok, how = B.sm:DevMkt(q)
	check("dvm: follower queues", ok and how == "queued" and st.val.dvq and st.val.dvq.id == "q1")
	local px0 = A.MKT.px.MRC
	for k = 1, 8 do
		tick(A, now + 2 + k * 15)
	end
	check("dvm: runner applied and stored dv, dvq cleared", A.MKT.dv ~= nil and st.val.dv ~= nil and st.val.dvq == nil)
	check("dvm: MRC boomed", A.MKT.px.MRC > px0 * 1.5, A.MKT.px.MRC / px0)
	for k = 1, 8 do
		tick(B, now + 130 + k * 15)
	end
	check("dvm: follower adopted dv", B.MKT.dv ~= nil and B.MKT.dv.s == "MRC")
	local ok2, how2 = A.sm:DevMkt({ stop = true, t0 = now + 300, id = "q2" })
	check("dvm: runner stops at once", ok2 and how2 == "now" and A.MKT.dv == nil)
	check("dvm: same id never applied twice", A.sm:dvApply({ stop = true, id = "q2" }) == false)
	local raw = SMod.Clean({ v = SMod.VER, px = {}, dv = { t0 = now, dur = 300, d = 1, z = 5000, s = "*", lf = 2 } }, now)
	check("dvm: Clean caps a hostile record", raw and raw.dv and raw.dv.z == 100, raw and raw.dv and raw.dv.z)
end

print(("test_sharedmarket: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

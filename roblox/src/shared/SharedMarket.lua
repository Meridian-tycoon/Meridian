-- One stock market for every Roblox server (Mark 2026-12-18), like the web's shared world/mkt (prices, mkwPublish / mkwListen
-- 6665-6690) and world/mkh (daily candles, mkhPublish / mkhListen). The web's master world is the developer's save; here it is
-- whichever server holds the market LEASE.
--
-- Record: DataStore "meridia_market_v1", key "m" (one key, ~100 KB: prices, opens, today's candle, 65 closed days per asset as
-- Market.Enc strings). Every write is an UpdateAsync, so two servers can never overwrite each other.
--   { v = 1, day, seq, ut, lease = {id = JobId, t = os.time of last renewal}, px = {SYM = n}, open = {SYM = n},
--     dd = {SYM = {o, h, l}}, dk = {SYM = "o,h,l,c;..."}, evx = {sec, lf}, xb2 = {t0, lf, e}, nw = {news lines} }
--
-- Modes (SM.mode):
--   "init"   before the first read.
--   "run"    this server holds the lease: it alone runs Market.Step / WevStep / RplStep / DTick / DayStep (DClose) on MKT and writes
--            the record (every WRITE s, FAST s during an RPL rally, at once when a day closes). Each write renews the lease.
--   "follow" another server holds the lease: this server never steps the market; every READ s it reads the record and copies
--            px / open / dd / dk / day / evx / xb2 into its own MKT (in place, so MKT.px users keep their table), so prices, the
--            ReplicatedStorage.Market attributes and the exchange dashboard candles are the same everywhere. If the lease is not
--            renewed for LEASE s (runner shut down or crashed) a follower takes it over with an UpdateAsync.
--   "local"  the DataStore could not be read: the server runs its own market exactly as before this module (Market.Hist back-fill
--            included when it never reached the store, so a failure never blanks the market) and keeps retrying the read.
-- No made-up history: a new shared market starts from the current prices and an empty candle list that fills one real day at a time
-- (MKT.noFill stops Market.Hist from back-filling). The back-fill (MKT.filled) is only used in "local" mode and is never written.
-- Day close is idempotent: the record's day is adopted on takeover, Market.DayStep only closes when the clock's day is later, and a
-- write is refused when the stored day is later than ours (or someone else holds a fresh lease).
-- Pure Luau: the DataStore, the server id and the request budget are injected, so roblox/tools/test_sharedmarket.luau runs it headless.
local Market = script and require(script.Parent:WaitForChild("Market")) or require("./Market")

local S = {}
S.KEY = "m"
S.VER = 1
S.LEASE = 90 -- s without a renewal before another server may take the market over
S.WRITE = 20 -- runner writes (and renews the lease) this often
S.FAST = 15 -- during an RPL rally (web mkwPublish: 15 s during an XRP boom, else 30 s)
S.READ = 20 -- followers read this often
S.STALE = 180 -- a follower with no good read for this long steps the market itself (web mkwFresh: 3 minutes)
S.RETRY = 300 -- a server that never reached the store retries this often
S.BAND = { 0.05, 1e6 } -- prices read back are clamped to p0 x this band (the walk floors at 5%; RPL rallies reach 1000x)
S.NEWS = 10 -- news lines carried to followers per write
S.SKEW = 600 -- a lease renewal up to this far ahead of our clock is held (clamped to now); further ahead is junk (free)

local function fin(x)
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end
local function band(x, a)
	if not fin(x) or x <= 0 then
		return nil
	end
	return math.clamp(x, a.p0 * S.BAND[1], a.p0 * S.BAND[2])
end
local function r8(x)
	return tonumber(("%.8g"):format(x))
end

-- Validates a stored record. Returns nil (missing / unreadable: treated as no record), {future = true} (written by a newer build:
-- never overwritten) or a clean copy with every asset filled in and rec.stale set when it must not be followed
-- (no valid day, day older than yesterday, or not written for over a day).
function S.Clean(raw, now)
	if type(raw) ~= "table" then
		return nil
	end
	if raw.v ~= S.VER then
		if fin(raw.v) and raw.v > S.VER then
			return { future = true }
		end
		return nil
	end
	local today = Market.DayOf(now)
	local r = { px = {}, open = {}, dd = {}, dk = {}, nw = {} }
	r.seq = fin(raw.seq) and raw.seq >= 0 and math.floor(raw.seq) or 0
	r.ut = fin(raw.ut) and raw.ut or 0
	if fin(raw.day) and raw.day == math.floor(raw.day) and raw.day > 0 and raw.day <= today + 1 then
		r.day = raw.day
	end
	r.stale = r.day == nil or r.day < today - 1 or now - r.ut > 86400 or r.ut > now + 3600
	local l = raw.lease
	-- a renewal time up to S.SKEW s ahead of our clock (the holder's clock runs fast) counts as renewed now: the lease is held, not
	-- free, so two servers with skewed clocks don't take the market from each other in turn. Further ahead is junk and dropped (the
	-- lease is free), so a crashed runner with a far-fast clock can't block a takeover for skew + LEASE s.
	if type(l) == "table" and type(l.id) == "string" and #l.id > 0 and #l.id <= 100 and fin(l.t) and l.t <= now + S.SKEW then
		r.lease = { id = l.id, t = math.min(l.t, now) }
	end
	local px, op, dd, dk = type(raw.px) == "table" and raw.px or {}, type(raw.open) == "table" and raw.open or {}, type(raw.dd) == "table" and raw.dd or {}, type(raw.dk) == "table" and raw.dk or {}
	for _, a in ipairs(Market.ASSETS) do
		local p = band(px[a.s], a) or a.p0
		local o = band(op[a.s], a) or p
		r.px[a.s], r.open[a.s] = p, o
		local t = type(dd[a.s]) == "table" and dd[a.s] or {}
		local to = band(t.o, a) or o
		r.dd[a.s] = { o = to, h = math.max(band(t.h, a) or to, to), l = math.min(band(t.l, a) or to, to) }
		local list = {}
		for _, c in ipairs(type(dk[a.s]) == "string" and Market.Dec(dk[a.s]) or {}) do
			local co, ch, cl, cc = band(c.o, a), band(c.h, a), band(c.l, a), band(c.c, a)
			if co and ch and cl and cc then
				table.insert(list, { o = co, h = math.max(ch, co, cc), l = math.min(cl, co, cc), c = cc })
			end
		end
		while #list > Market.DKEEP do
			table.remove(list, 1)
		end
		r.dk[a.s] = list
	end
	local e = raw.evx
	if type(e) == "table" and type(e.sec) == "string" and fin(e.lf) and e.lf >= 1 and e.lf <= 1.25 then
		r.evx = { sec = e.sec, lf = e.lf }
	end
	if fin(raw.wwx) then
		r.wwx = raw.wwx
	end
	for _, k in ipairs({ "dv", "dvq" }) do -- dev market event (web m.dv) and a pending start / stop from a non-runner (dvq)
		local v = raw[k]
		if type(v) == "table" and fin(v.t0) and (v.stop == true or (fin(v.dur) and fin(v.z) and (v.d == 1 or v.d == -1) and type(v.s) == "string")) then
			local q = v.stop == true and { stop = true, t0 = v.t0 } or Market.DvmReq(v.d, v.s, v.z * 100, v.dur / 60, v.t0)
			if q then
				q.lf = k == "dv" and fin(v.lf) and v.lf > 0 and v.lf or 1
				q.id = type(v.id) == "string" and v.id:sub(1, 64) or nil
				r[k] = q
			end
		end
	end
	local b = raw.xb2
	if type(b) == "table" and fin(b.t0) and b.t0 <= now + 30 and fin(b.lf) and b.lf >= 1 and b.lf <= Market.XRPB.peak + 1 then
		r.xb2 = { t0 = b.t0, lf = b.lf, ["end"] = b.e == true or nil }
	end
	for i, s in ipairs(type(raw.nw) == "table" and raw.nw or {}) do
		if i > S.NEWS then
			break
		end
		if type(s) == "string" then
			table.insert(r.nw, s:sub(1, 200))
		end
	end
	return r
end

-- The record to store, from a market table (MKT or a cleaned record). History made up by Market.Hist (MK.filled) is never stored.
function S.Pack(MK, lease, seq, now, news)
	local rec = { v = S.VER, day = MK.day, seq = seq, ut = now, lease = lease, px = {}, open = {}, dd = {}, dk = {}, nw = {} }
	for _, a in ipairs(Market.ASSETS) do
		local p = MK.px[a.s] or a.p0
		rec.px[a.s] = r8(p)
		rec.open[a.s] = r8((MK.open or {})[a.s] or p)
		local t = (MK.dd or {})[a.s]
		rec.dd[a.s] = t and { o = r8(t.o), h = r8(t.h), l = r8(t.l) } or { o = rec.px[a.s], h = rec.px[a.s], l = rec.px[a.s] }
		rec.dk[a.s] = MK.filled and "" or Market.Enc((MK.dk or {})[a.s] or {})
	end
	if type(MK.evx) == "table" then
		rec.evx = { sec = MK.evx.sec, lf = MK.evx.lf }
	end
	rec.wwx = tonumber(MK.wwx) -- World War crash applied (Shared/WWar.lua, Market.WwStep)
	if type(MK.dv) == "table" then
		rec.dv = { t0 = MK.dv.t0, dur = MK.dv.dur, d = MK.dv.d, z = MK.dv.z, s = MK.dv.s, lf = MK.dv.lf or 1 }
	end
	if type(MK.xb2) == "table" then
		rec.xb2 = { t0 = MK.xb2.t0, lf = MK.xb2.lf or 1, e = MK.xb2["end"] == true }
	end
	for i, s in ipairs(news or {}) do
		if i > S.NEWS then
			break
		end
		rec.nw[i] = s
	end
	return rec
end

local SM = {}
SM.__index = SM

-- o = { MKT, ds (a DataStore or nil), id (this server's JobId), budget (function(kind) -> requests left, or nil), warn (function) }
function S.new(o)
	return setmetatable({
		MKT = o.MKT,
		ds = o.ds,
		id = o.id,
		budget = o.budget,
		http = o.http, -- function(url) -> body (yields; errors when HttpService is off), nil = no live prices
		decode = o.decode, -- function(body) -> table
		spawn = o.spawn or function(f) f() end,
		lastL = -math.huge, -- last live-price fetch
		warn = o.warn or function() end,
		mode = "init",
		lastR = -math.huge, -- last read attempt
		okR = -math.huge, -- last good read
		lastW = -math.huge, -- last write attempt
		rseq = -1, -- seq of the last record adopted or written
		rday = nil, -- its day (a follower never goes back in day)
		wday = nil, -- day of the last good write (a day close forces a write)
		news = {}, -- runner: lines for the followers, sent with the next write
		writes = 0,
	}, SM)
end

-- true when this server moves the prices itself (lease holder, or the DataStore is unreachable)
function SM:Steps()
	return self.mode == "run" or self.mode == "local"
end

-- runner: news lines (Market.Step shocks, RPL cool-off) to show on the other servers too
function SM:Queue(lines)
	if self.mode ~= "run" then
		return
	end
	for _, s in ipairs(lines or {}) do
		table.insert(self.news, s)
	end
	while #self.news > S.NEWS do
		table.remove(self.news, 1)
	end
end

function SM:period(now)
	return Market.RplOn(self.MKT, now) and S.FAST or S.WRITE
end

function SM:hasBudget(kind)
	if not self.budget then
		return true
	end
	local ok, n = pcall(self.budget, kind)
	return not ok or type(n) ~= "number" or n >= 1
end

-- the DataStore could not be reached: the old per-server market (with Market.Hist back-fill if nothing real was ever adopted)
function SM:fallback(now)
	local MK = self.MKT
	self.mode = "local"
	self.lastR = now
	if self.rseq < 0 then
		self.filled = true
		MK.noFill = nil
		MK.filled = true
		Market.Hist(MK)
	end
	return true
end

-- copies a cleaned record into MKT (in place). force = takeover / demotion (any valid record); else only newer, fresh records.
-- Returns true when the closed candles or opens may have changed (resend Days / Open attributes), plus the news lines to log.
function SM:adopt(rec, now, force)
	local MK = self.MKT
	if not force then
		-- a new lease holder may restart seq (record deleted by hand), so a changed holder is always new
		local newer = rec.seq > self.rseq or (rec.lease and rec.lease.id ~= self.rlease)
		if rec.stale or (self.rday and rec.day and rec.day < self.rday) or not newer then
			return false, {}
		end
	end
	-- resend the Days / Open attributes on a new day, a takeover / demotion (force: after a split brain the record's candles can
	-- differ on the same day) or whenever the stored candles or opens differ from ours
	local dayCh = self.rseq < 0 or self.filled or force or rec.day ~= MK.day
	for _, a in ipairs(dayCh and {} or Market.ASSETS) do
		if (MK.open or {})[a.s] ~= rec.open[a.s] or Market.Enc((MK.dk or {})[a.s] or {}) ~= Market.Enc(rec.dk[a.s]) then
			dayCh = true
			break
		end
	end
	MK.px, MK.open, MK.dd, MK.dk, MK.hist = MK.px or {}, MK.open or {}, MK.dd or {}, MK.dk or {}, MK.hist or {}
	for _, a in ipairs(Market.ASSETS) do
		MK.px[a.s] = rec.px[a.s]
		MK.open[a.s] = rec.open[a.s]
		local t = rec.dd[a.s]
		MK.dd[a.s] = { o = t.o, h = t.h, l = t.l }
		MK.dk[a.s] = rec.dk[a.s]
		local h = MK.hist[a.s] or {}
		table.insert(h, rec.px[a.s])
		while #h > 60 do
			table.remove(h, 1)
		end
		MK.hist[a.s] = h
	end
	if rec.day then
		MK.day = rec.day
	end
	MK.evx = rec.evx and { sec = rec.evx.sec, lf = rec.evx.lf } or nil
	MK.wwx = rec.wwx
	MK.dv = rec.dv and table.clone(rec.dv) or nil
	-- a rally this server just started (WMD here) is kept until the runner's record carries it (MessagingService "meridia_rpl"),
	-- also when the record still holds an older, ended rally; for a minute at most, and never against a rally running there
	local mine, rb = MK.xb2, rec.xb2
	local keep = mine and Market.RplOn(MK, now) and now - mine.t0 < 60
	if keep and rb and (rb.t0 >= mine.t0 or Market.RplOn({ xb2 = rb }, now)) then
		keep = false
	end
	if not keep then
		MK.xb2 = rb and { t0 = rb.t0, lf = rb.lf, ["end"] = rb["end"] } or nil
	else
		-- the prices just copied don't carry our rally factor: the next RplStep must apply all of it, not divide ours out
		mine.lf = 1
	end
	MK.noFill, MK.filled, self.filled = true, nil, nil
	self.rseq = rec.seq
	self.rlease = rec.lease and rec.lease.id or nil
	self.rday = MK.day
	return dayCh, force and {} or rec.nw
end

-- takes the lease (free or expired). Returns like adopt.
function SM:claim(now)
	if not self:hasBudget("UpdateAsync") then
		return false, {}
	end
	local MK, other, future = self.MKT, nil, false
	local ok, res = pcall(function()
		return self.ds:UpdateAsync(S.KEY, function(old)
			local o = S.Clean(old, now)
			other, future = nil, false
			if self.closing then -- Release ran while this claim was in flight: never take the lease on the way out
				return nil
			end
			if o and o.future then
				future = true
				return nil
			end
			if o and o.lease and o.lease.id ~= self.id and now - o.lease.t < S.LEASE then
				other = o
				return nil
			end
			local base = o or MK
			if o and o.day == nil then
				o.day = MK.day
			end
			if o and self.rday and o.day < self.rday then
				o.day = self.rday
			end
			return S.Pack(base, { id = self.id, t = now }, (o and o.seq or math.max(0, self.rseq)) + 1, now, {})
		end)
	end)
	self.lastW = now
	if self.closing then -- the claim landed just before Release: free the lease again, keeping the stored market (not our MKT)
		if ok and type(res) == "table" and type(res.lease) == "table" and res.lease.id == self.id then
			pcall(self.free, self)
		end
		self.mode = "follow"
		return false, {}
	end
	if not ok then
		self.warn("market claim failed: " .. tostring(res))
		if self.mode == "init" then
			return self:fallback(now), {}
		end
		return false, {}
	end
	if future then
		self.mode = "local"
		return self.rseq < 0 and self:fallback(now) or false, {}
	end
	if other then
		self.mode = "follow"
		return self:adopt(other, now, true)
	end
	local rec = S.Clean(res, now)
	if not rec or rec.future or not rec.lease or rec.lease.id ~= self.id then
		if self.mode == "init" then
			return self:fallback(now), {}
		end
		return false, {}
	end
	self.mode = "run"
	self.writes += 1
	local ch = self:adopt(rec, now, true)
	self.wday = self.MKT.day
	self.news = {}
	return ch, {}
end

-- drops this server's lease from the record and keeps everything else as stored (prices, candles, day, seq). Used when a claim
-- commits after Release: this server's MKT may be its boot state (p0 prices, no day), so it must never be packed over the record.
-- The transform only reads its argument; another server's lease (or no lease) cancels it.
function SM:free()
	if not self:hasBudget("UpdateAsync") then
		return false
	end
	local id = self.id
	local ok, err = pcall(function()
		self.ds:UpdateAsync(S.KEY, function(old)
			if type(old) ~= "table" or type(old.lease) ~= "table" or old.lease.id ~= id then
				return nil
			end
			local rec = table.clone(old)
			rec.lease = nil
			return rec
		end)
	end)
	if not ok then
		self.warn("market lease release failed: " .. tostring(err))
	end
	return ok
end

-- runner: stores MKT (renewing the lease). Gives up the market if someone else holds a fresh lease or the stored day is later.
function SM:write(now, lease)
	if not self:hasBudget("UpdateAsync") then
		return false, {}
	end
	local MK, other, seq, quit = self.MKT, nil, nil, false
	local ok, err = pcall(function()
		self.ds:UpdateAsync(S.KEY, function(old)
			local o = S.Clean(old, now)
			other, quit = nil, false
			if self.closing and lease then -- a loop write still in flight when Release ran: don't store the lease again
				quit = true
				return nil
			end
			if o and o.future then
				other = o
				return nil
			end
			if o and o.lease and o.lease.id ~= self.id and now - o.lease.t < S.LEASE then
				other = o
				return nil
			end
			if o and o.day and MK.day and o.day > MK.day then
				other = o
				return nil
			end
			if o and o.dvq then
				self:dvApply(o.dvq)
			end
			seq = (o and o.seq or self.rseq) + 1
			return S.Pack(MK, lease, seq, now, self.news)
		end)
	end)
	self.lastW = now
	if not ok then
		self.warn("market write failed: " .. tostring(err))
		return false, {}
	end
	if quit then
		self.mode = "follow"
		return false, {}
	end
	if other then
		self.news = {}
		if other.future then
			self.mode = "local"
			return false, {}
		end
		self.mode = "follow"
		return self:adopt(other, now, true)
	end
	self.writes += 1
	self.news = {}
	self.rseq, self.rday, self.wday, self.rlease = seq, MK.day, MK.day, lease and lease.id or nil
	if self.closing and lease then -- this write landed just before Release's: free the lease again
		return self:write(now, nil)
	end
	return false, {}
end

-- a read came back: follow the holder, or take the market if the lease is free or expired
function SM:onRead(raw, now)
	local rec = S.Clean(raw, now)
	if rec and rec.future then
		self.mode = "local"
		return self.rseq < 0 and self:fallback(now) or false, {}
	end
	if not rec or not rec.lease or now - rec.lease.t >= S.LEASE or rec.lease.id == self.id then
		return self:claim(now)
	end
	if rec.stale then -- a live lease on a stale record (runner's clock is off): don't copy it, keep a market of our own
		if self.mode ~= "local" then
			self.mode = "local"
			return self.rseq < 0 and self:fallback(now) or false, {}
		end
		return false, {}
	end
	self.mode = "follow"
	return self:adopt(rec, now, false)
end

-- returns ok, the stored value; ok is nil (not false) when the read was skipped for lack of request budget
function SM:get(now)
	if not self:hasBudget("GetAsync") then
		return nil
	end
	self.lastR = now
	local ok, raw = pcall(function()
		return self.ds:GetAsync(S.KEY)
	end)
	if ok then
		self.okR = now
	else
		self.warn("market read failed: " .. tostring(raw))
	end
	return ok, raw
end

function SM:tick(now)
	local mode = self.mode
	if mode == "init" then
		local ok, raw = self:get(now)
		if ok == nil then -- no budget yet: try again next tick (a minute at most, then the local market)
			self.skips = (self.skips or 0) + 1
			if self.skips >= 6 then
				return self:fallback(now), {}
			end
			return false, {}
		elseif not ok then
			return self:fallback(now), {}
		end
		return self:onRead(raw, now)
	end
	if mode == "run" then
		if self.MKT.day == self.wday and now - self.lastW < self:period(now) then
			return false, {}
		end
		return self:write(now, { id = self.id, t = now })
	end
	local per = self.filled and S.RETRY or mode == "follow" and S.READ or S.WRITE
	if now - self.lastR < per then
		return false, {}
	end
	local ok, raw = self:get(now)
	if ok == nil then
		return false, {}
	elseif not ok then
		if mode == "follow" and now - self.okR >= S.STALE then
			self.mode = "local" -- the runner may be fine, but this server can't see it: keep the prices moving
		end
		return false, {}
	end
	return self:onRead(raw, now)
end

-- Call every market tick (after the runner's Step / DayStep). Never errors. Returns (resend the Days / Open attributes, news lines
-- from the runner to log here). No DataStore (Studio without API access): the old per-server market from the first call on.
function SM:Tick(now)
	if self.closing then -- shutting down (Release): no read, no claim, no write
		return false, {}
	end
	if not self.ds then
		if self.mode == "init" then
			return self:fallback(now), {}
		end
		return false, {}
	end
	local ok, ch, news = pcall(self.tick, self, now)
	if not ok then
		self.warn("market sync error: " .. tostring(ch))
		if self.mode == "init" then
			local ok2 = pcall(self.fallback, self, now)
			return ok2, {}
		end
		return false, {}
	end
	return ch == true, type(news) == "table" and news or {}
end

-- The 10 s market tick (Main.server.lua), in web mktStep order. Only the lease holder (or a server on its local fallback) moves the
-- prices and candles: Market.Step, the world-event sector rally (wev(now) = Bazaar.WevStk: the same week factor on every server),
-- the RPL rally, DTick and DayStep. Then the DataStore sync. Returns the news lines to log here and whether to resend the Days / Open
-- attributes.
function SM:Run(now, wev)
	local MK, news, all = self.MKT, {}, false
	if self.closing then
		return news, false
	end
	if self:Steps() then
		news = Market.Step(MK.px, MK.hist, MK) -- MK: the pull to p0 leaves the event / rally factor out
		Market.WevStep(MK, now, wev and wev(now)) -- web wevMk, before the RPL step like web mktStep
		Market.WwStep(MK, Market.WW) -- web wwarStocks: the shared World War crash / armistice bounce, once each
		local dvEnd = Market.DvmStep(MK, now) -- web dvmStep, after the rally like web mktStep
		if dvEnd then
			table.insert(news, dvEnd)
		end
		local cool = Market.RplStep(MK, now)
		local h = MK.hist[Market.XRPB.sym]
		if h and #h > 0 then
			h[#h] = MK.px[Market.XRPB.sym]
		end
		if cool then
			table.insert(news, cool)
		end
		self:Live(now)
		S.LiveFix(MK, now)
		Market.DTick(MK)
		all = Market.DayStep(MK, now)
		self:Queue(news) -- the runner's news reaches the other servers with its next write
	end
	local sa, sn = self:Tick(now)
	for _, line in ipairs(sn) do
		table.insert(news, line)
	end
	return news, all or sa
end

-- ===== Live crypto prices (web mktLive, Mark 2026-12-19: match the web) =====
-- The server that moves the prices (lease holder, or a local fallback) fetches CoinGecko simple/price every S.LIVE s (web every(90000,
-- mktLive)). Each Roblox coin follows the real coin it stands for: same slot, start price and volatility as the web ASSETS coin
-- (Shared/Market.lua keeps the invented names). A live quote replaces the random walk for S.LFRESH s (web now-m.live<5*60000 &&
-- liveSet[sym]), then the coin walks on from there. The RPL rally factor and a dev event factor multiply the live quote like web
-- mktLive. The price goes out in the shared record, so every other server shows the same live price. A failed fetch, a bad body or
-- HttpService off changes nothing (simulation goes on).
S.LIVE, S.LFRESH = 90, 300
S.CG = { MRC = "bitcoin", ETR = "ethereum", SUNC = "solana", BXC = "binancecoin", RPL = "ripple", CRD = "cardano", PUP = "dogecoin", LTE = "litecoin" }
function S.LiveURL()
	local ids = {}
	for _, a in ipairs(Market.ASSETS) do
		if a.t == "c" and S.CG[a.s] then
			table.insert(ids, S.CG[a.s])
		end
	end
	return "https://api.coingecko.com/api/v3/simple/price?ids=" .. table.concat(ids, ",") .. "&vs_currencies=usd"
end
S.VOL = {}
for _, a in ipairs(Market.ASSETS) do
	S.VOL[a.s] = a.vol
end
-- j = decoded CoinGecko body. Stores the raw USD quotes (MK.lraw) and the time (MK.live); returns how many coins were set.
function S.LiveSet(MK, j, now)
	if type(j) ~= "table" then
		return 0
	end
	local raw, n = {}, 0
	for sym, id in pairs(S.CG) do
		local q = type(j[id]) == "table" and j[id].usd
		local cur = MK.px and MK.px[sym]
		-- sanity: a quote more than 3x away from the current price is a bad feed, not a move
		if fin(q) and q > 0 and q < 1e12 and not (fin(cur) and cur > 0 and (q > cur * 3 or q < cur / 3)) then
			raw[sym] = q
			n += 1
		end
	end
	if n > 0 then
		MK.lraw, MK.live = raw, now
		S.LiveFix(MK, now)
	end
	return n
end
-- after the random walk: a coin with a fresh live quote takes it (times the rally / dev factors); stale quotes are dropped
function S.LiveFix(MK, now)
	if type(MK.lraw) ~= "table" then
		return
	end
	if not fin(MK.live) or now - MK.live >= S.LFRESH or now < MK.live - S.SKEW then
		MK.lraw, MK.live = nil, nil
		return
	end
	if MK.lfx == now then
		return -- at most one move toward the live price per tick
	end
	MK.lfx = now
	local rb, dv = MK.xb2, MK.dv
	for sym, q in pairs(MK.lraw) do
		local p = q
		if sym == Market.XRPB.sym and type(rb) == "table" and not rb["end"] and fin(rb.lf) and rb.lf > 0 then
			p *= rb.lf
		end
		if type(dv) == "table" and (dv.s == "*" or dv.s == sym) and fin(dv.lf) and dv.lf > 0 then
			p *= dv.lf
		end
		-- no one-step jumps: move at most the random walk's largest normal step (web mktStep vol * 0.25) toward it
		local cur, k = MK.px[sym], (S.VOL[sym] or 0.05) * 0.25
		if fin(cur) and cur > 0 then
			p = math.clamp(p, cur * math.exp(-k), cur * math.exp(k))
		end
		MK.px[sym] = p
		local h = MK.hist and MK.hist[sym]
		if h and #h > 0 then
			h[#h] = p
		end
	end
end
-- the runner starts a fetch every S.LIVE s (in its own thread on Roblox); errors are swallowed
function SM:Live(now)
	if not self.http or now - self.lastL < S.LIVE then
		return
	end
	self.lastL = now
	self.spawn(function()
		local ok, body = pcall(self.http, S.LiveURL())
		if not ok or type(body) ~= "string" then
			return
		end
		local okj, j = pcall(self.decode, body)
		if okj and self:Steps() and not self.closing then
			S.LiveSet(self.MKT, j, now)
		end
	end)
end

-- the dev market event (web data-dev dvgo / dvstop). q = Market.DvmReq(...) or { stop = true }, with a unique id. Applied once per id.
function SM:dvApply(q)
	local MK = self.MKT
	if type(q) ~= "table" or (q.id and q.id == self.dvDone) then
		return false
	end
	self.dvDone = q.id
	Market.DvmStop(MK)
	if not q.stop then
		MK.dv = { t0 = q.t0, dur = q.dur, d = q.d, z = q.z, s = q.s, lf = 1 }
	end
	return true
end
-- from the dev's server: the runner applies it now; any other server leaves it in the record for the runner's next write (dvq)
function SM:DevMkt(q)
	if self:Steps() then
		return self:dvApply(q), "now"
	end
	if not self.ds or not self:hasBudget("UpdateAsync") then
		return false, "The shared market can't be reached right now"
	end
	local ok = pcall(function()
		self.ds:UpdateAsync(S.KEY, function(old)
			if type(old) ~= "table" then
				return nil
			end
			local rec = table.clone(old)
			rec.dvq = q.stop and { stop = true, t0 = q.t0, id = q.id } or { t0 = q.t0, dur = q.dur, d = q.d, z = q.z, s = q.s, id = q.id }
			return rec
		end)
	end)
	return ok, ok and "queued" or "The shared market can't be reached right now"
end

-- BindToClose: the runner stores the market one last time and frees the lease so another server takes over at once. From here on
-- (closing) Tick / Run do nothing on this server, so the market loop, still ticking during BindToClose, can't read the freed lease
-- and claim it back, and a loop write or claim already in flight can't store a lease (its transform sees closing and cancels).
function SM:Release(now)
	self.closing = true
	if self.mode ~= "run" or not self.ds then
		return
	end
	pcall(self.write, self, now, nil)
	self.mode = "follow"
end

-- the live server's instance: DataStore "meridia_market_v1", this server's JobId as the lease id
function S.Roblox(MKT)
	local DSS = game:GetService("DataStoreService")
	local ok, ds = pcall(function()
		return DSS:GetDataStore("meridia_market_v1")
	end)
	return S.new({
		MKT = MKT,
		ds = ok and ds or nil,
		id = game.JobId ~= "" and game.JobId or ("studio-" .. game:GetService("HttpService"):GenerateGUID(false)),
		budget = function(kind)
			return DSS:GetRequestBudgetForRequestType(Enum.DataStoreRequestType[kind])
		end,
		warn = warn,
		http = function(url)
			return game:GetService("HttpService"):GetAsync(url)
		end,
		decode = function(b)
			return game:GetService("HttpService"):JSONDecode(b)
		end,
		spawn = task.spawn,
	})
end

return S

-- Player share trading: other players' IPO'd companies as tradable stocks (web Company IPO Phase 2/3: IPOC.hold/win/cool/pubGap/spr/tf/imp/
-- keep/dorm/orph, ipoIdle, ipoFair, ipoBase, ipoPx, ipoStat, ipoBid, ipoExec, ipoClean, ipoIph, ipoHoldVal, ipoWin, ipoChk, ipoTrade,
-- ipoDpsCap, ipoDpsW, ipoDue, ipoDiv, ipoAuto, ipoSync, ipoRecover, ipoDev, ipoDelPx, ipoListHtml, ipoDetHtml, ipoPortHtml; Firestore
-- ipo/{uid}, ipo/{uid}/hold/{holder}, ipotk/{TICKER}). Your own listing (roadshow, dividends, board) is Shared/IPO.lua.
--
-- As on web, cash never moves between saves: buyers pay into, and sellers are paid from, the public pool ("institutions"). The founder
-- pays the public share of every hour of profit (IPO.Tick) and raises o.dps (dividend per public share); holders collect q x (dps - the
-- dps they last collected). A trade of q shares moves sentiment by 3q/N and fills at the midpoint plus the 1.5% spread and 0.1% fee.
-- Caps (web firestore.rules): 10% of a company per player, 5% traded per 24 h, one trade a minute, no self-trading; dormant (founder
-- away 14+ days) sell only, orphaned (30+ days) cash out at 90% of fair value, delisted cash out at the buyout price automatically.
--
-- Rules and flow only: no Roblox services are touched at load, storage is injected (roblox/tools/test_ipotrade.luau). On Roblox:
--   st = { get(key) -> ok, v|nil ; update(key, fn) -> ok, v|nil (atomic UpdateAsync: fn(old) returns the new value or nil = refused) ;
--          remove(key) -> ok }   one MemoryStore sorted map shared by every server:
--     "ipo:<uid>-<GUID>"  a listing (kind "ipo"; one per listing, a relisting gets a new key) =
--        {u, tk, name, N, pub, pool, E, E72, bk, ref, fAt, sent, sentAt, soAt, st = live|halt|delisted, outPx, at, dps, dpsAt, rq, ra,
--         h = {[holderUid] = {q, i, a, v, x, t, ot, d0, dq, dps, n}}}
--        h is the hold docs: the listing, not the save, is the record of who holds what (q), their 24 h window (d0, dq), last trade
--        (t, for the 1-minute rule) and last collected dividend marker (dps). i = the id of the holder's last order on this listing with
--        its result (a = cash to the holder, negative for a buy; v = dividends paid with it; x = fill price), so an order whose answer
--        was lost is settled exactly once. At most MAXH holder entries; entries with q = 0 untouched for HKEEP are dropped (dropping one
--        never pays anything: an order is paid once, from the pending record in the save).
--        rq: shares held by players when the founder published the listing again after it expired (pub - pool then). Its holder
--        entries were lost with it, so each holder restores its own entry from its save (order "rst", once, no cash moves), at most
--        rq shares in all: a stale save can't create shares (or the cash a sale of them would pay). ra: when it was published again.
--        Once HKEEP has passed since ra, what is left of rq goes back to the pool (rq = 0): an empty entry is dropped only HKEEP
--        after its last order (always after ra), so a save from before the drop can never restore shares the holder sold, and rq
--        counted too high (trades after the founder's last mirror) is reconciled with the pool.
--     "tk:<TICKER>"       the ticker reservation {u, k = listing key} (web ipotk)
--   ctx = { uid, name, now, dev, syncing (Online.JOIN window), id() -> "<uid>-<GUID>", save() -> ok, real(tk) -> true for a real stock,
--           all = {key = clean listing} (the server's board cache, refreshed every 30 s), full (the cache holds every listing) }
-- Save: s.iph = {key = {tk, n, q, avg, px, at, d0, dq, dv, dps, ct, tt}}  my holdings (mirror of the listing, web S.iph; px = bid)
--       s.ipt = {p = {key = order}, old = {key = t}}  p: my orders not settled yet (at most one per listing); old: my delisted listings
--       to remove once every holder has cashed out. s.ipo.key / pubd / pool / held / halt / perr / pdps: my listing online (IPO.lua).
-- Order of writes (as Send Money / Player Market): an order that takes cash (buy, buyback, delist) holds it and writes my save first
-- (undone if the save fails), then the listing (UpdateAsync, checked again there), then settles in memory; a lost answer stays in
-- s.ipt.p and is settled by the next sweep (the listing's h[uid].i says whether it landed). Dividend collections are saved as pending
-- orders the same way before they are sent. Nothing runs in the join window.
local I = script and require(script.Parent:WaitForChild("IPO")) or require("./IPO")

local T = { KEY = "ipot" }
local DAY = 3600 -- one web game day (DAYMS)
-- web IPOC (times in seconds: DAYMS = 1 h)
T.C = { hold = 0.1, win = 0.05, cool = 60, pubGap = 600, spr = 0.015, tf = 0.001, imp = 3, keep = 48 * DAY, dorm = 336 * DAY, orph = 720 * DAY }
T.TTL = 45 * 86400 -- MemoryStore's longest expiry; every write resets it (holders touch their listings once a day, founders every 10 min)
T.MAXH = 100 -- holder entries one listing can hold (Roblox only: a MemoryStore value is at most 32 KB)
T.HKEEP = 30 * 86400 -- an empty holder entry is kept this long after its last order
T.COL = 600 -- dividends collected at most every 10 min per holding (web ipoDiv marks hold docs every 10 min)
T.TOUCH = 86400 -- a holder refreshes a held listing's expiry once a day
T.RSTGAP = 3600 -- a restore refused only because the listing is full (MAXH) is tried again at most once an hour
T.NORST = "Nothing to restore" -- the one refusal of a restore that zeroes the saved holding (the listing's rq is used up)
T.OLDCHK = 300 -- my delisted listings are checked every 5 min
T.QMAX = 1e9
T.BOARD, T.PAGE, T.PAGES, T.EVERY = 200, 200, 3, 30 -- web ipo .limit(200); range reads of 200 keys, at most 3; every 30 s
T.ATTR, T.OKATTR = "IPOT", "IPOTOk"
T.DOWN = "The player stock market is unavailable here (it needs a live Roblox server with API services on)"
T.BUSY = "The market didn't answer. Nothing is lost: it's settled within a minute"
T.SYNC = "The player stock market is syncing your save, try again in a few seconds"
T.STAT = {
	live = "Live",
	halt = "Halted by the developer",
	dormant = "Dormant: founder away 14+ days, selling only",
	orphan = "Orphaned: founder away 30+ days, cash out at 90% of fair value",
	delisted = "Delisted: cash out at the buyout price",
}
local cl = math.clamp
local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function n0(v)
	local n = tonumber(v)
	return (finite(n) and n >= 0) and n or 0
end
local function big(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
T.big = big
local function fp(v)
	return v >= 100 and ("$%d"):format(math.floor(v + 0.5)) or ("$%.2f"):format(v)
end
T.fp = fp
local function pct(v)
	return ("%.1f%%"):format(v * 100)
end
local function sh(n)
	local s = tostring(math.floor(n + 0.5))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
T.sh = sh

-- keys
function T.Founder(key)
	return type(key) == "string" and #key <= 64 and tonumber(key:match("^ipo:(%d+)%-[%x%-]+$")) or nil
end
function T.TkKey(tk)
	return "tk:" .. tk
end
function T.TkOk(tk)
	return type(tk) == "string" and tk:match("^%u%u%u%u?%u?$") ~= nil
end

-- web ipoClean: a listing as read from the map (nil if malformed); keeps the holder entries
function T.Clean(v, id)
	if type(v) ~= "table" or not T.TkOk(v.tk) or not (n0(v.N) > 0) then
		return nil
	end
	local sent = tonumber(v.sent)
	local x = {
		id = id,
		u = T.Founder(id) or tonumber(v.u),
		tk = v.tk,
		name = tostring(v.name or v.tk):sub(1, 30),
		N = n0(v.N),
		pub = math.floor(n0(v.pub)),
		pool = math.floor(n0(v.pool)),
		E = n0(v.E),
		E72 = n0(v.E72),
		mx = finite(tonumber(v.mx)) and cl(tonumber(v.mx), 0.8, 1.3) or 1, -- web ipoSync mx (sector mix), old listings 1
		bk = n0(v.bk),
		ref = n0(v.ref),
		fAt = n0(v.fAt),
		sent = finite(sent) and cl(sent, 0.8, 1.25) or 1,
		sentAt = n0(v.sentAt),
		soAt = n0(v.soAt),
		st = (v.st == "halt" or v.st == "delisted") and v.st or "live",
		outPx = n0(v.outPx),
		at = n0(v.at),
		dps = n0(v.dps),
		dpsAt = n0(v.dpsAt),
		rq = math.floor(n0(v.rq)),
		ra = n0(v.ra ~= nil and v.ra or v.at), -- listings republished before ra existed: at is the republish time
		h = {},
	}
	if type(v.h) == "table" then
		for k, e in pairs(v.h) do
			if type(e) == "table" and tonumber(k) then
				local a = tonumber(e.a)
				x.h[tostring(k)] = {
					q = math.floor(n0(e.q)),
					i = tostring(e.i or ""),
					a = finite(a) and a or 0,
					v = n0(e.v),
					x = n0(e.x),
					t = n0(e.t),
					ot = n0(e.ot),
					d0 = n0(e.d0),
					dq = n0(e.dq),
					dps = n0(e.dps),
					n = tostring(e.n or ""):sub(1, 20),
				}
			end
		end
	end
	return x
end

-- web ipoMood (13923): 1 + 0.3 × clamp(average stock move vs today's open, ±10%). px/open by ticker, assets = Market.ASSETS.
function T.Mood(px, open, assets)
	local t, n = 0, 0
	for _, a in ipairs(assets or {}) do
		local o = open[a.s]
		if a.t == "s" and type(o) == "number" and o > 0 and type(px[a.s]) == "number" then
			t += px[a.s] / o - 1
			n += 1
		end
	end
	return n > 0 and 1 + 0.3 * cl(t / n, -0.1, 0.1) or 1
end
-- the shared market (ReplicatedStorage.Market: Value = price, attribute Open) is live on every server and client; cached 1 s
local MC = { t = -1, v = 1 }
function T.MoodNow(now)
	if now == MC.t then
		return MC.v
	end
	MC.t, MC.v = now, 1
	pcall(function()
		local mf = game:GetService("ReplicatedStorage"):FindFirstChild("Market")
		if mf then
			local px, open = {}, {}
			for _, v in ipairs(mf:GetChildren()) do
				px[v.Name], open[v.Name] = v.Value, v:GetAttribute("Open")
			end
			MC.v = T.Mood(px, open, require(script.Parent:WaitForChild("Market")).ASSETS)
		end
	end)
	return MC.v
end
-- prices (web ipoIdle, ipoFairV/ipoFair with the founder-away decay, ipoBase = fair × mood × noise, ipoPx, ipoStat, ipoBid, ipoExec)
function T.Idle(x, now)
	return math.max(0, now - (x.fAt or 0))
end
function T.Fair(x, now, raw)
	if not ((x.N or 0) > 0) then
		return 0
	end
	local v = math.max((x.E or 0) * I.M(x), 0.5 * (x.bk or 0))
	if not raw then
		local over = T.Idle(x, now) - T.C.keep
		if over > 0 then
			v *= math.max(0.5, 0.98 ^ (over / (24 * DAY)))
		end
	end
	return v / x.N
end
function T.Base(x, now)
	return T.Fair(x, now) * T.MoodNow(math.floor(now)) * I.Noise(x.tk or "", now)
end
function T.Px(x, now)
	return T.Base(x, now) * I.Sent(x, now)
end
function T.Stat(x, now)
	if x.st == "delisted" or x.st == "halt" then
		return x.st
	end
	local i = T.Idle(x, now)
	return i >= T.C.orph and "orphan" or i >= T.C.dorm and "dormant" or "live"
end
function T.Bid(x, now)
	local st = T.Stat(x, now)
	return st == "delisted" and (x.outPx or 0) or st == "orphan" and T.Fair(x, now, true) * 0.9 or T.Px(x, now) * (1 - T.C.spr)
end
function T.Ask(x, now)
	return T.Px(x, now) * (1 + T.C.spr)
end
-- a trade of q shares (q < 0 sells): {px, s1}
function T.Exec(x, q, now)
	local st, s0 = T.Stat(x, now), I.Sent(x, now)
	local s1 = math.floor(cl(s0 + T.C.imp * q / x.N, 0.8, 1.25) * 1e5 + 0.5) / 1e5
	if st == "delisted" then
		return { px = x.outPx or 0, s1 = x.sent, flat = true }
	end
	if st == "orphan" and q < 0 then
		return { px = T.Fair(x, now, true) * 0.9, s1 = s1 }
	end
	local b = T.Base(x, now) * (s0 + s1) / 2
	return { px = q > 0 and b * (1 + T.C.spr) * (1 + T.C.tf) or b * (1 - T.C.spr) * (1 - T.C.tf), s1 = s1 }
end
-- web ipoDelPx with the online listing d: also at least 121 h of published earnings and 71% of the published reference price
function T.DelPx(o, now, d)
	local p = math.max(I.Px(o, now), I.Fair(o), ((o.sq or 0) > 0 and (o.sg or 0) > 0) and o.sg / o.sq or (o.ipx or 0))
	if d then
		p = math.max(p, (d.E or 0) * 121 / d.N, (d.ref or 0) * 0.71)
	end
	return p * 1.1
end
-- web ipoDpsCap: how far the published dps may rise now ((3E + 10k) an hour of elapsed time, 48 h at most)
function T.DpsCap(d, now)
	local t0 = (d.dpsAt or 0) > 0 and d.dpsAt or (d.fAt or now)
	local sec = math.min(math.max(0, now - t0 - 5), 48 * DAY)
	return (d.dps or 0) + ((d.E or 0) * 3 + 1e4) * sec / DAY / d.N * 0.98
end
-- web ipoDue: what a holding is owed
function T.Due(e, x)
	if not (e and x and (e.q or 0) > 0) then
		return 0
	end
	local d = (x.dps or 0) - (e.dps or 0)
	return d > 0 and e.q * d or 0
end
-- web ipoWin / ipoChk
function T.Win(e, now)
	return (e and now - (e.d0 or 0) < 24 * DAY) and (e.dq or 0) or 0
end
function T.Chk(x, e, q, now, uid)
	if not x then
		return "Listing not found"
	end
	if x.u == uid then
		return "You can't trade your own company"
	end
	local st, hq = T.Stat(x, now), e and e.q or 0
	if st == "halt" then
		return x.tk .. " is halted"
	end
	if type(q) ~= "number" or q ~= math.floor(q) or q == 0 or math.abs(q) > T.QMAX then
		return "Amount too small"
	end
	if q > 0 then
		if st ~= "live" then
			return st == "delisted" and "Delisted: you can only cash out" or "The founder has been away 14+ days: buying is closed"
		end
		if q > x.pool then
			return "Not enough shares left in the market pool"
		end
		if (hq + q) * 10 > x.N then
			return "Max 10% of a company per player"
		end
	elseif -q > hq then
		return "You don't own that many shares"
	end
	if e and now - (e.t or 0) < T.C.cool then
		return ("One trade a minute: next in %ds"):format(math.ceil(T.C.cool - (now - e.t)))
	end
	if not (st == "delisted" and q < 0 and hq + q == 0) and (T.Win(e, now) + math.abs(q)) * 20 > x.N then
		return "Max 5% of a company traded per 24 h"
	end
	return ""
end

-- save
function T.Iph(s)
	local h = type(s.iph) == "table" and s.iph or {}
	s.iph = h
	for k, x in pairs(h) do
		if type(k) ~= "string" or type(x) ~= "table" or not (n0(x.q) >= 0 and tonumber(x.q)) then
			h[k] = nil
		else
			for _, f in ipairs({ "q", "avg", "px", "at", "d0", "dq", "dv", "ct", "tt" }) do
				x[f] = n0(x[f])
			end
			x.q = math.floor(x.q)
		end
	end
	return h
end
function T.S(s)
	local A = type(s.ipt) == "table" and s.ipt or {}
	A.p = type(A.p) == "table" and A.p or {}
	A.old = type(A.old) == "table" and A.old or {}
	s.ipt = A
	T.Iph(s)
	return A
end
-- web ipoHoldVal (at the last known bid), plus cash held by orders still settling
function T.Worth(s)
	local v = 0
	for _, x in pairs(type(s.iph) == "table" and s.iph or {}) do
		if type(x) == "table" and n0(x.q) > 0 and n0(x.px) > 0 then
			v += x.q * x.px
		end
	end
	local A = type(s.ipt) == "table" and s.ipt or {}
	for _, op in pairs(type(A.p) == "table" and A.p or {}) do
		if type(op) == "table" then
			v += n0(op.hold)
		end
	end
	return finite(v) and v or 0
end

-- one action or sweep per player at a time (the services yield)
local busy = {}
local function locked(uid, f, ...)
	if busy[uid] then
		return false, "One moment…"
	end
	busy[uid] = true
	local r = table.pack(pcall(f, ...))
	busy[uid] = nil
	if not r[1] then
		error(r[2], 0)
	end
	return table.unpack(r, 2, r.n)
end
function T.Forget(uid)
	busy[uid] = nil
end

-- rq left HKEEP after the republish goes back to the pool (see the header); runs on every write before the holder entries are
-- pruned, so it always ends no later than an empty entry of this listing can be dropped
local function rqEnd(l, now)
	if l.rq > 0 and now - l.ra >= T.HKEEP then
		l.pool = math.min(l.pub, l.pool + l.rq)
		l.rq = 0
	end
end
T._rqEnd = rqEnd
-- the listing side of an order (runs inside UpdateAsync on a fresh copy l; checks everything again). true, or false + reason
local function prune(l, now)
	rqEnd(l, now)
	local n = 0
	for k, e in pairs(l.h) do
		if e.q <= 0 and now - math.max(e.t, e.ot) >= T.HKEEP then
			l.h[k] = nil
		else
			n += 1
		end
	end
	return n
end
local function apply(l, uid, op, now)
	local uk = tostring(uid)
	local n = prune(l, now)
	local e = l.h[uk]
	local k = op.k
	if k == "buy" or k == "sell" then
		local q = op.q
		local err = T.Chk(l, e, q, now, uid)
		if err ~= "" then
			return false, err
		end
		if not e and n >= T.MAXH then
			return false, ("%s has the most shareholders a listing can hold (%d)"):format(l.tk, T.MAXH)
		end
		local ex = T.Exec(l, q, now)
		if not (finite(ex.px) and ex.px > 0) then
			return false, "No price for " .. l.tk
		end
		if q > 0 and ex.px > (op.lim or 0) then
			return false, "The price moved: try again"
		end
		local inWin = e and now - e.d0 < 24 * DAY
		l.h[uk] = {
			q = (e and e.q or 0) + q,
			i = op.id,
			a = -ex.px * q,
			v = T.Due(e, l),
			x = ex.px,
			t = now,
			ot = now,
			d0 = inWin and e.d0 or now,
			dq = (inWin and e.dq or 0) + math.abs(q),
			dps = l.dps,
			n = tostring(op.n or ""):sub(1, 20),
		}
		l.pool -= q
		if l.st ~= "delisted" then
			l.sent, l.sentAt = ex.s1, now
		end
		return true
	elseif k == "col" then
		local v = T.Due(e, l)
		if not (v > 0) then
			return false, "No dividends due"
		end
		e.dps, e.i, e.a, e.v, e.x, e.ot = l.dps, op.id, 0, v, 0, now
		return true
	elseif k == "bb" or k == "so" or k == "del" then
		if uid ~= l.u then
			return false, "Not your company"
		end
		if l.st == "delisted" then
			return false, l.tk .. " is delisted"
		end
		if k ~= "del" and l.st == "halt" then
			return false, "Trading is halted"
		end
		local q = math.floor(n0(op.q))
		if k == "bb" then
			if q <= 0 or l.pool < q then
				return false, "No public shares left in the market pool"
			end
			l.pub -= q
			l.pool -= q
		elseif k == "so" then
			if q <= 0 or l.pub + q > math.floor(l.N * I.C.fmax) then
				return false, "You must keep 51% of your company"
			end
			l.pub += q
			l.pool += q
			l.soAt = now
		else
			l.st, l.outPx = "delisted", math.floor(n0(op.px) * 1e6 + 0.5) / 1e6
			local v = math.min(n0(op.dps), T.DpsCap(l, now))
			if v > l.dps + 1e-9 then
				l.dps, l.dpsAt = v, now
			end
		end
		l.h[uk] = { q = 0, i = op.id, a = 0, v = 0, x = 0, t = e and e.t or 0, ot = now, d0 = 0, dq = 0, dps = 0, n = "" }
		return true
	elseif k == "rst" then -- a holder restores its entry on a republished listing from its save (no cash moves)
		if e then
			return true -- already on the listing: the save mirrors it
		end
		local q = math.min(math.floor(n0(op.q)), l.rq, math.floor(l.N * T.C.hold))
		if q <= 0 then
			return false, T.NORST
		end
		if n >= T.MAXH then
			return false, ("%s has the most shareholders a listing can hold (%d)"):format(l.tk, T.MAXH)
		end
		l.rq -= q
		local d0 = math.min(n0(op.d0), now)
		l.h[uk] = {
			q = q,
			i = op.id,
			a = 0,
			v = 0,
			x = 0,
			t = math.min(n0(op.at), now),
			ot = now,
			d0 = d0,
			dq = now - d0 < 24 * DAY and n0(op.dq) or 0,
			-- dividends start from the republished marker: the listing's record of what this holder collected is gone, and a
			-- rolled-back save's older marker would pay a collection twice (what was uncollected before the expiry is forfeited)
			dps = l.dps,
			n = tostring(op.n or ""):sub(1, 20),
		}
		return true
	end
	return false, "Unknown order"
end
T._apply = apply
-- send an order to the listing: "landed", entry, listing|nil / "refused", reason / "gone" / "unknown" (answer lost: keep the order)
local function run(st, fid, uid, op, now)
	local why, got, cur
	local ok, v = st.update(fid, function(old)
		why, got, cur = nil, nil, nil
		local l = T.Clean(old, fid)
		if not l then
			why = "gone"
			return nil
		end
		local e = l.h[tostring(uid)]
		if e and e.i == op.id then
			why, got, cur = "done", e, l
			return nil
		end
		local okA, err = apply(l, uid, op, now)
		if not okA then
			why = err
			return nil
		end
		got = l.h[tostring(uid)]
		l.id = nil
		return l
	end)
	if not ok then
		return "unknown"
	end
	if v ~= nil then
		return "landed", got, T.Clean(v, fid)
	end
	if why == "done" then
		return "landed", got, cur
	end
	if why == "gone" then
		return "gone"
	end
	return "refused", why or "Refused"
end

local function undo(s, A, fid, op)
	A.p[fid] = nil
	s.cash += n0(op.hold)
end
local function dropOwn(s, A, now, o, fid, px, m, log)
	A.old[fid] = now
	s.ipo = { st = "none", ban = now, nws = o.nws, hist = {}, last = { tk = o.tk, outPx = px, at = now } }
	I.News(s.ipo, m, log)
end
-- settle a landed order in my save (once: the order leaves s.ipt.p here). Returns the message
local function finalize(s, ctx, A, fid, op, e, l, log)
	A.p[fid] = nil
	local now, k = ctx.now, op.k
	if l and ctx.all then
		ctx.all[fid] = l
	end
	if k == "rst" then -- mirror only: never pays
		local h = s.iph[fid]
		if h then
			local q0 = n0(h.q)
			h.q, h.at, h.d0, h.dq, h.dps = e.q, e.t, e.d0, e.dq, e.dps
			h.rt = nil
			if l then
				h.tk, h.n, h.px = l.tk, l.name, T.Bid(l, now)
			end
			local m = ("Markets: %s was published again: your %s shares were restored"):format(h.tk or op.tk or "?", sh(e.q))
			if e.q < q0 then
				m ..= (" (%s could not be restored)"):format(sh(q0 - e.q))
			end
			if log then
				table.insert(log, m)
			end
			return m
		end
		return "Order settled"
	end
	if k == "buy" or k == "sell" or k == "col" then
		s.cash += n0(op.hold) + (e.a or 0) + n0(e.v)
		local h = s.iph[fid] or { q = 0, avg = 0, px = 0, at = 0, d0 = 0, dq = 0, dv = 0, ct = 0, tt = 0 }
		s.iph[fid] = h
		-- web ipoDiv 14051 / ipoTrade 14090: dividends and sale profit score for the weekly world event "tech"
		local okB, B = pcall(function()
			return require(script.Parent:WaitForChild("Bazaar"))
		end)
		if okB and type(B) == "table" and B.Score then
			B.Score(s, "tech", n0(e.v))
			local q = tonumber(op.q) or 0
			if k ~= "col" and q < 0 then
				B.Score(s, "tech", (n0(e.x) - n0(h.avg)) * -q)
			end
		end
		if k ~= "col" then
			local oq = math.max(0, e.q - op.q)
			h.avg = op.q > 0 and (oq * h.avg + e.x * op.q) / math.max(1, e.q) or (e.q > 0 and h.avg or 0)
			h.q, h.at, h.d0, h.dq = e.q, e.t, e.d0, e.dq
		end
		h.dv = n0(h.dv) + n0(e.v)
		h.dps = e.dps
		h.tk = l and l.tk or h.tk or op.tk
		h.n = l and l.name or h.n
		if l then
			h.px = T.Bid(l, now)
		end
		local tk = h.tk or "?"
		local dv = n0(e.v) >= 0.01 and (" (+%s dividends)"):format(big(e.v)) or ""
		local m
		if k == "col" then
			m = ("Dividends from %s: +%s"):format(tk, big(e.v))
		elseif op.auto then
			m = ("Markets: %s was delisted: your %s shares were bought out at %s (%s)"):format(tk, sh(-op.q), fp(e.x), big(e.a))
		elseif op.q > 0 then
			m = ("Bought %s %s for %s%s"):format(sh(op.q), tk, big(-e.a), dv)
		else
			m = ("Sold %s %s for %s%s"):format(sh(-op.q), tk, big(e.a), dv)
		end
		if log and (k ~= "col" or n0(e.v) >= 1) then
			table.insert(log, m)
		end
		return m
	end
	local o = I.S(s)
	if o.key ~= fid or o.st ~= "live" then
		return "Order settled" -- my listing changed meanwhile (only the listing side applies)
	end
	local m
	if k == "bb" then
		o.pub -= op.q
		o.pool = math.max(0, (o.pool or 0) - op.q)
		if now - (o.bb0 or 0) >= 24 * DAY then
			o.bb0, o.bbq = now, 0
		end
		o.bbq = (o.bbq or 0) + op.q
		I.News(o, ("%s buys back %s of its shares for %s"):format(o.tk, pct(op.q / o.N), big(op.hold)), nil)
		m = ("Bought back %s shares for %s"):format(sh(op.q), big(op.hold))
	elseif k == "so" then
		local gross = op.q * op.px
		local net = gross * (1 - I.C.uw)
		s.cash += net
		o.pub += op.q
		o.pool = (o.pool or 0) + op.q
		o.soAt = now
		o.sg, o.sq, o.raised, o.fees = (o.sg or 0) + gross, (o.sq or 0) + op.q, (o.raised or 0) + net, (o.fees or 0) + gross - net
		I.News(o, ("%s sells %s more of the company at %s: raised %s"):format(o.tk, pct(op.q / o.N), fp(op.px), big(net)), nil)
		m = "Offering done: +" .. big(net)
	else
		dropOwn(s, A, now, o, fid, op.px, ("%s delists: every public share bought back at %s (%s)"):format(o.tk, fp(op.px), big(op.hold)), nil)
		m = o.tk .. " is private again"
	end
	if log then
		table.insert(log, m)
	end
	return m
end
local function settle(s, ctx, st, A, fid, op, log)
	local r, e, l = run(st, fid, ctx.uid, op, ctx.now)
	if r == "landed" then
		return true, finalize(s, ctx, A, fid, op, e, l, log)
	elseif r == "refused" or r == "gone" then
		if r == "gone" and op.k == "del" then -- nothing left online to delist: the company is private
			return true, finalize(s, ctx, A, fid, op, { q = 0, a = 0, v = 0 }, nil, log)
		end
		undo(s, A, fid, op)
		local m = r == "gone" and "Listing not found" or e
		if op.k == "rst" then
			local h = s.iph[fid]
			if r == "refused" and h and e ~= T.NORST then
				-- refused for a passing reason (the listing holds MAXH holders): keep the saved shares and try again later
				h.rt = ctx.now
				return false, m
			end
			if r == "refused" and h then -- nothing left to restore (the listing's rq is used up): the save follows the listing
				h.q = 0
				m = ("Markets: %s was published again, but your %s shares could not be restored (%s)"):format(op.tk or "?", sh(n0(op.q)), tostring(e))
				if log then
					table.insert(log, m)
				end
			end
			return false, m
		end
		if log then
			table.insert(log, ("Order on %s cancelled: %s"):format(op.tk or "?", m))
		end
		return false, m
	end
	return false, T.BUSY
end

-- web ipoTrade: buy (q > 0) or sell (q < 0) shares of another player's company. auto: the delisted cash-out (web ipoAuto)
function T._trade(s, ctx, st, fid, q, auto)
	if ctx.syncing then
		return false, T.SYNC
	end
	local A = T.S(s)
	q = tonumber(q)
	if not (finite(q) and T.Founder(fid)) then
		return false, "Bad order"
	end
	q = q < 0 and math.ceil(q) or math.floor(q)
	if q == 0 or math.abs(q) > T.QMAX then
		return false, "Amount too small"
	end
	if A.p[fid] then
		return false, "Your last order on this company is still settling"
	end
	local ok, raw = st.get(fid)
	if not ok then
		return false, T.BUSY
	end
	local x, now = T.Clean(raw, fid), ctx.now
	if not x then
		return false, "Listing not found"
	end
	local e = x.h[tostring(ctx.uid)]
	if q < 0 and e and not (x.st == "delisted" and -q == e.q) then -- selling: capped to what the 24 h window still allows
		local left = math.floor(x.N * T.C.win) - T.Win(e, now)
		if -q > left and left > 0 then
			q = -left
		end
	end
	local err = T.Chk(x, e, q, now, ctx.uid)
	if err ~= "" then
		return false, err
	end
	local op = { k = q > 0 and "buy" or "sell", q = q, id = ctx.id(), t = now, tk = x.tk, n = ctx.name, auto = auto or nil }
	if q > 0 then
		local est = T.Exec(x, q, now).px
		if not (s.cash >= est * q) then
			return false, "Need " .. big(est * q)
		end
		op.lim = math.min(est * 1.02, s.cash / q) -- the most a share may fill at (others may trade first)
		op.hold = op.lim * q
		s.cash -= op.hold
	end
	A.p[fid] = op
	if not ctx.save() then
		undo(s, A, fid, op)
		return false, "Couldn't save your game: try again"
	end
	return settle(s, ctx, st, A, fid, op, nil)
end
function T.Trade(s, ctx, st, fid, q)
	return locked(ctx.uid, T._trade, s, ctx, st, fid, q, false)
end

-- web ipoBuyback / ipoSO / ipoDelist once the listing is online: the listing's pool and status are checked in the same write
function T._fact(s, ctx, st, a, f)
	if ctx.syncing then
		return false, T.SYNC
	end
	local A, o, now = T.S(s), I.S(s), ctx.now
	if o.st ~= "live" or not o.key then
		return false, "Your company is not listed online"
	end
	local fid = o.key
	if A.p[fid] then
		return false, "Your last order is still settling"
	end
	local ok, raw = st.get(fid)
	if not ok then
		return false, T.BUSY
	end
	local d = T.Clean(raw, fid)
	if not d then
		return false, "Your listing is being published again: try in a minute"
	end
	if a ~= "delist" and d.st == "halt" then
		return false, "Trading is halted"
	end
	local op
	f = tonumber(f) or 0
	if a == "bb" then
		if not (f > 0 and f <= I.C.bb) then
			return false, "Bad amount"
		end
		local pool, px = math.min(d.pool, o.pool or o.pub), I.BBPx(o, now)
		local q = math.min(math.floor(o.N * f), pool, I.BBLeft(o, now), math.floor(math.max(0, s.cash) / px))
		if q <= 0 then
			return false, pool <= 0 and "No public shares left in the market pool" or I.BBLeft(o, now) <= 0 and "Buyback limit: 5% of shares per 24 h" or ("Need %s"):format(big(px * math.floor(o.N * f)))
		end
		op = { k = "bb", q = q, px = px, hold = q * px }
	elseif a == "so" then
		if not (f > 0 and f <= I.C.so) then
			return false, "Bad amount"
		end
		local px = I.SOPx(o)
		local q = math.min(math.floor(o.N * f), I.SOMax(o, now), math.floor(I.C.cap * math.max(0, o.bk or 0) / math.max(px, 1e-9)))
		if q <= 0 then
			return false, now - (o.soAt or 0) < I.C.soGap and "One secondary offering per 7 days" or "You must keep 51% of your company"
		end
		op = { k = "so", q = q, px = px }
	elseif a == "delist" then
		local px = T.DelPx(o, now, d)
		local cost = o.pub * px
		if s.cash < cost then
			return false, "Delisting costs " .. big(cost)
		end
		op = { k = "del", px = px, hold = cost, dps = o.dps or 0 }
	else
		return false, "Unknown action"
	end
	op.id, op.t, op.tk = ctx.id(), now, o.tk
	s.cash -= n0(op.hold)
	A.p[fid] = op
	if not ctx.save() then
		undo(s, A, fid, op)
		return false, "Couldn't save your game: try again"
	end
	return settle(s, ctx, st, A, fid, op, nil)
end
function T.FAct(s, ctx, st, a, f)
	return locked(ctx.uid, T._fact, s, ctx, st, a, f)
end

-- a ticker taken by another player's live listing (web ipoTkOk), from the board cache
function T.Taken(ctx, tk)
	for _, x in pairs(ctx.all or {}) do
		if x.tk == tk and x.u ~= ctx.uid and x.st ~= "delisted" then
			return true
		end
	end
	return false
end
-- the server's hook into Go Public (handlers.more "ipo"): true, ok, msg when handled here; false to let Shared/IPO.lua run it
function T.Route(s, ctx, st, a, x)
	if a == "road" then
		local tk = tostring(x or ""):upper()
		if ctx.real and ctx.real(tk) then
			return true, false, tk .. " is a real stock"
		end
		if T.Taken(ctx, tk) then
			return true, false, tk .. " is taken"
		end
		return false
	end
	local o = type(s.ipo) == "table" and s.ipo or {}
	if (a == "bb" or a == "so" or a == "delist") and o.st == "live" and o.key then
		if not st then
			return true, false, T.DOWN
		end
		return true, T.FAct(s, ctx, st, a, x)
	end
	return false
end
-- web ipoAct "ipoTk": a new ticker when mine is taken online (before the listing is published)
function T._rename(s, ctx, tk)
	local o = I.S(s)
	tk = tostring(tk or ""):upper()
	if o.st ~= "live" or o.key then
		return false, "Only before your listing is online"
	end
	if not T.TkOk(tk) then
		return false, "Ticker: 3 to 5 capital letters"
	end
	if ctx.real and ctx.real(tk) then
		return false, tk .. " is a real stock"
	end
	if T.Taken(ctx, tk) then
		return false, tk .. " is taken"
	end
	o.tk, o.perr = tk, nil
	return true, "Ticker changed to " .. tk
end
-- under the busy lock: a sweep publishing my listing (create) yields with o.tk in hand
function T.Rename(s, ctx, tk)
	return locked(ctx.uid, T._rename, s, ctx, tk)
end
-- web ipoDev: the developer halts / resumes a listing or delists it at 90% of fair value
function T.Dev(ctx, st, fid, k)
	if not ctx.dev then
		return false, "Developer only"
	end
	if not T.Founder(fid) or (k ~= "halt" and k ~= "del") then
		return false, "Bad order"
	end
	local res
	local ok, v = st.update(fid, function(old)
		local l = T.Clean(old, fid)
		res = nil
		if not l or l.st == "delisted" then
			return nil
		end
		if k == "halt" then
			l.st = l.st == "halt" and "live" or "halt"
		else
			l.st, l.outPx = "delisted", math.floor(T.Fair(l, ctx.now, true) * 0.9 * 1e6 + 0.5) / 1e6
		end
		res = l.tk .. ": " .. l.st
		l.id = nil
		return l
	end)
	if not ok then
		return false, T.BUSY
	end
	if v == nil then
		return false, "Listing not found or delisted"
	end
	if ctx.all then
		ctx.all[fid] = T.Clean(v, fid)
	end
	return true, res
end

-- founder side (web ipoSync): reserve the ticker and publish the listing, mirror pool / sentiment / halt back, publish earnings and
-- the dividend marker at most every 10 min (within web's caps), and follow a developer delisting
local function name(s, ctx)
	return (tostring(s.name or ctx.name or "Meridian"):gsub("[<>\"]", ""):sub(1, 21)) .. " Holdings"
end
local function newDoc(s, ctx, o, now, pool, dps, sent, rq)
	local E, bk = math.floor((o.E or 0) * 100 + 0.5) / 100, math.floor((o.bk or 0) + 0.5)
	return {
		u = ctx.uid,
		tk = o.tk,
		name = name(s, ctx),
		N = o.N,
		pub = o.pub,
		pool = pool,
		E = E,
		E72 = math.floor((o.E72 or 0) + 0.5),
		mx = math.floor(cl(tonumber(o.mx) or 1, 0.8, 1.3) * 1000 + 0.5) / 1000,
		bk = bk,
		ref = math.max(1e-6, math.min(I.Px(o, now), (E * 440 + bk) / o.N * 0.99)),
		fAt = now,
		sent = sent,
		sentAt = now,
		soAt = o.soAt or 0,
		st = "live",
		outPx = 0,
		at = now,
		dps = dps,
		dpsAt = now,
		rq = rq or 0,
		ra = now,
		h = {},
	}
end
local function create(s, ctx, st, o, now, log)
	local tk = o.tk
	if ctx.real and ctx.real(tk) then
		o.perr = tk .. " is a real stock: pick another ticker"
		return
	end
	local ok, own = st.get(T.TkKey(tk))
	if not ok then
		return
	end
	local seen = type(own) == "table" and own.k or nil
	if seen and tonumber(own.u) ~= ctx.uid then
		local ok2, ol = st.get(seen)
		if not ok2 then
			return
		end
		local x = T.Clean(ol, seen)
		if x and x.st ~= "delisted" then
			o.perr = ("ticker %s is already taken online: pick another"):format(tk)
			return
		end
	end
	local key = "ipo:" .. ctx.id()
	local okT, v = st.update(T.TkKey(tk), function(old)
		if type(old) == "table" and old.k ~= seen and tonumber(old.u) ~= ctx.uid then
			return nil
		end
		return { u = ctx.uid, k = key }
	end)
	if not (okT and v ~= nil) then
		return
	end
	-- saved before the listing exists, so a lost answer can't leave two listings; dividends paid before going online are not
	-- published (web ipoSync sets o.dps = 0 on create)
	local dps0, pdps0 = o.dps, o.pdps
	o.key, o.dps, o.pdps = key, 0, 0
	if not ctx.save() then
		o.key, o.dps, o.pdps = nil, dps0, pdps0
		return
	end
	local okC = st.update(key, function(old)
		if old ~= nil then
			return nil
		end
		return newDoc(s, ctx, o, now, o.pub, 0, cl(I.Sent(o, now), 1, 1.15))
	end)
	if okC then
		o.pubd, o.perr, o.pool = true, nil, o.pub
		I.News(o, ("%s now trades online: other players can buy your shares"):format(tk), log)
	end
end
local function founder(s, ctx, st, A, log)
	local o, now = I.S(s), ctx.now
	if o.st ~= "live" or (o.key and A.p[o.key]) then
		return
	end
	if not o.key then
		return create(s, ctx, st, o, now, log)
	end
	local key = o.key
	local d = ctx.all and ctx.all[key]
	if not d then
		local ok, raw = st.get(key)
		if not ok then
			return
		end
		d = T.Clean(raw, key)
	end
	if not d then -- expired (nobody touched it for 45 days) or the first write was lost: publish it again. The holder entries went
		-- with it: the shares players held then (pub - pool) stay out of the pool as rq, and each holder restores its own entry from
		-- its save (holdings, order "rst"). held is the last mirrored count (pub - pool on the listing, which bb / so leave alone);
		-- o.pool is only the fallback before the first mirror. Trades after that mirror can't be seen here: rq left over HKEEP
		-- after the republish goes back to the pool (rqEnd)
		local held = tonumber(o.held) or (o.pub - (o.pool or o.pub))
		held = math.max(0, math.min(math.floor(held), o.pub))
		local pool = o.pub - held
		st.update(key, function(old)
			if old ~= nil then
				return nil
			end
			return newDoc(s, ctx, o, now, pool, o.pdps or 0, cl(I.Sent(o, now), 0.8, 1.25), held)
		end)
		return
	end
	if d.st == "delisted" then -- web ipoSync: delisted by the developer (holders are cashed out at outPx)
		dropOwn(s, A, now, o, key, d.outPx, ("%s was delisted by the developer"):format(o.tk), log)
		return
	end
	o.pubd, o.perr = true, nil
	o.pool = math.min(d.pool, o.pub)
	o.sent, o.sentAt = d.sent, d.sentAt
	o.halt = d.st == "halt" or nil
	o.held = math.max(0, d.pub - d.pool)
	if now - d.fAt >= T.C.pubGap + 5 then
		local pd
		local ok, v = st.update(key, function(old)
			local l = T.Clean(old, key)
			if not l or l.st == "delisted" then
				return nil
			end
			rqEnd(l, now)
			local sec = math.max(0, now - l.fAt - 5)
			local mx = math.min(l.E + 990 + l.E * sec / 36000 * 0.98, l.E * 1.5 + 990)
			l.E = math.floor(math.max(0, math.min(o.E or 0, mx)) * 100 + 0.5) / 100
			l.E72 = math.floor((o.E72 or 0) + 0.5)
			l.mx = math.floor(cl(tonumber(o.mx) or 1, 0.8, 1.3) * 1000 + 0.5) / 1000
			l.bk = math.floor(math.min(o.bk or 0, l.bk * 1.5 + 1e6) + 0.5)
			l.ref = math.floor(cl(I.Px(o, now), l.ref * 0.71, l.ref * 1.29) * 1e6 + 0.5) / 1e6
			local dv = math.min(o.dps or 0, T.DpsCap(l, now))
			if dv > l.dps + 1e-9 then
				l.dps, l.dpsAt = dv, now
			end
			l.fAt, l.name = now, name(s, ctx)
			pd = l.dps
			l.id = nil
			return l
		end)
		if ok and v ~= nil then
			o.pdps = pd
			if ctx.all then
				ctx.all[key] = T.Clean(v, key)
			end
			st.update(T.TkKey(o.tk), function(old) -- keep the ticker reservation from expiring
				if type(old) == "table" and old.k ~= key then
					return nil
				end
				return { u = ctx.uid, k = key }
			end)
		end
	end
end
-- holder side (web ipoMirror, ipoRecover, ipoDiv, ipoAuto): the listing's record of my holding wins over my save
local function holdings(s, ctx, st, A, log)
	local uk, now, all = tostring(ctx.uid), ctx.now, ctx.all or {}
	for fid, x in pairs(all) do
		local e = x.h[uk]
		if e and e.q > 0 and x.u ~= ctx.uid and not s.iph[fid] then
			s.iph[fid] = { tk = x.tk, n = x.name, q = e.q, avg = e.x, px = T.Bid(x, now), at = e.t, d0 = e.d0, dq = e.dq, dv = 0, dps = e.dps, ct = 0, tt = 0 }
		end
	end
	local auto, ops = nil, {}
	for fid, h in pairs(s.iph) do
		local x = all[fid]
		if x and not A.p[fid] then
			local e = x.h[uk]
			h.tk, h.n, h.px = x.tk, x.name, T.Bid(x, now)
			if not e and n0(h.q) > 0 and x.rq > 0 and x.u ~= ctx.uid then
				-- the listing was published again after it expired: restore my entry from my save (shares only, capped by rq);
				-- after a refusal because the listing was full, wait RSTGAP before trying again
				if now - n0(h.rt) >= T.RSTGAP then
					ops[fid] = { k = "rst", id = ctx.id(), t = now, tk = x.tk, n = ctx.name, q = math.floor(n0(h.q)), at = h.at, d0 = h.d0, dq = h.dq }
				end
			else
				if not e and n0(h.q) > 0 and x.u ~= ctx.uid and log then
					-- my entry is gone and nothing is left to restore (rq went back to the pool HKEEP after the republish):
					-- the saved shares can't come back, so say so instead of zeroing them silently
					table.insert(log, ("Markets: %s was published again more than %d days ago and your %s shares were not restored in time; they went back to the pool"):format(x.tk or "?", math.floor(T.HKEEP / 86400), sh(n0(h.q))))
				end
				h.q = e and e.q or 0
			end
			if e then
				h.at, h.d0, h.dq = e.t, e.d0, e.dq
			end
			if e and e.q > 0 then
				if x.st == "delisted" then
					if now - e.t >= T.C.cool and not auto then
						auto = { fid, -e.q }
					end
				elseif T.Due(e, x) > 0 and now - n0(h.ct) >= T.COL then
					h.ct = now
					ops[fid] = { k = "col", id = ctx.id(), t = now, tk = x.tk }
				end
			end
			if h.q > 0 and now - n0(h.tt) >= T.TOUCH then
				h.tt = now
				st.update(fid, function(old)
					return old
				end)
			end
		elseif not x and ctx.full and n0(h.q) <= 0 and not A.p[fid] then
			s.iph[fid] = nil
		end
	end
	if next(ops) then
		-- dividend collections are saved as pending orders first (one save for all), so a crash or leave after the listing paid
		-- them can't lose the cash: the next sweep settles them from the listing (e.i). Restores ride along (they pay nothing).
		for fid, op in pairs(ops) do
			A.p[fid] = op
		end
		if ctx.save() then
			for fid, op in pairs(ops) do
				settle(s, ctx, st, A, fid, op, log)
			end
		else
			for fid in pairs(ops) do
				A.p[fid] = nil
			end
		end
	end
	if auto then -- one cash-out per sweep (web ipoAuto)
		local ok, m = T._trade(s, ctx, st, auto[1], auto[2], true)
		if ok and log then
			table.insert(log, m)
		end
	end
end
-- my delisted listings: removed once every holder has cashed out (web ipoSync be.del), with their ticker reservation
local function tidy(s, ctx, st, A)
	local now = ctx.now
	if now - n0(A.oc) < T.OLDCHK then
		return
	end
	A.oc = now
	for key, t in pairs(A.old) do
		local ok, raw = st.get(key)
		if ok then
			local x = T.Clean(raw, key)
			if not x or x.pool >= x.pub then
				if x then
					local okT, own = st.get(T.TkKey(x.tk))
					if okT and type(own) == "table" and own.k == key then
						st.remove(T.TkKey(x.tk))
					end
					st.remove(key)
				end
				A.old[key] = nil
			elseif now - n0(t) > T.TTL then
				A.old[key] = nil
			end
		end
	end
end
function T._sweep(s, ctx, st)
	local log = {}
	if ctx.syncing then
		return log
	end
	local A = T.S(s)
	local uk = tostring(ctx.uid)
	local keys = {}
	for fid in pairs(A.p) do
		table.insert(keys, fid)
	end
	for _, fid in ipairs(keys) do -- orders whose answer was lost: settled from the listing, or sent again
		local op = A.p[fid]
		local ok, raw = st.get(fid)
		if ok and type(op) == "table" then
			local l = T.Clean(raw, fid)
			local e = l and l.h[uk]
			if e and e.i == op.id then
				finalize(s, ctx, A, fid, op, e, l, log)
			else
				settle(s, ctx, st, A, fid, op, log)
			end
		elseif ok then
			A.p[fid] = nil
		end
	end
	founder(s, ctx, st, A, log)
	holdings(s, ctx, st, A, log)
	tidy(s, ctx, st, A)
	return log
end
function T.Sweep(s, ctx, st)
	return locked(ctx.uid, T._sweep, s, ctx, st)
end

-- the board mirrored to ReplicatedStorage (web ipo .limit(200), sorted by market cap): listing fields without the holder entries.
-- keep = {key = true}: listings held (or founded) by players in this server, kept past the top 200 so they can still be opened
function T.Board(all, now, keep)
	local out = {}
	for id, x in pairs(all or {}) do
		local nh = 0
		for _, e in pairs(x.h or {}) do
			nh += (e.q or 0) > 0 and 1 or 0
		end
		table.insert(out, { id = id, u = x.u, tk = x.tk, name = x.name, N = x.N, pub = x.pub, pool = x.pool, E = x.E, E72 = x.E72, mx = x.mx, bk = x.bk, ref = x.ref, fAt = x.fAt, sent = x.sent, sentAt = x.sentAt, soAt = x.soAt, st = x.st, outPx = x.outPx, at = x.at, dps = x.dps, dpsAt = x.dpsAt, nh = nh, cap = T.Px(x, now) * x.N })
	end
	table.sort(out, function(a, b)
		return a.cap > b.cap
	end)
	if #out > T.BOARD then
		local top = {}
		for i, x in ipairs(out) do
			if i <= T.BOARD or (keep and keep[x.id]) then
				table.insert(top, x)
			end
		end
		out = top
	end
	return out
end

-- web ipoMirror / IPO.hist: a per-device price history of each listing. First sight back-fills 30 game days of ipoBase x today's
-- sentiment, then one point per mirror (the board refresh, at most every 25 s), 90 kept. H = the cache table (client only).
T.HKEEP_PTS, T.HGAP = 90, 25
function T.Hist(H, id, x, now)
	local a = H[id]
	if not a then
		a = { t = now, p = {} }
		local sn = I.Sent(x, now)
		for i = 30, 1, -1 do
			table.insert(a.p, T.Base(x, now - i * DAY) * sn)
		end
		table.insert(a.p, T.Px(x, now))
		H[id] = a
	elseif now - a.t >= T.HGAP then
		a.t = now
		table.insert(a.p, T.Px(x, now))
		while #a.p > T.HKEEP_PTS do
			table.remove(a.p, 1)
		end
	end
	return a.p
end
-- web ipoSpark: a small line of the last n points (bars here), green when up over the window, red when down
function T.Spark(parent, pts, n, order, h)
	local f = Instance.new("Frame")
	f.BackgroundTransparency, f.Size, f.LayoutOrder = 1, UDim2.new(1, 0, 0, h or 36), order or 0
	local from = math.max(1, #pts - (n or 48) + 1)
	local lo, hi = math.huge, -math.huge
	for i = from, #pts do
		lo, hi = math.min(lo, pts[i]), math.max(hi, pts[i])
	end
	local cnt = #pts - from + 1
	local col = (pts[#pts] or 0) >= (pts[from] or 0) and Color3.fromRGB(22, 163, 74) or Color3.fromRGB(220, 38, 38)
	for i = from, #pts do
		local k = hi > lo and (pts[i] - lo) / (hi - lo) or 0.5
		local b = Instance.new("Frame")
		b.BorderSizePixel, b.BackgroundColor3 = 0, col
		b.AnchorPoint = Vector2.new(0, 1)
		b.Position = UDim2.new((i - from) / cnt, 0, 1, 0)
		b.Size = UDim2.new(1 / cnt, -1, 0.1 + 0.9 * k, 0)
		b.Parent = f
	end
	f.Parent = parent
	return f
end
local HIST = {}
-- phone app: Player Stocks (web Stocks › Players tab + the portfolio's "Player companies" block)
local ui = { sel = nil, tk = "" }
-- open the Player Stocks app on one listing (the exchange dashboard's Listed player companies Trade button)
function T.Pick(id)
	ui.sel = type(id) == "string" and id or nil
end
local function board()
	local ok, list = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(T.ATTR) or "[]")
	end)
	local out = {}
	for _, v in ipairs(ok and type(list) == "table" and list or {}) do
		local x = T.Clean(v, v.id)
		if x then
			x.nh = v.nh
			table.insert(out, x)
		end
	end
	return out
end
local function detail(body, kit, n, x, me)
	local s, K = kit.state, kit.T
	local now = os.time()
	local function line(a, b, col)
		n += 1
		local r = kit.row(body, n)
		kit.text(r, a, 12, K.muted, kit.SANS, 1)
		kit.text(r, b, 13, col or K.ink, kit.MONO, 2)
	end
	local function note(t, col)
		n += 1
		kit.text(body, t, 12, col or K.muted, kit.SANS, n)
	end
	n += 1
	kit.pill(kit.buttons(body, n), "‹ Back", "ghost", function()
		ui.sel = nil
		kit.repaint()
	end)
	local p, f = T.Px(x, now), T.Fair(x, now)
	local pr = f > 0 and p / f - 1 or 0
	local hd = type(s.iph) == "table" and s.iph[x.id] or nil
	local st, bid = T.Stat(x, now), T.Bid(x, now)
	n += 1
	kit.text(body, fp(p), 26, K.ink, kit.BOLD, n)
	n += 1
	pcall(T.Spark, body, T.Hist(HIST, x.id, x, now), 48, n, 48)
	note(("%s · %s %s%.1f%% vs fair"):format(x.tk, x.name, pr >= 0 and "+" or "", pr * 100), pr >= 0 and K.good or K.bad)
	local idle = now - x.fAt
	note(T.STAT[st] .. ((st == "live" and idle > T.C.keep) and (" · founder away %dd: value decaying 2%%/day"):format(math.floor(idle / (24 * DAY))) or ""), st == "live" and K.good or K.accent)
	local q = hd and hd.q or 0
	line("You own", q > 0 and (sh(q) .. " sh · " .. pct(q / x.N)) or "0")
	if q > 0 then
		line("Value (at bid)", kit.money(q * bid))
		line("Avg cost", fp(hd.avg or 0))
		line("Gain", kit.money((bid - (hd.avg or 0)) * q), bid >= (hd.avg or 0) and K.good or K.bad)
	end
	line("Bid / ask", fp(bid) .. " / " .. fp(T.Ask(x, now)))
	line("Market cap", kit.money(p * x.N))
	line("Earnings (24 h avg)", kit.money(x.E) .. "/hr")
	line("Sector mix (price multiple)", ("×%.2f"):format(x.mx or 1))
	line("Shares in the pool", sh(x.pool) .. " of " .. sh(x.pub))
	if hd and (hd.dv or 0) > 0 then
		line("Dividends received", kit.money(hd.dv), K.good)
	end
	line("Founder last update", ("%.1f h ago"):format(idle / DAY))
	line("Traded in 24 h", pct(T.Win(hd and { d0 = hd.d0, dq = hd.dq } or nil, now) / x.N) .. " of 5%")
	local cd = hd and math.max(0, T.C.cool - (now - (hd.at or 0))) or 0
	if cd > 0 then
		line("Next trade in", math.ceil(cd) .. "s")
	end
	if x.u == me then
		note("This is your company. Manage it in the Go Public app.")
	else
		local fr = { 0.001, 0.005, 0.01 }
		n += 1
		local br = kit.buttons(body, n)
		for _, v in ipairs(fr) do
			local qq = math.max(1, math.floor(x.N * v))
			kit.pill(br, "Buy " .. pct(v), "solid", function()
				kit.act("ipot", "tr", x.id, qq)
			end)
		end
		n += 1
		local sr = kit.buttons(body, n)
		for _, v in ipairs(fr) do
			local qq = math.max(1, math.floor(x.N * v))
			kit.pill(sr, "Sell " .. pct(v), "ghost", function()
				kit.act("ipot", "tr", x.id, -qq)
			end)
		end
		if q > 0 then
			n += 1
			kit.pill(kit.buttons(body, n), (st == "delisted" or st == "orphan") and "Cash out all" or "Sell all", "ghost", function()
				kit.act("ipot", "tr", x.id, -q)
			end)
		end
		local q0 = math.max(1, math.floor(x.N * 0.001))
		note(("Buy 0.1%% ≈ %s. Your trades move the price (3%% per 1%% of the company); the 1.5%% spread plus 0.1%% fee means a quick round trip always loses."):format(kit.money(T.Exec(x, q0, now).px * q0)))
	end
	if kit.dev then
		n += 1
		kit.section(body, "Developer", n)
		n += 1
		local dr = kit.buttons(body, n)
		kit.pill(dr, x.st == "halt" and "Resume" or "Halt", "ghost", function()
			kit.act("ipot", "dev", x.id, "halt")
		end)
		kit.pill(dr, "Delist (90% fair)", "ghost", function()
			kit.act("ipot", "dev", x.id, "del")
		end)
	end
	return n
end
local function appUI(body, kit)
	local s, K = kit.state, kit.T
	local now = os.time()
	local n = 0
	local function note(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or K.muted, font or kit.SANS, n)
	end
	note("📈 Player Stocks", K.ink, 15, kit.BOLD)
	local up = game:GetService("ReplicatedStorage"):GetAttribute(T.OKATTR)
	if up ~= true then
		note(up == false and T.DOWN or "Connecting to the player stock market…", K.bad or K.muted)
	end
	local me
	pcall(function()
		me = game:GetService("Players").LocalPlayer.UserId
	end)
	local list = board()
	if ui.sel then
		for _, x in ipairs(list) do
			if x.id == ui.sel then
				detail(body, kit, n, x, me)
				return
			end
		end
		ui.sel = nil
	end
	note("Other players' companies. Buy from the public pool; prices follow each company's earnings (% = price vs fair value). Max 10% of a company each, 5% traded per 24 h.")
	local o = type(s.ipo) == "table" and s.ipo or {}
	if o.st == "live" and o.perr and not o.pubd then
		note("⚠ " .. o.perr, K.accent)
		n += 1
		local b = kit.make("TextBox", { Text = ui.tk, PlaceholderText = "New ticker", ClearTextOnFocus = false, TextSize = 14, Font = kit.SANS, TextColor3 = K.ink, BackgroundColor3 = K.chip, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = n }, body)
		b:GetPropertyChangedSignal("Text"):Connect(function()
			ui.tk = b.Text:upper():gsub("[^A-Z]", ""):sub(1, 5)
		end)
		n += 1
		kit.pill(kit.buttons(body, n), "Rename", "solid", function()
			kit.act("ipot", "tk", ui.tk)
		end)
	end
	local hh = type(s.iph) == "table" and s.iph or {}
	local shown = 0
	for _, x in ipairs(list) do
		local hd = hh[x.id]
		if x.st ~= "delisted" or (hd and (hd.q or 0) > 0) then
			shown += 1
			local p, f = T.Px(x, now), T.Fair(x, now)
			local pr = f > 0 and p / f - 1 or 0
			local st = T.Stat(x, now)
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s%s%s · %s"):format(x.tk, x.u == me and " (you)" or "", st ~= "live" and (" · " .. st) or "", (hd and (hd.q or 0) > 0) and (kit.money(hd.q * (hd.px or 0)) .. " held") or (kit.money(p * x.N) .. " cap")), 12, K.ink, kit.SANS, 1)
			kit.text(r, ("%s %s%.1f%%"):format(fp(p), pr >= 0 and "+" or "", pr * 100), 13, pr >= 0 and K.good or K.bad, kit.MONO, 2)
			pcall(T.Spark, r, T.Hist(HIST, x.id, x, now), 30, 3, 20)
			n += 1
			kit.pill(kit.buttons(body, n), "Open " .. x.tk, "chip", function()
				ui.sel = x.id
				kit.repaint()
			end)
		end
	end
	if shown == 0 then
		note("No player has listed a company yet.")
	end
	if not kit.noPort then
		T.PortUI(body, kit, n)
	end
end
-- web ipoPortHtml: the Player companies block of the Stocks › Portfolio tab (also shown under the Player Stocks list)
function T.PortUI(body, kit, n)
	local K = kit.T
	local hh = type(kit.state.iph) == "table" and kit.state.iph or {}
	local v, c, ks = 0, 0, {}
	for k, x in pairs(hh) do
		if type(x) == "table" and (x.q or 0) > 0 then
			v += x.q * (x.px or 0)
			c += x.q * (x.avg or 0)
			table.insert(ks, k)
		end
	end
	if #ks > 0 then
		table.sort(ks)
		n += 1
		kit.section(body, ("Player companies · %s (%s)"):format(kit.money(v), kit.money(v - c)), n)
		for _, k in ipairs(ks) do
			local x = hh[k]
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s · %s sh"):format(tostring(x.tk or "?"), sh(x.q)), 12, K.ink, kit.SANS, 1)
			kit.text(r, ("%s (%s)"):format(kit.money(x.q * (x.px or 0)), kit.money(((x.px or 0) - (x.avg or 0)) * x.q)), 13, (x.px or 0) >= (x.avg or 0) and K.good or K.bad, kit.MONO, 2)
		end
	end
	return n
end
T.APPS = { pstk = { { "pstk", "Player Stocks", "1d4ed8", "📈" }, appUI } }
return T

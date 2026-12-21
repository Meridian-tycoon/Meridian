-- Player business auctions (web BAC, baMinBid, baCan, baList, baBid, baClaim, baCancel, baSweep; escrow besc and payout bpay from PR #979).
-- Sell a whole business to another player: 24 h auctions, 1% listing fee ($50 min, $250K max, not refunded), up to 3 open listings,
-- one per business, bids rise at least 5%, $500B cap, the bid's cash is held in escrow (returned when outbid), the seller collects 95%
-- of the top bid, and if the winner doesn't claim within 7 days of the end the seller can take the business back (the winner is refunded).
--
-- Rules and flow only: no Roblox services are touched at load, and storage is injected so the luau CLI can test it
-- (roblox/tools/test_pauction.luau). On Roblox the server passes:
--   st = { get(id) -> ok, listing|nil                 listings live in a MemoryStore sorted map (shared by every server)
--          update(id, fn) -> ok, listing|nil          atomic: fn(old) returns the new listing, or nil to leave it (= refused)
--          remove(id) -> ok                          (not used any more: result records expire on their own, RTTL)
--          qget(uid) -> ok, {payout}                  each seller's payout queue lives in a DataStore (durable)
--          qupdate(uid, fn) -> ok }                   atomic: fn(oldList) returns the new list, or nil to leave it
--   ctx = { uid, name, dev, now, save() -> ok, value(shop) -> game sale value, block(k, city) -> "" | why, unh(city) -> bool,
--           bizName(k), cityName(city) }
-- Listing {id, uid, name, c, k, lv, menu, min, hi, hb, hn, e, st, at, rt}: st "open" -> "sold" (winner claimed) | "back" (taken back).
-- The result is decided ONCE, on the listing record itself, by one atomic update that checks the current state:
--   sold: only the top bidder, only while open and e <= now < e + GRACE (the claim window);
--   back: only while open, by the seller before any bid or after an end with no bids, or by anyone once e + GRACE has passed.
-- So claim and take-back can never both win. A result record is never removed: it is written with RTTL (45 days, the
-- MemoryStore maximum, rt = the writer's time) and expires on its own, so the seller and the winner both settle from that one
-- record. A missing record is read with a margin (SKEW, 1 day, far above server clock skew): a sold record can't expire before
-- e - SKEW + RTTL, so before e + RTTL - SKEW a missing record was never sold (seller: business back; bidder: refund). After that
-- the bidder refunds only if it never tried to claim (the claim flag is saved before "sold" can be written); the seller drains
-- its payout queue first, and the winner delivers the payout to that queue (durable, idempotent by payout id) BEFORE the business
-- is saved as theirs, and only while the sold record is more than SKEW from expiring, so a seller who finds the record gone and
-- no payout queued knows the winner never got the business.
-- Save: s.pauc = { mine = {id = {x = shop, min, e, fee, pend, hi, hb, hn}},  -- my listings (the business is held here while listed)
--                  esc = {id = {amt, k, c, lv, e, sn, claim}},                -- my bids: cash held in escrow (claim: when I first tried to claim it)
--                  pay = {pid = payout}, out = {pid = payout}, done = {pid = t} } -- payouts to collect / to deliver / collected
-- Every step writes the player's save before it touches the shared listing or a payout queue (and stops, undoing its change, if the save
-- fails), so a crash or a failed call is put right by the next sweep: a listing that never got written returns the business (and the
-- fee); a bid that didn't land returns its escrow.
local P = { KEY = "pauc" }
P.LEN = 24 * 3600 -- BAC.len (one real day)
P.FEE = 0.05 -- BAC.fee: off the final price
P.RAISE = 1.05 -- BAC.raise
P.MAXOPEN = 3 -- BAC.maxOpen
P.GRACE = 7 * 24 * 3600 -- BAC.grace
P.LFEE, P.LMIN, P.LMAX = 0.01, 50, 25e4 -- BAC.lfee / lmin / lmax
P.CAP = 5e11 -- BAC.cap (same as a player transfer)
P.RTTL = 45 * 86400 -- MemoryStore expiry of every listing write (the maximum): a sold/back result is written once, never removed early
P.TTL = P.RTTL -- (old name)
P.SKEW = 86400 -- margin on every time rule that reads a missing record (far above any server clock skew)
-- a missing record past this time may be an expired "sold" result (before it, it was never sold)
function P.Late(e, now)
	return now >= (tonumber(e) or 0) + P.RTTL - P.SKEW
end
-- expiry of a "sold" record written by the old code (before RTTL): LEN + GRACE + 7 days from the write. Such a record can expire
-- before e + RTTL - SKEW, so a claimed escrow whose record is gone past max(e, claim) + OLD_TTL is spent too (transitional rule)
P.OLD_TTL = P.LEN + P.GRACE + 7 * 86400
P.KEEP = 60 * 86400 -- collected payout ids are remembered at least this long, and until the payout queue no longer holds them (so one can't be collected twice)
P.ESCMAX = 10 -- escrowed bids checked per sweep (the rest wait for the next sweeps, in turn)
P.DOWN = "Business auctions are unavailable here (they need a live Roblox server with API services on)"
P.BUSY = "The auction service didn't answer. Nothing is lost: it's put right within a minute"

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	if a < 100 and a ~= math.floor(a) then
		return ("%s$%.2f"):format(v < 0 and "-" or "", a)
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
P.money = money

function P.S(s)
	local a = type(s.pauc) == "table" and s.pauc or {}
	for _, k in ipairs({ "mine", "esc", "pay", "out", "done" }) do
		if type(a[k]) ~= "table" then
			a[k] = {}
		end
	end
	s.pauc = a
	return a
end
function P.MinBid(a)
	if (a.hb or 0) ~= 0 then
		return math.ceil((a.hi or 0) * P.RAISE)
	end
	return math.max(1, a.min or 1)
end
function P.Fee(v)
	return math.floor(math.min(P.LMAX, math.max(P.LMIN, (tonumber(v) or 0) * P.LFEE)) * 100 + 0.5) / 100
end
function P.Net(amt)
	return math.floor(math.max(0, math.min(P.CAP, tonumber(amt) or 0)) * (1 - P.FEE) + 0.5)
end
function P.Id(uid, shopId)
	return tostring(uid) .. "_" .. tostring(shopId)
end
function P.PayId(a)
	return tostring(a.id) .. "_" .. tostring(a.e)
end
function P.Count(s)
	local n = 0
	for _ in pairs(P.S(s).mine) do
		n += 1
	end
	return n
end
-- cash held in escrow on my bids
function P.Held(s)
	local t = 0
	for _, e in pairs(P.S(s).esc) do
		t += tonumber(e.amt) or 0
	end
	return t
end
-- net worth: escrow is still my cash; a payout waiting to be collected is money owed to me
function P.Worth(s)
	if type(s.pauc) ~= "table" then
		return 0
	end
	local t = P.Held(s)
	for _, p in pairs(s.pauc.pay or {}) do
		t += P.Net(p.amt)
	end
	return t
end
-- open listings from a sorted-map range, soonest ending first
function P.Browse(items, now)
	local out = {}
	for _, it in ipairs(items or {}) do
		local a = it.value or it
		if type(a) == "table" and a.st == "open" and (a.e or 0) > now then
			table.insert(out, a)
		end
	end
	table.sort(out, function(x, y)
		return (x.e or 0) < (y.e or 0)
	end)
	return out
end

-- one action per player at a time (requests yield while the services answer)
local busy = {}
local function lock(uid)
	if busy[uid] then
		return false
	end
	busy[uid] = true
	return true
end
local function unlock(uid)
	busy[uid] = nil
end
local rot = {} -- where each player's next escrow check starts (P.ESCMAX per sweep, in turn)
function P.Forget(uid)
	rot[uid] = nil
end
local function nm(ctx, k, c)
	return (ctx.bizName and ctx.bizName(k) or tostring(k)), (ctx.cityName and ctx.cityName(c) or tostring(c))
end
local function shopIdx(s, id)
	for i, x in ipairs(s.shops or {}) do
		if x.id == id then
			return i, x
		end
	end
	return nil, nil
end

-- why this business can't be listed ("" if it can)
function P.Can(s, ctx, x)
	if not x then
		return "You don't own it"
	end
	if x.cn then
		return "Your own brand can't be sold"
	end
	if ctx.unh and ctx.unh(x.city) then
		local _, cn = nm(ctx, x.k, x.city)
		return cn .. " is uninhabitable"
	end
	local A = P.S(s)
	if A.mine[P.Id(ctx.uid, x.id)] then
		return "Already on auction"
	end
	if P.Count(s) >= P.MAXOPEN then
		return ("Up to %d auctions at a time"):format(P.MAXOPEN)
	end
	local f = P.Fee(ctx.value(x))
	if (s.cash or 0) < f then
		return "The listing fee is " .. money(f)
	end
	return ""
end

-- the business comes back to the seller (and the fee, if the listing never reached the auction house)
local function giveBack(s, A, id, m, refundFee)
	A.mine[id] = nil
	s.shops = s.shops or {}
	local _, have = shopIdx(s, m.x.id)
	if not have then
		table.insert(s.shops, m.x)
	end
	if refundFee then
		s.cash += m.fee or 0
	end
end

function P.List(s, ctx, st, shopId, min)
	if not lock(ctx.uid) then
		return false, "One moment…"
	end
	local ok, a, b = pcall(function()
		local i, x = shopIdx(s, tonumber(shopId))
		local why = P.Can(s, ctx, x)
		if why ~= "" then
			return false, why
		end
		min = math.floor((tonumber(min) or 0) + 0.5)
		if not (min >= 1) then
			return false, "Enter a starting price"
		end
		min = math.min(P.CAP, min)
		local A, id, fee, e = P.S(s), P.Id(ctx.uid, x.id), P.Fee(ctx.value(x)), ctx.now + P.LEN
		local bn, cn = nm(ctx, x.k, x.city)
		-- hold the business and take the fee in the save first
		table.remove(s.shops, i)
		s.cash -= fee
		A.mine[id] = { x = x, min = min, e = e, fee = fee, pend = true, hi = 0, hb = 0, hn = "" }
		if not ctx.save() then
			-- nothing durable yet: undo and leave the auction house untouched
			A.mine[id] = nil
			s.cash += fee
			table.insert(s.shops, math.min(i, #s.shops + 1), x)
			return false, P.BUSY
		end
		local rec = { id = id, uid = ctx.uid, name = ctx.name, c = x.city, k = x.k, lv = x.level or 1, menu = x.menu, min = min, hi = 0, hb = 0, hn = "", e = e, st = "open", at = ctx.now }
		local refused
		local okU, v = st.update(id, function(old)
			refused = nil
			if old and old.st ~= "back" then
				refused = "Already on auction"
				return nil
			end
			return rec
		end)
		if okU and v then
			A.mine[id].pend = nil
			return true, ("🔨 %s in %s is up for auction for 24 h (from %s). Listing fee %s"):format(bn, cn, money(min), money(fee))
		elseif okU then
			giveBack(s, A, id, A.mine[id], true)
			ctx.save()
			return false, refused or "Couldn't list"
		end
		return false, P.BUSY
	end)
	unlock(ctx.uid)
	if not ok then
		error(a)
	end
	return a, b
end

function P.Bid(s, ctx, st, id, amt)
	if ctx.dev then
		return false, "The developer account can't bid in player auctions"
	end
	if not lock(ctx.uid) then
		return false, "One moment…"
	end
	local ok, r1, r2 = pcall(function()
		amt = math.floor((tonumber(amt) or 0) + 0.5)
		id = tostring(id)
		local okG, a = st.get(id)
		if not okG then
			return false, P.BUSY
		end
		if not a or a.st ~= "open" or ctx.now >= (a.e or 0) then
			return false, "This auction has ended"
		end
		if a.uid == ctx.uid then
			return false, "That's your own auction"
		end
		if a.hb == ctx.uid then
			return false, "You're already the top bidder"
		end
		local mb = P.MinBid(a)
		if not (amt >= mb) then
			return false, "Bid at least " .. money(mb)
		end
		if amt > P.CAP then
			return false, "Bids are capped at " .. money(P.CAP)
		end
		local blk = ctx.block and ctx.block(a.k, a.c) or ""
		if blk ~= "" then
			return false, blk
		end
		local A = P.S(s)
		local old = A.esc[id]
		local held = old and tonumber(old.amt) or 0
		if (s.cash or 0) < amt - held then
			return false, "Needs " .. money(amt - held)
		end
		-- escrow: the cash leaves the bidder's cash in the save before the bid is placed
		s.cash -= amt - held
		A.esc[id] = { amt = amt, k = a.k, c = a.c, lv = a.lv, e = a.e, sn = a.name }
		if not ctx.save() then
			s.cash += amt - held
			A.esc[id] = old
			return false, P.BUSY
		end
		local refused
		local okU, v = st.update(id, function(cur)
			refused = nil
			if not cur or cur.st ~= "open" or ctx.now >= (cur.e or 0) then
				refused = "This auction has ended"
				return nil
			end
			if cur.uid == ctx.uid or cur.hb == ctx.uid then
				refused = "You're already the top bidder"
				return nil
			end
			if amt < P.MinBid(cur) then
				refused = "Someone bid higher first. Try again"
				return nil
			end
			cur.hi, cur.hb, cur.hn = amt, ctx.uid, ctx.name
			return cur
		end)
		local bn, cn = nm(ctx, a.k, a.c)
		if okU and v then
			return true, ("🔨 You bid %s on %s in %s. It's held in escrow until you're outbid"):format(money(amt), bn, cn)
		elseif okU then
			s.cash += amt - held
			A.esc[id] = old
			ctx.save()
			return false, refused or "Couldn't bid"
		end
		return false, P.BUSY
	end)
	unlock(ctx.uid)
	if not ok then
		error(r1)
	end
	return r1, r2
end

-- seller's payout queue -> s.pauc.pay (deduplicated by payout id), then the delivered ids are cleared from the queue
local function drain(s, ctx, st, A, log)
	local okQ, q = st.qget(ctx.uid)
	if not okQ then
		return false
	end
	q = type(q) == "table" and q or {}
	-- every payout is paid however old it is (a seller may be away for months); a collected id stays in A.done until the
	-- queue no longer holds it, so a replay is cleared and never paid twice. A payout older than KEEP is only paid while
	-- A.mine still holds its listing (Collect, drain and the sold branch clear it), so a replay after its A.done id was
	-- pruned is cleared from the queue but not paid again
	local inq, drop = {}, {}
	local added, n0, clear = {}, #log, false
	for _, p in ipairs(q) do
		if type(p) == "table" and p.id then
			inq[p.id] = true
			if not A.pay[p.id] and not A.done[p.id] and ctx.now - (tonumber(p.t) or 0) > P.KEEP and not A.mine[p.a] then
				drop[p.id] = true
			elseif not A.pay[p.id] and not A.done[p.id] then
				table.insert(added, { p.id, p.a, A.mine[p.a] })
				A.pay[p.id] = p
				A.mine[p.a] = nil
				local bn, cn = nm(ctx, p.k, p.c)
				table.insert(log, ("🔨 %s bought your %s in %s for %s. Collect %s in Biz Auctions"):format(tostring(p.fn or "A player"), bn, cn, money(tonumber(p.amt) or 0), money(P.Net(p.amt))))
			end
			clear = true
		end
	end
	if clear then
		-- the payouts must be in the saved game before they leave the queue
		if not ctx.save() then
			for i = #added, 1, -1 do
				local r = added[i]
				A.pay[r[1]] = nil
				if r[3] then
					A.mine[r[2]] = r[3]
				end
			end
			for i = #log, n0 + 1, -1 do
				log[i] = nil
			end
			return false
		end
		local left
		local okU = st.qupdate(ctx.uid, function(cur)
			left = {}
			if type(cur) ~= "table" then
				return nil
			end
			local keep = {}
			for _, p in ipairs(cur) do
				if not (type(p) == "table" and p.id and (A.pay[p.id] or A.done[p.id] or drop[p.id])) then
					table.insert(keep, p)
					if type(p) == "table" and p.id then
						left[p.id] = true
					end
				end
			end
			if #keep == #cur then
				return nil
			end
			return keep
		end)
		if okU and left then
			inq = left
		end
	end
	-- collected ids older than KEEP are forgotten once the queue doesn't hold them
	local ch = false
	for pid, t in pairs(A.done) do
		if ctx.now - (tonumber(t) or 0) > P.KEEP and not inq[pid] then
			A.done[pid] = nil
			ch = true
		end
	end
	return true, ch
end

-- a listing that is no longer in the auction house: sold (the payout is in the queue) or never written / expired (take it back)
local function settleGone(s, ctx, st, A, id, m, log)
	if not drain(s, ctx, st, A, log) then
		return false
	end
	if not A.mine[id] then
		return true
	end
	local bn, cn = nm(ctx, m.x.k, m.x.city)
	giveBack(s, A, id, m, m.pend)
	table.insert(log, ("🔨 %s in %s is back with you%s"):format(bn, cn, m.pend and (" (listing fee " .. money(m.fee or 0) .. " refunded)") or ""))
	return true
end

-- deliver payouts the winner owes (old saves only: A.out held them until the seller's queue had them; the sold record is kept)
local function pushOut(s, ctx, st, A)
	local any = false
	for pid, p in pairs(A.out) do
		local okQ = st.qupdate(p.to, function(q)
			q = type(q) == "table" and q or {}
			for _, y in ipairs(q) do
				if type(y) == "table" and y.id == pid then
					return nil
				end
			end
			table.insert(q, p)
			return q
		end)
		if okQ then
			A.out[pid] = nil
			any = true
		end
	end
	return any
end

-- winner: the listing is "sold" to me; the payout goes into the seller's queue first (idempotent by id), then the business is mine
local function finish(s, ctx, st, A, id, a, e, log)
	local paid = tonumber(e.amt) or 0
	local hi = tonumber(a.hi) or 0
	local p = { id = P.PayId(a), a = id, to = a.uid, from = ctx.uid, fn = ctx.name, amt = hi, k = a.k, c = a.c, lv = a.lv, t = ctx.now }
	local okQ = st.qupdate(a.uid, function(q)
		q = type(q) == "table" and q or {}
		for _, y in ipairs(q) do
			if type(y) == "table" and y.id == p.id then
				return nil
			end
		end
		table.insert(q, p)
		return q
	end)
	if not okQ then
		return false -- the record stays "sold" to me: the next sweep tries again
	end
	s.cash += paid - hi -- any extra escrow comes back (and a shortfall is charged)
	A.esc[id] = nil
	s.shops = s.shops or {}
	s.nextId = s.nextId or (#s.shops + 1)
	local nid = s.nextId
	local x = { id = nid, k = a.k, city = a.c, level = a.lv or 1, menu = a.menu } -- fresh record: no ot/go/gb/ge, so no grand opening or boost carries over to the new owner
	table.insert(s.shops, x)
	s.nextId += 1
	local bn, cn = nm(ctx, a.k, a.c)
	table.insert(log, ("🔨 You won the auction: %s Lv %d in %s for %s"):format(bn, a.lv or 1, cn, money(hi)))
	if not ctx.save() then
		-- not durable: undo (the listing stays "sold" to me, so the next sweep claims it again; the queued payout is the same id)
		s.cash -= paid - hi
		A.esc[id] = e
		for i = #s.shops, 1, -1 do
			if s.shops[i] == x then
				table.remove(s.shops, i)
				break
			end
		end
		if s.nextId == nid + 1 then
			s.nextId = nid
		end
		log[#log] = nil
		return false
	end
	return true
end

-- seller takes the business back (st "back"): before any bid, after an end with no bids, or 7 days after an unclaimed end
local function takeBack(s, ctx, st, A, id, m, log)
	if m.pend then
		-- the listing may have landed: if it is open, the save must stop saying "listing…" before "back" is written
		-- (a reload would otherwise refund the fee); if it never landed, the update below finds it gone and refunds
		local okG, cur = st.get(id)
		if not okG then
			return false, P.BUSY
		end
		if cur and cur.st == "open" then
			m.pend = nil
			if not ctx.save() then
				m.pend = true
				return false, P.BUSY
			end
		end
	end
	local why
	local okU, v = st.update(id, function(a)
		why = nil
		if not a then
			why = "gone"
			return nil
		end
		if a.st ~= "open" then
			why = a.st == "back" and "gone" or "sold"
			return nil
		end
		if (a.hb or 0) ~= 0 and ctx.now < (a.e or 0) + P.GRACE then
			why = "bids"
			return nil
		end
		a.st, a.rt = "back", ctx.now
		return a
	end)
	if not okU then
		return false, P.BUSY
	end
	local bn, cn = nm(ctx, m.x.k, m.x.city)
	if v then
		giveBack(s, A, id, m, false)
		ctx.save() -- if this fails, the "back" record settles the next sweep after a reload
		table.insert(log, ("🔨 %s in %s is back with you"):format(bn, cn))
		return true, log[#log]
	elseif why == "gone" then
		if settleGone(s, ctx, st, A, id, m, log) then
			return true, log[#log]
		end
		return false, P.BUSY
	elseif why == "bids" then
		return false, "It already has bids: it sells when the auction ends"
	end
	return false, "It has been sold: the payout appears here shortly"
end

function P.Cancel(s, ctx, st, id)
	id = tostring(id)
	local A = P.S(s)
	local m = A.mine[id]
	if not m then
		return false, "Not your listing"
	end
	if not lock(ctx.uid) then
		return false, "One moment…"
	end
	local ok, r1, r2 = pcall(function()
		local log = {}
		local a, b = takeBack(s, ctx, st, A, id, m, log)
		ctx.save()
		return a, b
	end)
	unlock(ctx.uid)
	if not ok then
		error(r1)
	end
	return r1, r2
end

-- seller collects a payout: 95% of the top bid. It is already in the save, so this can't be collected twice.
function P.Collect(s, ctx, st, pid)
	local A = P.S(s)
	pid = tostring(pid)
	local p = A.pay[pid]
	if not p then
		return false, "Nothing to collect"
	end
	local net = P.Net(p.amt)
	A.pay[pid] = nil
	A.done[pid] = ctx.now
	A.mine[p.a] = nil
	s.cash += net
	s.earned = (s.earned or 0) + net
	ctx.save()
	local bn, cn = nm(ctx, p.k, p.c)
	return true, ("🔨 +%s for your %s in %s (after the %d%% fee)"):format(money(net), bn, cn, math.floor(P.FEE * 100 + 0.5))
end

-- every 30 s per player online: deliver owed payouts, pick up my payouts, settle my listings, refund or claim my bids
function P.Sweep(s, ctx, st, opts)
	local log = {}
	if not lock(ctx.uid) then
		return log
	end
	local ok, err = pcall(function()
		local A = P.S(s)
		local ch = false -- an unsaved change in my save (steps that touch shared storage save for themselves first)
		if next(A.out) and pushOut(s, ctx, st, A) then
			ch = true
		end
		if next(A.mine) or (opts and opts.queue) then
			local _, pruned = drain(s, ctx, st, A, log)
			if pruned then
				ch = true
			end
		end
		local ids = {}
		for id in pairs(A.mine) do
			table.insert(ids, id)
		end
		for _, id in ipairs(ids) do
			local m = A.mine[id]
			local okG, a = true, nil
			if m then
				okG, a = st.get(id)
			end
			if m and okG and A.mine[id] == m then
				if not a then
					settleGone(s, ctx, st, A, id, m, log)
					if A.mine[id] ~= m then
						ch = true
					end
				elseif a.st == "sold" then
					-- the winner claimed; their payout may not be in my queue yet: book it from the listing (same id, so never twice)
					local pid = P.PayId(a)
					if not A.pay[pid] and not A.done[pid] then
						A.pay[pid] = { id = pid, a = id, to = a.uid, from = a.hb, fn = a.hn, amt = a.hi, k = a.k, c = a.c, lv = a.lv, t = ctx.now }
						local bn, cn = nm(ctx, a.k, a.c)
						table.insert(log, ("🔨 %s won your %s in %s. Collect %s in Biz Auctions"):format(tostring(a.hn), bn, cn, money(P.Net(a.hi))))
					end
					A.mine[id] = nil
					ch = true
				elseif a.st == "back" then
					-- taken back earlier (a crash before the record was removed), or a stale record when my new listing never landed
					local bn, cn = nm(ctx, m.x.k, m.x.city)
					giveBack(s, A, id, m, m.pend)
					table.insert(log, ("🔨 %s in %s is back with you%s"):format(bn, cn, m.pend and (" (listing fee " .. money(m.fee or 0) .. " refunded)") or ""))
					if not ctx.save() then
						ch = true
					end
				else
					local wasPend = m.pend
					if m.pend or m.hi ~= a.hi or m.hb ~= a.hb or m.hn ~= a.hn or m.e ~= a.e then
						m.pend, m.hi, m.hb, m.hn, m.e = nil, a.hi, a.hb, a.hn, a.e
						ch = true
					end
					local hb = (a.hb or 0) ~= 0
					if (not hb and ctx.now >= a.e) or (hb and ctx.now >= a.e + P.GRACE) then
						-- the saved game must stop saying "listing…" before "back" is written, or a reload would refund the fee
						if wasPend and not ctx.save() then
							m.pend = true
						else
							takeBack(s, ctx, st, A, id, m, log)
						end
						if A.mine[id] ~= m then
							ch = true
						end
					end
				end
			end
		end
		-- my bids, P.ESCMAX per sweep in turn
		ids = {}
		for id in pairs(A.esc) do
			table.insert(ids, id)
		end
		table.sort(ids)
		local n = #ids
		local from = n > 0 and (rot[ctx.uid] or 0) % n or 0
		rot[ctx.uid] = from + math.min(n, P.ESCMAX)
		for j = 1, math.min(n, P.ESCMAX) do
			local id = ids[(from + j - 1) % n + 1]
			local e = A.esc[id]
			local okG, a = true, nil
			if e then
				okG, a = st.get(id)
			end
			if e and okG and A.esc[id] == e then
				local top = a and a.hb == ctx.uid
				local bn, cn = nm(ctx, e.k, e.c)
				local sold = a and a.st == "sold" and top
				local gone = not a and e.claim and (P.Late(e.e, ctx.now) or ctx.now >= math.max(tonumber(e.e) or 0, tonumber(e.claim) or 0) + P.OLD_TTL)
				if gone or (sold and ctx.now >= (tonumber(a.rt) or tonumber(a.e) or 0) + P.RTTL - P.SKEW) then
					-- I tried to claim it (the flag is saved before "sold" can be written) and the record is gone past the margin,
					-- (or past an old-code record's shorter expiry, P.OLD_TTL after the claim), or my "sold" record is about to expire: it may have been sold to me and the seller paid from the record or
					-- given the business back. Refunding could pay twice, so the escrow is settled as spent. A missing record I
					-- never claimed, or one gone before e + RTTL - SKEW, was never sold: refunded below.
					A.esc[id] = nil
					table.insert(log, ("🔨 The auction for %s in %s ended long ago and its record has expired: the %s escrow can't be returned"):format(bn, cn, money(tonumber(e.amt) or 0)))
					ch = true
				elseif not a or a.st == "back" or not top then
					local amt = tonumber(e.amt) or 0
					A.esc[id] = nil
					s.cash += amt
					table.insert(log, (a and a.st == "open") and ("🔨 Outbid on %s in %s: %s back from escrow"):format(bn, cn, money(amt)) or ("🔨 Auction for %s in %s closed: %s back from escrow"):format(bn, cn, money(amt)))
					ch = true
				elseif sold then
					finish(s, ctx, st, A, id, a, e, log)
				else
					if (tonumber(e.amt) or 0) > (a.hi or 0) then
						-- a raise that never landed
						s.cash += e.amt - a.hi
						e.amt = a.hi
						ch = true
					end
					if e.e ~= a.e then
						e.e = a.e
						ch = true
					end
					local late = ctx.now >= (a.e or 0) + P.GRACE
					local claim = ctx.now >= (a.e or 0) and not late
					if late then
						-- the claim window is over: the auction goes back (the seller gets the business, I get my escrow)
						local okU, v = st.update(id, function(cur)
							if not cur or cur.st ~= "open" or (cur.hb or 0) == 0 or ctx.now < (cur.e or 0) + P.GRACE then
								return nil
							end
							cur.st, cur.rt = "back", ctx.now
							return cur
						end)
						if okU and v then
							local amt = tonumber(e.amt) or 0
							A.esc[id] = nil
							s.cash += amt
							table.insert(log, ("🔨 Your win on %s in %s wasn't claimed within 7 days: %s back from escrow"):format(bn, cn, money(amt)))
							ch = true
						end
					end
					if claim and not e.claim then
						-- the claim flag (when I first tried) is in the saved game before "sold" can be written
						e.claim = ctx.now
						if not ctx.save() then
							e.claim = nil
							claim = false
						end
					end
					if claim then
						local okU, v = st.update(id, function(cur)
							if not cur or cur.st ~= "open" or cur.hb ~= ctx.uid or ctx.now < (cur.e or 0) or ctx.now >= (cur.e or 0) + P.GRACE then
								return nil
							end
							cur.st, cur.rt = "sold", ctx.now
							return cur
						end)
						if okU and v then
							finish(s, ctx, st, A, id, v, e, log)
						end
					end
				end
			end
		end
		if ch then
			ctx.save()
		end
	end)
	unlock(ctx.uid)
	if not ok then
		error(err)
	end
	return log
end

-- ---------- phone app (client only; game services are used only while drawing) ----------
local ui = { sel = nil, more = nil, arm = nil }
local function left(t)
	local sec = math.max(0, (t or 0) - os.time())
	if sec >= 3600 then
		return ("%d h %d min"):format(math.floor(sec / 3600), math.floor(sec % 3600 / 60))
	end
	return ("%d min"):format(math.ceil(sec / 60))
end
local function appUI(body, kit)
	local s, T = kit.state, kit.T
	local RS = game:GetService("ReplicatedStorage")
	local Shared = RS:WaitForChild("Shared")
	local Data = require(Shared:WaitForChild("GameData"))
	local Retail = require(Shared:WaitForChild("Retail"))
	local me = game:GetService("Players").LocalPlayer.UserId
	local now = os.time()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function bn(k)
		local b = Retail.ByKey[k]
		return b and b.name or tostring(k)
	end
	local function cn(c)
		local x = Data.Cities[c]
		return x and x.name or "?"
	end
	local A = type(s.pauc) == "table" and s.pauc or {}
	txt("🔨 Business auctions", T.ink, 15, kit.BOLD)
	txt(("Players selling to players · 24 h · %d%% listing fee (%s–%s) · %d%% sale fee · bids rise %d%%"):format(math.floor(P.LFEE * 100 + 0.5), money(P.LMIN), money(P.LMAX), math.floor(P.FEE * 100 + 0.5), math.floor((P.RAISE - 1) * 100 + 0.5)))
	local up = RS:GetAttribute("PAucOk")
	if up ~= true then
		txt(up == false and P.DOWN or "Connecting to the auction house…", T.bad or T.muted)
	end
	-- payouts to collect
	local pays = {}
	for pid, p in pairs(A.pay or {}) do
		table.insert(pays, { pid, p })
	end
	if #pays > 0 then
		n += 1
		kit.section(body, "Payouts", n)
		for _, q in ipairs(pays) do
			local p = q[2]
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("Payout: %s · %s"):format(bn(p.k), cn(p.c)), 13, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s paid %s · you get %s after the %d%% fee"):format(tostring(p.fn or "A player"), money(tonumber(p.amt) or 0), money(P.Net(p.amt)), math.floor(P.FEE * 100 + 0.5)), 12, T.muted, kit.SANS, 2)
			kit.pill(kit.buttons(r, 3), "Collect " .. money(P.Net(p.amt)), "solid", function()
				kit.act("pauc", "collect", q[1])
			end)
		end
	end
	-- my listings
	local mine = {}
	for id, m in pairs(A.mine or {}) do
		table.insert(mine, { id, m })
	end
	n += 1
	kit.section(body, ("Your listings (%d/%d)"):format(#mine, P.MAXOPEN), n)
	if #mine == 0 then
		txt("None. Put a business up below.")
	end
	for _, q in ipairs(mine) do
		local m, x = q[2], q[2].x or {}
		local hb, ended = (m.hb or 0) ~= 0, now >= (m.e or 0)
		n += 1
		local r = kit.row(body, n)
		kit.text(r, ("%s · %s · Lv %d"):format(bn(x.k), cn(x.city), x.level or 1), 13, T.ink, kit.BOLD, 1)
		kit.text(r, (m.pend and "Listing… · " or "") .. (hb and ("top bid %s by %s"):format(money(m.hi or 0), tostring(m.hn)) or ("starts at %s, no bids yet"):format(money(m.min or 0))) .. " · " .. (ended and (hb and ("ended, waiting for %s to claim"):format(tostring(m.hn)) or "ended") or (left(m.e) .. " left")), 12, T.muted, kit.SANS, 2)
		if not m.pend and (not hb or now >= (m.e or 0) + P.GRACE) then
			kit.pill(kit.buttons(r, 3), ended and "Take back" or "Cancel", "ghost", function()
				kit.act("pauc", "cancel", q[1])
			end)
		end
	end
	-- open auctions (mirrored by the server into ReplicatedStorage.PAUC)
	local list = {}
	pcall(function()
		list = game:GetService("HttpService"):JSONDecode(RS:GetAttribute("PAUC") or "[]")
	end)
	local held = P.Held(s)
	n += 1
	kit.section(body, "Open auctions", n)
	if held > 0 then
		txt(("You hold %s in escrow on your bids"):format(money(held)), T.ink)
	end
	local shown = 0
	for _, a in ipairs(type(list) == "table" and list or {}) do
		if a.uid ~= me and a.st == "open" and (a.e or 0) > now then
			shown += 1
			local top = a.hb == me
			local mb = P.MinBid(a)
			local need = mb - ((A.esc or {})[a.id] and tonumber(A.esc[a.id].amt) or 0)
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s · %s · Lv %d%s"):format(bn(a.k), cn(a.c), a.lv or 1, top and "  ·  Top bid: you" or ""), 13, top and (T.good or T.ink) or T.ink, kit.BOLD, 1)
			local inc = 0
			pcall(function()
				inc = Retail.Profit({ k = a.k, city = a.c, level = a.lv or 1 }, s)
			end)
			kit.text(r, ("From %s · %s · %s left%s"):format(tostring(a.name), (a.hb or 0) ~= 0 and ("top bid %s by %s"):format(money(a.hi or 0), tostring(a.hn)) or ("starts at %s"):format(money(a.min or 1)), left(a.e), inc > 0 and (" · earns about %s/hr"):format(money(inc)) or ""), 12, T.muted, kit.SANS, 2)
			if not top then
				local b = kit.buttons(r, 3)
				if ui.more == a.id then
					for _, f in ipairs({ 1.1, 1.25, 1.5, 2, 3 }) do
						local v = math.min(P.CAP, math.ceil(mb * f))
						if v - (mb - need) <= (s.cash or 0) then -- mb - need = cash already held on this auction
							kit.pill(b, money(v), "chip", function()
								ui.more = nil
								kit.act("pauc", "bid", a.id, v)
							end)
						end
					end
					kit.pill(b, "Cancel", "ghost", function()
						ui.more = nil
						kit.repaint()
					end)
				else
					kit.pill(b, ui.arm == a.id and "Tap again to bid" or ("Bid " .. money(mb)), (s.cash or 0) >= need and "solid" or "ghost", function()
						if ui.arm ~= a.id then
							ui.arm = a.id
							kit.repaint()
							return
						end
						ui.arm = nil
						kit.act("pauc", "bid", a.id, mb)
					end)
					kit.pill(b, "Bid more…", "chip", function()
						ui.more = a.id
						kit.repaint()
					end)
				end
			end
		end
	end
	if shown == 0 then
		txt("No other auctions open right now.")
	end
	-- put a business up
	n += 1
	kit.section(body, "Auction a business", n)
	txt(("The business leaves your empire while it's listed. Listing costs %d%% of its sale value (not refunded); the auction runs 24 h."):format(math.floor(P.LFEE * 100 + 0.5)))
	for _, x in ipairs(s.shops or {}) do
		local b = Retail.ByKey[x.k]
		if b and not x.cn then
			local v = Retail.Value(b, Data.Cities[x.city], x.level or 1, x.ls) * (x.cm or 1)
			local fee = P.Fee(v)
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s · %s · Lv %d"):format(b.name, cn(x.city), x.level or 1), 13, T.ink, kit.BOLD, 1)
			kit.text(r, ("Sells to the game for %s · listing fee %s"):format(money(v), money(fee)), 12, T.muted, kit.SANS, 2)
			local bt = kit.buttons(r, 3)
			if ui.sel == x.id then
				for _, f in ipairs({ 0.5, 1, 1.5, 2, 3 }) do
					local p = math.max(1, math.floor(v * f + 0.5))
					kit.pill(bt, "From " .. money(p), "chip", function()
						ui.sel = nil
						kit.act("pauc", "list", x.id, p)
					end)
				end
				kit.pill(bt, "Cancel", "ghost", function()
					ui.sel = nil
					kit.repaint()
				end)
			else
				kit.pill(bt, "Auction", "solid", function()
					ui.sel = x.id
					kit.repaint()
				end)
			end
		end
	end
end
P.APPS = { bauc = { { "bauc", "Biz Auctions", "9a3412", "🔨" }, appUI } }
return P

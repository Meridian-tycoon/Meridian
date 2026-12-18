-- Player markets, part 1: the online GOODS exchange (web PMX / PMXCFG, gxList, gxCancel, gxBuy, gxClaim, gxTidy, gxIdle, gxHtml,
-- gxPhone; Firestore gdask / gdsale). Players list goods from a logistics center; other players buy them (whole units, any part of a
-- lot), the goods land in the buyer's warehouse in that city (one of the buyer's free vehicles drives there to fetch them), and the
-- seller is paid the price minus the 2% market fee (FEE) the next time their game is open. Fuel (fu) and ore (ore) lots come in later
-- PRs and reuse this module: listings are keyed generically by kind ("<kind>:<id>").
--
-- Rules and flow only: no Roblox services are touched at load, storage is injected (roblox/tools/test_pmarket.luau). On Roblox:
--   st = { get(key) -> ok, lot|nil        lots live in a MemoryStore sorted map shared by every server, keyed
--                                        "<kind>:<TMAX - listed at, 10 digits>-<uid>-<GUID>" so a key-order read is newest first
--          update(key, fn) -> ok, lot|nil atomic (UpdateAsync): fn(old) returns the new lot, or nil to leave it (= refused)
--          remove(key) -> ok
--          qget(uid) -> ok, box|nil        each seller's payout inbox, in a DataStore: {q = {sale}, done = {id = t}}
--          qupdate(uid, fn) -> ok }        same inbox format and Deliver as Send Money (Shared/Online.lua)
--   ctx = { uid, name, now, syncing (in the Online.JOIN window), id() -> "<uid>-<GUID>", save() -> ok, city(ci) -> {name}|nil, good(g) -> {name, gov}|nil, hasHQ(ci), lcInv(ci) -> inv|nil,
--           lcSub(ci, g, q), back(ci, g, q, src) -> "logistics center"|"warehouse", hasWh(ci), room(ci) -> tonnes, tpu(g),
--           idle() -> {vehicle}, capU(v, g), vname(v), fetch(v, ci, g, q) -> seconds, toWh(ci, g, q) }
-- Lot {id, k, uid, name, c, g, q, px, at, st = "open"|"x", rq, sold = {saleId = {q, a, b, n, t}}}: q is what is still for sale;
--   a cancel sets st "x" and moves q to rq (handed back to the seller). Every buy that lands is recorded in sold (kept until the lot
--   is removed), so a buy whose answer was lost is settled exactly once.
-- Lot keys and sale ids come from ctx.id() (a GUID), never from a counter in the save: a stale save loaded again can't reuse one.
-- Save: s.pmk = {
--   esc  = {key = {k, c, g, q, px, at, src, pend, x}}  my lots: goods held here until sold or handed back (pend: lot not confirmed yet)
--   buy  = {sid = {key, k, c, g, q, px, amt, to, sn, v, t}} my purchases whose cash is taken but not settled yet
--   out  = {sid = sale}                                payouts I owe a seller, until their inbox has them
--   done = {sid = t} }                                 sales I was paid for (from the lot or my inbox), so none is paid twice
--                                                      (ids still on a live lot are always kept; the rest at most DONEMAX)
-- Saves: an action saves first (undone if it fails); a sweep saves only where a shared write needs it first (before claiming the
-- inbox, before tombstoning and removing a closed lot) and once at the end if anything else changed. Payouts delivered to an inbox
-- (Online.Deliver, idempotent by id) are not saved on their own: an unsaved delivery is simply delivered again.
-- Nothing runs in a player's Online.JOIN window (ctx.syncing): actions are refused and sweeps skipped, as for Send Money.
-- Order of writes (as Send Money / Biz Auctions): my save first (undone if it fails), then the shared lot, then the inbox. The seller
-- removes a lot only once it is closed (sold out or cancelled), every sale on it is paid and every sale id is a tombstone in their
-- inbox, so a buyer who lost the answer can still tell whether their buy landed.
local O = script and require(script.Parent:WaitForChild("Online")) or require("./Online")
local Data -- GameData, loaded on first use (M.Worth)
local function data()
	if not Data then
		Data = script and require(script.Parent:WaitForChild("GameData")) or require("./GameData")
	end
	return Data
end

local M = { KEY = "pmkt" }
M.FEE = 0.02 -- web FEE (market fee taken from the seller in gxClaim)
M.QMAX = 1e9 -- PMXCFG.qMax: units per listing
M.AMTMAX = 1e13 -- gxClaim pays a sale only up to this (so a lot can't be worth more)
M.TTL = 45 * 86400 -- MemoryStore's longest expiry; reset on every write. An untouched lot expires and its goods go back
M.SOLDMAX = 250 -- sales one lot can record (a full lot refuses buys; relist to sell more)
M.KEEP = 60 * 86400 -- paid ids and inbox tombstones are kept this long (longer than a lot can live untouched)
M.MAXOPEN = 10 -- lots one seller can have at a time (open, listing, or closed and waiting to be collected); Roblox only
M.READMAX = 10 -- lots and pending purchases read per sweep each (lots in turn when there are more)
M.DONEMAX = 5000 -- paid sale ids kept in a save / tombstones kept in an inbox (newest; ids on a live lot are always kept)
M.BOARD = 200 -- newest open lots on the board (web gdask orderBy("at","desc").limit(200))
M.PAGES = 5 -- key-range pages of 200 read per board refresh, so closed lots waiting to be collected can't crowd out open ones
M.TMAX = 9999999999 -- lot keys start with TMAX - listing time (10 digits): key order = newest first
M.SYNC = "The player market is syncing your save, try again in a few seconds"
M.KINDS = { gd = true } -- fu (fuel) and ore come in later PRs
M.DOWN = "The player market is unavailable here (it needs a live Roblox server with API services on)"
M.BUSY = "The market didn't answer. Nothing is lost: it's settled within a minute"

local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function num(v)
	local n = tonumber(v)
	if not finite(n) then
		return nil
	end
	return n
end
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
M.money = money
-- web gq
local function gq(n)
	n = tonumber(n) or 0
	if n >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	elseif n >= 100 then
		local s = tostring(math.floor(n + 0.5))
		return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
	end
	return ("%.1f"):format(n)
end
M.gq = gq
local function lower(ctx, g)
	local G = ctx.good and ctx.good(g)
	return G and string.lower(G.name) or tostring(g)
end
local function cname(ctx, c)
	local C = ctx.city and ctx.city(c)
	return C and C.name or "?"
end

function M.S(s)
	local a = type(s.pmk) == "table" and s.pmk or {}
	for _, k in ipairs({ "esc", "buy", "out", "done" }) do
		if type(a[k]) ~= "table" then
			a[k] = {}
		end
	end
	s.pmk = a
	return a
end
function M.Key(kind, id)
	return tostring(kind) .. ":" .. tostring(id)
end
function M.Kind(key)
	return type(key) == "string" and key:match("^(%a+):") or nil
end
-- a new lot's key: newest first in key order, unique by GUID
function M.NewKey(kind, ctx)
	return M.Key(kind, ("%010d-%s"):format(math.clamp(M.TMAX - math.floor(tonumber(ctx.now) or 0), 0, M.TMAX), ctx.id()))
end
-- the seller's UserId in a lot key
function M.Seller(key)
	return type(key) == "string" and tonumber(key:match("^%a+:%d+%-(%d+)%-")) or nil
end
-- web Math.round(amt*(1-FEE))
function M.Net(amt)
	return math.floor(math.max(0, math.min(M.AMTMAX, tonumber(amt) or 0)) * (1 - M.FEE) + 0.5)
end
-- lots worth showing (web gxBoard filter: known good and city, q > 0, px > 0), newest first
function M.Browse(items, valid)
	local out = {}
	for _, it in ipairs(items or {}) do
		local a = type(it) == "table" and (it.value or it) or nil
		if type(a) == "table" and a.st == "open" and (tonumber(a.q) or 0) >= 1 and (tonumber(a.px) or 0) > 0 and (not valid or valid(a)) then
			table.insert(out, a)
		end
	end
	table.sort(out, function(x, y)
		return (x.at or 0) > (y.at or 0)
	end)
	return out
end
-- the board: the newest M.BOARD open lots of one kind. range(after) -> ok, items reads up to 200 items in key order (newest first)
-- after the key `after` (nil = from the start); at most M.PAGES pages, so closed lots can't crowd out open ones
function M.Board(range, valid)
	local out, after = {}, nil
	for _ = 1, M.PAGES do
		local ok, items = range(after)
		if not ok then
			return nil
		end
		if type(items) ~= "table" or #items == 0 then
			break
		end
		for _, a in ipairs(M.Browse(items, valid)) do
			table.insert(out, a)
		end
		local last = items[#items]
		after = type(last) == "table" and last.key or nil
		if #out >= M.BOARD or #items < 200 or not after then
			break
		end
	end
	table.sort(out, function(x, y)
		return (x.at or 0) > (y.at or 0)
	end)
	while #out > M.BOARD do
		table.remove(out)
	end
	return out
end
local function count(t)
	local n = 0
	for _ in pairs(type(t) == "table" and t or {}) do
		n += 1
	end
	return n
end

-- save now; a successful save clears ctx.dirty (changes waiting for the end-of-sweep save)
local function save(ctx)
	local ok = ctx.save()
	if ok then
		ctx.dirty = false
	end
	return ok
end
-- keep at most `max` ids in a {id = t} list: drop those older than `keep`, then the oldest; ids in `live` are always kept
local function trim(done, now, keep, max, live)
	local all = {}
	for id, t in pairs(done) do
		if not (live and live[id]) then
			if now - (tonumber(t) or 0) > keep then
				done[id] = nil
			else
				table.insert(all, { id, tonumber(t) or 0 })
			end
		end
	end
	if #all > max then
		table.sort(all, function(x, y)
			return x[2] > y[2]
		end)
		for i = max + 1, #all do
			done[all[i][1]] = nil
		end
	end
end
M._trim = trim

-- one action or sweep per player at a time (the services yield)
local busy = {}
local rot = {} -- where each player's next lot read starts (READMAX per sweep, in turn)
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
function M.Forget(uid)
	busy[uid] = nil
	rot[uid] = nil
end

-- web gxList (and the city tab's "List for other players" form)
function M.List(s, ctx, st, kind, c, g, q, px)
	if not M.KINDS[kind] then
		return false, "That market isn't open on Roblox yet"
	end
	if ctx.syncing then
		return false, M.SYNC
	end
	if count(M.S(s).esc) >= M.MAXOPEN then
		return false, ("Up to %d player listings at a time: cancel one or wait for one to sell"):format(M.MAXOPEN)
	end
	c = num(c)
	if not (c and ctx.city(c)) then
		return false, "Pick a city"
	end
	local G = type(g) == "string" and ctx.good(g) or nil
	if not G or G.gov then
		return false, "Pick something to sell"
	end
	local inv = ctx.lcInv(c)
	if not inv then
		return false, "Open a logistics center here first: listings ship out of it"
	end
	if not ctx.hasHQ(c) then
		return false, ("Open an HQ in %s to post listings"):format(cname(ctx, c))
	end
	q = math.floor(num(q) or 0)
	if q < 1 then
		return false, "Enter a quantity"
	end
	if q > M.QMAX then
		return false, ("At most %s per listing"):format(gq(M.QMAX))
	end
	if (tonumber(inv[g]) or 0) < q then
		return false, ("Only %d in the logistics center"):format(math.floor(tonumber(inv[g]) or 0))
	end
	px = math.floor((num(px) or 0) * 100 + 0.5) / 100
	if not (px > 0) then
		return false, "Enter a price"
	end
	if q * px > M.AMTMAX then
		return false, "That listing is worth more than " .. money(M.AMTMAX)
	end
	return locked(ctx.uid, M._list, s, ctx, st, kind, c, g, q, px)
end
function M._list(s, ctx, st, kind, c, g, q, px)
	local A = M.S(s)
	if count(A.esc) >= M.MAXOPEN then
		return false, ("Up to %d player listings at a time: cancel one or wait for one to sell"):format(M.MAXOPEN)
	end
	local key = M.NewKey(kind, ctx)
	if A.esc[key] then
		return false, M.BUSY
	end
	-- 1. the goods leave the logistics center into escrow in my save; stop and undo if the save fails
	ctx.lcSub(c, g, q)
	A.esc[key] = { k = kind, c = c, g = g, q = q, px = px, at = ctx.now, src = "lc", pend = true }
	if not ctx.save() then
		A.esc[key] = nil
		ctx.back(c, g, q, "lc")
		return false, M.BUSY
	end
	-- 2. the lot goes up for everyone
	local rec = { id = key, k = kind, uid = ctx.uid, name = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), c = c, g = g, q = q, px = px, at = ctx.now, st = "open", sold = {} }
	local okU, v = st.update(key, function(old)
		if old then
			return nil
		end
		return rec
	end)
	if okU and v then
		A.esc[key].pend = nil
		ctx.save()
		return true, ("Listed %s %s for other players at %s each"):format(gq(q), lower(ctx, g), money(px))
	elseif okU then
		A.esc[key] = nil
		local w = ctx.back(c, g, q, "lc")
		ctx.save()
		return false, ("Listing refused: %s %s back in the %s"):format(gq(q), lower(ctx, g), w)
	end
	return true, ("Listing %s %s… (the market is slow; it shows up within a minute, or the goods come back)"):format(gq(q), lower(ctx, g))
end

-- web gxCancel: whatever is still for sale comes back now; units already bought are paid out as usual
function M.Cancel(s, ctx, st, key)
	if ctx.syncing then
		return false, M.SYNC
	end
	local A = M.S(s)
	if type(key) ~= "string" or not A.esc[key] then
		return false, "That listing was already sold or cancelled"
	end
	return locked(ctx.uid, M._cancel, s, ctx, st, key)
end
-- hand back a cancelled lot's rq once (e.x marks it done, saved with the goods)
local function handBack(s, ctx, A, key, e, rq)
	if e.x then
		return nil
	end
	rq = math.max(0, math.min(tonumber(e.q) or 0, tonumber(rq) or 0))
	local w = ctx.back(e.c, e.g, rq, e.src)
	e.q -= rq
	e.x = true
	return w, rq
end
function M._cancel(s, ctx, st, key)
	local A = M.S(s)
	local e = A.esc[key]
	if not e then
		return false, "That listing was already sold or cancelled"
	end
	local why
	local okU, v = st.update(key, function(cur)
		why = nil
		if not cur then
			why = "gone"
			return nil
		end
		if cur.uid ~= ctx.uid then
			why = "not yours"
			return nil
		end
		if cur.st == "x" then
			return nil -- already cancelled (an answer lost earlier): the hand-back below uses its rq
		end
		cur.rq = cur.q
		cur.q = 0
		cur.st = "x"
		return cur
	end)
	if not okU then
		return false, M.BUSY
	end
	if why == "not yours" then
		return false, "Not your listing"
	end
	if why == "gone" then
		local log = {}
		M._settle(s, ctx, st, A, key, nil, log, true)
		ctx.save()
		return true, log[#log] or "That listing was already sold or cancelled"
	end
	local cur = v
	if not cur then
		local okG, a = st.get(key)
		if not okG then
			return false, M.BUSY
		end
		cur = a
	end
	e.pend = nil
	local w, rq = handBack(s, ctx, A, key, e, cur and cur.rq or 0)
	local log = {}
	M._settle(s, ctx, st, A, key, cur, log, false)
	ctx.save()
	if w then
		return true, ("Listing cancelled, %s %s back in the %s"):format(gq(rq), lower(ctx, e.g), w)
	end
	return true, "Listing cancelled"
end

-- web gxIdle / gxBuy checks, then the atomic buy
function M.Buy(s, ctx, st, key, q, vid)
	local kind = M.Kind(key)
	if not (kind and M.KINDS[kind]) then
		return false, "That listing is gone"
	end
	if ctx.syncing then
		return false, M.SYNC
	end
	local okG, a = st.get(key)
	if not okG then
		return false, M.BUSY
	end
	if type(a) ~= "table" or a.st ~= "open" or not ((tonumber(a.q) or 0) >= 1) or not ((tonumber(a.px) or 0) > 0) then
		return false, "That listing is gone"
	end
	if a.uid == ctx.uid then
		return false, "That's your own listing"
	end
	local c = tonumber(a.c)
	if not (c and ctx.city(c) and ctx.good(a.g)) then
		return false, "That listing is gone"
	end
	if not ctx.hasWh(c) then
		return false, ("You need a warehouse in %s to receive it"):format(cname(ctx, c))
	end
	local aq = math.floor(a.q)
	q = q == nil and aq or math.floor(num(q) or 0)
	if q < 1 or q > aq then
		return false, ("Enter 1 to %d"):format(aq)
	end
	local px = tonumber(a.px)
	local amt = math.floor(q * px * 100 + 0.5) / 100
	if not (finite(amt) and amt > 0 and amt <= M.AMTMAX) then
		return false, "That listing is gone"
	end
	if not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	if ctx.room(c) + 1e-9 < q * ctx.tpu(a.g) then
		return false, ("Not enough warehouse space in %s"):format(cname(ctx, c))
	end
	local idle = ctx.idle()
	local veh = idle[1]
	for _, v in ipairs(idle) do
		if tostring(v.id) == tostring(vid) then
			veh = v
		end
	end
	if not veh then
		return false, "You need a free vehicle to go and fetch it. Buy one or wait for one to finish its trip"
	end
	if ctx.capU(veh, a.g) + 1e-9 < q then
		return false, ("%s carries at most %d %s"):format(ctx.vname(veh), math.floor(ctx.capU(veh, a.g)), lower(ctx, a.g))
	end
	return locked(ctx.uid, M._buy, s, ctx, st, key, a, q, px, amt, veh)
end
function M._buy(s, ctx, st, key, a, q, px, amt, veh)
	local A = M.S(s)
	if not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	local sid = ctx.id()
	if A.buy[sid] or A.out[sid] or A.done[sid] then
		return false, M.BUSY
	end
	-- 1. the cash leaves my save with the purchase on record; stop and undo if the save fails
	s.cash -= amt
	A.buy[sid] = { key = key, k = a.k, c = tonumber(a.c), g = a.g, q = q, px = px, amt = amt, to = a.uid, sn = string.sub(tostring(a.name or "?"), 1, 20), v = veh.id, t = ctx.now }
	if not ctx.save() then
		s.cash += amt
		A.buy[sid] = nil
		return false, M.BUSY
	end
	-- 2. atomic on the shared lot: only one buyer can take the same units
	local why, seen
	local okU, v = st.update(key, function(cur)
		why, seen = nil, false
		if type(cur) ~= "table" then
			why = "that listing is gone"
			return nil
		end
		cur.sold = type(cur.sold) == "table" and cur.sold or {}
		if cur.sold[sid] then
			seen = true
			return nil
		end
		if cur.st ~= "open" then
			why = "that listing is gone"
			return nil
		end
		if cur.uid == ctx.uid then
			why = "that's your own listing"
			return nil
		end
		if math.floor(tonumber(cur.q) or 0) < q then
			why = ("only %d left"):format(math.floor(tonumber(cur.q) or 0))
			return nil
		end
		if tonumber(cur.px) ~= px or cur.g ~= a.g or tonumber(cur.c) ~= tonumber(a.c) then
			why = "the listing changed"
			return nil
		end
		if count(cur.sold) >= M.SOLDMAX then
			why = "this listing is full, the seller has to relist it"
			return nil
		end
		cur.q = math.floor(cur.q) - q
		cur.sold[sid] = { q = q, a = amt, b = ctx.uid, n = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), t = ctx.now }
		return cur
	end)
	if okU and (v or seen) then
		-- 3. goods and the payout owed saved, then the payout goes to the seller's inbox (not saved again: Deliver is idempotent)
		local msg = M._got(s, ctx, st, A, sid)
		if save(ctx) then
			M._deliver(s, ctx, st, A)
		end
		return true, msg
	elseif okU then
		A.buy[sid] = nil
		s.cash += amt
		ctx.save()
		return false, ("Purchase failed: %s (refunded; if you just bought from this listing, wait until the seller has collected)"):format(why or "refused")
	end
	-- answer lost: the purchase stays on record and the next sweep settles it (goods or refund)
	return true, ("🛒 Buying %s %s… the market is slow: it's settled within a minute (goods or a refund)"):format(gq(q), lower(ctx, a.g))
end
-- the buy landed: goods to me (by a free vehicle, or straight into the warehouse), the payout owed to the seller
function M._got(s, ctx, st, A, sid)
	local b = A.buy[sid]
	if not b then
		return "Already settled"
	end
	A.buy[sid] = nil
	local msg
	local veh
	for _, v in ipairs(ctx.idle()) do
		if tostring(v.id) == tostring(b.v) then
			veh = v
		end
	end
	if veh then
		local sec = ctx.fetch(veh, b.c, b.g, b.q)
		msg = ("🛒 Bought %s %s for %s. %s is on its way to fetch it: arrives in %s in %d min"):format(gq(b.q), lower(ctx, b.g), money(b.amt), ctx.vname(veh), cname(ctx, b.c), math.max(1, math.floor(sec / 60 + 0.5)))
	else
		ctx.toWh(b.c, b.g, b.q)
		msg = ("🛒 Bought %s %s for %s: in your %s warehouse"):format(gq(b.q), lower(ctx, b.g), money(b.amt), cname(ctx, b.c))
	end
	A.out[sid] = { id = sid, k = b.k, key = b.key, to = b.to, f = ctx.uid, fn = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), c = b.c, g = b.g, q = b.q, px = b.px, amt = b.amt, t = ctx.now }
	ctx.dirty = true
	return msg
end
-- payouts I owe go to the sellers' inboxes (Shared/Online.lua Deliver: idempotent by id); kept and retried until they land.
-- Not saved here: a delivery whose removal from A.out wasn't saved is delivered again, which Deliver ignores.
function M._deliver(s, ctx, st, A)
	for sid, e in pairs(A.out) do
		if type(e) ~= "table" or not tonumber(e.to) then
			A.out[sid] = nil
			ctx.dirty = true
		elseif O.Deliver(st, e) == "ok" then
			A.out[sid] = nil
			ctx.dirty = true
		end
	end
end

-- a purchase whose answer was lost: did it land? (in the lot's sales, or the seller's inbox once the lot is gone)
local function resolveBuy(s, ctx, st, A, sid, b, log)
	local okG, a = st.get(b.key)
	if not okG then
		return
	end
	local landed
	if type(a) == "table" then
		landed = type(a.sold) == "table" and a.sold[sid] ~= nil
	else
		local okQ, box = st.qget(b.to)
		if not okQ then
			return
		end
		box = type(box) == "table" and box or {}
		landed = type(box.done) == "table" and box.done[sid] ~= nil
		for _, x in ipairs(type(box.q) == "table" and box.q or {}) do
			if type(x) == "table" and x.id == sid then
				landed = true
			end
		end
	end
	if landed then
		table.insert(log, M._got(s, ctx, st, A, sid))
	else
		A.buy[sid] = nil
		local amt = tonumber(b.amt) or 0
		if finite(amt) and amt > 0 then
			s.cash += amt
		end
		ctx.dirty = true
		table.insert(log, ("🛒 Your purchase of %s %s didn't go through: %s refunded"):format(gq(b.q), lower(ctx, b.g), money(amt)))
	end
end

-- pay one sale (from the lot or my inbox) once
local function paySale(s, ctx, A, sid, key, q, amt, who, c, g, log)
	if A.done[sid] then
		return false
	end
	A.done[sid] = ctx.now
	ctx.dirty = true
	q, amt = math.floor(tonumber(q) or 0), tonumber(amt) or 0
	if not (q > 0 and finite(amt) and amt > 0 and amt <= M.AMTMAX) then
		return true -- a bad sale is dropped without paying
	end
	local net = M.Net(amt)
	s.cash += net
	s.earned = (s.earned or 0) + net
	local e = key and A.esc[key]
	if e then
		e.q = math.max(0, (tonumber(e.q) or 0) - q)
		c, g = e.c, e.g
	end
	who = string.sub(tostring(who or "A player"), 1, 20)
	table.insert(log, ("🛒 %s bought %s %s from you%s: +%s"):format(who, gq(q), lower(ctx, g), c and (" in " .. cname(ctx, c)) or "", money(net)))
	return true
end

-- web gxClaim: my inbox -> cash (deduped by A.done), save, then the claimed entries become tombstones in the inbox
function M._drain(s, ctx, st, A, log)
	local okQ, box = st.qget(ctx.uid)
	if not okQ then
		return false
	end
	local q = type(box) == "table" and type(box.q) == "table" and box.q or {}
	local claim, any = {}, false
	for _, e in ipairs(q) do
		if type(e) == "table" and type(e.id) == "string" then
			if tonumber(e.to) == ctx.uid then
				paySale(s, ctx, A, e.id, e.key, e.q, e.amt, e.fn, tonumber(e.c), e.g, log)
			end
			claim[e.id] = true
			any = true
		end
	end
	if not any then
		return true
	end
	if not save(ctx) then
		return false
	end
	st.qupdate(ctx.uid, function(old)
		local b = type(old) == "table" and old or {}
		local keep = {}
		b.done = type(b.done) == "table" and b.done or {}
		for _, e in ipairs(type(b.q) == "table" and b.q or {}) do
			if type(e) == "table" and type(e.id) == "string" and claim[e.id] then
				b.done[e.id] = ctx.now
			else
				table.insert(keep, e)
			end
		end
		b.q = keep
		trim(b.done, ctx.now, M.KEEP, M.DONEMAX)
		return b
	end)
	return true
end

-- one of my lots: pay its sales, hand back a cancel, remove it once closed and fully paid; a lot that is gone hands back the rest
function M._settle(s, ctx, st, A, key, a, log, gone)
	local e = A.esc[key]
	if not e then
		return
	end
	if gone or a == nil then
		-- sales may only be in my inbox now
		if not M._drain(s, ctx, st, A, log) then
			return
		end
		e = A.esc[key]
		if not e then
			return
		end
		local left = math.max(0, tonumber(e.q) or 0)
		A.esc[key] = nil
		ctx.dirty = true
		if left > 0 then
			local w = ctx.back(e.c, e.g, left, e.src)
			table.insert(log, e.pend and ("🛒 Your player listing of %s %s didn't go up: back in the %s"):format(gq(left), lower(ctx, e.g), w) or ("🛒 Your player listing of %s %s has closed: %s back in the %s"):format(gq(e.q), lower(ctx, e.g), gq(left), w))
		end
		return
	end
	e.pend = nil
	if e.k == nil then
		e.k = a.k
	end
	for sid, x in pairs(type(a.sold) == "table" and a.sold or {}) do
		if type(x) == "table" then
			paySale(s, ctx, A, sid, key, x.q, x.a, x.n, e.c, e.g, log)
		end
	end
	if a.st == "x" and handBack(s, ctx, A, key, e, a.rq) then
		ctx.dirty = true
	end
	if a.st == "x" or math.floor(tonumber(a.q) or 0) < 1 then
		-- closed: once the payments are saved, tombstone every sale id in my inbox, then the lot can go
		if not save(ctx) then
			return
		end
		local ids = {}
		for sid in pairs(type(a.sold) == "table" and a.sold or {}) do
			ids[sid] = true
		end
		local okT = true
		if next(ids) then
			okT = st.qupdate(ctx.uid, function(old)
				local b = type(old) == "table" and old or {}
				b.q = type(b.q) == "table" and b.q or {}
				b.done = type(b.done) == "table" and b.done or {}
				for sid in pairs(ids) do
					b.done[sid] = b.done[sid] or ctx.now
				end
				trim(b.done, ctx.now, M.KEEP, M.DONEMAX, ids)
				return b
			end)
		end
		if okT and st.remove(key) then
			local left = math.max(0, tonumber(e.q) or 0)
			A.esc[key] = nil
			ctx.dirty = true
			if left >= 0.01 then
				ctx.back(e.c, e.g, left, e.src)
			end
		end
	end
end

-- every 30 s per player: settle purchases, deliver payouts I owe, pay my sales, close finished lots
function M.Sweep(s, ctx, st, opts)
	local log = {}
	local A = M.S(s)
	if busy[ctx.uid] or ctx.syncing then
		return log
	end
	if not (next(A.buy) or next(A.out) or next(A.esc) or (opts and opts.queue)) then
		return log
	end
	locked(ctx.uid, M._sweep, s, ctx, st, A, log, opts)
	return log
end
function M._sweep(s, ctx, st, A, log, opts)
	-- purchases whose answer was lost, at most READMAX per sweep (the rest next sweep)
	local nb = 0
	for _, sid in ipairs(M._keys(A.buy)) do
		local b = A.buy[sid]
		if type(b) == "table" and type(b.key) == "string" then
			if nb < M.READMAX then
				nb += 1
				resolveBuy(s, ctx, st, A, sid, b, log)
			end
		else
			A.buy[sid] = nil
			ctx.dirty = true
		end
	end
	if next(A.out) then
		M._deliver(s, ctx, st, A)
	end
	if next(A.esc) or (opts and opts.queue) then
		M._drain(s, ctx, st, A, log)
	end
	-- my lots, at most READMAX per sweep in turn; sale ids still recorded on my lots must stay in A.done
	local live, keys = {}, M._keys(A.esc)
	local n = #keys
	local allRead = n <= M.READMAX
	local from = n > 0 and (rot[ctx.uid] or 0) % n or 0
	rot[ctx.uid] = from + math.min(n, M.READMAX)
	for j = 1, math.min(n, M.READMAX) do
		local key = keys[(from + j - 1) % n + 1]
		local okG, a = st.get(key)
		if not okG then
			allRead = false
		else
			if type(a) == "table" then
				for sid in pairs(type(a.sold) == "table" and a.sold or {}) do
					live[sid] = true
				end
			end
			if A.esc[key] then
				M._settle(s, ctx, st, A, key, type(a) == "table" and a or nil, log, type(a) ~= "table")
			end
		end
	end
	if allRead then
		local n0 = count(A.done)
		trim(A.done, ctx.now, M.KEEP, math.max(0, M.DONEMAX - count(live)), live)
		if count(A.done) ~= n0 then
			ctx.dirty = true
		end
	end
	if ctx.dirty then
		save(ctx)
	end
end
function M._keys(t)
	local out = {}
	for k in pairs(t) do
		table.insert(out, k)
	end
	table.sort(out, function(x, y)
		return tostring(x) < tostring(y)
	end)
	return out
end

-- goods held in my lots are still mine (valued like logistics center stock, LogiCenter.Value); purchases being settled are still my cash
function M.Worth(s)
	if type(s.pmk) ~= "table" then
		return 0
	end
	local t = 0
	for _, b in pairs(type(s.pmk.buy) == "table" and s.pmk.buy or {}) do
		local a = type(b) == "table" and tonumber(b.amt) or 0
		if finite(a) and a > 0 then
			t += a
		end
	end
	local G = nil
	for _, e in pairs(type(s.pmk.esc) == "table" and s.pmk.esc or {}) do
		local q = type(e) == "table" and tonumber(e.q) or 0
		if finite(q) and q > 0 then
			G = G or data().Goods
			local g = G[e.g]
			t += q * (g and g.price or 0) * 0.9
		end
	end
	return t
end

-------------------------------------------------------------------------------------------------------------------------------
-- Phone app "Player Market" (web gxPhone + the city tab's gxHtml / "List for other players" form). Client side picks only.
local ui = { f = nil, q = {}, v = {}, lc = nil, g = nil, lq = "", lp = "" }
local function esc(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function box(kit, parent, order, placeholder, value, onChange)
	local T = kit.T
	local b = kit.make("TextBox", {
		Text = value,
		PlaceholderText = placeholder,
		ClearTextOnFocus = false,
		TextSize = 14,
		Font = kit.SANS,
		TextColor3 = T.ink,
		PlaceholderColor3 = T.muted,
		BackgroundColor3 = T.chip,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = order,
	}, parent)
	kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	kit.make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, b)
	b:GetPropertyChangedSignal("Text"):Connect(function()
		onChange(b.Text)
	end)
	return b
end
local function deps()
	local Shared = script.Parent
	return require(Shared:WaitForChild("GameData")), require(Shared:WaitForChild("Fleet")), require(Shared:WaitForChild("Economy"))
end
local function idleOf(s)
	local out = {}
	for _, v in ipairs(s.fleet or {}) do
		if not v.arr and not v.cargo and not v.route and not v.job and not v.lco and v.city ~= nil then
			table.insert(out, v)
		end
	end
	return out
end
M.Idle = idleOf
local function board()
	local ok, list = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute("PMKT") or "[]")
	end)
	return ok and type(list) == "table" and list or {}
end
local function lotRow(body, kit, n, a, s, me, D, F, E)
	local T = kit.T
	local G, C = D.Goods[a.g], D.Cities[a.c]
	local mine = a.uid == me
	local r = kit.row(body, n)
	kit.text(r, ("<b>%s · %s</b>"):format(esc(G.name), esc(C.name)), 13, mine and T.accent or T.ink, kit.SANS, 1)
	kit.text(r, ("%s at <b>%s</b> each · %s · market ref %s"):format(gq(a.q), money(a.px), mine and "your listing" or ("from " .. esc(tostring(a.name or "?"):sub(1, 20))), money(G.price * E.CityF(a.g, C))), 12, T.muted, kit.SANS, 2)
	if mine then
		kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
			kit.act("pmkt", "cancel", a.id)
		end)
		return
	end
	if not F.HasWh(s, a.c) then
		kit.text(r, ("Needs a warehouse in %s"):format(esc(C.name)), 12, T.muted, kit.SANS, 3)
		return
	end
	local idle = idleOf(s)
	if #idle == 0 then
		kit.text(r, "No free vehicle to fetch it", 12, T.muted, kit.SANS, 3)
		return
	end
	local vi = 1
	for i, v in ipairs(idle) do
		if tostring(v.id) == tostring(ui.v[a.id]) then
			vi = i
		end
	end
	local v = idle[vi]
	local cap = math.floor(F.CapU(v, a.g, s))
	local b = kit.buttons(r, 3)
	kit.pill(b, ("%s #%s (%s) · carries %s"):format(F.ByKey[v.type] and F.ByKey[v.type].name or "Vehicle", tostring(v.id), D.Cities[v.city] and D.Cities[v.city].name or "?", gq(cap)), "chip", function()
		ui.v[a.id] = idle[vi % #idle + 1].id
		kit.repaint()
	end)
	local q = math.min(math.floor(a.q), cap)
	q = math.floor(tonumber(ui.q[a.id]) or q)
	local b2 = kit.buttons(r, 4)
	for _, f in ipairs({ 0.1, 0.25, 0.5, 1 }) do
		local x = math.max(1, math.floor(math.min(a.q, cap) * f))
		kit.pill(b2, gq(x), x == q and "chipOn" or "chip", function()
			ui.q[a.id] = x
			kit.repaint()
		end)
	end
	kit.pill(b2, ("Buy %s · %s"):format(gq(q), money(math.floor(q * a.px * 100 + 0.5) / 100)), (s.cash or 0) >= q * a.px and "solid" or "ghost", function()
		kit.act("pmkt", "buy", a.id, q, v.id)
	end)
end
local function mineUI(body, kit, n, s, D)
	local A = type(s.pmk) == "table" and s.pmk or {}
	local T = kit.T
	local rows = {}
	for key, e in pairs(type(A.esc) == "table" and A.esc or {}) do
		table.insert(rows, { key, e })
	end
	for sid, b in pairs(type(A.buy) == "table" and A.buy or {}) do
		table.insert(rows, { sid, b, true })
	end
	if #rows == 0 then
		return n
	end
	n += 1
	kit.section(body, ("Your player market (%d/%d listings)"):format(count(A.esc), M.MAXOPEN), n)
	for _, x in ipairs(rows) do
		local e = x[2]
		local G, C = D.Goods[e.g], D.Cities[e.c]
		n += 1
		local line
		if x[3] then
			line = ("Buying %s %s in %s for %s · settling…"):format(gq(e.q), G and string.lower(G.name) or "?", C and C.name or "?", money(tonumber(e.amt) or 0))
		else
			line = ("Selling %s %s in %s at %s each%s"):format(gq(e.q), G and string.lower(G.name) or "?", C and C.name or "?", money(tonumber(e.px) or 0), e.pend and " · listing…" or e.x and " · cancelled, waiting for payments" or "")
		end
		kit.text(body, esc(line), 12, T.ink, kit.SANS, n)
	end
	return n
end
local function listUI(body, kit, n, s, D, E)
	local T = kit.T
	n += 1
	kit.section(body, "List for other players", n)
	local cities = {}
	for ci, L in pairs(type(s.lc) == "table" and s.lc or {}) do
		if type(L) == "table" and D.Cities[tonumber(ci)] then
			table.insert(cities, tonumber(ci))
		end
	end
	table.sort(cities)
	if #cities == 0 then
		n += 1
		kit.text(body, "Listings ship out of your logistics center, so every sale can be tracked there. Open one in a city first.", 12, T.muted, kit.SANS, n)
		return n
	end
	if not table.find(cities, ui.lc) then
		ui.lc = cities[1]
	end
	n += 1
	local cb = kit.buttons(body, n)
	for _, ci in ipairs(cities) do
		kit.pill(cb, D.Cities[ci].name, ci == ui.lc and "chipOn" or "chip", function()
			ui.lc, ui.g = ci, nil
			kit.repaint()
		end)
	end
	local inv = s.lc[tostring(ui.lc)] and s.lc[tostring(ui.lc)].inv or {}
	local goods = {}
	for g, q in pairs(inv) do
		if D.Goods[g] and not D.Goods[g].gov and (tonumber(q) or 0) >= 1 then
			table.insert(goods, g)
		end
	end
	table.sort(goods)
	if #goods == 0 then
		n += 1
		kit.text(body, ("Nothing in the %s logistics center to list. Move goods in from the warehouse or ship them here."):format(D.Cities[ui.lc].name), 12, T.muted, kit.SANS, n)
		return n
	end
	if not table.find(goods, ui.g) then
		ui.g, ui.lq, ui.lp = goods[1], "", ""
	end
	n += 1
	local gb = kit.buttons(body, n)
	for _, g in ipairs(goods) do
		kit.pill(gb, ("%s (%s)"):format(D.Goods[g].name, gq(inv[g])), g == ui.g and "chipOn" or "chip", function()
			ui.g, ui.lq, ui.lp = g, "", ""
			kit.repaint()
		end)
	end
	local ref = D.Goods[ui.g].price * E.CityF(ui.g, D.Cities[ui.lc])
	n += 1
	kit.text(body, ("Reference price %s · %d%% market fee when it sells"):format(money(ref), math.floor(M.FEE * 100 + 0.5)), 12, T.muted, kit.SANS, n)
	n += 1
	box(kit, body, n, ("Quantity (up to %d)"):format(math.floor(inv[ui.g])), ui.lq, function(v)
		ui.lq = v
	end)
	n += 1
	box(kit, body, n, ("Price each (e.g. %.2f)"):format(ref * 1.1), ui.lp, function(v)
		ui.lp = v
	end)
	n += 1
	kit.pill(kit.buttons(body, n), "List for other players", "solid", function()
		local q = tonumber((ui.lq:gsub("[,%s]", ""))) or math.floor(inv[ui.g] or 0)
		local p = tonumber((ui.lp:gsub("[,%s%$]", ""))) or (math.floor(ref * 110 + 0.5) / 100)
		if kit.act("pmkt", "list", ui.lc, ui.g, q, p) then
			ui.lq, ui.lp = "", ""
		end
		kit.repaint()
	end)
	return n
end
local function appUI(body, kit)
	local s, T = kit.state, kit.T
	local D, F, E = deps()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("🛒 Player listings", T.ink, 15, kit.BOLD)
	txt("Buy what other players list. Goods go to your warehouse in that city: one of your free vehicles drives there to fetch them. Sellers are paid minus the 2% market fee.")
	local up = game:GetService("ReplicatedStorage"):GetAttribute("PMktOk")
	if up ~= true then
		txt(up == false and M.DOWN or "Connecting to the player market…", T.bad or T.muted)
	end
	n = mineUI(body, kit, n, s, D)
	local me
	pcall(function()
		me = game:GetService("Players").LocalPlayer.UserId
	end)
	local all = {}
	for _, a in ipairs(board()) do
		if type(a) == "table" and D.Goods[a.g] and D.Cities[a.c] and (tonumber(a.q) or 0) >= 1 and (tonumber(a.px) or 0) > 0 then
			table.insert(all, a)
		end
	end
	local gs, seen = {}, {}
	for _, a in ipairs(all) do
		if not seen[a.g] then
			seen[a.g] = true
			table.insert(gs, a.g)
		end
	end
	table.sort(gs)
	n += 1
	kit.section(body, "Player listings", n)
	if #gs > 1 then
		n += 1
		local fb = kit.buttons(body, n)
		kit.pill(fb, "All goods", ui.f == nil and "chipOn" or "chip", function()
			ui.f = nil
			kit.repaint()
		end)
		for _, g in ipairs(gs) do
			kit.pill(fb, D.Goods[g].name, ui.f == g and "chipOn" or "chip", function()
				ui.f = g
				kit.repaint()
			end)
		end
	end
	local lots = {}
	for _, a in ipairs(all) do
		if not ui.f or a.g == ui.f then
			table.insert(lots, a)
		end
	end
	-- web: by good, then cheapest first
	table.sort(lots, function(x, y)
		if x.g ~= y.g then
			return x.g < y.g
		end
		return x.px < y.px
	end)
	if #lots == 0 then
		txt("No player listings right now.")
	end
	for _, a in ipairs(lots) do
		n += 1
		lotRow(body, kit, n, a, s, me, D, F, E)
	end
	listUI(body, kit, n, s, D, E)
end
M.APPS = { pmkt = { { "pmkt", "Player Market", "0f766e", "🛒" }, appUI } }
return M

-- Stub tests for Shared/PAuction.lua (player business auctions) with in-memory storage standing in for
-- MemoryStore (listings) and DataStore (payout queues). Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_pauction.luau
local P = require("../src/shared/PAuction")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra and (" :: " .. tostring(extra)) or ""))
	end
end
local function deep(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = deep(x)
	end
	return o
end

local clock = 1e6
-- storage stub: values are deep-copied in and out (like the real services, which serialise them); every listing write
-- lives P.RTTL (like the server's UpdateAsync expiration), S.stale[id] makes the next get return an old copy (stale read)
local function newStore()
	local S = { map = {}, q = {}, exp = {}, stale = {}, down = false, lose = false, qdown = false, calls = 0 }
	local function live(id)
		if S.exp[id] and clock >= S.exp[id] then
			S.map[id], S.exp[id] = nil, nil
		end
		return S.map[id]
	end
	S.st = {
		get = function(id)
			S.calls += 1
			if S.down then
				return false, "down"
			end
			if S.stale[id] ~= nil then
				local v = S.stale[id]
				S.stale[id] = nil
				return true, deep(v or nil)
			end
			return true, deep(live(id))
		end,
		update = function(id, fn)
			if S.down then
				return false, "down"
			end
			local v = fn(deep(live(id)))
			if v == nil then
				return true, nil
			end
			S.map[id] = deep(v)
			S.exp[id] = clock + P.RTTL
			if S.lose then -- the write lands but the answer is lost
				return false, "timeout"
			end
			return true, deep(v)
		end,
		remove = function(id)
			if S.down then
				return false
			end
			S.map[id] = nil
			return true
		end,
		qget = function(uid)
			if S.down then
				return false
			end
			return true, deep(S.q[uid])
		end,
		qupdate = function(uid, fn)
			if S.down or S.qdown then
				return false
			end
			local v = fn(deep(S.q[uid]))
			if v ~= nil then
				S.q[uid] = deep(v)
			end
			return true
		end,
	}
	return S
end

local function player(uid, cash, dev)
	local s = { cash = cash, shops = {}, nextId = 1 }
	local p = { s = s, saved = nil, failSave = false, saves = 0 }
	p.ctx = function()
		return {
			uid = uid, name = "P" .. uid, dev = dev, now = clock,
			save = function()
				if p.failSave then
					return false
				end
				p.saves += 1
				p.saved = deep(p.s)
				return true
			end,
			value = function(x)
				return 1e6 * (x.level or 1)
			end,
			block = function()
				return ""
			end,
			unh = function()
				return false
			end,
		}
	end
	return p
end
local function addShop(p, k, lv, extra)
	local x = { id = p.s.nextId, k = k, city = 3, level = lv }
	for a, b in pairs(extra or {}) do
		x[a] = b
	end
	table.insert(p.s.shops, x)
	p.s.nextId += 1
	return x
end
local function money(p)
	return p.s.cash + P.Held(p.s)
end

-- ---------- 1. listing ----------
do
	local S = newStore()
	local a = player(101, 1e6)
	local x = addShop(a, "cafe", 2)
	local ok, msg = P.List(a.s, a.ctx(), S.st, x.id, 3e6)
	check("list ok", ok, msg)
	check("list fee 1% of $2M = $20K", a.s.cash == 1e6 - 2e4, a.s.cash)
	check("business held while listed", #a.s.shops == 0)
	check("listing written", S.map["101_1"] and S.map["101_1"].st == "open" and S.map["101_1"].min == 3e6)
	check("save written before the listing", a.saved and #a.saved.shops == 0)
	check("already on auction", select(2, P.List(a.s, a.ctx(), S.st, x.id, 1)) == "You don't own it")
	local y = addShop(a, "kiosk", 1, { cn = "Bean Co" })
	check("own brand refused", select(2, P.List(a.s, a.ctx(), S.st, y.id, 1)) == "Your own brand can't be sold")
	-- fee bounds
	check("fee min $50", P.Fee(100) == 50)
	check("fee max $250K", P.Fee(1e12) == 25e4)
	check("fee 1%", P.Fee(123456) == 1234.56)
	-- max 3 open
	for i = 1, 2 do
		local z = addShop(a, "cafe", 1)
		check("list " .. (i + 1), (P.List(a.s, a.ctx(), S.st, z.id, 1)))
	end
	local z = addShop(a, "cafe", 1)
	check("max 3 open", select(2, P.List(a.s, a.ctx(), S.st, z.id, 1)) == "Up to 3 auctions at a time")
	-- fee short
	local b = player(102, 10)
	local w = addShop(b, "cafe", 1)
	check("fee unaffordable", select(2, P.List(b.s, b.ctx(), S.st, w.id, 1)) == "The listing fee is $10.00K")
end

-- ---------- 2. bids, raises, escrow, refund when outbid, claim, payout, collect ----------
do
	local S = newStore()
	local sel, b1, b2, dev = player(1, 1e6), player(2, 1e7), player(3, 1e7), player(4, 1e9, true)
	local x = addShop(sel, "hotel", 3)
	x.ot, x.go, x.gb, x.ge = 100, 1, 0.1, 9e9 -- grand opening state must not follow the shop to its new owner
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	local id = "1_1"
	local total0 = money(sel) + money(b1) + money(b2)
	check("self-bid refused", select(2, P.Bid(sel.s, sel.ctx(), S.st, id, 2e6)) == "That's your own auction")
	check("dev can't bid", select(2, P.Bid(dev.s, dev.ctx(), S.st, id, 2e6)) == "The developer account can't bid in player auctions")
	check("below start refused", select(2, P.Bid(b1.s, b1.ctx(), S.st, id, 999999)) == "Bid at least $1.00M")
	check("over cap refused", select(2, P.Bid(b1.s, b1.ctx(), S.st, id, 6e11)) == "Bids are capped at $500.00B")
	check("bid 1", (P.Bid(b1.s, b1.ctx(), S.st, id, 1e6)))
	check("escrow taken", b1.s.cash == 9e6 and P.Held(b1.s) == 1e6)
	check("top bidder can't bid again", select(2, P.Bid(b1.s, b1.ctx(), S.st, id, 2e6)) == "You're already the top bidder")
	check("raise under 5% refused", select(2, P.Bid(b2.s, b2.ctx(), S.st, id, 1049999)) == "Bid at least $1.05M")
	check("bid 2 (+5%)", (P.Bid(b2.s, b2.ctx(), S.st, id, 1050000)))
	check("listing top is b2", S.map[id].hb == 3 and S.map[id].hi == 1050000)
	P.Sweep(b1.s, b1.ctx(), S.st)
	check("outbid refund", b1.s.cash == 1e7 and P.Held(b1.s) == 0)
	check("b1 rebids over b2", (P.Bid(b1.s, b1.ctx(), S.st, id, 2e6)))
	P.Sweep(b2.s, b2.ctx(), S.st)
	check("b2 refunded", b2.s.cash == 1e7)
	-- sweep before the end changes nothing for the winner
	P.Sweep(b1.s, b1.ctx(), S.st)
	check("no claim before end", P.Held(b1.s) == 2e6 and #b1.s.shops == 0)
	check("seller can't cancel with bids", select(2, P.Cancel(sel.s, sel.ctx(), S.st, id)) == "It already has bids: it sells when the auction ends")
	check("bid after end refused", (function()
		clock += P.LEN
		return select(2, P.Bid(b2.s, b2.ctx(), S.st, id, 5e6)) == "This auction has ended"
	end)())
	local log = P.Sweep(b1.s, b1.ctx(), S.st)
	check("winner gets the business", #b1.s.shops == 1 and b1.s.shops[1].k == "hotel" and b1.s.shops[1].level == 3, #b1.s.shops)
	local w = b1.s.shops[1]
	check("transfer clears grand opening", w and w.ot == nil and w.go == nil and w.gb == nil and w.ge == nil)
	check("escrow spent", P.Held(b1.s) == 0 and b1.s.cash == 8e6)
	check("payout queued for seller", S.q[1] and #S.q[1] == 1 and S.q[1][1].amt == 2e6)
	check("sold record kept (it settles both sides)", S.map[id] and S.map[id].st == "sold" and S.map[id].rt == clock)
	check("winner log", log[1] and log[1]:find("You won the auction") ~= nil, log[1])
	P.Sweep(sel.s, sel.ctx(), S.st)
	local pid
	for k in pairs(sel.s.pauc.pay) do
		pid = k
	end
	check("seller sees payout", pid ~= nil and next(sel.s.pauc.mine) == nil)
	check("queue cleared after pickup", S.q[1] and #S.q[1] == 0)
	local cash0 = sel.s.cash
	check("collect", (P.Collect(sel.s, sel.ctx(), S.st, pid)))
	check("seller gets 95%", sel.s.cash - cash0 == 1.9e6, sel.s.cash - cash0)
	check("collect twice refused", not P.Collect(sel.s, sel.ctx(), S.st, pid))
	-- replaying the same payout into the queue is ignored
	S.q[1] = { { id = pid, a = id, to = 1, amt = 2e6, k = "hotel", c = 3 } }
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("replayed payout ignored", next(sel.s.pauc.pay) == nil and #S.q[1] == 0)
	local total1 = money(sel) + money(b1) + money(b2)
	check("money conserved except fees", total0 - total1 == 2e6 * P.FEE, total0 - total1)
end

-- ---------- 3. no bids: seller takes it back at the end; cancel before bids ----------
do
	local S = newStore()
	local sel = player(10, 1e6)
	local x = addShop(sel, "cafe", 1)
	P.List(sel.s, sel.ctx(), S.st, x.id, 5e6)
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("still listed before the end", #sel.s.shops == 0)
	clock += P.LEN
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("no bids -> back at the end", #sel.s.shops == 1 and next(sel.s.pauc.mine) == nil and S.map["10_1"].st == "back")
	P.List(sel.s, sel.ctx(), S.st, x.id, 5e6)
	local c0 = sel.s.cash
	check("cancel before bids", (P.Cancel(sel.s, sel.ctx(), S.st, "10_1")))
	check("fee not refunded on cancel", sel.s.cash == c0 and #sel.s.shops == 1)
end

-- ---------- 4. unclaimed 7 days: seller takes it back, winner refunded ----------
do
	local S = newStore()
	local sel, w = player(20, 1e6), player(21, 1e7)
	local x = addShop(sel, "cafe", 1)
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	P.Bid(w.s, w.ctx(), S.st, "20_1", 1e6)
	clock += P.LEN + 3600
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("seller waits during grace", #sel.s.shops == 0)
	check("early take back refused", not P.Cancel(sel.s, sel.ctx(), S.st, "20_1"))
	clock += P.GRACE
	check("take back after grace", (P.Cancel(sel.s, sel.ctx(), S.st, "20_1")))
	check("seller has business", #sel.s.shops == 1)
	P.Sweep(w.s, w.ctx(), S.st)
	check("winner refunded", w.s.cash == 1e7 and #w.s.shops == 0)
end

-- ---------- 5. failures: services down, lost answers, crashes ----------
do
	local S = newStore()
	local sel, b = player(30, 1e6), player(31, 1e7)
	local x = addShop(sel, "cafe", 1)
	-- listing write lands but the answer is lost: stays pending, the sweep confirms it
	S.lose = true
	local ok = P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	S.lose = false
	check("lost answer: not ok", not ok)
	check("lost answer: pending", sel.s.pauc.mine["30_1"].pend == true)
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("lost answer: confirmed by sweep", sel.s.pauc.mine["30_1"].pend == nil and #sel.s.shops == 0)
	-- service down for a bid: nothing changes
	S.down = true
	local c0 = b.s.cash
	check("bid while down refused", select(2, P.Bid(b.s, b.ctx(), S.st, "30_1", 1e6)) == P.BUSY and b.s.cash == c0)
	local log = P.Sweep(b.s, b.ctx(), S.st)
	check("sweep while down is a no-op", #log == 0)
	S.down = false
	-- bid lands, answer lost: escrow kept, sweep keeps it (top bidder)
	S.lose = true
	P.Bid(b.s, b.ctx(), S.st, "30_1", 1e6)
	S.lose = false
	P.Sweep(b.s, b.ctx(), S.st)
	check("lost bid answer: escrow kept", P.Held(b.s) == 1e6 and b.s.cash == 9e6)
	-- winner crashes right after claiming (save not written): reload the earlier save, sweep resumes the claim
	clock += P.LEN
	local before = deep(b.s)
	local okU = S.st.update("30_1", function(a)
		a.st = "sold"
		return a
	end)
	check("claim write", okU)
	b.s = before
	P.Sweep(b.s, b.ctx(), S.st)
	check("resumed claim gives business", #b.s.shops == 1 and P.Held(b.s) == 0)
	P.Sweep(sel.s, sel.ctx(), S.st)
	local n = 0
	for _ in pairs(sel.s.pauc.pay) do
		n += 1
	end
	check("seller has exactly one payout", n == 1, n)
	-- the seller also saw the sold listing (backup path) before the queue: still one payout
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	n = 0
	for _ in pairs(sel.s.pauc.pay) do
		n += 1
	end
	check("still one payout", n == 1)
end

-- ---------- 6. a listing that never reached the auction house: business and fee come back ----------
do
	local S = newStore()
	local sel = player(40, 1e6)
	local x = addShop(sel, "cafe", 1)
	S.down = true
	check("list while down", select(2, P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)) == P.BUSY)
	S.down = false
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("never listed: business back", #sel.s.shops == 1)
	check("never listed: fee back", sel.s.cash == 1e6, sel.s.cash)
	-- a bid on a listing that vanished (expired) is refunded
	local b = player(41, 1e6)
	b.s.pauc = { esc = { ["9_9"] = { amt = 5e5, k = "cafe", c = 3 } } }
	b.s.cash = 5e5
	P.Sweep(b.s, b.ctx(), S.st)
	check("vanished listing: escrow back", b.s.cash == 1e6 and P.Held(b.s) == 0)
end

-- ---------- 7. failed saves: nothing touches shared storage, in-memory changes are undone ----------
do
	local S = newStore()
	local sel, b = player(50, 1e6), player(51, 1e7)
	local x = addShop(sel, "cafe", 1)
	sel.saved = deep(sel.s)
	sel.failSave = true
	check("list with failed save: busy", select(2, P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)) == P.BUSY)
	check("list with failed save: undone", sel.s.cash == 1e6 and #sel.s.shops == 1 and next(sel.s.pauc.mine) == nil)
	check("list with failed save: no listing", S.map["50_1"] == nil)
	sel.failSave = false
	check("list ok after", (P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)))
	b.saved = deep(b.s)
	b.failSave = true
	check("bid with failed save: busy", select(2, P.Bid(b.s, b.ctx(), S.st, "50_1", 1e6)) == P.BUSY)
	check("bid with failed save: undone", b.s.cash == 1e7 and P.Held(b.s) == 0)
	check("bid with failed save: listing untouched", S.map["50_1"].hb == 0)
	-- crash: reload the last good save; nothing to put right
	b.s = deep(b.saved)
	b.failSave = false
	P.Sweep(b.s, b.ctx(), S.st)
	check("bid crash: cash intact", b.s.cash == 1e7 and P.Held(b.s) == 0)
	check("bid lands after", (P.Bid(b.s, b.ctx(), S.st, "50_1", 1e6)))
	-- the claim: my save fails -> the claim flag isn't saved, so "sold" is never written; nothing changes
	clock += P.LEN
	b.failSave = true
	P.Sweep(b.s, b.ctx(), S.st)
	check("claim with failed save: listing not sold", S.map["50_1"] and S.map["50_1"].st == "open")
	check("claim with failed save: undone", #b.s.shops == 0 and P.Held(b.s) == 1e6 and next(b.s.pauc.out) == nil)
	-- the flag saves but the save after the "sold" write fails -> undone, payout not delivered, listing kept "sold"
	b.failSave = false
	local realU = S.st.update
	S.st.update = function(id, fn)
		b.failSave = true
		return realU(id, fn)
	end
	P.Sweep(b.s, b.ctx(), S.st)
	S.st.update = realU
	check("claim with failed final save: listing sold", S.map["50_1"] and S.map["50_1"].st == "sold")
	check("claim with failed final save: undone", #b.s.shops == 0 and P.Held(b.s) == 1e6 and next(b.s.pauc.out) == nil)
	check("claim with failed save: payout already queued (same id, before the business)", S.q[50] and #S.q[50] == 1)
	-- crash, reload, the sweep claims again
	b.s = deep(b.saved)
	b.failSave = false
	P.Sweep(b.s, b.ctx(), S.st)
	check("claim after crash: business", #b.s.shops == 1 and P.Held(b.s) == 0 and b.s.cash == 9e6)
	check("claim after crash: payout queued once", S.q[50] and #S.q[50] == 1 and S.map["50_1"].st == "sold")
	-- seller's save fails while draining: the queue keeps the payout
	sel.failSave = true
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("drain with failed save: queue kept", #S.q[50] == 1 and next(sel.saved.pauc.pay) == nil and sel.saved.pauc.mine["50_1"] ~= nil)
	sel.s = deep(sel.saved)
	sel.failSave = false
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	local n = 0
	for _ in pairs(sel.s.pauc.pay) do
		n += 1
	end
	check("drain after crash: one payout, queue cleared", n == 1 and #S.q[50] == 0 and next(sel.s.pauc.mine) == nil)
	-- a sweep with nothing to do doesn't write the save
	local s0 = sel.saves
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("idle sweep doesn't save", sel.saves == s0, sel.saves - s0)
end

-- ---------- 8. expired records, old payouts, stale "back" records, escrow cap ----------
do
	local S = newStore()
	-- a claimed bid whose listing vanished long after the claim: it may have been sold to me (record expired), so no refund
	local b = player(60, 0)
	b.s.pauc = { esc = { ["9_8"] = { amt = 5e5, k = "cafe", c = 3, e = clock - P.TTL - 10, claim = clock - P.TTL - 1 } } }
	local log = P.Sweep(b.s, b.ctx(), S.st)
	check("claimed escrow, record missing: spent, no refund", b.s.cash == 0 and P.Held(b.s) == 0 and #log == 1)
	-- ... a claimed one whose record vanished before a "sold" write could expire was never sold: refunded
	b.s.pauc.esc["9_6"] = { amt = 3e5, k = "cafe", c = 3, e = clock - 10 * 86400, claim = clock - 10 * 86400 + 3600 }
	P.Sweep(b.s, b.ctx(), S.st)
	check("claimed escrow, record missing too soon: refund", b.s.cash == 3e5 and P.Held(b.s) == 0, b.s.cash)
	b.s.cash = 0
	-- ... but an old-code "sold" record (expiry LEN + GRACE + 7 d after the write) can be gone before e + RTTL - SKEW: a claimed
	-- escrow past max(e, claim) + OLD_TTL is spent (the seller may already have been paid from that record)
	b.s.pauc.esc["9_5"] = { amt = 4e5, k = "cafe", c = 3, e = clock - 20 * 86400, claim = clock - P.OLD_TTL - 60 }
	P.Sweep(b.s, b.ctx(), S.st)
	check("claimed escrow, old-code record expired: spent, no refund", b.s.cash == 0 and P.Held(b.s) == 0, b.s.cash)
	-- ... and one just inside the old expiry is still refunded
	b.s.pauc.esc["9_4"] = { amt = 2e5, k = "cafe", c = 3, e = clock - P.OLD_TTL, claim = clock - P.OLD_TTL + 3600 }
	P.Sweep(b.s, b.ctx(), S.st)
	check("claimed escrow, inside old expiry: refund", b.s.cash == 2e5 and P.Held(b.s) == 0, b.s.cash)
	b.s.cash = 0
	-- ... an unclaimed one is refunded however long ago it ended
	b.s.pauc.esc["9_7"] = { amt = 5e5, k = "cafe", c = 3, e = clock - P.TTL - 1 }
	P.Sweep(b.s, b.ctx(), S.st)
	check("unclaimed vanished listing past TTL: refund", b.s.cash == 5e5)
	-- a payout older than KEEP is still paid when the seller was never paid (A.mine still holds the listing); a collected
	-- one older than KEEP is cleared, and its id is remembered until the queue no longer holds it
	local sel = player(61, 0)
	sel.s.pauc = { done = { ["61_3_5"] = clock - P.KEEP - 5, ["61_4_5"] = clock - P.KEEP - 5 }, mine = { ["61_1"] = { x = { id = 1, k = "cafe", c = 3, lv = 1 }, min = 1e5, e = clock - P.KEEP - 100, fee = 0, hi = 0, hb = 0, hn = "" } } }
	S.q[61] = { { id = "61_1_5", a = "61_1", to = 61, amt = 1e6, k = "cafe", c = 3, t = clock - P.KEEP - 1 }, { id = "61_2_5", a = "61_2", to = 61, amt = 2e6, k = "cafe", c = 3, t = clock - 10 }, { id = "61_3_5", a = "61_3", to = 61, amt = 3e6, k = "cafe", c = 3, t = clock - P.KEEP - 9 } }
	S.down = false
	local realQ = S.st.qupdate
	local sawDone
	S.st.qupdate = function(uid, fn) -- the queue clear fails once: the collected id must be kept
		sawDone = sel.s.pauc.done["61_3_5"] ~= nil
		return false
	end
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("payout older than 60 d still paid", sel.s.pauc.pay["61_1_5"] ~= nil and sel.s.pauc.pay["61_2_5"] ~= nil)
	check("old payout for a never-paid seller paid, listing cleared", sel.s.pauc.pay["61_1_5"] ~= nil and sel.s.pauc.mine["61_1"] == nil)
	check("old collected payout not paid again", sel.s.pauc.pay["61_3_5"] == nil and sawDone)
	check("old done id kept while queued", sel.s.pauc.done["61_3_5"] ~= nil)
	check("old done id not in the queue forgotten", sel.s.pauc.done["61_4_5"] == nil)
	S.st.qupdate = realQ
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("queue cleared", #S.q[61] == 0)
	check("old done id forgotten once cleared", sel.s.pauc.done["61_3_5"] == nil and sel.s.pauc.pay["61_3_5"] == nil)
	-- the old payout is replayed into the queue after its done id was pruned: A.mine no longer holds the listing -> not paid, cleared
	S.q[61] = { { id = "61_3_5", a = "61_3", to = 61, amt = 3e6, k = "cafe", c = 3, t = clock - P.KEEP - 9 } }
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("replay after done id pruned not paid", sel.s.pauc.pay["61_3_5"] == nil and sel.s.pauc.done["61_3_5"] == nil)
	check("replay after done id pruned cleared from queue", #S.q[61] == 0)
	-- a pending listing that finds an old "back" record never landed: business and fee come back
	local c = player(62, 1e6)
	local x = addShop(c, "cafe", 1)
	S.down = true
	P.List(c.s, c.ctx(), S.st, x.id, 1e6)
	S.down = false
	S.map["62_1"] = { id = "62_1", uid = 62, st = "back", e = clock - 5 }
	P.Sweep(c.s, c.ctx(), S.st)
	check("stale back record: business and fee back", #c.s.shops == 1 and c.s.cash == 1e6 and S.map["62_1"].st == "back", c.s.cash)
	-- escrow checks are capped per sweep and taken in turn
	local d = player(63, 0)
	d.s.pauc = { esc = {} }
	for i = 1, 25 do
		S.map["70_" .. i] = { id = "70_" .. i, uid = 70, st = "open", hb = 63, hi = 1, e = clock + 3600, k = "cafe", c = 3 }
		d.s.pauc.esc["70_" .. i] = { amt = 1, k = "cafe", c = 3, e = clock + 3600 }
	end
	S.calls = 0
	P.Sweep(d.s, d.ctx(), S.st)
	check("escrow gets capped", S.calls == P.ESCMAX, S.calls)
	for i = 1, 25 do
		if i ~= 13 then
			S.map["70_" .. i].hb = 99
		end
	end
	P.Sweep(d.s, d.ctx(), S.st)
	P.Sweep(d.s, d.ctx(), S.st)
	P.Sweep(d.s, d.ctx(), S.st)
	check("escrow checked in turn", P.Held(d.s) == 1 and d.s.pauc.esc["70_13"] ~= nil, P.Held(d.s))
end

-- ---------- 8b. outbid bidder away for weeks; claim flag saved before "sold"; pend saved before "back" ----------
do
	local S = newStore()
	local sel, b1, b2 = player(80, 1e6), player(81, 1e7), player(82, 1e7)
	local x = addShop(sel, "cafe", 1)
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	P.Bid(b1.s, b1.ctx(), S.st, "80_1", 1e6)
	P.Bid(b2.s, b2.ctx(), S.st, "80_1", 2e6)
	-- b2 never claims; the seller takes it back after the grace; b1 (outbid) is away 20 days
	clock += P.LEN + P.GRACE
	check("seller takes back unclaimed", (P.Cancel(sel.s, sel.ctx(), S.st, "80_1")))
	check("back record kept", S.map["80_1"].st == "back")
	clock += 20 * 86400
	P.Sweep(b1.s, b1.ctx(), S.st)
	check("outbid bidder away 20 days refunded", b1.s.cash == 1e7 and P.Held(b1.s) == 0, b1.s.cash)
	P.Sweep(b2.s, b2.ctx(), S.st)
	check("unclaimed winner away refunded", b2.s.cash == 1e7 and P.Held(b2.s) == 0, b2.s.cash)

	-- the claim flag is in the saved game before "sold" is written; a failed save stops the claim
	local sel2, w = player(83, 1e6), player(84, 1e7)
	local y = addShop(sel2, "cafe", 1)
	P.List(sel2.s, sel2.ctx(), S.st, y.id, 1e6)
	P.Bid(w.s, w.ctx(), S.st, "83_1", 1e6)
	clock += P.LEN
	w.failSave = true
	P.Sweep(w.s, w.ctx(), S.st)
	check("claim flag save fails: no sold write", S.map["83_1"].st == "open" and w.s.pauc.esc["83_1"].claim == nil)
	w.failSave = false
	local realU = S.st.update
	local flagged
	S.st.update = function(id, fn)
		flagged = w.saved and w.saved.pauc.esc[id] and w.saved.pauc.esc[id].claim ~= nil
		return realU(id, fn)
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	check("claim flag saved before sold", flagged == true)
	check("claim completes", #w.s.shops == 1 and P.Held(w.s) == 0)

	-- a pending listing that landed: pend=false is saved before "back" is written (sweep, then cancel)
	for _, viaCancel in ipairs({ false, true }) do
		local s3 = player(viaCancel and 86 or 85, 1e6)
		local z = addShop(s3, "cafe", 1)
		S.lose = true
		P.List(s3.s, s3.ctx(), S.st, z.id, 1e6)
		S.lose = false
		local lid = P.Id(s3.ctx().uid, z.id)
		check("pending listing", s3.s.pauc.mine[lid].pend == true and s3.saved.pauc.mine[lid].pend == true)
		if not viaCancel then
			clock += P.LEN
		end
		local savedPend
		S.st.update = function(id, fn)
			savedPend = s3.saved.pauc.mine[id] and s3.saved.pauc.mine[id].pend
			return realU(id, fn)
		end
		local c0 = s3.s.cash
		if viaCancel then
			P.Cancel(s3.s, s3.ctx(), S.st, lid)
		else
			P.Sweep(s3.s, s3.ctx(), S.st)
		end
		S.st.update = realU
		local tag = viaCancel and "cancel" or "sweep"
		check("pend cleared in save before back (" .. tag .. ")", savedPend == nil)
		check("taken back, fee not refunded (" .. tag .. ")", #s3.s.shops == 1 and s3.s.cash == c0 and S.map[lid].st == "back")
	end
end

-- ---------- 10. one result per listing: claim vs take-back interleavings (TODO 96 a/b) ----------
do
	local function setup(su, wu)
		local S = newStore()
		local sel, w = player(su, 1e6), player(wu, 1e7)
		local x = addShop(sel, "cafe", 1)
		P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
		local id = P.Id(su, x.id)
		P.Bid(w.s, w.ctx(), S.st, id, 2e6)
		return S, sel, w, id
	end
	local realU
	local function paid(sel)
		local n = 0
		for _ in pairs(sel.s.pauc.pay) do
			n += 1
		end
		return n
	end
	-- exactly one side ends with the business, and money only moves escrow -> payout
	local function settled(tag, S, sel, w, id)
		P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
		P.Sweep(w.s, w.ctx(), S.st)
		P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
		local shops = #sel.s.shops + #w.s.shops
		local st = S.map[id] and S.map[id].st
		check(tag .. ": one business", shops == 1, shops)
		check(tag .. ": nothing left pending", next(sel.s.pauc.mine) == nil and P.Held(w.s) == 0)
		if #w.s.shops == 1 then
			check(tag .. ": sold -> seller paid once, winner charged", st == "sold" and paid(sel) == 1 and w.s.cash == 8e6, w.s.cash)
		else
			check(tag .. ": back -> no payout, winner refunded", (st == "back" or st == nil) and paid(sel) == 0 and w.s.cash == 1e7, w.s.cash)
		end
	end

	-- winner first sweeps after the claim window: the auction goes back (winner refunded, seller gets the business)
	local S, sel, w, id = setup(200, 201)
	clock += P.LEN + P.GRACE + 60
	local log = P.Sweep(w.s, w.ctx(), S.st)
	check("late winner: record back", S.map[id].st == "back" and S.map[id].rt == clock)
	check("late winner: refunded at once", w.s.cash == 1e7 and P.Held(w.s) == 0 and log[1] and log[1]:find("within 7 days") ~= nil, log[1])
	settled("late winner", S, sel, w, id)

	-- (b) winner's claim attempt fails (service error) and they stay away 30 days while the seller takes it back: refunded
	S, sel, w, id = setup(202, 203)
	clock += P.LEN + 3600
	realU = S.st.update
	S.st.update = function()
		return false, "down"
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	check("claim errored: flag saved, still open", w.saved.pauc.esc[id].claim ~= nil and S.map[id].st == "open")
	clock += P.GRACE
	check("seller takes back after the window", (P.Cancel(sel.s, sel.ctx(), S.st, id)))
	clock += 30 * 86400
	settled("errored claim, away 30 d", S, sel, w, id)
	-- ... even past the back record's life (it expired: before e + RTTL - SKEW a missing record was never sold)
	S, sel, w, id = setup(204, 205)
	clock += P.LEN + 3600
	realU = S.st.update
	S.st.update = function()
		return false, "down"
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	clock += P.GRACE
	P.Cancel(sel.s, sel.ctx(), S.st, id)
	S.map[id] = nil -- evicted early (worst case)
	P.Sweep(w.s, w.ctx(), S.st)
	check("errored claim, record gone early: refunded", w.s.cash == 1e7 and P.Held(w.s) == 0, w.s.cash)

	-- simultaneous: winner's claim and seller's take-back race at the end of the window (servers' clocks 2 s apart)
	for _, wFirst in ipairs({ true, false }) do
		local tag = wFirst and "race, claim lands first" or "race, take-back lands first"
		S, sel, w, id = setup(wFirst and 206 or 208, wFirst and 207 or 209)
		clock += P.LEN + P.GRACE - 1 -- winner's server: still inside the window
		local wctx = w.ctx()
		clock += 2 -- seller's server: past it
		local sctx = sel.ctx()
		if wFirst then
			P.Sweep(w.s, wctx, S.st)
			check(tag .. ": take-back refused", not P.Cancel(sel.s, sctx, S.st, id))
		else
			check(tag .. ": take-back ok", (P.Cancel(sel.s, sctx, S.st, id)))
			P.Sweep(w.s, wctx, S.st)
		end
		settled(tag, S, sel, w, id)
	end
	-- simultaneous inside one update: the seller's take-back runs while the winner's claim is mid-flight (stale read for both)
	S, sel, w, id = setup(210, 211)
	clock += P.LEN + P.GRACE + 5
	S.stale[id] = deep(S.map[id]) -- seller's get sees "open" ...
	local inner = S.st.update
	local once = true
	S.st.update = function(lid, fn)
		if once then
			once = false
			-- ... and the winner's late "back" lands just before the seller's update
			P.Sweep(w.s, w.ctx(), S.st)
		end
		return inner(lid, fn)
	end
	P.Sweep(sel.s, sel.ctx(), S.st)
	S.st.update = inner
	settled("stale read, both write back", S, sel, w, id)

	-- retry after service errors: lost answer on the sold write, then the payout queue down, then fine
	S, sel, w, id = setup(212, 213)
	clock += P.LEN + 60
	S.lose = true
	P.Sweep(w.s, w.ctx(), S.st)
	S.lose = false
	check("lost sold answer: sold, nothing applied yet", S.map[id].st == "sold" and #w.s.shops == 0 and P.Held(w.s) == 2e6)
	S.qdown = true
	P.Sweep(w.s, w.ctx(), S.st)
	check("queue down: no business before the payout is queued", #w.s.shops == 0 and P.Held(w.s) == 2e6 and S.q[212] == nil)
	S.qdown = false
	P.Sweep(w.s, w.ctx(), S.st)
	P.Sweep(w.s, w.ctx(), S.st)
	check("retry: business once, payout queued once", #w.s.shops == 1 and S.q[212] and #S.q[212] == 1)
	settled("retries", S, sel, w, id)

	-- stale read for the seller: get says "open" past the window, the record is really "sold": take-back refused by the update
	S, sel, w, id = setup(214, 215)
	clock += P.LEN + P.GRACE - 10
	P.Sweep(w.s, w.ctx(), S.st)
	clock += 20
	local op = deep(S.map[id])
	op.st = "open"
	S.stale[id] = op
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("stale open read: seller not given the business", #sel.s.shops == 0)
	settled("stale seller read", S, sel, w, id)

	-- (a) seller away past the old 15-day TTL after a sale: the sold record (45 d) or the queued payout settles it, never a give-back
	S, sel, w, id = setup(216, 217)
	clock += P.LEN + 60
	P.Sweep(w.s, w.ctx(), S.st)
	S.q[216] = nil -- payout lost from the queue (worst case): the record alone must settle the seller
	clock += 30 * 86400
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("seller away 30 d: paid from the sold record", paid(sel) == 1 and #sel.s.shops == 0)
	S, sel, w, id = setup(218, 219)
	clock += P.LEN + 60
	P.Sweep(w.s, w.ctx(), S.st)
	clock += P.RTTL + 86400 -- the sold record has expired
	check("sold record expired", S.st.get(id) and select(2, S.st.get(id)) == nil)
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("seller away 46 d: paid from the queue, no give-back", paid(sel) == 1 and #sel.s.shops == 0)

	-- winner crashed after the sold write and comes back after the record expired: spent (the seller may have been paid)
	S, sel, w, id = setup(220, 221)
	clock += P.LEN + 60
	local snap
	realU = S.st.update
	S.st.update = function(lid, fn)
		snap = deep(w.saved)
		return realU(lid, fn)
	end
	P.Sweep(w.s, w.ctx(), S.st) -- the claim flag is in snap; then "crash"
	S.st.update = realU
	w.s = snap
	P.Sweep(sel.s, sel.ctx(), S.st) -- seller sees "sold" and books the payout from the record
	check("seller booked from record", paid(sel) == 1)
	clock += P.RTTL
	local c0 = w.s.cash
	P.Sweep(w.s, w.ctx(), S.st)
	check("crashed winner after expiry: escrow spent, no business, no refund", w.s.cash == c0 and P.Held(w.s) == 0 and #w.s.shops == 0)
	-- ... and if the seller never saw it either, the seller gets the business back: never more money or businesses than before
	S, sel, w, id = setup(222, 223)
	clock += P.LEN + 60
	realU = S.st.update
	S.st.update = function(lid, fn)
		snap = deep(w.saved)
		return realU(lid, fn)
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	w.s = snap
	S.q[222] = nil
	clock += P.RTTL + 86400
	P.Sweep(sel.s, sel.ctx(), S.st)
	P.Sweep(w.s, w.ctx(), S.st)
	check("both away past expiry: one business, escrow not refunded", #sel.s.shops + #w.s.shops == 1 and w.s.cash == 8e6 and P.Held(w.s) == 0, w.s.cash)
	-- a sold record about to expire: the winner doesn't take the business (spent), so a seller finding it gone can't double up
	S, sel, w, id = setup(224, 225)
	clock += P.LEN + 60
	S.qdown = true
	P.Sweep(w.s, w.ctx(), S.st)
	S.qdown = false
	clock += P.RTTL - P.SKEW
	P.Sweep(w.s, w.ctx(), S.st)
	check("sold near expiry: no business, no refund", #w.s.shops == 0 and P.Held(w.s) == 0 and w.s.cash == 8e6)
	check("helpers", P.Late(clock - P.RTTL + P.SKEW, clock) and not P.Late(clock - P.RTTL + P.SKEW + 1, clock))
end

-- ---------- 9. old saves and helpers ----------
do
	local s = { cash = 1 }
	check("defaults", type(P.S(s).mine) == "table" and type(s.pauc.done) == "table")
	check("worth of empty save", P.Worth({ cash = 0 }) == 0)
	check("min bid with no bids", P.MinBid({ min = 7, hb = 0 }) == 7)
	check("min bid +5% rounded up", P.MinBid({ hi = 101, hb = 5 }) == 107)
	check("net 95%", P.Net(1000) == 950)
	local list = P.Browse({ { key = "a", value = { st = "open", e = clock + 10 } }, { key = "b", value = { st = "sold", e = clock + 10 } }, { key = "c", value = { st = "open", e = clock + 5 } }, { key = "d", value = { st = "open", e = clock - 1 } } }, clock)
	check("browse filters and sorts", #list == 2 and list[1].e == clock + 5)
end

print(("PAuction stub tests: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failures")
end

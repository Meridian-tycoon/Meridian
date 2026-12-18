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

-- storage stub: values are deep-copied in and out (like the real services, which serialise them)
local function newStore()
	local S = { map = {}, q = {}, down = false, lose = false, calls = 0 }
	S.st = {
		get = function(id)
			S.calls += 1
			if S.down then
				return false, "down"
			end
			return true, deep(S.map[id])
		end,
		update = function(id, fn)
			if S.down then
				return false, "down"
			end
			local v = fn(deep(S.map[id]))
			if v == nil then
				return true, nil
			end
			S.map[id] = deep(v)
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
			if S.down then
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

local clock = 1e6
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
-- payouts in a queue (tombstones {tb = listing id} live there too)
local function pays(q)
	local n = 0
	for _, x in ipairs(q or {}) do
		if x.id then
			n += 1
		end
	end
	return n
end
local function pay1(q)
	for _, x in ipairs(q or {}) do
		if x.id then
			return x
		end
	end
	return {}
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
		clock += P.LEN + P.SKEW
		return select(2, P.Bid(b2.s, b2.ctx(), S.st, id, 5e6)) == "This auction has ended"
	end)())
	local log = P.Sweep(b1.s, b1.ctx(), S.st)
	check("winner gets the business", #b1.s.shops == 1 and b1.s.shops[1].k == "hotel" and b1.s.shops[1].level == 3, #b1.s.shops)
	check("escrow spent", P.Held(b1.s) == 0 and b1.s.cash == 8e6)
	check("payout queued for seller", pays(S.q[1]) == 1 and pay1(S.q[1]).amt == 2e6)
	check("sold listing removed after payout queued", S.map[id] == nil)
	check("winner log", log[1] and log[1]:find("You won the auction") ~= nil, log[1])
	P.Sweep(sel.s, sel.ctx(), S.st)
	local pid
	for k in pairs(sel.s.pauc.pay) do
		pid = k
	end
	check("seller sees payout", pid ~= nil and next(sel.s.pauc.mine) == nil)
	check("queue cleared after pickup", pays(S.q[1]) == 0)
	local cash0 = sel.s.cash
	check("collect", (P.Collect(sel.s, sel.ctx(), S.st, pid)))
	check("seller gets 95%", sel.s.cash - cash0 == 1.9e6, sel.s.cash - cash0)
	check("collect twice refused", not P.Collect(sel.s, sel.ctx(), S.st, pid))
	-- replaying the same payout into the queue is ignored
	S.q[1] = { { id = pid, a = id, to = 1, amt = 2e6, k = "hotel", c = 3 } }
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("replayed payout ignored", next(sel.s.pauc.pay) == nil and pays(S.q[1]) == 0)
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
	clock += P.LEN + P.SKEW
	P.Sweep(sel.s, sel.ctx(), S.st)
	check("no bids -> back at the end", #sel.s.shops == 1 and next(sel.s.pauc.mine) == nil and S.map["10_1"] == nil)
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
	clock += P.LEN + P.SKEW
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
	clock += P.LEN + P.SKEW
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
	check("claim with failed save: no payout queued", pays(S.q[50]) == 0)
	-- crash, reload, the sweep claims again
	b.s = deep(b.saved)
	b.failSave = false
	P.Sweep(b.s, b.ctx(), S.st)
	check("claim after crash: business", #b.s.shops == 1 and P.Held(b.s) == 0 and b.s.cash == 9e6)
	check("claim after crash: payout queued once", pays(S.q[50]) == 1 and S.map["50_1"] == nil)
	-- seller's save fails while draining: the queue keeps the payout
	sel.failSave = true
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("drain with failed save: queue kept", pays(S.q[50]) == 1 and next(sel.s.pauc.pay) == nil and sel.s.pauc.mine["50_1"] ~= nil)
	sel.s = deep(sel.saved)
	sel.failSave = false
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	local n = 0
	for _ in pairs(sel.s.pauc.pay) do
		n += 1
	end
	check("drain after crash: one payout, queue cleared", n == 1 and pays(S.q[50]) == 0 and next(sel.s.pauc.mine) == nil)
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
	b.s.pauc.esc["9_6"] = { amt = 3e5, k = "cafe", c = 3, e = clock - P.TTL - 10, claim = clock - 3600 }
	P.Sweep(b.s, b.ctx(), S.st)
	check("claimed escrow, record missing too soon: refund", b.s.cash == 3e5 and P.Held(b.s) == 0, b.s.cash)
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
	check("stale back record: business and fee back", #c.s.shops == 1 and c.s.cash == 1e6 and S.map["62_1"] == nil, c.s.cash)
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
	check("record gone", S.map["80_1"] == nil)
	clock += 20 * 86400
	check("past e + TTL", clock >= b1.s.pauc.esc["80_1"].e + P.TTL)
	P.Sweep(b1.s, b1.ctx(), S.st)
	check("outbid bidder away 20 days refunded", b1.s.cash == 1e7 and P.Held(b1.s) == 0, b1.s.cash)
	P.Sweep(b2.s, b2.ctx(), S.st)
	check("unclaimed winner away refunded", b2.s.cash == 1e7 and P.Held(b2.s) == 0, b2.s.cash)

	-- the claim flag is in the saved game before "sold" is written; a failed save stops the claim
	local sel2, w = player(83, 1e6), player(84, 1e7)
	local y = addShop(sel2, "cafe", 1)
	P.List(sel2.s, sel2.ctx(), S.st, y.id, 1e6)
	P.Bid(w.s, w.ctx(), S.st, "83_1", 1e6)
	clock += P.LEN + P.SKEW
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
			clock += P.LEN + P.SKEW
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
		check("taken back, fee not refunded (" .. tag .. ")", #s3.s.shops == 1 and s3.s.cash == c0 and S.map[lid] == nil)
	end
end

-- ---------- 8c. tombstones: "sold" / "back" outlive the listing TTL ----------
local function tombOf(S, uid, id)
	return P.FindTomb(S.q[uid], id)
end
do
	-- (a) the winner's claim writes "sold" (tombstone first), then a crash undoes the winner's save; both stay away past
	-- the TTL and the record expires. The seller must not get the business back, and the payout is paid once.
	local S = newStore()
	local sel, w = player(90, 1e6), player(91, 1e7)
	local x = addShop(sel, "cafe", 2)
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	P.Bid(w.s, w.ctx(), S.st, "90_1", 3e6)
	local total0 = money(sel) + money(w)
	clock += P.LEN + P.SKEW
	local realU = S.st.update
	local tombFirst
	S.st.update = function(id, fn)
		tombFirst = tombOf(S, 90, id) ~= nil
		w.failSave = true -- the save after "sold" fails: the winner's claim is undone in memory
		return realU(id, fn)
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	w.failSave = false
	w.s = deep(w.saved) -- crash: reload
	check("(a) sold tombstone written before the sold listing", tombFirst == true and S.map["90_1"].st == "sold")
	check("(a) tombstone is sold to the winner", tombOf(S, 90, "90_1").st == "sold" and tombOf(S, 90, "90_1").w == 91)
	check("(a) winner's claim undone", #w.s.shops == 0 and P.Held(w.s) == 3e6 and w.s.pauc.esc["90_1"].tb == true)
	-- the record expires; the seller comes back after e + TTL
	clock += P.TTL + 86400
	S.map["90_1"] = nil
	local log = P.Sweep(sel.s, sel.ctx(), S.st)
	check("(a) seller not handed the business back", #sel.s.shops == 0 and next(sel.s.pauc.mine) == nil, #sel.s.shops)
	local pid = P.PayId({ id = "90_1", e = tombOf(S, 90, "90_1").e })
	check("(a) payout booked from the tombstone", sel.s.pauc.pay[pid] ~= nil and sel.s.pauc.pay[pid].amt == 3e6 and #log == 1)
	check("(a) tombstone kept after drain", tombOf(S, 90, "90_1") ~= nil)
	check("(a) collect", (P.Collect(sel.s, sel.ctx(), S.st, pid)))
	-- the winner returns past claim + TTL: finishes from the tombstone (business, escrow spent), payout pushed once
	P.Sweep(w.s, w.ctx(), S.st)
	check("(a) winner finishes from the tombstone", #w.s.shops == 1 and w.s.shops[1].level == 2 and P.Held(w.s) == 0 and w.s.cash == 7e6, w.s.cash)
	check("(a) payout pushed with the sale time", pays(S.q[90]) == 1 and pay1(S.q[90]).t == tombOf(S, 90, "90_1").t)
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("(a) pushed payout not paid twice", next(sel.s.pauc.pay) == nil and pays(S.q[90]) == 0)
	-- even once the seller's collected id is forgotten (past KEEP), a late replay of the payout isn't paid again
	clock += P.KEEP + 86400
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	S.q[90] = S.q[90] or {}
	table.insert(S.q[90], deep(pay1({ { id = pid, a = "90_1", to = 90, amt = 3e6, k = "cafe", c = 3, t = tombOf(S, 90, "90_1").t } })))
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	check("(a) late replay not paid", next(sel.s.pauc.pay) == nil and sel.s.pauc.done[pid] == nil)
	check("(a) money conserved except the sale fee", total0 - (money(sel) + money(w)) == 3e6 * P.FEE, total0 - (money(sel) + money(w)))

	-- (b) the winner's claim fails (service error writing the tombstone); the seller takes it back after the grace;
	-- the winner stays away past claim + TTL: the "back" tombstone refunds the escrow
	local sel2, w2 = player(92, 1e6), player(93, 1e7)
	local y = addShop(sel2, "cafe", 1)
	P.List(sel2.s, sel2.ctx(), S.st, y.id, 1e6)
	P.Bid(w2.s, w2.ctx(), S.st, "92_1", 2e6)
	clock += P.LEN + P.SKEW
	local realQ = S.st.qupdate
	S.st.qupdate = function()
		return false
	end
	P.Sweep(w2.s, w2.ctx(), S.st)
	S.st.qupdate = realQ
	check("(b) claim flag saved, claim failed", w2.saved.pauc.esc["92_1"].claim ~= nil and S.map["92_1"].st == "open" and tombOf(S, 92, "92_1") == nil)
	clock += P.GRACE
	check("(b) seller takes back", (P.Cancel(sel2.s, sel2.ctx(), S.st, "92_1")))
	check("(b) back tombstone", tombOf(S, 92, "92_1") and tombOf(S, 92, "92_1").st == "back" and S.map["92_1"] == nil)
	clock += P.TTL + 86400
	P.Sweep(w2.s, w2.ctx(), S.st)
	check("(b) winner away past claim + TTL refunded", w2.s.cash == 1e7 and P.Held(w2.s) == 0 and #w2.s.shops == 0, w2.s.cash)
	check("(b) seller has the business", #sel2.s.shops == 1)
	-- the tombstone can't be read: nothing settled yet
	local sel3, w3 = player(94, 1e6), player(95, 1e7)
	local z = addShop(sel3, "cafe", 1)
	P.List(sel3.s, sel3.ctx(), S.st, z.id, 1e6)
	P.Bid(w3.s, w3.ctx(), S.st, "94_1", 1e6)
	clock += P.LEN + P.SKEW
	S.st.qupdate = function()
		return false
	end
	P.Sweep(w3.s, w3.ctx(), S.st)
	S.st.qupdate = realQ
	S.map["94_1"] = nil
	clock += P.TTL + 86400
	local realG = S.st.qget
	S.st.qget = function()
		return false
	end
	P.Sweep(w3.s, w3.ctx(), S.st)
	S.st.qget = realG
	check("tombstone unreadable: escrow kept", P.Held(w3.s) == 1e6 and w3.s.cash == 9e6)
	P.Sweep(w3.s, w3.ctx(), S.st)
	check("no tombstone (tb claim): never sold, refunded", P.Held(w3.s) == 0 and w3.s.cash == 1e7)
	-- a tb claim with no tombstone past P.TOMB: too old to tell, settled as spent (no refund)
	local w4 = player(96, 0)
	w4.s.pauc = { esc = { ["97_1"] = { amt = 5e5, k = "cafe", c = 3, e = clock - P.TOMB - 10, claim = clock - P.TOMB - 1, tb = true } } }
	P.Sweep(w4.s, w4.ctx(), S.st)
	check("tb claim past TOMB, no tombstone: spent", w4.s.cash == 0 and P.Held(w4.s) == 0)
end
do
	-- races: whoever writes the tombstone first decides
	local S = newStore()
	local sel, w = player(100, 1e6), player(101, 1e7)
	local x = addShop(sel, "cafe", 1)
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	P.Bid(w.s, w.ctx(), S.st, "100_1", 1e6)
	clock += P.LEN + P.GRACE
	-- the winner's "sold" tombstone is in, the listing write failed: the seller can't take it back
	local realU = S.st.update
	S.st.update = function()
		return false
	end
	P.Sweep(w.s, w.ctx(), S.st)
	S.st.update = realU
	check("race: sold tombstone, listing still open", tombOf(S, 100, "100_1").st == "sold" and S.map["100_1"].st == "open")
	check("race: seller can't take back once sold", not P.Cancel(sel.s, sel.ctx(), S.st, "100_1") and #sel.s.shops == 0)
	P.Sweep(w.s, w.ctx(), S.st)
	check("race: winner completes", #w.s.shops == 1 and P.Held(w.s) == 0)
	-- the seller's "back" tombstone is in, the listing write failed: the winner's claim is refused and refunded
	local sel2, w2 = player(102, 1e6), player(103, 1e7)
	local y = addShop(sel2, "cafe", 1)
	P.List(sel2.s, sel2.ctx(), S.st, y.id, 1e6)
	P.Bid(w2.s, w2.ctx(), S.st, "102_1", 1e6)
	clock += P.LEN + P.GRACE
	S.st.update = function()
		return false
	end
	check("race: back write fails", not P.Cancel(sel2.s, sel2.ctx(), S.st, "102_1"))
	S.st.update = realU
	check("race: back tombstone in", tombOf(S, 102, "102_1").st == "back")
	P.Sweep(w2.s, w2.ctx(), S.st)
	check("race: winner refunded, no sale", w2.s.cash == 1e7 and #w2.s.shops == 0 and S.map["102_1"].st == "open")
	check("race: seller then takes it back", (P.Cancel(sel2.s, sel2.ctx(), S.st, "102_1")) and #sel2.s.shops == 1)
	-- a listing with a winner is never written "back" without the tombstone
	local sel3, w3 = player(104, 1e6), player(105, 1e7)
	local z = addShop(sel3, "cafe", 1)
	P.List(sel3.s, sel3.ctx(), S.st, z.id, 1e6)
	P.Bid(w3.s, w3.ctx(), S.st, "104_1", 1e6)
	clock += P.LEN + P.GRACE
	local realQ = S.st.qupdate
	S.st.qupdate = function()
		return false
	end
	check("no back without its tombstone", select(2, P.Cancel(sel3.s, sel3.ctx(), S.st, "104_1")) == P.BUSY and S.map["104_1"].st == "open")
	S.st.qupdate = realQ
	-- old tombstones are pruned by age only; payouts and young tombstones stay
	S.q[106] = { { tb = "106_1", st = "back", t = clock - P.TOMB - 1 }, { tb = "106_2", st = "sold", t = clock - 10 } }
	for i = 1, 50 do
		table.insert(S.q[106], { tb = "106_x" .. i, st = "back", t = clock - 5 })
	end
	local sel4 = player(106, 0)
	P.Sweep(sel4.s, sel4.ctx(), S.st, { queue = true })
	check("old tombstone pruned by age", tombOf(S, 106, "106_1") == nil and tombOf(S, 106, "106_2") ~= nil and #S.q[106] == 51, #S.q[106])
end

-- ---------- 8d. clock skew, stale tombstones, relisted ids ----------
do
	-- (1) the winner claims only P.SKEW after the end
	local S = newStore()
	local sel, a, b = player(110, 1e6), player(111, 1e7), player(112, 1e7)
	local x = addShop(sel, "cafe", 1)
	P.List(sel.s, sel.ctx(), S.st, x.id, 1e6)
	local id = "110_1"
	local E = S.map[id].e
	P.Bid(a.s, a.ctx(), S.st, id, 1e6)
	local total0 = money(sel) + money(a) + money(b)
	clock = E + P.SKEW - 1
	P.Sweep(a.s, a.ctx(), S.st)
	check("skew: no claim before end + SKEW", tombOf(S, 110, id) == nil and S.map[id].st == "open" and P.Held(a.s) == 1e6)
	-- (2) a's server clock is ahead: a's "sold" tombstone goes in, then b's bid lands (b's server still sees it open)
	clock = E + P.SKEW
	local realQ = S.st.qupdate
	local injected = false
	S.st.qupdate = function(uid, fn)
		local r = realQ(uid, fn)
		if uid == 110 and not injected and tombOf(S, 110, id) then
			injected = true
			local c = clock
			clock = E - 1
			P.Bid(b.s, b.ctx(), S.st, id, 2e6)
			clock = c
		end
		return r
	end
	P.Sweep(a.s, a.ctx(), S.st)
	S.st.qupdate = realQ
	check("skew: b's late bid landed", injected and S.map[id].hb == 112 and S.map[id].hi == 2e6)
	check("skew: a's sold tombstone taken out again", P.FindTomb(S.q[110], id, E) == nil and S.map[id].st == "open")
	P.Sweep(a.s, a.ctx(), S.st)
	check("skew: a refunded", P.Held(a.s) == 0 and a.s.cash == 1e7 and #a.s.shops == 0)
	P.Sweep(b.s, b.ctx(), S.st)
	check("skew: b wins", #b.s.shops == 1 and P.Held(b.s) == 0 and b.s.cash == 8e6, b.s.cash)
	P.Sweep(sel.s, sel.ctx(), S.st, { queue = true })
	local got = 0
	for pid in pairs(sel.s.pauc.pay) do
		got += 1
		P.Collect(sel.s, sel.ctx(), S.st, pid)
	end
	check("skew: seller paid b's bid once", got == 1 and sel.s.cash == 1e6 - P.Fee(1e6) + P.Net(2e6), sel.s.cash)
	check("skew: no money created", total0 - (money(sel) + money(a) + money(b)) == 2e6 * P.FEE, total0 - (money(sel) + money(a) + money(b)))

	-- (3) a crashes before taking its tombstone out: b's claim (higher bid) replaces it; a's next sweep refunds a
	local sel2, a2, b2 = player(113, 1e6), player(114, 1e7), player(115, 1e7)
	local y = addShop(sel2, "cafe", 1)
	P.List(sel2.s, sel2.ctx(), S.st, y.id, 1e6)
	local id2 = "113_1"
	local E2 = S.map[id2].e
	P.Bid(a2.s, a2.ctx(), S.st, id2, 1e6)
	local t2 = money(sel2) + money(a2) + money(b2)
	clock = E2 + P.SKEW
	local realU = S.st.update
	S.st.update = function(lid, fn)
		if lid == id2 and tombOf(S, 113, id2) and S.map[lid].hb == 114 then
			-- b's late bid lands just before a's "sold" write; a's server then stops (no untomb)
			S.map[lid].hb, S.map[lid].hi, S.map[lid].hn = 115, 2e6, "P115"
			S.st.qupdate = function()
				return false
			end
		end
		return realU(lid, fn)
	end
	b2.s.cash -= 2e6
	P.S(b2.s).esc[id2] = { amt = 2e6, k = "cafe", c = 3, lv = 1, e = E2 }
	P.Sweep(a2.s, a2.ctx(), S.st)
	S.st.update, S.st.qupdate = realU, realQ
	check("replace: a's stale tombstone still in", tombOf(S, 113, id2).w == 114 and S.map[id2].st == "open")
	P.Sweep(b2.s, b2.ctx(), S.st)
	check("replace: b's higher claim replaces it and wins", #b2.s.shops == 1 and tombOf(S, 113, id2).w == 115 and P.Held(b2.s) == 0)
	P.Sweep(a2.s, a2.ctx(), S.st)
	check("replace: a refunded", P.Held(a2.s) == 0 and a2.s.cash == 1e7)
	P.Sweep(sel2.s, sel2.ctx(), S.st, { queue = true })
	for pid in pairs(sel2.s.pauc.pay) do
		P.Collect(sel2.s, sel2.ctx(), S.st, pid)
	end
	check("replace: no money created", t2 - (money(sel2) + money(a2) + money(b2)) == 2e6 * P.FEE, t2 - (money(sel2) + money(a2) + money(b2)))

	-- (4) the seller never books a "sold" tombstone whose bid is under one it has seen
	local sel3, a3, b3 = player(116, 1e6), player(117, 1e7), player(118, 1e7)
	local z = addShop(sel3, "cafe", 1)
	P.List(sel3.s, sel3.ctx(), S.st, z.id, 1e6)
	local id3 = "116_1"
	local E3 = S.map[id3].e
	P.Bid(a3.s, a3.ctx(), S.st, id3, 1e6)
	P.Bid(b3.s, b3.ctx(), S.st, id3, 2e6)
	P.Sweep(sel3.s, sel3.ctx(), S.st)
	S.q[116] = { { tb = id3, st = "sold", w = 117, wn = "P117", uid = 116, hi = 1e6, k = "cafe", c = 3, lv = 1, e = E3, t = clock } }
	S.map[id3] = nil
	clock = E3 + P.TTL
	P.Sweep(sel3.s, sel3.ctx(), S.st)
	check("stale sold tombstone not booked", next(sel3.s.pauc.pay) == nil and #sel3.s.shops == 1)

	-- (4b) the stale winner a claimed (its "sold" tombstone is in, under b's later bid; its untomb failed) and stays away; b
	-- never claims and the record expires. The seller gets the business back, and the stale tombstone must become "back"
	-- first, else a would later finish from it (a business copy, and the seller paid on top)
	local sel6, a6, b6 = player(123, 1e6), player(124, 1e7), player(125, 1e7)
	local q6 = addShop(sel6, "cafe", 1)
	P.List(sel6.s, sel6.ctx(), S.st, q6.id, 1e6)
	local id6 = "123_1"
	local E6 = S.map[id6].e
	P.Bid(a6.s, a6.ctx(), S.st, id6, 1e6)
	P.Bid(b6.s, b6.ctx(), S.st, id6, 2e6)
	local t6 = money(sel6) + money(a6) + money(b6)
	P.Sweep(sel6.s, sel6.ctx(), S.st)
	-- a's server clock ran ahead: a claimed (flag saved) and wrote "sold" at its bid before b's landed
	P.S(a6.s).esc[id6] = { amt = 1e6, k = "cafe", c = 3, lv = 1, e = E6, claim = E6, tb = true }
	S.q[123] = { { tb = id6, st = "sold", w = 124, wn = "P124", uid = 123, hi = 1e6, k = "cafe", c = 3, lv = 1, e = E6, t = E6 } }
	S.map[id6] = nil
	clock = E6 + P.TTL + 86400
	S.st.qupdate = function()
		return false
	end
	P.Sweep(sel6.s, sel6.ctx(), S.st)
	S.st.qupdate = realQ
	check("stale sold: tombstone not replaced, business not back yet", #sel6.s.shops == 0 and sel6.s.pauc.mine[id6] ~= nil and tombOf(S, 123, id6).st == "sold")
	P.Sweep(sel6.s, sel6.ctx(), S.st)
	check("stale sold: replaced by back, business back", #sel6.s.shops == 1 and next(sel6.s.pauc.mine) == nil and tombOf(S, 123, id6).st == "back" and tombOf(S, 123, id6).w == 125)
	P.Sweep(a6.s, a6.ctx(), S.st)
	P.Sweep(b6.s, b6.ctx(), S.st)
	check("stale sold: a gets no copy and is refunded", #a6.s.shops == 0 and P.Held(a6.s) == 0 and a6.s.cash == 1e7, a6.s.cash)
	check("stale sold: b refunded", P.Held(b6.s) == 0 and b6.s.cash == 1e7)
	P.Sweep(sel6.s, sel6.ctx(), S.st, { queue = true })
	check("stale sold: seller gets no payout", next(sel6.s.pauc.pay) == nil and pays(S.q[123]) == 0)
	check("stale sold: no money created", t6 - (money(sel6) + money(a6) + money(b6)) == 0, t6 - (money(sel6) + money(a6) + money(b6)))

	-- (4d) race: the real top bidder's "sold" tombstone lands between the seller's drain (which saw the stale one) and its
	-- conversion to "back". The seller must book the sale, not take the business back (b finishes from its tombstone)
	local sel9, a9, b9 = player(131, 1e6), player(132, 1e7), player(133, 1e7)
	local q9 = addShop(sel9, "cafe", 1)
	P.List(sel9.s, sel9.ctx(), S.st, q9.id, 1e6)
	local id9 = "131_1"
	local E9 = S.map[id9].e
	P.Bid(a9.s, a9.ctx(), S.st, id9, 1e6)
	P.Bid(b9.s, b9.ctx(), S.st, id9, 2e6)
	local t9 = money(sel9) + money(a9) + money(b9)
	P.Sweep(sel9.s, sel9.ctx(), S.st)
	P.S(a9.s).esc[id9] = { amt = 1e6, k = "cafe", c = 3, lv = 1, e = E9, claim = E9, tb = true }
	S.q[131] = { { tb = id9, st = "sold", w = 132, wn = "P132", uid = 131, hi = 1e6, k = "cafe", c = 3, lv = 1, e = E9, t = E9 } }
	S.map[id9] = nil
	clock = E9 + P.TTL + 86400
	local inj9 = false
	S.st.qupdate = function(uid, fn)
		if uid == 131 and not inj9 then
			-- b's claim (made while it still saw the record) replaces the stale tombstone; b's server then stopped
			inj9 = true
			P.S(b9.s).esc[id9].claim, P.S(b9.s).esc[id9].tb = E9 + P.SKEW, true
			S.q[131] = { { tb = id9, st = "sold", w = 133, wn = "P133", uid = 131, hi = 2e6, k = "cafe", c = 3, lv = 1, e = E9, t = E9 + P.SKEW } }
		end
		return realQ(uid, fn)
	end
	P.Sweep(sel9.s, sel9.ctx(), S.st)
	S.st.qupdate = realQ
	check("race drain/convert: injected, business not back", inj9 and #sel9.s.shops == 0 and next(sel9.s.pauc.mine) == nil and tombOf(S, 131, id9).w == 133)
	P.Sweep(b9.s, b9.ctx(), S.st)
	P.Sweep(a9.s, a9.ctx(), S.st)
	P.Sweep(sel9.s, sel9.ctx(), S.st, { queue = true })
	for pid in pairs(sel9.s.pauc.pay) do
		P.Collect(sel9.s, sel9.ctx(), S.st, pid)
	end
	check("race drain/convert: b gets it, a refunded", #b9.s.shops == 1 and P.Held(b9.s) == 0 and #a9.s.shops == 0 and P.Held(a9.s) == 0 and a9.s.cash == 1e7)
	check("race drain/convert: one business", #sel9.s.shops + #a9.s.shops + #b9.s.shops == 1)
	check("race drain/convert: seller paid b's bid once", sel9.s.cash == 1e6 - P.Fee(1e6) + P.Net(2e6), sel9.s.cash)
	check("race drain/convert: no money created", t9 - (money(sel9) + money(a9) + money(b9)) == 2e6 * P.FEE, t9 - (money(sel9) + money(a9) + money(b9)))

	-- (4e) race: the stale winner a reads its "sold" tombstone, then the seller turns it into "back" and takes the business
	-- back, then a would finish from what it read. a must not finish (no copy, the seller unpaid, a refunded)
	local sel10, a10, b10 = player(134, 1e6), player(135, 1e7), player(136, 1e7)
	local q10 = addShop(sel10, "cafe", 1)
	P.List(sel10.s, sel10.ctx(), S.st, q10.id, 1e6)
	local id10 = "134_1"
	local E10 = S.map[id10].e
	P.Bid(a10.s, a10.ctx(), S.st, id10, 1e6)
	P.Bid(b10.s, b10.ctx(), S.st, id10, 2e6)
	local t10 = money(sel10) + money(a10) + money(b10)
	P.Sweep(sel10.s, sel10.ctx(), S.st)
	P.S(a10.s).esc[id10] = { amt = 1e6, k = "cafe", c = 3, lv = 1, e = E10, claim = E10, tb = true }
	S.q[134] = { { tb = id10, st = "sold", w = 135, wn = "P135", uid = 134, hi = 1e6, k = "cafe", c = 3, lv = 1, e = E10, t = E10 } }
	S.map[id10] = nil
	clock = E10 + P.TTL + 86400
	local inj10 = false
	local realG10 = S.st.qget
	S.st.qget = function(uid)
		local r1, r2 = realG10(uid)
		if uid == 134 and not inj10 then
			inj10 = true
			P.Sweep(sel10.s, sel10.ctx(), S.st)
		end
		return r1, r2
	end
	P.Sweep(a10.s, a10.ctx(), S.st)
	S.st.qget = realG10
	check("race read/finish: seller took it back meanwhile", inj10 and #sel10.s.shops == 1 and tombOf(S, 134, id10).st == "back")
	check("race read/finish: a gets no copy and is refunded", #a10.s.shops == 0 and P.Held(a10.s) == 0 and a10.s.cash == 1e7, a10.s.cash)
	P.Sweep(b10.s, b10.ctx(), S.st)
	P.Sweep(sel10.s, sel10.ctx(), S.st, { queue = true })
	check("race read/finish: one business, no payout", #sel10.s.shops + #a10.s.shops + #b10.s.shops == 1 and next(sel10.s.pauc.pay) == nil and pays(S.q[134]) == 0)
	check("race read/finish: no money created", t10 - (money(sel10) + money(a10) + money(b10)) == 0, t10 - (money(sel10) + money(a10) + money(b10)))

	-- (4c) taking back after the grace: a stale "sold" tombstone (bid under the listing's top) doesn't lock the seller out
	local sel7, a7, b7 = player(126, 1e6), player(127, 1e7), player(128, 1e7)
	local q7 = addShop(sel7, "cafe", 1)
	P.List(sel7.s, sel7.ctx(), S.st, q7.id, 1e6)
	local id7 = "126_1"
	local E7 = S.map[id7].e
	P.Bid(a7.s, a7.ctx(), S.st, id7, 1e6)
	P.Bid(b7.s, b7.ctx(), S.st, id7, 2e6)
	S.q[126] = { { tb = id7, st = "sold", w = 127, wn = "P127", uid = 126, hi = 1e6, k = "cafe", c = 3, lv = 1, e = E7, t = E7 } }
	clock = E7 + P.GRACE
	check("take back over a stale sold tombstone", (P.Cancel(sel7.s, sel7.ctx(), S.st, id7)) and #sel7.s.shops == 1 and tombOf(S, 126, id7).st == "back")
	P.Sweep(a7.s, a7.ctx(), S.st)
	P.Sweep(b7.s, b7.ctx(), S.st)
	check("take back over stale: bidders refunded, no copies", a7.s.cash == 1e7 and b7.s.cash == 1e7 and #a7.s.shops + #b7.s.shops == 0)
	-- a "sold" tombstone at the top bid still blocks taking back
	local sel8, b8 = player(129, 1e6), player(130, 1e7)
	local q8 = addShop(sel8, "cafe", 1)
	P.List(sel8.s, sel8.ctx(), S.st, q8.id, 1e6)
	local E8 = S.map["129_1"].e
	P.Bid(b8.s, b8.ctx(), S.st, "129_1", 2e6)
	S.q[129] = { { tb = "129_1", st = "sold", w = 130, wn = "P130", uid = 129, hi = 2e6, k = "cafe", c = 3, lv = 1, e = E8, t = E8 } }
	clock = E8 + P.GRACE
	check("current sold tombstone still blocks take back", not P.Cancel(sel8.s, sel8.ctx(), S.st, "129_1") and #sel8.s.shops == 0 and tombOf(S, 129, "129_1").st == "sold")

	-- (5) tombstones match the listing run: a "back" one from an earlier run doesn't block the relisted business
	local sel4, w4 = player(119, 1e6), player(120, 1e7)
	local v = addShop(sel4, "cafe", 1)
	S.q[119] = { { tb = "119_1", st = "back", t = clock - 86400, e = clock - 3600, w = 9 } }
	P.List(sel4.s, sel4.ctx(), S.st, v.id, 1e6)
	P.Bid(w4.s, w4.ctx(), S.st, "119_1", 1e6)
	clock = S.map["119_1"].e + P.SKEW
	P.Sweep(w4.s, w4.ctx(), S.st)
	check("relist: old back tombstone ignored, winner gets it", #w4.s.shops == 1 and P.Held(w4.s) == 0 and S.map["119_1"] == nil)

	-- (6) "sold" to another winner at a bid at least mine: my escrow comes back (not stuck)
	local sel5, w5 = player(121, 1e6), player(122, 1e7)
	local u = addShop(sel5, "cafe", 1)
	P.List(sel5.s, sel5.ctx(), S.st, u.id, 1e6)
	P.Bid(w5.s, w5.ctx(), S.st, "121_1", 1e6)
	local E5 = S.map["121_1"].e
	S.q[121] = { { tb = "121_1", st = "sold", w = 9, wn = "P9", hi = 1e6, e = E5, t = clock } }
	clock = E5 + P.SKEW
	local log = P.Sweep(w5.s, w5.ctx(), S.st)
	check("sold to another: escrow refunded and logged", P.Held(w5.s) == 0 and w5.s.cash == 1e7 and #log == 1 and log[1]:find("went to P9") ~= nil, log[1])
	P.Sweep(w5.s, w5.ctx(), S.st)
	check("sold to another: refunded once", w5.s.cash == 1e7)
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

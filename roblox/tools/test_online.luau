-- Stub tests for cross-server money transfers in Shared/Online.lua (web xfSend / xfClaim), with an in-memory store standing in
-- for the DataStore inboxes. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_online.luau
local O = require("../src/shared/Online")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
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

-- DataStore stub: values deep-copied in and out. down = every call fails; lose = the write lands but the answer is lost
local function newStore()
	local S = { box = {}, down = false, lose = false, writes = 0 }
	S.st = {
		qget = function(uid)
			if S.down then
				return false, "down"
			end
			return true, deep(S.box[uid])
		end,
		qupdate = function(uid, fn)
			if S.down then
				return false
			end
			local v = fn(deep(S.box[uid]))
			if v ~= nil then
				S.box[uid] = deep(v)
				S.writes += 1
			end
			if S.lose then
				return false
			end
			return true
		end,
	}
	return S
end
local function qlen(S, uid)
	return S.box[uid] and #(S.box[uid].q or {}) or 0
end

local clock, seq = 1e6, 0
local DEV = 999
local function player(uid, cash, dev)
	local p = { uid = uid, s = { cash = cash }, saved = nil, failSave = false, saves = 0 }
	p.saved = deep(p.s)
	p.ctx = function()
		return {
			uid = uid, name = "P" .. uid, dev = dev or false, now = clock,
			id = function()
				seq += 1
				return uid .. "-" .. seq
			end,
			devUid = function(u)
				return u == DEV
			end,
			save = function()
				if p.failSave then
					return false
				end
				p.saves += 1
				p.saved = deep(p.s)
				return true
			end,
		}
	end
	-- server crash: the player comes back with their last saved game
	p.crash = function()
		p.s = deep(p.saved)
	end
	return p
end

-- ---------- 1. transfer success (recipient offline, claims on join) ----------
do
	local S = newStore()
	local a, b = player(1, 1e6), player(2, 100)
	local ok, msg, r = O.Send(a.s, a.ctx(), S.st, 2, "P2", 2500, " thanks <b>! ")
	check("send ok", ok and r == "ok", msg)
	check("sender debited", a.s.cash == 1e6 - 2500, a.s.cash)
	check("sender saved with the debit before delivery", a.saved.cash == 1e6 - 2500 and a.saved.xfo and next(a.saved.xfo) ~= nil)
	check("outbox cleared after delivery", next(a.s.xfo) == nil)
	check("inbox has one entry", qlen(S, 2) == 1)
	local e = S.box[2].q[1]
	check("entry fields", e.f == 1 and e.to == 2 and e.v == 2500 and e.fn == "P1", e and e.v)
	check("note cleaned and kept", e.n == "thanks b!", e.n)
	check("sender history", a.s.xf[1].to == "P2" and a.s.xf[1].v == 2500)
	-- recipient was offline: nothing happens until their server sweeps
	check("recipient not paid yet", b.s.cash == 100)
	local log = O.Sweep(b.s, b.ctx(), S.st)
	check("recipient credited", b.s.cash == 2600, b.s.cash)
	check("recipient saved", b.saved.cash == 2600)
	check("inbox emptied", qlen(S, 2) == 0)
	check("tombstone kept", S.box[2].done[e.id] ~= nil)
	check("receive log", #log == 1 and log[1]:find("Received") ~= nil, log[1])
	check("recipient history", b.s.xf[1].from == "P1" and b.s.xf[1].v == 2500 and b.s.xf[1].note == "thanks b!")
	O.Sweep(b.s, b.ctx(), S.st)
	check("second sweep pays nothing", b.s.cash == 2600)
	check("money conserved", a.s.cash + b.s.cash == 1e6 + 100)
end

-- ---------- 2. caps ----------
do
	local S = newStore()
	local a = player(1, 1e15)
	local function no(amt, want, who)
		local ok, msg = O.Send((who or a).s, (who or a).ctx(), S.st, 2, "P2", amt)
		check("refused " .. tostring(amt), not ok and msg:find(want, 1, true) ~= nil, msg)
	end
	no(0, "Minimum transfer is $1")
	no(0.5, "Minimum transfer is $1")
	no(-5, "Minimum transfer is $1")
	no(5e11 + 1, "Maximum per transfer is $500.00B")
	check("nothing taken", a.s.cash == 1e15 and qlen(S, 2) == 0)
	check("$1 ok", (O.Send(a.s, a.ctx(), S.st, 2, "P2", 1)))
	check("$500B ok", (O.Send(a.s, a.ctx(), S.st, 2, "P2", 5e11)))
	local poor = player(3, 50)
	no(51, "You only have $50 in cash", poor)
	local d = player(DEV, 1e15, true)
	check("dev $100T ok", (O.Send(d.s, d.ctx(), S.st, 2, "P2", 1e14)))
	no(1e14 + 1, "Dev account: max $100.00T per transfer", d)
	check("self refused", select(2, O.Send(a.s, a.ctx(), S.st, 1, "P1", 10)) == "That is you")
	check("bad target refused", select(2, O.Send(a.s, a.ctx(), S.st, nil, "x", 10)) == "Pick who to send to")
	-- recipient side re-checks the cap against the sender (xfClaim): an oversize entry from a normal player is dropped unpaid
	local b = player(2, 0)
	table.insert(S.box[2].q, { id = "forged", f = 5, fn = "X", to = 2, v = 1e13, t = clock })
	table.insert(S.box[2].q, { id = "wrongto", f = 5, fn = "X", to = 7, v = 10, t = clock })
	O.Sweep(b.s, b.ctx(), S.st)
	check("claimed $1 + $500B + dev $100T, forged and misaddressed dropped", b.s.cash == 1 + 5e11 + 1e14, b.s.cash)
	check("inbox emptied incl. dropped", qlen(S, 2) == 0)
end

-- ---------- 3. failed sender save ----------
do
	local S = newStore()
	local a = player(1, 1000)
	a.failSave = true
	local ok, msg = O.Send(a.s, a.ctx(), S.st, 2, "P2", 400)
	check("send fails when save fails", not ok, msg)
	check("cash restored", a.s.cash == 1000, a.s.cash)
	check("outbox empty", next(a.s.xfo) == nil)
	check("inbox untouched", S.box[2] == nil and S.writes == 0)
	check("not busy afterwards", (function()
		a.failSave = false
		return (O.Send(a.s, a.ctx(), S.st, 2, "P2", 400))
	end)())
	check("then sends", a.s.cash == 600 and qlen(S, 2) == 1)
end

-- ---------- 4. duplicate delivery ----------
do
	local S = newStore()
	local a, b = player(1, 1000), player(2, 0)
	O.Send(a.s, a.ctx(), S.st, 2, "P2", 300)
	local e = deep(S.box[2].q[1])
	check("redelivery while queued is a no-op", O.Deliver(S.st, e) == "ok" and qlen(S, 2) == 1)
	O.Sweep(b.s, b.ctx(), S.st)
	check("claimed once", b.s.cash == 300)
	check("redelivery after claim refused by tombstone", O.Deliver(S.st, e) == "ok" and qlen(S, 2) == 0)
	O.Sweep(b.s, b.ctx(), S.st)
	check("still once", b.s.cash == 300)
	-- write lands but the answer is lost: the entry stays in the outbox, a retry doesn't add it twice
	S.lose = true
	local ok, _, r = O.Send(a.s, a.ctx(), S.st, 2, "P2", 200)
	S.lose = false
	check("lost answer -> queued", ok and r == "err" and next(a.s.xfo) ~= nil)
	check("entry landed once", qlen(S, 2) == 1)
	O.Flush(a.s, a.ctx(), S.st)
	check("retry doesn't duplicate", qlen(S, 2) == 1 and next(a.s.xfo) == nil)
	-- recipient's save fails: credited in memory, entry stays in the inbox, a later sweep doesn't pay it again
	b.failSave = true
	O.Sweep(b.s, b.ctx(), S.st)
	check("credited in memory", b.s.cash == 500)
	check("entry kept while unsaved", qlen(S, 2) == 1)
	b.failSave = false
	O.Sweep(b.s, b.ctx(), S.st)
	check("no second credit", b.s.cash == 500, b.s.cash)
	check("cleared after save", qlen(S, 2) == 0)
	-- recipient's save fails, then their server crashes: the entry is paid again exactly once from the saved game
	O.Send(a.s, a.ctx(), S.st, 2, "P2", 50)
	b.failSave = true
	O.Sweep(b.s, b.ctx(), S.st)
	check("credited (unsaved)", b.s.cash == 550)
	b.crash()
	b.failSave = false
	check("crash lost the unsaved credit", b.s.cash == 500)
	O.Sweep(b.s, b.ctx(), S.st)
	O.Sweep(b.s, b.ctx(), S.st)
	check("paid once after crash", b.s.cash == 550, b.s.cash)
	check("money conserved", a.s.cash + b.s.cash == 1000)
	-- claimed ids stay remembered while the inbox holds them, and are forgotten after KEEP once it doesn't
	local n = 0
	for _ in pairs(b.s.xfd) do
		n += 1
	end
	check("ids remembered", n == 3, n)
	clock += O.KEEP + 1
	O.Sweep(b.s, b.ctx(), S.st)
	check("old ids forgotten when gone from inbox", next(b.s.xfd) == nil)
	check("tombstones still refuse a very late replay", O.Deliver(S.st, e) == "ok" and qlen(S, 2) == 0)
end

-- ---------- 5. offline recipient / full inbox ----------
do
	local S = newStore()
	local a = player(1, 1e6)
	for i = 1, 3 do
		O.Send(a.s, a.ctx(), S.st, 2, "P2", 100)
	end
	check("three waiting for offline recipient", qlen(S, 2) == 3)
	clock += 30 * 86400 -- away a month
	local b = player(2, 0)
	O.Sweep(b.s, b.ctx(), S.st)
	check("all paid on return", b.s.cash == 300 and qlen(S, 2) == 0)
	-- full inbox: refused and refunded
	local c = player(3, 1e9)
	for i = 1, O.QMAX do
		table.insert((function()
			S.box[4] = S.box[4] or { q = {}, done = {} }
			return S.box[4].q
		end)(), { id = "z" .. i, f = 9, fn = "Z", to = 4, v = 1, t = clock })
	end
	local ok, msg = O.Send(c.s, c.ctx(), S.st, 4, "P4", 1000)
	check("full inbox refused", not ok and msg:find("too many") ~= nil, msg)
	check("full inbox refunded", c.s.cash == 1e9 and next(c.s.xfo) == nil)
	check("refund saved", c.saved.cash == 1e9)
end

-- ---------- 6. crash between debit and delivery ----------
do
	local S = newStore()
	local a, b = player(1, 1000), player(2, 0)
	S.down = true
	-- save works, inbox write fails: the debit and the outbox entry are in the saved game
	local ok, msg, r = O.Send(a.s, a.ctx(), S.st, 2, "P2", 700)
	check("queued", ok and r == "err", msg)
	check("saved with outbox", a.saved.cash == 300 and next(a.saved.xfo) ~= nil)
	a.crash()
	check("after crash: still debited, still owed", a.s.cash == 300 and next(a.s.xfo) ~= nil)
	O.Flush(a.s, a.ctx(), S.st)
	check("flush while store is down keeps it", next(a.s.xfo) ~= nil)
	S.down = false
	local log = O.Flush(a.s, a.ctx(), S.st)
	check("delivered on retry", qlen(S, 2) == 1 and next(a.s.xfo) == nil and #log == 1, log[1])
	check("flush saved", a.saved.xfo and next(a.saved.xfo) == nil)
	-- crash after delivery but before that save: outbox comes back, retry is a no-op
	a.s.xfo = { [S.box[2].q[1].id] = deep(S.box[2].q[1]) }
	O.Flush(a.s, a.ctx(), S.st)
	check("no duplicate after replayed outbox", qlen(S, 2) == 1)
	local eid = S.box[2].q[1].id
	O.Sweep(b.s, b.ctx(), S.st)
	a.s.xfo = { [eid] = { id = eid, f = 1, fn = "P1", to = 2, tn = "P2", v = 700, t = clock } }
	O.Flush(a.s, a.ctx(), S.st)
	O.Sweep(b.s, b.ctx(), S.st)
	check("replay after claim not paid again", b.s.cash == 700 and qlen(S, 2) == 0, b.s.cash)
	check("money conserved", a.s.cash + b.s.cash == 1000)
	-- crash right after the debit, before the save: nothing was saved, nothing was sent
	local c = player(3, 500)
	c.s.cash -= 200 -- (Send in flight) ...
	c.crash()
	check("crash before save loses nothing", c.s.cash == 500)
end

-- ---------- 7. old saves / direct fallback ----------
do
	local old = { cash = 10, xf = { { to = "Bob", v = 5, t = 1 } } }
	O.S(old)
	check("old save keeps history, gains outbox and ids", #old.xf == 1 and type(old.xfo) == "table" and type(old.xfd) == "table")
	local s, t = { cash = 100 }, { cash = 0 }
	local ok = O.Act(s, { dev = false, now = clock, player = { UserId = 1, Name = "A" }, peer = function()
		return t, "B"
	end }, "send", 2, 40)
	check("direct path needs the server's direct flag", not ok and s.cash == 100)
	ok = O.Act(s, { direct = true, dev = false, now = clock, player = { UserId = 1, Name = "A" }, peer = function()
		return t, "B"
	end }, "send", 2, 40)
	check("direct same-server fallback", ok and s.cash == 60 and t.cash == 40)
end

-- ---------- 8. NaN / inf amounts (Send, Check, Act, Sweep claim) ----------
do
	local nan = 0 / 0
	local S = newStore()
	local a = player(1, 1e9)
	local d = player(DEV, 1e15, true)
	local function no(who, amt, want, label)
		local ok, msg = O.Send(who.s, who.ctx(), S.st, 2, "P2", amt)
		check("send refused " .. label, not ok and type(msg) == "string" and msg:find(want, 1, true) ~= nil, msg)
	end
	no(a, nan, "Minimum transfer is $1", "NaN")
	no(a, "nan", "Minimum transfer is $1", '"nan"')
	no(a, math.huge, "Maximum per transfer is $500.00B", "inf")
	no(a, "inf", "Maximum per transfer is $500.00B", '"inf"')
	no(a, -math.huge, "Minimum transfer is $1", "-inf")
	no(d, math.huge, "Dev account: max $100.00T per transfer", "dev inf")
	no(d, nan, "Minimum transfer is $1", "dev NaN")
	check("NaN/inf: cash untouched", a.s.cash == 1e9 and d.s.cash == 1e15 and a.s.cash == a.s.cash)
	check("NaN/inf: nothing sent", qlen(S, 2) == 0 and next(a.s.xfo) == nil and a.saves == 0)
	for _, v in ipairs({ nan, math.huge, -math.huge }) do
		check("Check refuses " .. tostring(v), O.Check({ cash = 1e30 }, false, v) ~= nil)
		check("Check refuses (dev) " .. tostring(v), O.Check({ cash = 1e30 }, true, v) ~= nil)
	end
	check("Check refuses non-number", O.Check({ cash = 10 }, false, "5") ~= nil)
	check("Check still allows $5", O.Check({ cash = 10 }, false, 5) == nil)
	-- direct same-server path
	for _, v in ipairs({ nan, "nan", math.huge, -math.huge, "inf" }) do
		local s, t = { cash = 100 }, { cash = 0 }
		local ok = O.Act(s, { direct = true, dev = false, now = clock, player = { UserId = 1, Name = "A" }, peer = function()
			return t, "B"
		end }, "send", 2, v)
		check("Act refuses " .. tostring(v), not ok and s.cash == 100 and t.cash == 0, s.cash)
	end
	-- forged inbox entries with NaN / inf / "nan" values are dropped unpaid
	local b = player(2, 50)
	S.box[2] = { q = {}, done = {} }
	for i, v in ipairs({ nan, "nan", math.huge, -math.huge, "inf" }) do
		table.insert(S.box[2].q, { id = "bad" .. i, f = DEV, fn = "X", to = 2, v = v, t = clock })
	end
	table.insert(S.box[2].q, { id = "good", f = 5, fn = "Y", to = 2, v = 10, t = clock })
	O.Sweep(b.s, b.ctx(), S.st)
	check("Sweep pays only the good entry", b.s.cash == 60, b.s.cash)
	check("Sweep clears the bad entries too", qlen(S, 2) == 0)
end

-- ---------- 9. join window (ctx.syncing) ----------
do
	local S = newStore()
	local a, b = player(1, 1000), player(2, 0)
	local c = a.ctx()
	c.syncing = true
	local ok, msg = O.Send(a.s, c, S.st, 2, "P2", 100)
	check("send refused while syncing", not ok and msg == O.SYNC and a.s.cash == 1000 and a.saves == 0, msg)
	check("syncing message", O.SYNC:find("syncing", 1, true) ~= nil)
	check("send works after the window", (O.Send(a.s, a.ctx(), S.st, 2, "P2", 100)))
	local cb = b.ctx()
	cb.syncing = true
	O.Sweep(b.s, cb, S.st)
	check("no sweep while syncing", b.s.cash == 0 and qlen(S, 2) == 1)
	O.Sweep(b.s, b.ctx(), S.st)
	check("swept after the window", b.s.cash == 100 and qlen(S, 2) == 0)
end

-- ---------- 10. flags reset after an error ----------
do
	local S = newStore()
	local a = player(1, 1000)
	local boom = deep(S.st)
	boom.qget = function()
		error("qget exploded")
	end
	boom.qupdate = function()
		error("qupdate exploded")
	end
	check("Sweep error passed on", not pcall(O.Sweep, a.s, a.ctx(), boom))
	check("sweeping flag reset", O.sweeping[1] == nil)
	a.s.xfo = { x1 = { id = "x1", f = 1, fn = "P1", to = 2, tn = "P2", v = 5, t = clock } }
	O.Flush(a.s, a.ctx(), S.st) -- delivers x1
	a.s.xfo = { x2 = { id = "x2", f = 1, fn = "P1", to = 2, tn = "P2", v = 5, t = clock } }
	local c = a.ctx()
	c.save = function()
		error("save exploded")
	end
	-- Flush delivers x2 then its save throws
	check("Flush error passed on", not pcall(O.Flush, a.s, c, S.st))
	check("flushing flag reset", O.flushing[1] == nil)
	-- Send: a throwing save is undone like a failed one; a throwing store leaves the entry queued
	local ok, msg = O.Send(a.s, c, S.st, 2, "P2", 100)
	check("Send with throwing save refused and undone", not ok and a.s.cash == 1000 and O.busy[1] == nil, msg)
	local ok2, _, r = O.Send(a.s, a.ctx(), boom, 2, "P2", 100)
	check("Send with throwing store queues", ok2 and r == "err" and a.s.cash == 900 and O.busy[1] == nil)
	-- an error anywhere inside the send still clears busy
	local c3 = a.ctx()
	c3.id = function()
		error("id exploded")
	end
	check("Send error passed on", not pcall(O.Send, a.s, c3, S.st, 2, "P2", 1))
	check("busy flag reset", O.busy[1] == nil)
	check("can send again", (O.Send(a.s, a.ctx(), S.st, 2, "P2", 1)))
end

-- ---------- 11. Flush refund of a full inbox updates the original history row ----------
do
	local S = newStore()
	local a = player(1, 1000)
	S.down = true
	local ok, _, r = O.Send(a.s, a.ctx(), S.st, 4, "P4", 300)
	S.down = false
	check("queued while store down", ok and r == "err" and a.s.xf[1].q == true and a.s.cash == 700)
	S.box[4] = { q = {}, done = {} }
	for i = 1, O.QMAX do
		table.insert(S.box[4].q, { id = "z" .. i, f = 9, fn = "Z", to = 4, v = 1, t = clock })
	end
	local log = O.Flush(a.s, a.ctx(), S.st)
	check("refunded", a.s.cash == 1000 and next(a.s.xfo) == nil and #log == 1, log[1])
	check("one history row, marked failed and not queued", #a.s.xf == 1 and a.s.xf[1].fail == true and a.s.xf[1].q == nil, #a.s.xf)
	check("refund saved", a.saved.cash == 1000 and a.saved.xf[1].fail == true)
end

-- ---------- 12. dev grant (web gcSend / gcTick): free cash through the inbox, dev only, one-shot ----------
do
	local S = newStore()
	local d, b, c = player(DEV, 50, true), player(2, 100), player(3, 100)
	local ok, msg = O.Grant(c.s, c.ctx(), S.st, 2, "P2", 1000)
	check("grant refused for non-dev", not ok and qlen(S, 2) == 0, msg)
	check("grant to self refused", not (O.Grant(d.s, d.ctx(), S.st, DEV, "Me", 1000)))
	check("grant 0 refused", not (O.Grant(d.s, d.ctx(), S.st, 2, "P2", 0)))
	check("grant NaN refused", not (O.Grant(d.s, d.ctx(), S.st, 2, "P2", 0 / 0)))
	check("grant over GCAP refused", not (O.Grant(d.s, d.ctx(), S.st, 2, "P2", O.GCAP * 2)))
	check("bad uid refused", not (O.Grant(d.s, d.ctx(), S.st, -5, "X", 10)) and not (O.Grant(d.s, d.ctx(), S.st, 2.5, "X", 10)))
	local sc = d.ctx()
	sc.syncing = true
	check("grant refused in join window", not (O.Grant(d.s, sc, S.st, 2, "P2", 10)))
	local r
	ok, msg, r = O.Grant(d.s, d.ctx(), S.st, 2, "P2", 1e13)
	check("grant ok", ok and r == "ok", msg)
	check("dev cash untouched", d.s.cash == 50 and d.saved.cash == 50, d.s.cash)
	check("dev outbox empty", next(d.s.xfo) == nil)
	check("entry marked as grant from dev", qlen(S, 2) == 1 and S.box[2].q[1].g == 1 and S.box[2].q[1].f == DEV)
	local log = O.Sweep(b.s, b.ctx(), S.st)
	check("grant above CAP paid (dev sender, DEVCAP)", b.s.cash == 100 + 1e13 and b.saved.cash == 100 + 1e13, b.s.cash)
	check("grant log line", log[1] and log[1]:find("developer granted") ~= nil, log[1])
	O.Sweep(b.s, b.ctx(), S.st)
	check("grant paid once", b.s.cash == 100 + 1e13 and qlen(S, 2) == 0)
	-- a forged grant (g = 1 from a non-dev sender) is capped at O.CAP like any transfer
	S.box[3] = { q = { { id = "fake", f = 2, fn = "P2", to = 3, v = O.CAP + 1, t = clock, g = 1 } }, done = {} }
	O.Sweep(c.s, c.ctx(), S.st)
	check("forged grant from non-dev not paid", c.s.cash == 100, c.s.cash)
	-- store down: kept in the dev's outbox and delivered by Flush, still nothing refunded or taken
	S.down = true
	ok, msg, r = O.Grant(d.s, d.ctx(), S.st, 2, "P2", 500)
	check("grant queued while store down", ok and r == "err" and next(d.s.xfo) ~= nil and d.saved.xfo and next(d.saved.xfo) ~= nil, msg)
	S.down = false
	log = O.Flush(d.s, d.ctx(), S.st)
	check("queued grant delivered by Flush", next(d.s.xfo) == nil and qlen(S, 2) == 1 and d.s.cash == 50 and #log == 1, log[1])
	O.Flush(d.s, d.ctx(), S.st)
	check("Flush delivers it once", qlen(S, 2) == 1)
	O.Sweep(b.s, b.ctx(), S.st)
	check("queued grant paid", b.s.cash == 100 + 1e13 + 500)
	-- full inbox: no refund to the dev
	S.down = true
	O.Grant(d.s, d.ctx(), S.st, 4, "P4", 700)
	S.down = false
	S.box[4] = { q = {}, done = {} }
	for i = 1, O.QMAX do
		table.insert(S.box[4].q, { id = "y" .. i, f = 9, fn = "Z", to = 4, v = 1, t = clock })
	end
	O.Flush(d.s, d.ctx(), S.st)
	check("full inbox: grant dropped, dev not refunded", d.s.cash == 50 and next(d.s.xfo) == nil, d.s.cash)
	-- dev save fails: nothing written
	d.failSave = true
	ok = O.Grant(d.s, d.ctx(), S.st, 2, "P2", 10)
	check("grant stops when the dev save fails", not ok and next(d.s.xfo) == nil and qlen(S, 2) == 0)
	d.failSave = false
	check("busy flag reset after grant", O.busy[DEV] == nil)
end

-- ---------- 12b. web gcSend(1) Set cash and grants above DEVCAP (web: any finite amount) ----------
do
	local S = newStore()
	local d, b, c = player(DEV, 50, true), player(2, 100), player(3, 100)
	check("set cash refused for non-dev", not (O.Grant(c.s, c.ctx(), S.st, 2, "P2", { set = 5 })))
	check("set cash negative refused", not (O.Grant(d.s, d.ctx(), S.st, 2, "P2", { set = -1 })))
	local ok, msg = O.Grant(d.s, d.ctx(), S.st, 2, "P2", { set = 0 })
	check("set cash 0 sent", ok and S.box[2].q[1].sc == 1, msg)
	O.Sweep(b.s, b.ctx(), S.st)
	check("set cash applied", b.s.cash == 0 and b.saved.cash == 0, b.s.cash)
	O.Sweep(b.s, b.ctx(), S.st)
	check("set cash once", b.s.cash == 0)
	ok = O.Grant(d.s, d.ctx(), S.st, 2, "P2", 8e18)
	O.Sweep(b.s, b.ctx(), S.st)
	check("grant 8e18 paid", ok and b.s.cash == 8e18, b.s.cash)
	S.box[3] = { q = { { id = "fk", f = 2, fn = "P2", to = 3, v = 1, t = clock, g = 1, sc = 1 } }, done = {} }
	O.Sweep(c.s, c.ctx(), S.st)
	check("forged set cash from non-dev ignored", c.s.cash == 100, c.s.cash)
	check("dev cash untouched", d.s.cash == 50)
end

-- ---------- 13. nits: uid >= 2^53 refused, corrupted outbox entry doesn't stall Flush, history match needs h.to, grant history ----------
do
	local S = newStore()
	local a, d = player(1, 1e6), player(DEV, 50, true)
	check("send to inf refused", not (O.Send(a.s, a.ctx(), S.st, math.huge, "X", 10)) and a.s.cash == 1e6)
	check("send to 1e300 refused", not (O.Send(a.s, a.ctx(), S.st, 1e300, "X", 10)) and a.s.cash == 1e6)
	check("send to 2^53 refused", not (O.Send(a.s, a.ctx(), S.st, 2 ^ 53, "X", 10)))
	check("grant to 2^53 refused", not (O.Grant(d.s, d.ctx(), S.st, 2 ^ 53, "X", 10)) and next(d.s.xfo) == nil)
	-- corrupted outbox entry: v is not a number; Flush must not error, and pays/refunds nothing for it
	O.S(a.s)
	a.s.xfo["bad"] = { id = "bad", f = 1, to = 5, tn = "P5", v = "junk", t = clock }
	local okF, log = pcall(O.Flush, a.s, a.ctx(), S.st)
	check("Flush survives a corrupted v", okF and next(a.s.xfo) == nil, log)
	check("Flush log line for corrupted v", okF and log[1] and log[1]:find("delivered") ~= nil, okF and log[1])
	S.box[5] = nil
	-- full inbox refund with a corrupted v: nothing refunded, no error
	S.box[6] = { q = {}, done = {} }
	for i = 1, O.QMAX do
		table.insert(S.box[6].q, { id = "z" .. i, f = 9, fn = "Z", to = 6, v = 1, t = clock })
	end
	a.s.xfo["bad2"] = { id = "bad2", f = 1, to = 6, tn = "P6", v = {}, t = clock }
	local c0 = a.s.cash
	okF = pcall(O.Flush, a.s, a.ctx(), S.st)
	check("full + corrupted v: no error, no refund", okF and a.s.cash == c0 and next(a.s.xfo) == nil, a.s.cash)
	-- history match requires h.to: a received row with the same uid/amount/time is not touched
	a.s.xf = { { from = "P7", u = 7, v = 300, t = clock, q = true }, { to = "P7", u = 7, v = 300, t = clock, q = true } }
	a.s.xfo["s7"] = { id = "s7", f = 1, to = 7, tn = "P7", v = 300, t = clock }
	O.Flush(a.s, a.ctx(), S.st)
	check("received row left alone on delivery", a.s.xf[1].q == true, a.s.xf[1].q)
	check("sent row cleared on delivery", a.s.xf[2].q == nil)
	-- grant history: dev gets a "granted" row (g = 1); queued grant row cleared by Flush; dev cash untouched
	local ok2, msg, r = O.Grant(d.s, d.ctx(), S.st, 8, "P8", 1234)
	check("grant history row", ok2 and r == "ok" and d.s.xf[1].g == 1 and d.s.xf[1].to == "P8" and d.s.xf[1].v == 1234 and not d.s.xf[1].q, msg)
	check("grant history row saved", d.saved.xf and d.saved.xf[1] and d.saved.xf[1].g == 1)
	S.down = true
	ok2, msg, r = O.Grant(d.s, d.ctx(), S.st, 8, "P8", 99)
	check("queued grant row marked on its way", ok2 and r == "err" and d.s.xf[1].q == true and d.s.xf[1].g == 1)
	S.down = false
	O.Flush(d.s, d.ctx(), S.st)
	check("queued grant row cleared by Flush", d.s.xf[1].q == nil and not d.s.xf[1].fail and d.s.cash == 50)
end

-- ---------- 14. dev ids unresolved: over-CAP entries kept, paid once the dev id is known; no money created ----------
do
	local S = newStore()
	local b = player(2, 100)
	local known, pending = false, true
	local function ctxB()
		local c = b.ctx()
		c.devUid = function(u)
			return known and u == DEV
		end
		c.devPending = function()
			return pending
		end
		return c
	end
	S.box[2] = { q = {
		{ id = "g1", f = DEV, fn = "The developer", to = 2, v = 1e13, t = clock, g = 1 },
		{ id = "s1", f = DEV, fn = "Dev", to = 2, v = 6e11, t = clock },
		{ id = "n1", f = 3, fn = "P3", to = 2, v = 500, t = clock },
	}, done = {} }
	local log = O.Sweep(b.s, ctxB(), S.st)
	check("pending: under-CAP entry paid", b.s.cash == 600 and #log == 1, b.s.cash)
	check("pending: over-CAP entries kept in inbox", qlen(S, 2) == 2 and not b.s.xfd.g1 and not b.s.xfd.s1 and not S.box[2].done.g1)
	O.Sweep(b.s, ctxB(), S.st)
	check("pending: second sweep pays nothing more", b.s.cash == 600 and qlen(S, 2) == 2)
	-- crash replay while pending: still nothing extra
	b.crash()
	O.Sweep(b.s, ctxB(), S.st)
	check("pending: crash replay pays nothing twice", b.s.cash == 600, b.s.cash)
	-- ids resolved: dev entries are paid once
	pending, known = false, true
	O.Sweep(b.s, ctxB(), S.st)
	check("resolved: dev entries paid", b.s.cash == 600 + 1e13 + 6e11 and qlen(S, 2) == 0, b.s.cash)
	O.Sweep(b.s, ctxB(), S.st)
	check("resolved: paid once", b.s.cash == 600 + 1e13 + 6e11)
	-- a forged over-CAP entry from a non-dev: kept while pending, dropped unpaid once resolved
	S.box[2] = { q = { { id = "f1", f = 3, fn = "P3", to = 2, v = 1e12, t = clock } }, done = {} }
	pending = true
	local c1 = b.s.cash
	O.Sweep(b.s, ctxB(), S.st)
	check("forged over-CAP kept while pending, unpaid", b.s.cash == c1 and qlen(S, 2) == 1)
	pending = false
	O.Sweep(b.s, ctxB(), S.st)
	check("forged over-CAP dropped unpaid once resolved", b.s.cash == c1 and qlen(S, 2) == 0 and b.s.xfd.f1 ~= nil)
	-- over DEVCAP is never kept, even while pending
	S.box[2] = { q = { { id = "h1", f = DEV, fn = "Dev", to = 2, v = O.DEVCAP * 2, t = clock } }, done = {} }
	pending = true
	O.Sweep(b.s, ctxB(), S.st)
	check("over DEVCAP dropped even while pending", b.s.cash == c1 and qlen(S, 2) == 0)
end

-- dev ids: the place owner counts only with Config.PlaceOwnerIsDev (off by default); DevUserIds always
do
	check("devids: owner not a dev by default", #O.DevIds({ DevUserIds = {} }, true, 555) == 0)
	check("devids: owner not a dev with the flag off", #O.DevIds({ DevUserIds = {}, PlaceOwnerIsDev = false }, true, 555) == 0)
	local on = O.DevIds({ DevUserIds = { 7 }, PlaceOwnerIsDev = true }, true, 555)
	check("devids: owner added with the flag on", #on == 2 and on[1] == 7 and on[2] == 555)
	check("devids: group-owned place adds no owner", #O.DevIds({ DevUserIds = { 7 }, PlaceOwnerIsDev = true }, false, 555) == 1)
	check("devids: no duplicate owner", #O.DevIds({ DevUserIds = { 555 }, PlaceOwnerIsDev = true }, true, 555) == 1)
	check("devids: config ids kept", O.DevIds({ DevUserIds = { 7, 8 } }, true, 0)[2] == 8)
end

print(("test_online: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failed")
end

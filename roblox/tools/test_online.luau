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

print(("test_online: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("failed")
end

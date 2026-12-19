-- Stub tests for the wave 7 part 2 shared world (Shared/Commons.lua): directory, adPeer/adUse, launch countdown, deals (escrow,
-- accept/decline/expiry, exactly-once credit, alliances), war board, shared terraforming, rivals board, research permit routing.
-- Commons.lua reads `script.Parent` at load, so its source is passed in and loaded with loadstring + setfenv over stub modules.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_commons.luau -a "$(cat roblox/src/shared/Commons.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Commons.lua source")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c)
	if c then pass += 1 else fail += 1; print("FAIL " .. n) end
end
local SCALE = { France = 1, Spain = 1, Italy = 1, Germany = 1 }
local applied = {}
local mods = {
	GameData = Data,
	War = { SCALE = SCALE },
	WarFund = {
		Pair = function(a, b) return a < b and (a .. "|" .. b) or (b .. "|" .. a) end,
		AtWar = function() return false end,
		Apply = function(s, o) table.insert(applied, o) return true end,
	},
	Army = { AD = { max = 3, s = { pat = { p = 0.35, k = { msl = true } } } }, W = { msl = { n = "Missile", i = "🚀" } }, Str = function() return 100 end },
	Mars = { S = function(s) s.mb = s.mb or { b = {} } return s.mb end, TF = { goal = 5e14 } },
	Gov = { AiOdds = function() return 0 end, CD = 6 * 3600 },
	Diplomacy = { S = function(s) return s.dip or { gdp = {} } end },
	Retail = { RIVALS = { { n = "Acme" }, { n = "Bolt" } }, RIVAL_MAXC = 40, Rivals = function(s) return s.rivals end },
}
local env = setmetatable({
	script = { Parent = { WaitForChild = function(_, n) return n end } },
	warn = function(...) print("WARN", ...) end,
	require = function(n) return assert(mods[n], n) end,
}, { __index = _G })
local f = assert(loadstring(src))
setfenv(f, env)
local CM = f()
local now = 1e9
local France = Data.Cities[1].country
SCALE[France] = 1
-- city in France for tests
local ciF = 1

-- directory
local s = { cash = 1e15, pol = { r = 3, c = "Spain", mil = { ad = { [tostring(ciF)] = { pat = 2 } }, adc = 4 } } }
local e = CM.DirEntry(s, 10, "Ann", now)
check("dir entry", e and e.c == "Spain" and e.ad[tostring(ciF)] == 2 and e.adc == 4)
do -- wave 15: the parked Scythe (pk/pt) is published only for the dev
	local z = { pol = s.pol, scy = { on = true, pk = "France", till = now + 100 } }
	check("pk not published for non-dev", CM.DirEntry(z, 10, "Ann", now).pk == nil)
	local d = CM.DirEntry(z, 10, "Ann", now, true)
	check("pk published for dev", d.pk == "France" and d.pt == now + 100 and d.sy == now + 100)
	check("sy not published for non-dev", CM.DirEntry(z, 10, "Ann", now).sy == nil)
end
check("no gov no entry", CM.DirEntry({ pol = { r = -1 } }, 1, "x", now) == nil)
check("dir valid", CM.DirValid(e, now) and not CM.DirValid(e, now + 4 * 86400))
local dir = { [10] = e, [11] = { u = 11, n = "Bo", c = "Spain", r = 1, t = now } }
check("gov of highest", CM.GovOf(dir, "Spain", 99).u == 10 and CM.GovOf(dir, "Spain", 10).u == 11 and CM.GovOf(dir, "Italy", 1) == nil)
-- adPeer
check("peer hits", CM.Peer(dir, "msl", ciF, 99, false, 0.1) == e)
check("peer misses", CM.Peer(dir, "msl", ciF, 99, false, 0.9) == nil)
check("dev never stopped", CM.Peer(dir, "msl", ciF, 99, true, 0) == nil)
check("own batteries not peer", CM.Peer(dir, "msl", ciF, 10, false, 0) == nil)
check("weapon not covered", CM.Peer(dir, "nuke", ciF, 99, false, 0) == nil)
e.adc = 0
check("no charges", CM.Peer(dir, "msl", ciF, 99, false, 0) == nil)
e.adc = 4
-- adUse
local used = CM.AdUse(s, { { id = "a", pd = 10, i = 1, t = now }, { id = "b", pd = 11, i = 1 }, { id = "a", pd = 10, i = 1 } }, 10)
check("adUse once", used == 1 and s.pol.mil.adc == 3)
check("adUse dedupe", CM.AdUse(s, { { id = "a", pd = 10, i = 1 } }, 10) == 0)
-- PAG
dir[10].al = { "Italy" }
check("pag", CM.Pag(dir)["Italy|Spain"] == true)
-- launch countdown
local a = { cash = 0, pol = { r = 3, c = "Italy" } }
CM.dir = { [5] = { u = 5, n = "Lea", c = France, r = 3, t = now } }
CM.uidOf = function() return 7 end
local wait = CM.PreFire(a, "msl", ciF, false, now, 1, false)
check("countdown on player gov", type(wait) == "string" and #a.launch == 1 and a.launch[1].at == now + 30)
check("dup launch refused", CM.PreFire(a, "msl", ciF, false, now, 1, false):find("already") ~= nil)
check("dev skips countdown", CM.PreFire(a, "msl", ciF, true, now, 1, false) == nil)
check("go skips", CM.PreFire(a, "msl", ciF, false, now, 1, true) == nil)
check("not due", #CM.LnDue(a, now + 10) == 0)
check("due", #CM.LnDue(a, now + 31) == 1 and #a.launch == 0)
-- deals: Mars licence, accept path
local ids = 0
local function ctx(uid) return { uid = uid, name = "U" .. uid, now = now, id = function() ids += 1 return "id" .. ids end } end
local A = { cash = 2e12 }
local rec = CM.Make(A, ctx(1), "ml", 2, "Gov", 1e12, "Spain")
check("escrow held", rec and A.cash == 1e12 and A.dout[rec.id] == rec)
check("dup refused", CM.Make(A, ctx(1), "ml", 2, "Gov", 1e12, "Spain") == nil)
check("no cash", CM.Make({ cash = 1 }, ctx(1), "ml", 2, "Gov", 1e12, "Spain") == nil)
check("self refused", CM.Make({ cash = 1e13 }, ctx(1), "ml", 1, "Gov", 1, "Spain") == nil)
local box
local nb, snap, out = CM.SPass(box, rec, now)
box = nb
check("sent", out == "sent" and #box.q == 1 and box.q[1].st == "p")
CM.SApply(A, rec, out, snap, now, {})
check("w set", rec.w == 1)
nb, snap, out = CM.SPass(box, rec, now + 10)
check("wait", out == "wait" and nb == nil)
-- receiver decides
local B = { cash = 0, pol = { r = 3, c = "Spain" } }
local nb2, sn, why = CM.Decide(box, rec.id, 99, true, now, "Spain", "B")
check("wrong receiver", why ~= nil)
nb2, sn, why = CM.Decide(box, rec.id, 2, true, now, "Italy", "B")
check("must govern", why ~= nil)
nb2, sn, why = CM.Decide(box, rec.id, 2, true, now + 100, "Spain", "B")
box = nb2
check("accepted", why == nil and box.q[1].st == "y")
check("credit once", CM.Credit(B, sn, now, {}) and B.cash == 1e12 and not CM.Credit(B, sn, now, {}) and B.cash == 1e12)
-- receiver pass marks gp only when saved
local r1 = CM.RPass(box, 2, B, {}, now)
check("no gp unsaved", r1 == nil and not box.q[1].gp)
r1 = CM.RPass(box, 2, B, { [rec.id] = true }, now)
box = r1
check("gp after save", box.q[1].gp == 1)
-- sender sees y
nb, snap, out = CM.SPass(box, rec, now + 200)
check("sender y", out == "y")
local log = {}
CM.SApply(A, rec, out, snap, now, log)
check("licence ok", A.mb.lic.st == "ok" and A.mb.crew ~= nil and rec.done)
nb, snap, out = CM.SPass(box, rec, now + 300)
check("drop when gp", out == "drop" and #nb.q == 0)
CM.SApply(A, rec, out, snap, now, log)
check("dout cleared", A.dout[rec.id] == nil)
-- decline path refunds once
A = { cash = 2e12 }
rec = CM.Make(A, ctx(1), "wo", 2, "Gov", 5e11, "Spain", { vs = "Italy" })
box = CM.SPass(nil, rec, now)
box = CM.Decide(box, rec.id, 2, false, now, "Spain", "B")
nb, snap, out = CM.SPass(box, rec, now)
check("declined", out == "n")
CM.SApply(A, rec, out, snap, now, {})
check("refunded", A.cash == 2e12 and rec.done)
check("no credit on n", not CM.Credit({ cash = 0 }, snap, now, {}))
-- expiry: p -> x then refund; receiver can no longer accept
A = { cash = 2e12 }
rec = CM.Make(A, ctx(1), "ml", 2, "Gov", 1e12, "Spain")
box = CM.SPass(nil, rec, now)
local _, _, w2 = CM.Decide(box, rec.id, 2, true, now + 3 * 86400 - 1800, "Spain", "B")
check("too old to accept", w2 ~= nil)
nb, snap, out = CM.SPass(box, rec, now + 3 * 86400 + 1)
check("expired", out == "n" and nb.q[1].st == "x")
CM.SApply(A, rec, out, snap, now, {})
check("expiry refund", A.cash == 2e12)
_, _, w2 = CM.Decide(nb, rec.id, 2, true, now + 3 * 86400 + 2, "Spain", "B")
check("no accept after expiry", w2 ~= nil)
-- full inbox refunds (never inserted)
A = { cash = 2e12 }
rec = CM.Make(A, ctx(1), "ml", 3, "Gov", 1e12, "Spain")
local fullBox = { q = {} }
for i = 1, CM.DL.qmax do table.insert(fullBox.q, { id = "z" .. i, st = "p", to = 3, at = now }) end
nb, snap, out = CM.SPass(fullBox, rec, now)
check("full", out == "full" and nb == nil)
-- research permit, expiry: AI decides with the fee paid
A = { cash = 1e7, gov = { Spain = {} } }
rec = CM.Make(A, ctx(1), "rp", 2, "Gov", 5e6, "Spain")
A.gov.Spain.rReq = { id = rec.id }
box = CM.SPass(nil, rec, now)
nb, snap, out = CM.SPass(box, rec, now + 3 * 86400 + 5)
CM.SApply(A, rec, out, snap, now, {}, false)
check("rp ai refuses -> refund + cooldown", A.cash == 1e7 and A.gov.Spain.rReq == nil and A.gov.Spain.rDen ~= nil)
A = { cash = 1e7, gov = { Spain = {} } }
rec = CM.Make(A, ctx(1), "rp", 2, "Gov", 5e6, "Spain")
box = CM.SPass(nil, rec, now)
box = CM.Decide(box, rec.id, 2, true, now, "Spain", "B")
nb, snap, out = CM.SPass(box, rec, now)
CM.SApply(A, rec, out, snap, now, {})
check("rp approved", A.gov.Spain.rPermit == true and A.cash == 1e7 - 5e6)
nb, snap, out = CM.SPass(box, rec, now)
check("rp entry removed", out == "drop" and #nb.q == 0)
-- permit routing
CM.dir = { [2] = { u = 2, n = "G", c = "Spain", r = 2, t = now } }
check("ask player gov", CM.Permit({ gov = {} }, "Spain", 1) == "ask")
check("self if higher", CM.Permit({ gov = {}, pol = { r = 3, c = "Spain" } }, "Spain", 1) == "self")
check("ask if lower", CM.Permit({ gov = {}, pol = { r = 1, c = "Spain" } }, "Spain", 1) == "ask")
check("ai when nobody", CM.Permit({ gov = {} }, "Italy", 1) == nil)
check("withdraw", CM.Permit({ gov = { Spain = { rReq = { id = "q" } } } }, "Spain", 1) == "withdraw")
-- alliance
A = { cash = 0, pol = { r = 3, c = "Italy" } }
rec = CM.Make(A, ctx(1), "al", 2, "Bo", 0, "Italy", { ia = { France = 3 } })
box = CM.SPass(nil, rec, now)
box = CM.Decide(box, rec.id, 2, true, now, "Spain", "Bo", {})
B = { cash = 0 }
CM.RAlly(B, box, 2, {})
check("receiver allied", B.pal[rec.id].c == "Italy" and B.pal[rec.id].net.France == 3)
nb, snap, out = CM.SPass(box, rec, now)
CM.SApply(A, rec, out, snap, now, {})
check("sender allied", A.pal[rec.id].c == "Spain" and not rec.done)
check("intel shared", #CM.PaIntel(B) == 1)
local ws = { { l = 3, a = "Spain", b = France } }
local said = 0
check("paDefend", CM.PaDefend(A, ws, "Italy", function() said += 1 end) == 1 and ws[1].al.Italy == "a" and said == 1)
check("paDefend once", CM.PaDefend(A, ws, "Italy", function() end) == 0)
box.q[1].st = "e"
local _, _, ended = CM.RPass(box, 2, B, {}, now)
check("ended for receiver", ended[1] == rec.id)
nb, snap, out = CM.SPass(box, rec, now)
CM.SApply(A, rec, out, snap, now, {})
check("ended for sender", A.pal[rec.id] == nil and A.dout[rec.id] == nil)
-- war board
local W = { cash = 0 }
check("queue", CM.WfQueue(W, { k = "e", to = "Spain", vs = "Italy", amt = 5e8 }, now) and #W.wfo == 1)
check("queue bad", not CM.WfQueue(W, { k = "e", to = "Spain", vs = "Mars", amt = 5e8 }, now))
applied = {}
local recs = { { id = "r1", k = "e", to = "Spain", vs = "Italy", amt = 5e8, t = now + 5 }, { id = "old", k = "e", to = "Spain", vs = "Italy", amt = 1e9, t = now - 5 }, { id = "bad", k = "e", to = "Spain", vs = "Spain", amt = 1, t = now + 5 } }
W.wfj = now
check("board in once", CM.WfIn(W, recs, now + 10, {}) == 1 and #applied == 1 and CM.WfIn(W, recs, now + 10, {}) == 0)
W.wfmine = { r2 = 1 }
check("own record skipped", CM.WfIn(W, { { id = "r2", k = "e", to = "Spain", vs = "Italy", amt = 5e8, t = now + 6 } }, now + 10, {}) == 0 and #applied == 1)
check("board totals", CM.WfTot(recs, now + 10)["Italy|Spain"] == 1.5e9)
-- terraforming
local d = CM.TfApply(nil, { id = "t1", c = "Spain", amt = 1e10, t = now })
local d2, ch = CM.TfApply(d, { id = "t1", c = "Spain", amt = 1e10, t = now })
check("terra idempotent", d2.tot == 1e10 and not ch)
d2 = CM.TfApply(d, { id = "t2", c = "🏢 Co", amt = 1e20, t = now })
check("terra capped", d2.tot == 1e10 + 1e13 and d2.top.Spain == 1e10 and #d2.feed == 2)
-- rivals board
local b = CM.Board({ { n = "P", v = 5e9, u = 1 } }, { { i = 1, nw = 9e9, c = 4 }, { i = 2, nw = 1e9, c = 2 } })
check("rivals merged", #b == 3 and b[1].n == "Acme" and b[1].ai and b[2].n == "P")
local b2 = CM.Board({}, nil, { rivals = { { nw = 3, cities = { 1 } }, { nw = 4, cities = {} } } })
check("own rivals fallback", #b2 == 2 and b2[1].n == "Bolt")
check("mars fee", CM.MbLicFee({ dip = { gdp = { Spain = 1000 } } }, "Spain") == 5e12 and CM.MbLicFee({}, "Spain") == 1e12)
-- review fixes: exactly one refund on cancel vs expiry / refusal, loop sender pass skips busy players, DataStore budget cap
do
	local T = now
	local boxes, writes, hook = {}, 0, nil
	local fsrv = { saved = {} }
	fsrv.dupd = function(uid, fn)
		writes += 1
		if hook then
			local h = hook
			hook = nil
			h() -- runs while the caller is "yielded" inside UpdateAsync
		end
		local nb = fn(boxes[uid])
		if nb then
			boxes[uid] = nb
		end
		return true
	end
	fsrv.save = function() return true end
	fsrv.ping = function() end
	fsrv.spass = function(player, s, rec)
		local snap, out
		fsrv.dupd(rec.to, function(old)
			local nb
			nb, snap, out = CM.SPass(old, rec, T)
			return nb
		end)
		if out == "full" then out = "n" end
		CM.SApply(s, rec, out, snap, T, {}, false)
	end
	CM.srv = fsrv
	local P = { UserId = 1, Name = "U1" }
	local function fresh()
		boxes, T = {}, now
		local S1 = { cash = 2e12 }
		local r = CM.Make(S1, ctx(1), "ml", 2, "Gov", 1e12, "Spain")
		fsrv.spass(P, S1, r)
		return S1, r
	end
	-- cancel vs expiry: the loop expired and refunded first, then the player cancels
	local S1, r = fresh()
	T = now + CM.DL.wait + 10
	CM.SRound(P, S1, fsrv, 1, T)
	check("expiry refunded", S1.cash == 2e12 and r.done)
	local okC = CM.Act(S1, { player = P, now = T }, "cancel", r.id)
	check("cancel after expiry no 2nd refund", not okC and S1.cash == 2e12)
	-- cancel vs expiry racing: the loop runs while cancel is inside its UpdateAsync
	S1, r = fresh()
	T = now + CM.DL.wait + 10
	local skipped
	hook = function() skipped = CM.SRound(P, S1, fsrv, 1, T) end
	okC = CM.Act(S1, { player = P, now = T }, "cancel", r.id)
	check("loop skips busy player", skipped == 0)
	check("cancel during race one refund", okC and S1.cash == 2e12 and r.done)
	CM.SRound(P, S1, fsrv, 1, T + 60)
	check("later pass no 2nd refund", S1.cash == 2e12)
	-- cancel vs refusal: receiver declined, loop refunded, then cancel
	S1, r = fresh()
	boxes[2] = CM.Decide(boxes[2], r.id, 2, false, now + 5, "Spain", "B")
	CM.SRound(P, S1, fsrv, 1, T)
	check("refusal refunded", S1.cash == 2e12 and r.done)
	okC = CM.Act(S1, { player = P, now = T }, "cancel", r.id)
	check("cancel after refusal no 2nd refund", not okC and S1.cash == 2e12)
	-- refusal not yet seen by the loop: cancel refunds once, the loop then only drops
	S1, r = fresh()
	boxes[2] = CM.Decide(boxes[2], r.id, 2, false, now + 5, "Spain", "B")
	okC = CM.Act(S1, { player = P, now = T }, "cancel", r.id)
	CM.SRound(P, S1, fsrv, 1, T)
	CM.SRound(P, S1, fsrv, 1, T + 60)
	check("cancel before loop on refusal one refund", okC and S1.cash == 2e12)
	-- budget: many outgoing records, at most CM.SCAP writes per round, rotating over all of them
	local S2 = { cash = 1e15, pol = { r = 3, c = "Italy" } }
	boxes = {}
	local seen = {}
	for i = 1, 6 do
		local rr = CM.Make(S2, ctx(1), "wo", 10 + i, "G", 1e9, "Spain", { vs = "France" })
		if rr then rr.w = 1 end
	end
	local nrec = 0
	for _ in pairs(S2.dout) do nrec += 1 end
	local maxW = 0
	for round = 1, 4 do
		writes = 0
		local orig = fsrv.spass
		fsrv.spass = function(pl, s, rec) seen[rec.id] = true return orig(pl, s, rec) end
		CM.SRound(P, S2, fsrv, 1, now + round * 60)
		fsrv.spass = orig
		maxW = math.max(maxW, writes)
	end
	local nseen = 0
	for _ in pairs(seen) do nseen += 1 end
	check("budget cap per round", nrec >= 3 and maxW <= CM.SCAP)
	check("rotation reaches every record", nseen == nrec)
	-- live alliance polled every ALPOLL, not every minute
	local S3 = { cash = 0, pal = { a1 = { u = 5, c = "Spain", n = "G" } }, dout = { a1 = { id = "a1", k = "al", to = 5, tn = "G", c = "Italy", amt = 0, w = 1, at = now } } }
	CM.alAt = {}
	boxes[5] = { q = { { id = "a1", k = "al", st = "y", to = 5, f = 1, at = now } } }
	writes = 0
	CM.SRound(P, S3, fsrv, 1, now)
	CM.SRound(P, S3, fsrv, 1, now + 60)
	local w1 = writes
	CM.SRound(P, S3, fsrv, 1, now + CM.ALPOLL + 1)
	check("alliance polled every 15 min", w1 == 1 and writes == 2)
	check("budget well under 10/min", CM.SCAP + 2 + math.ceil(60 / CM.TFGAP) + 2 < 10)
	CM.srv = nil
end
-- receiver round end-to-end: the write-only-on-change probe must see gp marks and drops (RPass edits its box in place)
do
	local store = { [2] = { q = {
		{ id = "m1", k = "ml", st = "y", to = 2, f = 1, amt = 5, c = "Spain", at = now },
		{ id = "m2", k = "wo", st = "y", to = 2, f = 1, amt = 5, c = "Spain", at = now, sd = 1 },
		{ id = "a9", k = "al", st = "e", to = 2, f = 1, at = now },
		{ id = "p1", k = "ml", st = "p", to = 2, f = 1, amt = 5, c = "Spain", at = now },
	} } }
	local writes = 0
	local rs = { saved = { m1 = true, m2 = true } }
	rs.dget = function(uid) return true, store[uid] end
	rs.dupd = function(uid, fn)
		writes += 1
		local nb = fn(CM.dcopy(store[uid]))
		if nb then store[uid] = nb end
		return true
	end
	rs.save = function() return true end
	local SR = { cash = 0, dpaid = { m1 = now, m2 = now }, pal = { a9 = { u = 1, c = "Italy", n = "A" } } }
	local ok, view, log = CM.RRound({ UserId = 2 }, SR, rs, 2, now + 10)
	local q = store[2].q
	local byId = {}
	for _, e in ipairs(q) do byId[e.id] = e end
	check("rround ok", ok and writes == 1)
	check("rround gp written", byId.m1 and byId.m1.gp == 1)
	check("rround dropped gp+sd and ended", not byId.m2 and not byId.a9 and byId.p1 and #q == 2)
	check("rround ended alliance logged", SR.pal.a9 == nil and #log >= 1)
	check("rround no credit twice", SR.cash == 0 and #view.q == 2)
	writes = 0
	CM.RRound({ UserId = 2 }, SR, rs, 2, now + 20)
	check("rround no write when unchanged", writes == 0)
end
-- cancel of an expired, unanswered rp application: the AI government decides with the fee spent (web rsSweep -> rsAiDecide)
do
	local boxes = {}
	local fsrv = { saved = {} }
	fsrv.dupd = function(uid, fn)
		local nb = fn(boxes[uid])
		if nb then boxes[uid] = nb end
		return true
	end
	fsrv.save = function() return true end
	fsrv.ping = function() end
	CM.srv = fsrv
	local function go(dev)
		boxes = {}
		local S1 = { cash = 2e12 }
		local r = CM.Make(S1, ctx(1), "rp", 2, "Gov", CM.RSQ or 1e9, "Spain")
		local cash0 = S1.cash
		local snap, out
		fsrv.dupd(2, function(old) local nb nb, snap, out = CM.SPass(old, r, now) return nb end)
		CM.SApply(S1, r, out, snap, now, {}, false)
		local ok = CM.Act(S1, { player = { UserId = 1 }, now = now + CM.DL.wait + 100, dev = dev }, "cancel", r.id)
		return S1, r, cash0, ok
	end
	local S1, r, cash0, ok = go(true)
	check("rp expired cancel: AI grants, fee spent", ok and r.done and S1.cash == cash0 and S1.gov.Spain.rPermit and not S1.gov.Spain.rReq)
	-- never delivered (w ~= 1, nothing in the inbox): withdrawing is a plain refund even past the wait, no AI decision
	boxes = {}
	local S2 = { cash = 2e12 }
	local r2 = CM.Make(S2, ctx(1), "rp", 2, "Gov", CM.RSQ or 1e9, "Spain")
	S2.gov = { Spain = { rReq = { id = r2.id } } }
	local ok2 = CM.Act(S2, { player = { UserId = 1 }, now = now + CM.DL.wait + 100, dev = true }, "cancel", r2.id)
	check("rp undelivered withdraw = plain refund", ok2 and r2.done and S2.cash == 2e12 and not S2.gov.Spain.rPermit and not S2.gov.Spain.rReq)
	local ok3 = CM.Act(S2, { player = { UserId = 1 }, now = now + CM.DL.wait + 200 }, "cancel", r2.id)
	check("rp undelivered withdraw once", not ok3 and S2.cash == 2e12)
	CM.srv = nil
end
print(("%d passed, %d failed"):format(pass, fail))

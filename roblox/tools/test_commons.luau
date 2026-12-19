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
print(("%d passed, %d failed"):format(pass, fail))

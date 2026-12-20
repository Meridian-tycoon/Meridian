-- Stub tests for Shared/Weekly.lua (shared auction house + event board, web aucBid/aucCheck/aucSweep, wevSync/wevPayOut) on the real
-- Shared/Bazaar.lua: escrow taken once, refused bid undone, lost answers (landed / not landed / raise not landed), outbid refund once,
-- two servers racing on one lot, win after the week once, event score writes capped per write, rewards paid once from the final board.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_weekly.luau -a "$(cat roblox/src/shared/Weekly.lua)" "$(cat roblox/src/shared/Bazaar.lua)"
local srcW, srcB = ...
assert(type(srcW) == "string" and type(srcB) == "string" and #srcB > 1000, "pass sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local mods = { GameData = Data, Retail = { RIVALS = { { n = "Acme" }, { n = "Bolt" } }, CARTS = {}, Profit = function() return 0 end } }
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) return assert(mods[n], n) end }, { __index = _G })
local fB = assert(loadstring(srcB))
setfenv(fB, env)
mods.Bazaar = fB()
local fW = assert(loadstring(srcW))
setfenv(fW, env)
local W = fW()
mods.Weekly = W
local Bz = mods.Bazaar

local now = 1.8e9
local wk = Bz.Wk(now)
local lots = Bz.Lots(wk)
local o = lots[1]
local function S(cash)
	return { cash = cash, auc = { bids = {}, own = {}, log = {} } }
end

-- min bid and the transaction
check("min opening", W.Min(o, nil) == o.base)
check("min 5%", W.Min(o, { hi = 1000000, u = 1 }) == 1050001)
local d, why = W.BidTx({ hi = 1000000, u = 1 }, 1050000, 2, "B", now, Bz.WkEnd(wk))
check("tx refuses <= 5%", d == nil and why ~= nil)
d = W.BidTx({ hi = 1000000, u = 1 }, 1050001, 2, "B<x>", now, Bz.WkEnd(wk))
check("tx accepts", d and d.hi == 1050001 and d.u == 2 and d.n == "Bx")
check("tx closed", W.BidTx(nil, o.base, 2, "B", Bz.WkEnd(wk), Bz.WkEnd(wk)) == nil)

-- escrow taken once, undo restores
local s = S(o.base * 3)
local b, need, held = W.Take(s, o, o.base, nil, now)
check("take", b and need == o.base and held == 0 and s.cash == o.base * 2)
check("pending blocks second", W.Take(s, o, o.base * 2, nil, now) == nil)
W.Undo(s, o, need, held)
check("undo", s.cash == o.base * 3 and s.auc.bids[o.id] == nil)
check("too little", W.Take(s, o, o.base - 1, nil, now) == nil)
check("no cash", W.Take(S(5), o, o.base, nil, now) == nil)

-- lost answer that landed: confirmed after the grace period, no money moves
s = S(o.base * 3)
b = W.Take(s, o, o.base, nil, now)
local log = {}
check("wait grace", W.Check(s, o.id, { hi = o.base, u = 7 }, 7, now + 5, log) == "wait")
check("landed", W.Check(s, o.id, { hi = o.base, u = 7, n = "me" }, 7, now + 40, log) == "top" and s.cash == o.base * 2 and not s.auc.bids[o.id].pend)
-- outbid: refunded once
check("outbid", W.Check(s, o.id, { hi = o.base * 2, u = 9, n = "X" }, 7, now + 50, log) == "refund" and s.cash == o.base * 3)
check("outbid again no double", W.Check(s, o.id, { hi = o.base * 2, u = 9, n = "X" }, 7, now + 60, log) == "none" and s.cash == o.base * 3)

-- lost answer that did not land
s = S(o.base * 3)
W.Take(s, o, o.base, nil, now)
check("not landed refund", W.Check(s, o.id, nil, 7, now + 40, log) == "refund" and s.cash == o.base * 3)

-- raise that did not land: difference back, old bid stands
s = S(o.base * 3)
W.Take(s, o, o.base, nil, now)
W.Check(s, o.id, { hi = o.base, u = 7 }, 7, now + 40, log)
local raise = math.floor(o.base * 1.05) + 1
b, need, held = W.Take(s, o, raise, { hi = o.base, u = 7 }, now + 50)
check("raise takes diff", need == raise - o.base and held == o.base and s.cash == o.base * 3 - raise)
check("raise not landed", W.Check(s, o.id, { hi = o.base, u = 7 }, 7, now + 100, log) == "kept" and s.cash == o.base * 2 and s.auc.bids[o.id].amt == o.base)
-- raise not landed and outbid meanwhile: all back
W.Take(s, o, raise, { hi = o.base, u = 7 }, now + 110)
check("raise lost + outbid", W.Check(s, o.id, { hi = raise * 2, u = 9 }, 7, now + 200, log) == "refund" and s.cash == o.base * 3)

-- two servers race on one lot: the store applies transactions one at a time
local store = nil
local sA, sB = S(o.base * 5), S(o.base * 5)
local bA, nA, hA = W.Take(sA, o, o.base, store, now)
local bBb, nB, hB = W.Take(sB, o, o.base, store, now)
local dA = W.BidTx(store, bA.amt, 1, "A", now, Bz.WkEnd(wk))
store = dA
local dB = W.BidTx(store, bBb.amt, 2, "B", now, Bz.WkEnd(wk))
check("second racer refused", dB == nil)
W.Undo(sB, o, nB, hB)
bA.pend = nil
check("racer B whole", sB.cash == o.base * 5 and sB.auc.bids[o.id] == nil)
check("A top", W.Check(sA, o.id, store, 1, now + 1, log) == "top")
-- week over: A wins once
local after = Bz.WkEnd(wk) + 5
check("won", W.Check(sA, o.id, store, 1, after, log) == "won" and #sA.auc.own == 1 and sA.auc.own[1].paid == o.base and sA.cash == o.base * 4)
check("won once", W.Check(sA, o.id, store, 1, after, log) == "none" and #sA.auc.own == 1)
check("worth counts own", Bz.Worth(sA) == o.base * 0.6)
-- rival tick never touches shared bids
local sC = S(o.base * 2)
W.Take(sC, o, o.base, nil, now)
local cashC = sC.cash
Bz.Tick(sC, {}, { now = after + 7 * 86400 * 2, hours = 0 })
check("rival tick skips shared", sC.cash == cashC and sC.auc.bids[o.id] ~= nil)

-- event board: rows, rank, capped writes, payout once
local bd = W.Sum({ { u = 1, n = "A", s = 500 }, { u = 2, n = "B", s = 900 }, { u = 3, s = 0 }, { u = -1, s = 5 } })
check("sum", bd.n == 2 and bd.tot == 1400 and bd.top[1].u == 2)
check("rank", select(1, W.Rank(bd, 1)) == 2 and select(1, W.Rank(bd, 3)) == 0)
local E = { s = { [tostring(wk)] = 2e7 }, sent = {} }
check("next capped", W.Next(E, wk, now, now + 3600) == Bz.WEVCAP)
E.sent[tostring(wk)] = Bz.WEVCAP
check("next rest", W.Next(E, wk, now, now + 3600) == math.min(2e7, 2 * Bz.WEVCAP))
check("next frozen at end", W.Next(E, wk, now + 3590, now + 3600) == nil)
-- score has no total cap (web wevAdd)
local c = Bz.EvCur()
local w0 = c and c.w
local sE = { cash = 0 }
if c then
	Bz.Score(sE, c.e.k, 1e13)
	check("no total cap", sE.evt.s[tostring(w0)] == 1e10)
else
	check("no total cap (rest day)", true)
end
-- payout once
local key = tostring(wk - 1)
local e = Bz.WEVK[((wk - 1) * 5) % 6 + 1]
local sP = { cash = 0, evt = { s = { [key] = 100 }, sent = { [key] = 100 }, paid = {}, log = {} } }
local fb = W.Sum({ { u = 7, s = 100 }, { u = 8, s = e.goal } })
local pay = W.PayOut(sP, key, fb, 7, 1e9, log)
check("payout #2 + goal", pay == math.floor(math.min(Bz.WEVRCAP, math.max(150000, 1e9 * 0.02)) + 0.5) + math.floor(math.min(Bz.WEVGB.cap, math.max(Bz.WEVGB.min, 1e9 * 0.005)) + 0.5) and sP.cash == pay)
check("payout once", W.PayOut(sP, key, fb, 7, 1e9, log) == 0 and sP.cash == pay)
local sQ = { cash = 0, evt = { s = {}, sent = {}, paid = {}, log = {} } }
check("no score no pay", W.PayOut(sQ, key, fb, 99, 1e9, log) == 0 and sQ.cash == 0)
-- Bazaar evTick waits for the shared final board, then pays once
Bz.ShEv, Bz.ShBoard = true, function()
	return nil
end
local sT = { cash = 0, evt = { s = { [key] = 100 }, sent = { [key] = 100 }, paid = {}, log = {} } }
Bz.Tick(sT, {}, { now = now, player = { UserId = 7 }, nw = 1e9 })
check("waits for board", sT.cash == 0 and not sT.evt.paid[key])
Bz.ShBoard = function()
	return fb
end
Bz.Tick(sT, {}, { now = now, player = { UserId = 7 }, nw = 1e9 })
Bz.Tick(sT, {}, { now = now, player = { UserId = 7 }, nw = 1e9 })
check("pays once via tick", sT.cash == pay and sT.evt.paid[key])
print(("weekly: %d passed, %d failed"):format(pass, fail))

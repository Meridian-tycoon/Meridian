-- Stub tests for country sales (web TKCFG, tkPrice, tkBuy, tkSellAi, tkOffer, tkAccept, tkDecline, tkSweep) in Shared/Commons.lua:
-- AI buy/sell, the player sale deal ("cs"), and money / ownership exactly once under lost answers, expiry and races.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_tkcfg.luau -a "$(cat roblox/src/shared/Commons.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Commons.lua source")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c)
	if c then pass += 1 else fail += 1; print("FAIL " .. n) end
end
local SCALE = { France = 1, Spain = 2, Italy = 1, Germany = 3 }
local anns = {}
local mods = {
	GameData = Data,
	War = { SCALE = SCALE },
	WarFund = { Pair = function(a, b) return a .. "|" .. b end, AtWar = function() return false end, Apply = function() return true end },
	Army = { AD = { max = 3, s = {} }, W = {} },
	Mars = { S = function(s) s.mb = s.mb or {} return s.mb end, TF = { goal = 1 } },
	Gov = { AiOdds = function() return 0 end, CD = 1 },
	Diplomacy = { Base = function(n) return 10 * (SCALE[n] or 1) end },
	Office = { O = { {}, {}, {}, {} } },
	Pulse = { Ann = function(s, c, how) table.insert(anns, { c = c, how = how }) return true end },
}
local env = setmetatable({
	script = { Parent = { WaitForChild = function(_, n) return n end } },
	warn = function() end,
	require = function(n) return assert(mods[n], n) end,
}, { __index = _G })
local f = assert(loadstring(src))
setfenv(f, env)
local CM = f()
local now = 1e9

-- price (web tkPrice)
local L = { cash = 1e16, pol = { r = 4, c = "France" }, dip = { gdp = { Spain = 1000 } }, gov = { Spain = { appr = 50 } } }
check("price formula", CM.TkPrice(L, "Spain") == math.floor((1e12 + 1000 * 1e10 * 1) + 0.5))
check("price base gdp", CM.TkPrice(L, "Italy") == math.floor(1e12 + 10 * 1e10 * 1))
-- buy from the AI
local log = {}
check("not leader refused", not CM.TkBuy({ cash = 1e16, pol = { r = 2, c = "France" } }, "Spain", now, log))
check("own country refused", not CM.TkBuy(L, "France", now, log))
check("war refused", not CM.TkBuy({ cash = 1e16, pol = { r = 4, c = "France", mil = { wars = { Spain = {} } } } }, "Spain", now, log))
check("short cash refused", not CM.TkBuy({ cash = 5, pol = { r = 4, c = "France" } }, "Spain", now, log))
local p1 = CM.TkPrice(L, "Spain")
L.dip.ruler = { Spain = "Germany" }
local ok = CM.TkBuy(L, "Spain", now, log)
check("buy", ok and L.cash == 1e16 - p1 and L.pol.own.Spain.buy == p1 and L.dip.ruler.Spain == nil)
check("buy announcement", anns[1] and anns[1].how == "buy" and anns[1].c == "Spain")
check("second buy refused", not CM.TkBuy(L, "Spain", now, log))
check("price +25% per owned", CM.TkPrice(L, "Italy") == math.floor((1e12 + 10 * 1e10) * 1.25 + 0.5))
-- sell to the AI: 60% of today's price (counted with the country still owned)
local c0 = L.cash
local v = math.floor(math.min(CM.TkPrice(L, "Spain"), L.pol.own.Spain.buy) * 0.6 + 0.5)
check("sale capped at price paid", v <= math.floor(L.pol.own.Spain.buy * 0.6 + 0.5))
ok = CM.TkSellAi(L, "Spain", log)
check("sell ai", ok and L.cash == c0 + v and L.pol.own.Spain == nil)
check("sell ai not owned", not CM.TkSellAi(L, "Spain", log))
check("act tkbuy works without the shared world", (CM.Act(L, { now = now }, "tkbuy", "Spain")))

-- player sale: seller uid 1 (owns Spain), buyer uid 2
local function world(opts)
	opts = opts or {}
	local boxes, ids, saves = {}, 0, 0
	local fsrv = { saved = {} }
	fsrv.id = function() ids += 1 return "cs" .. ids end
	fsrv.failNext, fsrv.lostNext, fsrv.hook = false, false, nil
	fsrv.dupd = function(uid, fn)
		if fsrv.hook then
			local h = fsrv.hook
			fsrv.hook = nil
			h()
		end
		if fsrv.failNext then
			fsrv.failNext = false
			return false -- not committed
		end
		local nb = fn(CM.dcopy(boxes[uid]))
		if nb then boxes[uid] = nb end
		if fsrv.lostNext then
			fsrv.lostNext = false
			return false -- committed, answer lost
		end
		return true
	end
	fsrv.dget = function(uid) return true, CM.dcopy(boxes[uid]) end
	fsrv.save = function() saves += 1 return not opts.nosave end
	fsrv.ping = function() end
	fsrv.spass = function(player, s, rec)
		local snap, out
		fsrv.dupd(rec.to, function(old)
			local nb
			nb, snap, out = CM.SPass(old, rec, opts.T or now)
			return nb
		end)
		if out == "full" then out = "n" end
		local lg = {}
		CM.SApply(s, rec, out, snap, opts.T or now, lg, false)
		return lg
	end
	CM.srv = fsrv
	local S1 = { cash = 0, pol = { r = 4, c = "France", own = { Spain = { since = now, buy = 1 } } } }
	local S2 = { cash = 1e16, pol = { r = 4, c = "Italy" } }
	local P1, P2 = { UserId = 1, Name = "Sel" }, { UserId = 2, Name = "Buy" }
	CM.dir = { [2] = { u = 2, n = "Buy", c = "Italy", r = 4, t = now } }
	return fsrv, boxes, S1, S2, P1, P2
end
local function inboxOf(boxes, uid)
	local o = {}
	for _, e in ipairs(boxes[uid] and boxes[uid].q or {}) do
		if e.st == "p" then
			table.insert(o, { id = e.id, k = e.k, f = e.f, fn = e.fn, c = e.c, p = CM.TkP(e) })
		end
	end
	CM.inbox[2] = o
	return o
end
CM.inbox = {}
local function owned(s, n) return type(s.pol.own) == "table" and s.pol.own[n] ~= nil end

-- happy path
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	anns = {}
	local okO, msg = CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local price = CM.TkPrice(S1, "Spain") -- hold does not change it
	check("offer sent", okO and msg:find("Offer sent") ~= nil)
	check("country held", S1.pol.own.Spain.hold ~= nil)
	check("ai sale blocked while held", not CM.TkSellAi(S1, "Spain", {}))
	check("second offer refused", not (CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 3)))
	local ib = inboxOf(boxes, 2)
	check("buyer inbox", #ib == 1 and ib[1].p == price)
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("bought", okA and owned(S2, "Spain") and S2.cash == 1e16 - price and S2.csb[ib[1].id] == nil)
	check("transfer announcement", anns[#anns] and anns[#anns].how == "transfer")
	-- seller pass: paid once
	local rec = select(2, next(S1.dout))
	fsrv.spass(P1, S1, rec)
	check("seller paid", S1.cash == price and not owned(S1, "Spain") and rec.done)
	fsrv.spass(P1, S1, rec)
	fsrv.spass(P1, S1, rec)
	check("seller paid once", S1.cash == price)
	-- buyer round marks gp, seller drops, entry gone; buyer never charged twice
	CM.RRound(P2, S2, fsrv, 2, now + 10)
	fsrv.spass(P1, S1, rec)
	CM.RRound(P2, S2, fsrv, 2, now + 20)
	check("entry removed after both", #(boxes[2].q) == 0)
	check("seller record dropped", S1.dout[rec.id] == nil)
	check("buyer charged once", S2.cash == 1e16 - price and owned(S2, "Spain"))
end
-- decline: hold released, nothing paid
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 1)
	local ib = inboxOf(boxes, 2)
	CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, false)
	local rec = select(2, next(S1.dout))
	fsrv.spass(P1, S1, rec)
	check("decline releases", owned(S1, "Spain") and not S1.pol.own.Spain.hold and S1.cash == 0 and S2.cash == 1e16)
end
-- seller cancel: hold released, buyer can no longer buy
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 1)
	local ib = inboxOf(boxes, 2)
	local rec = select(2, next(S1.dout))
	local okC = CM.Act(S1, { player = P1, now = now }, "cancel", rec.id)
	check("cancel ok", okC and not S1.pol.own.Spain.hold)
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("buy after cancel refused + refunded", not okA and S2.cash == 1e16 and not owned(S2, "Spain") and next(S2.csb) == nil)
end
-- buyer accept's answer lost (committed): the next round grants, never refunds
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	local price = ib[1].p
	fsrv.lostNext = true
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("lost answer: held", not okA and S2.cash == 1e16 - price and S2.csb[ib[1].id] ~= nil)
	CM.RRound(P2, S2, fsrv, 2, now + 10)
	check("lost answer granted by round", owned(S2, "Spain") and S2.csb[ib[1].id] == nil and S2.cash == 1e16 - price)
	CM.RRound(P2, S2, fsrv, 2, now + 500)
	check("lost answer no refund later", S2.cash == 1e16 - price)
	local rec = select(2, next(S1.dout))
	fsrv.spass(P1, S1, rec)
	check("lost answer seller paid", S1.cash == price)
end
-- buyer accept not committed: the round (after CSWAIT) closes p -> n and refunds once; the seller gets the country back
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	fsrv.failNext = true
	CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	CM.RRound(P2, S2, fsrv, 2, now + 10)
	check("not settled before CSWAIT", S2.csb[ib[1].id] ~= nil)
	CM.RRound(P2, S2, fsrv, 2, now + CM.CSWAIT + 5)
	check("refunded once", S2.cash == 1e16 and not owned(S2, "Spain") and S2.csb[ib[1].id] == nil)
	CM.RRound(P2, S2, fsrv, 2, now + CM.CSWAIT + 500)
	check("no 2nd refund", S2.cash == 1e16)
	local okA = CM.Act(S2, { player = P2, now = now + 200 }, "decide", ib[1].id, true)
	check("closed entry can't be bought", not okA and S2.cash == 1e16)
	local rec = select(2, next(S1.dout))
	fsrv.spass(P1, S1, rec)
	check("seller keeps country", owned(S1, "Spain") and S1.cash == 0 and not S1.pol.own.Spain.hold)
end
-- race: seller expiry pass runs while the buyer's accept is inside UpdateAsync (accept reads after expiry: refused, refunded)
do
	local opts = {}
	local fsrv, boxes, S1, S2, P1, P2 = world(opts)
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	opts.T = now + CM.DL.wait + 10
	local rec = select(2, next(S1.dout))
	fsrv.hook = function() fsrv.spass(P1, S1, rec) end
	local okA = CM.Act(S2, { player = P2, now = now + 100 }, "decide", ib[1].id, true)
	check("expired first: refused + refunded", not okA and S2.cash == 1e16 and not owned(S2, "Spain"))
	check("expired first: seller keeps", owned(S1, "Spain") and S1.cash == 0)
end
-- race: buyer accepts, then the seller cancels: cancel refused (already accepted), the seller is paid once
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	local rec = select(2, next(S1.dout))
	local okC = CM.Act(S1, { player = P1, now = now }, "cancel", rec.id)
	check("cancel after accept refused", not okC)
	fsrv.spass(P1, S1, rec)
	check("paid after refused cancel", S1.cash == ib[1].p and not owned(S1, "Spain"))
end
-- double tap: a second accept while the first is held is refused
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	fsrv.failNext = true
	CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("double accept refused", not okA and S2.cash == 1e16 - ib[1].p)
end
-- save failure before the accept: nothing taken
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	fsrv.save = function() return false end
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("save fail: nothing taken", not okA and S2.cash == 1e16 and boxes[2].q[1].st == "p")
end
-- buyer can't afford / already owns
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	S2.cash = 5
	check("buyer short", not (CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)) and S2.cash == 5)
end
-- forged client price (inbox price differs from the stored entry): refused, refunded
do
	local fsrv, boxes, S1, S2, P1, P2 = world()
	CM.Act(S1, { player = P1, now = now }, "tkoff", "Spain", 2, 2)
	local ib = inboxOf(boxes, 2)
	ib[1].p = 1
	local okA = CM.Act(S2, { player = P2, now = now }, "decide", ib[1].id, true)
	check("price mismatch refused + refunded", not okA and S2.cash == 1e16 and not owned(S2, "Spain"))
end
CM.srv = nil
print(("%d passed, %d failed"):format(pass, fail))

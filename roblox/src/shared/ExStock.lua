-- Exchange stock: players trading shares through the stock exchange owner's stock (web index.html "Exchange stock" 6867-6968:
-- EXFEE / PUBFEE / fee 6702, MKT_LIM / mktBuyRoom / mktBuyFit / mktBuyLog / mktCapErr 6708-6716, prodBlock 6572, EXSBB, exiOwner,
-- exiQty, exiMax, exiAcctPub (exacct), exiOwed, exiPool, exiAcctHtml, exiSellMax, exiSellable, exiRound, exiCollect (exfill),
-- exiTx (world/exinv), exiHold, exiPx, exiDo, exiHtml, exiAmtTxt; and the trade routing S.exVia / exOnTrade / excom 14175-14231,
-- exViaHtml / exApp "Where your trades go" 14276-14294).
-- Mark (owner), 2026-12-18: "I buy the shares, post them on my exchange and players can buy or sell." Web rules mirrored here:
--   * The game market is closed to players: only the exchange owner (and the dev save) buys stocks and coins there (prodBlock);
--     anyone may still sell what they hold. Everyone else buys from the exchange's stock.
--   * The owner stocks the exchange: Stock up (buys new shares at the market price, no fee), Move my shares in (from the owner's
--     portfolio, no fee), Unstock (exchange shares back into the owner's portfolio, cost basis = today's price, like exiDo).
--   * Other players Buy from that stock or Sell back to it at the market price with the 0.4% exchange fee (EXFEE); the whole fee goes
--     to the owner's cash. The game market fee is 1% (PUBFEE). Buys count against MKT_LIM (5B a company, 20B in all, 1B of a company
--     a day; dev exempt) and the 800B per-trade cap (MKT_TRADE_CAP; dev exempt).
--   * A buyer's purchase is held in their exchange account (s.exb = shares bought from the exchange); they can sell back only those.
--   * The owner's account pool (s.expool): every buy adds its price (shares x price), every sell-back takes the sale value out, and the
--     game adds a sell-back bonus of EXSBB (50%, Mark 2026-11-04; was 25%) of each sale back to the pool and to s.exbn. The pool can go
--     negative: sellers are always paid by the game. The owner can Withdraw (up to what the pool holds) or Deposit any time.
--   * "Where your trades go" (s.exVia): "" public market (1%), "me" your own exchange (0.4%, you keep it in the exchange account) or
--     "ny" the exchange of the player who owns it (0.4%, paid to that owner's exchange account as a commission, at most $50M a trade).
--     Public market buying is off while you trade on an exchange.
-- Roblox: one exchange for every server (owner = world_nyse, Main.server.lua NYSE). Storage is injected (tools/test_exchange.luau):
--   st = { get(key) -> ok, v ; update(key, fn) -> ok      DataStore "meridia_exch_v1": key "inv" = the exchange stock, key "acct" =
--                                                          the published accounts (web exacct)
--          qget(uid) -> ok, box ; qupdate(uid, fn) -> ok }  the owner's fill inbox, key "f<uid>" (Online.Deliver format)
--   ctx = { uid, name, dev, now, owner (exchange owner's UserId or nil), syncing (Online.JOIN window), id() -> unique id,
--           save() -> ok (true only if the save was written), px(sym) -> server price, pxAll (sym -> price, for Market.Room),
--           stock(sym) -> cached exchange stock (optional, only for a friendlier early refusal) }
-- Stock doc "inv" = { uid, at, nm, on, inv = {SYM = qty}, p = {[uid] = {t, a = {id, prev id}}}, cut, n }:
--   uid/at = owner and their exchange's founding time: a newer exchange (s.exch.at) takes the stock over and starts it empty
--   (web exiListen resets world/exinv for a new owner); a doc made by a player's sell-back before the owner wrote it gets at = now.
--   p = per player, the last two trade ids that landed (idempotency); kept KEEP days, at most PMAX players (oldest dropped). cut = the
--   newest time dropped: a pending trade older than cut that is not in p can't be told apart, so it is settled by E.Expire.
-- Flow (same order as Send Money and the player markets): check, take (cash or shares), keep the trade in s.exq and write the save
-- (undone if the save fails), then one UpdateAsync on "inv" (checks the owner, the stock, the trade id). Landed -> give (shares or
-- cash), the owner's fill goes to the outbox s.exo and is delivered to the owner's inbox (idempotent by id). Refused -> undo. Unknown
-- (DataStore error) -> stays in s.exq and every sweep retries the same id; a new trade waits until it is settled (one open trade a
-- player, so the last two ids always cover it). The owner's sweep credits each fill once (s.exfd), saves, then tombstones the inbox
-- and drops the ids from s.exfd. A trade's first send skips the cut check (it can't have landed yet); only retries can expire.
local O = script and require(script.Parent:WaitForChild("Online")) or require("./Online")
local Market = script and require(script.Parent:WaitForChild("Market")) or require("./Market")
local Exchange = script and require(script.Parent:WaitForChild("Exchange")) or require("./Exchange")

local E = {}
E.EXFEE, E.PUBFEE = 0.004, 0.01 -- web EXFEE / PUBFEE
E.EXSBB = 0 -- sell-back bonus DROPPED on Roblox (Mark 2026-12-18: second-account farming, ~0.5B per company per day). Web had 0.5.
E.AMTMAX = 1e15 -- web fill amounts are clamped to 1e15
E.COMMAX = 5e7 -- web exOnTrade: a commission is at most $50M
E.KEEP = 30 * 86400 -- landed trade ids per player are kept this long (inbox tombstones twice as long, up to DONEMAX)
E.PMAX = 300 -- players kept in the stock doc's trade-id ledger (oldest dropped first; see cut). Only retries need it: a trade's
-- first send can't be a duplicate, so it skips the cut check (a busy ledger never expires fresh trades); a retry comes at the
-- next 30 s sweep, so 300 other traders landing in between is far outside the realistic retry window
E.QMAX = 1000 -- fills waiting in an owner's inbox before new ones wait in the senders' outboxes
E.OUTMAX = 50 -- fills a player may have waiting to be delivered before new exchange trades wait
E.ACCTMAX = 1000 -- accounts kept in the published account list (oldest dropped)
E.DONEMAX = 500 -- inbox tombstones kept (they stop a fill whose delivery answer was lost being queued again by the sender's next
-- 30 s sweep; 500 newer fills in between is far outside that window)
E.FDMAX = 2 * E.QMAX -- owner's credited-but-not-yet-tombstoned fill ids (s.exfd); never more than the inbox holds
E.SYNC = "Your exchange account is syncing, try again in a few seconds"
E.busy = {}
E.ui = { sel = nil, amt = "", pamt = "", sm = nil, smT = 0 }

local money = O.money
E.money = money
local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
E.finite = finite
local function num(v)
	v = tonumber(v)
	return finite(v) and v or 0
end
local function count(t)
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end
local function guarded(tbl, key, f, ...)
	tbl[key] = true
	local r = table.pack(pcall(f, ...))
	tbl[key] = nil
	if not r[1] then
		error(r[2], 0)
	end
	return table.unpack(r, 2, r.n)
end

-- web fq: share / coin amounts
local function fq(q)
	q = num(q)
	if q >= 10 then
		return (("%.0f"):format(q):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
	elseif q >= 1 then
		return (("%.3f"):format(q):gsub("0+$", ""):gsub("%.$", ""))
	elseif q <= 0 then
		return "0"
	end
	return ("%.3g"):format(q)
end
E.fq = fq

-- web exiRound: whole shares, coins to 6 decimals (rounded down); Snap rounds a sum of two such amounts back onto that grid
function E.Round(a, q)
	q = num(q)
	if a and a.t == "c" then
		return math.floor(q * 1e6 + 1e-9) / 1e6
	end
	return math.floor(q + 1e-9)
end
local function snap(a, q)
	if a and a.t == "c" then
		return math.max(0, math.floor(q * 1e6 + 0.5) / 1e6)
	end
	return math.max(0, math.floor(q + 0.5))
end

-- keep at most FDMAX ids in s.exfd (newest kept). The collect step already keeps only ids still in the inbox (at most QMAX);
-- this only trims old saves that kept every id for 30 days.
function E.FdCap(fd)
	local all = {}
	for id, t in pairs(fd) do
		table.insert(all, { id, num(t) })
	end
	if #all > E.FDMAX then
		table.sort(all, function(x, y)
			return x[2] > y[2]
		end)
		for i = E.FDMAX + 1, #all do
			fd[all[i][1]] = nil
		end
	end
end
-- save defaults (old saves have none of these)
function E.S(s)
	s.exb = type(s.exb) == "table" and s.exb or {} -- web S.exb: shares bought from the exchange, still sellable back
	for k, v in pairs(s.exb) do
		if not Market.ByS[k] or not finite(v) or v <= 1e-9 then
			s.exb[k] = nil
		end
	end
	s.expool = finite(s.expool) and s.expool or 0 -- web S.expool: the owner's account pool
	s.exbn = finite(s.exbn) and s.exbn or 0 -- web S.exbn: sell-back bonuses so far
	s.exq = type(s.exq) == "table" and s.exq or {} -- my exchange trades not settled yet (id -> op)
	s.exo = type(s.exo) == "table" and s.exo or {} -- fills / commissions not delivered to the owner's inbox yet (id -> entry)
	s.exfd = type(s.exfd) == "table" and s.exfd or {} -- owner: credited fill ids still in the inbox -> time
	E.FdCap(s.exfd)
	-- selling the exchange: s.exbuy = my purchase not settled yet; s.exoff = my offer / waiting for the sale payment
	if s.exbuy ~= nil and not (type(s.exbuy) == "table" and type(s.exbuy.id) == "string" and finite(s.exbuy.p) and s.exbuy.p >= 1 and finite(s.exbuy.from)) then
		s.exbuy = nil
	end
	if s.exoff ~= nil and type(s.exoff) ~= "table" then
		s.exoff = nil
	end
	if s.exVia ~= "me" and s.exVia ~= "ny" then
		s.exVia = ""
	end
	return s
end

-- web exiOwner: you own the exchange (save and the server-wide owner agree)
function E.IsOwner(s, owner, uid)
	return Exchange.Own(s) and owner ~= nil and owner == uid
end
-- web prodBlock: the game market is closed to players; only the exchange owner (or the dev save) buys there
function E.PubBlock(s, owner, uid, dev, sym)
	if dev or E.IsOwner(s, owner, uid) then
		return nil
	end
	return ("Only the exchange owner buys %s on the game market. Buy it from the exchange's stock."):format(sym or "stocks")
end
-- the route in use: "me" only while you own the exchange, "ny" only while someone else owns it (web exTick resets a stale exVia)
function E.Via(s, owner, uid)
	local v = type(s) == "table" and s.exVia or ""
	if v == "me" then
		return E.IsOwner(s, owner, uid) and "me" or ""
	elseif v == "ny" then
		return (owner ~= nil and owner ~= 0 and owner ~= uid) and "ny" or ""
	end
	return ""
end
-- web fee(): 0.4% through an exchange, 1% on the public market
function E.Fee(s, owner, uid)
	return E.Via(s, owner, uid) ~= "" and E.EXFEE or E.PUBFEE
end
-- web exiSellable: only what you bought from the exchange and still hold
function E.Sellable(s, sym)
	local h = s.mkt and s.mkt.hold and s.mkt.hold[sym]
	return math.max(0, math.min(h and num(h.q) or 0, s.exb and num(s.exb[sym]) or 0))
end

-- web exSetVia (exPhone "exvia"): k = "" | "me" | "ny"
function E.SetVia(s, ctx, k, exName)
	E.S(s)
	if k == "me" then
		if not E.IsOwner(s, ctx.owner, ctx.uid) then
			return false, "You don't own the exchange"
		end
		s.exVia = "me"
		return true, ("Your trades now go through %s"):format(s.exch.name)
	elseif k == "ny" then
		if not ctx.owner or ctx.owner == ctx.uid then
			return false, "No other player owns the exchange"
		end
		s.exVia = "ny"
		return true, ("Your trades now go through %s"):format(tostring(exName or "the stock exchange"))
	end
	s.exVia = ""
	return true, "Your trades now go to the public market"
end

-- web exOnTrade: called after every public market trade of value v. "me": the fee lands in your own exchange account;
-- "ny": a commission entry for the owner goes into the outbox (u = 1: not saved yet, so the flush saves before delivering it)
-- Futures (web futOpen / futClose call exOnTrade with the contract value, fu = 1): like web, the owner earns EXFEE (0.4%) of the
-- contract value, paid by the game on top of the trader's unchanged 0.1% futures fee (Mark chose the web rate 2026-12-18; the new
-- money is accepted). Same caps as stock commissions: one outbox entry per trade, at most COMMAX.
function E.OnTrade(s, ctx, v, rate, fu)
	E.S(s)
	local via = E.Via(s, ctx.owner, ctx.uid)
	if via == "" or not (finite(v) and v > 0) then
		return
	end
	if fu == 1 then
		rate = E.EXFEE -- web exOnTrade: c = v * EXFEE, futures included
	end
	local c = v * (finite(rate) and rate > 0 and rate <= E.EXFEE and rate or E.EXFEE)
	if via == "me" then
		local x = s.exch
		x.cap = num(x.cap) + c
		x.tot = num(x.tot) + c
		Exchange.Rec(s, ctx.now, v, c) -- dashboard: today's volume, trades and commissions
		return
	end
	local amt = math.floor(c)
	if amt < 1 then
		return
	end
	local id = ctx.id()
	s.exo[id] = { id = id, to = ctx.owner, k = "c", fu = fu == 1 and 1 or nil, by = ctx.uid, bn = string.sub(tostring(ctx.name or "Player"), 1, 20), amt = math.min(E.COMMAX, amt), vol = math.min(E.AMTMAX, math.max(amt * 250, math.floor(v))), t = ctx.now, u = 1 }
end

-- web exListFee: when a player lists their company (IPO.lua list), 1% of the money raised goes to the exchange owner. It comes out of
-- the 4% underwriting fee (the lister pays nothing extra). IPO.lua queues {tk, g = gross, t} in s.exlf; the sweep (which knows the
-- owner) pays it: to my own exchange account if I own the exchange, else as a commission entry (k "c", ipo 1) in my outbox for the
-- owner's inbox. With no owner known the entry waits up to LFWAIT, then lapses (web: no owner, no fee).
E.LFWAIT = 600
function E.LfeeAdd(s, now, tk, v, by)
	local x = Exchange.Day(s, now)
	if not x then
		return
	end
	x.d.com += v
	x.lfee = num(x.lfee) + v
	x.lst = type(x.lst) == "table" and x.lst or {}
	table.insert(x.lst, 1, { tk = tk, t = now, v = v, by = by })
	while #x.lst > 8 do
		table.remove(x.lst)
	end
end
function E.ListFee(s, ctx)
	local q = s.exlf
	s.exlf = nil
	if type(q) ~= "table" then
		return
	end
	local keep = {}
	for _, l in ipairs(q) do
		if type(l) == "table" then
			local g = math.clamp(num(l.g), 0, E.AMTMAX)
			local fee = math.floor(g * Exchange.C.lfee)
			local tk = string.sub(tostring(l.tk or "IPO"), 1, 5)
			if fee >= 1 then
				if E.IsOwner(s, ctx.owner, ctx.uid) then
					local x = s.exch
					x.cap = num(x.cap) + fee
					x.tot = num(x.tot) + fee
					E.LfeeAdd(s, ctx.now, tk, fee, "you")
				elseif ctx.owner and ctx.owner ~= 0 and ctx.owner ~= ctx.uid then
					local id = ctx.id()
					s.exo[id] = { id = id, to = ctx.owner, k = "c", ipo = 1, tk = tk, by = ctx.uid, bn = string.sub(tostring(ctx.name or "Player"), 1, 20), amt = math.min(E.COMMAX, fee), vol = math.min(E.AMTMAX, math.floor(g)), t = ctx.now, u = 1 }
				elseif ctx.now - num(l.t) < E.LFWAIT then
					table.insert(keep, l)
				end
			end
		end
	end
	if #keep > 0 then
		s.exlf = keep
	end
end

-------------------------------------------------------------------------------------------------------------------------------
-- The stock doc
local OWNERK = { stock = true, movein = true, unstock = true }
local function norm(old)
	local d = type(old) == "table" and old or {}
	local o = { uid = math.floor(num(d.uid)), at = num(d.at), inv = {}, p = {}, cut = num(d.cut), n = math.floor(num(d.n)) }
	if type(d.nm) == "string" then
		o.nm = d.nm:sub(1, 30)
	end
	if type(d.on) == "string" then
		o.on = d.on:sub(1, 20)
	end
	for k, v in pairs(type(d.inv) == "table" and d.inv or {}) do
		local q = num(v)
		if Market.ByS[k] and q > 0 then
			o.inv[k] = q
		end
	end
	for k, v in pairs(type(d.p) == "table" and d.p or {}) do
		if type(v) == "table" and type(v.a) == "table" then
			local a = {}
			for i = 1, 2 do
				if type(v.a[i]) == "string" then
					table.insert(a, v.a[i])
				end
			end
			o.p[tostring(k)] = { t = num(v.t), a = a }
		end
	end
	return o
end
E.Norm = norm
local function prune(d, now)
	local all = {}
	for k, v in pairs(d.p) do
		if now - v.t > E.KEEP then
			d.p[k] = nil
			d.cut = math.max(d.cut, v.t)
		else
			table.insert(all, { k, v.t })
		end
	end
	if #all > E.PMAX then
		table.sort(all, function(x, y)
			return x[2] > y[2]
		end)
		for i = E.PMAX + 1, #all do
			d.p[all[i][1]] = nil
			d.cut = math.max(d.cut, all[i][2])
		end
	end
end
-- the stock of the current owner (an old owner's leftover stock counts as none, web exiQty)
function E.Inv(doc, owner)
	local d = norm(doc)
	if not owner or d.uid ~= owner then
		return {}
	end
	return d.inv
end
-- one trade against the stock doc (web exiTx): returns newDoc|nil, res ("ok" | "dup" | "no" | "exp"), why
-- first = this is the trade's first send (it can't have landed yet, so the ledger's cut doesn't matter)
function E.Apply(old, op, now, first)
	local d = norm(old)
	local by = tostring(op.by)
	local pe = d.p[by]
	if pe and (pe.a[1] == op.id or pe.a[2] == op.id) then
		return nil, "dup"
	end
	if not first and num(op.t) <= d.cut + 300 then
		-- older than the ledger remembers: it may have landed, and its id may have been dropped
		return nil, "exp"
	end
	local a = Market.ByS[op.s]
	if not a or not (num(op.q) > 0) then
		return nil, "no", "Pick a stock"
	end
	if d.uid ~= op.o then
		if OWNERK[op.k] then
			if d.uid ~= 0 and d.at >= num(op.oat) then
				return nil, "no", "The exchange changed hands"
			end
			d.uid, d.at, d.inv = op.o, num(op.oat), {} -- a newer exchange starts with empty stock (web exiListen reset)
		elseif d.uid == 0 and op.k == "sell" then
			d.uid, d.at, d.inv = op.o, now, {}
		elseif d.uid == 0 then
			return nil, "no", ("The exchange only has 0 %s"):format(op.s)
		else
			return nil, "no", "The exchange changed hands. Try again in a minute"
		end
	end
	local c = num(d.inv[op.s])
	local nq
	if op.k == "buy" or op.k == "unstock" then
		if c < op.q - 1e-9 then
			return nil, "no", ("The exchange only has %s %s"):format(fq(c), op.s)
		end
		nq = snap(a, c - op.q)
	else
		nq = snap(a, c + op.q)
	end
	d.inv[op.s] = nq > 0 and nq or nil
	d.p[by] = { t = now, a = { op.id, pe and pe.a[1] or nil } }
	prune(d, now)
	d.n += 1
	if OWNERK[op.k] then
		d.nm, d.on = type(op.nm) == "string" and op.nm:sub(1, 30) or d.nm, type(op.bn) == "string" and op.bn:sub(1, 20) or d.on
	end
	return d, "ok"
end
local function send(st, op, now, first)
	local res, why = "err", nil
	local ok = st.update("inv", function(old)
		local nd, r, w = E.Apply(old, op, now, first)
		res, why = r, w
		return nd
	end)
	if not ok then
		return "err"
	end
	return res, why
end

-- web exiHold
local function holdAdd(s, sym, q, p)
	s.mkt = type(s.mkt) == "table" and s.mkt or { hold = {}, realized = 0 }
	s.mkt.hold = s.mkt.hold or {}
	local h = s.mkt.hold[sym] or { q = 0, avg = 0 }
	h.avg = (num(h.avg) * num(h.q) + p * q) / (num(h.q) + q)
	h.q = num(h.q) + q
	s.mkt.hold[sym] = h
end
local function holdSub(s, sym, q)
	local h = s.mkt.hold[sym]
	h.q -= q
	if h.q < 1e-9 then
		s.mkt.hold[sym] = nil
	end
end
local function exbAdd(s, sym, q)
	local v = num(s.exb[sym]) + q
	s.exb[sym] = v > 1e-9 and v or nil
	s.exbp = 1
end
-- take what the trade costs (before the save), undo it, or give what it brings
local function take(s, op)
	if op.k == "buy" or op.k == "stock" then
		s.cash -= op.c
	elseif op.k == "sell" then
		holdSub(s, op.s, op.q)
		exbAdd(s, op.s, -op.q)
	elseif op.k == "movein" then
		holdSub(s, op.s, op.q)
	end
end
local function untake(s, op)
	if op.k == "buy" or op.k == "stock" then
		s.cash += op.c
	elseif op.k == "sell" or op.k == "movein" then
		holdAdd(s, op.s, op.q, num(op.avg))
		if op.k == "sell" then
			exbAdd(s, op.s, op.q)
		end
	end
end
local function fillOf(op)
	local v = op.p * op.q
	return { id = op.id, to = op.o, by = op.by, bn = op.bn, s = op.s, q = op.q, amt = math.min(E.AMTMAX, math.floor(v * E.EXFEE + 0.5)), pr = (op.k == "sell" and -1 or 1) * math.min(E.AMTMAX, math.floor(v + 0.5)), t = op.t }
end
local function give(s, op, nofill)
	if op.k == "buy" then
		holdAdd(s, op.s, op.q, op.p)
		if not op.dev then -- web mktBuyLog
			local m = s.mkt
			local d = os.date("!%j")
			if not m.bd or m.bd.d ~= d then
				m.bd = { d = d, s = {} }
			end
			m.bd.s[op.s] = (m.bd.s[op.s] or 0) + op.p * op.q
		end
		exbAdd(s, op.s, op.q)
	elseif op.k == "sell" then
		s.cash += op.v
		s.mkt = type(s.mkt) == "table" and s.mkt or { hold = {}, realized = 0 }
		s.mkt.realized = num(s.mkt.realized) + (op.p - num(op.avg)) * op.q
	elseif op.k == "unstock" then
		holdAdd(s, op.s, op.q, op.p)
	end
	if (op.k == "buy" or op.k == "sell") and not nofill then
		s.exo[op.id] = fillOf(op)
	end
end
local function done(op)
	if op.k == "buy" then
		return ("Bought %s %s from the exchange"):format(fq(op.q), op.s)
	elseif op.k == "sell" then
		return ("Sold %s %s to the exchange for %s"):format(fq(op.q), op.s, money(op.v))
	elseif op.k == "stock" then
		return ("Stocked %s %s on the exchange for %s"):format(fq(op.q), op.s, money(op.c))
	elseif op.k == "movein" then
		return ("Moved %s %s from your portfolio into the exchange"):format(fq(op.q), op.s)
	end
	return ("Moved %s %s from the exchange into your portfolio"):format(fq(op.q), op.s)
end
-- a trade the ledger can no longer vouch for: never hand back what may already be on the exchange (no shares or cash made twice).
-- buy -> refunded; unstock -> nothing; sell -> paid (the game pays sellers), no fill; stock / move-in -> counted as stocked
function E.Expire(s, op)
	if op.k == "buy" then
		untake(s, op)
		return ("Your exchange buy of %s %s timed out: refunded %s"):format(fq(op.q), op.s, money(op.c))
	elseif op.k == "sell" then
		give(s, op, true)
		return ("Your exchange sale of %s %s was settled: %s"):format(fq(op.q), op.s, money(op.v))
	elseif op.k == "unstock" then
		return ("Your unstock of %s %s timed out. Try again"):format(fq(op.q), op.s)
	end
	return done(op)
end

-- settle one open trade (send its id again); returns "ok" | "no" | "err", message
local function settle(s, ctx, st, op, first)
	local res, why = send(st, op, ctx.now, first)
	if res == "ok" or res == "dup" then
		s.exq[op.id] = nil
		give(s, op)
		return "ok", done(op)
	elseif res == "no" then
		s.exq[op.id] = nil
		untake(s, op)
		return "no", why
	elseif res == "exp" then
		s.exq[op.id] = nil
		return "ok", E.Expire(s, op)
	end
	return "err"
end

-- deliver one entry to the owner's inbox (Online.Deliver, with this inbox's own cap)
function E.Deliver(st, e)
	local res = "err"
	local ok = st.qupdate(e.to, function(old)
		local box = type(old) == "table" and old or {}
		box.q = type(box.q) == "table" and box.q or {}
		box.done = type(box.done) == "table" and box.done or {}
		if box.done[e.id] then
			res = "ok"
			return nil
		end
		for _, x in ipairs(box.q) do
			if type(x) == "table" and x.id == e.id then
				res = "ok"
				return nil
			end
		end
		if #box.q >= E.QMAX then
			res = "full"
			return nil
		end
		local c = table.clone(e)
		c.u = nil
		table.insert(box.q, c)
		res = "ok"
		return box
	end)
	return ok and res or "err"
end
-- deliver the outbox; entries made outside a save-first step (u = 1) are saved first
local function flush(s, ctx, st)
	if not next(s.exo) then
		return
	end
	local uns = false
	for _, e in pairs(s.exo) do
		if e.u then
			uns = true
		end
	end
	if uns then
		if not ctx.save() then
			return
		end
		for _, e in pairs(s.exo) do
			e.u = nil
		end
	end
	local ids = {}
	for id in pairs(s.exo) do
		table.insert(ids, id)
	end
	for _, id in ipairs(ids) do
		local e = s.exo[id]
		if type(e) ~= "table" or not tonumber(e.to) then
			s.exo[id] = nil
		elseif E.Deliver(st, e) == "ok" then
			s.exo[id] = nil
		end
	end
end
-- publish my exchange account (web exiAcctPub: exacct/{uid} {name, h}) so the owner can list it
local function pubAcct(s, ctx, st)
	if not s.exbp then
		return
	end
	local h = {}
	for k, v in pairs(s.exb) do
		if v > 0 then
			h[k] = v
		end
	end
	local key = tostring(ctx.uid)
	local ok = st.update("acct", function(old)
		local d = type(old) == "table" and old or {}
		d.a = type(d.a) == "table" and d.a or {}
		if next(h) then
			d.a[key] = { n = string.sub(tostring(ctx.name or "Player"), 1, 20), h = h, t = ctx.now }
		else
			d.a[key] = nil
		end
		local all = {}
		for k, v in pairs(d.a) do
			table.insert(all, { k, type(v) == "table" and num(v.t) or 0 })
		end
		if #all > E.ACCTMAX then
			table.sort(all, function(x, y)
				return x[2] > y[2]
			end)
			for i = E.ACCTMAX + 1, #all do
				d.a[all[i][1]] = nil
			end
		end
		return d
	end)
	if ok then
		s.exbp = nil
	end
end

-- web exiDo: kind = "buy" | "sell" (players) | "stock" | "movein" | "unstock" (owner); amt = shares (coins: up to 6 decimals)
function E.Trade(s, ctx, st, kind, sym, amt)
	E.S(s)
	if ctx.syncing then
		return false, E.SYNC
	end
	if E.busy[ctx.uid] then
		return false, "An exchange trade is already going through"
	end
	return guarded(E.busy, ctx.uid, E._trade, s, ctx, st, kind, sym, amt)
end
function E._trade(s, ctx, st, kind, sym, amt)
	local a = type(sym) == "string" and Market.ByS[sym]
	if not a then
		return false, "Pick a stock"
	end
	if not (kind == "buy" or kind == "sell" or OWNERK[kind]) then
		return false, "Unknown action"
	end
	local q = E.Round(a, amt)
	if not (q > 0) then
		return false, a.t == "c" and "Enter an amount above 0" or "Enter a whole number of shares"
	end
	if not ctx.owner or ctx.owner == 0 then
		return false, "No one owns the exchange yet"
	end
	local own = E.IsOwner(s, ctx.owner, ctx.uid)
	if not own and ctx.owner == ctx.uid then
		return false, "Open your exchange to stock it"
	end
	if own and not OWNERK[kind] then
		return false, "It's your exchange: use Stock up, Move my shares in or Unstock"
	elseif not own and OWNERK[kind] then
		return false, "Only the exchange owner can stock the exchange"
	end
	local p = ctx.px(sym)
	if not (finite(p) and p > 0) then
		return false, ("%s has no market price yet"):format(sym)
	end
	-- one open trade a player: settle the last one first
	for _, op in pairs(s.exq) do
		if type(op) ~= "table" or not op.id then
			s.exq = {}
			break
		end
		local r, msg = settle(s, ctx, st, op)
		if r == "err" then
			return false, "Your last exchange trade is still going through. Try again in a moment"
		end
		ctx.save()
		if msg then
			table.insert(E.pending(s), msg)
		end
	end
	if count(s.exo) >= E.OUTMAX then
		flush(s, ctx, st)
		if count(s.exo) >= E.OUTMAX then
			return false, "Your last exchange trades are still being sent to the owner. Try again in a minute"
		end
	end
	local hold = (s.mkt and s.mkt.hold) or {}
	local h = hold[sym]
	local note = ""
	local op = { k = kind, s = sym, p = p }
	if (kind == "buy" or kind == "sell") and not ctx.dev and p * q > Market.CAP then
		return false, ("Trade limit is %s per trade"):format(money(Market.CAP)) -- web mktCapErr
	end
	if kind == "buy" then
		local room, why = Market.Room(s, sym, ctx.pxAll or {}, ctx.dev) -- web mktBuyFit
		if p * q > room then
			local n = E.Round(a, room / p)
			if not (n > 0) then
				return false, why
			end
			note = ("%s: buying %s instead. "):format(why, fq(n))
			q = n
		end
		op.c = p * q * (1 + E.EXFEE)
		if s.cash < op.c then
			return false, ("Need %s"):format(money(op.c))
		end
		local have = ctx.stock and ctx.stock(sym)
		if have and have < q - 1e-9 then
			return false, ("The exchange only has %s %s"):format(fq(have), sym)
		end
		op.dev = ctx.dev or nil
	elseif kind == "sell" then
		if not h or num(h.q) < q - 1e-9 then
			return false, ("You own %s %s"):format(h and fq(h.q) or "0", sym)
		end
		local sb = E.Sellable(s, sym)
		if sb < q - 1e-9 then
			return false, sb > 0 and ("You can only sell back the %s %s you bought from this exchange"):format(fq(sb), sym) or "You can only sell the exchange shares you bought from it"
		end
		op.v = p * q * (1 - E.EXFEE)
		op.avg = num(h.avg)
	elseif kind == "stock" then
		op.c = p * q -- owner stock-up pays no exchange fee
		if s.cash < op.c then
			return false, ("Need %s"):format(money(op.c))
		end
	elseif kind == "movein" then
		if not h or num(h.q) < q - 1e-9 then
			return false, ("You own %s %s"):format(h and fq(h.q) or "0", sym)
		end
		op.avg = num(h.avg)
	else -- unstock
		local have = ctx.stock and ctx.stock(sym)
		if have and have < q - 1e-9 then
			return false, ("The exchange only has %s %s"):format(fq(have), sym)
		end
	end
	op.q = q
	op.id, op.o, op.by, op.t = ctx.id(), ctx.owner, ctx.uid, ctx.now
	op.bn = string.sub(tostring(ctx.name or "Player"), 1, 20)
	if own then
		op.oat, op.nm = num(s.exch.at), tostring(s.exch.name)
	end
	-- 1. take and keep the trade in the save; stop and undo if the save fails
	take(s, op)
	s.exq[op.id] = op
	local okS, saved = pcall(ctx.save)
	if not (okS and saved) then
		s.exq[op.id] = nil
		untake(s, op)
		return false, "The exchange trade didn't go through (your game couldn't be saved). Try again in a moment"
	end
	-- 2. the stock doc (first send; every later settle of this id is a retry)
	local r, msg = settle(s, ctx, st, op, true)
	if r == "err" then
		return true, note .. "Your exchange trade is on its way (the exchange is slow right now)"
	end
	ctx.save()
	if r == "no" then
		return false, msg
	end
	-- 3. the owner's fill, and my published account
	flush(s, ctx, st)
	pubAcct(s, ctx, st)
	return true, note .. msg
end
-- log lines from trades settled inside an action (shown by the next sweep)
function E.pending(s)
	s.exlg = type(s.exlg) == "table" and s.exlg or {}
	return s.exlg
end

-- web exiPool: owner withdraws from / deposits into the account pool
function E.Pool(s, ctx, kind, amt)
	E.S(s)
	if not E.IsOwner(s, ctx.owner, ctx.uid) then
		return false, "You don't own the exchange"
	end
	local v = math.floor(num(amt) + 0.5)
	if not (v > 0) then
		return false, "Enter an amount above 0"
	end
	if kind == "dep" then
		if s.cash < v then
			return false, ("Need %s"):format(money(v))
		end
		s.cash -= v
		s.expool += v
		return true, ("Deposited %s into the exchange accounts"):format(money(v))
	elseif kind == "wd" then
		if s.expool < v then
			return false, ("The accounts only hold %s"):format(money(math.max(0, s.expool)))
		end
		s.expool -= v
		s.cash += v
		return true, ("Withdrew %s from the exchange accounts"):format(money(v))
	end
	return false, "Unknown action"
end

-- world_nyse UpdateAsync transforms (Main.server.lua NYSE.claim / NYSE.release; web exClaim). Claim: only while no one owns it
-- (0 / missing) or uid already does -> uid; otherwise nil (no write) and the current owner. Release: back to 0 only if uid holds it.
-- world_nyse holds the owner's UserId (a number), or while a sale offer is open (web world/nyse {uid, name, own, to, toName, price})
-- the offer record {u = owner, to = buyer, tn = buyer's name, p = price, id, t, nm = exchange name, on = owner's name}.
-- NyseOf(v) -> owner (0 = nobody), offer or nil
function E.NyseOf(v)
	if type(v) == "table" then
		local u = math.floor(num(v.u))
		local o = nil
		if u > 0 and math.floor(num(v.to)) > 0 and math.floor(num(v.p)) >= 1 and type(v.id) == "string" then
			o = { u = u, to = math.floor(num(v.to)), tn = string.sub(tostring(v.tn or "Player"), 1, 20), p = math.floor(num(v.p)), id = v.id, t = num(v.t), nm = string.sub(tostring(v.nm or "Stock exchange"), 1, 30), on = string.sub(tostring(v.on or "Player"), 1, 20) }
		end
		return math.max(0, u), o
	end
	return math.max(0, math.floor(num(v))), nil
end
function E.NyseClaim(old, uid)
	local o = E.NyseOf(old)
	if o > 0 and o ~= uid then
		return nil, o
	end
	if o == uid and type(old) == "table" then
		return old, nil -- already mine with an open offer: keep it
	end
	return uid, nil
end
function E.NyseRelease(old, uid)
	if E.NyseOf(old) == uid then
		return 0
	end
	return nil
end

-------------------------------------------------------------------------------------------------------------------------------
-- Selling the exchange (web exOffer / exUnoffer / exAccept / exPaid). The owner offers it to one named player at a price; that player
-- pays and takes world_nyse over in ONE atomic UpdateAsync that checks the offer is still the one they saw (same id and price, still
-- to them, seller still the owner). Web has no time limit on an offer: it lasts until the owner withdraws it, replaces it with a new
-- one, or the exchange changes hands.
-- Buyer (save-first, like Send Money): cash taken and s.exbuy = {id, from, p, nm, on, t} saved BEFORE the world_nyse write (undone if
-- the save fails). Then the write: "ok" (or "dup": world_nyse already names me, a retry after a lost answer or crash) -> the exchange
-- is mine (fresh s.exch like web exAccept: mgr 0, account 0) and the payment {k = "sale", id = offer id, amt = price} goes to my outbox
-- s.exo, delivered to the seller's inbox "f<seller>" (idempotent by id); "no" (offer changed or gone) -> refunded; DataStore error ->
-- s.exbuy stays and every sweep retries the same offer id. No other exchange purchase while s.exbuy is open.
-- Seller: their server sees world_nyse name someone else (Main.server.lua): the exchange account and the pool come back (E.Lost, as
-- for any lost exchange) and s.exoff keeps the seller's sweep collecting "sale" entries from their inbox, each credited to cash once
-- (s.exfd + inbox tombstones, like fills). Shares still stocked on the exchange are not part of the sale: the new owner starts with an
-- empty stock (web exiListen resets world/exinv), so the seller should unstock first (the Exchange app says so). Buyers' exchange
-- accounts (s.exb) stay with them and sell back to the new owner, like any change of owner.
-- ny(fn) -> ok: one UpdateAsync on world_nyse (fn(old) -> new value or nil = no write).
E.SALEMAX = 1e15
E.EXOFFWAIT = 2 * E.KEEP -- an ex-owner's sweep keeps looking for the sale payment this long (wall clock and days played, see Sweep)
E.EXOFFDAYS = E.EXOFFWAIT // 86400 -- ...counted as days on which the ex-owner played (a sweep ran), not just days passed
function E.NyseOffer(old, uid, rec)
	if E.NyseOf(old) ~= uid then
		return nil
	end
	local r = table.clone(rec)
	r.u = uid
	return r
end
function E.NyseUnoffer(old, uid)
	local o, of = E.NyseOf(old)
	if o ~= uid or not of then
		return nil
	end
	return uid
end
-- o = the offer the buyer accepted {u, id, p}. Returns new value (or nil), "ok" | "dup" | "no"
function E.NyseAccept(old, buyer, o)
	local ow, of = E.NyseOf(old)
	if ow == buyer then
		return nil, "dup"
	end
	if not of or of.to ~= buyer or of.id ~= o.id or of.p ~= o.p or ow ~= o.u then
		return nil, "no"
	end
	return buyer, "ok"
end

-- owner: offer the exchange to player `to` (UserId, name tn) for `price`. toCash = their cash when they play in this server (nil
-- otherwise: checked when they accept, like web)
function E.Offer(s, ctx, ny, to, tn, price, toCash)
	E.S(s)
	if ctx.syncing then
		return false, E.SYNC
	end
	if not E.IsOwner(s, ctx.owner, ctx.uid) then
		return false, "Sign in to sell your exchange"
	end
	to = math.floor(num(to))
	if not (to > 0) then
		return false, "Pick a player to sell to"
	end
	if to == ctx.uid then
		return false, "Pick another player to sell to"
	end
	price = math.floor(num(price))
	if not (price >= 1) then
		return false, "Enter a price above 0"
	end
	price = math.min(E.SALEMAX, price)
	tn = string.sub(tostring(tn or "Tycoon"), 1, 20)
	if toCash ~= nil and num(toCash) < price then
		return false, ("%s can't afford %s"):format(tn, money(price))
	end
	local rec = { to = to, tn = tn, p = price, id = ctx.id(), t = ctx.now, nm = string.sub(tostring(s.exch.name), 1, 30), on = string.sub(tostring(ctx.name or "Tycoon"), 1, 20) }
	local res = "no"
	local ok = ny(function(old)
		local v = E.NyseOffer(old, ctx.uid, rec)
		res = v and "ok" or "no"
		return v
	end)
	if not ok then
		return false, "Couldn't send the offer: try again in a moment"
	elseif res ~= "ok" then
		return false, "You don't own the exchange any more"
	end
	s.exoff = { id = rec.id, to = to, tn = tn, p = price, t = ctx.now }
	return true, ("🏛 Offered %s to %s for %s"):format(s.exch.name, tn, money(price)), rec
end
function E.Unoffer(s, ctx, ny)
	E.S(s)
	if not E.IsOwner(s, ctx.owner, ctx.uid) then
		return false, "You don't own the exchange"
	end
	local res = "none"
	local ok = ny(function(old)
		local o, of = E.NyseOf(old)
		res = o ~= ctx.uid and "gone" or of and "ok" or "none"
		return E.NyseUnoffer(old, ctx.uid)
	end)
	if not ok then
		return false, "Couldn't withdraw: try again in a moment"
	elseif res == "gone" then
		return false, "Too late: the offer was already accepted" -- s.exoff stays: the payment is on its way
	end
	s.exoff = nil
	return true, "Offer withdrawn"
end
-- the buyer's world_nyse step (first try and every retry); returns "ok" | "no" | "err", message
local function buyStep(s, ctx, ny)
	local b = s.exbuy
	local res = "err"
	local ok = ny(function(old)
		local v, r = E.NyseAccept(old, ctx.uid, { u = b.from, id = b.id, p = b.p })
		res = r
		return v
	end)
	if not ok then
		return "err"
	end
	if res == "ok" or res == "dup" then
		s.exbuy = nil
		s.exch = { name = b.nm, at = ctx.now, mgr = 0, cap = 0, tot = 0, t = ctx.now }
		s.exo[b.id] = { id = b.id, to = b.from, k = "sale", by = ctx.uid, bn = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), amt = b.p, nm = b.nm, t = ctx.now, u = 1 }
		ctx.save()
		return "ok", ("🏛 You bought %s for %s"):format(b.nm, money(b.p))
	end
	s.exbuy = nil
	s.cash += b.p
	ctx.save()
	return "no", ("The offer changed, check it again: %s refunded"):format(money(b.p))
end
-- buyer: accept the offer o (as this server last read world_nyse) after checking it is the one the player saw (id, price)
function E.Accept(s, ctx, ny, o, id, price)
	E.S(s)
	if ctx.syncing then
		return false, E.SYNC
	end
	if type(s.exbuy) == "table" then
		return false, "Your exchange purchase is still going through"
	end
	if type(o) ~= "table" or o.to ~= ctx.uid then
		return false, "There is no offer for you"
	end
	if (id ~= nil and id ~= o.id) or (price ~= nil and num(price) ~= o.p) then
		return false, "The offer changed, check it again"
	end
	if Exchange.Own(s) then
		return false, "You already own a stock exchange"
	end
	if num(s.cash) < o.p then
		return false, ("You need %s in cash"):format(money(o.p))
	end
	if E.busy[ctx.uid] then
		return false, E.SYNC
	end
	return guarded(E.busy, ctx.uid, function()
		s.cash -= o.p
		s.exbuy = { id = o.id, from = o.u, p = o.p, nm = o.nm, on = o.on, t = ctx.now }
		if not ctx.save() then
			s.cash += o.p
			s.exbuy = nil
			return false, "Couldn't save your game, try again"
		end
		local r, msg = buyStep(s, ctx, ny)
		if r == "err" then
			return true, ("Paying %s for %s: it goes through as soon as the exchange answers"):format(money(o.p), o.nm)
		end
		return r == "ok", msg
	end)
end

-- the owner lost the exchange (another player owns world_nyse): the account pool goes back to their cash once, like the exchange
-- account (s.exch.cap). Only what the pool held comes back (a negative pool is written off, never charged); the pool is closed
-- (0). Returns the amount refunded. Buyers keep their s.exb: they can sell those shares back to the new owner's exchange (paid by
-- the game, as every sell-back) or sell them on the game market.
function E.Lost(s, now)
	E.S(s)
	local v = math.max(0, math.floor(s.expool))
	s.expool = 0
	s.cash = num(s.cash) + v
	-- the exchange was most likely sold: keep collecting the sale payment from my inbox for a while (it may arrive later, when the
	-- buyer's server delivers it), even if this save never recorded the offer
	s.exoff = s.exoff or {}
	s.exoff.w = num(now) > 0 and num(now) or num(s.exoff.w)
	s.exoff.dp, s.exoff.ld, s.exoff.ec = 0, nil, 0 -- days present, last day seen, empty inbox reads (the wait starts again)
	return v
end

-- the tick saw world_nyse name another owner. One stale read must never take the exchange away: l = what this server noted at the
-- first sighting ({t, rn = the start sequence then} or nil), clock = os.clock(), rn = the start sequence of the newest fresh view
-- kept (NyseSeen: a write, or a UseCache = false read), so only a fresh view started after the first sighting confirms.
-- Returns "first" (note {t, rn} and re-read now), "wait", "retry" (5 s on and still no newer view: re-read once more) or "lost"
-- (a second, newer view >= 5 s later agrees). always = no DataStore (one server, nothing to re-read).
function E.LostCheck(l, clock, rn, always)
	if type(l) ~= "table" then
		return "first"
	elseif clock - num(l.t) < 5 then
		return "wait"
	elseif rn > num(l.rn) or always then
		return "lost"
	elseif not l.re then
		return "retry"
	end
	return "wait"
end

-- a world_nyse view finished: rn = start sequence of the newest fresh view so far, my = this view's start sequence. Only a fresh view
-- (a write, or a GetAsync with UseCache = false) counts; a cached read may be old, so rn stays.
function E.NyseSeen(rn, my, fresh)
	rn = num(rn)
	if fresh and finite(my) and my > rn then
		return my
	end
	return rn
end

-- offer target by name (web exOffer toName): here = {{uid, name, dn (display name), cash}} the other players in this server,
-- look(name) -> uid, user name (any Roblox user) or nil. An exact user name here wins; a display name counts only when exactly one
-- player here has it and it isn't someone else's user name; otherwise the exact user name is asked for. Returns {uid, name, cash?}
-- (cash only for a player here) or nil, message.
function E.PickTo(here, x, look)
	local want = string.lower(tostring(x))
	local dn = {}
	for _, c in ipairs(here) do
		if string.lower(tostring(c.name)) == want then
			return c
		elseif string.lower(tostring(c.dn or "")) == want then
			table.insert(dn, c)
		end
	end
	if #dn > 1 then
		return nil, ("%d players here go by %s: type the exact user name of the one you mean"):format(#dn, x)
	end
	local uid, nm = look(x)
	if dn[1] then
		if uid and uid ~= dn[1].uid then
			return nil, ("%s is %s's display name and another player's user name: type the exact user name"):format(x, dn[1].name)
		end
		return dn[1]
	end
	if not uid then
		return nil, "No player called " .. x
	end
	return { uid = uid, name = nm or x }
end

-- owner: credit the fills and commissions in my inbox once (web exiCollect / exCollect), save, then tombstone them.
-- s.exfd only guards ids still in the inbox queue (credited, tombstone not written yet); once an id has left the queue the
-- inbox tombstone (box.done) stops it being queued again, so s.exfd drops it. The inbox is read uncached (st.qget): a stale
-- read could miss an id that is still queued.
-- Returns read (the inbox was read), any (it held something this collect handles: with saleOnly, a sale payment)
local function collect(s, ctx, st, log, saleOnly)
	local okQ, box = st.qget(ctx.uid)
	if not okQ then
		return false, false
	end
	local q = type(box) == "table" and type(box.q) == "table" and box.q or {}
	local inq, claim, any = {}, {}, false
	local x = s.exch
	for _, e in ipairs(q) do
		if type(e) == "table" and type(e.id) == "string" then
			inq[e.id] = true
			local skip = saleOnly and e.k ~= "sale" -- not the owner any more: only the sale payment is collected; the rest stays queued
			if skip then
				-- left alone (and its s.exfd mark, if any, kept)
			elseif not s.exfd[e.id] then
				if tonumber(e.to) == ctx.uid then
					local who = string.sub(tostring(e.bn or "A player"), 1, 20)
					if e.k == "sale" then
						-- web exPaid: the buyer's payment for my exchange, to my cash
						local v = math.clamp(math.floor(num(e.amt)), 0, E.SALEMAX)
						s.cash += v
						s.exoff = nil
						table.insert(log, ("💰 %s paid %s for your stock exchange"):format(who, money(v)))
					elseif e.k == "c" then
						local v = math.clamp(math.floor(num(e.amt)), 0, E.COMMAX)
						x.cap = num(x.cap) + v
						x.tot = num(x.tot) + v
						local vol = math.clamp(math.floor(num(e.vol)), 0, E.AMTMAX)
						if e.ipo == 1 then
							-- web exCollect k "ipo": a listing fee (1% of an IPO) from another player
							E.LfeeAdd(s, ctx.now, string.sub(tostring(e.tk or "IPO"), 1, 5), v, who)
							local xd = Exchange.Day(s, ctx.now) -- web exCollect: every collected doc adds its vol and one trade to today
							if xd then
								xd.d.vol += vol
								xd.d.n += 1
							end
							if v > 0 then
								table.insert(log, ("🏛 %s listing fee added to the exchange account: %s listed %s"):format(money(v), who, string.sub(tostring(e.tk or "IPO"), 1, 5)))
							end
						else
							Exchange.Rec(s, ctx.now, vol, v)
							x.cl = type(x.cl) == "table" and x.cl or {}
							table.insert(x.cl, 1, { bn = who, amt = v, vol = vol, t = ctx.now, fu = e.fu == 1 and 1 or nil })
							while #x.cl > 8 do
								table.remove(x.cl)
							end
							if v > 0 then
								table.insert(log, ("🏛 %s commission added to the exchange account from %s"):format(money(v), who))
							end
						end
					else
						local pr = math.clamp(math.floor(num(e.pr) + 0.5), -E.AMTMAX, E.AMTMAX)
						local v = math.clamp(math.floor(num(e.amt) + 0.5), 0, math.floor(math.abs(pr) * E.EXFEE + 1))
						s.expool += pr -- the buyer's purchase money goes into (a sale comes out of) the account pool
						local bn = 0
						if pr < 0 then
							bn = math.floor(-pr * E.EXSBB + 0.5) -- the game's sell-back bonus
							s.expool += bn
							s.exbn += bn
						end
						s.cash += v
						x.sold = num(x.sold) + v
						local sym = Market.ByS[e.s] and e.s or "?"
						table.insert(log, ("🏛 %s traded %s %s on your exchange: +%s fee%s"):format(who, fq(e.q), sym, money(v), bn > 0 and (", +%s sell-back bonus to your accounts"):format(money(bn)) or ""))
					end
				end
				s.exfd[e.id] = ctx.now
			end
			if not skip then
				claim[e.id] = true
				any = true
			end
		end
	end
	if any and ctx.save() then
		local left
		local okU = st.qupdate(ctx.uid, function(old)
			left = {}
			local b = type(old) == "table" and old or {}
			local keep = {}
			b.done = type(b.done) == "table" and b.done or {}
			for _, e in ipairs(type(b.q) == "table" and b.q or {}) do
				if type(e) == "table" and type(e.id) == "string" and claim[e.id] then
					b.done[e.id] = ctx.now
				elseif type(e) == "table" and type(e.id) == "string" then
					table.insert(keep, e)
					left[e.id] = true
				end
			end
			b.q = keep
			local all = {}
			for id, t in pairs(b.done) do
				if ctx.now - num(t) > E.KEEP * 2 then
					b.done[id] = nil
				else
					table.insert(all, { id, num(t) })
				end
			end
			if #all > E.DONEMAX then
				table.sort(all, function(p1, p2)
					return p1[2] > p2[2]
				end)
				for i = E.DONEMAX + 1, #all do
					b.done[all[i][1]] = nil
				end
			end
			return b
		end)
		if okU and left then
			inq = left
		end
	end
	if saleOnly and not any then
		return true, false
	end
	for id in pairs(s.exfd) do
		if not inq[id] then
			s.exfd[id] = nil
		end
	end
	E.FdCap(s.exfd)
	return true, any
end

-- every 30 s (and on join after the join window): settle my open trade, send waiting fills, publish my account, and as owner
-- collect my fills. ctx.join = first sweep since joining: a non-owner reads the inbox once for a late sale payment; ctx.jd is set
-- true once the inbox was read this sweep (owner collect, sale wait or that join check). Returns log lines.
function E.Sweep(s, ctx, st)
	E.S(s)
	local log = {}
	if ctx.syncing or E.busy[ctx.uid] then
		return log
	end
	return guarded(E.busy, ctx.uid, function()
		for _, line in ipairs(E.pending(s)) do
			table.insert(log, line)
		end
		s.exlg = nil
		-- my exchange purchase whose world_nyse answer was lost: retry the same offer id
		if type(s.exbuy) == "table" and st.ny then
			local r, msg = buyStep(s, ctx, st.ny)
			if r ~= "err" then
				table.insert(log, msg)
			end
		end
		local any = false
		for id, op in pairs(s.exq) do
			if type(op) ~= "table" or op.id ~= id then
				s.exq[id] = nil
			else
				local r, msg = settle(s, ctx, st, op)
				if r ~= "err" then
					any = true
					table.insert(log, r == "no" and ("Your exchange trade didn't go through: %s"):format(tostring(msg)) or msg)
				end
			end
		end
		if any then
			ctx.save()
		end
		E.ListFee(s, ctx)
		flush(s, ctx, st)
		pubAcct(s, ctx, st)
		if E.IsOwner(s, ctx.owner, ctx.uid) then
			local read = collect(s, ctx, st, log)
			ctx.jd = read
		elseif type(s.exoff) == "table" then
			-- ex-owner waiting for the sale payment: always look first (a seller back after a long break still gets paid), and stop
			-- looking only after EXOFFWAIT on the clock AND EXOFFDAYS days played since the wait began AND an empty inbox read
			local read, got = collect(s, ctx, st, log, true)
			local o = s.exoff
			if type(o) == "table" then
				local day = math.floor(num(ctx.now) / 86400)
				if num(o.ld) ~= day then
					o.ld, o.dp = day, num(o.dp) + 1
				end
				if read and not got then
					o.ec = num(o.ec) + 1
				end
				if ctx.now - num(o.w or o.t) > E.EXOFFWAIT and num(o.dp) >= E.EXOFFDAYS and num(o.ec) >= 1 then
					s.exoff = nil
				end
			end
			ctx.jd = read
		elseif ctx.join then
			-- first sweep since joining (ctx.join), not the owner, no s.exoff: a sale payment delivered after the wait above ended
			-- would otherwise never be collected, so read the inbox once for "sale" entries (credited once, s.exfd / tombstones)
			local read = collect(s, ctx, st, log, true)
			ctx.jd = read -- the caller stops asking once a join collect read the inbox
		end
		return log
	end)
end
-- does this player need a sweep (open trade, waiting fills, unpublished account, they own the exchange, or join = the one sale
-- payment check after joining is still to do)?
function E.Due(s, owner, uid, join)
	return type(s) == "table" and (join == true or (type(s.exq) == "table" and next(s.exq) ~= nil) or (type(s.exo) == "table" and next(s.exo) ~= nil) or s.exbp ~= nil or (type(s.exlg) == "table" and #s.exlg > 0) or (type(s.exlf) == "table" and #s.exlf > 0) or type(s.exbuy) == "table" or type(s.exoff) == "table" or E.IsOwner(s, owner, uid))
end

-- web exiOwed: every account's shares at today's prices
function E.Owed(accts, px)
	local t = 0
	for _, a in ipairs(accts or {}) do
		for k, q in pairs(type(a.h) == "table" and a.h or {}) do
			if Market.ByS[k] and num(px[k]) > 0 then
				t += num(px[k]) * num(q)
			end
		end
	end
	return t
end
-- the published accounts as a list (web exiAcctSub: everyone else's non-empty accounts)
function E.Accts(doc, me)
	local out = {}
	local a = type(doc) == "table" and type(doc.a) == "table" and doc.a or {}
	for k, v in pairs(a) do
		if tostring(k) ~= tostring(me) and type(v) == "table" and type(v.h) == "table" and next(v.h) then
			local h = {}
			for sym, q in pairs(v.h) do
				if Market.ByS[sym] and num(q) > 0 then
					h[sym] = num(q)
				end
			end
			if next(h) then
				table.insert(out, { n = string.sub(tostring(v.n or "Player"), 1, 20), h = h })
			end
		end
	end
	table.sort(out, function(x, y)
		return x.n < y.n
	end)
	return out
end

-------------------------------------------------------------------------------------------------------------------------------
-- Phone Exchange app: the exchange stock (web exiHtml + exiAcctHtml + exiAmtTxt) and "Where your trades go" (exApp / exViaHtml).
-- Client side only shows and sends; every rule above runs on the server. Data: ReplicatedStorage attributes ExInv (JSON
-- {u = owner, nm = name, on = owner's name, i = {SYM = qty}}) and ExAcct (JSON list of {n, h}, from the owner's server).
local function esc(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function attr(name, def)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(name) or def)
	end)
	return ok and type(v) == "table" and v or {}
end
function E.Board()
	local b = attr("ExInv", "{}")
	b.i = type(b.i) == "table" and b.i or {}
	return b
end
-- web exiAmtTxt
function E.AmtTxt(own, a, q, p)
	if not a or not (q > 0) then
		return own and "Stock up buys new shares at the market price (no fee). Move my shares in moves shares you own into the exchange (no fee). Unstock moves exchange shares back into your portfolio." or "Pick an asset, type an amount, then buy or sell."
	end
	if own then
		return ("Stock up costs %s (no fee) · moving shares in or out is free"):format(money(p * q))
	end
	return ("Buy costs %s · sell pays %s (fee %s%%)"):format(money(p * q * (1 + E.EXFEE)), money(p * q * (1 - E.EXFEE)), tostring(E.EXFEE * 100))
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
local function parseAmt(str)
	return num((tostring(str or ""):gsub(",", ""):gsub("^%s+", ""):gsub("%s+$", "")))
end

-- the open sale offer as the server last saw world_nyse (ReplicatedStorage.NyseOffer), or nil
function E.OfferSeen()
	local o = attr("NyseOffer", "{}")
	if type(o.id) ~= "string" or not (num(o.p) >= 1) or not (num(o.to) > 0) then
		return nil
	end
	return o
end
-- web exApp "Sale offer" / "Sell your exchange" (owner) and the buyer's "offers it to you ... Buy for $X" (exAccept)
function E.SaleUI(body, kit, nx, own, owner)
	local s, T, U = kit.state, kit.T, E.ui
	local of = E.OfferSeen()
	if own then
		if of and num(of.u) == kit.uid then
			kit.section(body, "Sale offer", nx())
			kit.text(body, ("Offered to <b>%s</b> for <b>%s</b>. You get paid when they accept."):format(esc(of.tn or "a player"), kit.money(num(of.p))), 12, T.ink, kit.SANS, nx())
			kit.pill(kit.buttons(body, nx()), "Withdraw offer", "ghost", function()
				kit.act("exstk", "unoffer")
			end)
		else
			kit.section(body, "Sell your exchange", nx())
			kit.text(body, "Offer it to one player at your price. They pay you in cash and take it over. Unstock your shares first: the new owner starts with an empty stock, and the exchange account and the account pool come back to you.", 12, T.muted, kit.SANS, nx())
			box(kit, body, nx(), "Player name", U.stn or "", function(v)
				U.stn = v
			end)
			local others = {}
			local okP, Pl = pcall(function()
				return game:GetService("Players")
			end)
			for _, p in ipairs(okP and Pl:GetPlayers() or {}) do
				if p.UserId ~= kit.uid then
					table.insert(others, p.Name)
				end
			end
			table.sort(others)
			if #others > 0 then
				local pr = kit.buttons(body, nx())
				for i, nm in ipairs(others) do
					if i > 6 then
						break
					end
					kit.pill(pr, nm, U.stn == nm and "chipOn" or "chip", function()
						U.stn = nm
						kit.repaint()
					end)
				end
			end
			box(kit, body, nx(), "Price in $", U.spx or "", function(v)
				U.spx = v
			end)
			kit.pill(kit.buttons(body, nx()), "Send offer", "solid", function()
				kit.act("exstk", "offer", tostring(U.stn or ""), parseAmt(U.spx))
			end)
		end
	elseif type(s.exbuy) == "table" then
		kit.section(body, "Buying the exchange", nx())
		kit.text(body, ("Paying %s for %s: it goes through as soon as the exchange answers."):format(kit.money(num(s.exbuy.p)), esc(s.exbuy.nm or "the exchange")), 12, T.ink, kit.SANS, nx())
	elseif of and num(of.to) == kit.uid and owner then
		kit.section(body, "Offer for you", nx())
		kit.text(body, ("<b>%s</b> offers %s to you for <b>%s</b>."):format(esc(of.on or "The owner"), esc(of.nm or "the exchange"), kit.money(num(of.p))), 12, Color3.fromHex("fde68a"), kit.SANS, nx())
		local id, p = of.id, num(of.p)
		local b = kit.pill(kit.buttons(body, nx()), "Buy for " .. kit.money(p), num(s.cash) >= p and "solid" or "ghost", function()
			kit.act("exstk", "accept", id, p)
		end)
		if num(s.cash) < p and b then
			b.AutoButtonColor = false
		end
	end
end

function E.UI(body, kit, order)
	local s, T, U = kit.state, kit.T, E.ui
	local n = order or 10
	local function nx()
		n += 1
		return n
	end
	local owner = kit.owner ~= 0 and kit.owner or nil
	local own = E.IsOwner(s, owner, kit.uid)
	E.SaleUI(body, kit, nx, own, owner)
	local bd = E.Board()
	local inv = owner and tonumber(bd.u) == owner and bd.i or {}
	local px = kit.px
	local hold = (s.mkt and s.mkt.hold) or {}
	local exName = own and s.exch.name or (type(bd.nm) == "string" and bd.nm) or "Stock exchange"
	kit.section(body, "Exchange stock", nx())
	if not owner then
		kit.text(body, "No one owns the stock exchange yet. Open it in New York to stock it.", 12, T.muted, kit.SANS, nx())
	else
		local tot, held = 0, 0
		for _, a in ipairs(Market.ASSETS) do
			local q = num(inv[a.s])
			if q > 0 then
				tot += q * num(px[a.s])
				held += 1
			end
		end
		kit.text(body, ("🏛 <b>%s</b>"):format(esc(exName)), 14, T.ink, kit.BOLD, nx())
		kit.text(body, ("Owned by %s · holding %d assets worth %s at market prices%s"):format(own and "you" or esc(type(bd.on) == "string" and bd.on or "a player"), held, kit.money(tot), own and " · players buy from this stock and sell back from their exchange account; you earn the 0.4% fee on every trade" or " · buy from what the exchange holds, or sell your shares to it, at the market price"), 12, T.muted, kit.SANS, nx())
		local any = false
		U.sel = Market.ByS[U.sel or ""] and U.sel or Market.ASSETS[1].s
		for _, a in ipairs(Market.ASSETS) do
			local q = num(inv[a.s])
			local h = hold[a.s]
			if own or q > 0 or h then
				any = true
				local r = kit.row(body, nx())
				local p = num(px[a.s])
				kit.text(r, ("<b>%s</b> %s · %s · in stock %s%s · you own %s"):format(a.s, esc(a.n), kit.money(p < 10 and math.floor(p * 1000) / 1000 or p), q > 0 and fq(q) or '<font color="#f87171">none</font>', q > 0 and (" (" .. kit.money(q * p) .. ")") or "", h and fq(h.q) or "—"), 12, T.ink, kit.MONO, 1)
				local sym = a.s
				kit.pill(kit.buttons(r, 2), U.sel == sym and "Selected" or "Trade " .. sym, U.sel == sym and "chipOn" or "chip", function()
					U.sel, U.amt, U.sm = sym, "", nil
					kit.repaint()
				end)
			end
		end
		if not any then
			kit.text(body, "The exchange has nothing in stock yet.", 12, T.muted, kit.SANS, nx())
		end
		-- the trade card
		local a = Market.ByS[U.sel]
		local p, sq, h = num(px[a.s]), num(inv[a.s]), hold[a.s]
		kit.section(body, ("%s · %s"):format(own and "Stock your exchange" or "Trade with the exchange", a.s), nx())
		local rows = { ("Price %s"):format(kit.money(p < 10 and math.floor(p * 1000) / 1000 or p)), ("Exchange has %s"):format(fq(sq)), ("You own %s"):format(h and fq(h.q) or "0") }
		if not own then
			table.insert(rows, ("Your exchange account %s"):format(kit.money(E.Sellable(s, a.s) * p)))
		end
		table.insert(rows, ("Cash %s"):format(kit.money(s.cash or 0)))
		table.insert(rows, "Exchange fee 0.4% per trade, paid to the owner")
		kit.text(body, table.concat(rows, " · "), 12, T.ink, kit.MONO, nx())
		local hint
		box(kit, body, nx(), a.t == "c" and ("Amount of " .. a.s) or "Number of shares", U.amt, function(v)
			U.amt = v
			if hint then
				hint.Text = E.AmtTxt(own, a, E.Round(a, parseAmt(v)), p)
			end
		end)
		local br = kit.buttons(body, nx())
		local function qv()
			return E.Round(a, parseAmt(U.amt))
		end
		local sym = a.s
		kit.pill(br, "Buy max", "chip", function()
			-- web exiMax: the most you can afford (buyers pay the fee and are capped by the exchange's stock)
			local k = own and 1 or (1 + E.EXFEE)
			local m = E.Round(a, math.max(0, s.cash or 0) / (p * k))
			if not own then
				m = math.min(m, E.Round(a, sq))
			end
			while m > 0 and p * m * k > (s.cash or 0) do
				m = E.Round(a, a.t == "c" and m - 1e-6 or m - 1)
			end
			U.amt = m > 0 and tostring(m) or ""
			kit.repaint()
		end)
		if own then
			kit.pill(br, "Stock up", "solid", function()
				kit.act("exstk", "stock", sym, qv())
			end)
			kit.pill(br, "Move my shares in", "ghost", function()
				kit.act("exstk", "movein", sym, qv())
			end)
			kit.pill(br, "Unstock", "ghost", function()
				kit.act("exstk", "unstock", sym, qv())
			end)
		else
			kit.pill(br, "Buy", "solid", function()
				kit.act("exstk", "buy", sym, qv())
			end)
			kit.pill(br, "Sell", "ghost", function()
				kit.act("exstk", "sell", sym, qv())
			end)
			-- web exiSellMax: first tap arms it for 5 s, second tap sells the whole sellable holding
			local all = E.Round(a, E.Sellable(s, sym))
			local armed = U.sm == sym and os.clock() - U.smT < 5
			kit.pill(br, armed and ("Tap again to sell all " .. fq(all)) or "Sell max", armed and "solid" or "ghost", function()
				if not (all > 0) then
					U.sm = nil
					kit.act("exstk", "sell", sym, 0)
					return
				end
				if not (U.sm == sym and os.clock() - U.smT < 5) then
					U.sm, U.smT = sym, os.clock()
					kit.repaint()
					return
				end
				U.sm = nil
				kit.act("exstk", "sell", sym, all)
			end)
		end
		hint = kit.text(body, E.AmtTxt(own, a, qv(), p), 12, T.muted, kit.SANS, nx())
		if own then
			-- web exiAcctHtml
			local pool = num(s.expool)
			local accts = attr("ExAcct", "[]")
			local owed = E.Owed(accts, px)
			local pct = owed > 0 and math.clamp(pool / owed * 100, 0, 100) or 100
			local col = pool >= owed and Color3.fromHex("16a34a") or pct >= 50 and Color3.fromHex("d97706") or Color3.fromHex("dc2626")
			kit.section(body, "💼 Player exchange accounts", nx())
			kit.text(body, ("Accounts hold %s · Sell-back bonuses %s · Owed back to players %s · %s %s"):format(kit.money(pool), kit.money(num(s.exbn)), kit.money(owed), pool >= owed and "Spare" or "Short by", kit.money(math.abs(pool - owed))), 12, T.ink, kit.MONO, nx())
			local bar = kit.make("Frame", { BackgroundColor3 = Color3.fromHex("94a3b8"), BackgroundTransparency = 0.8, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 10), LayoutOrder = nx() }, body)
			kit.make("UICorner", { CornerRadius = UDim.new(0, 5) }, bar)
			kit.make("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, Size = UDim2.new(pct / 100, 0, 1, 0) }, bar)
			kit.text(body, (owed > 0 and ("The accounts can pay back %d%% of what players are owed."):format(math.floor(pct + 0.5)) or "No player holds shares from your exchange yet.") .. " Players are paid when they sell back, even if the accounts are short, so keep them topped up. Each time a player sells back, you get a 50% bonus on the sale added to the accounts, which you can withdraw any time.", 12, T.muted, kit.SANS, nx())
			box(kit, body, nx(), "Amount", U.pamt, function(v)
				U.pamt = v
			end)
			local pb = kit.buttons(body, nx())
			kit.pill(pb, "Withdraw", "ghost", function()
				kit.act("exstk", "wd", parseAmt(U.pamt))
			end)
			kit.pill(pb, "Deposit", "solid", function()
				kit.act("exstk", "dep", parseAmt(U.pamt))
			end)
			for _, ac in ipairs(accts) do
				local w, hs = 0, {}
				for k, q in pairs(type(ac.h) == "table" and ac.h or {}) do
					w += num(px[k]) * num(q)
					table.insert(hs, fq(q) .. " " .. tostring(k))
				end
				table.sort(hs)
				kit.text(body, ("<b>%s</b> · %s · worth %s"):format(esc(tostring(ac.n or "Player")), esc(table.concat(hs, ", ")), kit.money(w)), 12, T.ink, kit.SANS, nx())
			end
		end
	end
	-- web exApp "Where your trades go"
	local v = E.Via(s, owner, kit.uid)
	kit.section(body, "Where your trades go", nx())
	kit.text(body, "Pick the exchange your Stocks app trades on. The public market charges 1% per trade; a player's exchange charges 0.4%, all paid to its owner.", 12, T.muted, kit.SANS, nx())
	local vb = kit.buttons(body, nx())
	kit.pill(vb, v == "" and "✓ Public market" or "Public market", v == "" and "chipOn" or "chip", function()
		kit.act("exstk", "via", "")
	end)
	if own then
		kit.pill(vb, (v == "me" and "✓ " or "") .. s.exch.name .. " (yours)", v == "me" and "chipOn" or "chip", function()
			kit.act("exstk", "via", "me")
		end)
	elseif owner then
		kit.pill(vb, (v == "ny" and "✓ " or "") .. exName, v == "ny" and "chipOn" or "chip", function()
			kit.act("exstk", "via", "ny")
		end)
	else
		kit.text(body, "No other player runs an exchange yet.", 12, T.muted, kit.SANS, nx())
	end
	return n
end
-- web exViaHtml (Stocks app line)
function E.ViaLine(s, owner, uid)
	local v = E.Via(s, owner, uid)
	if v == "me" then
		return ("🏛 Trading on %s · 0.4%% fee per trade, and you keep it"):format(esc(s.exch.name))
	elseif v == "ny" then
		local bd = E.Board()
		return ("🏛 Trading on %s · 0.4%% fee per trade, paid to its owner"):format(esc(type(bd.nm) == "string" and bd.nm or "the stock exchange"))
	end
	return "🏛 Trading on the public market · 1% fee per trade (change it in the Exchange app)"
end

return E

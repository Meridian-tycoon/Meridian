-- Player fuel market, web order flow (FO / FXCFG.ordMax / FXCFG.asks, foEnsure, foOrder, foFill, foCancel, foSettle; Firestore
-- fuelsell / fuelord). Mark 2026-12-19: match the web, replacing the Roblox escrow lots (PMarket kind fu).
--   Sellers: every rig owner advertises their live rig fuel and price (market price x their ask) on the sellers board, at most once a
--     minute (web fuelsell/{uid}). Nothing is held: the fuel stays on the rigs.
--   Buyers: order 100+ (whole units, no more than the seller advertises) into one of their depots, paying round(q*px) up front
--     (held in the save, s.fx.ord[id], web fx().ord). At most FO.MAX open orders.
--   The seller presses Fill (fuel leaves the rigs, the seller is paid q*px, no fee) or Decline while online. The buyer may Cancel an
--     open order (refund). The buyer's sweep settles a filled order (fuel lands in the depot) or a declined one (refund).
-- Roblox storage (FO.Roblox): each seller's order book is one DataStore key "o<uid>" in meridia_fuelord_v1, every status change an
--   UpdateAsync (web runTransaction), so open -> filled / declined / cancel happens once across servers. The board is a MemoryStore
--   sorted map (meridia_fuelsell_v1, key = uid, 10 min expiry).
-- Exactly once: the buyer's local s.fx.ord[id] is the guard. Settling applies fuel or refund, deletes the entry and saves first, then
--   marks the book entry "done"; an order seen filled / declined / cancel / void with no local entry pays nothing. An order whose
--   write was lost (not in the book) is voided with a tombstone (so it can never be filled later), then refunded.
-- Migration: PMarket.lua cancels every old escrow fuel lot once (fuel back to the rigs, sales already made still paid) and keeps
--   settling old fuel purchases; new escrow fuel lots and buys are refused (PMarket.FUOLD).
-- Rules only at load; storage is injected (roblox/tools/test_fuelord.luau). st = { bget(uid) -> ok, book; bupd(uid, fn) -> ok, book|nil;
--   put(uid, rec) -> ok; list() -> ok, {rec} }. ctx as PMarket (uid, name, now, syncing, id, save, city, hasWh, toWh, rigs, rigFuel,
--   rigTake, fuelPx).
local FO = {}
FO.MAX, FO.MIN, FO.ASKS, FO.EVERY, FO.BOARD = 5, 100, { 0.9, 1, 1.1, 1.25 }, 60, 30 -- FXCFG.ordMax, foOrder min, FXCFG.asks
FO.BOOK, FO.KEEP, FO.READ = 60, 30 * 86400, 10 -- open orders one seller can hold; closed entries kept; books read per sweep
FO.ACTS = { fo = true, ff = true, fd = true, fc = true, fa = true }

local function fin(x)
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end
local function money(v)
	local n = math.floor((tonumber(v) or 0) + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function units(v)
	return (tostring(math.floor(tonumber(v) or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
FO.money, FO.units = money, units

function FO.S(s)
	if type(s.fx) ~= "table" then
		s.fx = {}
	end
	local f = s.fx
	if type(f.ord) ~= "table" then
		f.ord = {}
	end
	if not (fin(f.ask) and table.find(FO.ASKS, f.ask)) then
		f.ask = 1
	end
	return f
end
local function count(t)
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end
FO.Count = count
-- prune closed entries by age; returns the number of open orders
local function tidy(book, now)
	local open = 0
	for id, o in pairs(book.o) do
		if type(o) ~= "table" then
			book.o[id] = nil
		elseif o.st == "open" then
			open += 1 -- only open orders count toward FO.BOOK
		elseif o.st == "filled" or o.st == "declined" then
			-- kept until the buyer's sweep marks it done (pruning it would let the buyer's sweep void + refund a filled order)
		elseif now - (tonumber(o.t) or 0) > FO.KEEP then
			book.o[id] = nil
		end
	end
	return open
end
local function cleanBook(b)
	if type(b) ~= "table" then
		b = {}
	end
	if type(b.o) ~= "table" then
		b.o = {}
	end
	return b
end
local busy = {}
local function locked(uid, f, ...)
	if busy[uid] then
		return false, "Busy, try again in a moment"
	end
	busy[uid] = true
	local r = table.pack(pcall(f, ...))
	busy[uid] = nil
	if not r[1] then
		return false, "The fuel market can't be reached right now"
	end
	return table.unpack(r, 2, r.n)
end
FO.DOWN = "The fuel market can't be reached right now"
-- Oil Rush event credit (web foFill wevAdd("oil", v)): same Bazaar ledger as the old lots (PMarket.EvHook); tests replace FO.Hook
function FO.Hook(s, a, v)
	if script then
		pcall(function()
			require(script.Parent:WaitForChild("PMarket")).EvHook(s, a, "fuel", v)
		end)
	end
end

-- web foOrder. seller = board record {uid, name, fuel, px} looked up by the server (never the client's numbers)
function FO._order(s, ctx, st, seller, q, city)
	local f = FO.S(s)
	if type(seller) ~= "table" or not seller.uid then
		return false, "Pick a seller"
	end
	if seller.uid == ctx.uid then
		return false, "That's your own fuel"
	end
	city = tonumber(city)
	if not (city and ctx.city(city) and ctx.hasWh(city)) then
		return false, "Pick one of your depots to receive the fuel"
	end
	q = tonumber(q)
	if not fin(q) then
		return false, "Order at least 100 fuel"
	end
	q = math.floor(q)
	if q < FO.MIN then
		return false, "Order at least 100 fuel"
	end
	local have, px = math.floor(tonumber(seller.fuel) or 0), tonumber(seller.px)
	if q > have then
		return false, ("%s only has %s fuel"):format(tostring(seller.name), units(have))
	end
	if not (fin(px) and px > 0) then
		return false, "Pick a seller"
	end
	if count(f.ord) >= FO.MAX then
		return false, ("At most %d open orders"):format(FO.MAX)
	end
	local cost = math.floor(q * px + 0.5)
	if not fin(cost) or (tonumber(s.cash) or 0) < cost then
		return false, "That order costs " .. money(cost)
	end
	local id = ctx.id()
	s.cash -= cost
	f.ord[id] = { to = seller.uid, tn = tostring(seller.name or "Tycoon"):sub(1, 20), q = q, px = px, c = city, cost = cost, at = ctx.now, st = "open" }
	if not ctx.save() then
		f.ord[id] = nil
		s.cash += cost
		return false, FO.DOWN
	end
	local full
	local ok = st.bupd(seller.uid, function(old)
		local b = cleanBook(old)
		full = tidy(b, ctx.now) >= FO.BOOK
		if full or b.o[id] then
			return nil
		end
		b.o[id] = { by = ctx.uid, bn = tostring(ctx.name):sub(1, 20), q = q, px = px, c = city, st = "open", at = ctx.now, t = ctx.now }
		return b
	end)
	if ok and full then
		f.ord[id] = nil
		s.cash += cost
		ctx.save()
		return false, ("%s has too many open orders"):format(tostring(seller.name))
	end
	if not ok then
		f.ord[id].lost = true -- the sweep checks the book: there = a normal order, missing = voided and refunded
		return false, "Order not confirmed yet: it is refunded if it didn't reach the seller"
	end
	return true, ("📨 Ordered %s fuel from %s for %s (paid up front, refunded if declined)"):format(units(q), tostring(seller.name), money(cost))
end

-- web foFill (ok) / decline: the seller's own book
function FO._fill(s, ctx, st, id, ok)
	if type(id) ~= "string" then
		return false, "That order is no longer open"
	end
	local okG, book = st.bget(ctx.uid)
	if not okG then
		return false, FO.DOWN
	end
	local o = type(book) == "table" and type(book.o) == "table" and book.o[id]
	if type(o) ~= "table" or o.st ~= "open" then
		return false, "That order is no longer open"
	end
	local q = math.floor(tonumber(o.q) or 0)
	if ok then
		if ctx.rigFuel() < q then
			return false, ("You need %s fuel on your rigs (you have %s)"):format(units(q), units(ctx.rigFuel()))
		end
		ctx.rigTake(q) -- taken before the (yielding) book write; put back below if the fill doesn't happen
	end
	local got
	local okU = st.bupd(ctx.uid, function(old)
		local b = cleanBook(old)
		local x = b.o[id]
		got = nil
		if type(x) ~= "table" or x.st ~= "open" or math.floor(tonumber(x.q) or 0) ~= q then
			return nil
		end
		x.st, x.t = ok and "filled" or "declined", ctx.now
		got = x
		return b
	end)
	if not okU and ok then
		-- the write may have landed even though it reported failure: re-read before giving the fuel back
		local okR, bk = st.bget(ctx.uid)
		local x = okR and type(bk) == "table" and type(bk.o) == "table" and bk.o[id]
		if type(x) == "table" and x.st == "filled" and math.floor(tonumber(x.q) or 0) == q then
			okU, got = true, x
		end
	end
	if not okU or not got then
		if ok then
			ctx.rigTake(-q)
		end
		return false, okU and "That order is no longer open" or FO.DOWN
	end
	FO.S(s)
	if ok then
		local v = math.floor(q * (tonumber(got.px) or 0) + 0.5)
		s.cash += v
		s.earned = (s.earned or 0) + v
		FO.Hook(s, "Sale", v)
		ctx.save()
		return true, ("🛢 Sold %s fuel to %s for %s"):format(units(q), tostring(got.bn), money(v)), v
	end
	ctx.save()
	return true, ("Order from %s declined"):format(tostring(got.bn))
end

-- web foCancel: the buyer, while the order is still open
function FO._cancel(s, ctx, st, id)
	local f = FO.S(s)
	local e = type(id) == "string" and f.ord[id]
	if type(e) ~= "table" then
		return false, "That order is no longer open"
	end
	local why
	local okU = st.bupd(e.to, function(old)
		local b = cleanBook(old)
		local x = b.o[id]
		why = nil
		if type(x) ~= "table" then
			why = "gone"
			return nil
		end
		if x.by ~= ctx.uid or x.st ~= "open" then
			why = "answered"
			return nil
		end
		x.st, x.t = "cancel", ctx.now
		return b
	end)
	if not okU then
		return false, FO.DOWN
	end
	if why == "answered" then
		return false, "The seller already answered"
	end
	if why == "gone" then
		local log = {}
		FO._commit(ctx, FO._one(s, ctx, st, id, e, nil, log)) -- never reached the book: voided and refunded there
		return true, log[1] or "Order cancelled"
	end
	f.ord[id] = nil
	s.cash += e.cost
	ctx.save()
	return true, "Order cancelled: " .. money(e.cost) .. " refunded"
end

-- one save for a batch of settles: bt.undo runs (newest first) if the save fails, bt.after (log lines, hooks, "done"
-- writes) only once it is stored
function FO._commit(ctx, bt)
	if #bt.undo == 0 then
		return true
	end
	if ctx.save() then
		for _, g in ipairs(bt.after) do
			g()
		end
		return true
	end
	for i = #bt.undo, 1, -1 do
		bt.undo[i]()
	end
	return false
end
-- settle one of my orders given its book entry (nil = not in the book). Local first (guard), then the book.
-- Adds to the batch bt (made if nil) and returns it; the caller saves it with FO._commit.
function FO._one(s, ctx, st, id, e, o, log, bt)
	bt = bt or { undo = {}, after = {} }
	local f = FO.S(s)
	if o == nil then
		-- never landed (or lost): tombstone it so it can never be filled, then refund
		local wrote, there
		local okU = st.bupd(e.to, function(old)
			local b = cleanBook(old)
			wrote, there = false, b.o[id]
			if b.o[id] then
				return nil
			end
			b.o[id] = { by = ctx.uid, st = "void", t = ctx.now, at = ctx.now }
			wrote = true
			return b
		end)
		if not okU then
			return bt
		end
		if not wrote then
			e.lost = nil
			if type(there) == "table" then
				return FO._one(s, ctx, st, id, e, there, log, bt)
			end
			return bt
		end
		f.ord[id] = nil
		s.cash += e.cost
		table.insert(bt.undo, function()
			s.cash -= e.cost
			f.ord[id] = e
		end)
		table.insert(bt.after, function()
			table.insert(log, ("Your fuel order to %s didn't go through: %s refunded"):format(e.tn, money(e.cost)))
		end)
		return bt
	end
	e.lost = nil
	local st0 = o.st
	if st0 == "open" then
		e.st = "open"
		return bt
	end
	if st0 == "filled" or st0 == "declined" then
		f.ord[id] = nil
		local line
		if st0 == "filled" then
			ctx.toWh(e.c, "fuel", e.q)
			local c = ctx.city(e.c)
			line = ("🛢 %s fuel from %s arrived in %s"):format(units(e.q), e.tn, c and c.name or "your depot")
		else
			s.cash += e.cost
			line = ("%s declined your fuel order: %s refunded"):format(e.tn, money(e.cost))
		end
		table.insert(bt.undo, function() -- not stored: undo, try again next sweep
			if st0 == "filled" then
				ctx.toWh(e.c, "fuel", -e.q)
			else
				s.cash -= e.cost
			end
			f.ord[id] = e
		end)
		table.insert(bt.after, function()
			table.insert(log, line)
			if st0 == "filled" then
				FO.Hook(s, "Bought", e.cost)
			end
			st.bupd(e.to, function(old)
				local b = cleanBook(old)
				local x = b.o[id]
				if type(x) ~= "table" or x.st ~= st0 then
					return nil
				end
				x.st, x.t = "done", ctx.now
				return b
			end)
		end)
		return bt
	end
	-- cancel (my answer was lost) / void: refund once
	if st0 == "cancel" or st0 == "void" then
		f.ord[id] = nil
		s.cash += e.cost
		table.insert(bt.undo, function()
			s.cash -= e.cost
			f.ord[id] = e
		end)
		table.insert(bt.after, function()
			table.insert(log, ("Fuel order to %s cancelled: %s refunded"):format(e.tn, money(e.cost)))
		end)
		return bt
	end
	-- done with a local entry left (an old copy of the save): already settled, pay nothing
	f.ord[id] = nil
	table.insert(bt.undo, function()
		f.ord[id] = e
	end)
	return bt
end

-- web foSettle + foEnsure (advert, incoming orders snapshot for the UI in s.fx.inb). Returns log lines.
function FO._sweep(s, ctx, st, log)
	local f = FO.S(s)
	local byTo = {}
	for id, e in pairs(f.ord) do
		if type(e) == "table" and e.to then
			byTo[e.to] = byTo[e.to] or {}
			byTo[e.to][id] = e
		else
			f.ord[id] = nil
		end
	end
	local n, bt = 0, { undo = {}, after = {} }
	for to, list in pairs(byTo) do
		n += 1
		if n > FO.READ then
			break
		end
		local ok, book = st.bget(to)
		if ok then
			book = cleanBook(book)
			for id, e in pairs(list) do
				FO._one(s, ctx, st, id, e, book.o[id], log, bt)
			end
		end
	end
	FO._commit(ctx, bt) -- one player save for every order settled in this sweep
	-- seller side
	if ctx.rigs() > 0 then
		local ok, book = st.bget(ctx.uid)
		if ok then
			local inb = {}
			for id, o in pairs(cleanBook(book).o) do
				if type(o) == "table" and o.st == "open" then
					table.insert(inb, { id = id, bn = o.bn, q = o.q, px = o.px, at = o.at })
				end
			end
			table.sort(inb, function(a, b)
				return (a.at or 0) < (b.at or 0)
			end)
			f.inb = inb
		end
		if not f.adAt or ctx.now - f.adAt >= FO.EVERY then
			f.adAt = ctx.now
			st.put(ctx.uid, { uid = ctx.uid, name = tostring(ctx.name):sub(1, 20), fuel = math.min(1e12, math.floor(ctx.rigFuel())), px = math.floor(ctx.fuelPx() * f.ask * 100 + 0.5) / 100, at = ctx.now })
		end
	else
		f.inb = nil
	end
end
function FO.Sweep(s, ctx, st)
	local log = {}
	if ctx.syncing then
		return log
	end
	locked(ctx.uid, FO._sweep, s, ctx, st, log)
	return log
end

-- the remote: a = fo (order: seller uid, q, city), ff (fill id), fd (decline id), fc (cancel id), fa (ask)
-- board(uid) -> the server's board record for that seller, or nil
function FO.Act(s, ctx, st, board, a, x, y, z)
	if ctx.syncing then
		return false, "The fuel market is syncing your save, try again in a few seconds"
	end
	if a == "fa" then
		local f = FO.S(s)
		if not table.find(FO.ASKS, x) then
			return false, "Pick one of the prices"
		end
		f.ask, f.adAt = x, nil
		return true, ("Your fuel is offered at %d%% of the market price"):format(math.floor(x * 100 + 0.5))
	elseif a == "fo" then
		local sl = board(tonumber(x))
		if not sl then
			return false, "Pick a seller"
		end
		return locked(ctx.uid, FO._order, s, ctx, st, sl, y, z)
	elseif a == "ff" or a == "fd" then
		if ctx.rigs() <= 0 and a == "ff" then
			return false, "You have no oil rigs"
		end
		return locked(ctx.uid, FO._fill, s, ctx, st, x, a == "ff")
	elseif a == "fc" then
		return locked(ctx.uid, FO._cancel, s, ctx, st, x)
	end
	return false, "Unknown action"
end

-- board: newest first, at most FO.BOARD, valid records only
function FO.Board(list, now)
	local out = {}
	for _, r in ipairs(type(list) == "table" and list or {}) do
		if type(r) == "table" and tonumber(r.uid) and fin(tonumber(r.px)) and tonumber(r.px) > 0 and fin(tonumber(r.fuel)) and now - (tonumber(r.at) or 0) < 600 then
			table.insert(out, { uid = tonumber(r.uid), name = tostring(r.name or "Tycoon"):sub(1, 20), fuel = math.floor(tonumber(r.fuel)), px = tonumber(r.px), at = tonumber(r.at) })
		end
	end
	table.sort(out, function(a, b)
		return a.at > b.at
	end)
	while #out > FO.BOARD do
		table.remove(out)
	end
	return out
end

-- Roblox stores
function FO.Roblox()
	local okD, ds = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore("meridia_fuelord_v1")
	end)
	local okM, map = pcall(function()
		return game:GetService("MemoryStoreService"):GetSortedMap("meridia_fuelsell_v1")
	end)
	return {
		bget = function(uid)
			return pcall(function()
				local o = Instance.new("DataStoreGetOptions")
				o.UseCache = false
				return (ds:GetAsync("o" .. uid, o))
			end)
		end,
		bupd = function(uid, fn)
			return pcall(function()
				return (ds:UpdateAsync("o" .. uid, function(old)
					return fn(old)
				end))
			end)
		end,
		put = function(uid, rec)
			return (pcall(function()
				map:SetAsync(tostring(uid), rec, 600)
			end))
		end,
		list = function()
			return pcall(function()
				local out = {}
				for _, it in ipairs(map:GetRangeAsync(Enum.SortDirection.Ascending, 100)) do
					table.insert(out, it.value)
				end
				return out
			end)
		end,
		ok = okD and okM,
	}
end

-- ===== phone UI (Player Market › Fuel), web RX "Player orders" card =====
local ui = { to = nil, q = "", c = nil }
function FO.UI(body, kit, n, s, me, D, box, depots, list)
	local T = kit.T
	local f = type(s.fx) == "table" and s.fx or {}
	local function txt(t, col, size)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, kit.SANS, n)
	end
	-- my orders (buyer)
	local mine = {}
	for id, e in pairs(type(f.ord) == "table" and f.ord or {}) do
		if type(e) == "table" then
			table.insert(mine, { id = id, e = e })
		end
	end
	table.sort(mine, function(a, b)
		return (a.e.at or 0) > (b.e.at or 0)
	end)
	n += 1
	kit.section(body, ("Your fuel orders (%d/%d)"):format(#mine, FO.MAX), n)
	if #mine == 0 then
		txt("No open orders.")
	end
	for _, m in ipairs(mine) do
		local e, c = m.e, D.Cities[tonumber(m.e.c) or 0]
		n += 1
		local r = kit.row(body, n)
		kit.text(r, ("%s fuel from <b>%s</b> to %s · %s paid"):format(units(e.q), tostring(e.tn), c and c.name or "?", money(e.cost)), 13, T.ink, kit.SANS, 1)
		kit.text(r, e.lost and "Confirming…" or "Waiting for the seller to fill or decline", 12, T.muted, kit.SANS, 2)
		kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
			kit.act("pmkt", "fc", m.id)
		end)
	end
	-- incoming orders (seller)
	if type(f.inb) == "table" then
		n += 1
		kit.section(body, "Orders for your fuel", n)
		if #f.inb == 0 then
			txt("No orders right now.")
		end
		for _, o in ipairs(f.inb) do
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("<b>%s</b> wants %s fuel at %s · %s"):format(tostring(o.bn), units(o.q), money(o.px), money(math.floor((o.q or 0) * (o.px or 0) + 0.5))), 13, T.ink, kit.SANS, 1)
			local b = kit.buttons(r, 2)
			kit.pill(b, "Fill", "solid", function()
				kit.act("pmkt", "ff", o.id)
			end)
			kit.pill(b, "Decline", "ghost", function()
				kit.act("pmkt", "fd", o.id)
			end)
		end
		n += 1
		local ab = kit.buttons(body, n)
		for _, x in ipairs(FO.ASKS) do
			kit.pill(ab, ("Ask %d%% of market"):format(math.floor(x * 100 + 0.5)), x == (f.ask or 1) and "chipOn" or "chip", function()
				kit.act("pmkt", "fa", x)
			end)
		end
	end
	-- sellers (cheapest first)
	local all = {}
	for _, a in ipairs(list) do
		if type(a) == "table" and a.uid ~= me and (tonumber(a.fuel) or 0) >= FO.MIN then
			table.insert(all, a)
		end
	end
	table.sort(all, function(a, b)
		return a.px < b.px
	end)
	n += 1
	kit.section(body, "Buy from a player", n)
	if #all == 0 then
		txt("No player is selling fuel right now.")
		return n
	end
	local deps = depots(s, D)
	if #deps == 0 then
		txt("You need a warehouse (depot) to receive fuel.")
	end
	for _, a in ipairs(all) do
		n += 1
		local r = kit.row(body, n)
		kit.text(r, ("<b>%s</b> · %s fuel at <b>%s</b>"):format(tostring(a.name), units(a.fuel), money(a.px)), 13, T.ink, kit.SANS, 1)
		if #deps > 0 then
			kit.pill(kit.buttons(r, 2), ui.to == a.uid and "Selected" or "Order from this seller", ui.to == a.uid and "chipOn" or "chip", function()
				ui.to = a.uid
				kit.repaint()
			end)
		end
	end
	if #deps == 0 or not ui.to then
		return n
	end
	local ci = table.find(deps, ui.c) or 1
	n += 1
	kit.pill(kit.buttons(body, n), "Deliver to " .. D.Cities[deps[ci]].name, "chip", function()
		ui.c = deps[ci % #deps + 1]
		kit.repaint()
	end)
	n += 1
	box(kit, body, n, "Fuel to order (100 at least)", ui.q, function(v)
		ui.q = v
	end)
	n += 1
	kit.pill(kit.buttons(body, n), "📨 Place order (paid up front)", "solid", function()
		if kit.act("pmkt", "fo", ui.to, tonumber((ui.q:gsub("[^%d]", ""))) or 0, deps[ci]) then
			ui.q = ""
		end
		kit.repaint()
	end)
	return n
end

return FO

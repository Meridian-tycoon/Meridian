-- Player markets: the online GOODS exchange (web PMX / PMXCFG, gxList, gxCancel, gxBuy, gxClaim, gxTidy, gxIdle, gxHtml, gxPhone;
-- Firestore gdask / gdsale), the ORE exchange (web OX / COLCFG.ox, oxList, oxCancel, oxBuy, oxClaim, oxTidy, oxTab; Firestore oreask /
-- oresale) and the player FUEL market (web FO / FXCFG, foEnsure, foOrder, foFill, foCancel, foSettle; Firestore fuelsell / fuelord).
-- All three are lots in one map, keyed by kind: "gd:", "ore:", "fu:".
--   gd:  goods listed from a logistics center; a buyer's free vehicle drives to that city to fetch them; 2% fee (FEE).
--   ore: Moon/Mars ore listed from a spaceport depot (warehouse); bought into any of the buyer's depots at once; price 50%..200% of the
--        government price, whole dollars; 5% fee; up to 10 lots (COLCFG.ox). Needs the Lunar outpost research to list or buy.
--   fu:  refined fuel listed from the seller's oil rigs at 90/100/110/125% of the market price (FXCFG.asks); bought (100 at least)
--        into any of the buyer's depots at once; no fee. Web fuel orders wait for the seller to press Fill/Decline; on Roblox the
--        listed fuel is held in escrow instead, so a buy fills at once even while the seller is offline (one fuel listing at a time,
--        like web's one fuelsell doc per seller).
--
-- Rules and flow only: no Roblox services are touched at load, storage is injected (roblox/tools/test_pmarket.luau). On Roblox:
--   st = { get(key) -> ok, lot|nil        lots live in a MemoryStore sorted map shared by every server, keyed
--                                        "<kind>:<TMAX - listed at, 10 digits>-<uid>-<GUID>" so a key-order read is newest first
--          update(key, fn) -> ok, lot|nil atomic (UpdateAsync): fn(old) returns the new lot, or nil to leave it (= refused)
--          remove(key) -> ok
--          qget(uid) -> ok, box|nil        each seller's payout inbox, in a DataStore: {q = {sale}, done = {id = t}}
--          qupdate(uid, fn) -> ok }        same inbox format and Deliver as Send Money (Shared/Online.lua)
--   ctx = { uid, name, now, syncing (in the Online.JOIN window), id() -> "<uid>-<GUID>", save() -> ok, city(ci) -> {name}|nil, good(g) -> {name, gov}|nil, hasHQ(ci), lcInv(ci) -> inv|nil,
--           lcSub(ci, g, q), back(ci, g, q, src) -> "logistics center"|"warehouse"|"rigs", hasWh(ci), room(ci) -> tonnes, tpu(g),
--           idle() -> {vehicle}, capU(v, g), vname(v), fetch(v, ci, g, q) -> seconds, toWh(ci, g, q),
--           ore and fuel: hasTech(k), port(ci) (a spaceport of mine there), whInv(ci) -> inv|nil, whSub(ci, g, q),
--           rigs() -> count, rigFuel() -> units, rigTake(q), fuelPx() -> market price of fuel }
-- Lot {id, k, uid, name, c, g, q, px, at, st = "open"|"x", rq, sold = {saleId = {q, a, b, n, t}}}: q is what is still for sale;
--   a cancel sets st "x" and moves q to rq (handed back to the seller). Every buy that lands is recorded in sold (kept until the lot
--   is removed), so a buy whose answer was lost is settled exactly once. Fuel lots have no city (c = nil).
-- Lot keys and sale ids come from ctx.id() (a GUID), never from a counter in the save: a stale save loaded again can't reuse one.
-- Save: s.pmk = {
--   esc  = {key = {k, c, g, q, px, at, src, pend, x}}  my lots: goods held here until sold or handed back (pend: lot not confirmed yet)
--                                                      src: "lc" logistics center, "wh" depot (ore), "rig" oil rigs (fuel)
--   buy  = {sid = {key, k, c, g, q, px, amt, to, sn, v, d, t}} my purchases whose cash is taken but not settled yet (d: depot for ore/fuel)
--   out  = {sid = sale}                                payouts I owe a seller, until their inbox has them
--   done = {sid = t} }                                 sales I was paid for (from the lot or my inbox), so none is paid twice
--                                                      (kept KEEP days, never trimmed by count: dropping a newer-than-KEEP
--                                                      id could pay a sale twice; listing stops at DONEMAX instead)
-- Saves: an action saves first (undone if it fails); a sweep saves only where a shared write needs it first (before claiming the
-- inbox, before tombstoning and removing a closed lot) and once at the end if anything else changed. Payouts delivered to an inbox
-- (Online.Deliver, idempotent by id) are not saved on their own: an unsaved delivery is simply delivered again.
-- Nothing runs in a player's Online.JOIN window (ctx.syncing): actions are refused and sweeps skipped, as for Send Money.
-- Order of writes (as Send Money / Biz Auctions): my save first (undone if it fails), then the shared lot, then the inbox. The seller
-- removes a lot only once it is closed (sold out or cancelled), every sale on it is paid and every sale id is a tombstone in their
-- inbox, so a buyer who lost the answer can still tell whether their buy landed.
local O = script and require(script.Parent:WaitForChild("Online")) or require("./Online")
local Data -- GameData, loaded on first use (M.Worth)
local function data()
	if not Data then
		Data = script and require(script.Parent:WaitForChild("GameData")) or require("./GameData")
	end
	return Data
end

local M = { KEY = "pmkt" }
M.FEE = 0.02 -- web FEE (market fee taken from the seller in gxClaim)
M.QMAX = 1e9 -- PMXCFG.qMax: units per listing
M.AMTMAX = 1e13 -- gxClaim pays a sale only up to this (so a lot can't be worth more)
M.TTL = 45 * 86400 -- MemoryStore's longest expiry; reset on every write. An untouched lot expires and its goods go back
M.SOLDMAX = 250 -- sales one lot can record (a full lot refuses buys; relist to sell more)
M.KEEP = 60 * 86400 -- paid ids and inbox tombstones are kept this long (longer than a lot can live untouched)
M.MAXOPEN = 10 -- lots one seller can have at a time (open, listing, or closed and waiting to be collected); Roblox only
M.READMAX = 10 -- lots and pending purchases read per sweep each (lots in turn when there are more)
-- Paid sale ids (save) and inbox tombstones are only ever dropped by age (KEEP): a count trim could forget a sale younger than KEEP,
-- so a buyer whose answer was lost would be refunded although the seller was paid (or a sale paid twice). Their size is bounded
-- instead by refusing new listings while a seller has DONEMAX paid sales younger than KEEP (at most DONEMAX + the sales open lots
-- can still record, CAP x SOLDMAX: ~1.2 MB of ids, well inside a 4 MB DataStore value)
M.DONEMAX = 15000
M.BOARD = 200 -- newest open lots on the board (web gdask orderBy("at","desc").limit(200))
M.PAGES = 5 -- key-range pages of 100 read per goods board refresh, so closed lots waiting to be collected can't crowd out open ones
M.TMAX = 9999999999 -- lot keys start with TMAX - listing time (10 digits): key order = newest first
M.SYNC = "The player market is syncing your save, try again in a few seconds"
M.KINDS = { gd = true, ore = true, fu = true }
M.FUOLD = false -- escrow fuel lots replaced by the web order flow (Shared/FuelOrd.lua, Mark 2026-12-19); tests turn it on
M.FUMSG = "Fuel is now sold by orders: place an order and the seller fills or declines it"
M.FEES = { gd = M.FEE, ore = 0.05, fu = 0 } -- web FEE, COLCFG.ox.fee; the web fuel market takes no fee (foFill pays q*px)
M.CAP = { gd = M.MAXOPEN, ore = 10, fu = 1 } -- lots per seller and kind: Roblox only / COLCFG.ox.lots / one fuelsell doc per seller
M.OX = { lo = 0.5, hi = 2, qMax = 100000 } -- web COLCFG.ox: price band around the government price, units per lot
M.FU = { asks = { 0.9, 1, 1.1, 1.25 }, min = 100, qMax = 1e12 } -- web FXCFG.asks, foOrder "Order at least 100 fuel", fuelsell fuel cap
-- web COLORE: the ores of the Moon and Mars sites (COLP), in site order
M.ORE = { "lice", "ilm", "kreep", "anor", "rglass", "he3", "mbas", "hem", "dice", "oliv", "jar", "perc" }
M.ISORE = {}
for _, g in ipairs(M.ORE) do
	M.ISORE[g] = true
end
-- boards: gd newest 200 (gdask limit 200, up to PAGES reads of 100); ore newest 80 (oreask limit 80), fuel newest 30 (fuelsell
-- limit 30), one read of 100 keys each; refreshed every `every` s, or `soon` s after an action of that kind in this server.
-- MemoryStore cost: a range read costs one request unit per item returned, and the whole experience gets 1000 + 100 x players
-- units a minute (every server together). Worst case per server (when 300+ closed lots wait to be collected): gd 500 items a
-- minute (an action can bring a refresh forward, at most every `soon` s), ore and fuel 50 each; it was 4000+ (1000 every 15 s,
-- and every 5 s after actions). A read returns (and costs) only the lots that exist, so a quiet market costs far less.
M.KB = {
	gd = { board = M.BOARD, pages = M.PAGES, page = 100, every = 60, soon = 15 },
	ore = { board = 80, pages = 1, page = 100, every = 120, soon = 15 },
	fu = { board = 30, pages = 1, page = 100, every = 120, soon = 15 },
}
M.ICON = { gd = "🛒", ore = "🪐", fu = "🛢" }
M.ORDER = { "gd", "fu", "ore" }
M.DOWN = "The player market is unavailable here (it needs a live Roblox server with API services on)"
M.BUSY = "The market didn't answer. Nothing is lost: it's settled within a minute"

local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function num(v)
	local n = tonumber(v)
	if not finite(n) then
		return nil
	end
	return n
end
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	if a < 100 and a ~= math.floor(a) then
		return ("%s$%.2f"):format(v < 0 and "-" or "", a)
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
M.money = money
-- web gq
local function gq(n)
	n = tonumber(n) or 0
	if n >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	elseif n >= 100 then
		local s = tostring(math.floor(n + 0.5))
		return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
	end
	return ("%.1f"):format(n)
end
M.gq = gq
local function lower(ctx, g)
	local G = ctx.good and ctx.good(g)
	return G and string.lower(G.name) or tostring(g)
end
local function cname(ctx, c)
	local C = ctx.city and ctx.city(c)
	return C and C.name or "?"
end

function M.S(s)
	local a = type(s.pmk) == "table" and s.pmk or {}
	for _, k in ipairs({ "esc", "buy", "out", "done" }) do
		if type(a[k]) ~= "table" then
			a[k] = {}
		end
	end
	s.pmk = a
	return a
end
-- web oxLog (14814): the last 20 ore trades (sold / bought) for the Recent trades card
function M.OxLog(s, d, g, q, v, who, now)
	local A = M.S(s)
	A.oxh = type(A.oxh) == "table" and A.oxh or {}
	table.insert(A.oxh, 1, { d = d, g = g, q = math.floor(tonumber(q) or 0), v = math.floor((tonumber(v) or 0) + 0.5), n = string.sub(tostring(who or "a player"), 1, 20), t = now })
	while #A.oxh > 20 do
		table.remove(A.oxh)
	end
end
function M.Key(kind, id)
	return tostring(kind) .. ":" .. tostring(id)
end
function M.Kind(key)
	return type(key) == "string" and key:match("^(%a+):") or nil
end
-- a new lot's key: newest first in key order, unique by GUID
function M.NewKey(kind, ctx)
	return M.Key(kind, ("%010d-%s"):format(math.clamp(M.TMAX - math.floor(tonumber(ctx.now) or 0), 0, M.TMAX), ctx.id()))
end
-- the seller's UserId in a lot key
function M.Seller(key)
	return type(key) == "string" and tonumber(key:match("^%a+:%d+%-(%d+)%-")) or nil
end
-- web Math.round(amt*(1-FEE)) (gxClaim), Math.round(amt*(1-COLCFG.ox.fee)) (oxClaim); fuel: no fee (foFill)
function M.Net(amt, kind)
	return math.floor(math.max(0, math.min(M.AMTMAX, tonumber(amt) or 0)) * (1 - (M.FEES[kind or "gd"] or M.FEE)) + 0.5)
end
-- a lot worth showing for its kind (web gxBoard / oxEnsure / foEnsure filters); D = {Goods, Cities} (GameData)
function M.Valid(kind, a, D)
	local G = D.Goods[a.g]
	if kind == "ore" then
		return G ~= nil and M.ISORE[a.g] == true
	elseif kind == "fu" then
		return a.g == "fuel" and (tonumber(a.q) or 0) >= M.FU.min
	end
	return G ~= nil and not G.gov and D.Cities[tonumber(a.c)] ~= nil
end
-- the ReplicatedStorage attribute a kind's board is mirrored to
function M.Attr(kind)
	return kind == "gd" and "PMKT" or ("PMKT_" .. tostring(kind))
end
-- lots worth showing (web gxBoard filter: known good and city, q > 0, px > 0), newest first
function M.Browse(items, valid)
	local out = {}
	for _, it in ipairs(items or {}) do
		local a = type(it) == "table" and (it.value or it) or nil
		if type(a) == "table" and a.st == "open" and (tonumber(a.q) or 0) >= 1 and (tonumber(a.px) or 0) > 0 and (not valid or valid(a)) then
			table.insert(out, a)
		end
	end
	table.sort(out, function(x, y)
		return (x.at or 0) > (y.at or 0)
	end)
	return out
end
-- the board: the newest open lots of one kind (cfg = M.KB[kind], default goods). range(after) -> ok, items reads up to cfg.page
-- items in key order (newest first) after the key `after` (nil = from the start); at most cfg.pages pages, so closed lots can't
-- crowd out open ones
function M.Board(range, valid, cfg)
	cfg = cfg or M.KB.gd
	local out, after = {}, nil
	for _ = 1, cfg.pages do
		local ok, items = range(after)
		if not ok then
			return nil
		end
		if type(items) ~= "table" or #items == 0 then
			break
		end
		for _, a in ipairs(M.Browse(items, valid)) do
			table.insert(out, a)
		end
		local last = items[#items]
		after = type(last) == "table" and last.key or nil
		if #out >= cfg.board or #items < cfg.page or not after then
			break
		end
	end
	table.sort(out, function(x, y)
		return (x.at or 0) > (y.at or 0)
	end)
	while #out > cfg.board do
		table.remove(out)
	end
	return out
end
local function count(t)
	local n = 0
	for _ in pairs(type(t) == "table" and t or {}) do
		n += 1
	end
	return n
end
-- my lots of one kind (lots saved before kinds existed are goods)
local function countK(esc, kind)
	local n = 0
	for _, e in pairs(type(esc) == "table" and esc or {}) do
		if (type(e) == "table" and e.k or "gd") == kind then
			n += 1
		end
	end
	return n
end
M.CountK = countK
local function capMsg(kind)
	if kind == "ore" then
		return ("At most %d lots at once"):format(M.CAP.ore)
	elseif kind == "fu" then
		return "You already have a fuel listing: cancel it (or wait until it sells and is collected) to list again"
	end
	return ("Up to %d player listings at a time: cancel one or wait for one to sell"):format(M.CAP.gd)
end
M.CapMsg = capMsg
function M.FullMsg()
	return ("You've had %d player-market sales in the last %d days: you can list again once older ones age out"):format(M.DONEMAX, math.floor(M.KEEP / 86400))
end

-- save now; a successful save clears ctx.dirty (changes waiting for the end-of-sweep save)
local function save(ctx)
	local ok = ctx.save()
	if ok then
		ctx.dirty = false
	end
	return ok
end
-- drop the ids of a {id = t} list older than `keep` (by age only, see DONEMAX); ids in `live` are always kept
local function trim(done, now, keep, live)
	for id, t in pairs(done) do
		if not (live and live[id]) and now - (tonumber(t) or 0) > keep then
			done[id] = nil
		end
	end
end
M._trim = trim

-- one action or sweep per player at a time (the services yield)
local busy = {}
local rot = {} -- where each player's next lot read starts (READMAX per sweep, in turn)
local function locked(uid, f, ...)
	if busy[uid] then
		return false, "One moment…"
	end
	busy[uid] = true
	local r = table.pack(pcall(f, ...))
	busy[uid] = nil
	if not r[1] then
		error(r[2], 0)
	end
	return table.unpack(r, 2, r.n)
end
function M.Forget(uid)
	busy[uid] = nil
	rot[uid] = nil
end

-- web gxList (and the city tab's "List for other players" form), oxList, foEnsure (the fuelsell listing). Arguments by kind:
--   gd: c, g, q, px   ore: c (a spaceport depot), g, q, px (whole dollars)   fu: q, ask (one of M.FU.asks)
function M.List(s, ctx, st, kind, x, y, z, w)
	if not M.KINDS[kind] then
		return false, "That market isn't open on Roblox yet"
	end
	if ctx.syncing then
		return false, M.SYNC
	end
	if kind == "fu" and not M.FUOLD then
		return false, M.FUMSG
	end
	if kind == "ore" then
		return M._listOre(s, ctx, st, x, y, z, w)
	elseif kind == "fu" then
		return M._listFuel(s, ctx, st, x, y)
	end
	local c, g, q, px = x, y, z, w
	if countK(M.S(s).esc, "gd") >= M.CAP.gd then
		return false, capMsg("gd")
	end
	c = num(c)
	if not (c and ctx.city(c)) then
		return false, "Pick a city"
	end
	local G = type(g) == "string" and ctx.good(g) or nil
	if not G or G.gov then
		return false, "Pick something to sell"
	end
	local inv = ctx.lcInv(c)
	if not inv then
		return false, "Open a logistics center here first: listings ship out of it"
	end
	if not ctx.hasHQ(c) then
		return false, ("Open an HQ in %s to post listings"):format(cname(ctx, c))
	end
	q = math.floor(num(q) or 0)
	if q < 1 then
		return false, "Enter a quantity"
	end
	if q > M.QMAX then
		return false, ("At most %s per listing"):format(gq(M.QMAX))
	end
	if (tonumber(inv[g]) or 0) < q then
		return false, ("Only %d in the logistics center"):format(math.floor(tonumber(inv[g]) or 0))
	end
	px = math.floor((num(px) or 0) * 100 + 0.5) / 100
	if not (px > 0) then
		return false, "Enter a price"
	end
	if q * px > M.AMTMAX then
		return false, "That listing is worth more than " .. money(M.AMTMAX)
	end
	return locked(ctx.uid, M._list, s, ctx, st, "gd", c, g, q, px, "lc")
end
-- web oxWhy + oxList
function M._listOre(s, ctx, st, c, g, q, px)
	if not ctx.hasTech("lunar") then
		return false, "Research Lunar outpost first"
	end
	c = num(c)
	if not (c and ctx.city(c) and ctx.port(c)) then
		return false, "Pick one of your spaceport depots"
	end
	local G = type(g) == "string" and M.ISORE[g] and ctx.good(g) or nil
	if not G then
		return false, "Pick an ore"
	end
	local inv = ctx.whInv(c) or {}
	q = math.floor(num(q) or 0)
	if q < 1 then
		return false, "Enter how many units to sell"
	end
	if q > M.OX.qMax then
		return false, ("At most %s units per lot"):format(gq(M.OX.qMax))
	end
	if (tonumber(inv[g]) or 0) < q then
		return false, ("%s only has %d %s"):format(cname(ctx, c), math.floor(tonumber(inv[g]) or 0), string.lower(G.name))
	end
	local price = tonumber(G.price) or 0
	px = math.floor((num(px) or 0) + 0.5)
	local lo, hi = math.ceil(price * M.OX.lo), math.floor(price * M.OX.hi)
	if not (px >= lo and px <= hi and px > 0) then
		return false, ("Price must be %s to %s per unit"):format(money(lo), money(hi))
	end
	if q * px > M.AMTMAX then
		return false, "That listing is worth more than " .. money(M.AMTMAX)
	end
	if countK(M.S(s).esc, "ore") >= M.CAP.ore then
		return false, capMsg("ore")
	end
	return locked(ctx.uid, M._list, s, ctx, st, "ore", c, g, q, px, "wh")
end
-- web foEnsure: a rig owner's fuel goes up at their asking price (market price x ask); here a set amount, held in escrow
function M._listFuel(s, ctx, st, q, ask)
	if (ctx.rigs() or 0) < 1 then
		return false, "Build an oil rig first: you sell the fuel your rigs refine"
	end
	ask = num(ask)
	local okA = false
	for _, x in ipairs(M.FU.asks) do
		if ask and math.abs(ask - x) < 1e-9 then
			ask, okA = x, true
		end
	end
	if not okA then
		return false, "Pick an asking price"
	end
	local have = math.floor(math.max(0, num(ctx.rigFuel()) or 0))
	q = math.floor(num(q) or 0)
	if q < M.FU.min then
		return false, ("List at least %d fuel (the smallest order)"):format(M.FU.min)
	end
	if q > M.FU.qMax then
		return false, ("At most %s fuel per listing"):format(gq(M.FU.qMax))
	end
	if q > have then
		return false, ("Your rigs only hold %s fuel"):format(gq(have))
	end
	local px = math.floor((num(ctx.fuelPx()) or 0) * ask * 100 + 0.5) / 100
	if not (px > 0) then
		return false, "Fuel has no market price"
	end
	if q * px > M.AMTMAX then
		return false, "That listing is worth more than " .. money(M.AMTMAX)
	end
	if countK(M.S(s).esc, "fu") >= M.CAP.fu then
		return false, capMsg("fu")
	end
	return locked(ctx.uid, M._list, s, ctx, st, "fu", nil, "fuel", q, px, "rig")
end
-- take what is listed out of where it is kept (src: "lc" logistics center, "wh" depot, "rig" oil rigs)
local function take(ctx, src, c, g, q)
	if src == "rig" then
		ctx.rigTake(q)
	elseif src == "wh" then
		ctx.whSub(c, g, q)
	else
		ctx.lcSub(c, g, q)
	end
end
-- still there right now? (re-checked inside the lock: the services yield)
local function holds(ctx, src, c, g, q)
	if src == "rig" then
		return (num(ctx.rigFuel()) or 0) + 1e-9 >= q
	end
	local inv = src == "wh" and ctx.whInv(c) or ctx.lcInv(c)
	return inv ~= nil and (tonumber(inv[g]) or 0) >= q
end
function M._list(s, ctx, st, kind, c, g, q, px, src)
	local A = M.S(s)
	if countK(A.esc, kind) >= M.CAP[kind] then
		return false, capMsg(kind)
	end
	if count(A.done) >= M.DONEMAX then
		return false, M.FullMsg()
	end
	if not holds(ctx, src, c, g, q) then
		return false, "You no longer have that much"
	end
	local key = M.NewKey(kind, ctx)
	if A.esc[key] then
		return false, M.BUSY
	end
	-- 1. the goods leave the logistics center / depot / rigs into escrow in my save; stop and undo if the save fails
	take(ctx, src, c, g, q)
	A.esc[key] = { k = kind, c = c, g = g, q = q, px = px, at = ctx.now, src = src, pend = true }
	if not ctx.save() then
		ctx.back(c, g, q, src) -- before the escrow entry goes: rig fuel keeps its room until it is back (Rigs.Esc)
		A.esc[key] = nil
		return false, M.BUSY
	end
	-- 2. the lot goes up for everyone
	local rec = { id = key, k = kind, uid = ctx.uid, name = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), c = c, g = g, q = q, px = px, at = ctx.now, st = "open", sold = {} }
	local okU, v = st.update(key, function(old)
		if old then
			return nil
		end
		return rec
	end)
	local ic = M.ICON[kind] or "🛒"
	if okU and v then
		A.esc[key].pend = nil
		ctx.save()
		return true, ("%s Listed %s %s for other players at %s each"):format(ic, gq(q), lower(ctx, g), money(px))
	elseif okU then
		local w = ctx.back(c, g, q, src)
		A.esc[key] = nil
		ctx.save()
		return false, ("Listing refused: %s %s back in the %s"):format(gq(q), lower(ctx, g), w)
	end
	return true, ("Listing %s %s… (the market is slow; it shows up within a minute, or it comes back)"):format(gq(q), lower(ctx, g))
end

-- web gxCancel: whatever is still for sale comes back now; units already bought are paid out as usual
function M.Cancel(s, ctx, st, key)
	if ctx.syncing then
		return false, M.SYNC
	end
	local A = M.S(s)
	if type(key) ~= "string" or not A.esc[key] then
		return false, "That listing was already sold or cancelled"
	end
	return locked(ctx.uid, M._cancel, s, ctx, st, key)
end
-- hand back a cancelled lot's rq once (e.x marks it done, saved with the goods)
local function handBack(s, ctx, A, key, e, rq)
	if e.x then
		return nil
	end
	rq = math.max(0, math.min(tonumber(e.q) or 0, tonumber(rq) or 0))
	local w = ctx.back(e.c, e.g, rq, e.src)
	e.q -= rq
	e.x = true
	return w, rq
end
function M._cancel(s, ctx, st, key)
	local A = M.S(s)
	local e = A.esc[key]
	if not e then
		return false, "That listing was already sold or cancelled"
	end
	local why
	local okU, v = st.update(key, function(cur)
		why = nil
		if not cur then
			why = "gone"
			return nil
		end
		if cur.uid ~= ctx.uid then
			why = "not yours"
			return nil
		end
		if cur.st == "x" then
			return nil -- already cancelled (an answer lost earlier): the hand-back below uses its rq
		end
		cur.rq = cur.q
		cur.q = 0
		cur.st = "x"
		return cur
	end)
	if not okU then
		return false, M.BUSY
	end
	if why == "not yours" then
		return false, "Not your listing"
	end
	if why == "gone" then
		local log = {}
		M._settle(s, ctx, st, A, key, nil, log, true)
		ctx.save()
		return true, log[#log] or "That listing was already sold or cancelled"
	end
	local cur = v
	if not cur then
		local okG, a = st.get(key)
		if not okG then
			return false, M.BUSY
		end
		cur = a
	end
	e.pend = nil
	local w, rq = handBack(s, ctx, A, key, e, cur and cur.rq or 0)
	local log = {}
	M._settle(s, ctx, st, A, key, cur, log, false)
	ctx.save()
	if w then
		return true, ("Listing cancelled, %s %s back in the %s"):format(gq(rq), lower(ctx, e.g), w)
	end
	return true, "Listing cancelled"
end

-- web gxIdle / gxBuy checks (oxBuy, foOrder for ore and fuel), then the atomic buy. The last argument is the vehicle to fetch
-- goods with (gd), or the depot city that receives ore or fuel
function M.Buy(s, ctx, st, key, q, vid)
	local kind = M.Kind(key)
	if not (kind and M.KINDS[kind]) or (kind == "fu" and not M.FUOLD) then
		return false, kind == "fu" and M.FUMSG or "That listing is gone"
	end
	if ctx.syncing then
		return false, M.SYNC
	end
	local okG, a = st.get(key)
	if not okG then
		return false, M.BUSY
	end
	if type(a) ~= "table" or a.st ~= "open" or not ((tonumber(a.q) or 0) >= 1) or not ((tonumber(a.px) or 0) > 0) then
		return false, "That listing is gone"
	end
	if a.uid == ctx.uid then
		return false, "That's your own listing"
	end
	if a.k ~= nil and a.k ~= kind then
		return false, "That listing is gone"
	end
	if kind ~= "gd" then
		return M._buyTo(s, ctx, st, key, a, kind, q, vid)
	end
	local c = tonumber(a.c)
	if not (c and ctx.city(c) and ctx.good(a.g)) then
		return false, "That listing is gone"
	end
	if not ctx.hasWh(c) then
		return false, ("You need a warehouse in %s to receive it"):format(cname(ctx, c))
	end
	local aq = math.floor(a.q)
	q = q == nil and aq or math.floor(num(q) or 0)
	if q < 1 or q > aq then
		return false, ("Enter 1 to %d"):format(aq)
	end
	local px = tonumber(a.px)
	local amt = math.floor(q * px * 100 + 0.5) / 100
	if not (finite(amt) and amt > 0 and amt <= M.AMTMAX) then
		return false, "That listing is gone"
	end
	if not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	if ctx.room(c) + 1e-9 < q * ctx.tpu(a.g) then
		return false, ("Not enough warehouse space in %s"):format(cname(ctx, c))
	end
	local idle = ctx.idle()
	local veh = idle[1]
	for _, v in ipairs(idle) do
		if tostring(v.id) == tostring(vid) then
			veh = v
		end
	end
	if not veh then
		return false, "You need a free vehicle to go and fetch it. Buy one or wait for one to finish its trip"
	end
	if ctx.capU(veh, a.g) + 1e-9 < q then
		return false, ("%s carries at most %d %s"):format(ctx.vname(veh), math.floor(ctx.capU(veh, a.g)), lower(ctx, a.g))
	end
	return locked(ctx.uid, M._buy, s, ctx, st, key, a, q, px, amt, veh, nil)
end
-- web gxRestock (RSG / REALPX): a manager's auto-restock from player lots, before the game supplier. RSG maps a business's supply
-- to a market good and how much of that good one supply unit holds; REALPX is a real-world price per market unit; a manager buys
-- only lots priced up to REALPX x 1.1, never its own, cheapest first, in the business's own city.
M.RSG = { gasstation = { "fuel", 1 }, cart = { "beef", 0.00025 }, taco = { "beef", 0.0002 }, rest = { "beef", 0.000625 }, noodle = { "flour", 0.0001 }, pretzel = { "flour", 0.0001 }, shop = { "flour", 0.002 }, coffeecart = { "plastics", 0.00002 }, kiosk = { "plastics", 0.00002 }, smoothie = { "plastics", 0.00002 }, icecream = { "plastics", 0.00002 } }
M.REALPX = { wheat = 250, corn = 200, flour = 500, beef = 2400, ore = 110, coal = 130, oil = 550, fuel = 800, plastics = 800 }
-- pure pick (web gxRestock lot filter): lots = board rows {id, uid, c, g, q, px}; q = supply units wanted. Returns lot, n, amt or nil
function M.PickRestock(lots, k, c, uid, q, cash, skip)
	local m = M.RSG[k]
	if not m or not (q and q >= 1) then
		return nil
	end
	local g, per = m[1], m[2]
	local cap = M.REALPX[g] * 1.1
	local best
	for _, a in ipairs(lots or {}) do
		local px = tonumber(a.px)
		if type(a) == "table" and tonumber(a.c) == tonumber(c) and a.g == g and tostring(a.uid) ~= tostring(uid) and px and px > 0 and px <= cap and math.floor(tonumber(a.q) or 0) >= 1 and not (skip and skip[a.id]) then
			if not best or px < tonumber(best.px) then
				best = a
			end
		end
	end
	if not best then
		return nil
	end
	local n = math.min(math.max(1, math.ceil(q * per - 1e-9)), math.floor(best.q))
	local amt = math.floor(n * tonumber(best.px) * 100 + 0.5) / 100
	if n < 1 or not ((cash or 0) >= amt) then
		return nil
	end
	return best, n, amt
end
-- the buy itself (server, async): re-checks the lot on the shared map, then the same settle-once path as M.Buy (M._buy);
-- dest = { c = city, r = business kind, nm = its name }. On any refusal nothing is charged
function M.Restock(s, ctx, st, key, n, dest)
	if ctx.syncing then
		return false, M.SYNC
	end
	local m = type(dest) == "table" and M.RSG[dest.r]
	if not m or M.Kind(key) ~= "gd" then
		return false, "That listing is gone"
	end
	local okG, a = st.get(key)
	if not okG then
		return false, M.BUSY
	end
	if type(a) ~= "table" or a.st ~= "open" or tostring(a.uid) == tostring(ctx.uid) or tonumber(a.c) ~= tonumber(dest.c) or a.g ~= m[1] then
		return false, "That listing is gone"
	end
	local px = tonumber(a.px)
	if not (px and px > 0 and px <= M.REALPX[m[1]] * 1.1) then
		return false, "the listing changed"
	end
	n = math.min(math.floor(num(n) or 0), math.floor(tonumber(a.q) or 0))
	if n < 1 then
		return false, "That listing is gone"
	end
	local amt = math.floor(n * px * 100 + 0.5) / 100
	if not (finite(amt) and amt > 0 and amt <= M.AMTMAX) or not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	return locked(ctx.uid, M._buy, s, ctx, st, key, a, n, px, amt, nil, { c = tonumber(dest.c), r = dest.r, per = m[2], nm = string.sub(tostring(dest.nm or dest.r), 1, 40) })
end
-- an amount of fuel a buyer may take from a lot of aq units (M._buyTo): q itself, or the nearest that leaves 0 or at least
-- M.FU.min behind; other kinds: q unchanged
function M.FuQ(kind, q, aq)
	if kind ~= "fu" or q >= aq or aq - q >= M.FU.min then
		return q
	end
	local x = aq - M.FU.min
	return x >= M.FU.min and x or aq
end
-- web oxBuy / foOrder: delivered into one of my depots as soon as the buy lands (no vehicle)
function M._buyTo(s, ctx, st, key, a, kind, q, to)
	local G = ctx.good(a.g)
	if kind == "ore" then
		if not ctx.hasTech("lunar") then
			return false, "Research Lunar outpost first"
		end
		if not (G and M.ISORE[a.g]) then
			return false, "That listing is gone"
		end
	elseif not (G and a.g == "fuel") then
		return false, "That listing is gone"
	end
	local what = kind == "ore" and "ore" or "fuel"
	to = num(to)
	if not (to and ctx.city(to) and ctx.hasWh(to)) then
		return false, ("Pick one of your depots (a city with a warehouse) to receive the %s"):format(what)
	end
	local aq = math.floor(a.q)
	q = q == nil and aq or math.floor(num(q) or 0)
	local px = tonumber(a.px)
	local amt
	if kind == "fu" then
		if q < M.FU.min then
			return false, ("Order at least %d fuel"):format(M.FU.min)
		end
		if q > aq then
			return false, ("%s only has %s fuel"):format(string.sub(tostring(a.name or "The seller"), 1, 20), gq(aq))
		end
		-- Roblox only: a rest under the smallest order could never be bought (and is hidden from the board): take it all or
		-- leave at least M.FU.min
		if q < aq and aq - q < M.FU.min then
			if aq < 2 * M.FU.min then
				return false, ("Buy all %s fuel: a smaller order would leave less than %d"):format(gq(aq), M.FU.min)
			end
			return false, ("Buy all %s fuel, or at most %s so %d are left for others"):format(gq(aq), gq(aq - M.FU.min), M.FU.min)
		end
		amt = math.floor(q * px + 0.5) -- web Math.round(q*sl.px)
	else
		if q < 1 or q > aq then
			return false, ("Enter 1 to %d units"):format(aq)
		end
		amt = math.floor(q * px * 100 + 0.5) / 100 -- web q*px (whole-dollar prices)
	end
	if not (finite(amt) and amt > 0 and amt <= M.AMTMAX) then
		return false, "That listing is gone"
	end
	if not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	-- web oxBuy checks the depot's room; foSettle drops fuel in the depot whatever its room
	if kind == "ore" and ctx.room(to) + 1e-9 < q * ctx.tpu(a.g) then
		return false, ("Not enough warehouse space in %s"):format(cname(ctx, to))
	end
	return locked(ctx.uid, M._buy, s, ctx, st, key, a, q, px, amt, nil, to)
end
-- Oil Rush weekly event (web foFill wevAdd("oil", v)): a fuel sale to another player scores for the seller, net of the seller's
-- market fuel buys (Bazaar.Sale); oil and fuel bought here go on the buyer's ledger (Bazaar.Bought), so reselling them on the
-- market scores nothing. Both run exactly once per sale (paySale A.done, _got A.buy). Tests replace M.EvHook.
function M.EvHook(s, a, g, v)
	if not script then
		return
	end
	local ok, B = pcall(require, script.Parent:WaitForChild("Bazaar"))
	if ok and type(B) == "table" and type(B[a]) == "function" then
		pcall(B[a], s, g, v)
	end
end
function M._buy(s, ctx, st, key, a, q, px, amt, veh, to)
	local A = M.S(s)
	if not ((s.cash or 0) >= amt) then
		return false, "That costs " .. money(amt)
	end
	local sid = ctx.id()
	if A.buy[sid] or A.out[sid] or A.done[sid] then
		return false, M.BUSY
	end
	-- 1. the cash leaves my save with the purchase on record; stop and undo if the save fails
	s.cash -= amt
	A.buy[sid] = { key = key, k = a.k or M.Kind(key), c = tonumber(a.c), g = a.g, q = q, px = px, amt = amt, to = a.uid, sn = string.sub(tostring(a.name or "?"), 1, 20), v = veh and veh.id, d = to, t = ctx.now }
	if not ctx.save() then
		s.cash += amt
		A.buy[sid] = nil
		return false, M.BUSY
	end
	-- 2. atomic on the shared lot: only one buyer can take the same units
	local why, seen
	local okU, v = st.update(key, function(cur)
		why, seen = nil, false
		if type(cur) ~= "table" then
			why = "that listing is gone"
			return nil
		end
		cur.sold = type(cur.sold) == "table" and cur.sold or {}
		if cur.sold[sid] then
			seen = true
			return nil
		end
		if cur.st ~= "open" then
			why = "that listing is gone"
			return nil
		end
		if cur.uid == ctx.uid then
			why = "that's your own listing"
			return nil
		end
		if math.floor(tonumber(cur.q) or 0) < q then
			why = ("only %d left"):format(math.floor(tonumber(cur.q) or 0))
			return nil
		end
		local rest = math.floor(tonumber(cur.q) or 0) - q
		if M.Kind(key) == "fu" and rest > 0 and rest < M.FU.min then
			why = ("only %d left: buy all of it or leave at least %d"):format(math.floor(tonumber(cur.q) or 0), M.FU.min)
			return nil
		end
		if tonumber(cur.px) ~= px or cur.g ~= a.g or tonumber(cur.c) ~= tonumber(a.c) then
			why = "the listing changed"
			return nil
		end
		if count(cur.sold) >= M.SOLDMAX then
			why = "this listing is full, the seller has to relist it"
			return nil
		end
		cur.q = math.floor(cur.q) - q
		cur.sold[sid] = { q = q, a = amt, b = ctx.uid, n = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), t = ctx.now }
		return cur
	end)
	if okU and (v or seen) then
		-- 3. goods and the payout owed saved, then the payout goes to the seller's inbox (not saved again: Deliver is idempotent)
		local msg = M._got(s, ctx, st, A, sid)
		if save(ctx) then
			M._deliver(s, ctx, st, A)
		end
		return true, msg
	elseif okU then
		A.buy[sid] = nil
		s.cash += amt
		ctx.save()
		return false, ("Purchase failed: %s (refunded; if you just bought from this listing, wait until the seller has collected)"):format(why or "refused")
	end
	-- answer lost: the purchase stays on record and the next sweep settles it (goods or refund)
	return true, ("%s Buying %s %s… the market is slow: it's settled within a minute (goods or a refund)"):format(M.ICON[A.buy[sid].k] or "🛒", gq(q), lower(ctx, a.g))
end
-- the buy landed: goods to me (by a free vehicle, or straight into the warehouse), the payout owed to the seller
function M._got(s, ctx, st, A, sid)
	local b = A.buy[sid]
	if not b then
		return "Already settled"
	end
	A.buy[sid] = nil
	local msg
	local veh
	if b.v ~= nil and b.d == nil then
		for _, v in ipairs(ctx.idle()) do
			if tostring(v.id) == tostring(b.v) then
				veh = v
			end
		end
	end
	local d = tonumber(b.d)
	if type(b.d) == "table" then
		-- web gxRestock: a manager's buy goes straight into the business's stock (n units = n / per supply units)
		local r = b.d
		local where = ctx.toShop and ctx.toShop(tonumber(r.c), r.r, b.q / (tonumber(r.per) or 1)) or nil
		if not where and tonumber(r.c) and ctx.city(tonumber(r.c)) then
			ctx.toWh(tonumber(r.c), b.g, b.q) -- the business is gone: into the warehouse of that city
		end
		msg = ("Manager bought %s %s from %s for %s in %s: %s"):format(gq(b.q), lower(ctx, b.g), string.sub(tostring(b.sn or "a player"), 1, 20), tostring(r.nm or where or "a business"), cname(ctx, tonumber(r.c)), money(b.amt))
	elseif d and ctx.city(d) then
		-- ore / fuel: straight into the depot I picked (web oxBuy "delivered to", foSettle "arrived in")
		ctx.toWh(d, b.g, b.q)
		msg = ("%s Bought %s %s from %s for %s: delivered to %s"):format(M.ICON[b.k] or "🛒", gq(b.q), lower(ctx, b.g), string.sub(tostring(b.sn or "a player"), 1, 20), money(b.amt), cname(ctx, d))
	elseif veh then
		local sec = ctx.fetch(veh, b.c, b.g, b.q)
		msg = ("🛒 Bought %s %s for %s. %s is on its way to fetch it: arrives in %s in %d min"):format(gq(b.q), lower(ctx, b.g), money(b.amt), ctx.vname(veh), cname(ctx, b.c), math.max(1, math.floor(sec / 60 + 0.5)))
	elseif b.d == nil and tonumber(b.c) and ctx.city(tonumber(b.c)) then
		-- goods with no free vehicle left: straight into my warehouse in the lot's city
		ctx.toWh(tonumber(b.c), b.g, b.q)
		msg = ("🛒 Bought %s %s for %s: in your %s warehouse"):format(gq(b.q), lower(ctx, b.g), money(b.amt), cname(ctx, b.c))
	else
		-- a depot that isn't a city (a damaged save; fuel lots have no city to fall back on): nothing to put anywhere
		msg = ("%s Bought %s %s for %s, but the depot it was going to is gone"):format(M.ICON[b.k] or "🛒", gq(b.q), lower(ctx, b.g), money(b.amt))
	end
	if b.g == "fuel" or b.g == "oil" then
		M.EvHook(s, "Bought", b.g, tonumber(b.amt) or 0)
	end
	if b.k == "ore" then
		M.OxLog(s, "bought", b.g, b.q, b.amt, b.sn, ctx.now)
	end
	A.out[sid] = { id = sid, k = b.k, key = b.key, to = b.to, f = ctx.uid, fn = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), c = b.c, g = b.g, q = b.q, px = b.px, amt = b.amt, t = ctx.now }
	ctx.dirty = true
	return msg
end
-- payouts I owe go to the sellers' inboxes (Shared/Online.lua Deliver: idempotent by id); kept and retried until they land.
-- Not saved here: a delivery whose removal from A.out wasn't saved is delivered again, which Deliver ignores.
function M._deliver(s, ctx, st, A)
	for sid, e in pairs(A.out) do
		if type(e) ~= "table" or not tonumber(e.to) then
			A.out[sid] = nil
			ctx.dirty = true
		elseif O.Deliver(st, e) == "ok" then
			A.out[sid] = nil
			ctx.dirty = true
		end
	end
end

-- a purchase whose answer was lost: did it land? (in the lot's sales, or the seller's inbox once the lot is gone)
local function resolveBuy(s, ctx, st, A, sid, b, log)
	local okG, a = st.get(b.key)
	if not okG then
		return
	end
	local landed
	if type(a) == "table" then
		landed = type(a.sold) == "table" and a.sold[sid] ~= nil
	else
		local okQ, box = st.qget(b.to)
		if not okQ then
			return
		end
		box = type(box) == "table" and box or {}
		landed = type(box.done) == "table" and box.done[sid] ~= nil
		for _, x in ipairs(type(box.q) == "table" and box.q or {}) do
			if type(x) == "table" and x.id == sid then
				landed = true
			end
		end
	end
	if landed then
		table.insert(log, M._got(s, ctx, st, A, sid))
	else
		A.buy[sid] = nil
		local amt = tonumber(b.amt) or 0
		if finite(amt) and amt > 0 then
			s.cash += amt
		end
		ctx.dirty = true
		table.insert(log, ("🛒 Your purchase of %s %s didn't go through: %s refunded"):format(gq(b.q), lower(ctx, b.g), money(amt)))
	end
end

-- pay one sale (from the lot or my inbox) once
local function paySale(s, ctx, A, sid, key, q, amt, who, c, g, log, kind)
	if A.done[sid] then
		return false
	end
	A.done[sid] = ctx.now
	ctx.dirty = true
	q, amt = math.floor(tonumber(q) or 0), tonumber(amt) or 0
	if not (q > 0 and finite(amt) and amt > 0 and amt <= M.AMTMAX) then
		return true -- a bad sale is dropped without paying
	end
	local e = key and A.esc[key]
	if e then
		kind = e.k or kind
	end
	kind = M.FEES[kind] and kind or (M.Kind(key) or "gd")
	local net = M.Net(amt, kind)
	s.cash += net
	s.earned = (s.earned or 0) + net
	if kind == "fu" then
		M.EvHook(s, "Sale", "fuel", net)
	end
	if e then
		e.q = math.max(0, (tonumber(e.q) or 0) - q)
		c, g = e.c, e.g
	end
	who = string.sub(tostring(who or "A player"), 1, 20)
	if e and e.src == "lc" and ctx.lcLog then -- web 2797: the sale shows in the center's activity
		ctx.lcLog(c, ("%s bought %s %s from your player listing: +%s"):format(who, gq(q), lower(ctx, g), money(net)))
	end
	if kind == "ore" then
		M.OxLog(s, "sold", g, q, net, who, ctx.now)
	end
	local fee = M.FEES[kind] or 0
	table.insert(log, ("%s %s bought %s %s from you%s: +%s%s"):format(M.ICON[kind] or "🛒", who, gq(q), lower(ctx, g), c and (" in " .. cname(ctx, c)) or "", money(net), fee > 0 and (" after the %d%% fee"):format(math.floor(fee * 100 + 0.5)) or ""))
	return true
end

-- web gxClaim: my inbox -> cash (deduped by A.done), save, then the claimed entries become tombstones in the inbox
function M._drain(s, ctx, st, A, log)
	local okQ, box = st.qget(ctx.uid)
	if not okQ then
		return false
	end
	local q = type(box) == "table" and type(box.q) == "table" and box.q or {}
	local claim, any = {}, false
	for _, e in ipairs(q) do
		if type(e) == "table" and type(e.id) == "string" then
			if tonumber(e.to) == ctx.uid then
				paySale(s, ctx, A, e.id, e.key, e.q, e.amt, e.fn, tonumber(e.c), e.g, log, e.k)
			end
			claim[e.id] = true
			any = true
		end
	end
	if not any then
		return true
	end
	if not save(ctx) then
		return false
	end
	st.qupdate(ctx.uid, function(old)
		local b = type(old) == "table" and old or {}
		local keep = {}
		b.done = type(b.done) == "table" and b.done or {}
		for _, e in ipairs(type(b.q) == "table" and b.q or {}) do
			if type(e) == "table" and type(e.id) == "string" and claim[e.id] then
				b.done[e.id] = ctx.now
			else
				table.insert(keep, e)
			end
		end
		b.q = keep
		trim(b.done, ctx.now, M.KEEP)
		return b
	end)
	return true
end

-- one of my lots: pay its sales, hand back a cancel, remove it once closed and fully paid; a lot that is gone hands back the rest
function M._settle(s, ctx, st, A, key, a, log, gone)
	local e = A.esc[key]
	if not e then
		return
	end
	if gone or a == nil then
		-- sales may only be in my inbox now
		if not M._drain(s, ctx, st, A, log) then
			return
		end
		e = A.esc[key]
		if not e then
			return
		end
		local left = math.max(0, tonumber(e.q) or 0)
		local w = left > 0 and ctx.back(e.c, e.g, left, e.src) -- while the escrow entry still holds its rig room
		A.esc[key] = nil
		ctx.dirty = true
		if left > 0 then
			table.insert(log, e.pend and ("🛒 Your player listing of %s %s didn't go up: back in the %s"):format(gq(left), lower(ctx, e.g), w) or ("🛒 Your player listing of %s %s has closed: %s back in the %s"):format(gq(e.q), lower(ctx, e.g), gq(left), w))
		end
		return
	end
	e.pend = nil
	if e.k == nil then
		e.k = a.k
	end
	for sid, x in pairs(type(a.sold) == "table" and a.sold or {}) do
		if type(x) == "table" then
			paySale(s, ctx, A, sid, key, x.q, x.a, x.n, e.c, e.g, log, e.k or a.k)
		end
	end
	if a.st == "x" and handBack(s, ctx, A, key, e, a.rq) then
		ctx.dirty = true
	end
	if a.st == "x" or math.floor(tonumber(a.q) or 0) < 1 then
		-- closed: once the payments are saved, tombstone every sale id in my inbox, then the lot can go
		if not save(ctx) then
			return
		end
		local ids = {}
		for sid in pairs(type(a.sold) == "table" and a.sold or {}) do
			ids[sid] = true
		end
		local okT = true
		if next(ids) then
			okT = st.qupdate(ctx.uid, function(old)
				local b = type(old) == "table" and old or {}
				b.q = type(b.q) == "table" and b.q or {}
				b.done = type(b.done) == "table" and b.done or {}
				for sid in pairs(ids) do
					b.done[sid] = b.done[sid] or ctx.now
				end
				trim(b.done, ctx.now, M.KEEP, ids)
				return b
			end)
		end
		if okT and st.remove(key) then
			local left = math.max(0, tonumber(e.q) or 0)
			if left >= 0.01 then
				ctx.back(e.c, e.g, left, e.src) -- while the escrow entry still holds its rig room
			end
			A.esc[key] = nil
			ctx.dirty = true
		end
	end
end

-- every 30 s per player: settle purchases, deliver payouts I owe, pay my sales, close finished lots
function M.Sweep(s, ctx, st, opts)
	local log = {}
	local A = M.S(s)
	if busy[ctx.uid] or ctx.syncing then
		return log
	end
	if not (next(A.buy) or next(A.out) or next(A.esc) or (opts and opts.queue)) then
		return log
	end
	locked(ctx.uid, M._sweep, s, ctx, st, A, log, opts)
	return log
end
function M._sweep(s, ctx, st, A, log, opts)
	-- purchases whose answer was lost, at most READMAX per sweep (the rest next sweep)
	local nb = 0
	for _, sid in ipairs(M._keys(A.buy)) do
		local b = A.buy[sid]
		if type(b) == "table" and type(b.key) == "string" then
			if nb < M.READMAX then
				nb += 1
				resolveBuy(s, ctx, st, A, sid, b, log)
			end
		else
			A.buy[sid] = nil
			ctx.dirty = true
		end
	end
	if next(A.out) then
		M._deliver(s, ctx, st, A)
	end
	if next(A.esc) or (opts and opts.queue) then
		M._drain(s, ctx, st, A, log)
	end
	-- migration to the fuel order flow: every old escrow fuel lot is cancelled once (e.x guards the hand-back); unsold fuel goes
	-- back to the rigs, sales already made are paid as usual, and the closed lot is collected below like any cancel
	if not M.FUOLD then
		for _, key in ipairs(M._keys(A.esc)) do
			local e = A.esc[key]
			if type(e) == "table" and e.k == "fu" and not e.x then
				local okC, msg = M._cancel(s, ctx, st, key)
				if okC then
					table.insert(log, "Fuel market now uses orders: your fuel listing was closed (" .. tostring(msg) .. ")")
				end
			end
		end
	end
	-- my lots, at most READMAX per sweep in turn; sale ids still recorded on my lots must stay in A.done
	local live, keys = {}, M._keys(A.esc)
	local n = #keys
	local allRead = n <= M.READMAX
	local from = n > 0 and (rot[ctx.uid] or 0) % n or 0
	rot[ctx.uid] = from + math.min(n, M.READMAX)
	for j = 1, math.min(n, M.READMAX) do
		local key = keys[(from + j - 1) % n + 1]
		local okG, a = st.get(key)
		if not okG then
			allRead = false
		else
			if type(a) == "table" then
				for sid in pairs(type(a.sold) == "table" and a.sold or {}) do
					live[sid] = true
				end
			end
			if A.esc[key] then
				M._settle(s, ctx, st, A, key, type(a) == "table" and a or nil, log, type(a) ~= "table")
			end
		end
	end
	if allRead then
		local n0 = count(A.done)
		trim(A.done, ctx.now, M.KEEP, live)
		if count(A.done) ~= n0 then
			ctx.dirty = true
		end
	end
	if ctx.dirty then
		save(ctx)
	end
end
function M._keys(t)
	local out = {}
	for k in pairs(t) do
		table.insert(out, k)
	end
	table.sort(out, function(x, y)
		return tostring(x) < tostring(y)
	end)
	return out
end

-- goods held in my lots are still mine (valued like logistics center stock, LogiCenter.Value); purchases being settled are still my cash
function M.Worth(s)
	if type(s.pmk) ~= "table" then
		return 0
	end
	local t = 0
	for _, b in pairs(type(s.pmk.buy) == "table" and s.pmk.buy or {}) do
		local a = type(b) == "table" and tonumber(b.amt) or 0
		if finite(a) and a > 0 then
			t += a
		end
	end
	local G = nil
	for _, e in pairs(type(s.pmk.esc) == "table" and s.pmk.esc or {}) do
		local q = type(e) == "table" and tonumber(e.q) or 0
		if finite(q) and q > 0 then
			G = G or data().Goods
			local g = G[e.g]
			t += q * (g and g.price or 0) * 0.9
		end
	end
	return t
end

-------------------------------------------------------------------------------------------------------------------------------
-- Phone app "Player Market" (web gxPhone + the city tab's gxHtml / "List for other players" form). Client side picks only.
local ui = { k = "gd", f = nil, q = {}, v = {}, to = {}, lc = nil, g = nil, lq = "", lp = "", oc = nil, og = nil, oq = "", op = "", fq = "", fa = 1 }
local function esc(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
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
local function deps()
	local Shared = script.Parent
	return require(Shared:WaitForChild("GameData")), require(Shared:WaitForChild("Fleet")), require(Shared:WaitForChild("Economy"))
end
local function idleOf(s)
	local out = {}
	for _, v in ipairs(s.fleet or {}) do
		if not v.arr and not v.cargo and not v.route and not v.job and not v.lco and v.city ~= nil then
			table.insert(out, v)
		end
	end
	return out
end
M.Idle = idleOf
local function board(kind)
	local ok, list = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(M.Attr(kind or "gd")) or "[]")
	end)
	return ok and type(list) == "table" and list or {}
end
local function lotRow(body, kit, n, a, s, me, D, F, E)
	local T = kit.T
	local G, C = D.Goods[a.g], D.Cities[a.c]
	local mine = a.uid == me
	local r = kit.row(body, n)
	kit.text(r, ("<b>%s · %s</b>"):format(esc(G.name), esc(C.name)), 13, mine and T.accent or T.ink, kit.SANS, 1)
	kit.text(r, ("%s at <b>%s</b> each · %s · market ref %s"):format(gq(a.q), money(a.px), mine and "your listing" or ("from " .. esc(tostring(a.name or "?"):sub(1, 20))), money(G.price * E.CityF(a.g, C))), 12, T.muted, kit.SANS, 2)
	if mine then
		kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
			kit.act("pmkt", "cancel", a.id)
		end)
		return
	end
	if not F.HasWh(s, a.c) then
		kit.text(r, ("Needs a warehouse in %s"):format(esc(C.name)), 12, T.muted, kit.SANS, 3)
		return
	end
	local idle = idleOf(s)
	if #idle == 0 then
		kit.text(r, "No free vehicle to fetch it", 12, T.muted, kit.SANS, 3)
		return
	end
	local vi = 1
	for i, v in ipairs(idle) do
		if tostring(v.id) == tostring(ui.v[a.id]) then
			vi = i
		end
	end
	local v = idle[vi]
	local cap = math.floor(F.CapU(v, a.g, s))
	local b = kit.buttons(r, 3)
	kit.pill(b, ("%s #%s (%s) · carries %s"):format(F.ByKey[v.type] and F.ByKey[v.type].name or "Vehicle", tostring(v.id), D.Cities[v.city] and D.Cities[v.city].name or "?", gq(cap)), "chip", function()
		ui.v[a.id] = idle[vi % #idle + 1].id
		kit.repaint()
	end)
	local q = math.min(math.floor(a.q), cap)
	q = math.floor(tonumber(ui.q[a.id]) or q)
	local b2 = kit.buttons(r, 4)
	for _, f in ipairs({ 0.1, 0.25, 0.5, 1 }) do
		local x = math.max(1, math.floor(math.min(a.q, cap) * f))
		kit.pill(b2, gq(x), x == q and "chipOn" or "chip", function()
			ui.q[a.id] = x
			kit.repaint()
		end)
	end
	kit.pill(b2, ("Buy %s · %s"):format(gq(q), money(math.floor(q * a.px * 100 + 0.5) / 100)), (s.cash or 0) >= q * a.px and "solid" or "ghost", function()
		kit.act("pmkt", "buy", a.id, q, v.id)
	end)
end
-- web gxHtml (city sheet): "From other players in <city>": the open goods lots in this city, with the same buy row as the app
local function mineUI(body, kit, n, s, D)
	local A = type(s.pmk) == "table" and s.pmk or {}
	local T = kit.T
	local rows = {}
	for key, e in pairs(type(A.esc) == "table" and A.esc or {}) do
		if type(e) == "table" then
			table.insert(rows, { key, e, false, e.at or 0 })
		end
	end
	for sid, b in pairs(type(A.buy) == "table" and A.buy or {}) do
		if type(b) == "table" then
			table.insert(rows, { sid, b, true, b.t or 0 })
		end
	end
	if #rows == 0 then
		return n
	end
	-- my listings first, then purchases being settled; newest first in each
	table.sort(rows, function(x, y)
		if x[3] ~= y[3] then
			return not x[3]
		end
		if x[4] ~= y[4] then
			return x[4] > y[4]
		end
		return tostring(x[1]) < tostring(y[1])
	end)
	n += 1
	kit.section(body, ("Your player market (goods %d/%d · fuel %d/%d · ore %d/%d)"):format(countK(A.esc, "gd"), M.CAP.gd, countK(A.esc, "fu"), M.CAP.fu, countK(A.esc, "ore"), M.CAP.ore), n)
	for _, x in ipairs(rows) do
		local e = x[2]
		local k = e.k or (x[3] and M.Kind(e.key)) or "gd"
		local G, C = D.Goods[e.g], e.c and D.Cities[tonumber(e.c)]
		local gn = G and string.lower(G.name) or "?"
		n += 1
		local line
		if x[3] then
			local to = e.d and D.Cities[tonumber(e.d)] or C
			line = ("%s Buying %s %s %s %s for %s · settling…"):format(M.ICON[k] or "🛒", gq(e.q), gn, e.d and "into" or "in", to and to.name or "?", money(tonumber(e.amt) or 0))
		else
			line = ("%s Selling %s %s %s at %s each%s"):format(M.ICON[k] or "🛒", gq(e.q), gn, k == "fu" and "from your rigs" or ("in " .. (C and C.name or "?")), money(tonumber(e.px) or 0), e.pend and " · listing…" or e.x and " · cancelled, waiting for payments" or "")
		end
		if not x[3] and not e.x then
			-- my own listing, cancellable here even when the board hides it (e.g. a fuel rest under the smallest order)
			local r = kit.row(body, n)
			kit.text(r, esc(line), 12, T.ink, kit.SANS, 1)
			local key = x[1]
			kit.pill(kit.buttons(r, 2), "Cancel", "ghost", function()
				kit.act("pmkt", "cancel", key)
			end)
		else
			kit.text(body, esc(line), 12, T.ink, kit.SANS, n)
		end
	end
	return n
end
local function listUI(body, kit, n, s, D, E, only)
	local T = kit.T
	n += 1
	if not only then
		kit.section(body, "List for other players", n)
	end
	if countK(type(s.pmk) == "table" and s.pmk.esc, "gd") >= M.CAP.gd then
		n += 1
		kit.text(body, capMsg("gd") .. ".", 12, T.muted, kit.SANS, n)
		return n
	end
	local cities = {}
	for ci, L in pairs(type(s.lc) == "table" and s.lc or {}) do
		if type(L) == "table" and D.Cities[tonumber(ci)] then
			table.insert(cities, tonumber(ci))
		end
	end
	table.sort(cities)
	if only then
		cities = table.find(cities, only) and { only } or {}
	end
	if #cities == 0 then
		n += 1
		kit.text(body, only and ("Listings ship out of your logistics center, so every sale can be tracked there. Open one in %s from the Depot tab first."):format(D.Cities[only].name) or "Listings ship out of your logistics center, so every sale can be tracked there. Open one in a city first.", 12, T.muted, kit.SANS, n)
		return n
	end
	if not table.find(cities, ui.lc) then
		ui.lc = cities[1]
	end
	n += 1
	local cb = kit.buttons(body, n)
	for _, ci in ipairs(cities) do
		kit.pill(cb, D.Cities[ci].name, ci == ui.lc and "chipOn" or "chip", function()
			ui.lc, ui.g = ci, nil
			kit.repaint()
		end)
	end
	local inv = s.lc[tostring(ui.lc)] and s.lc[tostring(ui.lc)].inv or {}
	local goods = {}
	for g, q in pairs(inv) do
		if D.Goods[g] and not D.Goods[g].gov and (tonumber(q) or 0) >= 1 then
			table.insert(goods, g)
		end
	end
	table.sort(goods)
	if #goods == 0 then
		n += 1
		kit.text(body, ("Nothing in the %s logistics center to list. Move goods in from the warehouse or ship them here."):format(D.Cities[ui.lc].name), 12, T.muted, kit.SANS, n)
		return n
	end
	if not table.find(goods, ui.g) then
		ui.g, ui.lq, ui.lp = goods[1], "", ""
	end
	n += 1
	local gb = kit.buttons(body, n)
	for _, g in ipairs(goods) do
		kit.pill(gb, ("%s (%s)"):format(D.Goods[g].name, gq(inv[g])), g == ui.g and "chipOn" or "chip", function()
			ui.g, ui.lq, ui.lp = g, "", ""
			kit.repaint()
		end)
	end
	local ref = D.Goods[ui.g].price * E.CityF(ui.g, D.Cities[ui.lc])
	n += 1
	kit.text(body, ("Reference price %s · %d%% market fee when it sells"):format(money(ref), math.floor(M.FEE * 100 + 0.5)), 12, T.muted, kit.SANS, n)
	n += 1
	box(kit, body, n, ("Quantity (up to %d)"):format(math.floor(inv[ui.g])), ui.lq, function(v)
		ui.lq = v
	end)
	n += 1
	box(kit, body, n, ("Price each (e.g. %.2f)"):format(ref * 1.1), ui.lp, function(v)
		ui.lp = v
	end)
	n += 1
	kit.pill(kit.buttons(body, n), "List for other players", "solid", function()
		local q = tonumber((ui.lq:gsub("[,%s]", ""))) or math.floor(inv[ui.g] or 0)
		local p = tonumber((ui.lp:gsub("[,%s%$]", ""))) or (math.floor(ref * 110 + 0.5) / 100)
		if kit.act("pmkt", "list", ui.lc, ui.g, q, p) then
			ui.lq, ui.lp = "", ""
		end
		kit.repaint()
	end)
	return n
end
-- web marketHtml (city Industry tab, player-market part) + gxHtml: list from this city's logistics center (needs an HQ here),
-- then the lots other players list in this city. Managers with auto-restock buy the cheapest of these first (web gxRestock)
function M.CityRows(body, kit, n, s, ci)
	local D, F, E = deps()
	local T = kit.T
	local me = game:GetService("Players").LocalPlayer.UserId
	kit.section(body, ("Player market · %d%% fee"):format(math.floor(M.FEE * 100 + 0.5)), n)
	local okH, HQ = pcall(require, script.Parent:WaitForChild("HQ"))
	if okH and not HQ.Has(s, D.Cities[ci]) then
		kit.text(body, ("Open an HQ in %s to post listings."):format(esc(D.Cities[ci].name)), 12, T.muted, kit.SANS, n + 1)
	else
		listUI(body, kit, n, s, D, E, ci)
	end
	n += 40
	kit.section(body, ("From other players in %s"):format(esc(D.Cities[ci].name)), n)
	local k = 0
	for _, a in ipairs(board("gd")) do
		if type(a) == "table" and a.c == ci and D.Goods[a.g] and (tonumber(a.q) or 0) > 0 then
			k += 1
			lotRow(body, kit, n + k, a, s, me, D, F, E)
		end
	end
	if k == 0 then
		kit.text(body, ("No player listings in %s right now."):format(esc(D.Cities[ci].name)), 12, T.muted, kit.SANS, n + 1)
	end
	kit.text(body, "City managers with auto-restock buy the cheapest lots here first (beef, flour, fuel, plastics; at most 10% over a real-world price), straight into the business's stock.", 11, T.muted, kit.SANS, n + 60)
end
-- my depots (warehouse cities), sorted by name
local function depots(s, D)
	local out = {}
	for ci in pairs(type(s.wh) == "table" and s.wh or {}) do
		local c = tonumber(ci)
		if c and D.Cities[c] then
			table.insert(out, c)
		end
	end
	table.sort(out, function(x, y)
		return D.Cities[x].name < D.Cities[y].name
	end)
	return out
end
-- cities with one of my spaceports (web spPorts)
local function ports(s, D)
	local seen, out = {}, {}
	for _, b in ipairs(type(s.biz) == "table" and s.biz or {}) do
		local c = type(b) == "table" and b.op == "spaceport" and tonumber(b.city) or nil
		if c and D.Cities[c] and not seen[c] then
			seen[c] = true
			table.insert(out, c)
		end
	end
	table.sort(out)
	return out
end
-- an ore or fuel lot (web oxTab "Lots for sale" + "Buy", RX "Buy from a player"): pick a depot, an amount, buy
local function lotRowTo(body, kit, n, a, s, me, D, kind, blocked)
	local T = kit.T
	local G = D.Goods[a.g]
	local mine = a.uid == me
	local r = kit.row(body, n)
	local ref = G and G.price or 0
	if kind == "fu" then
		local okR, R = pcall(function()
			return require(script.Parent:WaitForChild("Rigs"))
		end)
		ref = okR and R.Px("fuel") or ref -- the market price the asks are set from (M._listFuel ctx.fuelPx)
	end
	kit.text(r, ("<b>%s</b> · %s"):format(esc(G and G.name or a.g), mine and "your listing" or ("from " .. esc(tostring(a.name or "?"):sub(1, 20)))), 13, mine and T.accent or T.ink, kit.SANS, 1)
	kit.text(r, ("%s units at <b>%s</b> each · %d%% of %s"):format(gq(a.q), money(a.px), ref > 0 and math.floor(a.px / ref * 100 + 0.5) or 0, kind == "ore" and "the government price" or "market"), 12, T.muted, kit.SANS, 2)
	if mine then
		kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
			kit.act("pmkt", "cancel", a.id)
		end)
		return
	end
	if blocked then
		kit.text(r, blocked, 12, T.muted, kit.SANS, 3)
		return
	end
	local deps = depots(s, D)
	if #deps == 0 then
		kit.text(r, ("You need a warehouse (depot) to receive %s"):format(kind == "ore" and "ore" or "fuel"), 12, T.muted, kit.SANS, 3)
		return
	end
	local di = 1
	for i, c in ipairs(deps) do
		if c == ui.to[a.id] then
			di = i
		end
	end
	local to = deps[di]
	local b = kit.buttons(r, 3)
	kit.pill(b, "Deliver to " .. D.Cities[to].name, "chip", function()
		ui.to[a.id] = deps[di % #deps + 1]
		kit.repaint()
	end)
	local aq = math.floor(a.q)
	local lo = kind == "fu" and M.FU.min or 1
	if aq < lo then
		return
	end
	local q = math.clamp(math.floor(tonumber(ui.q[a.id]) or aq), lo, aq)
	q = M.FuQ(kind, q, aq)
	local b2 = kit.buttons(r, 4)
	local shown = {}
	for _, f in ipairs({ 0.1, 0.25, 0.5, 1 }) do
		local x = M.FuQ(kind, math.max(lo, math.floor(aq * f)), aq)
		if not shown[x] then
			shown[x] = true
			kit.pill(b2, gq(x), x == q and "chipOn" or "chip", function()
				ui.q[a.id] = x
				kit.repaint()
			end)
		end
	end
	local amt = kind == "fu" and math.floor(q * a.px + 0.5) or math.floor(q * a.px * 100 + 0.5) / 100
	kit.pill(b2, ("Buy %s · %s"):format(gq(q), money(amt)), (s.cash or 0) >= amt and "solid" or "ghost", function()
		kit.act("pmkt", "buy", a.id, q, to)
	end)
end
-- web oxTab "Sell a lot": ore held in a spaceport depot
local function listOreUI(body, kit, n, s, D, why)
	local T = kit.T
	n += 1
	kit.section(body, "Sell a lot", n)
	local function note(t)
		n += 1
		kit.text(body, t, 12, T.muted, kit.SANS, n)
		return n
	end
	if why then
		return note(why)
	end
	if countK(type(s.pmk) == "table" and s.pmk.esc, "ore") >= M.CAP.ore then
		return note(capMsg("ore") .. ": cancel one or wait for one to sell.")
	end
	local held = {}
	for _, c in ipairs(ports(s, D)) do
		local inv = type(s.inv) == "table" and s.inv[tostring(c)] or {}
		for _, g in ipairs(M.ORE) do
			if D.Goods[g] and (tonumber(inv[g]) or 0) >= 1 then
				table.insert(held, { c, g, math.floor(inv[g]) })
			end
		end
	end
	if #held == 0 then
		return note("No Moon or Mars ore in your spaceport depots yet.")
	end
	local cur = held[1]
	for _, h in ipairs(held) do
		if h[1] == ui.oc and h[2] == ui.og then
			cur = h
		end
	end
	if cur[1] ~= ui.oc or cur[2] ~= ui.og then
		ui.oc, ui.og, ui.oq, ui.op = cur[1], cur[2], "", ""
	end
	n += 1
	local gb = kit.buttons(body, n)
	for _, h in ipairs(held) do
		kit.pill(gb, ("%s · %s (%s)"):format(D.Goods[h[2]].name, D.Cities[h[1]].name, gq(h[3])), h == cur and "chipOn" or "chip", function()
			ui.oc, ui.og, ui.oq, ui.op = h[1], h[2], "", ""
			kit.repaint()
		end)
	end
	local price = D.Goods[cur[2]].price
	note(("Allowed price %s – %s (gov %s) · fee on sale %d%%"):format(money(math.ceil(price * M.OX.lo)), money(math.floor(price * M.OX.hi)), money(price), math.floor(M.FEES.ore * 100 + 0.5)))
	n += 1
	box(kit, body, n, ("Units (up to %s)"):format(gq(math.min(cur[3], M.OX.qMax))), ui.oq, function(v)
		ui.oq = v
	end)
	n += 1
	box(kit, body, n, ("Price per unit ($, e.g. %d)"):format(math.floor(price + 0.5)), ui.op, function(v)
		ui.op = v
	end)
	n += 1
	kit.pill(kit.buttons(body, n), "📤 List lot", "solid", function()
		local q = tonumber((ui.oq:gsub("[^%d]", ""))) or 0
		local p = tonumber((ui.op:gsub("[^%d%.]", ""))) or math.floor(price + 0.5)
		if kit.act("pmkt", "lore", cur[1], cur[2], q, p) then
			ui.oq, ui.op = "", ""
		end
		kit.repaint()
	end)
	return n
end
-- web RX "Your asking price" + the fuelsell listing: rig fuel at 90..125% of market
local function listFuelUI(body, kit, n, s, D)
	local T = kit.T
	n += 1
	kit.section(body, "Sell your rig fuel", n)
	local function note(t)
		n += 1
		kit.text(body, t, 12, T.muted, kit.SANS, n)
		return n
	end
	local R = require(script.Parent:WaitForChild("Rigs"))
	if #R.List(s) == 0 then
		return note("Build an oil rig (Oil Rigs app) to sell the fuel it refines to other players.")
	end
	if countK(type(s.pmk) == "table" and s.pmk.esc, "fu") >= M.CAP.fu then
		return note(capMsg("fu") .. ".")
	end
	local have = math.floor(R.Fuel(s))
	local px0 = R.Px("fuel")
	if not table.find(M.FU.asks, ui.fa) then
		ui.fa = 1
	end
	note(("On your rigs: %s fuel · market price %s/unit · no fee · buyers take %d at least"):format(gq(have), money(px0), M.FU.min))
	n += 1
	local ab = kit.buttons(body, n)
	for _, x in ipairs(M.FU.asks) do
		kit.pill(ab, ("%d%% of market · %s"):format(math.floor(x * 100 + 0.5), money(math.floor(px0 * x * 100 + 0.5) / 100)), x == ui.fa and "chipOn" or "chip", function()
			ui.fa = x
			kit.repaint()
		end)
	end
	if have < M.FU.min then
		return note(("You need %d fuel on your rigs to list."):format(M.FU.min))
	end
	n += 1
	box(kit, body, n, ("Fuel to list (%d to %s)"):format(M.FU.min, gq(have)), ui.fq, function(v)
		ui.fq = v
	end)
	n += 1
	kit.pill(kit.buttons(body, n), "📤 List fuel", "solid", function()
		local q = tonumber((ui.fq:gsub("[^%d]", ""))) or have
		if kit.act("pmkt", "lfu", q, ui.fa) then
			ui.fq = ""
		end
		kit.repaint()
	end)
	return n
end
local function boardOf(kind, D)
	local all = {}
	for _, a in ipairs(board(kind)) do
		if type(a) == "table" and (tonumber(a.q) or 0) >= 1 and (tonumber(a.px) or 0) > 0 and M.Valid(kind, a, D) then
			table.insert(all, a)
		end
	end
	return all
end
local function goodsTab(body, kit, n, s, me, D, F, E)
	local T = kit.T
	local all = boardOf("gd", D)
	local gs, seen = {}, {}
	for _, a in ipairs(all) do
		if not seen[a.g] then
			seen[a.g] = true
			table.insert(gs, a.g)
		end
	end
	table.sort(gs)
	n += 1
	kit.section(body, "Player listings", n)
	if #gs > 1 then
		n += 1
		local fb = kit.buttons(body, n)
		kit.pill(fb, "All goods", ui.f == nil and "chipOn" or "chip", function()
			ui.f = nil
			kit.repaint()
		end)
		for _, g in ipairs(gs) do
			kit.pill(fb, D.Goods[g].name, ui.f == g and "chipOn" or "chip", function()
				ui.f = g
				kit.repaint()
			end)
		end
	end
	local lots = {}
	for _, a in ipairs(all) do
		if not ui.f or a.g == ui.f then
			table.insert(lots, a)
		end
	end
	-- web: by good, then cheapest first
	table.sort(lots, function(x, y)
		if x.g ~= y.g then
			return x.g < y.g
		end
		return x.px < y.px
	end)
	if #lots == 0 then
		n += 1
		kit.text(body, "No player listings right now.", 12, T.muted, kit.SANS, n)
	end
	for _, a in ipairs(lots) do
		n += 1
		lotRow(body, kit, n, a, s, me, D, F, E)
	end
	listUI(body, kit, n, s, D, E)
end
local function toTab(body, kit, n, s, me, D, kind)
	if kind == "fu" then
		return require(script.Parent:WaitForChild("FuelOrd")).UI(body, kit, n, s, me, D, box, depots, board("fu"))
	end
	local T = kit.T
	local why
	if kind == "ore" then
		local Rs = require(script.Parent:WaitForChild("Research"))
		if not Rs.Has(s, "lunar") then
			why = "Research Lunar outpost first"
		end
	end
	local all = boardOf(kind, D)
	-- ore: web oxTab "All ores" filter, newest first; fuel: cheapest first
	if kind == "ore" then
		local gs = {}
		for _, g in ipairs(M.ORE) do
			if D.Goods[g] then
				table.insert(gs, g)
			end
		end
		n += 1
		local fb = kit.buttons(body, n)
		kit.pill(fb, "All ores", ui.of == nil and "chipOn" or "chip", function()
			ui.of = nil
			kit.repaint()
		end)
		for _, g in ipairs(gs) do
			kit.pill(fb, D.Goods[g].name, ui.of == g and "chipOn" or "chip", function()
				ui.of = g
				kit.repaint()
			end)
		end
		local keep = {}
		for _, a in ipairs(all) do
			if not ui.of or a.g == ui.of then
				table.insert(keep, a)
			end
		end
		all = keep
	else
		table.sort(all, function(x, y)
			return x.px < y.px
		end)
	end
	n += 1
	kit.section(body, kind == "ore" and "Lots for sale" or "Buy from a player", n)
	if #all == 0 then
		n += 1
		kit.text(body, kind == "ore" and "No ore lots listed right now." or "No player is selling fuel right now.", 12, T.muted, kit.SANS, n)
	end
	for _, a in ipairs(all) do
		n += 1
		lotRowTo(body, kit, n, a, s, me, D, kind, why)
	end
	if kind == "ore" then
		listOreUI(body, kit, n, s, D, why)
		-- web ore exchange card (14871): recent trades
		local h = type(s.pmk) == "table" and type(s.pmk.oxh) == "table" and s.pmk.oxh or {}
		kit.section(body, "Recent trades", n + 900)
		if #h == 0 then
			kit.text(body, "No ore trades yet.", 12, kit.T.muted, kit.SANS, n + 901)
		end
		for i, x in ipairs(h) do
			kit.text(body, ("%s %s %s %s %s · %s"):format(x.d == "sold" and "📤 Sold" or "📥 Bought", gq(x.q), D.Goods[x.g] and string.lower(D.Goods[x.g].name) or tostring(x.g), x.d == "sold" and "to" or "from", esc(tostring(x.n)), money(x.v)), 12, kit.T.ink, kit.SANS, n + 901 + i)
		end
	else
		listFuelUI(body, kit, n, s, D)
	end
end
M._mineUI, M._lotRowTo = mineUI, lotRowTo -- for the stub tests (a fake kit)
local TABS = { gd = "🛒 Goods", fu = "🛢 Fuel", ore = "🪐 Ore" }
local INTRO = {
	gd = "Buy what other players list. Goods go to your warehouse in that city: one of your free vehicles drives there to fetch them. Sellers are paid minus the 2% market fee.",
	fu = "Rig owners sell refined fuel to each other. Order from a seller and pay up front; the seller fills (the fuel lands in your depot) or declines (refunded). At most 5 open orders.",
	ore = "Trade Moon and Mars ore with other players. Ore is bought into one of your depots at once; sellers are paid minus the 5% fee.",
}
local function appUI(body, kit)
	local s, T = kit.state, kit.T
	local D, F, E = deps()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("🛒 Player market", T.ink, 15, kit.BOLD)
	if not M.KINDS[ui.k] then
		ui.k = "gd"
	end
	n += 1
	local tb = kit.buttons(body, n)
	for _, k in ipairs(M.ORDER) do
		kit.pill(tb, TABS[k], k == ui.k and "chipOn" or "chip", function()
			ui.k = k
			kit.repaint()
		end)
	end
	txt(INTRO[ui.k])
	local up = game:GetService("ReplicatedStorage"):GetAttribute("PMktOk")
	if up ~= true then
		txt(up == false and M.DOWN or "Connecting to the player market…", T.bad or T.muted)
	end
	n = mineUI(body, kit, n, s, D)
	local me
	pcall(function()
		me = game:GetService("Players").LocalPlayer.UserId
	end)
	if ui.k == "gd" then
		goodsTab(body, kit, n, s, me, D, F, E)
	else
		toTab(body, kit, n, s, me, D, ui.k)
	end
end
M.APPS = { pmkt = { { "pmkt", "Player Market", "0f766e", "🛒" }, appUI } }
return M
